extends Logger
## Ring buffer over the engine's log stream (OS.add_logger, Godot 4.5+).
## Captures print/push_error/push_warning from every script — the game's own
## voice — so read_output_log can answer without file tails. Installed by
## devkit_runtime; never installed in normal runs.

const RING_SIZE := 2000

var entries: Array[Dictionary] = []


func _log_message(message: String, error: bool) -> void:
	_push("error" if error else "info", message)


func _log_error(_function: String, file: String, line: int, _code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var kinds := {0: "error", 1: "warning", 2: "script_error", 3: "shader_error"}
	_push(kinds.get(error_type, "error"), "%s (%s:%d)" % [rationale, file, line])


func _push(kind: String, text: String) -> void:
	entries.append({
		"ts_msec": Time.get_ticks_msec(),
		"kind": kind,
		"text": text.strip_edges().left(500),
	})
	if entries.size() > RING_SIZE:
		entries = entries.slice(entries.size() - RING_SIZE)


func tail(count: int, filter: String, kind: String) -> Array:
	var out: Array = []
	for i in range(entries.size() - 1, -1, -1):
		var e := entries[i]
		if not kind.is_empty() and e.kind != kind:
			continue
		if not filter.is_empty() and not String(e.text).containsn(filter):
			continue
		out.append(e)
		if out.size() >= count:
			break
	out.reverse()
	return out
