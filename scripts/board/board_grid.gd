## The board as it stands right now: the rooms placed so far, the cells they
## occupy, and the door sockets joining or bounding them.
##
## Unlike a pre-generated dungeon this GROWS. A match starts with one room — the
## entrance — and every other room arrives because someone opened a frontier
## door and a drafted room was placed against it.
##
## Two structures, two jobs:
##   [b]occupancy[/b] (cell -> room) answers "what is here", and is what makes a
##   candidate placement checkable in O(cells).
##   [b]doors[/b] answer "where can I go" and "what is left to explore". Rooms
##   that merely touch are NOT connected: they are connected when a pair of
##   their door sockets meet, which [method place] works out on arrival.
##
## [b]Replication.[/b] The board is never snapshotted. Every peer starts from
## the same fixed entrance and applies the same ordered stream of placement
## facts, so all peers hold an identical board with no layout on the wire. That
## makes the ORDER of placements part of the contract — see [MatchController].
##
## The grid is unbounded; coordinates may go negative.
class_name BoardGrid
extends RefCounted

var rooms: Array[DungeonRoom] = []
var doors: Array[DungeonDoor] = []

var _room_by_cell: Dictionary[Vector2i, int] = {}
var _doors_by_room: Dictionary[int, PackedInt32Array] = {}
var _placed_defs: Dictionary[StringName, bool] = {}


## The board every match begins with: the entrance tile alone, at a fixed origin
## and rotation. No seed, no randomness — this is identical in every match, and
## every seat starts on it.
static func create_starting_board() -> BoardGrid:
	var grid := BoardGrid.new()
	grid.place(RoomCatalog.entrance(),
		BoardConfig.ENTRANCE_ORIGIN, BoardConfig.ENTRANCE_ROTATION)
	return grid


#region Queries

func room_count() -> int:
	return rooms.size()


func get_room(room_id: int) -> DungeonRoom:
	if room_id < 0 or room_id >= rooms.size():
		return null
	return rooms[room_id]


func get_door(door_id: int) -> DungeonDoor:
	if door_id < 0 or door_id >= doors.size():
		return null
	return doors[door_id]


func room_id_at(cell: Vector2i) -> int:
	return int(_room_by_cell.get(cell, -1))


func room_at(cell: Vector2i) -> DungeonRoom:
	return get_room(room_id_at(cell))


func is_free(cell: Vector2i) -> bool:
	return not _room_by_cell.has(cell)


func has_placed(def_id: StringName) -> bool:
	return _placed_defs.has(def_id)


## Doors that still lead into the dark, in ascending id order.
func frontier_doors() -> Array[DungeonDoor]:
	var out: Array[DungeonDoor] = []
	for door in doors:
		if door.is_frontier():
			out.append(door)
	return out


func doors_of(room_id: int) -> Array[DungeonDoor]:
	var out: Array[DungeonDoor] = []
	for door_id in _doors_by_room.get(room_id, PackedInt32Array()):
		out.append(doors[door_id])
	return out


