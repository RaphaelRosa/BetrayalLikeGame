extends RefCounted
## The always-on Core toolset: orientation (doctor, get_usage_guide, the
## toolset meta-tools) and generic scene inspection. Nothing here names a game
## type — game vocabulary enters through the project's registration scripts.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")
const DevkitGuide := preload("res://addons/godot_devkit/core/devkit_guide.gd")
const DevkitGaps := preload("res://addons/godot_devkit/core/devkit_gaps.gd")

const MAX_TREE_NODES := 400
const MAX_FIND_RESULTS := 60


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("core", "Orientation and generic scene inspection. Always advertised.")

	registry.register(DevkitTool.create("get_usage_guide",
		"The manual for this server. CALL THIS FIRST.")
		.with_handler(func() -> Dictionary:
			return {"guide": DevkitGuide.read_guide()}))

	registry.register(DevkitTool.create("doctor",
		"Health snapshot: engine, scene, pause state, headless, live devkit instances, tool count.")
		.with_handler(func() -> Dictionary:
			var tree := runtime.get_tree()
			return {
				"engine": Engine.get_version_info().string,
				"uptime_seconds": Time.get_unix_time_from_system() - runtime.started_unix,
				"port": runtime.server.port,
				"listening": runtime.server.is_listening(),
				"tool_count": runtime.registry.tool_count(),
				"headless": DisplayServer.get_name() == "headless",
				"paused": tree.paused,
				"current_scene": str(tree.current_scene.scene_file_path) if tree.current_scene else "",
				"fps": Engine.get_frames_per_second(),
				"instances": runtime.get_script().read_instances(),
				"user_dir": OS.get_user_data_dir(),
			}))

	registry.register(DevkitTool.create("list_toolsets",
		"Enumerate toolsets beyond Core. Follow with describe_toolset for schemas; tools/call accepts any tool by name.")
		.with_handler(func() -> Dictionary:
			return {"toolsets": registry.list_toolsets()}))

	registry.register(DevkitTool.create("describe_toolset",
		"Full tool definitions (with input schemas) for one toolset.")
		.arg("toolset", TYPE_STRING, "toolset name from list_toolsets")
		.with_handler(func(toolset: String) -> Dictionary:
			return registry.describe_toolset(toolset)))

	registry.register(DevkitTool.create("get_scene_tree",
		"The live scene tree as nested nodes: name, class, script, visibility. Capped at %d nodes." % MAX_TREE_NODES)
		.arg("path", TYPE_STRING, "start node path (default: the scene root)", {"default": "/root"})
		.arg("depth", TYPE_INT, "maximum depth", {"default": 6})
		.with_handler(func(path: String, depth: int) -> Dictionary:
			var start := runtime.get_node_or_null(NodePath(path))
			if start == null:
				return {"error": "no node at '%s'" % path}
			var budget := [MAX_TREE_NODES]
			var tree := _describe_node(start, depth, budget)
			return {"tree": tree, "truncated": budget[0] <= 0}))

	registry.register(DevkitTool.create("get_node_properties",
		"Script/export properties of one node, plus its groups and signals.")
		.arg("path", TYPE_STRING, "absolute node path")
		.arg("filter", TYPE_STRING, "case-insensitive substring filter on property names", {"default": ""})
		.with_handler(func(path: String, filter: String) -> Dictionary:
			var node := runtime.get_node_or_null(NodePath(path))
			if node == null:
				return {"error": "no node at '%s'" % path}
			var props := {}
			for p in node.get_property_list():
				if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE == 0 \
					and p.usage & PROPERTY_USAGE_EDITOR == 0:
					continue
				if not filter.is_empty() and not String(p.name).containsn(filter):
					continue
				props[p.name] = _jsonable(node.get(p.name))
			return {
				"class": node.get_class(),
				"script": node.get_script().resource_path if node.get_script() else "",
				"properties": props,
				"groups": Array(node.get_groups()).map(func(g: StringName) -> String: return String(g)),
			}))

	registry.register(DevkitTool.create("find_nodes",
		"Find live nodes by class name or name substring (case-insensitive). Node paths in this project are load-bearing — this answers 'where is it NOW'.")
		.in_toolset("core")
		.arg("query", TYPE_STRING, "class name (exact) or node-name substring")
		.with_handler(func(query: String) -> Dictionary:
			var matches := []
			_find(runtime.get_tree().root, query, matches)
			return {"matches": matches, "truncated": matches.size() >= MAX_FIND_RESULTS}))

	registry.register(DevkitTool.create("set_node_property",
		"Set one property on a live node (indexed paths like 'position:x' work). A funnel bypass by nature — every use is logged as a tool gap; prefer the game's intent tools for anything a player could do.")
		.in_toolset("core")
		.arg("path", TYPE_STRING, "absolute node path")
		.arg("property", TYPE_STRING, "property name or indexed path")
		.arg("value", TYPE_STRING, "new value, parsed as JSON first, raw string otherwise")
		.with_handler(func(path: String, property: String, value: String) -> Dictionary:
			var node := runtime.get_node_or_null(NodePath(path))
			if node == null:
				return {"error": "no node at '%s'" % path}
			DevkitGaps.log_gap("set_node_property", "%s.%s = %s" % [path, property, value])
			var parsed: Variant = JSON.parse_string(value)
			var final: Variant = parsed if parsed != null or value.strip_edges() == "null" else value
			node.set_indexed(NodePath(property), final)
			return {"set": property, "now": _jsonable(node.get_indexed(NodePath(property)))}))


static func _find(node: Node, query: String, matches: Array) -> void:
	if matches.size() >= MAX_FIND_RESULTS:
		return
	if node.get_class() == query or String(node.name).containsn(query):
		matches.append({"path": str(node.get_path()), "class": node.get_class()})
	for child in node.get_children():
		_find(child, query, matches)


static func _describe_node(node: Node, depth: int, budget: Array) -> Dictionary:
	budget[0] -= 1
	var out := {
		"name": node.name,
		"class": node.get_class(),
	}
	var script: Variant = node.get_script()
	if script != null:
		out["script"] = script.resource_path
	if node is CanvasItem or node is Node3D:
		out["visible"] = node.visible
	if depth > 0 and budget[0] > 0 and node.get_child_count() > 0:
		var children := []
		for child in node.get_children():
			if budget[0] <= 0:
				break
			children.append(_describe_node(child, depth - 1, budget))
		out["children"] = children
	elif node.get_child_count() > 0:
		out["child_count"] = node.get_child_count()
	return out


## Best-effort JSON projection for property values.
static func _jsonable(value: Variant) -> Variant:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return value
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return String(value)
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_COLOR, TYPE_RECT2:
			return str(value)
		TYPE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY:
			var out := []
			for v in value:
				out.append(_jsonable(v))
			return out
		TYPE_DICTIONARY:
			var out := {}
			for k in value:
				out[str(k)] = _jsonable(value[k])
			return out
		TYPE_OBJECT:
			if value == null:
				return null
			if value is Resource and not String(value.resource_path).is_empty():
				return value.resource_path
			return "<%s>" % value.get_class()
		_:
			return str(value)
