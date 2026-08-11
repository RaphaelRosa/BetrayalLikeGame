## Renders the dungeon as it grows: one [RoomView] per placed room, a marker per
## door, one [PawnView] per seat, a translucent ghost of the placement currently
## being chosen, and a camera that follows whoever is on the clock.
##
## Read-only, like every view in this project. It never mutates the board or the
## roster and never talks to the network — it just redraws whenever
## [MatchController] says something changed.
##
## Doors are drawn here rather than in [RoomView] because a linked doorway
## belongs to two rooms and must be drawn exactly once. Pieces are drawn here for
## the same kind of reason: a room does not own the pieces standing on it, and
## they move between rooms that are drawn once and then left alone.
##
## Ordering: [method MatchController.get_board] and [method MatchController.get_pawns]
## build on demand, so this node may safely run before or after the controller's
## _ready().
## It also runs the board's half of a turn action: the HUD says "the player is
## choosing a room to move into", this node lights the legal ones up and reports
## which was clicked. It still decides nothing — the pick is offered by the HUD
## and validated by the server, exactly as a button press was.
class_name BoardView
extends Node3D

## The player clicked one of the targets offered by [method begin_pick].
signal target_picked(kind: StringName, id: int)
## The player dismissed the pick without choosing one.
signal pick_cancelled()
## Whether the board has been pushed off whatever it was following — dragged
## aside, pulled back, or both. The HUD offers the way back while this is true;
## nothing about the match reads it.
signal adrift_changed(adrift: bool)

## Kinds of thing [method begin_pick] can offer. Room ids, door ids and seat ids
## are all small integers, so the kind is what keeps them apart.
const PICK_ROOMS := &"room"
const PICK_DOORS := &"door"
const PICK_PAWNS := &"pawn"
## Monsters, by [member Foe.foe_id]. Its own kind rather than a flag on
## [constant PICK_PAWNS] for the reason all four are separate: they are all small
## integers, and the kind is the only thing keeping them apart.
const PICK_FOES := &"foe"

## Fraction of the framed area kept as margin.
const CAMERA_PADDING := 1.08
## Where the board is looked at from. The yaw is only the STARTING angle — the
## player orbits off it with a right-drag ([member _yaw]) — while the pitch is
## fixed for the match, because it is what makes this a board on a table rather
## than a map.
const CAMERA_YAW_DEGREES := -35.0
const CAMERA_PITCH_DEGREES := -52.0
## How fast the camera eases to a new framing.
const CAMERA_LERP_SPEED := 3.0
## Smallest square of cells the camera will frame — the whole of the zoom, since
## an orthogonal camera's distance changes nothing about how big things look.
##
## Low enough that a piece reads as a figure rather than a coloured dot, and that
## a dressed room is worth having dressed. It is not a free number: this is the
## floor, so it only bites in a small room, and whatever else has to be on screen
## — the ghost of a placement, every room being offered as a move — is merged into
## the focus before it applies. The camera pulls back on its own when there is
## more to see, and comes back in when there is not.
const CAMERA_MIN_CELLS := 3

## How far the player's wheel may pull the camera off the framing
## [method _frame_camera] chose, as a MULTIPLIER on that framing rather than a
## size of its own — see [member _zoom].
##
## Bounded because the framing it multiplies is the whole of the zoom: an
## orthogonal camera's distance changes nothing about how big anything looks, so
## nothing but a number stops a spun wheel from running away. The floor is about
## as close as the [constant CAMERA_MIN_CELLS] framing can be pushed before the
## walls of the room a piece is standing in are off screen.
##
## [constant ZOOM_MAX] is only the floor of the ceiling: the real one is
## [member _zoom_ceiling], which is however far out it takes to hold the whole
## dungeon. A fixed number would have meant that on a board of more than a dozen
## rooms, "let me see all of it" was a thing the player could ask for and not get.
const ZOOM_MIN := 0.45
const ZOOM_MAX := 3.0
## One notch of the wheel, as a RATIO. A fixed amount would crawl when zoomed out
## and jump when zoomed in, because the number it is stepping is itself the zoom.
const ZOOM_STEP := 1.12

## Degrees of orbit per pixel of right-drag. A drag across a third of a
## 1280-wide window is a bit over a quarter turn, which is the whole of what
## orbiting is for: looking round the wall standing between you and your own
## piece.
const ORBIT_DEGREES_PER_PIXEL := 0.32
## How far the mouse may travel with a button down and still count as a CLICK
## rather than a drag. Both buttons need it and both draw the line in the same
## place: a right-drag orbits and a right-click cancels, a left-drag slides the
## board and a left-click picks the target under it.
##
## Each pair shares a button and the press cannot tell them apart, so the decision
## is deferred to the release and this is where the line is drawn. Generous
## enough to survive the shove a real mouse takes as a button goes down, small
## enough that a deliberate drag is never read as a click.
const ORBIT_DEADZONE := 6.0

## How far past the dungeon's own edge the board may be slid, as a fraction of
## its size. Not zero — a room on the rim would otherwise be pinned to the edge of
## the window and impossible to look at properly — and not unbounded, because a
## board dragged into the dark is a player with nothing on screen to drag back.
const PAN_OVERSHOOT := 0.4

