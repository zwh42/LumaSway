#!/usr/bin/env python3
"""Local OpenAI- and Anthropic-compatible substitute for native iOS transport tests."""

import argparse
import base64
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
from threading import Event, Lock


class ProviderServer(ThreadingHTTPServer):
    def __init__(self, port):
        super().__init__(("127.0.0.1", port), ProviderHandler)
        self.gates = {}
        self.failed_once = set()
        self.lock = Lock()
        file = Path(__file__).resolve().parents[1] / "fixtures/ios/agent-quality-cases.json"
        self.quality_cases = {case["prompt"]: case for case in json.loads(file.read_text(encoding="utf-8"))}


def quality_proposal(case):
    magnitudes = {"light.exposure": 0.3, "light.highlights": 28, "light.shadows": 20,
                  "color.warmth": 12, "color.saturation": 16, "light.contrast": 14,
                  "grading.shadows.sat": 20, "grading.highlights.sat": 18}
    ops = []
    for check in case["checks"]:
        control = check["control"]
        if check["direction"] == "unchanged" or (case.get("monochrome") and control == "grading.midtones.sat"):
            continue
        sign = 1 if check["direction"] == "increase" else -1
        value = -100 if case.get("monochrome") else sign * magnitudes[control]
        ops.append({"op": "set", "id": control, "value": value, "reason": "Fixed QA response"})
    if case["id"].startswith("teal-orange-"):
        ops += [{"op": "set", "id": "grading.shadows.hue", "value": 190},
                {"op": "set", "id": "grading.highlights.hue", "value": 35}]
    return {"intentUnderstanding": "Loopback test case", "summary": case["id"], "operations": ops}


def catalog_proposal(system):
    """Exercise only controls that actually reached the provider."""
    operations = []
    for name, description in re.findall(r"^([a-z][a-zA-Z0-9.]+\.[a-zA-Z0-9.]+): (.+)$", system, re.M):
        if name == "look.mask":
            value = {"number": 1, "inverted": True}
        elif name == "look.lut":
            assets = json.loads(re.search(r"^Imported LUTs: (.+)$", system, re.M)[1])
            value = {"sha256": assets[0]["sha256"], "strength": 0.4}
        elif name == "metadata.exif":
            value = {"artist": "QA-Test"}
        elif name.startswith("curve."):
            value = [[0, 0], [0.45, 0.5], [1, 1]]
        elif name == "geometry.crop":
            value = {"x": 0.05, "y": 0.05, "width": 0.9, "height": 0.9}
        elif name == "geometry.rotate90":
            value = 90
        elif description.startswith("true or false"):
            value = True
        else:
            bounds = re.match(r"(integer )?(-?[.0-9]+) to (-?[.0-9]+)", description)
            low, high = float(bounds[2]), float(bounds[3])
            value = 1 if bounds[1] else low + (high - low) * 0.55
        operations.append({"op": "set", "id": name, "value": value})
    return {"summary": "Catalog round trip", "operations": operations}


