## Every monster the haunt put on the board, and the rules about where one may go.
##
## The counterpart of [PawnRoster], with the same replication contract and for the
## same reason: [b]never snapshotted[/b]. Every peer reads the same
## [member HauntDef.spawns] in the same order at the same moment — the reveal is
## derived, not sent — and then replays the same ordered stream of facts
## ([code]_clt_move_foe[/code], [code]_clt_attack[/code]). The dungeon-turn budget
## never crosses the wire at all, because every peer spends it the same way.
##
## No nodes, no scenes, no network. [MatchController] owns the one instance;
## [BoardView] reads it to draw pieces.
class_name FoeRoster
extends RefCounted

## In spawn order — [member Foe.foe_id] is the index, and the two never drift.
var foes: Array[Foe] = []


## Empty. A match has no monsters in it until a haunt says so, and every peer
## builds this at the same moment for the same reason it builds the roster and the
## satchels: so that nothing about the starting state has to be sent.
static func create() -> FoeRoster:
	return FoeRoster.new()


#region Queries

func get_foe(foe_id: int) -> Foe:
	if foe_id < 0 or foe_id >= foes.size():
		return null
	return foes[foe_id]


func size() -> int:
	return foes.size()


func is_empty() -> bool:
	return foes.is_empty()


func room_of(foe_id: int) -> int:
	var foe := get_foe(foe_id)
	return foe.room_id if foe != null else -1


## Every foe of a kind the haunt spawned, slain or not. The denominator of
## [method HauntGoal.progress].
func count(def_id: StringName) -> int:
	var total := 0
	for foe in foes:
		if foe.def_id == def_id:
			total += 1
	return total


func slain_count(def_id: StringName) -> int:
	var total := 0
	for foe in foes:
		if foe.def_id == def_id and foe.slain:
			total += 1
	return total


## Whether every one of this kind is down for good.
##
## False for a kind that was never spawned. A goal aimed at nothing must not read
## as already met — [method HauntGoal.authoring_errors] refuses that haunt, and
## this refuses to paper over one that slipped through.
func all_slain(def_id: StringName) -> bool:
	var found := false
	for foe in foes:
		if foe.def_id != def_id:
			continue
		if not foe.slain:
			return false
		found = true
	return found


## Still on the board, in [member Foe.foe_id] order. Stunned ones are standing:
## they can be hit, they simply cannot hit back.
func standing() -> Array[Foe]:
	var out: Array[Foe] = []
	for foe in foes:
		if foe.is_standing():
			out.append(foe)
	return out


## Foes standing in one room — what a piece in that room may attack.
func in_room(room_id: int) -> Array[Foe]:
	var out: Array[Foe] = []
	for foe in foes:
		if foe.is_standing() and foe.room_id == room_id:
			out.append(foe)
	return out


## Foes standing in each room, keyed by room id, in [member Foe.foe_id] order.
## Empty rooms are absent. Stable, so the view can give every monster its own spot
## on a shared tile without anything else having to remember one — exactly like
## [method PawnRoster.by_room].
func by_room() -> Dictionary[int, PackedInt32Array]:
	var out: Dictionary[int, PackedInt32Array] = {}
	for foe in foes:
		if not foe.is_standing():
			continue
		var here: PackedInt32Array = out.get(foe.room_id, PackedInt32Array())
		here.append(foe.foe_id)
		out[foe.room_id] = here
	return out


## Rooms this monster may step into: linked-door neighbours, while it has an
## action left. The same question [method PawnRoster.move_targets] asks, against
## the same door graph — a monster walks through doors, never through walls.
func move_targets(board: BoardGrid, foe_id: int) -> PackedInt32Array:
	var foe := get_foe(foe_id)
	if foe == null or board == null or not foe.can_act():
		return PackedInt32Array()
	return board.neighbours(foe.room_id)


func can_move_to(board: BoardGrid, foe_id: int, room_id: int) -> bool:
	return move_targets(board, foe_id).has(room_id)

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — see the replication note at the top.

## Puts one on the board. [member Foe.foe_id] is the position in this array and
## nothing else, which is why it is never sent: every peer appends in the same
## order from the same [HauntDef].
func spawn(def_id: StringName, room_id: int, mortal: bool) -> Foe:
	if not FoeCatalog.has(def_id):
		return null
	var foe := Foe.create(foes.size(), def_id, room_id, mortal)
	foes.append(foe)
	return foe


## Steps one room. Deliberately does NOT charge for itself, exactly like
## [method PawnRoster.move_to]: the caller spends the action, so every action is
## charged in one place and a step and a swing can never drift apart in price.
func move_to(board: BoardGrid, foe_id: int, room_id: int) -> bool:
	if not can_move_to(board, foe_id, room_id):
		return false
	get_foe(foe_id).room_id = room_id
	return true


func spend(foe_id: int) -> void:
	var foe := get_foe(foe_id)
	if foe != null:
		foe.spend()


func hurt(foe_id: int, damage: int) -> StringName:
	var foe := get_foe(foe_id)
	return foe.hurt(damage) if foe != null else Foe.HIT


## Hands every monster its budget for the dungeon's turn, and takes one turn away
## from each that is flipped over. Idempotent, which matters: it runs on every
## peer from the same broadcast.
func begin_dungeon_turn() -> void:
	for foe in foes:
		foe.begin_dungeon_turn()

#endregion


## Cheap checksum, the counterpart of [method PawnRoster.fingerprint]. Every peer
## replays the same facts onto the same spawns, so two peers printing different
## numbers means the monsters have diverged.
func fingerprint() -> int:
	var parts: Array = []
	for foe in foes:
		parts.append([foe.foe_id, String(foe.def_id), foe.room_id, foe.wounds,
			foe.stunned, foe.slain, foe.mortal])
	return hash(parts)


func describe() -> String:
	var rooms: Array[int] = []
	for foe in foes:
		rooms.append(foe.room_id if foe.is_standing() else -1)
	return "%d foes in rooms %s, #%d" % [foes.size(), rooms, fingerprint()]
