extends RefCounted
## Minimal Streamable-HTTP MCP server over TCPServer: POST /mcp only, one
## JSON object per response (no SSE), Connection: close. Targets MCP revision
## 2026-07-28 (stateless) and is DUAL-ERA: a request carrying modern per-call
## `_meta` is served statelessly; a legacy `initialize` gets the handshake
## answer instead, no session minted (the spec's dual-era server shape).
##
## Statelessness is why HTTP fits this project: game instances die and restart
## constantly, and a fresh connection per request heals for free. The Python
## bridge (bridge/godot_devkit_bridge.py) turns Claude Code's stdio into these
## POSTs and synthesizes the required headers from the body.
##
## start(0) is test mode — no socket; tests drive handle_message() directly.

const PROTOCOL_MODERN := "2026-07-28"
const LEGACY_VERSIONS := ["2025-03-26", "2025-06-18", "2025-11-25"]
const SERVER_NAME := "godot-devkit"
const SERVER_VERSION := "0.1.0"
const MCP_PATH := "/mcp"
const TOOLS_LIST_TTL_MS := 3600000

const ERR_PARSE := -32700
const ERR_METHOD_NOT_FOUND := -32601
const ERR_INVALID_PARAMS := -32602
const ERR_INTERNAL := -32603
const ERR_HEADER_MISMATCH := -32020
const ERR_UNSUPPORTED_VERSION := -32022

var registry: RefCounted
var port := 0
var tool_timeout_seconds := 30.0
var instructions := "Call get_usage_guide first — it is the manual for this server."

var _tcp: TCPServer
var _connections: Array[Dictionary] = []


func start(listen_port: int) -> Error:
	port = listen_port
	registry.flush()
	if listen_port == 0:
		return OK
	_tcp = TCPServer.new()
	# Localhost only — the spec's DNS-rebinding guidance, and there is no
	# reason for a dev harness to listen wider.
	var err := _tcp.listen(listen_port, "127.0.0.1")
	if err != OK:
		_tcp = null
	return err


func stop() -> void:
	for conn in _connections:
		conn.peer.disconnect_from_host()
	_connections.clear()
	if _tcp != null:
		_tcp.stop()
		_tcp = null


func is_listening() -> bool:
	return _tcp != null


## Pump sockets. Called every frame (and every physics frame, so a paused or
## render-stalled game still answers).
func poll() -> void:
	if _tcp == null:
		return
	while _tcp.is_connection_available():
		var peer := _tcp.take_connection()
		if peer != null:
			_connections.append({
				"peer": peer,
				"buffer": PackedByteArray(),
				"started_msec": Time.get_ticks_msec(),
				"dispatched": false,
				"done": false,
			})
	var deadline_ms := int(tool_timeout_seconds * 1000.0)
	for conn in _connections:
		if conn.done:
			continue
		conn.peer.poll()
		var status: int = conn.peer.get_status()
		if status == StreamPeerTCP.STATUS_ERROR or status == StreamPeerTCP.STATUS_NONE:
			conn.done = true
			continue
		var available: int = conn.peer.get_available_bytes()
		if available > 0:
			var chunk: Array = conn.peer.get_data(available)
			if chunk[0] == OK:
				conn.buffer.append_array(chunk[1])
		if not conn.dispatched and _request_complete(conn.buffer):
			conn.dispatched = true
			_serve(conn)  # async; runs to completion on its own
		elif Time.get_ticks_msec() - conn.started_msec > deadline_ms:
			# A handler that never resumed, or a client that never finished its
			# request. Answer with a timeout error and abandon the connection —
			# a late coroutine result finds conn.done and is discarded.
			_write_response(conn, 500, _jsonrpc_error(null, ERR_INTERNAL,
				"tool execution exceeded %.0fs timeout" % tool_timeout_seconds))
	_connections = _connections.filter(func(c: Dictionary) -> bool: return not c.done)


static func _request_complete(buffer: PackedByteArray) -> bool:
	var text := buffer.get_string_from_utf8()
	var header_end := text.find("\r\n\r\n")
	if header_end < 0:
		return false
	var content_length := 0
	for line in text.substr(0, header_end).split("\r\n"):
		if line.to_lower().begins_with("content-length:"):
			content_length = int(line.substr(15).strip_edges())
	# Body length must be measured in BYTES, not characters.
	var header_bytes := text.substr(0, header_end + 4).to_utf8_buffer().size()
	return buffer.size() >= header_bytes + content_length