class ProviderHandler(BaseHTTPRequestHandler):
    def anthropic_headers_valid(self):
        return (self.headers.get("x-api-key") == "synthetic-ios-qa-key"
                and self.headers.get("anthropic-version") == "2023-06-01"
                and self.headers.get("Authorization") is None)

    def respond(self, status, body):
        encoded = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self):
        if re.fullmatch(r"/qa-echo/[0-9a-f-]+/v1/models", self.path):
            self.respond(200, {"data": [{"id": "echo-synthetic-ios-qa-key"}]})
        elif re.fullmatch(r"/qa-byok/[0-9a-f-]+/v1/models", self.path):
            if self.headers.get("Authorization") != "Bearer synthetic-ios-qa-key":
                self.respond(401, {"error": "incorrect bearer header"})
                return
            self.respond(200, {"data": [{"id": "ios-qa-byok"}]})
        elif self.path == "/v1/models":
            self.respond(200, {"data": [{"id": "ios-qa", "architecture": {"input_modalities": ["text", "image"]}}]})
        elif re.fullmatch(r"/qa-anthropic/[0-9a-f-]+/v1/models", self.path):
            if not self.anthropic_headers_valid():
                self.respond(401, {"error": "incorrect Anthropic headers"})
                return
            print("Anthropic model discovery: x-api-key and version verified", flush=True)
            self.respond(200, {"data": [{"id": "ios-qa-anthropic"}]})
        elif match := re.fullmatch(r"/qa/([0-9a-f-]+)", self.path):
            with self.server.lock:
                received = match[1] in self.server.gates
            self.respond(200, {"received": received})
        else:
            self.respond(404, {"error": "unknown route"})

    def do_POST(self):
        if re.fullmatch(r"/qa-anthropic/[0-9a-f-]+/v1/messages", self.path):
            if not self.anthropic_headers_valid():
                self.respond(401, {"error": "incorrect Anthropic headers"})
                return
            request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            blocks = request["messages"][-1]["content"]
            assert len(blocks) == 1 and blocks[0]["type"] == "text" and "QA summary" in blocks[0]["text"]
            assert request["model"] == "ios-qa-anthropic" and "rainy-street.jpg" not in json.dumps(request)
            proposal = {
                "intentUnderstanding": "Lift midtones.",
                "summary": "Lift exposure",
                "operations": [{"op": "set", "id": "light.exposure", "value": 0.25, "reason": "Lift midtones"}],
            }
            print("Anthropic proposal: text only with synthetic key", flush=True)
            self.respond(200, {"content": [{"type": "text", "text": json.dumps(proposal)}]})
            return
        if match := re.fullmatch(r"/qa/([0-9a-f-]+)/release", self.path):
            with self.server.lock:
                gate = self.server.gates.get(match[1])
            if gate is None:
                self.respond(404, {"error": "unknown gate"})
            else:
                gate.set()
                self.respond(200, {"released": True})
            return
        byok = re.fullmatch(r"/qa-byok/[0-9a-f-]+/v1/chat/completions", self.path)
        if byok:
            if self.headers.get("Authorization") != "Bearer synthetic-ios-qa-key":
                self.respond(401, {"error": "incorrect bearer header"})
                return
        elif self.path != "/v1/chat/completions":
            self.respond(404, {"error": "unknown route"})
            return
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if byok:
            assert request["model"] == "ios-qa-byok"
            assert "synthetic-ios-qa-key" not in json.dumps(request)
            print("Chat Completions: private bearer header verified", flush=True)
        body = request["messages"][-1]["content"]
        if isinstance(body, str):
            assert "data:image/" not in body
            prompt = body.removeprefix("User request: ").partition("\n")[0]
            if prompt == "QA catalog EXIF artist QA-Test":
                assert all(marker not in json.dumps(request) for marker in ("private-mask", "private-look", "rainy-street.jpg"))
                proposal = catalog_proposal(request["messages"][0]["content"])
                print(f"catalog: {len(proposal['operations'])} controls", flush=True)
                self.respond(200, {"choices": [{"message": {"content": json.dumps(proposal)}}]})
                return
            if case := self.server.quality_cases.get(prompt):
                assert request["temperature"] == 0.1 and request["model"] == "ios-qa"
                assert "Photo statistics & diagnoses: " in body and "rainy-street.jpg" not in body
                proposal = quality_proposal(case)
                print(f"quality summary: {case['id']}, no image", flush=True)
                self.respond(200, {"choices": [{"message": {"content": json.dumps(proposal)}}]})
                return
            if match := re.search(r"QA recovery (401|408|429|503|504|invalid) ([0-9a-f-]+)", body):
                status, ticket = match.groups()
                with self.server.lock:
                    first = ticket not in self.server.failed_once
                    self.server.failed_once.add(ticket)
                if status in ("408", "504"):
                    assert request.get("stream") is True
                if first:
                    if status == "invalid":
                        self.respond(200, {"choices": [{"message": {"content": "fixture: no usable plan"}}]})
                    else:
                        self.respond(int(status), {"error": {"message": "upstream diagnostic marker"}})
                    return
            elif match := re.search(r"QA hold ([0-9a-f-]+)", body):
                gate = Event()
                key = match[1]
                with self.server.lock:
                    self.server.gates[key] = gate
                try:
                    if not gate.wait(timeout=20):
                        self.respond(504, {"error": "fixture gate expired"})
                        return
                finally:
                    with self.server.lock:
                        self.server.gates.pop(key, None)
            else:
                assert "QA summary" in body
            print("summary: text and statistics, no image", flush=True)
        elif "QA preview deadline" in body[0]["text"]:
            assert len(body) == 2
            # Both responses outlast the normal 60 s deadline.
            assert request.get("stream") is True
            print("deadline: preview present, streaming", flush=True)
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            def emit(delta):
                event = {"choices": [{"delta": delta}]}
                self.wfile.write(("data: " + json.dumps(event) + "\n\n").encode())
                self.wfile.flush()
            try:
                emit({"reasoning_content": "private reasoning sentinel"})
                emit({"content": '{"intentUnderstanding":"保留云层'})
                Event().wait(62)
                emit({"content": '细节","operations":[{"op":"set","id":"light.exposure","value":0.25}]}'})
                self.wfile.write(b"data: [DONE]\n\n")
            except (ConnectionResetError, BrokenPipeError):
                pass
            return
        elif match := re.search(r"QA reference ([23])", body[0]["text"]):
            count = int(match[1])
            assert len(body) == count + 1
            assert "Reference evidence" in body[0]["text"]
            assert ("Image 2 = BEFORE" if count == 3 else "Image 2 = FINISHED") in request["messages"][0]["content"]
            for part in body[1:]:
                prefix, encoded = part["image_url"]["url"].split(",", 1)
                image = base64.b64decode(encoded, validate=True)
                assert prefix == "data:image/jpeg;base64" and image.startswith(b"\xff\xd8") and b"Exif\x00\x00" not in image
            assert '"directions"' in request["messages"][0]["content"]
            print(f"reference: {count} JPEGs, no EXIF", flush=True)
            if "advice only" in body[0]["text"]:
                proposal = {"intentUnderstanding": "Retain highlight texture.", "operations": [], "directions": [
                    {"id": "light.highlights", "direction": "decrease", "reason": "Protect bright clouds."}
                ]}
                self.respond(200, {"choices": [{"message": {"content": json.dumps(proposal)}}]})
                return
        else:
            assert len(body) == 2 and "QA preview" in body[0]["text"]
            prefix, encoded = body[1]["image_url"]["url"].split(",", 1)
            image = base64.b64decode(encoded, validate=True)
            assert prefix == "data:image/jpeg;base64" and image.startswith(b"\xff\xd8") and b"Exif\x00\x00" not in image
            print("preview: one JPEG, no EXIF", flush=True)
        assert "rainy-street.jpg" not in json.dumps(request)
        proposal = {
            "intentUnderstanding": "Keep the highlight detail while brightening the photo.",
            "summary": "Lift exposure gently",
            "operations": [{"op": "set", "id": "light.exposure", "value": 0.25, "reason": "Lift midtones"}],
        }
        self.respond(200, {"choices": [{"message": {"content": json.dumps(proposal)}}]})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=0)
    args = parser.parse_args()
    with ProviderServer(args.port) as server:
        print(f"http://127.0.0.1:{server.server_port}/v1", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
