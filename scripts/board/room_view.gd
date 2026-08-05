## The 3D half of one placed [DungeonRoom]: a floor tile plus wall segments
## around its perimeter, with a gap wherever a usable door leaves the room.
##
## Purely presentational. It reads the board and never writes to it, so nothing
## here can desync anything — the simulation runs identically with this node
## absent, which is exactly how the headless harness runs.
##
## Geometry is generated in [method build] BEFORE the node enters the tree, so
## it does not depend on _ready() ordering.
class_name RoomView
extends Node3D

var room: DungeonRoom

## Board-space [code]Vector3i(cell_x, cell_y, direction)[/code] edges that get no
## wall segment. A sealed door is NOT in here: it is bricked up, so it looks
## exactly like the wall it has become.
var doorways: Array[Vector3i] = []

## Wall features keyed by the same packed edge, so a solid wall can still read as
## something — the entrance gate, for instance.
var features: Dictionary[Vector3i, StringName] = {}

var is_ghost: bool = false


## The room as placed. [param board] supplies the door states.
static func build(board: BoardGrid, placed: DungeonRoom) -> RoomView:
	var open_edges: Array[Vector3i] = []
	for door in board.doors_of(placed.room_id):
		if not door.is_sealed():
			open_edges.append(Vector3i(door.cell.x, door.cell.y, door.dir))
	var def := RoomCatalog.get_def(placed.def_id)
	return _make(def, placed, open_edges, _features_of(def, placed), false)


## A translucent preview of a placement that has not happened yet. Every socket
## is drawn open, because none of them have met anything to be sealed against.
static func build_ghost(placement: RoomPlacement) -> RoomView:
	return _unplaced(RoomCatalog.get_def(placement.def_id),
		placement.origin, placement.rotation, true)


## The bare shell of [param def] — floor plus walls, every socket open — at the
## grid origin and unrotated, which is the space rooms are authored in.
##
## Editor-side scaffolding for [RoomArtScaffold]: it is the surface an art scene
## is dressed on top of. The game never calls this. Takes the def rather than an
## id so a room can be blocked out before it exists in [RoomCatalog].
static func build_template(def: RoomDef) -> RoomView:
	return _unplaced(def, Vector2i.ZERO, 0, false)


static func _unplaced(def: RoomDef, origin: Vector2i, rotation: int, ghost: bool) -> RoomView:
	var preview := DungeonRoom.create(-1, def, origin, rotation)
	return _make(def, preview, preview.sockets(def), _features_of(def, preview), ghost)


# Takes the def explicitly rather than looking it up: a scaffolded room may not
# be in the catalog yet.
static func _features_of(def: RoomDef, placed: DungeonRoom) -> Dictionary[Vector3i, StringName]:
	var out: Dictionary[Vector3i, StringName] = {}
	if def == null:
		return out
	for feature in def.features_after(placed.rotation):
		var cell: Vector2i = placed.origin + (feature["cell"] as Vector2i)
		out[Vector3i(cell.x, cell.y, int(feature["dir"]))] = feature["feature"]
	return out


static func _make(def: RoomDef, placed: DungeonRoom, open_edges: Array[Vector3i],
		wall_features: Dictionary[Vector3i, StringName], ghost: bool) -> RoomView:
	var view := RoomView.new()
	view.room = placed
	view.doorways = open_edges
	view.features = wall_features
	view.is_ghost = ghost
	view.name = "Ghost" if ghost else "Room%d" % placed.room_id
	view._add_floor()
	view._add_walls()
	# A ghost stays bare: it is a translucent "could go here", and dressing it
	# would read as a room that has already been placed.
	if not ghost:
		view._add_art(def)
	return view


## The room's authored art scene, moved into place. Optional by design — a room
## without one is the plain shell, which is how every room starts.
##
## The art only ever dresses: the floor, the walls and the sealed doors above are
## still this view's job, because door state is decided per placement and a door
## can be sealed by a room placed several rooms away, long after the art is fixed.
func _add_art(def: RoomDef) -> void:
	if def == null or def.art_path.is_empty():
		return
	var packed := ResourceLoader.load(def.art_path) as PackedScene
	if packed == null:
		push_warning("RoomView: %s has no art scene at %s" % [def.id, def.art_path])
		return
	var art := packed.instantiate()
	if not art is Node3D:
		push_warning("RoomView: art root of %s is %s, not a Node3D" % [def.id, art.get_class()])
		art.free()
		return
	art.name = "Art"
	# Authored unrotated at the grid origin, so it needs the whole placement
	# transform. def.size is the UNROTATED footprint — room.size is already turned.
	(art as Node3D).transform = BoardConfig.room_transform(def.size, room.origin, room.rotation)
	add_child(art)