## A room is an area and can be clicked anywhere inside it. A door is a line on a
## wall and a piece is a point on a tile, so each takes the nearest offered one
## within this much of the click.
const DOOR_PICK_RADIUS := BoardConfig.CELL_SIZE * 0.45
const PAWN_PICK_RADIUS := BoardConfig.CELL_SIZE * 0.35
const HIGHLIGHT_THICKNESS := 0.03
## Side of the crate marking a room somebody left something in.
const DROPPED_SIZE := 0.5
## How far an offered door overhangs the doorway it sits in.
const DOOR_HIGHLIGHT_SPREAD := 1.5

@export var controller_path: NodePath = ^"../../MatchController"

var board: BoardGrid = null

@onready var _camera: Camera3D = $Camera3D

var _controller: MatchController = null
var _rooms_root: Node3D = null
var _doors_root: Node3D = null
var _pawns_root: Node3D = null
var _dropped_root: Node3D = null
var _highlights_root: Node3D = null
var _pawn_views: Dictionary[int, PawnView] = {}
## Where each piece was last told to stand. Kept because a view may be mid-walk,
## and a click should hit where the piece is going, not where it happens to be.
var _pawn_stands: Dictionary[int, Vector3] = {}
## Which room each piece was last DRAWN in — not where the roster says it is.
## The difference between the two is exactly the journey it still has to walk.
var _pawn_rooms: Dictionary[int, int] = {}
## The same three, for monsters. Kept in their own dictionaries rather than
## merged: a [member Pawn.slot_id] and a [member Foe.foe_id] are both small
## integers counting from zero, and one map holding both would collide on the
## first monster.
var _foe_views: Dictionary[int, PawnView] = {}
var _foe_stands: Dictionary[int, Vector3] = {}
var _foe_rooms: Dictionary[int, int] = {}
var _ghost: RoomView = null
var _drawn_rooms: int = 0
var _target_size: float = 1.0
var _target_center := Vector3.ZERO
var _center := Vector3.ZERO
var _distance: float = 1.0

# --- the camera the player owns ---
## What [method _frame_camera] last asked for, BEFORE the player's zoom. Kept
## apart from [member _target_size] so the two compose rather than overwrite each
## other: the framing is recomputed on every turn change, board change, foe move,
## draft and pick, and a zoom folded into it would be thrown away by the next one.
var _framed_size: float = 1.0
## The player's zoom, as a multiplier on [member _framed_size]. Multiplying rather
## than replacing is what keeps "the camera follows whoever is on the clock" true
## while the player is still allowed to lean in.
var _zoom: float = 1.0
## As far out as the wheel may go: [constant ZOOM_MAX], or however much further it
## takes to hold the whole dungeon, whichever is more. Recomputed on every
## re-framing, because both halves of it move — the board grows and the framing
## it multiplies changes with the room being followed.
var _zoom_ceiling: float = ZOOM_MAX
## The player's orbit, in degrees, added to [constant CAMERA_YAW_DEGREES] by
## [method _camera_basis] — which is the ONLY place either is read.
var _yaw: float = 0.0
## Whether the board has been slid off what it was following, and where it was
## slid to. While this is set the framing still tracks the turn — the SIZE is
## still chosen for whatever is happening — but the centre is the player's, and
## it stays theirs until they ask for the board back.
var _adrift := false
var _adrift_center := Vector3.ZERO
## What [signal adrift_changed] last said, so it is only said when it changes.
var _noted_adrift := false
## Whether a button is currently down, and how far the mouse has travelled since
## it went down. The travel is what decides, at the release, which of the two
## things that button means it was: cancel or orbit on the right, pick or slide on
## the left.
var _orbiting := false
var _orbit_travel: float = 0.0
var _panning := false
var _pan_travel: float = 0.0

# --- the pick in progress, if any ---
var _pick_kind: StringName = &""
var _pick_ids := PackedInt32Array()
var _highlights: Dictionary[int, MeshInstance3D] = {}
var _hovered: int = -1


func _ready() -> void:
	_controller = get_node_or_null(controller_path) as MatchController
	if _controller == null:
		push_error("BoardView: no MatchController at %s" % controller_path)
		set_process(false)
		# The camera controls re-frame, and re-framing reads the board — which
		# there is none of without a controller. Stop taking input as well as
		# processing, or a wheel notch on a broken scene is a crash on top of an
		# error nobody has read yet.
		set_process_unhandled_input(false)
		return
	board = _controller.get_board()

	_rooms_root = Node3D.new()
	_rooms_root.name = "Rooms"
	add_child(_rooms_root)
	_doors_root = Node3D.new()
	_doors_root.name = "Doors"
	add_child(_doors_root)
	_pawns_root = Node3D.new()
	_pawns_root.name = "Pawns"
	add_child(_pawns_root)
	_dropped_root = Node3D.new()
	_dropped_root.name = "Dropped"
	add_child(_dropped_root)
	_highlights_root = Node3D.new()
	_highlights_root.name = "Highlights"
	add_child(_highlights_root)

	_controller.board_changed.connect(_on_board_changed)
	_controller.pawns_changed.connect(_on_pawns_changed)
	_controller.foes_changed.connect(_on_foes_changed)
	_controller.items_changed.connect(_redraw_dropped)
	_controller.turn_changed.connect(_on_turn_changed)
	_controller.draft_offered.connect(_on_draft_offered)
	_controller.draft_choice_changed.connect(_on_draft_choice_changed)
	_controller.draft_cleared.connect(_clear_ghost)
	# An orthogonal camera keeps its vertical extent on resize, so a narrower
	# window would clip the sides of what it is framing. Re-fit instead.
	get_viewport().size_changed.connect(_frame_camera)

	_redraw()
	_build_pawns()
	_place_pawns(true)
	_redraw_dropped()
	_frame_camera()
	_camera.size = _target_size
	_center = _target_center
	_apply_camera()


