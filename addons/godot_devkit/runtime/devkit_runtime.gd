extends Node
## The in-game devkit root: owns the registry and the server, pumps sockets,
## and announces this instance on disk so `doctor` (and the bridge) can find
## which ports are alive. Created by scripts/dev/devkit_boot.gd only when the
## game was launched with --devkit; never part of a normal run or an export.

const DEFAULT_GAME_PORT := 3981
const PORT_FALLBACK_TRIES := 3
const REGISTRATION_SETTING := "devkit/registration_scripts"
const TIMEOUT_SETTING := "devkit/tool_timeout_seconds"

var registry: RefCounted
var server: RefCounted
var started_unix := 0.0
var log_sink: Logger = null
## run_process jobs: id -> {done, exit_code, output, command}
var jobs: Dictionary = {}
## The one live FlightRecorder node, or null (recorder toolset owns it).
var recorder: Node = null
## Validator registry — the addon registers no validators, projects do.
var validators: RefCounted = load("res://addons/godot_devkit/validator/validator_registry.gd").new()

var _instance_file := ""
var _next_job := 0


func _init() -> void:
	registry = load("res://addons/godot_devkit/core/devkit_registry.gd").new()
	server = load("res://addons/godot_devkit/core/devkit_server.gd").new()
	server.registry = registry


func _ready() -> void:
	started_unix = Time.get_unix_time_from_system()
	server.tool_timeout_seconds = float(ProjectSettings.get_setting(TIMEOUT_SETTING, 30.0))

	log_sink = load("res://addons/godot_devkit/core/devkit_log_sink.gd").new()
	OS.add_logger(log_sink)

	load("res://addons/godot_devkit/runtime/tools/tools_core.gd").register(registry, self)
	load("res://addons/godot_devkit/runtime/tools/tools_visual.gd").register(registry, self)
	load("res://addons/godot_devkit/runtime/tools/tools_input.gd").register(registry, self)
	load("res://addons/godot_devkit/runtime/tools/tools_logs.gd").register(registry, self)
	load("res://addons/godot_devkit/runtime/tools/tools_exec.gd").register(registry, self)
	load("res://addons/godot_devkit/runtime/tools/tools_recorder.gd").register(registry, self)
	load("res://addons/godot_devkit/validator/tools_validation.gd").register(registry, self)
	var registration_paths: Variant = ProjectSettings.get_setting(REGISTRATION_SETTING, PackedStringArray())
	for path in registration_paths:
		var script: Variant = load(String(path))
		if script == null or not script.has_method("register"):
			push_warning("[devkit] registration script missing register(): %s" % path)
			continue
		registry.add_registration(func(reg: RefCounted) -> void: script.register(reg, self))

	var base_port := int(OS.get_environment("GODOT_DEVKIT_PORT")) \
		if OS.get_environment("GODOT_DEVKIT_PORT") != "" else DEFAULT_GAME_PORT
	var err: Error = ERR_UNAVAILABLE
	for offset in PORT_FALLBACK_TRIES + 1:
		err = server.start(base_port + offset)
		if err == OK:
			break
	if err != OK:
		push_warning("[devkit] could not bind any port in %d..%d" % [base_port, base_port + PORT_FALLBACK_TRIES])
		return
	print("[devkit] listening on http://127.0.0.1:%d/mcp (%d tools)" % [server.port, registry.tool_count()])
	_write_instance_file()


func _process(_delta: float) -> void:
	server.poll()


func _physics_process(_delta: float) -> void:
	# Second pump so a paused or render-stalled frame still answers doctor.
	server.poll()


func next_job_id() -> int:
	_next_job += 1
	return _next_job


func _exit_tree() -> void:
	_remove_instance_file()
	server.stop()
	if log_sink != null:
		OS.remove_logger(log_sink)
		log_sink = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_CRASH:
		_remove_instance_file()


func _write_instance_file() -> void:
	var dir := "user://devkit/instances"
	DirAccess.make_dir_recursive_absolute(dir)
	_instance_file = "%s/%d.json" % [dir, OS.get_process_id()]
	var file := FileAccess.open(_instance_file, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({
			"pid": OS.get_process_id(),
			"port": server.port,
			"role": "game",
			"headless": DisplayServer.get_name() == "headless",
			"started_unix": started_unix,
		}))


func _remove_instance_file() -> void:
	if not _instance_file.is_empty():
		DirAccess.remove_absolute(_instance_file)
		_instance_file = ""


## Instance discovery for doctor: every devkit process alive right now (stale
## files from crashed processes are reported as-is; pid is in the payload).
static func read_instances() -> Array:
	var out := []
	var dir := DirAccess.open("user://devkit/instances")
	if dir == null:
		return out
	for f in dir.get_files():
		var file := FileAccess.open("user://devkit/instances/" + f, FileAccess.READ)
		if file != null:
			var parsed: Variant = JSON.parse_string(file.get_as_text())
			if parsed is Dictionary:
				out.append(parsed)
	return out
