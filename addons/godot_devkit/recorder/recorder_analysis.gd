extends RefCounted
## Discontinuity detection by arithmetic (the recorder's whole thesis): for
## each series, robust z-scores over first differences (median/MAD), each
## finding classified spike (reverts) vs step (persists), then cross-correlated
## against every other series within ±2 frames — the correlation is what NAMES
## a cause ("luma step at frame 412 lands beside turn_changed").

const MAD_TO_SIGMA := 1.4826
const Z_THRESHOLD := 6.0
const Z_CAP := 99.0
const CORRELATE_FRAMES := 2
const MAX_FINDINGS := 40


static func analyze(series: Dictionary, events: Array) -> Dictionary:
	var findings: Array = []
	for series_name in series:
		if String(series_name) == "frame.dt_ms" or String(series_name) == "recorder.overhead_ms":
			continue  # timing series correlate; they do not open findings themselves
		findings.append_array(_series_findings(String(series_name), series[series_name]))
	findings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.z > b.z)
	findings = findings.slice(0, MAX_FINDINGS)

	for finding in findings:
		var near: Array = []
		for other in findings:
			if other == finding or other.series == finding.series:
				continue
			if absi(other.frame - finding.frame) <= CORRELATE_FRAMES:
				near.append(other.series)
		for event in events:
			if absi(int(event.frame) - int(finding.frame)) <= CORRELATE_FRAMES * 6:
				near.append("event:%s" % event.name)
		finding["correlates"] = near
		# A hitch that lines up with the recorder's own readback is suspect.
		finding["suspect_self_inflicted"] = _overhead_spike_near(series, int(finding.frame))

	return {"findings": findings, "series_analyzed": series.keys().size()}


static func _series_findings(series_name: String, data: Dictionary) -> Array:
	var values: Array = data.values
	var frames: Array = data.frames
	if values.size() < 8:
		return []
	var diffs: Array[float] = []
	for i in range(1, values.size()):
		diffs.append(float(values[i]) - float(values[i - 1]))
	var med := _median(diffs)
	var deviations: Array[float] = []
	for d in diffs:
		deviations.append(absf(d - med))
	var mad := _median(deviations)
	var out: Array = []
	for i in diffs.size():
		var z: float
		if mad > 0.0:
			z = absf(diffs[i] - med) / (MAD_TO_SIGMA * mad)
		else:
			# Piecewise-constant series: ANY movement is the event.
			z = Z_CAP if absf(diffs[i]) > 0.0 else 0.0
		if z < Z_THRESHOLD:
			continue
		var value_index := i + 1
		var reverts := value_index + 2 < values.size() \
			and absf(float(values[value_index + 2]) - float(values[value_index - 1])) \
				< absf(diffs[i]) * 0.25
		out.append({
			"series": series_name,
			"frame": frames[value_index],
			"z": minf(z, Z_CAP),
			"delta": diffs[i],
			"kind": "spike" if reverts else "step",
			"value_before": values[value_index - 1],
			"value_after": values[value_index],
		})
	return out


static func _overhead_spike_near(series: Dictionary, frame: int) -> bool:
	if not series.has("recorder.overhead_ms"):
		return false
	var overhead: Dictionary = series["recorder.overhead_ms"]
	for i in overhead.frames.size():
		if absi(int(overhead.frames[i]) - frame) <= CORRELATE_FRAMES and float(overhead.values[i]) > 25.0:
			return true
	return false


static func _median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var mid := sorted.size() / 2
	if sorted.size() % 2 == 1:
		return sorted[mid]
	return (sorted[mid - 1] + sorted[mid]) * 0.5