## The camera eases rather than snaps, in both zoom and position: it follows a
## piece from room to room and re-frames every time the board grows, and a jump
## on each of those would be unreadable.
func _process(delta: float) -> void:
	var weight := minf(delta * CAMERA_LERP_SPEED, 1.0)
	var moved := false
	if not is_equal_approx(_camera.size, _target_size):
		_camera.size = lerpf(_camera.size, _target_size, weight)
		moved = true
	if not _center.is_equal_approx(_target_center):
		_center = _center.lerp(_target_center, weight)
		moved = true
	if moved:
		_apply_camera()


#region Drawing

func _on_board_changed() -> void:
	_redraw()
	# A placement can seal a door, which changes nothing about where pieces are
	# but everything about where they can go next.
	_place_pawns(false)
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
	var node := MeshInstance3D.new()
	node.name = "Door%d" % door.door_id
	node.mesh = _door_plank(door, BoardConfig.DOOR_THICKNESS)
	node.material_override = _door_material(door.is_linked())
	node.position = door.world_position(BoardConfig.DOOR_THICKNESS * 0.5)
	return node


## A plank lying flat in the gap [RoomView] left in the wall, spanning the
## doorway and crossing the gutter between the two tiles. [param spread] widens
## it past the doorway, which is how an offered door is told apart from a merely
## usable one by shape as well as by colour.
static func _door_plank(door: DungeonDoor, thickness: float, spread: float = 1.0) -> BoxMesh:
	var span := BoardConfig.CELL_SIZE * BoardConfig.DOOR_WIDTH_RATIO * spread
	var across := (BoardConfig.TILE_INSET * 2.0 + BoardConfig.WALL_THICKNESS * 2.0) * spread
	var along_x := door.dir == BoardConfig.DIR_EAST or door.dir == BoardConfig.DIR_WEST

	var mesh := BoxMesh.new()
	mesh.size = Vector3(across, thickness, span) if along_x \
		else Vector3(span, thickness, across)
	return mesh

#endregion


#region The pieces
# Seats are fixed for the match, so the views are built once and only ever moved.
# Which room a piece is in is simulation; where it stands inside that room is
# this node's business alone.

func _on_pawns_changed() -> void:
	_place_pawns(false)
	_place_foes(false)
	_frame_camera()


## Monsters arrive mid-match rather than at the start, so unlike the seats their
## views are built on demand — the haunt spawns them all at once and never adds
## another, so this runs exactly twice in a match: once with nothing to do.
func _on_foes_changed() -> void:
	for foe in _controller.get_foes().foes:
		if _foe_views.has(foe.foe_id):
			continue
		var view := PawnView.build_foe(foe)
		_foe_views[foe.foe_id] = view
		_pawns_root.add_child(view)
	_place_foes(false)
	_frame_camera()


func _on_turn_changed(_slot_id: int, _round_number: int) -> void:
	_frame_camera()


func _build_pawns() -> void:
	for pawn in _controller.get_pawns().pawns:
		var view := PawnView.build(pawn)
		_pawn_views[pawn.slot_id] = view
		_pawns_root.add_child(view)


## Pieces sharing a tile are spread around its centre, indexed by the roster's
## stable order, so nobody is hidden inside anybody else.
##
## [b]Seats and monsters are spread together.[/b] They have to be: a tile holds
## PIECES, and two rosters each spreading their own would put the first monster
## exactly on top of the first seat — which is the one tile arrangement that
## matters, because it is the one where a fight is happening.
func _place_pawns(instant: bool) -> void:
	var active := _controller.current_slot_id
	var by_room := _controller.get_pawns().by_room()
	var foes_by_room := _controller.get_foes().by_room()
	for room_id: int in by_room:
		var here: PackedInt32Array = by_room[room_id]
		var room := board.get_room(room_id)
		if room == null:
			continue
		var beside: PackedInt32Array = foes_by_room.get(room_id, PackedInt32Array())
		var shared := here.size() + beside.size()
		for i in here.size():
			var slot_id := here[i]
			var view: PawnView = _pawn_views.get(slot_id)
			if view == null:
				continue
			var stand := BoardConfig.pawn_stand(room.rect(), i, shared)
			_pawn_stands[slot_id] = stand
			var was: int = _pawn_rooms.get(slot_id, -1)
			_pawn_rooms[slot_id] = room_id
			if instant or was < 0 or was == room_id:
				# Same tile: the piece is only shuffling over to make room for
				# somebody else, and there is nothing to route around.
				view.move_to(stand, instant)
			else:
				view.walk_along(_walk_points(was, room_id, stand))
			view.set_active(slot_id == active)
			# A dead piece lies where it fell. It is still in the room and still
			# something the others walk round — see [method PawnView.set_downed].
			view.set_downed(_controller.get_pawns().is_dead(slot_id))


