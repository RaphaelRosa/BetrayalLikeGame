extends RefCounted
## Input toolset: REAL synthetic events pushed through the viewport — they
## exercise picking, _unhandled_input and any Control that might swallow the
## click, which calling an intent never would (the smoke harness's lesson).

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("input", "Synthetic mouse/keyboard events and direct button presses.")

	registry.register(DevkitTool.create("click_screen",
		"Left-click at viewport coordinates: a real InputEventMouseButton press+release pair.")
		.in_toolset("input")
		.arg("x", TYPE_FLOAT, "viewport x in pixels")
		.arg("y", TYPE_FLOAT, "viewport y in pixels")
		.with_handler(func(x: float, y: float) -> Dictionary:
			await push_click(runtime, Vector2(x, y))
			return {"clicked": [x, y]}))

	registry.register(DevkitTool.create("press_key",
		"Press and release one key by name (e.g. 'escape', 'space', 'enter', 'a').")
		.in_toolset("input")
		.arg("key", TYPE_STRING, "key name understood by OS.find_keycode_from_string")
		.with_handler(func(key: String) -> Dictionary:
			var keycode := OS.find_keycode_from_string(key)
			if keycode == KEY_NONE:
				return {"error": "unknown key '%s'" % key}
			for pressed in [true, false]:
				var event := InputEventKey.new()
				event.keycode = keycode
				event.physical_keycode = keycode
				event.pressed = pressed
				runtime.get_viewport().push_input(event)
			await runtime.get_tree().process_frame
			return {"pressed": key}))

	registry.register(DevkitTool.create("press_button",
		"Emit `pressed` on a Button node by path — bypasses hit-testing, pins the HUD layout (fails loudly on a moved node).")
		.in_toolset("input")
		.arg("path", TYPE_STRING, "absolute node path to a BaseButton")
		.with_handler(func(path: String) -> Dictionary:
			var node := runtime.get_node_or_null(NodePath(path))
			if node == null:
				return {"error": "no node at '%s'" % path}
			if not (node is BaseButton):
				return {"error": "'%s' is %s, not a button" % [path, node.get_class()]}
			if not node.is_visible_in_tree():
				return {"error": "'%s' is not visible — pressing it would test a path no player has" % path}
			node.pressed.emit()
			await runtime.get_tree().process_frame
			return {"pressed": path}))


## Shared with pdc_board_tools: press+release at a point, then one frame.
static func push_click(runtime: Node, at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		runtime.get_viewport().push_input(event)
	await runtime.get_tree().process_frame
