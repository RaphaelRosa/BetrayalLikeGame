extends RefCounted
## lint_project: run registered validators (all, or a comma-separated subset —
## a string because array args survive bridges less reliably), one report per
## validator in the contract shape.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("validation", "Registered project validators: detection-only lint over authored content.")

	registry.register(DevkitTool.create("lint_project",
		"Run registered validators. Empty validators arg = all. Report shape per validator: {validator_name, issue_count, scanned, truncated, issues[]}.")
		.in_toolset("validation")
		.arg("validators", TYPE_STRING, "comma-separated validator names (empty = all)", {"default": ""})
		.arg("max_results", TYPE_INT, "issue cap per validator", {"default": 50})
		.with_handler(func(validators: String, max_results: int) -> Dictionary:
			var available: Array = runtime.validators.names()
			if available.is_empty():
				return {"ok": true, "note": "no validators registered", "checks": {}}
			var wanted: Array = available
			var unknown: Array = []
			if not validators.strip_edges().is_empty():
				wanted = []
				for name in validators.split(","):
					var trimmed := name.strip_edges()
					if runtime.validators.find(trimmed) != null:
						wanted.append(trimmed)
					else:
						unknown.append(trimmed)
			var checks := {}
			var total := 0
			for name in wanted:
				var report: Dictionary = runtime.validators.find(name).run({"max_results": max_results})
				checks[name] = report
				total += int(report.issue_count)
			return {
				"ok": total == 0,
				"total_issues": total,
				"checks": checks,
				"available_validators": available,
				"unknown_validators": unknown,
			}))
