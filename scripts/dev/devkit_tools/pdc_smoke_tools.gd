extends RefCounted
## The CLI smoke harness, drivable from a session: kick a mode in a SEPARATE
## process (the modes own their process — they quit it), poll for the verdict.
## Parses the harness's whole machine contract — exit code, `N FAILURES` /
## `ALL ... PASSED` lines, and every `saved <abs path>` artifact line — into
## JSON, so an agent never regex-scrapes stdout itself.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")

const MODES := [
	"--solo", "--board", "--art", "--nav", "--items", "--dice", "--events",
	"--flow", "--haunt", "--deps", "--shot", "--pawns", "--ui", "--hud",
]
const HEADLESS_MODES := ["--solo", "--board", "--art", "--nav", "--items",
	"--dice", "--events", "--flow", "--haunt", "--deps"]


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("smoke",
		"Run the game's CLI verification modes out-of-process and read their verdicts as JSON.")

	registry.register(DevkitTool.create("run_smoke_mode",
		"Kick one smoke mode (%s) in a new process. Headless where the mode allows; returns a job id for smoke_status. Windowed modes take minutes." % ", ".join(MODES))
		.in_toolset("smoke")
		.arg("mode", TYPE_STRING, "one of the modes above, with the leading --")
		.with_handler(func(mode: String) -> Dictionary:
			if not MODES.has(mode):
				return {"error": "unknown mode '%s'" % mode}
			var godot := OS.get_executable_path()
			var args := PackedStringArray(["--path", ProjectSettings.globalize_path("res://")])
			if HEADLESS_MODES.has(mode):
				args.append("--headless")
			args.append_array(["--", mode])
			var job_id: int = runtime.next_job_id()
			var job := {"done": false, "exit_code": -1, "output": "", "command": "%s %s" % [godot, mode]}
			runtime.jobs[job_id] = job
			WorkerThreadPool.add_task(func() -> void:
				var output := []
				var code := OS.execute(godot, args, output, true)
				job.exit_code = code
				job.output = "".join(PackedStringArray(output))
				job.done = true)
			return {"job_id": job_id, "mode": mode, "headless": HEADLESS_MODES.has(mode)}))

	registry.register(DevkitTool.create("smoke_status",
		"Poll a run_smoke_mode job. When done: passed?, failure count, FAIL lines, saved artifact paths.")
		.in_toolset("smoke")
		.arg("job_id", TYPE_INT, "id from run_smoke_mode")
		.with_handler(func(job_id: int) -> Dictionary:
			if not runtime.jobs.has(job_id):
				return {"error": "unknown job %d" % job_id}
			var job: Dictionary = runtime.jobs[job_id]
			if not job.done:
				return {"done": false}
			return _parse_verdict(job)))


static func _parse_verdict(job: Dictionary) -> Dictionary:
	var output: String = job.output
	var failures := 0
	var fail_lines := []
	var artifacts := []
	var passed_line := ""
	for line in output.split("\n"):
		var stripped := line.strip_edges()
		var failures_match := stripped.find(" FAILURES")
		if failures_match > 0:
			var count_part := stripped.substr(0, failures_match)
			var words := count_part.split(" ")
			if words.size() > 0 and words[-1].is_valid_int():
				failures = int(words[-1])
		if stripped.contains("FAIL"):
			fail_lines.append(stripped.left(300))
		if stripped.contains("PASSED"):
			passed_line = stripped
		var saved := stripped.find("saved ")
		if saved >= 0:
			artifacts.append(stripped.substr(saved + 6).strip_edges())
	return {
		"done": true,
		"exit_code": job.exit_code,
		"passed": job.exit_code == 0 and failures == 0,
		"failures": failures,
		"fail_lines": fail_lines.slice(0, 20),
		"passed_line": passed_line,
		"artifacts": artifacts,
		"output_tail": output.right(1500),
	}