## The same for the monsters, taking the seats' places into account so the two
## share a tile rather than stand in each other.
##
## Slain ones are taken off the board; stunned ones are laid down and left there,
## because they can still be hit and are still in the way.
func _place_foes(instant: bool) -> void:
	var pawns_by_room := _controller.get_pawns().by_room()
	var by_room := _controller.get_foes().by_room()
	for foe in _controller.get_foes().foes:
		var view: PawnView = _foe_views.get(foe.foe_id)
		if view == null:
			continue
		view.visible = foe.is_standing()
		view.set_downed(foe.stunned)

	for room_id: int in by_room:
		var here: PackedInt32Array = by_room[room_id]
		var room := board.get_room(room_id)
		if room == null:
			continue
		# Seats first around the ring, monsters after them, so a piece does not jump
		# across the tile every time something else walks in.
		var seats: int = pawns_by_room.get(room_id, PackedInt32Array()).size()
		for i in here.size():
			var foe_id := here[i]
			var view: PawnView = _foe_views.get(foe_id)
			if view == null:
				continue
			var stand := BoardConfig.pawn_stand(room.rect(), seats + i, seats + here.size())
			_foe_stands[foe_id] = stand
			var was: int = _foe_rooms.get(foe_id, -1)
			_foe_rooms[foe_id] = room_id
			if instant or was < 0 or was == room_id:
				view.move_to(stand, instant)
			else:
				view.walk_along(_walk_points(was, room_id, stand))


## The route between two rooms as points to walk: the doorway of every link along
## the way, then where to stand at the end.
##
## A move is always to a neighbour, so this is usually one doorway — but the view
## can fall behind a fast seat, and then the piece has several rooms to cross and
## has to go through each door rather than across the walls between them. Falls
## back to the destination alone if there is somehow no route, which draws the
## old straight slide instead of refusing to move.
func _walk_points(from_room: int, to_room: int, stand: Vector3) -> PackedVector3Array:
	var points := PackedVector3Array()
	var rooms := board.route(from_room, to_room)
	for i in maxi(rooms.size() - 1, 0):
		var door := board.door_between(rooms[i], rooms[i + 1])
		if door != null:
			points.append(door.world_position())
	points.append(stand)
	return points

#endregion


#region What was left behind
# A pile in the corner of every room somebody has dropped something in. Rebuilt
# wholesale rather than tracked: there are a handful of them and they change only
# when a satchel does, which is rarely.

func _redraw_dropped() -> void:
	for child in _dropped_root.get_children():
		_dropped_root.remove_child(child)
		child.queue_free()

	var floors := _controller.get_items().floors
	for room_id: int in floors:
		var room := board.get_room(room_id)
		if room == null:
			continue
		var count: int = (floors[room_id] as Array).size()
		_dropped_root.add_child(_build_dropped_pile(room, count))


## One small crate, and a taller one for a bigger pile — enough to read "there is
## something here" from the camera's distance without drawing an item that has no
## model of its own.
func _build_dropped_pile(room: DungeonRoom, count: int) -> MeshInstance3D:
	var height := DROPPED_SIZE * (1.0 + minf(count - 1, 3) * 0.35)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(DROPPED_SIZE, height, DROPPED_SIZE)

	var node := MeshInstance3D.new()
	node.name = "Dropped%d" % room.room_id
	node.mesh = mesh
	node.material_override = _dropped_material()
	node.position = BoardConfig.dropped_spot(room.rect(), height * 0.5)
	return node

#endregion


#region Picking a target
# The board's half of a turn action. The HUD says what is being chosen and hands
# over the ids the SERVER would accept; this node lights them up, reports the
# click, and decides nothing. Cancelling and re-offering is cheap, so the HUD may
# call begin_pick() on every render.

## Offer [param ids] for the player to click. [param kind] is [constant PICK_ROOMS]
## or [constant PICK_DOORS]. An empty list ends the pick, so this is safe to call
## unconditionally.
func begin_pick(kind: StringName, ids: PackedInt32Array) -> void:
	if ids.is_empty():
		end_pick()
		return
	if kind == _pick_kind and ids == _pick_ids:
		return # Same offer as last frame; leave the highlights (and hover) alone.
	_pick_kind = kind
	_pick_ids = ids
	_hovered = -1
	_rebuild_highlights()
	# Nobody can click what is off screen, so whatever is on offer gets framed.
	_frame_camera()


func end_pick() -> void:
	if _pick_kind == &"":
		return
	_pick_kind = &""
	_pick_ids = PackedInt32Array()
	_hovered = -1
	_rebuild_highlights()
	_frame_camera()


## The board's input, in the order the two things that want it have to be tried:
## the camera always, the pick only while one is running. The camera goes first
## because it is the one that owns the right button until the release says
## otherwise — see [method _camera_input].
##
## Only on _unhandled_input, so a click that landed on a HUD button never also
## lands on the board behind it.
func _unhandled_input(event: InputEvent) -> void:
	if _camera_input(event):
		get_viewport().set_input_as_handled()
		return
	if _pick_kind == &"":
		return
	if event is InputEventMouseMotion:
		_set_hovered(_target_at((event as InputEventMouseMotion).position))
		return
	var click := event as InputEventMouseButton
	# The RELEASE, not the press. The left button slides the board as well as
	# picking off it, and [method _camera_input] keeps every press to itself until
	# the release says the mouse stayed put — exactly as the right button already
	# decided between an orbit and a cancel.
	if click == null or click.pressed:
		return
	if click.button_index != MOUSE_BUTTON_LEFT:
		return
	var id := _target_at(click.position)
	if id != -1:
		target_picked.emit(_pick_kind, id)
		get_viewport().set_input_as_handled()


