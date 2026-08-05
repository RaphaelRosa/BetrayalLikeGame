@tool
## Editor-only. Generates the floor-and-wall shell of one authored room as real,
## editable nodes, so an art scene can be dressed on top of geometry that is
## guaranteed to match what the game draws.
##
## Attach to the root of a room art scene (`scenes/rooms/room_template.tscn` is
## one ready to duplicate), point it at a [RoomCatalog] id, and press
## [b]Generate shell[/b]. The result lands under a child named `Shell`, owned by
## the edited scene so it saves with it — move it, replace a wall with a mesh,
## delete the floor, whatever. Pressing the button again rebuilds `Shell` from
## scratch and leaves every sibling you added alone, so keep dressing OUTSIDE it.
##
## The geometry comes from [method RoomView.build_template], the same code the
## game runs, so the shell is never a hand-made approximation that can drift.
##
## [b]This does not wire art into the game yet.[/b] Nothing loads these scenes at
## runtime — [RoomView] still generates its own boxes. This is the authoring half
## only; see `docs/board.md` §4.
class_name RoomArtScaffold
extends Node3D

const SHELL_NAME := &"Shell"

## Which authored room to scaffold. Leave blank to block out a room from
## [member size] and [member doors] directly, before it is in [RoomCatalog].
@export var room_id: String = "":
	set(value):
		room_id = value
		notify_property_list_changed()
		update_configuration_warnings()

## Footprint in cells, unrotated: [code]Vector2i(columns, rows)[/code]. Ignored
## unless [member room_id] is blank.
@export var size: Vector2i = Vector2i.ONE:
	set(value):
		size = Vector2i(maxi(value.x, 1), maxi(value.y, 1))
		update_configuration_warnings()

## Door sockets as [code]Vector3i(cell_x, cell_y, direction)[/code], direction
## being a [BoardConfig] DIR_* constant. Ignored unless [member room_id] is blank.
@export var doors: Array[Vector3i] = []:
	set(value):
		doors = value
		update_configuration_warnings()

@export_tool_button("Generate shell", "MeshInstance3D") var _generate := _generate_shell
@export_tool_button("Clear shell", "Remove") var _clear := _clear_shell


## The shell is an authoring reference, not shipped geometry — [RoomView] builds
## the real floor and walls, and it is the one that knows which doors got sealed.
## Dropping it here means the art scene still opens with its walls in the editor
## while the game never draws them twice. Committing a `Shell` is therefore
## optional: it costs nothing at runtime either way.
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var shell := get_node_or_null(NodePath(String(SHELL_NAME)))
	if shell == null:
		return
	# Freed outright rather than queued, so there is never a frame with the shell
	# and the generated walls overlapping.
	remove_child(shell)
	shell.free()


func _generate_shell() -> void:
	var def := _resolve_def()
	if def == null:
		push_error("RoomArtScaffold: no room \"%s\" in RoomCatalog." % room_id)
		return
	var errors := def.validation_errors()
	if not errors.is_empty():
		for error in errors:
			push_error("RoomArtScaffold: %s" % error)
		return

	_clear_shell()
	var shell := RoomView.build_template(def)
	shell.name = String(SHELL_NAME)
	add_child(shell)
	# Without an owner the generated nodes are invisible to the scene file and
	# vanish on save.
	_claim(shell, get_tree().edited_scene_root)
	print("RoomArtScaffold: generated shell for %s" % def.describe())


func _clear_shell() -> void:
	var existing := get_node_or_null(NodePath(String(SHELL_NAME)))
	if existing == null:
		return
	# Detached before freeing: queue_free() is deferred, so the name would still
	# be taken and a regenerated shell would come back as "Shell2".
	remove_child(existing)
	existing.queue_free()


func _resolve_def() -> RoomDef:
	if not room_id.is_empty():
		return RoomCatalog.get_def(StringName(room_id))
	return RoomDef.from_dict({"id": &"scaffold", "size": size, "doors": doors})


static func _claim(node: Node, scene_root: Node) -> void:
	if scene_root == null:
		return
	node.owner = scene_root
	for child in node.get_children():
		_claim(child, scene_root)


## Surfaces the same authoring mistakes the `--board` harness reports — a door
## outside the footprint or facing inwards — as a warning in the scene tree,
## before the shell is ever generated.
func _get_configuration_warnings() -> PackedStringArray:
	var def := _resolve_def()
	if def == null:
		return PackedStringArray(["No room \"%s\" in RoomCatalog." % room_id])
	return PackedStringArray(def.validation_errors())


func _validate_property(property: Dictionary) -> void:
	match property.name:
		"room_id":
			# A suggestion rather than a hard enum: the id may not exist yet.
			property.hint = PROPERTY_HINT_ENUM_SUGGESTION
			property.hint_string = ",".join(_catalog_ids())
		"size", "doors":
			if not room_id.is_empty():
				property.usage &= ~PROPERTY_USAGE_EDITOR


static func _catalog_ids() -> PackedStringArray:
	var ids := PackedStringArray([String(RoomCatalog.ENTRANCE_ID)])
	for room_id_value in RoomCatalog.draftable_ids():
		ids.append(String(room_id_value))
	return ids
