extends Node
## The flight recorder: every Nth presented frame becomes a small JPEG plus
## numeric series, so a continuity bug can be found by ARITHMETIC over series
## instead of a human watching video (the FreakCircusCarnage design, ported).
##
## The main thread only samples and enqueues: the GPU readback is the one
## unavoidable main-thread cost (measured ~16ms at 1280x800 on D3D12, which is
## why the default divisor is 6 — ~10Hz against this game's multi-second
## pacing beats) and it is RECORDED (`recorder.overhead_ms`), so a hitch the
## recorder itself caused is attributed, never blamed on the game. Resize,
## pixel stats and JPEG encode all run on WorkerThreadPool.
##
## Disk layout (Raptor parity):
##   user://devkit/recordings/<id>/{manifest.json, frames/small/*.jpg,
##   series/*.json, events.json, analysis.json}

const RECORDINGS_DIR := "user://devkit/recordings"

var recording_id := ""
var frame_divisor := 6
var small_edge := 320
var jpeg_quality := 0.85
var max_frames := 3000

## watch: {name, path, property} sampled every frame via get_indexed.
var watches: Array[Dictionary] = []
## event: {name, path, signal} — connected while recording.
var event_specs: Array[Dictionary] = []

var frames_captured := 0
var frames_seen := 0
var started_msec := 0
var stopped := false

var _series: Dictionary = {}          # name -> {frames: Array, values: Array}
var _events: Array = []
var _pixel_stats: Array = []          # worker-filled: {idx, stats: Dictionary}
var _stats_mutex := Mutex.new()
var _tasks: Array[int] = []
var _connections: Array[Dictionary] = []
var _dir := ""


func start() -> Dictionary:
	recording_id = "rec_%d" % int(Time.get_unix_time_from_system())
	_dir = "%s/%s" % [RECORDINGS_DIR, recording_id]
	DirAccess.make_dir_recursive_absolute(_dir + "/frames/small")
	DirAccess.make_dir_recursive_absolute(_dir + "/series")
	started_msec = Time.get_ticks_msec()
	var warnings: Array[String] = []
	for spec in event_specs:
		var node := _resolve(String(spec.get("path", "")))
		var signal_name := String(spec.get("signal", ""))
		if node == null or not node.has_signal(signal_name):
			warnings.append("event '%s': no %s on %s" % [spec.get("name"), signal_name, spec.get("path")])
			continue
		var event_name := String(spec.get("name", signal_name))
		var handler := _event_handler(event_name)
		node.connect(signal_name, handler)
		_connections.append({"node": node, "signal": signal_name, "handler": handler})
	for spec in watches:
		if _resolve(String(spec.get("path", ""))) == null:
			warnings.append("watch '%s': no node at %s (sampled as null until it appears)" % [spec.get("name"), spec.get("path")])
	return {"recording_id": recording_id, "warnings": warnings}


## Watch/event paths are ROOT-relative ("Game/MatchController"), like every
## path the devkit hands out — this node lives under the boot autoload, so a
## plain get_node would resolve somewhere nobody expects.
func _resolve(path: String) -> Node:
	return get_tree().root.get_node_or_null(NodePath(path))


## Signals carry 0..4 args here; defaults absorb whatever arrives.
func _event_handler(event_name: String) -> Callable:
	return func(a: Variant = null, b: Variant = null, c: Variant = null, d: Variant = null) -> void:
		var args: Array = []
		for v in [a, b, c, d]:
			if v != null:
				args.append(str(v).left(120))
		_events.append({"frame": frames_seen, "t_msec": Time.get_ticks_msec() - started_msec, "name": event_name, "args": args})


func _process(delta: float) -> void:
	if stopped:
		return
	frames_seen += 1
	_sample("frame.dt_ms", delta * 1000.0)
	for spec in watches:
		var node := _resolve(String(spec.path))
		if node == null:
			continue
		var value: Variant = node.get_indexed(NodePath(String(spec.property)))
		if value is bool:
			value = 1.0 if value else 0.0
		if value is int or value is float:
			_sample(String(spec.name), float(value))
	if frames_seen % frame_divisor != 0:
		return
	if DisplayServer.get_name() == "headless" or frames_captured >= max_frames:
		return
	var t0 := Time.get_ticks_usec()
	var image := get_viewport().get_texture().get_image()
	_sample("recorder.overhead_ms", (Time.get_ticks_usec() - t0) / 1000.0)
	var idx := frames_captured
	frames_captured += 1
	var path := "%s/frames/small/f%06d.jpg" % [_dir, idx]
	var frame_seen := frames_seen
	_tasks.append(WorkerThreadPool.add_task(func() -> void:
		_encode_and_measure(image, idx, frame_seen, path)))


