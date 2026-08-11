## What a character IS: the four numbers every roll is made on, and the maths of
## the track each one slides along.
##
## A namespace like [BoardConfig] — no state, no instances. The per-character
## numbers live in [code]Catalog[/code]; what one seat's numbers are RIGHT NOW
## lives in [Pawn]; the rules for moving between them are here.
##
## [b]A trait is a track, not a number.[/b] Each is an array of values a clip
## slides along, exactly as it does on a tabletop character card. Damage moves the
## clip one step left per point, healing moves it right, and the value under the
## clip is what the trait is worth. That is why it is a track rather than an
## integer: a track can be uneven ([code]2 3 3 4 5[/code]), so the same point of
## damage costs more at the bottom than at the top, and a character can be fragile
## in one trait without being weak in it.
##
## [codeblock]
##   index    0    1    2    3    4    5    6    7
##   value    0    1    2    2    3    3    4    5
##            ^                   ^
##            dead                the clip starts here
## [/codeblock]
##
## [b]Index 0 is death[/b], and the value there is always 0 — a character who
## rolls no dice cannot act, so the skull is not a special case bolted on beside
## the number, it IS the number. [method track_errors] enforces it.
##
## [b]Traits are not rolls.[/b] A trait is what you HAVE; an
## [constant ItemCatalog.ROLLS] tag is what you are DOING. You roll Wits for a
## [code]lore[/code] check and Might for a [code]combat[/code] one, and an item
## bonuses the task rather than the person. Keeping the two vocabularies apart is
## what lets Bent Lockpicks help with a lock and nothing else.
class_name Traits
extends RefCounted

## Force. Rolled for anything that comes down to doing damage or shifting weight.
const MIGHT := &"might"
## Haste. Also the turn budget itself — see [method Pawn.action_budget].
const SPEED := &"speed"
## Learning. Rolled for anything that comes down to knowing.
const WITS := &"wits"
## Composure. Rolled for anything that comes down to not flinching.
const NERVE := &"nerve"

## Every trait, in display order. Authoring is validated against this, so a typo
## in a character table is a line of [code]--dice[/code] output rather than a
## trait that silently does not exist.
const ALL: Array[StringName] = [MIGHT, SPEED, WITS, NERVE]

## Traits a body loses. Physical damage comes out of these.
const PHYSICAL: Array[StringName] = [MIGHT, SPEED]
## Traits a mind loses. Mental damage comes out of these.
const MENTAL: Array[StringName] = [WITS, NERVE]

## The index every track's dead slot sits at, and the value that has to be there.
const DEAD_INDEX := 0
const DEAD_VALUE := 0

## The lowest index a living clip may sit on. Damage stops here until the match
## turns lethal — see [method clamp_index].
const MIN_LIVING_INDEX := 1

## Bounds every authored track is checked against. A track shorter than this has
## no room for damage to mean anything; a longer one is a character sheet nobody
## can read.
const MIN_TRACK := 4
const MAX_TRACK := 10


static func is_known(trait_id: StringName) -> bool:
	return ALL.has(trait_id)


static func is_physical(trait_id: StringName) -> bool:
	return PHYSICAL.has(trait_id)


## The English names, written out rather than derived from the id — a derived
## name is a string [code]tr()[/code] can never reach, and these four words are
## on nearly every screen in the game.
const NAMES: Dictionary[StringName, String] = {
	MIGHT: "Might",
	SPEED: "Speed",
	WITS: "Wits",
	NERVE: "Nerve",
}


## "Might" for [code]&"might"[/code] — translated, because a trait's name is
## embedded in log lines and captions where a [Control]'s auto-translate cannot
## see it. Titlecase, because a trait is a proper noun everywhere it is shown.
static func display_name(trait_id: StringName) -> String:
	var name: String = NAMES.get(trait_id, String(trait_id).capitalize())
	return String(TranslationServer.translate(StringName(name)))


## The value under the clip. Out-of-range indices read as dead rather than
## erroring: an index is only ever produced by [method clamp_index], so anything
## else arriving here is already a bug and must not also be a crash.
static func value_at(track: PackedInt32Array, index: int) -> int:
	if index < 0 or index >= track.size():
		return DEAD_VALUE
	return track[index]


## The highest index a clip may reach. Healing stops here — a track's top is the
## best that character can ever be, which is what stops a satchel of poultices
## from turning anybody into everybody.
static func top_index(track: PackedInt32Array) -> int:
	return maxi(0, track.size() - 1)


