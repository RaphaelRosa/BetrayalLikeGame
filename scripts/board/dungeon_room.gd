## A [RoomDef] actually placed on the board: which room, where, at what rotation.
##
## A room is the unit of play. Pawns stand [i]in[/i] a room, never on a
## particular cell of it, and move room-to-room through a [DungeonDoor]. Cells
## exist so a room can be bigger than its neighbours and so the 3D floor has a
## shape — they are geometry, not positions.
##
## Placed rooms are plain data with no node and no scene, which is what lets the
## server, the AI and the headless harness all reason about the board without a
## renderer. [RoomView] is the separate, purely visual half.
##
## A placement never changes once made, so unlike [PlayerSlot] a [DungeonRoom]
## reference is safe to hold for the rest of the match.
class_name DungeonRoom
extends RefCounted

## Placement order, and this room's index in [member BoardGrid.rooms]. This is
## what every other system keys off — the board's equivalent of
## [member PlayerSlot.slot_id]. The entrance is always room 0.
var room_id: int = -1

## Which hand-made room in [RoomCatalog] this is. Unique within a match: rooms
## never repeat.
var def_id: StringName = &""

## Minimum (−X, −Z) cell of the placed footprint.
var origin: Vector2i = Vector2i.ZERO

## Quarter turns clockwise the room was placed at, 0..3.
var rotation: int = 0

## Footprint in cells AFTER rotation, cached from the def at placement.
var size: Vector2i = Vector2i.ONE

var kind: StringName = &"chamber"


static func create(id: int, def: RoomDef, at: Vector2i, quarter_turns: int) -> DungeonRoom:
	var room := DungeonRoom.new()
	room.room_id = id
	room.def_id = def.id
	room.origin = at
	room.rotation = posmod(quarter_turns, BoardConfig.ROTATIONS)
	room.size = def.footprint_after(room.rotation)
	room.kind = def.kind
	return room


#region Footprint

func rect() -> Rect2i:
	return Rect2i(origin, size)


func cell_count() -> int:
	return size.x * size.y


func contains_cell(cell: Vector2i) -> bool:
	return cell.x >= origin.x and cell.x < origin.x + size.x \
		and cell.y >= origin.y and cell.y < origin.y + size.y


## Every cell of the footprint, row-major. The order is part of the contract:
## board wiring walks it, so a stable order keeps every peer in step.
func cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			out.append(origin + Vector2i(x, y))
	return out


## Board-space door sockets, as [code]Vector3i(cell_x, cell_y, direction)[/code].
## Needs the def because the sockets are authored there; [BoardGrid] materialises
## them into real [DungeonDoor]s at placement time, so this is mainly for
## previewing a room that has not been placed yet.
func sockets(def: RoomDef) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for socket in def.sockets_after(rotation):
		out.append(Vector3i(origin.x + socket.x, origin.y + socket.y, socket.z))
	return out

#endregion


#region World placement

## Centre of the room on the floor plane — where a pawn, prop or label goes.
func world_center(y: float = 0.0) -> Vector3:
	return BoardConfig.rect_center(rect(), y)


func world_extents() -> Vector3:
	return BoardConfig.rect_extents(rect())

#endregion


func describe() -> String:
	return "#%d %s @ (%d,%d) r%d" % [room_id, def_id, origin.x, origin.y, rotation]
