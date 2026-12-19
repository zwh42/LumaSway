#!/usr/bin/env python3
"""Verify LumaSway's supported AI connections and external-host policy advisories.

Checks structural schema invariants, HTTPS security rules, bilingual metadata, OAuth
configuration completeness, and review freshness for `knowledge/provider-catalog.json`.
Optional `--check-live` probes public endpoint reachability (TLS/HTTP handshake only;
no credentials or user data are sent).
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import pathlib
import sys
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG_PATH = ROOT / "knowledge" / "provider-catalog.json"

ALLOWED_CATEGORIES = {"offline", "openPlatformApi", "local", "codingPlan"}
ALLOWED_PROTOCOLS = {"offlineMock", "openAiChatCompletions", "anthropicMessages"}
ALLOWED_AUTH_METHODS = {"none", "apiKey", "apiKeyOrPkceBrowser", "apiKeyOrDeviceCode"}
PLAN_ENDPOINTS = {
    "minimax-plan": ("https://api.minimax.cn/v1", "MiniMax-M4", True),
    "minimax-plan-global": ("https://api.minimax.io/v1", "MiniMax-M4", True),
    "kimi-plan": ("https://api.kimi.com/coding/v1", "k3", True),
    "kimi-plan-global": ("https://api.kimi.ai/coding/v1", "k3", True),
    "ark-coding": ("https://ark.cn-beijing.volces.com/api/coding/v3", "doubao-seed-2.1-lite", True),
    "ark-plan": ("https://ark.cn-beijing.volces.com/api/plan/v3", "doubao-seed-2.1-lite", True),
    "tencent-plan": ("https://tokenhub.tencentmaas.com/plan/v3", "tc-code-latest", False),
    "qianfan-plan": ("https://qianfan.baidubce.com/v2/tokenplan/personal", "glm-5.3", False),
    "step-plan": ("https://api.stepfun.com/step_plan/v1", "step-3.7-flash", True),
    "opencode-go": ("https://opencode.ai/inference/go/openai/v1", "kimi-k3", True),
}
REVIEWED_IDS = {
    *PLAN_ENDPOINTS,
    "huggingface", "vercel", "opencode",
    "mock", "openrouter", "glm", "deepseek", "minimax", "kimi", "kimi-global",
    "openai", "anthropic", "gemini", "siliconflow", "groq", "xai", "ollama",
    "lmstudio", "custom", "custom-anthropic",
    "zai", "minimax-global", "siliconflow-global", "bailian", "bailian-sg", "volcengine",
    "hunyuan", "qianfan", "mistral", "together", "fireworks", "cerebras",
}
RETIRED_IDS = {
    "chatgpt-codex", "github-copilot", "kimi-code", "kimi-code-global", "qwen-oauth",
    "glm-coding", "zai-coding", "minimax-coding", "minimax-coding-global",
    "bailian-coding", "bailian-coding-global", "volcengine-coding",
}
ADVISORY_FIELDS = {
    "id", "vendor", "title", "policyStatus", "reason", "recommendedProfile",
    "recommendedMode", "lastVerified",
}


def is_valid_iso_date(raw: str) -> bool:
    try:
        dt.date.fromisoformat(raw)
        return True
    except (TypeError, ValueError):
        return False


def is_safe_url(url: str, allow_local: bool = False) -> bool:
    if not isinstance(url, str):
        return False
    if allow_local and url == "offline://mock":
        return True
    try:
        parsed = urllib.parse.urlsplit(url)
        if not parsed.hostname or parsed.username is not None or parsed.password is not None:
            return False
        if parsed.query or parsed.fragment:
            return False
        return parsed.scheme == "https" or (
            allow_local and parsed.scheme == "http"
            and parsed.hostname in {"127.0.0.1", "localhost", "::1"}
        )
    except ValueError:
        return False


def verify_catalog(check_live: bool = False) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []

    if not CATALOG_PATH.exists():
        return [f"missing catalog file: {CATALOG_PATH.relative_to(ROOT)}"], warnings

    try:
        data = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        return [f"invalid JSON in {CATALOG_PATH.relative_to(ROOT)}: {exc}"], warnings

    if data.get("schemaVersion") != 1:
        errors.append(f"unexpected schemaVersion: {data.get('schemaVersion')}")

    last_reviewed = data.get("lastReviewed", "")
    if not is_valid_iso_date(last_reviewed):
        errors.append(f"invalid lastReviewed ISO date: {last_reviewed!r}")

    policy = data.get("maintenancePolicy") or {}
    cadence = int(policy.get("reviewCadenceDays", 30))
    for doc_key in ("guideEn", "guideZhCn", "verificationScript", "singleSourceOfTruth"):
        rel = policy.get(doc_key)
        if not rel or not (ROOT / rel).exists():
            errors.append(f"maintenancePolicy.{doc_key} points to missing file: {rel!r}")

    providers = data.get("providers")
    if not isinstance(providers, list) or not providers:
        errors.append("providers must be a non-empty array")
        return errors, warnings

    mainland = data.get("mainlandIosProfiles")
    if (not isinstance(mainland, list) or not mainland or not all(isinstance(k, str) for k in mainland)
            or len(set(mainland)) != len(mainland)):
        errors.append("mainlandIosProfiles must list distinct provider IDs")
    else:
        for profile in mainland:
            item = next((p for p in providers if p.get("id") == profile), {})
            if (item.get("region") != "cn" or item.get("category") != "openPlatformApi"
                    or item.get("authMethod") != "apiKey" or item.get("policyStatus") != "official"
                    or item.get("oauth") or not item.get("defaultModel")
                    or not is_safe_url(item.get("baseUrl", ""))):
                errors.append(f"invalid mainland iOS API preset: {profile}")

    restricted = data.get("restrictedBaseUrls")
    if (
        not isinstance(restricted, list)
        or not all(is_safe_url(url) for url in restricted)
        or len(set(restricted)) != len(restricted)
        or not {
            "https://chatgpt.com/backend-api/codex", "https://api.githubcopilot.com",
            "https://portal.qwen.ai/v1", "https://open.bigmodel.cn/api/coding/paas/v4",
            "https://api.z.ai/api/coding/paas/v4", "https://api.minimaxi.com/anthropic",
            "https://api.minimax.cn/anthropic", "https://api.minimax.io/anthropic",
            "https://coding.dashscope.aliyuncs.com/v1", "https://coding-intl.dashscope.aliyuncs.com/v1",
        }.issubset(restricted)
    ):
        errors.append("restrictedBaseUrls must cover the retired HTTPS endpoints")
        restricted = []

    seen_ids: set[str] = set()
    for p in providers:
        pid = p.get("id", "")
        if not pid or pid in seen_ids:
            errors.append(f"missing or duplicate provider id: {pid!r}")
            continue
        seen_ids.add(pid)

        for field in ("displayName", "policyNote"):
            loc = p.get(field)
            if not isinstance(loc, dict) or not loc.get("en") or not loc.get("zhCn"):
                errors.append(f"provider `{pid}` missing bilingual {field}.en / {field}.zhCn")

        cat = p.get("category")
        if cat not in ALLOWED_CATEGORIES:
            errors.append(f"provider `{pid}` has invalid category: {cat!r}")

        proto = p.get("protocol")
        if proto not in ALLOWED_PROTOCOLS:
            errors.append(f"provider `{pid}` has invalid protocol: {proto!r}")

        if "anthropicBearerAuth" in p:
            if not isinstance(p["anthropicBearerAuth"], bool):
                errors.append(f"provider `{pid}` anthropicBearerAuth must be boolean")
            elif p["anthropicBearerAuth"] and proto != "anthropicMessages":
                errors.append(
                    f"provider `{pid}` sets anthropicBearerAuth=true on non-Anthropic protocol {proto!r}"
                )

        auth_method = p.get("authMethod")
        if auth_method not in ALLOWED_AUTH_METHODS:
            errors.append(f"provider `{pid}` has invalid authMethod: {auth_method!r}")

        pstatus = p.get("policyStatus")
        if pstatus != "official":
            errors.append(f"provider `{pid}` has invalid policyStatus: {pstatus!r}")

        base_url = p.get("baseUrl", "")
        gateways = {
            "huggingface": ("https://router.huggingface.co/v1", "HF_TOKEN", []),
            "vercel": ("https://ai-gateway.vercel.sh/v1", "AI_GATEWAY_API_KEY", ["VERCEL_OIDC_TOKEN"]),
            "opencode": ("https://opencode.ai/inference/openai/v1", "OPENCODE_API_KEY", []),
        }
        if pid in gateways and (base_url, p.get("envVar"), p.get("altEnvVars")) != gateways[pid]:
            errors.append(f"unexpected gateway credential binding for {pid}")
        if cat == "codingPlan" or pid in PLAN_ENDPOINTS:
            if (cat != "codingPlan" or proto != "openAiChatCompletions" or auth_method != "apiKey"
                    or (base_url, p.get("defaultModel"), p.get("supportsVision")) != PLAN_ENDPOINTS.get(pid)
                    or p.get("envVar") or p.get("altEnvVars") or p.get("offline")):
                errors.append(f"unexpected interactive plan binding for {pid}")
        if base_url in restricted:
            errors.append(f"provider `{pid}` points to a retired endpoint")
        if pid not in {"custom", "custom-anthropic"} and not base_url:
            errors.append(f"provider `{pid}` lacks its reviewed base URL")
        if base_url and not is_safe_url(base_url, allow_local=bool(p.get("offline"))):
            errors.append(f"provider `{pid}` uses non-HTTPS remote baseUrl: {base_url!r}")

        verified = p.get("lastVerified", "")
        if not is_valid_iso_date(verified):
            errors.append(f"provider `{pid}` has invalid lastVerified date: {verified!r}")
        else:
            age_days = (dt.date.today() - dt.date.fromisoformat(verified)).days
            if age_days > cadence:
                warnings.append(
                    f"provider `{pid}` lastVerified={verified} is {age_days}d old (> {cadence}d cadence)"
                )

        oauth = p.get("oauth")
        if pid == "openrouter":
            if auth_method != "apiKeyOrPkceBrowser" or not isinstance(oauth, dict):
                errors.append("OpenRouter requires the reviewed browser PKCE configuration")
            elif (
                oauth.get("authorizeUrl") != "https://openrouter.ai/auth"
                or oauth.get("tokenUrl") != "https://openrouter.ai/api/v1/auth/keys"
                or oauth.get("tokenExchangeKind") != "openRouterPkceKey"
                or oauth.get("clientId") != "lumasway-pkce"
                or set(oauth) - {"authorizeUrl", "tokenUrl", "tokenExchangeKind", "clientId", "scopes", "extraAuthorizeParams"}
                or oauth.get("extraAuthorizeParams") != {"key_label": "LumaSway", "limit": "5", "expiration": "30-days"}
                or oauth.get("scopes")
            ):
                errors.append("unexpected OpenRouter OAuth configuration")
        elif pid == "huggingface":
            expected = {"clientId": "", "deviceCodeUrl": "https://huggingface.co/oauth/device",
                        "tokenUrl": "https://huggingface.co/oauth/token", "scopes": ["inference-api"],
                        "tokenExchangeKind": "standardOAuth"}
            if auth_method != "apiKeyOrDeviceCode" or oauth != expected:
                errors.append("unexpected Hugging Face device OAuth configuration")
        elif oauth is not None or auth_method in {"apiKeyOrPkceBrowser", "apiKeyOrDeviceCode"}:
            errors.append(f"provider `{pid}` lacks approval for OAuth")
        if p.get("visionHeaders") or (p.get("extraHeaders") and (
            pid != "openrouter" or set(p["extraHeaders"]) - {"HTTP-Referer", "X-Title"}
        )):
            errors.append(f"provider `{pid}` uses unreviewed client headers")

        docs_url = p.get("docsUrl", "")
        if docs_url and not docs_url.startswith(("http://", "https://")):
            if not (ROOT / docs_url).exists():
                errors.append(f"provider `{pid}` docsUrl relative path missing: {docs_url!r}")

    if seen_ids != REVIEWED_IDS:
        errors.append(f"review required for changed provider IDs: {sorted(seen_ids ^ REVIEWED_IDS)}")

    advisories = data.get("advisories", [])
    if not isinstance(advisories, list) or not advisories:
        errors.append("advisories must document external-agent-only subscription policies")
    else:
        advisory_ids: set[str] = set()
        for adv in advisories:
            aid = adv.get("id", "")
            if not aid or aid.lower() in seen_ids | advisory_ids:
                errors.append(f"missing, duplicate or selectable advisory ID: {aid!r}")
            advisory_ids.add(aid.lower())
            if adv.get("policyStatus") != "externalAgentOnly" or adv.get("recommendedMode") != "mcp":
                errors.append(f"advisory `{aid}` must be external-agent guidance only")
            if set(adv) - ADVISORY_FIELDS:
                errors.append(f"advisory `{aid}` must contain only non-connection metadata")
            for field in ("title", "reason"):
                loc = adv.get(field)
                if not isinstance(loc, dict) or not loc.get("en") or not loc.get("zhCn"):
                    errors.append(f"advisory `{aid}` missing bilingual {field}")
            rec = adv.get("recommendedProfile", "")
            if rec not in seen_ids:
                errors.append(f"advisory `{aid}` references unknown recommendedProfile `{rec}`")
            if not is_valid_iso_date(adv.get("lastVerified", "")):
                errors.append(f"advisory `{aid}` has invalid lastVerified")

        if missing := RETIRED_IDS - advisory_ids:
            errors.append(f"missing advisories for retired connections: {sorted(missing)}")

    if errors:
        return errors, warnings

    if check_live:
        for p in providers:
            if p.get("offline") or not p.get("baseUrl"):
                continue
            url = p["baseUrl"]
            req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "LumaSway-Catalog-Check/1.0"})
            try:
                with urllib.request.urlopen(req, timeout=8) as resp:
                    print(f"[live] {p['id']:24s} -> HTTP {resp.status} ({url})")
            except urllib.error.HTTPError as exc:
                # 401/403/404/405 still confirm DNS + TLS + server reachability without credentials.
                print(f"[live] {p['id']:24s} -> HTTP {exc.code} ({url})")
            except Exception as exc:
                warnings.append(f"live probe unreachable for `{p['id']}` ({url}): {exc}")

    print(
        f"[ok] provider-catalog.json verified: {len(providers)} providers, "
        f"{len(advisories)} advisories (catalogVersion={data.get('catalogVersion')})"
    )
    return errors, warnings


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify knowledge/provider-catalog.json")
    parser.add_argument(
        "--check-live",
        action="store_true",
        help="Probe public endpoint TLS/HTTP reachability without sending credentials.",
    )
    args = parser.parse_args()

    errors, warnings = verify_catalog(check_live=args.check_live)
    for w in warnings:
        print(f"[WARN] {w}", file=sys.stderr)
    if errors:
        for e in errors:
            print(f"[FAIL] {e}", file=sys.stderr)
        return 1
    print("[PASS] Provider catalog verification succeeded.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
