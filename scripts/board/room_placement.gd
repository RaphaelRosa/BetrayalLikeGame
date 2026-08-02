## One legal way to place a drafted room: which room, where, at what rotation.
##
## The server offers a list of these when a door is opened, the active seat
## picks one, and the chosen placement is broadcast as a fact. It carries no
## board state and is never mutated — it is an answer to "where could this go",
## nothing more.
class_name RoomPlacement
extends RefCounted

var def_id: StringName = &""
var origin: Vector2i = Vector2i.ZERO
var rotation: int = 0


static func create(room_def_id: StringName, at: Vector2i, quarter_turns: int) -> RoomPlacement:
	var placement := RoomPlacement.new()
	placement.def_id = room_def_id
	placement.origin = at
	placement.rotation = posmod(quarter_turns, BoardConfig.ROTATIONS)
	return placement


func matches(other: RoomPlacement) -> bool:
	return other != null and other.def_id == def_id \
		and other.origin == origin and other.rotation == rotation


func describe() -> String:
	return "%s @ (%d,%d) turned %d" % [def_id, origin.x, origin.y, rotation]