func _sample(series_name: String, value: float) -> void:
	if not _series.has(series_name):
		_series[series_name] = {"frames": [], "values": []}
	_series[series_name].frames.append(frames_seen)
	_series[series_name].values.append(value)


## Worker thread: downscale, encode, and reduce to numbers. The resize tricks
## keep GDScript loops tiny: a bilinear resize to 4x4 IS the 16 tile means,
## and a 64x64 resize is a 4096-pixel histogram instead of a quarter-million.
func _encode_and_measure(image: Image, idx: int, frame_seen: int, path: String) -> void:
	var scale := float(small_edge) / maxf(image.get_width(), image.get_height())
	image.resize(int(image.get_width() * scale), int(image.get_height() * scale), Image.INTERPOLATE_BILINEAR)
	image.save_jpg(path, jpeg_quality)

	var hist: Image = image.duplicate()
	hist.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var buckets := PackedInt32Array()
	buckets.resize(256)
	var luma_sum := 0.0
	var chroma_sum := 0.0
	for y in 64:
		for x in 64:
			var c := hist.get_pixel(x, y)
			var luma := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
			luma_sum += luma
			chroma_sum += maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
			buckets[clampi(int(luma * 255.0), 0, 255)] += 1
	var stats := {
		"pixel.mean_luma": luma_sum / 4096.0,
		"pixel.mean_chroma": chroma_sum / 4096.0,
		"pixel.luma_p5": _percentile(buckets, 0.05),
		"pixel.luma_p50": _percentile(buckets, 0.50),
		"pixel.luma_p95": _percentile(buckets, 0.95),
	}
	var tiles: Image = image.duplicate()
	tiles.resize(4, 4, Image.INTERPOLATE_BILINEAR)
	for ty in 4:
		for tx in 4:
			var c := tiles.get_pixel(tx, ty)
			stats["pixel.tile_%d_%d_luma" % [ty, tx]] = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
	_stats_mutex.lock()
	_pixel_stats.append({"idx": idx, "frame": frame_seen, "stats": stats})
	_stats_mutex.unlock()


static func _percentile(buckets: PackedInt32Array, q: float) -> float:
	var total := 0
	for b in buckets:
		total += b
	var target := int(total * q)
	var seen := 0
	for i in 256:
		seen += buckets[i]
		if seen >= target:
			return i / 255.0
	return 1.0


## Finalize: join workers, fold pixel stats into series, persist everything.
## Analysis is the caller's job (tools_recorder runs it and writes the file).
func finish() -> Dictionary:
	stopped = true
	for conn in _connections:
		if is_instance_valid(conn.node):
			conn.node.disconnect(conn.signal, conn.handler)
	_connections.clear()
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()

	_pixel_stats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.idx < b.idx)
	for entry in _pixel_stats:
		for key in entry.stats:
			if not _series.has(key):
				_series[key] = {"frames": [], "values": []}
			_series[key].frames.append(entry.frame)
			_series[key].values.append(entry.stats[key])

	for series_name in _series:
		var file := FileAccess.open("%s/series/%s.json" % [_dir, series_name.replace("/", "_")], FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(_series[series_name]))
	var events_file := FileAccess.open(_dir + "/events.json", FileAccess.WRITE)
	if events_file != null:
		events_file.store_string(JSON.stringify(_events))
	var manifest := {
		"recording_id": recording_id,
		"frames_captured": frames_captured,
		"frames_seen": frames_seen,
		"duration_msec": Time.get_ticks_msec() - started_msec,
		"frame_divisor": frame_divisor,
		"small_edge": small_edge,
		"series": _series.keys(),
		"event_count": _events.size(),
		"watches": watches,
	}
	var manifest_file := FileAccess.open(_dir + "/manifest.json", FileAccess.WRITE)
	if manifest_file != null:
		manifest_file.store_string(JSON.stringify(manifest, "  "))
	return manifest


func series_data() -> Dictionary:
	return _series


func events_data() -> Array:
	return _events


func dir_path() -> String:
	return _dir
