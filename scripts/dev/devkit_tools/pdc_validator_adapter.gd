extends "res://addons/godot_devkit/validator/devkit_validator.gd"
## One adapter class for every PDC check surface: wraps an Array[String]
## error list into the contract report. Which surface it wraps is data
## (pdc_validators.gd), not a subclass per catalog.

var _name := ""
var _script_path := ""
var _check: Callable


func setup(name: String, script_path: String, check: Callable) -> void:
	_name = name
	_script_path = script_path
	_check = check


func validator_name() -> String:
	return _name


func description() -> String:
	return "wraps %s" % _script_path


func run(ctx: Dictionary) -> Dictionary:
	var errors: Array = _check.call()
	var issues: Array = []
	for message in errors:
		issues.append(make_issue(_script_path, String(message)))
	return make_report(issues, 1, int(ctx.get("max_results", 50)))
