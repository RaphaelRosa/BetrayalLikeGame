## One hand-made event card: what the room does to whoever walked into it.
##
## Content, not logic — the same contract [RoomDef] and [ItemDef] have. An event
## is a [b]roll and a ladder[/b]: roll the trait it names, then read off the
## highest outcome your total reached. That shape covers almost every event card
## in the tabletop and it needs no scripting, so adding one is a row in a table.
##
## [codeblock]
##   trait: nerve, situation: luck
##
##   at 0   ─────────────  the cold gets in       -1 nerve
##   at 3   ─────────────  you hold                nothing
##   at 5   ─────────────  you find the draught   +1 wits, and something to carry
## [/codeblock]
##
## [b]An outcome must exist for every total.[/b] The first rung is always
## [code]at: 0[/code], so a roll of nothing still lands somewhere — an event that
## could fall off the bottom of its own ladder would silently do nothing on the
## worst roll a player can make, which is exactly the roll it is there for.
##
## An event with no [member trait_id] does not roll at all: it has one outcome and
## it simply happens. Those are the cards that are not a test of anything.
class_name EventDef
extends RefCounted

var id: StringName = &""
var display_name: String = "—"
var blurb: String = ""

## The trait the seat rolls, from [constant Traits.ALL]. Empty means the card does
## not test anything, and then it must carry exactly one outcome.
var trait_id: StringName = &""

## What the roll is FOR, from [constant ItemCatalog.ROLLS] — the tag a satchel and
## a curse get to modify. A trait is what you have; a situation is what you are
## doing. See [TraitRoll].
var situation: StringName = &""

## The ladder, lowest rung first. Each is
## [code]{"at": int, "text": String, "shift": {trait: delta}, "item": bool}[/code]
## — [code]shift[/code] moves trait clips (negative hurts) and [code]item[/code]
## turns something up out of the pool.
var outcomes: Array[Dictionary] = []


static func from_dict(data: Dictionary) -> EventDef:
	var def := EventDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", "—"))
	def.blurb = String(data.get("blurb", ""))
	def.trait_id = data.get("trait", &"")
	def.situation = data.get("situation", &"")
	for outcome: Dictionary in data.get("outcomes", []):
		def.outcomes.append(outcome)
	return def


## Whether this card puts dice on the table. A card that does not is not a
## lesser card — it is one that is not a test.
func rolls() -> bool:
	return trait_id != &""


## The highest rung [param total] reached. Always in range: the bottom rung is
## validated to be [code]at: 0[/code], so there is nowhere to fall off.
func outcome_index(total: int) -> int:
	var found := 0
	for i in outcomes.size():
		if total >= int(outcomes[i].get("at", 0)):
			found = i
	return found


func outcome(index: int) -> Dictionary:
	if index < 0 or index >= outcomes.size():
		return {}
	return outcomes[index]


## What the outcome moves, in [constant Traits.ALL] order rather than the
## dictionary's. Two peers apply the same shifts in the same order for the same
## reason two peers hash the same traits in the same order — a [Dictionary]'s
## iteration order is not part of its contract.
static func shifts_of(outcome_data: Dictionary) -> Array[Array]:
	var out: Array[Array] = []
	var shift: Dictionary = outcome_data.get("shift", {})
	for trait_id in Traits.ALL:
		var delta := int(shift.get(trait_id, 0))
		if delta != 0:
			out.append([trait_id, delta])
	return out


func describe() -> String:
	var test := "%s/%s" % [trait_id, situation] if rolls() else "no roll"
	return "%s (%s, %d outcomes)" % [id, test, outcomes.size()]


## Authoring check, run by the `--events` harness. Everything here is a mistake
## that would otherwise reach a match as a card that quietly does nothing, or
## that does something on a roll nobody can ever make.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if id == &"":
		errors.append("an event has no id")
	if rolls() and not Traits.is_known(trait_id):
		errors.append("%s rolls unknown trait %s" % [id, trait_id])
	if situation != &"" and not ItemCatalog.ROLLS.has(situation):
		errors.append("%s rolls for unknown situation %s" % [id, situation])
	if rolls() and situation == &"":
		# A roll with no situation can never be helped by anything carried, which
		# is almost always an omission rather than a decision.
		errors.append("%s rolls %s for nothing in particular" % [id, trait_id])
	if not rolls() and situation != &"":
		errors.append("%s names a situation but rolls no trait" % id)

	if outcomes.is_empty():
		errors.append("%s has no outcomes" % id)
		return errors
	if not rolls() and outcomes.size() != 1:
		errors.append("%s does not roll but has %d outcomes" % [id, outcomes.size()])

	# The bottom rung has to catch a roll of nothing, or the worst roll in the game
	# falls off the ladder — and that is the roll the card exists to punish.
	if int(outcomes[0].get("at", -1)) != 0:
		errors.append("%s's first outcome is at %d; it must be at 0" % [
			id, int(outcomes[0].get("at", -1))])

	var ceiling := Dice.best_of(Dice.MAX_DICE)
	for i in outcomes.size():
		var step: Dictionary = outcomes[i]
		var at := int(step.get("at", 0))
		if i > 0 and at <= int(outcomes[i - 1].get("at", 0)):
			errors.append("%s's outcome %d is at %d, not above the one below it" % [id, i, at])
		if at > ceiling:
			# Unreachable even on the maximum number of dice, all showing 2.
			errors.append("%s has an outcome at %d; %d dice can only reach %d" % [
				id, at, Dice.MAX_DICE, ceiling])
		if String(step.get("text", "")).is_empty():
			errors.append("%s's outcome %d says nothing" % [id, i])

		var shift: Dictionary = step.get("shift", {})
		for trait_id: StringName in shift:
			if not Traits.is_known(trait_id):
				errors.append("%s's outcome %d shifts unknown trait %s" % [id, i, trait_id])
			if int(shift[trait_id]) == 0:
				errors.append("%s's outcome %d shifts %s by zero" % [id, i, trait_id])
		if shift.is_empty() and not bool(step.get("item", false)) \
				and i == outcomes.size() - 1:
			# The top rung is what the roll is FOR. One that pays nothing means the
			# best possible roll and a middling one are the same card.
			errors.append("%s's best outcome does nothing" % id)
	return errors