func _serve(conn: Dictionary) -> void:
	var text: String = conn.buffer.get_string_from_utf8()
	var header_end := text.find("\r\n\r\n")
	var head_lines := text.substr(0, header_end).split("\r\n")
	var request_line: PackedStringArray = head_lines[0].split(" ")
	var http_method := request_line[0] if request_line.size() > 0 else ""
	var path := String(request_line[1]).split("?")[0] if request_line.size() > 1 else ""
	var headers := {}
	for i in range(1, head_lines.size()):
		var sep := head_lines[i].find(":")
		if sep > 0:
			headers[head_lines[i].substr(0, sep).strip_edges().to_lower()] = \
				head_lines[i].substr(sep + 1).strip_edges()
	var header_bytes := text.substr(0, header_end + 4).to_utf8_buffer().size()
	var body: String = conn.buffer.slice(header_bytes).get_string_from_utf8()

	# Origin validation (DNS rebinding). Absent Origin is fine — the bridge
	# sends none.
	if headers.has("origin") and not _origin_ok(headers["origin"]):
		_write_response(conn, 403, _jsonrpc_error(null, ERR_INVALID_PARAMS, "forbidden origin"))
		return
	if path != MCP_PATH:
		_write_response(conn, 404, _jsonrpc_error(null, ERR_METHOD_NOT_FOUND, "unknown path %s" % path))
		return
	if http_method != "POST":
		# GET/DELETE belonged to the sessionful revisions; 405 per 2026-07-28.
		_write_response(conn, 405, _jsonrpc_error(null, ERR_METHOD_NOT_FOUND,
			"%s is not part of the stateless transport; POST %s" % [http_method, MCP_PATH]))
		return

	var parsed: Variant = JSON.parse_string(body)
	if parsed == null and body.strip_edges() != "null":
		_write_response(conn, 400, _jsonrpc_error(null, ERR_PARSE, "request body is not JSON"))
		return

	var validation := _validate_headers(headers, parsed)
	if not validation.is_empty():
		_write_response(conn, 400, validation)
		return

	var reply: Variant = await handle_message(parsed)
	if reply == null:
		_write_response(conn, 202, "")
	else:
		_write_response(conn, 200, JSON.stringify(reply))


## Header/body cross-validation, modern era only. A request without the
## MCP-Protocol-Version header is treated as a legacy-era client (the spec
## allows this) and skips validation — the initialize path answers it.
func _validate_headers(headers: Dictionary, parsed: Variant) -> String:
	if not headers.has("mcp-protocol-version"):
		return ""
	var version: String = headers["mcp-protocol-version"]
	var rid: Variant = _normalize_id(parsed.get("id")) if parsed is Dictionary else null
	if version != PROTOCOL_MODERN and not LEGACY_VERSIONS.has(version):
		return JSON.stringify({"jsonrpc": "2.0", "id": rid, "error": {
			"code": ERR_UNSUPPORTED_VERSION, "message": "Unsupported protocol version",
			"data": {"supported": [PROTOCOL_MODERN] + LEGACY_VERSIONS, "requested": version}}})
	if version != PROTOCOL_MODERN:
		return ""  # legacy version named in the header: legacy semantics, no header contract
	if not (parsed is Dictionary):
		return ""
	var meta_version: Variant = _meta_of(parsed).get("io.modelcontextprotocol/protocolVersion")
	if meta_version != null and String(meta_version) != version:
		return _header_mismatch(rid, "MCP-Protocol-Version header '%s' does not match _meta '%s'" % [version, meta_version])
	if headers.has("mcp-method") and headers["mcp-method"] != parsed.get("method", ""):
		return _header_mismatch(rid, "Mcp-Method header '%s' does not match body method '%s'" % [headers["mcp-method"], parsed.get("method", "")])
	if parsed.get("method", "") == "tools/call":
		var body_name: String = parsed.get("params", {}).get("name", "")
		if not headers.has("mcp-name"):
			return _header_mismatch(rid, "Mcp-Name header is required for tools/call")
		if headers["mcp-name"] != body_name:
			return _header_mismatch(rid, "Mcp-Name header '%s' does not match body name '%s'" % [headers["mcp-name"], body_name])
	return ""


static func _header_mismatch(rid: Variant, message: String) -> String:
	return JSON.stringify({"jsonrpc": "2.0", "id": rid,
		"error": {"code": ERR_HEADER_MISMATCH, "message": "Header mismatch: %s" % message}})


static func _origin_ok(origin: String) -> bool:
	var host := origin.trim_prefix("http://").trim_prefix("https://").split(":")[0]
	return host in ["localhost", "127.0.0.1", "[::1]", "::1"]


static func _meta_of(msg: Dictionary) -> Dictionary:
	var params: Variant = msg.get("params", {})
	if params is Dictionary:
		var meta: Variant = params.get("_meta", {})
		if meta is Dictionary:
			return meta
	return {}