## Where a clip may legally sit.
##
## [param deadly] is the whole of the difference between exploring and being hunted.
## While it is false — which is the state this game is currently always in —
## damage stops one step above the skull, so nobody can die before there is
## anything to die of. That is the tabletop's rule too, and it exists because a
## player knocked out during setup has no game left to play.
static func clamp_index(track: PackedInt32Array, index: int, deadly: bool) -> int:
	var floor_index := DEAD_INDEX if deadly else MIN_LIVING_INDEX
	return clampi(index, mini(floor_index, top_index(track)), top_index(track))


## How a hit is shared out across the traits it comes off.
##
## [b]A fight does damage, not damage to a named trait.[/b] The tabletop asks the
## loser to split it between Might and Speed however they like, which is a real
## decision and also a prompt in the middle of somebody else's turn. Here the
## split is a rule instead: each point lands on whichever of the eligible traits
## is currently WORTH THE MOST, ties going to [constant ALL] order.
##
## That is what a player would choose anyway — you give up whatever you can best
## afford — and it has two properties nothing else did. It is deterministic, so it
## runs inside a [code]_clt_*[/code] handler on every peer with nothing to send.
## And it spreads, so three points never dig one trait to the skull while the
## other stands untouched; a piece dies because it lost several fights, not
## because it lost one badly.
##
## [param values] is a pawn's [method Pawn.trait_values]. Returns
## [code]{trait: steps}[/code], positive counts, which the caller then applies as
## negative shifts in [constant ALL] order — one shift and one log line per trait
## rather than one per point.
static func split_damage(values: Dictionary[StringName, int], steps: int,
		physical: bool) -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	if steps <= 0:
		return out
	var eligible := PHYSICAL if physical else MENTAL
	# A working copy: each point is placed against what the sheet looks like AFTER
	# the ones before it, or three damage would pile onto the same trait.
	#
	# It steps by one VALUE per point, which is only exactly a clip's movement on an
	# even track. That is deliberate and it is safe: this decides which trait each
	# point goes to, and [method Pawn.shift_trait] is what actually moves the clip
	# along the real track. Being approximate here changes the ORDER points are
	# shared out in on an uneven track — identically on every peer, which is the
	# only property that has to hold.
	var left: Dictionary[StringName, int] = {}
	for trait_id in eligible:
		left[trait_id] = int(values.get(trait_id, DEAD_VALUE))

	for _i in steps:
		var best := &""
		for trait_id in eligible:
			# Strictly greater, so a tie falls to the first in ALL order and the split
			# is the same on every peer whatever order a Dictionary hands them back in.
			if best == &"" or left[trait_id] > left[best]:
				best = trait_id
		if best == &"":
			break
		out[best] = int(out.get(best, 0)) + 1
		left[best] = maxi(DEAD_VALUE, left[best] - 1)
	return out


## Authoring check for one track, run by the [code]--dice[/code] harness on every
## character. Everything here is a mistake that would otherwise reach a match as a
## trait that reads wrong, heals wrong, or cannot be damaged at all.
static func track_errors(who: String, trait_id: StringName, track: PackedInt32Array,
		start: int) -> Array[String]:
	var errors: Array[String] = []
	if not is_known(trait_id):
		errors.append("%s has unknown trait %s" % [who, trait_id])
	if track.size() < MIN_TRACK or track.size() > MAX_TRACK:
		errors.append("%s's %s track is %d long; %d..%d" % [
			who, trait_id, track.size(), MIN_TRACK, MAX_TRACK])
		return errors # Every check below indexes it; stop while the size is a lie.

	if track[DEAD_INDEX] != DEAD_VALUE:
		errors.append("%s's %s track starts at %d; index 0 is the skull and must be %d" % [
			who, trait_id, track[DEAD_INDEX], DEAD_VALUE])

	# Non-decreasing, or the clip would be worth MORE after taking damage and
	# healing would be a punishment.
	for i in range(1, track.size()):
		if track[i] < track[i - 1]:
			errors.append("%s's %s track falls from %d to %d at index %d" % [
				who, trait_id, track[i - 1], track[i], i])
			break

	# Every living slot must actually roll something, or "index 0 is death" is not
	# true and a character can be alive holding no dice.
	for i in range(MIN_LIVING_INDEX, track.size()):
		if track[i] <= DEAD_VALUE:
			errors.append("%s's %s is %d at living index %d" % [who, trait_id, track[i], i])
			break

	if start <= DEAD_INDEX or start > top_index(track):
		errors.append("%s's %s starts at index %d, outside 1..%d" % [
			who, trait_id, start, top_index(track)])
	elif start == top_index(track):
		# A trait already at its ceiling can never be healed, so every poultice
		# found is a dud for that character. Authoring, not balance.
		errors.append("%s's %s starts at the top of its track; leave room to heal" % [
			who, trait_id])
	return errors
