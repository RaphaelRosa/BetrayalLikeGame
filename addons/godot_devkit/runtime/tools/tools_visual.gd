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

	registry.register(DevkitTool.create("diff_images",
		"Compare two images on disk (absolute or user:// paths). Per-pixel L1 on 512px-edge downscales: changed_fraction, mean/max delta, change bbox, optional highlight PNG.")
		.in_toolset("visual")
		.arg("path_a", TYPE_STRING, "first image (the 'before')")
		.arg("path_b", TYPE_STRING, "second image (the 'after')")
		.arg("threshold", TYPE_FLOAT, "per-pixel mean-channel delta (0..1) counted as changed", {"default": 0.02})
		.arg("write_highlight", TYPE_BOOL, "write a PNG with changed pixels in red", {"default": false})
		.with_handler(func(path_a: String, path_b: String, threshold: float, write_highlight: bool) -> Dictionary:
			return _diff(path_a, path_b, threshold, write_highlight)))

	registry.register(DevkitTool.create("sample_image_region",
		"Mean/min/max per channel plus mean luma over a rect of an image on disk. Whole image when w/h are 0.")
		.in_toolset("visual")
		.arg("path", TYPE_STRING, "image path (absolute or user://)")
		.arg("x", TYPE_INT, "rect origin x", {"default": 0})
		.arg("y", TYPE_INT, "rect origin y", {"default": 0})
		.arg("w", TYPE_INT, "rect width (0 = to the right edge)", {"default": 0})
		.arg("h", TYPE_INT, "rect height (0 = to the bottom edge)", {"default": 0})
		.with_handler(func(path: String, x: int, y: int, w: int, h: int) -> Dictionary:
			var image := _load_image(path)
			if image == null:
				return {"error": "could not load '%s'" % path}
			var rect := Rect2i(x, y, w if w > 0 else image.get_width() - x, h if h > 0 else image.get_height() - y)
			rect = rect.intersection(Rect2i(0, 0, image.get_width(), image.get_height()))
			if not rect.has_area():
				return {"error": "rect %s falls outside the %dx%d image" % [rect, image.get_width(), image.get_height()]}
			var region := image.get_region(rect)
			var sum := Vector3.ZERO
			var minimum := Vector3.ONE
			var maximum := Vector3.ZERO
			var luma := 0.0
			for py in region.get_height():
				for px in region.get_width():
					var c := region.get_pixel(px, py)
					var v := Vector3(c.r, c.g, c.b)
					sum += v
					minimum = minimum.min(v)
					maximum = maximum.max(v)
					luma += c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
			var count := float(region.get_width() * region.get_height())
			return {
				"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
				"mean_rgb": [sum.x / count, sum.y / count, sum.z / count],
				"min_rgb": [minimum.x, minimum.y, minimum.z],
				"max_rgb": [maximum.x, maximum.y, maximum.z],
				"mean_luma": luma / count,
			}))


const DIFF_EDGE := 512


static func _load_image(path: String) -> Image:
	var absolute := ProjectSettings.globalize_path(path) if path.begins_with("user://") else path
	var image := Image.load_from_file(absolute)
	return image


static func _diff(path_a: String, path_b: String, threshold: float, write_highlight: bool) -> Dictionary:
	var a := _load_image(path_a)
	var b := _load_image(path_b)
	if a == null or b == null:
		return {"error": "could not load %s" % (path_a if a == null else path_b)}
	for image in [a, b]:
		if image.get_width() > DIFF_EDGE or image.get_height() > DIFF_EDGE:
			var scale := float(DIFF_EDGE) / maxf(image.get_width(), image.get_height())
			image.resize(int(image.get_width() * scale), int(image.get_height() * scale), Image.INTERPOLATE_BILINEAR)
	if a.get_size() != b.get_size():
		b.resize(a.get_width(), a.get_height(), Image.INTERPOLATE_BILINEAR)
	var changed := 0
	var total_delta := 0.0
	var max_delta := 0.0
	var bbox := Rect2i()
	var first := true
	var highlight := Image.create_empty(a.get_width(), a.get_height(), false, Image.FORMAT_RGB8) if write_highlight else null
	for y in a.get_height():
		for x in a.get_width():
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			var delta := (absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) / 3.0
			total_delta += delta
			max_delta = maxf(max_delta, delta)
			var is_changed := delta > threshold
			if is_changed:
				changed += 1
				if first:
					bbox = Rect2i(x, y, 1, 1)
					first = false
				else:
					bbox = bbox.expand(Vector2i(x, y))
			if highlight != null:
				highlight.set_pixel(x, y, Color(1, 0, 0) if is_changed else Color(ca.get_luminance(), ca.get_luminance(), ca.get_luminance()))
	var pixels := float(a.get_width() * a.get_height())
	var out := {
		"changed_fraction": changed / pixels,
		"mean_delta": total_delta / pixels,
		"max_delta": max_delta,
		"compared_size": [a.get_width(), a.get_height()],
		"change_bbox": [] if first else [bbox.position.x, bbox.position.y, bbox.size.x, bbox.size.y],
	}
	if highlight != null:
		DirAccess.make_dir_recursive_absolute(CAPTURES_DIR)
		var path := "%s/diff_%d.png" % [CAPTURES_DIR, int(Time.get_unix_time_from_system())]
		highlight.save_png(path)
		out["highlight_path"] = ProjectSettings.globalize_path(path)
	return out