## JSON-RPC dispatch. Public so port-0 tests can call it without sockets.
## Returns the response Dictionary, or null for notifications. Coroutine.
func handle_message(msg: Variant) -> Variant:
	if msg is Array:
		var replies := []
		for m in msg:
			var r: Variant = await handle_message(m)
			if r != null:
				replies.append(r)
		return null if replies.is_empty() else replies
	if not (msg is Dictionary) or msg.get("jsonrpc") != "2.0":
		return _error_reply(null, ERR_PARSE, "not a JSON-RPC 2.0 message")

	var method: String = msg.get("method", "")
	var rid: Variant = msg.get("id")
	var is_notification: bool = not msg.has("id") or rid == null
	var params: Dictionary = msg.get("params", {}) if msg.get("params") is Dictionary else {}

	if is_notification:
		return null  # 2026-07-28 defines no client notifications we act on; 202.

	match method:
		"server/discover":
			return _result_reply(rid, _discover_result())
		"initialize":
			return _result_reply(rid, _initialize_result(params))
		"ping":
			return _result_reply(rid, {})
		"tools/list":
			var listing := {
				"tools": registry.list_tools(),
				"ttlMs": TOOLS_LIST_TTL_MS,
				"cacheScope": "private",
			}
			return _result_reply(rid, listing)
		"tools/call":
			return _result_reply(rid, await _call_tool(params))
		_:
			return _error_reply(rid, ERR_METHOD_NOT_FOUND, "method '%s' not found" % method)


func _call_tool(params: Dictionary) -> Dictionary:
	var tool_name: String = params.get("name", "")
	var tool: RefCounted = registry.find_tool(tool_name)
	if tool == null:
		return _tool_text({"error": "unknown tool '%s' — call list_toolsets / describe_toolset" % tool_name}, true)
	var arguments: Dictionary = params.get("arguments", {}) if params.get("arguments") is Dictionary else {}
	var bound: Dictionary = tool.bind_arguments(arguments)
	if not bound.ok:
		return _tool_text({"error": bound.error}, true)
	var outcome: Variant = await tool.handler.callv(bound.values)
	if outcome == null:
		# A handler that hit a runtime script error aborts and yields null —
		# surface it as a failure, not as an empty success. Details are in the
		# game's stdout/log.
		return _tool_text({"error": "tool '%s' aborted mid-execution (script error — see the game log)" % tool_name}, true)
	if not (outcome is Dictionary):
		outcome = {"result": outcome}
	var failed: bool = outcome.has("error")
	return _tool_text(outcome, failed)


static func _tool_text(payload: Dictionary, is_error: bool) -> Dictionary:
	return {
		"content": [{"type": "text", "text": JSON.stringify(payload, "", false)}],
		"isError": is_error,
	}


func _discover_result() -> Dictionary:
	return {
		"protocolVersions": [PROTOCOL_MODERN] + LEGACY_VERSIONS,
		"serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
		"capabilities": {"tools": {}},
		"instructions": instructions,
	}


func _initialize_result(params: Dictionary) -> Dictionary:
	var requested: String = str(params.get("protocolVersion", "2025-03-26"))
	var negotiated: String = requested if LEGACY_VERSIONS.has(requested) else "2025-03-26"
	return {
		"protocolVersion": negotiated,
		"capabilities": {"tools": {}},
		"serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
		"instructions": instructions,
	}


## Godot's JSON parser reads every number as float and its writer prints
## floats with a trailing .0 — a request id of 1 would echo back as 1.0 and a
## strict client would drop the reply. Whole floats go back to int.
static func _normalize_id(rid: Variant) -> Variant:
	if rid is float and is_equal_approx(rid, roundf(rid)):
		return int(rid)
	return rid


func _result_reply(rid: Variant, result: Dictionary) -> Dictionary:
	# resultType is required by 2026-07-28; legacy clients ignore unknown
	# fields, so it is safe to stamp everywhere. Same for serverInfo in _meta.
	result["resultType"] = "complete"
	var meta: Dictionary = result.get("_meta", {})
	meta["io.modelcontextprotocol/serverInfo"] = {"name": SERVER_NAME, "version": SERVER_VERSION}
	result["_meta"] = meta
	return {"jsonrpc": "2.0", "id": _normalize_id(rid), "result": result}


static func _error_reply(rid: Variant, code: int, message: String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": _normalize_id(rid), "error": {"code": code, "message": message}}


static func _jsonrpc_error(rid: Variant, code: int, message: String) -> String:
	return JSON.stringify(_error_reply(rid, code, message))


func _write_response(conn: Dictionary, status: int, body: String) -> void:
	if conn.done:
		return  # timed out earlier; discard the late result
	var reason := {200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden",
		404: "Not Found", 405: "Method Not Allowed", 500: "Internal Server Error"}.get(status, "OK")
	var payload := body.to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" \
		% [status, reason, payload.size()]
	conn.peer.put_data(head.to_utf8_buffer())
	if payload.size() > 0:
		conn.peer.put_data(payload)
	conn.peer.disconnect_from_host()
	conn.done = true
