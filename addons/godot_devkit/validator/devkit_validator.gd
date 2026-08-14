extends RefCounted
## Validator base: read-only, detection-only, main thread. The report shape is
## a CONTRACT, byte-compatible with RaptorValidator's — {validator_name,
## issue_count, scanned, truncated, issues:[{asset_path, asset_name,
## asset_class, message, suggestion, severity}]} — so tooling written against
## either engine's lint output reads both.

const SEVERITY_INFO := "info"
const SEVERITY_WARNING := "warning"
const SEVERITY_ERROR := "error"


func validator_name() -> String:
	return "unnamed"


func description() -> String:
	return ""


## ctx: {path_filter: String, max_results: int}. Override in subclasses.
func run(_ctx: Dictionary) -> Dictionary:
	return make_report([], 0)


func make_report(issues: Array, scanned: int, max_results: int = 50) -> Dictionary:
	var truncated := issues.size() > max_results
	return {
		"validator_name": validator_name(),
		"issue_count": issues.size(),
		"scanned": scanned,
		"truncated": truncated,
		"issues": issues.slice(0, max_results),
	}


static func make_issue(asset_path: String, message: String, severity: String = SEVERITY_ERROR, suggestion: String = "") -> Dictionary:
	return {
		"asset_path": asset_path,
		"asset_name": asset_path.get_file(),
		"asset_class": "",
		"message": message,
		"suggestion": suggestion,
		"severity": severity,
	}
