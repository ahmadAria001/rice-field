#!/usr/bin/env python3
"""Build compact InferHub publisher analytics from the official management API."""
import datetime as dt
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import socket

BASE = "https://inferhub.dev/api"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "quickshell" / "inferhub-analytics.json"
last_request_at = 0.0


def api(key, path, query):
    global last_request_at
    wait = 2.1 - (time.monotonic() - last_request_at)
    if wait > 0:
        time.sleep(wait)
    url = f"{BASE}/{path}?{urllib.parse.urlencode(query)}"
    req = urllib.request.Request(url, headers={
        "Authorization": f"Bearer {key}",
        "Accept": "application/json",
        "User-Agent": "curl/8.0",
    })
    for attempt in range(3):
        last_request_at = time.monotonic()
        try:
            with urllib.request.urlopen(req, timeout=20) as response:
                return json.load(response)
        except urllib.error.HTTPError as exc:
            if exc.code != 429 or attempt == 2:
                raise
            time.sleep(min(60, max(1, int(exc.headers.get("Retry-After", "2")))))
        except (urllib.error.URLError, TimeoutError, socket.timeout) as exc:
            if attempt == 2:
                raise exc
            time.sleep(2 ** attempt)


def cached():
    try:
        return json.loads(CACHE.read_text())
    except (OSError, ValueError):
        return {"months": {}}


def load_key():
    result = subprocess.run(
        ["pakai", "config", "get", "provider.inferhub.key", "--raw"],
        capture_output=True, text=True, timeout=5, check=False,
    )
    if result.returncode != 0:
        return ""
    return result.stdout.strip().split("=", 1)[-1].strip().strip('"')


def month_bounds(month):
    year, number = map(int, month.split("-"))
    start = dt.datetime(year, number, 1).astimezone().date()
    if number == 12:
        end = dt.date(year + 1, 1, 1)
    else:
        end = dt.date(year, number + 1, 1)
    return start, end


def fetch_month(key, month):
    start, end = month_bounds(month)
    days = {}
    page = 1
    while True:
        result = api(key, "publisher/earnings/ledger", {"page": page, "pageSize": 100})
        rows = result.get("rows", [])
        oldest = None
        for row in rows:
            try:
                stamp = dt.datetime.fromisoformat(row["created_at"].replace("Z", "+00:00"))
                local_day = stamp.astimezone().date()
            except (KeyError, ValueError, TypeError):
                continue
            oldest = local_day if oldest is None else min(oldest, local_day)
            if not start <= local_day < end or row.get("reason") != "usage" or row.get("direction") != "credit":
                continue
            day = days.setdefault(local_day.isoformat(), {"earnings": 0.0, "requests": 0, "tokens": 0, "models": {}})
            amount = float(row.get("amount_usdc") or 0)
            model_name = row.get("model") or "Unknown model"
            tokens = (row.get("prompt_tokens") or 0) + (row.get("completion_tokens") or 0)
            model = day["models"].setdefault(model_name, {"earnings": 0.0, "requests": 0, "tokens": 0})
            day["earnings"] += amount
            day["requests"] += 1
            day["tokens"] += tokens
            model["earnings"] += amount
            model["requests"] += 1
            model["tokens"] += tokens
        if not result.get("hasMore") or not rows or (oldest is not None and oldest < start):
            break
        page += 1
    providers = []
    upstreams = set()
    prefixes = {}
    providers_by_upstream = {}
    page = 1
    while True:
        result = api(key, "publisher/providers", {"page": page, "pageSize": 100})
        for row in result.get("rows", []):
            upstreams.add(row.get("upstreamSlug"))
            prefixes[row.get("upstreamSlug")] = row.get("upstreamPrefix", row.get("upstreamSlug", ""))
            providers_by_upstream[row.get("upstreamSlug")] = providers_by_upstream.get(row.get("upstreamSlug"), 0) + int(row.get("enabled", False))
            providers.append({k: row.get(k) for k in ("displayName", "upstreamLabel", "upstreamPrefix", "enabled", "apiKeyCheckStatus", "earningsLifetimeUsdc", "modelCount", "enabledModelCount")})
        if page * result.get("pageSize", 100) >= result.get("total", 0):
            break
        page += 1
    models = []
    for upstream in sorted(slug for slug in upstreams if slug):
        result = api(key, f"publisher/upstreams/{urllib.parse.quote(upstream, safe='')}/asks", {})
        for row in result.get("asks", []):
            if row.get("enabledProviderCount", 0) == 0:
                continue
            models.append({
                "id": f"{prefixes[upstream]}/{row.get('upstreamModelId', '')}",
                "requests": row.get("totalTokenRequests", 0),
                "inputTokens": row.get("totalPromptTokens", 0),
                "outputTokens": row.get("totalCompletionTokens", 0),
                "providers": providers_by_upstream.get(upstream, 0),
            })
    models.sort(key=lambda model: model["requests"], reverse=True)
    return {"fetchedAt": int(time.time()), "days": days, "providers": providers, "models": models}


def main():
    month = sys.argv[1] if len(sys.argv) > 1 else dt.date.today().strftime("%Y-%m")
    force = len(sys.argv) > 2 and sys.argv[2] == "refresh"
    data = cached()
    record = data["months"].get(month)
    if record and not force and time.time() - record.get("fetchedAt", 0) < 900:
        print(json.dumps(record, separators=(",", ":")))
        return
    key = load_key()
    if not key:
        print(json.dumps({"error": "Inferhub key unavailable; configure it with pakai setup inferhub"}))
        return
    try:
        record = fetch_month(key, month)
    except urllib.error.HTTPError as exc:
        try:
            error_body = json.loads(exc.read().decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            error_body = {}
        if error_body.get("error_code") == 1010:
            message = "Inferhub blocked this client (Cloudflare 1010 browser_signature_banned)"
        elif exc.code in (401, 403):
            message = "Inferhub rejected this key or it lacks publisher analytics access"
        elif exc.code == 429:
            message = "Inferhub rate limit reached; try again shortly"
        else:
            message = f"Inferhub analytics unavailable (HTTP {exc.code})"
        print(json.dumps({"error": message}))
        return
    except (urllib.error.URLError, TimeoutError, ValueError, KeyError) as exc:
        # Never surface exception/request details that could include credentials.
        print(json.dumps({"error": f"Inferhub analytics unavailable ({type(exc).__name__})"}))
        return
    data["months"][month] = record
    data["months"] = dict(sorted(data["months"].items())[-12:])
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    tmp = CACHE.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, separators=(",", ":")))
    os.chmod(tmp, 0o600)
    tmp.replace(CACHE)
    print(json.dumps(record, separators=(",", ":")))


if __name__ == "__main__":
    main()
