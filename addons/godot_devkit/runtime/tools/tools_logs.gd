extends RefCounted
## Logs toolset: what the game said, straight from the engine's log stream.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("logs", "The game's own output: print, push_warning, push_error, script errors.")

	registry.register(DevkitTool.create("read_output_log",
		"Tail the captured log ring (capped at 2000 entries). kind: info|warning|error|script_error|shader_error.")
		.in_toolset("logs")
		.arg("tail", TYPE_INT, "how many entries, newest kept", {"default": 50})
		.arg("filter", TYPE_STRING, "case-insensitive substring", {"default": ""})
		.arg("kind", TYPE_STRING, "only this kind (empty = all)", {"default": ""})
		.with_handler(func(tail: int, filter: String, kind: String) -> Dictionary:
			if runtime.log_sink == null:
				return {"error": "log sink not installed (OS.add_logger unavailable?)"}
			return {"entries": runtime.log_sink.tail(tail, filter, kind)}))
