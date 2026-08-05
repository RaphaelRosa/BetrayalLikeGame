## Every seat's [Pawn], and the rules about where one may go.
##
## [b]Replication.[/b] Replicated the way the board is, and for the same reason:
## the roster is NEVER snapshotted. Every peer builds the identical starting
## roster — one piece per seat, all on the entrance — and replays the same ordered
## stream of facts ([code]_clt_move_pawn[/code], plus the budget reset that rides
## [code]_clt_begin_turn[/code]). The turn budget never crosses the wire at all,
## because every peer spends it the same way at the same moment.
##
## No nodes, no scenes, no network. [MatchController] owns the one instance;
## [BoardView] reads it to draw pieces.
class_name PawnRoster
extends RefCounted

## Indexed by [member Pawn.slot_id] — one entry per seat, in seat order.
var pawns: Array[Pawn] = []


## One piece per seat, all standing on the entrance. Reads the seats once and
## keeps nothing: a [PlayerSlot] reference must never be cached, since applying a
## session snapshot rebuilds them all.
static func create(slots: Array[PlayerSlot]) -> PawnRoster:
	var roster := PawnRoster.new()
	for slot in slots:
		roster.pawns.append(Pawn.create(slot.slot_id, slot.character_id))
	return roster


#region Queries

func get_pawn(slot_id: int) -> Pawn:
	if slot_id < 0 or slot_id >= pawns.size():
		return null
	return pawns[slot_id]


func room_of(slot_id: int) -> int:
	var pawn := get_pawn(slot_id)
	return pawn.room_id if pawn != null else -1


func actions_left(slot_id: int) -> int:
	var pawn := get_pawn(slot_id)
	return pawn.actions_left if pawn != null else 0


## Actions this seat gets in a turn as things stand — its LIVE Speed, so a piece
## that has been hurt is slower than the one that started the match.
func speed_of(slot_id: int) -> int:
	var pawn := get_pawn(slot_id)
	return pawn.action_budget() if pawn != null else 0


func trait_value(slot_id: int, trait_id: StringName) -> int:
	var pawn := get_pawn(slot_id)
	return pawn.trait_value(trait_id) if pawn != null else 0


func is_dead(slot_id: int) -> bool:
	var pawn := get_pawn(slot_id)
	return pawn == null or pawn.is_dead()


## Seats standing in each room, ascending, keyed by room id. Empty rooms are
## absent. The order is stable, which is what lets the view give every piece its
## own spot on a shared tile without anything else having to remember one.
func by_room() -> Dictionary[int, PackedInt32Array]:
	var out: Dictionary[int, PackedInt32Array] = {}
	for pawn in pawns:
		var here: PackedInt32Array = out.get(pawn.room_id, PackedInt32Array())
		here.append(pawn.slot_id)
		out[pawn.room_id] = here
	return out


## Rooms this piece may step into: neighbours through a LINKED door, and only
## while it has an action left. Two rooms whose footprints merely touch are not
## neighbours — that question is [method BoardGrid.neighbours]', never a
## footprint test.
func move_targets(board: BoardGrid, slot_id: int) -> PackedInt32Array:
	var pawn := get_pawn(slot_id)
	if pawn == null or board == null or not pawn.can_act():
		return PackedInt32Array()
	return board.neighbours(pawn.room_id)


func can_move_to(board: BoardGrid, slot_id: int, room_id: int) -> bool:
	return move_targets(board, slot_id).has(room_id)


## Frontier doors of the room this piece stands in that it could open right now.
## Standing at a door is what earns the right to open it; the budget is what
## limits how many, since opening one costs an action just like a step does.
func doors_here(board: BoardGrid, slot_id: int) -> Array[DungeonDoor]:
	var out: Array[DungeonDoor] = []
	var pawn := get_pawn(slot_id)
	if pawn == null or board == null or not pawn.can_act():
		return out
	for door in board.doors_of(pawn.room_id):
		if door.is_frontier():
			out.append(door)
	return out


func can_open(board: BoardGrid, slot_id: int, door_id: int) -> bool:
	var pawn := get_pawn(slot_id)
	if board == null or pawn == null or not pawn.can_act():
		return false
	var door := board.get_door(door_id)
	return door != null and door.is_frontier() and door.room_id == pawn.room_id


## Anything at all it could still spend an action on. False is the cue to end the
## turn: a seat sitting on the clock with no legal action is just a stall.
func has_action(board: BoardGrid, slot_id: int) -> bool:
	return not move_targets(board, slot_id).is_empty() \
		or not doors_here(board, slot_id).is_empty()

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — see the replication note at the top.

