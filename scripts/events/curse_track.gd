## Every curse the table has taken, who is carrying it, and how close the dungeon
## is to doing something about it.
##
## [b]Replication.[/b] Replicated the way the board, the roster and the satchels
## are, and for the same reason: NEVER snapshotted. Every peer builds the
## identical empty track and replays the same ordered stream of facts —
## [code]_clt_draw_card[/code] and [code]_clt_curse_roll[/code].
##
## No nodes, no scenes, no network. [MatchController] owns the one instance.
##
## [b]The clock.[/b] Every curse anybody draws raises [member drawn], and
## [member drawn] is the number the curse roll has to beat. Early on it is
## nothing; by the eighth curse it is most rolls. That is the tabletop's haunt
## roll exactly, and the number it is compared against is the table's total, not
## the seat's — a curse somebody else took is still your problem.
class_name CurseTrack
extends RefCounted

## Dice the curse roll throws, whoever is rolling and whatever they are worth.
## It is not a trait roll: nobody's character is being tested, the dungeon is
## being counted. Six, exactly as the tabletop's haunt roll — and the number
## [CurseCatalog] is sized against, so the last curse in the deck is a certainty.
const ROLL_DICE := 6

## Curses held, indexed by [member PlayerSlot.slot_id] and mirroring
## [member PawnRoster.pawns]. Each entry is an [code]Array[StringName][/code] of
## [CurseDef] ids, in the order they were taken.
##
## There is no way out of this array. A curse cannot be dropped, handed over or
## used up — that is the whole difference between it and an item.
var held: Array[Array] = []

## How many curses the whole table has drawn. The number the curse roll is
## measured against, and the only thing that ever raises it.
var drawn: int = 0

## Whether a curse roll has come up short. Once true it stays true and no further
## curse rolls are made, exactly as the tabletop stops rolling once the haunt
## begins.
##
## This is the whole of the boundary between the two halves of a match: the
## exploration has no round cap and ends here and nowhere else. See
## [method MatchController.haunt_enabled] and [HauntState].
var broken: bool = false

## The last curse anybody took, who took it, and the room they were standing in.
##
## The tabletop's [i]omen and omen room[/i], and the key
## [method HauntCatalog.reveal] is looked up on. Remembered HERE rather than read
## off [member MatchController.last_card_id], because that field belongs to the
## card on the table and a haunt must not depend on nothing else having been drawn
## since. Set inside [method take] on every peer, so it needs no fact of its own.
##
## Empty and -1 until the first curse, which is a state a forced break can reach —
## see [method force_break].
var last_curse: StringName = &""
var last_slot: int = -1
var last_room: int = -1

## A curse was drawn this turn and the roll for it is owed at the end of it. Set
## and cleared inside [code]_clt_*[/code] handlers, so every peer agrees a roll is
## owed without anything about it crossing the wire.
var pending_roll: bool = false


## One empty entry per seat. Reads the seats once and keeps nothing: a
## [PlayerSlot] reference must never be cached.
static func create(slots: Array[PlayerSlot]) -> CurseTrack:
	var track := CurseTrack.new()
	for _slot in slots:
		track.held.append([] as Array[StringName])
	return track


#region Queries

func has_seat(slot_id: int) -> bool:
	return slot_id >= 0 and slot_id < held.size()


func curses_of(slot_id: int) -> Array[StringName]:
	if not has_seat(slot_id):
		return [] as Array[StringName]
	return held[slot_id]


func count(slot_id: int) -> int:
	return curses_of(slot_id).size()


func carries(slot_id: int, curse_id: StringName) -> bool:
	return curses_of(slot_id).has(curse_id)


## The number the next curse roll has to reach. It is [member drawn] and nothing
## else — a named method because "beat the number of curses on the table" is the
## rule, and a rule should not be spelled as a field read in four files.
func threshold() -> int:
	return drawn


## Whether a roll of [param total] would break. Strictly below, so equalling the
## count is a hold — the tabletop's rule, and the reason the first curse is never
## dangerous.
func would_break(total: int) -> bool:
	return not broken and total < threshold()


## How many curses are left undrawn. Derived, never sent: the deck starts as the
## whole catalog and nothing ever goes back in, so this is arithmetic over facts
## every peer already has — exactly like [method Inventory.pool_left].
func pool_left() -> int:
	return CurseCatalog.size() - drawn


## Total standing modifier this seat's curses give to [param roll]. Summed
## alongside the satchel's by [method MatchController.dice_for_roll]; may be
## negative, which is the point of a curse.
func roll_bonus(slot_id: int, roll: StringName) -> int:
	var total := 0
	for curse_id in curses_of(slot_id):
		var def := CurseCatalog.get_def(curse_id)
		if def != null:
			total += def.modifier(roll)
	return total

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — see the replication note at the top.

## Marks a seat with a curse and moves the clock on. Returns false if the id is
## not a real curse, which on a client means the catalogs have diverged.
##
## Deliberately has no counterpart. Nothing in this game takes a curse off a seat.
func take(slot_id: int, curse_id: StringName, room_id: int = -1) -> bool:
	if not has_seat(slot_id) or CurseCatalog.get_def(curse_id) == null:
		return false
	held[slot_id].append(curse_id)
	drawn += 1
	# What the reveal will be keyed on if this is the one that breaks it. Kept here
	# rather than worked out later: by the end of the turn the card on the table may
	# have moved on, and the omen room is the room you were standing in.
	last_curse = curse_id
	last_slot = slot_id
	last_room = room_id
	# The roll is owed at the end of the turn, not now — the tabletop rolls once a
	# turn however many omens came up in it, and so does this.
	if not broken:
		pending_roll = true
	return true


## Settles the roll owed. Returns true only on the roll that actually broke it,
## so the caller can say so once rather than every turn afterwards.
func settle_roll(total: int) -> bool:
	pending_roll = false
	if not would_break(total):
		return false
	broken = true
	return true


## Breaks the track without a roll, because there is nothing left to roll for.
##
## [b]The exploration has no round cap[/b] — the tabletop has none, and a match
## that stopped after three rounds was ending on a number rather than on anything
## that happened. So the only thing that ends the first half is this track
## breaking, and that leaves one way for a match to hang: a dungeon that runs out
## of rooms to reveal before the roll ever comes up short. No more doors, no more
## curses, no more draws, and a table walking in circles forever.
##
## This is that case, and it is a RULE rather than a timeout: when there is
## nothing left behind any door, the waiting is over. It may fire with no curse
## ever drawn, which is why [method HauntCatalog.reveal] has a default.
##
## Returns true only on the call that actually broke it.
func force_break() -> bool:
	pending_roll = false
	if broken:
		return false
	broken = true
	return true

#endregion


## Cheap checksum, the counterpart of [method BoardGrid.fingerprint]. Every peer
## replays the same facts onto the same empty track, so two peers printing
## different numbers means the dread has diverged.
func fingerprint() -> int:
	var parts: Array = []
	for slot_id in held.size():
		for curse_id in curses_of(slot_id):
			parts.append([slot_id, String(curse_id)])
	# The omen and the omen room ride along, because they are what the reveal is
	# keyed on: two peers that agree on every curse held but disagree on which one
	# was last would go on to derive two different haunts.
	parts.append([drawn, broken, String(last_curse), last_slot, last_room])
	return hash(parts)


func describe() -> String:
	var counts: Array[int] = []
	for slot_id in held.size():
		counts.append(count(slot_id))
	return "%d curses drawn %s, %d left, %s, #%d" % [
		drawn, counts, pool_left(),
		"BROKEN" if broken else "holding", fingerprint(),
	]