## Which offered target is under [param screen], or -1. Rooms are areas, so the
## click just has to land inside one; doors are lines on a wall, so the nearest
## offered one wins if the click was close enough.
##
## The ray comes off the CAMERA, so it already knows wherever the player has
## orbited to — there is no angle written down here to keep in step with
## [method _camera_basis], and a rotated board is still clicked where it is drawn.
func _target_at(screen: Vector2) -> int:
	var from := _camera.project_ray_origin(screen)
	var direction := _camera.project_ray_normal(screen)
	var distance := BoardConfig.ray_floor_distance(from, direction)
	if distance < 0.0:
		return -1
	var point := from + direction * distance

	if _pick_kind == PICK_ROOMS:
		var room_id := board.room_id_at(BoardConfig.world_to_cell(point))
		return room_id if _pick_ids.has(room_id) else -1

	# Doors and pieces are both points rather than areas: take the nearest offered
	# one, and only if the click landed near enough to have meant it.
	var flat := Vector2(point.x, point.z)
	var best := -1
	var best_distance := DOOR_PICK_RADIUS
	if _pick_kind == PICK_PAWNS or _pick_kind == PICK_FOES:
		best_distance = PAWN_PICK_RADIUS
	for id in _pick_ids:
		if not _has_target_position(id):
			continue
		var at := _target_position(id)
		var gap := flat.distance_to(Vector2(at.x, at.z))
		if gap < best_distance:
			best_distance = gap
			best = id
	return best


## Whether an offered target still has a place on the board. A door can only go
## missing if the boards diverged; a piece has no stand until it has been drawn
## once.
func _has_target_position(id: int) -> bool:
	if _pick_kind == PICK_PAWNS:
		return _pawn_stands.has(id)
	if _pick_kind == PICK_FOES:
		return _foe_stands.has(id)
	return board.get_door(id) != null


## Where an offered target sits on the floor plane. Only valid once
## [method _has_target_position] says so.
func _target_position(id: int) -> Vector3:
	if _pick_kind == PICK_PAWNS:
		return _pawn_stands[id]
	if _pick_kind == PICK_FOES:
		return _foe_stands[id]
	return board.get_door(id).world_position(0.0)


func _set_hovered(id: int) -> void:
	if id == _hovered:
		return
	_hovered = id
	for target_id: int in _highlights:
		_highlights[target_id].material_override = _pick_material(target_id == _hovered)


func _rebuild_highlights() -> void:
	for child in _highlights_root.get_children():
		_highlights_root.remove_child(child)
		child.queue_free()
	_highlights.clear()
	for id in _pick_ids:
		var node: MeshInstance3D = null
		match _pick_kind:
			PICK_ROOMS: node = _build_room_highlight(id)
			PICK_DOORS: node = _build_door_highlight(id)
			PICK_PAWNS: node = _build_piece_highlight(_pawn_stands, "PawnTarget", id)
			PICK_FOES: node = _build_piece_highlight(_foe_stands, "FoeTarget", id)
		if node == null:
			continue
		node.material_override = _pick_material(false)
		_highlights[id] = node
		_highlights_root.add_child(node)


## A pool of light over the whole tile — the room is the thing being clicked, so
## the whole room lights up.
func _build_room_highlight(room_id: int) -> MeshInstance3D:
	var room := board.get_room(room_id)
	if room == null:
		return null
	var inset := BoardConfig.TILE_INSET
	var extents := room.world_extents()

	var mesh := BoxMesh.new()
	mesh.size = Vector3(extents.x - inset * 2.0, HIGHLIGHT_THICKNESS, extents.z - inset * 2.0)

	var node := MeshInstance3D.new()
	node.name = "RoomTarget%d" % room_id
	node.mesh = mesh
	# Just clear of the floor, and below the pieces standing on it.
	node.position = room.world_center(HIGHLIGHT_THICKNESS)
	return node


## The doorway itself, thickened and lifted clear of the plank already lying
## there, so an offered door reads as different from a merely usable one.
func _build_door_highlight(door_id: int) -> MeshInstance3D:
	var door := board.get_door(door_id)
	if door == null:
		return null
	var node := MeshInstance3D.new()
	node.name = "DoorTarget%d" % door_id
	node.mesh = _door_plank(door, BoardConfig.DOOR_THICKNESS * 2.0, DOOR_HIGHLIGHT_SPREAD)
	node.position = door.world_position(BoardConfig.DOOR_THICKNESS * 2.0)
	return node


