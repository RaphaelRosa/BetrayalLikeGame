extends RefCounted
## Recorder toolset: arm / poll / stop+analyze / fetch. Never blocks a call on
## the recording itself — disk + manifest, with the contact sheet as the only
## inline-adjacent image (returned as a path like everything else).

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")
const Analysis := preload("res://addons/godot_devkit/recorder/recorder_analysis.gd")
const ContactSheet := preload("res://addons/godot_devkit/recorder/contact_sheet.gd")


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("recorder",
		"Flight recorder: per-frame small JPEGs + numeric series + statistical discontinuity findings.")

	registry.register(DevkitTool.create("recorder_start",
		"Arm the recorder. watches: [{name, path, property}] sampled every frame; events: [{name, path, signal}] stamped into the timeline. One recording at a time.")
		.in_toolset("recorder")
		.arg("watches", TYPE_ARRAY, "property watches", {"default": []})
		.arg("events", TYPE_ARRAY, "signal events", {"default": []})
		.arg("frame_divisor", TYPE_INT, "capture every Nth frame (readback costs ~16ms)", {"default": 6})
		.arg("max_frames", TYPE_INT, "hard cap on captured frames", {"default": 3000})
		.with_handler(func(watches: Array, events: Array, frame_divisor: int, max_frames: int) -> Dictionary:
			if runtime.recorder != null:
				return {"error": "already recording %s — stop it first" % runtime.recorder.recording_id}
			if DisplayServer.get_name() == "headless":
				return {"error": "headless run has no frames to record — series-only recording is not worth the ambiguity; launch windowed"}
			var recorder: Node = load("res://addons/godot_devkit/recorder/flight_recorder.gd").new()
			recorder.name = "FlightRecorder"
			recorder.frame_divisor = maxi(frame_divisor, 1)
			recorder.max_frames = max_frames
			for w in watches:
				if w is Dictionary and w.has("name") and w.has("path") and w.has("property"):
					recorder.watches.append(w)
			for e in events:
				if e is Dictionary and e.has("path") and e.has("signal"):
					recorder.event_specs.append(e)
			runtime.add_child(recorder)
			runtime.recorder = recorder
			return recorder.start()))

	registry.register(DevkitTool.create("recorder_status",
		"Live recording state: frames captured/seen, elapsed, event count.")
		.in_toolset("recorder")
		.with_handler(func() -> Dictionary:
			var recorder: Node = runtime.recorder
			if recorder == null:
				return {"recording": false}
			return {
				"recording": true,
				"recording_id": recorder.recording_id,
				"frames_captured": recorder.frames_captured,
				"frames_seen": recorder.frames_seen,
				"elapsed_msec": Time.get_ticks_msec() - recorder.started_msec,
				"events": recorder.events_data().size(),
			}))

	registry.register(DevkitTool.create("recorder_stop",
		"Stop, join workers, persist series/events/manifest, run discontinuity analysis. Returns the summary and top findings.")
		.in_toolset("recorder")
		.with_handler(func() -> Dictionary:
			var recorder: Node = runtime.recorder
			if recorder == null:
				return {"error": "nothing is recording"}
			runtime.recorder = null
			var manifest: Dictionary = recorder.finish()
			var analysis: Dictionary = Analysis.analyze(recorder.series_data(), recorder.events_data())
			var file := FileAccess.open(recorder.dir_path() + "/analysis.json", FileAccess.WRITE)
			if file != null:
				file.store_string(JSON.stringify(analysis, "  "))
			var dir: String = recorder.dir_path()
			recorder.queue_free()
			return {
				"recording_id": manifest.recording_id,
				"dir": ProjectSettings.globalize_path(dir),
				"frames_captured": manifest.frames_captured,
				"duration_msec": manifest.duration_msec,
				"findings_preview": analysis.findings.slice(0, 5),
				"finding_count": analysis.findings.size(),
			}))

	registry.register(DevkitTool.create("recorder_fetch",
		"Read a finished recording. view: summary | findings | series (name) | events | contact_sheet (from,to,stride).")
		.in_toolset("recorder")
		.arg("recording_id", TYPE_STRING, "id from recorder_stop")
		.arg("view", TYPE_STRING, "summary|findings|series|events|contact_sheet")
		.arg("series", TYPE_STRING, "series name, for view=series", {"default": ""})
		.arg("from_frame", TYPE_INT, "contact sheet: first captured-frame index", {"default": 0})
		.arg("to_frame", TYPE_INT, "contact sheet: last captured-frame index", {"default": 24})
		.arg("stride", TYPE_INT, "contact sheet: every Nth", {"default": 1})
		.with_handler(func(recording_id: String, view: String, series: String, from_frame: int, to_frame: int, stride: int) -> Dictionary:
			return _fetch(recording_id, view, series, from_frame, to_frame, stride)))


## Kept OUT of the lambda: the 4.7 parser refuses `match` inside a lambda body.
static func _fetch(recording_id: String, view: String, series: String, from_frame: int, to_frame: int, stride: int) -> Dictionary:
	var dir := "user://devkit/recordings/%s" % recording_id
	if not DirAccess.dir_exists_absolute(dir):
		return {"error": "no recording '%s'" % recording_id}
	match view:
		"summary":
			return _read_json(dir + "/manifest.json")
		"findings":
			return _read_json(dir + "/analysis.json")
		"events":
			return {"events": _read_json_raw(dir + "/events.json")}
		"series":
			if series.is_empty():
				return {"error": "view=series needs the series argument"}
			var data: Variant = _read_json_raw("%s/series/%s.json" % [dir, series.replace("/", "_")])
			return {"series": series, "data": data} if data != null else {"error": "no series '%s'" % series}
		"contact_sheet":
			var analysis := _read_json(dir + "/analysis.json")
			var finding_frames: Array = []
			var manifest := _read_json(dir + "/manifest.json")
			var divisor := int(manifest.get("frame_divisor", 6))
			for f in analysis.get("findings", []):
				finding_frames.append(int(f.frame) / divisor)
			return ContactSheet.compose(dir, from_frame, to_frame, stride, finding_frames)
		_:
			return {"error": "unknown view '%s'" % view}


static func _read_json(path: String) -> Dictionary:
	var raw: Variant = _read_json_raw(path)
	return raw if raw is Dictionary else {"error": "missing or invalid %s" % path}


static func _read_json_raw(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	return JSON.parse_string(file.get_as_text())
