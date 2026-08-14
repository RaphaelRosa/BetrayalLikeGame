extends RefCounted
## Tool-gap mining (Raptor parity): every use of an escape hatch — raw
## GDScript execution, direct property pokes — is appended here as evidence
## that a proper typed tool is missing. get_tool_gaps reads the backlog;
## reviewing it at the end of a phase IS the tool roadmap.

const GAPS_FILE := "user://devkit/tool-gaps.jsonl"


static func log_gap(tool_name: String, detail: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://devkit")
	var file := FileAccess.open(GAPS_FILE, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(GAPS_FILE, FileAccess.WRITE)
		if file == null:
			return
	file.seek_end()
	file.store_line(JSON.stringify({
		"ts": Time.get_datetime_string_from_system(),
		"tool": tool_name,
		"detail": detail.left(600),
	}))


static func read_gaps(limit: int) -> Array:
	var file := FileAccess.open(GAPS_FILE, FileAccess.READ)
	if file == null:
		return []
	var lines: Array = []
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			lines.append(parsed)
	# Newest first — the freshest improvisation is the most actionable.
	lines.reverse()
	return lines.slice(0, limit)
