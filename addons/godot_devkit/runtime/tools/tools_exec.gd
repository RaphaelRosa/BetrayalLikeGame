extends RefCounted
## Escape hatches — instrumented on purpose. Every use lands in
## tool-gaps.jsonl: reaching for raw GDScript is evidence a typed tool is
## missing, and the backlog is the roadmap (Raptor's gap-mining loop).

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")
const DevkitGaps := preload("res://addons/godot_devkit/core/devkit_gaps.gd")


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("exec", "Instrumented escape hatches: raw GDScript, external processes (kick+poll).")

	registry.register(DevkitTool.create("execute_gdscript",
		"Run a GDScript function body in-process. `runtime` (the devkit node) and `tree` are in scope; `return` a JSON-able value. READ-ONLY queries only — mutations go through the game's intent tools. Every call is logged as a tool gap.")
		.in_toolset("exec")
		.arg("code", TYPE_STRING, "function body; use `return` for the result")
		.with_handler(func(code: String) -> Dictionary:
			DevkitGaps.log_gap("execute_gdscript", code)
			var lines := code.split("\n")
			var indented := ""
			for line in lines:
				indented += "\t" + line + "\n"
			var script := GDScript.new()
			script.source_code = "extends RefCounted\nfunc run(runtime, tree):\n" + indented
			var err := script.reload()
			if err != OK:
				return {"error": "GDScript parse failed (%s) — check the game log for the parser message" % error_string(err)}
			var host: RefCounted = script.new()
			var value: Variant = await host.run(runtime, runtime.get_tree())
			return {"value": value if _json_safe(value) else str(value)}))

	registry.register(DevkitTool.create("run_process",
		"Start an external process (kick). Returns a job id for process_status. Output is captured when it exits.")
		.in_toolset("exec")
		.arg("command", TYPE_STRING, "executable path")
		.arg("args", TYPE_ARRAY, "argument list", {"default": []})
		.with_handler(func(command: String, args: Array) -> Dictionary:
			var job_id: int = runtime.next_job_id()
			var job := {"done": false, "exit_code": -1, "output": "", "command": command}
			runtime.jobs[job_id] = job
			var string_args := PackedStringArray()
			for a in args:
				string_args.append(str(a))
			WorkerThreadPool.add_task(func() -> void:
				var output := []
				var code := OS.execute(command, string_args, output, true)
				job.exit_code = code
				job.output = "".join(PackedStringArray(output))
				job.done = true)
			return {"job_id": job_id}))

	registry.register(DevkitTool.create("process_status",
		"Poll a run_process job: done?, exit_code, captured output (tail).")
		.in_toolset("exec")
		.arg("job_id", TYPE_INT, "id from run_process")
		.arg("tail_chars", TYPE_INT, "how much output to return, from the end", {"default": 4000})
		.with_handler(func(job_id: int, tail_chars: int) -> Dictionary:
			if not runtime.jobs.has(job_id):
				return {"error": "unknown job %d" % job_id}
			var job: Dictionary = runtime.jobs[job_id]
			return {
				"done": job.done,
				"exit_code": job.exit_code if job.done else null,
				"output_tail": String(job.output).right(tail_chars) if job.done else "",
				"command": job.command,
			}))

	registry.register(DevkitTool.create("get_tool_gaps",
		"The escape-hatch backlog, newest first — what agents improvised that deserves a native tool.")
		.in_toolset("exec")
		.arg("limit", TYPE_INT, "max entries", {"default": 30})
		.with_handler(func(limit: int) -> Dictionary:
			return {"gaps": DevkitGaps.read_gaps(limit)}))


static func _json_safe(value: Variant) -> bool:
	return typeof(value) in [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_ARRAY, TYPE_DICTIONARY]
