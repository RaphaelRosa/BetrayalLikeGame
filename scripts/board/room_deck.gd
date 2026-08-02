## The draft deck: every hand-made room, shuffled, drawn one at a time.
##
## SERVER ONLY. Clients never need it — they learn which room was drafted from
## the placement fact the server broadcasts, and the board they rebuild from
## those facts is identical either way. Keeping the deck off the clients also
## keeps the undrawn order secret, which it should be.
##
## [b]Rooms do not repeat.[/b] Each id enters the deck exactly once and a placed
## room never returns to it, so the deck is also the hard limit on how far a
## dungeon can be explored: once it is empty, every remaining frontier door gets
## sealed.
##
## A rejected room goes to the BOTTOM rather than out of the game — the board
## keeps changing shape, so a room that fits nowhere right now may fit later.
## [method next_offer] is what stops that turning into an infinite search.
class_name RoomDeck
extends RefCounted

## Remaining rooms, front first. Undrawn order is server-private.
var _order: Array[StringName] = []


## Deterministic shuffle from the match seed. Not because clients need to agree
## — they never see the deck — but so a match can be replayed exactly from its
## seed, which is the same reason turn order is derived and not rolled.
static func build(match_seed: int) -> RoomDeck:
	var deck := RoomDeck.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = match_seed

	var ids := RoomCatalog.draftable_ids()
	var indices: Array[int] = []
	for i in ids.size():
		indices.append(i)
	for i in NetConfig.deterministic_shuffle(indices, rng):
		deck._order.append(ids[i])
	return deck


func size() -> int:
	return _order.size()


func is_empty() -> bool:
	return _order.is_empty()


## Takes the top room off the deck. It is out until something puts it back.
func draw() -> StringName:
	return _order.pop_front() if not _order.is_empty() else &""


## Returns a drawn room to the bottom — a rejection, not a placement.
func bottom(room_id: StringName) -> void:
	if room_id != &"":
		_order.append(room_id)


## Draws until it finds a room that has at least one legal placement against
## [param door_id], and returns [code]{"def_id": StringName, "options":
## Array[RoomPlacement]}[/code]. Rooms that fit nowhere here are cycled to the
## bottom on the way past, so they stay available for other doors.
##
## [b]The player never sees an unplaceable room.[/b] That is the whole point of
## resolving this server-side before offering anything: a draft that cannot be
## placed is not a decision, it is noise.
##
## Bounded by the deck size, so a board where nothing fits terminates with an
## empty [code]def_id[/code] rather than searching forever.
func next_offer(board: BoardGrid, door_id: int) -> Dictionary:
	var attempts := size()
	for _i in attempts:
		var def_id := draw()
		var options := board.legal_placements(door_id, RoomCatalog.get_def(def_id))
		if options.is_empty():
			bottom(def_id)
			continue
		return {"def_id": def_id, "options": options}
	return {"def_id": &"", "options": [] as Array[RoomPlacement]}
