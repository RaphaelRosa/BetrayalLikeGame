#!/usr/bin/env python3
"""
stdio<->HTTP bridge for the godot_devkit MCP server (a port of RaptorDevkit's
raptor_devkit_bridge.py, simplified by MCP revision 2026-07-28: the protocol
is stateless, so there is no session id to track and no DELETE on shutdown).

Reads line-delimited JSON-RPC 2.0 from stdin, POSTs each message to the
devkit endpoint (default http://127.0.0.1:3981/mcp), writes one compact JSON
response per line to stdout.

The transport headers are synthesized HERE from the message body — stdio has
no headers, HTTP requires them: a message whose params._meta carries
io.modelcontextprotocol/protocolVersion is modern and gets
MCP-Protocol-Version / Mcp-Method / Mcp-Name; a legacy message (initialize
handshake era) is posted without a version header and the dual-era server
answers it with legacy semantics.

Launched by Claude Code via .mcp.json — it starts even when the game isn't
running. While the game is offline, requests return a structured JSON-RPC
error; as soon as a devkit instance is back on the port, the next call goes
through. Zero dependencies — stdlib only. Python 3.9+.
"""
from __future__ import annotations

import json
import os
import sys
import time
from urllib import request, error

ENDPOINT = os.environ.get("GODOT_DEVKIT_MCP_URL", "http://127.0.0.1:3981/mcp")
TIMEOUT_SECONDS = float(os.environ.get("GODOT_DEVKIT_MCP_TIMEOUT", "60"))
# The very first request retries briefly so a just-launched game has time to
# open its port. Subsequent requests fail fast.
COLD_START_RETRY_SECONDS = float(os.environ.get("GODOT_DEVKIT_MCP_COLD_START", "5"))
COLD_START_INTERVAL = 0.5

_first_request_done = False


def _log(msg: str) -> None:
    try:
        sys.stderr.write(f"[godot-devkit-bridge] {msg}\n")
        sys.stderr.flush()
    except Exception:
        pass


def _headers_for(parsed) -> dict:
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if not isinstance(parsed, dict):
        return headers
    meta = parsed.get("params", {}).get("_meta", {}) if isinstance(parsed.get("params"), dict) else {}
    version = meta.get("io.modelcontextprotocol/protocolVersion")
    if version:
        headers["MCP-Protocol-Version"] = str(version)
        headers["Mcp-Method"] = str(parsed.get("method", ""))
        if parsed.get("method") == "tools/call":
            name = parsed.get("params", {}).get("name", "")
            if name:
                headers["Mcp-Name"] = str(name)
    return headers


def _post(payload: bytes, headers: dict) -> tuple[int, str, str | None]:
    req = request.Request(ENDPOINT, data=payload, headers=headers, method="POST")
    try:
        with request.urlopen(req, timeout=TIMEOUT_SECONDS) as resp:
            return resp.status, resp.read().decode("utf-8"), None
    except error.HTTPError as e:
        try:
            body = e.read().decode("utf-8", errors="replace")
        except Exception:
            body = ""
        return e.code, body, None
    except (error.URLError, ConnectionError, TimeoutError, OSError) as e:
        return 0, "", str(e)


def _post_with_cold_start(payload: bytes, headers: dict) -> tuple[int, str, str | None]:
    global _first_request_done
    if _first_request_done:
        return _post(payload, headers)
    deadline = time.monotonic() + COLD_START_RETRY_SECONDS
    last = (0, "", "no attempt")
    while True:
        last = _post(payload, headers)
        if last[0] != 0 or last[2] is None:
            break
        if time.monotonic() >= deadline:
            break
        time.sleep(COLD_START_INTERVAL)
    _first_request_done = True
    return last


def _is_notification(msg) -> bool:
    return isinstance(msg, dict) and ("id" not in msg or msg.get("id") is None)


def _all_notifications(parsed) -> bool:
    if isinstance(parsed, list):
        return all(_is_notification(m) for m in parsed)
    return _is_notification(parsed)


def _extract_id(parsed):
    if isinstance(parsed, dict):
        return parsed.get("id")
    if isinstance(parsed, list):
        for m in parsed:
            if isinstance(m, dict) and "id" in m:
                return m.get("id")
    return None


def _jsonrpc_error(request_id, code: int, message: str) -> str:
    return json.dumps(
        {"jsonrpc": "2.0", "id": request_id, "error": {"code": code, "message": message}},
        ensure_ascii=False,
    )


def _handle_line(line: str) -> str | None:
    try:
        parsed = json.loads(line)
    except json.JSONDecodeError:
        return _jsonrpc_error(None, -32700, "Parse error")

    status, body, transport_err = _post_with_cold_start(line.encode("utf-8"), _headers_for(parsed))

    if status == 0:
        if _all_notifications(parsed):
            return None
        return _jsonrpc_error(
            _extract_id(parsed),
            -32001,
            f"godot-devkit not reachable at {ENDPOINT}. Launch the game with --devkit "
            f"(e.g. $GODOT --path . -- --devkit) and retry. (transport: {transport_err})",
        )

    if _all_notifications(parsed) and not body.strip():
        return None

    # One JSON message per line on stdio — compact whatever came back.
    try:
        return json.dumps(json.loads(body), ensure_ascii=False, separators=(",", ":"))
    except (json.JSONDecodeError, ValueError):
        return body.replace("\r", "").replace("\n", " ")


def main() -> int:
    # Pin UTF-8 + unix newlines: Windows stdout defaults to cp1252, which
    # raises on non-ASCII in tool descriptions and kills the bridge mid-stream.
    try:
        sys.stdout.reconfigure(encoding="utf-8", newline="\n", line_buffering=True)
        sys.stdin.reconfigure(encoding="utf-8", newline="\n")
    except AttributeError:
        pass

    _log(f"bridge starting, endpoint={ENDPOINT}")
    try:
        for raw_line in sys.stdin:
            line = raw_line.strip()
            if not line:
                continue
            response = _handle_line(line)
            if response is not None:
                sys.stdout.write(response + "\n")
                sys.stdout.flush()
    except KeyboardInterrupt:
        pass
    _log("bridge shutting down")
    return 0


if __name__ == "__main__":
    sys.exit(main())