## A ring of light around a piece that can be picked — somebody to hand something
## to, or something to swing at. One function for both, because a highlight under
## a figure is a highlight under a figure; only where the figure is standing
## differs, and that is the dictionary it is handed.
##
## Sits where the piece was last TOLD to stand rather than where its view
## currently is, so it does not slide about if a pick opens mid-step.
func _build_piece_highlight(stands: Dictionary[int, Vector3], label: String,
		id: int) -> MeshInstance3D:
	if not stands.has(id):
		return null
	var mesh := CylinderMesh.new()
	mesh.top_radius = PAWN_PICK_RADIUS
	mesh.bottom_radius = PAWN_PICK_RADIUS
	mesh.height = HIGHLIGHT_THICKNESS

	var node := MeshInstance3D.new()
	node.name = "%s%d" % [label, id]
	node.mesh = mesh
	# Above the active seat's own turn highlight, which may be under the same
	# piece — this one is the answer to a question, and has to win.
	node.position = stands[id] + Vector3(0.0, HIGHLIGHT_THICKNESS * 2.0, 0.0)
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


#region The camera the player owns
# Three verbs: the wheel zooms, a right-drag orbits, a left-drag slides the board
# about. None of them REPLACES a framing — the zoom multiplies it, the orbit turns
# it, and the slide offsets its centre — so all three survive the re-frame that
# arrives on every turn, placement and pick instead of being wiped by it. That is
# the whole reason there is a _framed_size as well as a _target_size, a _yaw as
# well as CAMERA_YAW_DEGREES, and an _adrift_center as well as a _target_center.
#
# The slide is the one that can lose the player: pushed far enough off, the board
# no longer shows them whose turn it is or what just happened. So it is answered
# by ONE key. Space puts the board back on whatever is happening and undoes the
# zoom with it, because a board pulled right out is just as lost as one dragged
# aside. The orbit is left alone — an angle is a preference, not a place, and
# turning the board never took anything off the screen.

