## Renders the dungeon as it grows: one [RoomView] per placed room, a marker per
## door, a translucent ghost of the placement currently being chosen, and a
## camera that re-frames itself as the board spreads.
##
## Read-only, like every view in this project. It never mutates the board and
## never talks to the network — it just redraws whenever [MatchController] says
## the board changed.
##
## Doors are drawn here rather than in [RoomView] because a linked doorway
## belongs to two rooms and must be drawn exactly once.
##
## Ordering: [method MatchController.get_board] builds on demand, so this node
## may safely run before or after the controller's _ready().
class_name BoardView
extends Node3D

## Fraction of the framed board kept as margin.
const CAMERA_PADDING := 1.18
const CAMERA_YAW_DEGREES := -35.0
const CAMERA_PITCH_DEGREES := -52.0
## How fast the camera eases to a new framing when the board grows.
const CAMERA_LERP_SPEED := 3.0

@export var controller_path: NodePath = ^"../../MatchController"

var board: BoardGrid = null

@onready var _camera: Camera3D = $Camera3D

var _controller: MatchController = null
var _rooms_root: Node3D = null
var _doors_root: Node3D = null
var _ghost: RoomView = null
var _drawn_rooms: int = 0
var _target_size: float = 1.0


func _ready() -> void:
	_controller = get_node_or_null(controller_path) as MatchController
	if _controller == null:
		push_error("BoardView: no MatchController at %s" % controller_path)
		set_process(false)
		return
	board = _controller.get_board()

	_rooms_root = Node3D.new()
	_rooms_root.name = "Rooms"
	add_child(_rooms_root)
	_doors_root = Node3D.new()
	_doors_root.name = "Doors"
	add_child(_doors_root)

	_controller.board_changed.connect(_on_board_changed)
	_controller.draft_offered.connect(_on_draft_offered)
	_controller.draft_choice_changed.connect(_on_draft_choice_changed)
	_controller.draft_cleared.connect(_clear_ghost)
	# An orthogonal camera keeps its vertical extent on resize, so a narrower
	# window would clip the board's sides. Re-fit instead.
	get_viewport().size_changed.connect(_frame_camera)

	_redraw()
	_frame_camera()
	_camera.size = _target_size


## The camera eases rather than snaps: the board grows one room at a time, and a
## jump on every placement would be unreadable.
func _process(delta: float) -> void:
	if not is_equal_approx(_camera.size, _target_size):
		_camera.size = lerpf(_camera.size, _target_size, minf(delta * CAMERA_LERP_SPEED, 1.0))


#region Drawing

func _on_board_changed() -> void:
	_redraw()
	_frame_camera()


## Rooms are only ever added, so already-drawn ones are left alone. Doors DO
## change state — a placement can seal a neighbour's door several rooms away —
## so they are rebuilt wholesale. There are a few dozen of them; it is cheaper
## than tracking which ones moved.
func _redraw() -> void:
	for i in range(_drawn_rooms, board.room_count()):
		_rooms_root.add_child(RoomView.build(board, board.get_room(i)))
	_drawn_rooms = board.room_count()

	for child in _doors_root.get_children():
		child.queue_free()
	for door in board.doors:
		# A linked pair is one doorway: let the lower id draw it.
		if door.is_linked() and door.link_id < door.door_id:
			continue
		if door.is_sealed():
			continue # Bricked up; the wall says everything.
		_doors_root.add_child(_build_door_marker(door))


## A flat plank lying in the gap [RoomView] left in the wall. Brass once it
## joins two rooms, dim while it still leads into the dark.
func _build_door_marker(door: DungeonDoor) -> MeshInstance3D:
	var span := BoardConfig.CELL_SIZE * BoardConfig.DOOR_WIDTH_RATIO
	var across := BoardConfig.TILE_INSET * 2.0 + BoardConfig.WALL_THICKNESS * 2.0
	var along_x := door.dir == BoardConfig.DIR_EAST or door.dir == BoardConfig.DIR_WEST

	var mesh := BoxMesh.new()
	mesh.size = Vector3(across, BoardConfig.DOOR_THICKNESS, span) if along_x \
		else Vector3(span, BoardConfig.DOOR_THICKNESS, across)

	var node := MeshInstance3D.new()
	node.name = "Door%d" % door.door_id
	node.mesh = mesh
	node.material_override = _door_material(door.is_linked())
	node.position = door.world_position(BoardConfig.DOOR_THICKNESS * 0.5)
	return node

