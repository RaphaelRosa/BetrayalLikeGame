extends RefCounted
## One MCP tool: name, description, args table, handler. The args table is the
## single source of truth — the JSON schema, the argument validation/coercion
## and the positional invocation are all derived from it, so they cannot drift.
##
## The handler may be a coroutine (it can await); the dispatcher always awaits.
## It returns a Dictionary. A returned {"error": "..."} marks the call failed.
## No class_name on purpose: the devkit is excluded from exports and loaded by
## path, and must not touch the project's global namespace.

var name: String = ""
var description: String = ""
var toolset: String = "core"
var handler: Callable
## Each arg: {name, type: Variant.Type, description, optional: bool, default}
var args: Array[Dictionary] = []


static func create(tool_name: String, tool_description: String) -> RefCounted:
	var tool: RefCounted = load("res://addons/godot_devkit/core/devkit_tool.gd").new()
	tool.name = tool_name
	tool.description = tool_description
	return tool


func in_toolset(set_name: String) -> RefCounted:
	toolset = set_name
	return self


func arg(arg_name: String, type: Variant.Type, arg_description: String, extra: Dictionary = {}) -> RefCounted:
	var entry := {
		"name": arg_name,
		"type": type,
		"description": arg_description,
		"optional": extra.get("optional", extra.has("default")),
		"default": extra.get("default"),
	}
	args.append(entry)
	return self


func with_handler(callable: Callable) -> RefCounted:
	handler = callable
	return self


## Startup-time authoring check: the args table and the handler must agree.
func authoring_error() -> String:
	if name.is_empty():
		return "tool with empty name"
	if not handler.is_valid():
		return "%s: handler is not valid" % name
	var expected := handler.get_argument_count()
	if expected != args.size():
		return "%s: handler takes %d args but the table declares %d" % [name, expected, args.size()]
	return ""


## MCP inputSchema derived from the args table.
func input_schema() -> Dictionary:
	var properties := {}
	var required: Array[String] = []
	for a in args:
		properties[a.name] = {
			"type": _json_type(a.type),
			"description": a.description,
		}
		if not a.optional:
			required.append(a.name)
	var schema := {"type": "object", "properties": properties}
	if not required.is_empty():
		schema["required"] = required
	return schema


func definition() -> Dictionary:
	return {"name": name, "description": description, "inputSchema": input_schema()}


## Validate+coerce incoming arguments into a positional array for the handler.
## Returns {ok: bool, values: Array, error: String}.
func bind_arguments(arguments: Dictionary) -> Dictionary:
	var values := []
	for a in args:
		if not arguments.has(a.name):
			if a.optional:
				values.append(a.default)
				continue
			return {"ok": false, "values": [], "error": "missing required argument '%s'" % a.name}
		var raw: Variant = arguments[a.name]
		var coerced: Variant = _coerce(raw, a.type)
		if coerced == null and a.type != TYPE_NIL and typeof(raw) != TYPE_NIL:
			return {"ok": false, "values": [],
				"error": "argument '%s' expects %s, got %s" % [a.name, type_string(a.type), type_string(typeof(raw))]}
		values.append(coerced)
	return {"ok": true, "values": values, "error": ""}


static func _coerce(value: Variant, target: Variant.Type) -> Variant:
	if typeof(value) == target:
		return value
	match target:
		TYPE_INT:
			# JSON numbers arrive as floats.
			if typeof(value) == TYPE_FLOAT and is_equal_approx(value, roundf(value)):
				return int(value)
		TYPE_FLOAT:
			if typeof(value) == TYPE_INT:
				return float(value)
		TYPE_STRING:
			if typeof(value) in [TYPE_INT, TYPE_FLOAT, TYPE_STRING_NAME]:
				return str(value)
		TYPE_BOOL:
			pass  # never coerce into bool — too easy to hide a bug
		TYPE_DICTIONARY, TYPE_ARRAY:
			pass
	return null


static func _json_type(type: Variant.Type) -> String:
	match type:
		TYPE_INT: return "integer"
		TYPE_FLOAT: return "number"
		TYPE_BOOL: return "boolean"
		TYPE_DICTIONARY: return "object"
		TYPE_ARRAY: return "array"
		_: return "string"
