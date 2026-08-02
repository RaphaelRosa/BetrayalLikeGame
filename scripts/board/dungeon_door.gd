## One door socket on one placed room.
##
## A doorway between two rooms is TWO of these — each room authored its own door
## and they were found to meet — paired through [member link_id]. That is the
## honest model for hand-made rooms: a door belongs to the room that was drawn
## with it, and connecting is something that happens to a pair of them.
##
## The three states are the whole exploration mechanic:
## [codeblock]
##   FRONTIER  faces empty space. Opening it drafts a room.
##   LINKED    paired with another room's socket. This is a move.
##   SEALED    faces another room's blank wall, or the deck ran dry. Dead.
## [/codeblock]
class_name DungeonDoor
extends RefCounted

enum State {
	FRONTIER, ## Unexplored: opening this door drafts and places a new room.
	LINKED,   ## Joined to another room's socket. The only state you can walk.
	SEALED,   ## Permanently blocked. Never becomes anything else.
}

## Index into [member BoardGrid.doors].
var door_id: int = -1

## The room this socket belongs to. A door always has exactly one owner.
var room_id: int = -1

## Board cell inside [member room_id] that the socket sits on.
var cell: Vector2i = Vector2i.ZERO

## Outward direction, a [BoardConfig] DIR_* constant.
var dir: int = 0

## The socket on the other side once linked, else -1.
var link_id: int = -1

var state: State = State.FRONTIER


static func create(id: int, owner_room_id: int, at: Vector2i, direction: int) -> DungeonDoor:
	var door := DungeonDoor.new()
	door.door_id = id
	door.room_id = owner_room_id
	door.cell = at
	door.dir = posmod(direction, BoardConfig.ROTATIONS)
	return door


## The cell on the far side of this wall. Empty while the door is a frontier.
func target_cell() -> Vector2i:
	return cell + BoardConfig.step(dir)


func is_frontier() -> bool:
	return state == State.FRONTIER


func is_linked() -> bool:
	return state == State.LINKED


func is_sealed() -> bool:
	return state == State.SEALED


## Midpoint of the wall this socket sits on: half a cell out from the cell centre.
func world_position(y: float = 0.0) -> Vector3:
	return BoardConfig.cell_center(cell, y) \
		+ BoardConfig.step_to_world(dir) * (BoardConfig.CELL_SIZE * 0.5)


func describe() -> String:
	const STATE_NAMES := ["frontier", "linked", "sealed"]
	return "door %d: room %d, cell (%d,%d) %s, %s" % [
		door_id, room_id, cell.x, cell.y,
		BoardConfig.direction_name(dir), STATE_NAMES[int(state)],
	]