## Rooms reachable from here in one step — linked doors only. This is the graph
## movement and the AI walk; never use "footprints touch" as a substitute.
func neighbours(room_id: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for door in doors_of(room_id):
		if not door.is_linked():
			continue
		var partner := get_door(door.link_id)
		if partner != null and not out.has(partner.room_id):
			out.append(partner.room_id)
	return out


func door_between(first_id: int, second_id: int) -> DungeonDoor:
	for door in doors_of(first_id):
		if not door.is_linked():
			continue
		var partner := get_door(door.link_id)
		if partner != null and partner.room_id == second_id:
			return door
	return null


## The rooms to walk through to get from one to another, both ends included, or
## empty if there is no way. A single room in, a single room out.
##
## Breadth-first over the door graph, so the route is the fewest rooms — and it
## goes through DOORS, never through walls, which is the whole point: a piece that
## takes the straight line between two tiles walks through whatever is in the way.
##
## Rules the sim out of caring about this: a legal move is always to a neighbour
## and would be a two-room route every time. It exists for the VIEW, which can
## fall behind — a seat with four actions can be three rooms away by the time its
## piece has finished walking the first one, and the piece then has to make its
## own way there rather than cut the corner.
func route(from_room: int, to_room: int) -> PackedInt32Array:
	if get_room(from_room) == null or get_room(to_room) == null:
		return PackedInt32Array()
	if from_room == to_room:
		return PackedInt32Array([from_room])

	var came_from: Dictionary[int, int] = {from_room: from_room}
	var queue: Array[int] = [from_room]
	var head := 0
	while head < queue.size():
		var here := queue[head]
		head += 1
		if here == to_room:
			break
		for next_id in neighbours(here):
			if came_from.has(next_id):
				continue
			came_from[next_id] = here
			queue.append(next_id)

	if not came_from.has(to_room):
		return PackedInt32Array()
	var backwards := PackedInt32Array([to_room])
	var walk := to_room
	while walk != from_room:
		walk = came_from[walk]
		backwards.append(walk)
	backwards.reverse()
	return backwards


## Every placed room is reachable from the entrance. True by construction — a
## room only ever arrives attached to a door — so this is an invariant check,
## not a question the game asks at runtime.
func is_fully_connected() -> bool:
	if rooms.is_empty():
		return true
	var seen := {0: true}
	var frontier: Array[int] = [0]
	while not frontier.is_empty():
		for next_id in neighbours(frontier.pop_back()):
			if not seen.has(next_id):
				seen[next_id] = true
				frontier.append(next_id)
	return seen.size() == rooms.size()

#endregion


#region Placement

## Overlap test only — the grid has no edges. Placement legality for a DRAFT
## also requires connecting to the door being opened; that is
## [method legal_placements].
func can_place(def: RoomDef, at: Vector2i, rotation: int) -> bool:
	if def == null or has_placed(def.id):
		return false
	var extent := def.footprint_after(rotation)
	for y in extent.y:
		for x in extent.x:
			if _room_by_cell.has(at + Vector2i(x, y)):
				return false
	return true


## Every distinct way [param def] could be placed against [param door_id] so
## that one of its own doors meets it. The result is what the active seat gets
## to choose between; if it comes back empty the room cannot be used here at all
## and the deck should move on.
##
## Duplicates are removed by comparing the resulting footprint AND door layout,
## not the rotation number: a symmetric room has rotations that produce an
## identical board, and offering the player four identical options to cycle
## through would be nonsense.
func legal_placements(door_id: int, def: RoomDef) -> Array[RoomPlacement]:
	var out: Array[RoomPlacement] = []
	var door := get_door(door_id)
	if door == null or not door.is_frontier() or def == null:
		return out

	var target := door.target_cell()
	var needed := BoardConfig.opposite_direction(door.dir)
	var seen := {}
	for rotation in BoardConfig.ROTATIONS:
		for socket in def.sockets_after(rotation):
			if socket.z != needed:
				continue
			var at := target - Vector2i(socket.x, socket.y)
			if not can_place(def, at, rotation):
				continue
			var signature := _placement_signature(def, at, rotation)
			if seen.has(signature):
				continue
			seen[signature] = true
			out.append(RoomPlacement.create(def.id, at, rotation))
	return out


## Puts a room on the board and wires its doors. Returns null if the footprint
## does not fit or the room has already been used this match.
##
## Wiring is the interesting half. Each new socket either meets a matching
## socket on a neighbouring room (both become LINKED — this is where loops and
## shortcuts come from, since it happens on every side, not just the door that
## triggered the draft), faces open space (FRONTIER), or faces a neighbour's
## blank wall (SEALED). Existing frontier doors that the new room just blocked
## are sealed too: a door that leads into somebody's wall is dead.
func place(def: RoomDef, at: Vector2i, rotation: int) -> DungeonRoom:
	if not can_place(def, at, rotation):
		return null

	var room := DungeonRoom.create(rooms.size(), def, at, rotation)
	rooms.append(room)
	_placed_defs[def.id] = true
	for cell in room.cells():
		_room_by_cell[cell] = room.room_id

	var new_door_ids := PackedInt32Array()
	for socket in room.sockets(def):
		var door := DungeonDoor.create(
			doors.size(), room.room_id, Vector2i(socket.x, socket.y), socket.z)
		doors.append(door)
		new_door_ids.append(door.door_id)
	_doors_by_room[room.room_id] = new_door_ids

	_wire_new_doors(new_door_ids)
	_seal_doors_blocked_by(room)
	return room


## Marks a frontier door permanently dead — used when the deck holds nothing
## that could ever be placed against it.
func seal_door(door_id: int) -> bool:
	var door := get_door(door_id)
	if door == null or not door.is_frontier():
		return false
	door.state = DungeonDoor.State.SEALED
	return true

#endregion


#region World

## Cell rectangle actually covered by placed rooms. Grows as the dungeon does;
## used to frame the camera.
func used_bounds() -> Rect2i:
	if rooms.is_empty():
		return Rect2i()
	var bounds := rooms[0].rect()
	for i in range(1, rooms.size()):
		bounds = bounds.merge(rooms[i].rect())
	return bounds


func world_bounds() -> AABB:
	var bounds := used_bounds()
	return AABB(BoardConfig.cell_corner(bounds.position), BoardConfig.rect_extents(bounds))


func world_center() -> Vector3:
	return BoardConfig.rect_center(used_bounds())

#endregion


## Cheap checksum of the board as it stands. Every peer builds its own board by
## replaying placement facts, so logging this turns a divergence into one
## obvious line instead of a mystery. Comparable between peers on the same build.
func fingerprint() -> int:
	var parts: Array = []
	for room in rooms:
		parts.append([room.room_id, String(room.def_id), room.origin, room.rotation])
	for door in doors:
		parts.append([door.room_id, door.cell, door.dir, int(door.state), door.link_id])
	return hash(parts)


func describe() -> String:
	return "%d rooms, %d doors (%d frontier), #%d" % [
		rooms.size(), doors.size(), frontier_doors().size(), fingerprint(),
	]


#region Internals

func _wire_new_doors(new_door_ids: PackedInt32Array) -> void:
	for door_id in new_door_ids:
		var door := doors[door_id]
		var neighbour_id := room_id_at(door.target_cell())
		if neighbour_id == -1:
			continue # Leads into the dark: a frontier, which is the default.
		var partner := _socket_at(neighbour_id, door.target_cell(),
			BoardConfig.opposite_direction(door.dir))
		if partner != null and partner.is_frontier():
			door.state = DungeonDoor.State.LINKED
			door.link_id = partner.door_id
			partner.state = DungeonDoor.State.LINKED
			partner.link_id = door.door_id
		else:
			door.state = DungeonDoor.State.SEALED


## Frontier doors on other rooms that now point into [param room] but found no
## socket to pair with. They can never open onto anything, so they are dead.
func _seal_doors_blocked_by(room: DungeonRoom) -> void:
	for cell in room.cells():
		for dir in BoardConfig.ROTATIONS:
			var outside := cell + BoardConfig.step(dir)
			var neighbour_id := room_id_at(outside)
			if neighbour_id == -1 or neighbour_id == room.room_id:
				continue
			var inbound := _socket_at(neighbour_id, outside,
				BoardConfig.opposite_direction(dir))
			if inbound != null and inbound.is_frontier():
				inbound.state = DungeonDoor.State.SEALED


func _socket_at(room_id: int, cell: Vector2i, direction: int) -> DungeonDoor:
	for door in doors_of(room_id):
		if door.cell == cell and door.dir == direction:
			return door
	return null


## Identifies the board footprint a placement would produce, so two rotations of
## a symmetric room collapse into one option. Arrays hash by content, so this is
## usable directly as a dictionary key.
static func _placement_signature(def: RoomDef, at: Vector2i, rotation: int) -> Array:
	var sockets: Array[Vector3i] = []
	for socket in def.sockets_after(rotation):
		sockets.append(Vector3i(at.x + socket.x, at.y + socket.y, socket.z))
	sockets.sort()
	return [at, def.footprint_after(rotation), sockets]

#endregion