## Hands the seat on the clock its budget for the turn, and takes everyone
## else's away. Idempotent, which matters: it runs on every peer from the same
## broadcast.
## The budget comes off the pawn's Speed AS IT IS NOW, not off its character's
## starting Speed — damage is meant to cost a piece actions, and this is the one
## line where that happens. A dead piece gets nothing, so a lethal match needs no
## extra case anywhere in the turn loop.
func begin_turn(slot_id: int) -> void:
	for pawn in pawns:
		var mine := pawn.slot_id == slot_id and not pawn.is_dead()
		pawn.actions_left = pawn.action_budget() if mine else 0


## Steps one room. Deliberately does NOT charge for itself — the caller spends
## the action, so that every action is charged in exactly one place and a step
## and a door can never drift apart in price. Returns false if the move was not
## legal, which on a client means the boards have diverged: the server only ever
## broadcasts moves it just validated.
func move_to(board: BoardGrid, slot_id: int, room_id: int) -> bool:
	if not can_move_to(board, slot_id, room_id):
		return false
	get_pawn(slot_id).room_id = room_id
	return true


## Charges one action. Everything a turn is made of costs exactly this much: a
## step into the next room, opening a door, and searching a room.
func spend(slot_id: int) -> void:
	var pawn := get_pawn(slot_id)
	if pawn != null:
		pawn.actions_left = maxi(0, pawn.actions_left - 1)


## Stops a piece where it stands: the rest of the budget is gone.
##
## [b]Drawing a card stops you moving for the rest of your turn.[/b] That is the
## tabletop's rule and it is the brake on the whole exploration loop — without it
## a fast seat opens door after door and the deck is stripped in three turns. Here
## everything that costs an action is "moving", so the rule is simply the budget
## going to nothing.
##
## Not the same as ending the turn. The free satchel verbs are still there, which
## is what lets a seat spend a [constant ItemEffects.EXTRA_ACTION] item on the
## other side of a nasty room — see [method MatchController.has_action_left].
func halt(slot_id: int) -> void:
	var pawn := get_pawn(slot_id)
	if pawn != null:
		pawn.actions_left = 0


## Hands back actions mid-turn — [constant ItemEffects.EXTRA_ACTION] and nothing
## else. Bounded by the economy invariant an item is validated against: one search
## costs one action and can never buy back more than one.
func grant_actions(slot_id: int, count: int) -> void:
	var pawn := get_pawn(slot_id)
	if pawn != null:
		pawn.actions_left += maxi(0, count)


## Moves one seat's trait clip. Positive heals, negative damages; returns how many
## steps it actually moved, which is zero when the clip was already against a stop.
##
## [param deadly] is false everywhere today: nothing can kill a piece before there
## is anything in the dungeon to kill it with. See [method Traits.clamp_index].
func shift_trait(slot_id: int, trait_id: StringName, delta: int, deadly: bool = false) -> int:
	var pawn := get_pawn(slot_id)
	return pawn.shift_trait(trait_id, delta, deadly) if pawn != null else 0


## Puts a piece somewhere without consulting the door graph or the budget.
##
## This is NOT a move, and it deliberately skips the checks one would get: it is
## the forced step through a door the seat just opened. The room on the other
## side was placed against that very door, so it is a neighbour by construction,
## and the action that opened the door already paid for going through it.
func place_in(slot_id: int, room_id: int) -> void:
	var pawn := get_pawn(slot_id)
	if pawn != null:
		pawn.room_id = room_id

#endregion


## Cheap checksum, the counterpart of [method BoardGrid.fingerprint]. Every peer
## replays the same facts onto the same starting roster, so two peers printing
## different numbers means the pieces have diverged.
func fingerprint() -> int:
	var parts: Array = []
	for pawn in pawns:
		# Iterated in Traits.ALL order rather than the dictionary's: a Dictionary's
		# iteration order is not part of its contract, and two peers must hash the
		# same traits in the same order or the fingerprint reports a divergence that
		# is not there. Indices, not values — the index is the state, the track is
		# content and identical everywhere.
		var indices: Array[int] = []
		for trait_id in Traits.ALL:
			indices.append(int(pawn.trait_index.get(trait_id, Traits.DEAD_INDEX)))
		parts.append([pawn.slot_id, String(pawn.character_id), pawn.room_id, indices])
	return hash(parts)


func describe() -> String:
	var rooms: Array[int] = []
	for pawn in pawns:
		rooms.append(pawn.room_id)
	return "%d pawns in rooms %s, #%d" % [pawns.size(), rooms, fingerprint()]
