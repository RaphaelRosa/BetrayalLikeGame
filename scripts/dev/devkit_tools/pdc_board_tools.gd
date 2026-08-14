extends RefCounted
## Board-aimed clicks — the smoke harness's _aim_world/_click_world/_settle_camera
## idiom as tools. A real mouse event through the real camera covers the whole
## path (floor-plane ray, hit resolution, BoardView._unhandled_input, and any
## HUD Control swallowing clicks) — which calling an intent never would.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")
const ToolsInput := preload("res://addons/godot_devkit/runtime/tools/tools_input.gd")

const CAMERA_PATH := "Game/World/Board/Camera3D"
## Camera settle: the ease converges rather than arrives (smoke's numbers).
const STILL := 0.001
const NEEDED_STILL_FRAMES := 4
const SETTLE_LIMIT_MSEC := 8000


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("board",
		"Click the PDC board like a player: real mouse events aimed with the real camera.")

	registry.register(DevkitTool.create("click_room",
		"Click a room's world center: waits for the camera to settle, unprojects, pushes a real press+release.")
		.in_toolset("board")
		.arg("room_id", TYPE_INT, "room id from get_match_state")
		.with_handler(func(room_id: int) -> Dictionary:
			var controller := runtime.get_tree().root.get_node_or_null("Game/MatchController")
			if controller == null:
				return {"error": "no MatchController — is a match running?"}
			var room: DungeonRoom = controller.get_board().get_room(room_id)
			if room == null:
				return {"error": "no room %d on the board" % room_id}
			return await _click_world(runtime, room.world_center())))

	registry.register(DevkitTool.create("click_world",
		"Click a world-space point on the board (y is usually 0 — the floor plane).")
		.in_toolset("board")
		.arg("x", TYPE_FLOAT, "world x")
		.arg("y", TYPE_FLOAT, "world y", {"default": 0.0})
		.arg("z", TYPE_FLOAT, "world z")
		.with_handler(func(x: float, y: float, z: float) -> Dictionary:
			return await _click_world(runtime, Vector3(x, y, z))))


static func _click_world(runtime: Node, point: Vector3) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {"error": "headless run has no camera to aim with — launch windowed for board clicks"}
	var camera := runtime.get_tree().root.get_node_or_null(CAMERA_PATH) as Camera3D
	if camera == null:
		return {"error": "no camera at %s" % CAMERA_PATH}
	var settled := await _settle_camera(runtime, camera)
	var at := camera.unproject_position(point)
	var viewport_rect := runtime.get_viewport().get_visible_rect()
	if not viewport_rect.has_point(at):
		return {"error": "point unprojects off-screen at %s — recentre or zoom out first" % at}
	await ToolsInput.push_click(runtime, at)
	return {"clicked_screen": [at.x, at.y], "camera_settled": settled}


static func _settle_camera(runtime: Node, camera: Camera3D) -> bool:
	var last := camera.global_position
	var last_size := camera.size
	var still := 0
	var until := Time.get_ticks_msec() + SETTLE_LIMIT_MSEC
	while Time.get_ticks_msec() < until:
		await runtime.get_tree().process_frame
		var moved := camera.global_position.distance_to(last) > STILL \
			or absf(camera.size - last_size) > STILL
		last = camera.global_position
		last_size = camera.size
		still = 0 if moved else still + 1
		if still >= NEEDED_STILL_FRAMES:
			return true
	return false
