## The die this game rolls, and the only place randomness enters a roll.
##
## A namespace like [BoardConfig] and [NetConfig] — no state, no instances.
##
## [b]The die.[/b] Six faces reading [code]0 0 1 1 2 2[/code]: a d3 in disguise,
## averaging exactly 1. That is the whole reason the tabletop uses it — [i]a roll
## of N dice averages N[/i], so a trait's number IS the number it tends to roll,
## and a tier written as "5+" means the same thing to an author whether the roll
## is made on three dice or on seven.
##
## [b]Only the server rolls.[/b] [method roll] takes the [RandomNumberGenerator]
## rather than owning one, because the only legitimate stream is the server's,
## seeded from [code]Session.match_seed[/code]. The FACES it returns are then
## broadcast as a fact ([code]MatchController._clt_roll[/code]) and every peer
## reads the same numbers off the same dice. Nothing downstream ever rolls: an
## [ItemEffects] arm that rolled its own die would diverge on the first use.
##
## Faces travel as a [PackedByteArray] rather than a total on purpose. A total
## cannot be rerolled, and "reroll the blanks" is an entire category of item in the
## original — so the individual dice have to be a fact everyone can see, not a
## number the server kept to itself.
class_name Dice
extends RefCounted

## The faces, in order. Read by [method roll] and by nothing else — the
## distribution is this array and not a formula, so changing the die is changing
## one line.
const FACES: PackedByteArray = [0, 0, 1, 1, 2, 2]

## The most dice one roll may use, however big the trait and however loaded the
## satchel. The tabletop's limit is that eight dice came in the box; it is kept
## because it is also a sensible ceiling — without one, a roll's ceiling would be
## whatever the item pool happened to allow.
const MAX_DICE := 8

## A face that scored nothing. Named because "reroll your blanks" is a rule, and
## a rule should not be spelled [code]== 0[/code] in three different files.
const BLANK := 0


## Rolls [param count] dice. [b]Server only[/b] — see the note at the top.
##
## [param count] is clamped rather than trusted: a trait track with a typo in it,
## or a satchel of bonuses stacked past the ceiling, must not be able to hand this
## a number that makes an enormous array.
static func roll(rng: RandomNumberGenerator, count: int) -> PackedByteArray:
	var faces := PackedByteArray()
	for _i in dice_for(count):
		faces.append(FACES[rng.randi_range(0, FACES.size() - 1)])
	return faces


## How many dice [param count] actually buys. A dead trait rolls nothing, and
## nothing rolls more than [constant MAX_DICE].
static func dice_for(count: int) -> int:
	return clampi(count, 0, MAX_DICE)


## What the dice came to. The result of a roll is the sum of its faces and never
## anything else — every bonus in this game is an extra DIE, not an extra point,
## so that a roll's scale always matches the number of dice in front of it.
static func total(faces: PackedByteArray) -> int:
	var sum := 0
	for face in faces:
		sum += face
	return sum


## How many of them scored nothing. The hook for the reroll items the original is
## full of; nothing calls it yet.
static func blanks(faces: PackedByteArray) -> int:
	var count := 0
	for face in faces:
		if face == BLANK:
			count += 1
	return count


## The best a roll of [param count] dice could possibly come to. Used by authoring
## checks so a tier nobody can ever reach is a line of test output rather than an
## outcome that silently never fires.
static func best_of(count: int) -> int:
	return dice_for(count) * FACES[FACES.size() - 1]


## "2+1+0 = 3" — for the log, where the whole point is that the player can see the
## dice rather than being handed a verdict.
static func describe(faces: PackedByteArray) -> String:
	if faces.is_empty():
		return String(TranslationServer.translate(&"no dice"))
	var parts: PackedStringArray = []
	for face in faces:
		parts.append(str(face))
	return "%s = %d" % ["+".join(parts), total(faces)]