## The player's camera controls. Returns whether the event was the camera's, so a
## drag is never also seen as a click by the pick below.
##
## [b]Both mouse buttons mean two things and neither press can tell them apart.[/b]
## So a press only starts watching and the RELEASE decides: a mouse that stayed
## within [constant ORBIT_DEADZONE] was a click — cancel on the right, pick on the
## left — and one that travelled was a drag whose orbit or slide has already
## happened on screen. Deciding at the press cancelled the pick under every orbit,
## and would now pick a room out from under every slide.
func _camera_input(event: InputEvent) -> bool:
	if event.is_action_pressed(&"ui_select"):
		recentre()
		return true

	var motion := event as InputEventMouseMotion
	if motion != null:
		if _panning:
			# The mask, not the press, is what says the button is still down. A
			# release that landed on a HUD button never reaches this node, and a
			# slide left waiting for one would carry on under a mouse holding
			# nothing.
			if (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_panning = false
				return false
			_pan_travel += motion.relative.length()
			_pan_by(motion.relative)
			return true
		if not _orbiting:
			return false
		_orbit_travel += motion.relative.length()
		# The X axis alone. The pitch is what makes this a board seen from a chair
		# rather than a map, and a player handed the other axis will flatten it.
		# Negated so the board follows the mouse rather than fleeing it.
		_set_yaw(_yaw - motion.relative.x * ORBIT_DEGREES_PER_PIXEL)
		return true

	var click := event as InputEventMouseButton
	if click == null:
		return false
	match click.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			# A wheel notch arrives as a press AND a release; act on one, swallow
			# both, or the release falls through to the pick as a stray click.
			if click.pressed:
				_set_zoom(_zoom / ZOOM_STEP)
			return true
		MOUSE_BUTTON_WHEEL_DOWN:
			if click.pressed:
				_set_zoom(_zoom * ZOOM_STEP)
			return true
		MOUSE_BUTTON_LEFT:
			if click.pressed:
				_panning = true
				_pan_travel = 0.0
				return true
			_panning = false
			# A release that stayed put is handed BACK: it is the click that picks
			# the target under it, and the pick below is the only thing that knows
			# whether there is one there.
			return _pan_travel > ORBIT_DEADZONE
		MOUSE_BUTTON_RIGHT:
			if click.pressed:
				_orbiting = true
				_orbit_travel = 0.0
				return true
			_orbiting = false
			if _orbit_travel <= ORBIT_DEADZONE and _pick_kind != &"":
				# It was a right-CLICK after all — the same escape hatch a tabletop
				# gives you by simply not putting the piece down.
				pick_cancelled.emit()
			return true
	return false


## Put the board back on whatever is happening: it follows the turn again and the
## zoom goes back to the framing chosen for it. Public because the HUD offers the
## same thing to a mouse — see [signal adrift_changed].
##
## The orbit is deliberately left where the player put it. It is an angle rather
## than a place, and nothing can be missed because of it.
func recentre() -> void:
	if not _is_adrift():
		return
	_adrift = false
	_zoom = 1.0
	_frame_camera()
	_note_adrift()


## Slide the board under the pointer by [param relative] pixels of mouse travel.
##
## The offset is built in the CAMERA's own axes and then dropped onto the floor
## along its view direction, which is what makes the ground stay stuck to the
## pointer: at this pitch a pixel of vertical mouse travel is a good deal more
## than a pixel of board, and the same drag covers different ground at every
## orbit. Scaled by the ortho size per pixel of viewport, so a drag moves the same
## amount of BOARD however far out the wheel has gone.
func _pan_by(relative: Vector2) -> void:
	var basis := _camera_basis()
	var forward := -basis.z
	if is_zero_approx(forward.y):
		return # Looking along the floor; nothing to drop onto. Cannot happen at this pitch.
	var per_pixel := _camera.size / maxf(get_viewport().get_visible_rect().size.y, 1.0)
	var offset := (basis.y * relative.y - basis.x * relative.x) * per_pixel
	offset -= forward * (offset.y / forward.y)

	if not _adrift:
		# Taken from where the camera IS rather than where it was heading: a slide
		# that began mid-ease would otherwise start with a jump to the end of it.
		_adrift = true
		_adrift_center = _center
	_adrift_center = _clamped_center(_adrift_center + offset)
	_target_center = _adrift_center
	# Straight there, not eased. Everything else the camera does is something the
	# board decided and is worth easing into; this one is the player's own hand,
	# and a hand that lags is a hand that overshoots.
	_center = _target_center
	_apply_camera()
	_note_adrift()


## Keeps the board on screen: the centre may go [constant PAN_OVERSHOOT] of the
## dungeon's size past its edge and no further.
func _clamped_center(center: Vector3) -> Vector3:
	var bounds := board.world_bounds()
	var slack := Vector3(bounds.size.x, 0.0, bounds.size.z) * PAN_OVERSHOOT
	return Vector3(
		clampf(center.x, bounds.position.x - slack.x, bounds.end.x + slack.x),
		center.y,
		clampf(center.z, bounds.position.z - slack.z, bounds.end.z + slack.z)
	)


## Whether the board is off where the turn would have put it. The zoom counts as
## much as the slide does: a player who has pulled right out to look at the whole
## dungeon wants the same key back.
func _is_adrift() -> bool:
	return _adrift or not is_equal_approx(_zoom, 1.0)


## Says so when that answer changes, and only then. Held rather than recomputed by
## the listener because it is asked on every mouse motion of a drag.
func _note_adrift() -> void:
	var adrift := _is_adrift()
	if adrift == _noted_adrift:
		return
	_noted_adrift = adrift
	adrift_changed.emit(adrift)


## All three of these RE-DERIVE rather than nudge what is already there: the zoom
## is a factor applied to whatever [method _frame_camera] last asked for, the
## orbit is an offset on the fixed yaw, and the slide is a centre of its own. So a
## re-frame arriving mid-drag — and one arrives on every turn, every placement and
## every pick — composes with the player's camera instead of fighting it.
func _set_zoom(zoom: float) -> void:
	var clamped := clampf(zoom, ZOOM_MIN, _zoom_ceiling)
	if is_equal_approx(clamped, _zoom):
		return
	_zoom = clamped
	# Only the TARGET moves. _process eases the camera onto it, so a spun wheel
	# reads as the board pulling back rather than as a cut, and it is the same
	# ease every other re-framing already uses.
	_target_size = _framed_size * _zoom
	_note_adrift()


func _set_yaw(yaw: float) -> void:
	_yaw = wrapf(yaw, -180.0, 180.0)
	# Re-frame first: the fit projects the focus into CAMERA space, so turning the
	# camera changes how much of the viewport the same rooms need — at this pitch
	# a long hall seen end-on and seen across are very different shapes.
	_frame_camera()
	# And place it here rather than leaving it to _process, which only looks when
	# the size or the centre is off its target. Neither has moved: the camera is in
	# the same place, pointing a different way, and _process would never notice.
	_apply_camera()

#endregion


## Orthogonal and angled — a board seen from a chair, not a first-person view.
##
## The framed area is fitted by projecting its corners into camera space and
## taking the extents that come out, rather than guessing from the diagonal: at
## this yaw the footprint on screen is a rhombus, and guessing wastes most of the
## viewport.
func _frame_camera() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var cells := _camera_focus()
	# What the BOARD needs, kept as its own number; the player's zoom is a factor
	# on top. Writing the product straight into _target_size would make every
	# re-frame — and there is one per turn — silently undo the zoom.
	_framed_size = _fit_size(cells)
	# However far out it takes to hold the whole dungeon, so "show me all of it" is
	# always a thing the wheel can reach — and re-clamped here rather than only at
	# the wheel, because the ceiling falls as well as rises: the framing under it
	# changes with every turn.
	_zoom_ceiling = maxf(ZOOM_MAX, _fit_size(board.used_bounds()) / maxf(_framed_size, 0.001))
	_zoom = clampf(_zoom, ZOOM_MIN, _zoom_ceiling)
	_target_size = _framed_size * _zoom
	# The size still follows the turn even while the player is holding the board
	# aside — what is on screen is still sized for what is happening. Only the
	# centre is theirs, and it stays theirs until they ask for the board back.
	_target_center = _adrift_center if _adrift else BoardConfig.rect_center(cells)
	# Pulled back off the WHOLE board, not off what is framed: the camera pans
	# around inside the dungeon, and a distance sized to one room would put the
	# near plane through the rooms in front of it.
	var whole := board.world_bounds().size
	_distance = Vector2(whole.x, whole.z).length() + BoardConfig.CELL_SIZE * 12.0
	_camera.near = 0.1
	_camera.far = _distance * 4.0


## How much view it takes to hold [param cells], as a [member Camera3D.size].
##
## Its own function because it is asked twice: once for what is happening, and
## once for the whole dungeon, which is what the wheel's ceiling is measured
## against. Two answers from one piece of arithmetic, so they can never disagree
## about what "all of it on screen" means.
func _fit_size(cells: Rect2i) -> float:
	var bounds := AABB(BoardConfig.cell_corner(cells.position), BoardConfig.rect_extents(cells))
	var center := BoardConfig.rect_center(cells)
	var to_camera_space := _camera_basis().inverse()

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
	# Camera3D.size is the VERTICAL extent, so the horizontal requirement has to
	# be converted through the aspect ratio before the two are compared.
	return maxf(half_height * 2.0, half_width * 2.0 / aspect) * CAMERA_PADDING


## The cells that must be in shot: the tile the seat on the clock is standing on,
## plus the ghost of a placement it is being asked to judge — a decision nobody
## can make about something off screen.
##
## Falls back to the whole board when no seat is on the clock, which is the load
## screen and the results screen.
func _camera_focus() -> Rect2i:
	var focus := Rect2i()
	var has_focus := false

	# Whoever is on the clock — and for one turn a round that is not a seat. The
	# dungeon's turn is a turn: its pieces walk the same door graph at the same
	# speed, and a camera that stayed parked on the last player's pawn while a
	# monster crossed three rooms off screen was the reason those rounds read as the
	# board rearranging itself.
	var standing := -1
	if _controller.dungeon_turn and _controller.acting_foe_id >= 0:
		var foe := _controller.get_foes().get_foe(_controller.acting_foe_id)
		if foe != null:
			standing = foe.room_id
	if standing < 0:
		var pawn := _controller.active_pawn()
		if pawn != null:
			standing = pawn.room_id
	var room := board.get_room(standing) if standing >= 0 else null
	if room != null:
		focus = room.rect()
		has_focus = true

	var placement := _pending_placement()
	if placement != null:
		var def := RoomCatalog.get_def(placement.def_id)
		var ghost := Rect2i(placement.origin, def.footprint_after(placement.rotation))
		focus = focus.merge(ghost) if has_focus else ghost
		has_focus = true

	# Nobody can click a room that is off screen. Doors need no such care: they
	# are on the edge of the room the piece is already standing in.
	if _pick_kind == PICK_ROOMS:
		for room_id in _pick_ids:
			var target := board.get_room(room_id)
			if target == null:
				continue
			focus = focus.merge(target.rect()) if has_focus else target.rect()
			has_focus = true

	if not has_focus:
		return board.used_bounds()
	return _grown_to(focus, CAMERA_MIN_CELLS)


## Grows a rectangle about its own centre until it is at least [param minimum]
## cells on both axes, so the camera keeps some dungeon around what it is
## following instead of pressing its nose against one tile.
static func _grown_to(rect: Rect2i, minimum: int) -> Rect2i:
	var grow := Vector2i(maxi(0, minimum - rect.size.x), maxi(0, minimum - rect.size.y))
	return Rect2i(rect.position - grow / 2, rect.size + grow)


## The fixed angle plus wherever the player has orbited to. Everything that
## derives from the camera's orientation goes through here — the fit in
## [method _frame_camera] as much as the placement in [method _apply_camera] — so
## there is exactly one place the yaw is known and the two can never disagree
## about which way the board is facing.
##
## No longer static, and that is the point: the yaw is now state.
func _camera_basis() -> Basis:
	return Basis.from_euler(Vector3(
		deg_to_rad(CAMERA_PITCH_DEGREES), deg_to_rad(CAMERA_YAW_DEGREES + _yaw), 0.0
	))


## basis.z is the camera's backward axis, so this pulls it away from whatever it
## is centred on along its own view direction.
func _apply_camera() -> void:
	var basis := _camera_basis()
	_camera.transform = Transform3D(basis, _center + basis.z * _distance)


static var _shared_door_materials: Dictionary[bool, StandardMaterial3D] = {}
static var _shared_pick_materials: Dictionary[bool, StandardMaterial3D] = {}
static var _shared_dropped_material: StandardMaterial3D = null


## Pale and shaded, deliberately unlike the cyan of something you are being asked
## to click: a pile on the floor is scenery until you are standing on it.
static func _dropped_material() -> StandardMaterial3D:
	if _shared_dropped_material == null:
		_shared_dropped_material = StandardMaterial3D.new()
		_shared_dropped_material.albedo_color = Color(0.72, 0.63, 0.42)
		_shared_dropped_material.roughness = 0.85
	return _shared_dropped_material


## Cold and bright, deliberately NOT the brass a linked door is drawn in: an
## amber highlight on a doorway is indistinguishable from the doorway itself.
## Sharing a palette with the placement ghost is fine — a pick and a draft can
## never be on screen at once, and both mean "not committed yet". Unshaded, so a
## target reads the same in a lit room and a dark one.
static func _pick_material(hovered: bool) -> StandardMaterial3D:
	if not _shared_pick_materials.has(hovered):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.80, 1.0, 1.0, 0.72) if hovered \
			else Color(0.42, 0.92, 1.0, 0.32)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_pick_materials[hovered] = material
	return _shared_pick_materials[hovered]


static func _door_material(linked: bool) -> StandardMaterial3D:
	if not _shared_door_materials.has(linked):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.62, 0.45, 0.20) if linked else Color(0.24, 0.26, 0.32)
		material.roughness = 0.7
		_shared_door_materials[linked] = material
	return _shared_door_materials[linked]
