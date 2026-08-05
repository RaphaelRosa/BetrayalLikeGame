## One seat's piece on the board.
##
## A pawn stands [i]in[/i] a room, never on a cell: [member room_id] is the whole
## of its position, and where it is drawn inside that room is presentation
## ([PawnView]). Cells give a room a size and a shape; they are not positions.
##
## Plain data with no node and no scene, exactly like [DungeonRoom] — which is
## what lets the server, the AI and the headless harness reason about pieces with
## no renderer in the process.
##
## Keyed off [member slot_id] and never a peer id. A seat outlives whoever is
## driving it, and the pawn belongs to the seat: a human dropping out leaves its
## piece exactly where it stood, with exactly the wounds it had.
##
## [b]Traits.[/b] A pawn's four traits are stored as INDICES into its character's
## tracks, never as values. The track is content and identical on every peer; the
## index is the only thing that changes, so it is also the only thing a fact has to
## carry. See [Traits].
class_name Pawn
extends RefCounted

## Every match starts with every piece here — [BoardGrid] always builds the
## entrance as room 0, and it is the same tile in every match.
const START_ROOM_ID := 0

## Seat this piece belongs to. Its index in [member PawnRoster.pawns] too.
var slot_id: int = -1

## The seat's character. Read for its trait tracks and its art; the authority on
## who is in the seat is always [code]Session[/code].
var character_id: StringName = &""

## Where the clip sits on each of this character's four tracks. Set once from
## [code]Catalog[/code] and moved only by [method shift_trait].
var trait_index: Dictionary[StringName, int] = {}

## Where it stands. A [member DungeonRoom.room_id], never a cell.
var room_id: int = START_ROOM_ID

## What is left of this turn's budget. Handed out by
## [method PawnRoster.begin_turn] and spent one action at a time — a step into a
## neighbouring room, opening a door and searching the room cost exactly the
## same, one each. Zero for every seat that is not on the clock.
var actions_left: int = 0

static func create(p_slot_id: int, p_character_id: StringName) -> Pawn:
	var pawn := Pawn.new()
	pawn.slot_id = p_slot_id
	pawn.character_id = p_character_id
	for trait_id in Traits.ALL:
		pawn.trait_index[trait_id] = Catalog.start_index_of(p_character_id, trait_id)
	return pawn


#region Traits

func track_of(trait_id: StringName) -> PackedInt32Array:
	return Catalog.track_of(character_id, trait_id)


## What this trait is worth right now — the number of dice it rolls, and for
## [constant Traits.SPEED] the number of actions a turn is worth.
func trait_value(trait_id: StringName) -> int:
	return Traits.value_at(track_of(trait_id), int(trait_index.get(trait_id, Traits.DEAD_INDEX)))


## Actions this piece gets when its turn begins. Its LIVE Speed, not its
## character's starting Speed: a piece that has taken a beating gets less done,
## which is the whole reason Speed is a trait rather than a constant.
func action_budget() -> int:
	return trait_value(Traits.SPEED)


## A trait at zero is a dead piece. Cannot happen while damage is clamped — see
## [method Traits.clamp_index] — so today this is a question that always answers
## false, and the turn loop is already written to respect it when it stops being.
func is_dead() -> bool:
	for trait_id in Traits.ALL:
		if trait_value(trait_id) <= Traits.DEAD_VALUE:
			return true
	return false


## Moves one trait's clip. Positive [param delta] heals, negative damages. Returns
## how many steps it ACTUALLY moved, which is not the same thing: a clip already
## at the top of its track cannot be healed and one at the bottom cannot (yet) be
## killed, and a caller that burned a charge needs to know it bought nothing.
##
## Called from [code]_clt_*[/code] handlers only, so every peer moves the same
## clip the same distance in the same order.
func shift_trait(trait_id: StringName, delta: int, deadly: bool = false) -> int:
	if not Traits.is_known(trait_id) or delta == 0:
		return 0
	var track := track_of(trait_id)
	if track.is_empty():
		return 0
	var was := int(trait_index.get(trait_id, Traits.DEAD_INDEX))
	var now := Traits.clamp_index(track, was + delta, deadly)
	trait_index[trait_id] = now
	return now - was


## Whether [param delta] would move anything at all. The honest half of every
## "can I use this?" question — an item that heals a trait already at its ceiling
## must be offered greyed out rather than burn a charge on nothing.
func can_shift(trait_id: StringName, delta: int, deadly: bool = false) -> bool:
	if not Traits.is_known(trait_id) or delta == 0:
		return false
	var track := track_of(trait_id)
	if track.is_empty():
		return false
	var was := int(trait_index.get(trait_id, Traits.DEAD_INDEX))
	return Traits.clamp_index(track, was + delta, deadly) != was


## Every trait's current value, in [constant Traits.ALL] order. For the HUD and
## the log; the fingerprint uses the indices, which are the state.
func trait_values() -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	for trait_id in Traits.ALL:
		out[trait_id] = trait_value(trait_id)
	return out

#endregion


## Whether it can still do anything at all this turn. Gates BOTH stepping and
## opening a door, because both are one action — and a dead piece does neither.
func can_act() -> bool:
	return actions_left > 0 and not is_dead()


func describe() -> String:
	var traits: PackedStringArray = []
	for trait_id in Traits.ALL:
		traits.append("%s %d" % [String(trait_id).left(2), trait_value(trait_id)])
	return "seat %d (%s) in room %d, %d/%d actions, %s%s%s" % [
		slot_id, character_id, room_id, actions_left, action_budget(),
		" ".join(traits),
		", DEAD" if is_dead() else "",
	]