func _add_floor() -> void:
	var inset := BoardConfig.TILE_INSET
	var extents := room.world_extents()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(
		extents.x - inset * 2.0, BoardConfig.FLOOR_THICKNESS, extents.z - inset * 2.0
	)

	var slab := MeshInstance3D.new()
	slab.name = "Floor"
	slab.mesh = mesh
	slab.material_override = _floor_material()
	# Hangs below the floor plane so the walkable surface is exactly y == 0.
	slab.position = room.world_center(-BoardConfig.FLOOR_THICKNESS * 0.5)
	add_child(slab)


## One segment per outward-facing cell edge. Interior edges (the neighbouring
## cell belongs to this same room) produce nothing, and neither do usable doors —
## that missing segment IS the doorway.
func _add_walls() -> void:
	for cell in room.cells():
		for dir in BoardConfig.ROTATIONS:
			if room.contains_cell(cell + BoardConfig.step(dir)):
				continue
			var edge := Vector3i(cell.x, cell.y, dir)
			if doorways.has(edge):
				continue
			_add_wall_segment(cell, dir, features.get(edge, &""))


func _add_wall_segment(cell: Vector2i, dir: int, feature: StringName) -> void:
	var inset := BoardConfig.TILE_INSET
	var thickness := BoardConfig.WALL_THICKNESS
	var step := BoardConfig.step(dir)
	var perpendicular := Vector2i(absi(step.y), absi(step.x))

	# Segments of neighbouring cells on the same wall must butt together, so a
	# segment is a full cell long — except at the ends of the wall, where it is
	# trimmed back to the inset tile edge and the centre shifts to match.
	var open_before := room.contains_cell(cell - perpendicular)
	var open_after := room.contains_cell(cell + perpendicular)
	var length := BoardConfig.CELL_SIZE
	var shift := 0.0
	if not open_before:
		length -= inset
		shift += inset * 0.5
	if not open_after:
		length -= inset
		shift -= inset * 0.5

	var height := BoardConfig.WALL_HEIGHT
	var mesh := BoxMesh.new()
	if step.y == 0:
		mesh.size = Vector3(thickness, height, length)
	else:
		mesh.size = Vector3(length, height, thickness)

	# Pushed inwards from the cell edge so the wall's outer face lands exactly on
	# the inset tile boundary, leaving a clean gutter between adjacent rooms.
	var offset := BoardConfig.CELL_SIZE * 0.5 - inset - thickness * 0.5

	var wall := MeshInstance3D.new()
	wall.name = "Wall_%d_%d_%d" % [cell.x, cell.y, dir]
	wall.mesh = mesh
	wall.material_override = _wall_material(feature)
	wall.position = BoardConfig.cell_center(cell, height * 0.5) \
		+ BoardConfig.step_to_world(dir) * offset \
		+ Vector3(perpendicular.x, 0.0, perpendicular.y) * shift
	add_child(wall)


#region Materials
# Walls are shared; floors are per room so each tile can carry a slightly
# different stone tone. A dungeon tops out at the deck size, so that is a couple
# of dozen tiny materials — not worth pooling, and the variation is what sells
# "laid out on a table" over "one extruded mesh".

static var _shared_walls: Dictionary[StringName, StandardMaterial3D] = {}
static var _ghost_material: StandardMaterial3D = null

const _STONE_DARK := Color(0.30, 0.30, 0.34)
const _STONE_LIGHT := Color(0.46, 0.45, 0.42)
const _ENTRANCE_TINT := Color(0.42, 0.52, 0.38)
const _TREASURE_TINT := Color(0.52, 0.46, 0.28)


func _floor_material() -> StandardMaterial3D:
	if is_ghost:
		return _ghost()
	var material := StandardMaterial3D.new()
	match room.kind:
		&"entrance":
			material.albedo_color = _ENTRANCE_TINT
		&"treasure":
			material.albedo_color = _TREASURE_TINT
		_:
			# Deterministic per room id, so a given dungeon always looks the same.
			var t := float(absi(hash(room.def_id)) % 1000) / 1000.0
			material.albedo_color = _STONE_DARK.lerp(_STONE_LIGHT, t)
	material.roughness = 0.95
	return material


func _wall_material(feature: StringName) -> StandardMaterial3D:
	if is_ghost:
		return _ghost()
	if not _shared_walls.has(feature):
		var material := StandardMaterial3D.new()
		# The gate is the wall the party came in through: lore, not a way out.
		material.albedo_color = Color(0.44, 0.31, 0.16) if feature == RoomDef.FEATURE_GATE \
			else Color(0.19, 0.18, 0.21)
		material.roughness = 1.0
		_shared_walls[feature] = material
	return _shared_walls[feature]


static func _ghost() -> StandardMaterial3D:
	if _ghost_material == null:
		_ghost_material = StandardMaterial3D.new()
		_ghost_material.albedo_color = Color(0.55, 0.85, 1.0, 0.35)
		_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _ghost_material

#endregion
