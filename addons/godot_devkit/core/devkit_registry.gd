extends RefCounted
## The tool registry: names -> tools, grouped into toolsets, with retained
## registration callables so load order never matters (the Raptor
## RegisterExternalTool seam, in GDScript). The devkit registers its generic
## toolsets; the game registers its own through the
## `devkit/registration_scripts` project setting — neither edits the other.
##
## Discovery mode (Raptor parity): tools/list advertises only the "core"
## toolset plus the meta-tools; everything else is found via list_toolsets /
## describe_toolset, and tools/call accepts any registered name either way.

const CORE_TOOLSET := "core"

var _tools: Dictionary = {}          # name -> devkit_tool
var _toolsets: Dictionary = {}       # name -> {description: String, tools: Array[String]}
var _registrations: Array[Callable] = []
var _flushed := false
var discovery_mode := true


func register_toolset(toolset_name: String, description: String) -> void:
	if not _toolsets.has(toolset_name):
		_toolsets[toolset_name] = {"description": description, "tools": []}
	else:
		_toolsets[toolset_name]["description"] = description


func register(tool: RefCounted) -> void:
	var authoring := String(tool.authoring_error())
	if not authoring.is_empty():
		push_warning("[devkit] refusing tool: %s" % authoring)
		return
	if _tools.has(tool.name):
		# Collision-safe like Raptor's reflected path: warn and skip, never
		# silently overwrite.
		push_warning("[devkit] duplicate tool name '%s' — keeping the first" % tool.name)
		return
	_tools[tool.name] = tool
	if not _toolsets.has(tool.toolset):
		_toolsets[tool.toolset] = {"description": "", "tools": []}
	_toolsets[tool.toolset]["tools"].append(tool.name)


## Retained-factory seam. The callable receives this registry and registers
## its tools. Safe to call before or after flush().
func add_registration(callable: Callable) -> void:
	_registrations.append(callable)
	if _flushed:
		callable.call(self)


## Run every retained registration. Called once when the server starts.
func flush() -> void:
	if _flushed:
		return
	_flushed = true
	for callable in _registrations:
		callable.call(self)


func find_tool(tool_name: String) -> RefCounted:
	return _tools.get(tool_name)


func tool_count() -> int:
	return _tools.size()


## MCP tools/list payload. Deterministic order (sorted by name) so clients can
## cache and prompt-cache effectively.
func list_tools() -> Array:
	var names := _tools.keys()
	names.sort()
	var out := []
	for n in names:
		if discovery_mode and _tools[n].toolset != CORE_TOOLSET:
			continue
		out.append(_tools[n].definition())
	return out


func list_toolsets() -> Array:
	var names := _toolsets.keys()
	names.sort()
	var out := []
	for n in names:
		out.append({
			"name": n,
			"description": _toolsets[n]["description"],
			"tool_count": _toolsets[n]["tools"].size(),
		})
	return out


func describe_toolset(toolset_name: String) -> Dictionary:
	if not _toolsets.has(toolset_name):
		return {"error": "unknown toolset '%s'; call list_toolsets" % toolset_name}
	var tool_names: Array = _toolsets[toolset_name]["tools"].duplicate()
	tool_names.sort()
	var defs := []
	for n in tool_names:
		defs.append(_tools[n].definition())
	return {
		"name": toolset_name,
		"description": _toolsets[toolset_name]["description"],
		"tools": defs,
	}
