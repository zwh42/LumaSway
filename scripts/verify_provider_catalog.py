#!/usr/bin/env python3
"""Verify LumaSway's single-source AI provider, Coding Plan, and OAuth catalog.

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
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG_PATH = ROOT / "knowledge" / "provider-catalog.json"

ALLOWED_CATEGORIES = {
    "offline",
    "openPlatformApi",
    "codingPlan",
    "webSubscriptionOAuth",
    "local",
}
ALLOWED_PROTOCOLS = {
    "offlineMock",
    "openAiChatCompletions",
    "openAiCodexResponses",
    "anthropicMessages",
}
ALLOWED_AUTH_METHODS = {
    "none",
    "apiKey",
    "oauthPkceBrowser",
    "oauthDeviceCode",
    "apiKeyOrDeviceCode",
    "apiKeyOrPkceBrowser",
}
ALLOWED_EXCHANGE_KINDS = {
    "standardOAuth",
    "openRouterPkceKey",
    "githubCopilotSession",
}
ALLOWED_POLICY_STATUSES = {
    "official",
    "communityOAuth",
    "externalAgentOnly",
}
REQUIRED_LEGACY_IDS = {
    "mock",
    "glm",
    "deepseek",
    "minimax",
    "kimi",
    "openai",
    "openrouter",
    "ollama",
    "custom",
}


def is_valid_iso_date(raw: str) -> bool:
    try:
        dt.date.fromisoformat(raw)
        return True
    except ValueError:
        return False


def is_safe_url(url: str, allow_local: bool = False) -> bool:
    if url.startswith("https://"):
        return True
    if allow_local and (
        url.startswith("http://127.0.0.1")
        or url.startswith("http://localhost")
        or url.startswith("offline://")
    ):
        return True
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
        if pstatus not in ALLOWED_POLICY_STATUSES:
            errors.append(f"provider `{pid}` has invalid policyStatus: {pstatus!r}")

        base_url = p.get("baseUrl", "")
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
        needs_browser = auth_method in {"oauthPkceBrowser", "apiKeyOrPkceBrowser"}
        needs_device = auth_method in {"oauthDeviceCode", "apiKeyOrDeviceCode"}
        if needs_browser or needs_device:
            if not isinstance(oauth, dict):
                errors.append(f"provider `{pid}` requires oauth object for authMethod={auth_method}")
            else:
                if not oauth.get("clientId"):
                    errors.append(f"provider `{pid}` oauth.clientId is empty")
                tok_url = oauth.get("tokenUrl", "")
                if not is_safe_url(tok_url):
                    errors.append(f"provider `{pid}` oauth.tokenUrl must be HTTPS: {tok_url!r}")
                if needs_browser and not is_safe_url(oauth.get("authorizeUrl", "")):
                    errors.append(f"provider `{pid}` oauth.authorizeUrl must be HTTPS")
                if needs_device and not is_safe_url(oauth.get("deviceCodeUrl", "")):
                    errors.append(f"provider `{pid}` oauth.deviceCodeUrl must be HTTPS")
                if oauth.get("tokenExchangeKind") not in ALLOWED_EXCHANGE_KINDS:
                    errors.append(
                        f"provider `{pid}` invalid tokenExchangeKind: {oauth.get('tokenExchangeKind')!r}"
                    )

        docs_url = p.get("docsUrl", "")
        if docs_url and not docs_url.startswith(("http://", "https://")):
            if not (ROOT / docs_url).exists():
                errors.append(f"provider `{pid}` docsUrl relative path missing: {docs_url!r}")

    missing_legacy = sorted(REQUIRED_LEGACY_IDS - seen_ids)
    if missing_legacy:
        errors.append(f"missing backwards-compatible legacy provider IDs: {missing_legacy}")

    advisories = data.get("advisories", [])
    if not isinstance(advisories, list) or not advisories:
        errors.append("advisories must document external-agent-only subscription policies")
    else:
        for adv in advisories:
            aid = adv.get("id", "")
            for field in ("title", "reason"):
                loc = adv.get(field)
                if not isinstance(loc, dict) or not loc.get("en") or not loc.get("zhCn"):
                    errors.append(f"advisory `{aid}` missing bilingual {field}")
            rec = adv.get("recommendedProfile", "")
            if rec and rec not in seen_ids:
                errors.append(f"advisory `{aid}` references unknown recommendedProfile `{rec}`")
            if not is_valid_iso_date(adv.get("lastVerified", "")):
                errors.append(f"advisory `{aid}` has invalid lastVerified")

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
