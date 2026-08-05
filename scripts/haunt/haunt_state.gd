## Which haunt is running, whose side everybody is on, and how it ended.
##
## [b]Replication.[/b] Replicated the way the board, the roster, the satchels and
## the curse track are, and for the same reason: NEVER snapshotted. It is also the
## purest example of the rule, because [b]nothing about the reveal crosses the
## wire at all[/b] — the curse that broke the track is a fact every peer already
## holds, [HauntCatalog] turns it into a haunt on each of them, and [HauntDef]
## turns that into spawns. One broadcast (the curse roll's faces) becomes an
## entire second half of the match on every machine independently.
##
## No nodes, no scenes, no network. [MatchController] owns the one instance.
##
## [b]The doom.[/b] There is no round cap on exploration — the tabletop has none
## and neither does this — so a haunt's [member HauntDef.doom_rounds] is the only
## clock in the game, and the only thing that guarantees a match ends. Past it the
## dungeon has outlasted the living, which is a verdict rather than a timeout.
class_name HauntState
extends RefCounted

## Which haunt is running, or empty before the track breaks.
var haunt_id: StringName = &""

## The round it began in. The doom is counted from here, so a haunt is the same
## length whether it arrived on round two or round nine.
var began_round: int = 0

## The curse that broke the track, the seat that drew it and the room it was drawn
## in — the tabletop's "omen and omen room". [member breaking_curse] is what
## [method HauntCatalog.reveal] is keyed on and [member breaking_room] is where
## [constant HauntDef.WHERE_BREAKING] puts things. All three may be empty or -1
## when the break was forced rather than rolled; see
## [method MatchController.server_force_break].
var breaking_curse: StringName = &""
var breaking_slot: int = -1
var breaking_room: int = -1

## Which side each seat is on, indexed by [member PlayerSlot.slot_id] and
## mirroring [member PawnRoster.pawns].
##
## [b]Every entry is [constant HauntSide.HEROES] today[/b], and this array exists
## anyway. It is the traitor-shaped hole: the day a reveal names one, this is the
## single line that changes, and no goal, no RPC, no rule and no HUD learns a new
## case. See [HauntSide].
var sides: Array[StringName] = []

## Who won, or empty while it is still being decided.
var winner: StringName = &""


## One entry per seat, everybody on the same side, no haunt yet. Reads the seats
## once and keeps nothing: a [PlayerSlot] reference must never be cached.
static func create(slots: Array[PlayerSlot]) -> HauntState:
	var state := HauntState.new()
	for _slot in slots:
		state.sides.append(HauntSide.HEROES)
	return state


#region Queries

## Whether the second half of the match has started. This is what
## [method MatchController.is_lethal] answers with, so it is also the line where
## damage stops being clamped one step above the skull.
func running() -> bool:
	return haunt_id != &"" and winner == &""


## Whether a haunt has begun at all, over or not. Not the same question as
## [method running] — a finished haunt is not running and must not be begun again.
func begun() -> bool:
	return haunt_id != &""


func over() -> bool:
	return winner != &""


func def() -> HauntDef:
	return HauntCatalog.get_def(haunt_id)


func display_name() -> String:
	return HauntCatalog.display_name(haunt_id)


func side_of(slot_id: int) -> StringName:
	if slot_id < 0 or slot_id >= sides.size():
		return HauntSide.HEROES
	return sides[slot_id]


func seats_on(side: StringName) -> PackedInt32Array:
	var out := PackedInt32Array()
	for slot_id in sides.size():
		if sides[slot_id] == side:
			out.append(slot_id)
	return out


func goal_of(side: StringName) -> Dictionary:
	var my_def := def()
	return my_def.goal_of(side) if my_def != null else {}


## The last round the heroes may win in. Past it, the dungeon has outlasted them.
func doom_round() -> int:
	var my_def := def()
	return began_round + (my_def.doom_rounds if my_def != null else 0)


## Rounds still to play, including this one. Zero on the last one, which is what
## the banner turns red on.
func rounds_left(round_no: int) -> int:
	return maxi(0, doom_round() - round_no)

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — see the replication note at the top.

## The track broke and this is what was behind it. Returns false if it is already
## running, which is what keeps a second forced break from restarting the night.
func begin(p_haunt_id: StringName, round_no: int, curse_id: StringName,
		slot_id: int, room_id: int) -> bool:
	if begun() or not HauntCatalog.has(p_haunt_id):
		return false
	haunt_id = p_haunt_id
	began_round = round_no
	breaking_curse = curse_id
	breaking_slot = slot_id
	breaking_room = room_id
	return true


## Where a spawn line goes. [constant HauntDef.WHERE_BREAKING] falls back to the
## entrance when there was no breaking room — a forced break has no omen room, and
## a monster with nowhere to stand is worse than one standing by the door.
func spawn_room(where: StringName) -> int:
	if where == HauntDef.WHERE_BREAKING and breaking_room >= 0:
		return breaking_room
	return Pawn.START_ROOM_ID


## Puts the haunt's monsters on the board. Runs on every peer off content alone,
## which is why [FoeRoster] needs no spawn fact of its own.
func populate(foes: FoeRoster) -> void:
	var my_def := def()
	if my_def == null or foes == null:
		return
	for spawn in my_def.spawns:
		var where := HauntDef.spawn_where(spawn)
		for _i in HauntDef.spawn_count_of(spawn):
			foes.spawn(HauntDef.spawn_foe(spawn), spawn_room(where),
				HauntDef.spawn_is_mortal(spawn))


func finish(side: StringName) -> bool:
	if over() or not HauntSide.is_known(side):
		return false
	winner = side
	return true

#endregion


## Cheap checksum, the counterpart of [method CurseTrack.fingerprint]. Every peer
## derives the same haunt from the same break, so two peers printing different
## numbers means the night itself has diverged.
func fingerprint() -> int:
	var parts: Array = [String(haunt_id), began_round, String(breaking_curse),
		breaking_slot, breaking_room, String(winner)]
	for side in sides:
		parts.append(String(side))
	return hash(parts)


func describe() -> String:
	if not begun():
		return "no haunt, #%d" % fingerprint()
	return "%s from round %d (%s in room %d), doom %d, %s, #%d" % [
		haunt_id, began_round, breaking_curse, breaking_room, doom_round(),
		"won by %s" % winner if over() else "running", fingerprint(),
	]
