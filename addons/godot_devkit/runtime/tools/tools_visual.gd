extends RefCounted
## Visual toolset. capture_viewport is the smoke harness's _shoot() promoted to
## a tool: wait N presented frames, read the root viewport back, save a PNG
## under user://devkit/captures/ and return the absolute path. Headless is a
## structured error, not a silent skip — an agent must know it got no pixels.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")

const CAPTURES_DIR := "user://devkit/captures"


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("visual", "Viewport captures and image measurement.")

	registry.register(DevkitTool.create("capture_viewport",
		"Save a PNG of the main viewport after settle_frames presented frames; returns the absolute path.")
		.in_toolset("visual")
		.arg("settle_frames", TYPE_INT, "presented frames to wait before reading back (default 2)", {"default": 2})
		.arg("file_name", TYPE_STRING, "basename; default capture_<unix>.png", {"default": ""})
		.with_handler(func(settle_frames: int, file_name: String) -> Dictionary:
			if DisplayServer.get_name() == "headless":
				return {"error": "headless run has no framebuffer — launch without --headless to capture"}
			for _frame in maxi(settle_frames, 1):
				await RenderingServer.frame_post_draw
			var image: Image = runtime.get_viewport().get_texture().get_image()
			DirAccess.make_dir_recursive_absolute(CAPTURES_DIR)
			var base := file_name if not file_name.is_empty() \
				else "capture_%d.png" % int(Time.get_unix_time_from_system())
			if not base.ends_with(".png"):
				base += ".png"
			var path := "%s/%s" % [CAPTURES_DIR, base]
			var err := image.save_png(path)
			if err != OK:
				return {"error": "save_png failed: %s" % error_string(err)}
			return {
				"path": ProjectSettings.globalize_path(path),
				"width": image.get_width(),
				"height": image.get_height(),
			}))