#endregion


#region The pending placement

func _on_draft_offered(_def_id: StringName, _option_count: int) -> void:
	_show_ghost()


func _on_draft_choice_changed(_index: int) -> void:
	_show_ghost()


func _show_ghost() -> void:
	_clear_ghost()
	var placement := _pending_placement()
	if placement == null:
		return
	_ghost = RoomView.build_ghost(placement)
	add_child(_ghost)
	# The ghost sits outside the placed board by definition — it is the room
	# about to be added. Frame it too, or the player is asked to judge a
	# placement they cannot see.
	_frame_camera()


func _pending_placement() -> RoomPlacement:
	if not _controller.has_pending_draft():
		return null
	var options := _controller.pending_options
	var index := _controller.pending_choice
	if index < 0 or index >= options.size():
		return null
	return options[index]


func _clear_ghost() -> void:
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null


#endregion


## Orthogonal and angled — a board seen from a chair, not a first-person view.
##
## The board is fitted by projecting its corners into camera space and taking
## the extents that come out, rather than guessing from the diagonal: at this
## yaw the footprint on screen is a rhombus, and guessing wastes most of the
## viewport.
func _frame_camera() -> void:
	var cells := board.used_bounds()
	var placement := _pending_placement()
	if placement != null:
		var def := RoomCatalog.get_def(placement.def_id)
		cells = cells.merge(Rect2i(placement.origin, def.footprint_after(placement.rotation)))

	var bounds := AABB(BoardConfig.cell_corner(cells.position), BoardConfig.rect_extents(cells))
	var center := BoardConfig.rect_center(cells)
	var basis := Basis.from_euler(Vector3(
		deg_to_rad(CAMERA_PITCH_DEGREES), deg_to_rad(CAMERA_YAW_DEGREES), 0.0
	))
	var to_camera_space := basis.inverse()

	var half_width := 0.0
	var half_height := 0.0
	var corners: Array[Vector3] = [
		bounds.position,
		bounds.position + Vector3(bounds.size.x, 0.0, 0.0),
		bounds.position + Vector3(0.0, 0.0, bounds.size.z),
		bounds.position + bounds.size,
	]
	for corner in corners:
		var local := to_camera_space * (corner - center)
		half_width = maxf(half_width, absf(local.x))
		half_height = maxf(half_height, absf(local.y))

	var viewport_size := get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / maxf(viewport_size.y, 1.0)
	# Far enough back to clear anything the dungeon could grow into.
	var distance := Vector2(bounds.size.x, bounds.size.z).length() + BoardConfig.CELL_SIZE * 8.0

	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	# Camera3D.size is the VERTICAL extent, so the horizontal requirement has to
	# be converted through the aspect ratio before the two are compared.
	_target_size = maxf(half_height * 2.0, half_width * 2.0 / aspect) * CAMERA_PADDING
	_camera.near = 0.1
	_camera.far = distance * 4.0
	# basis.z is the camera's backward axis, so this pulls it away from the board
	# along its own view direction.
	_camera.transform = Transform3D(basis, center + basis.z * distance)


static var _shared_door_materials: Dictionary[bool, StandardMaterial3D] = {}


static func _door_material(linked: bool) -> StandardMaterial3D:
	if not _shared_door_materials.has(linked):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.62, 0.45, 0.20) if linked else Color(0.24, 0.26, 0.32)
		material.roughness = 0.7
		_shared_door_materials[linked] = material
	return _shared_door_materials[linked]
