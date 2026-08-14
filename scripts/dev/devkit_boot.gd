extends Node
## Boot shim for the godot_devkit MCP server. Ships in exports but is INERT:
## it does nothing unless this is a debug build, the process was launched with
## `--devkit` (after `--`) or GODOT_DEVKIT=1, AND the addon files are actually
## present — the addon itself is excluded from exports, which is exactly why
## this autoload lives outside it (an autoload path that is excluded from the
## export would be a boot error) and why nothing here is a preload.

const RUNTIME_SCRIPT := "res://addons/godot_devkit/runtime/devkit_runtime.gd"


func _ready() -> void:
	if not OS.is_debug_build():
		return
	var wanted := OS.get_cmdline_user_args().has("--devkit") \
		or OS.get_environment("GODOT_DEVKIT") == "1"
	if not wanted:
		return
	if not ResourceLoader.exists(RUNTIME_SCRIPT):
		push_warning("[devkit] --devkit given but the addon is not present")
		return
	var runtime: Node = load(RUNTIME_SCRIPT).new()
	runtime.name = "DevkitRuntime"
	# Deferred: autoloads _ready() before the scene tree settles, and the
	# runtime wants a working tree underneath it.
	add_child.call_deferred(runtime)
