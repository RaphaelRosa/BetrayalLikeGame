## Everything an item can DO, and the single place a new one is added.
##
## [b]This file is the extension point.[/b] An item's behaviour is a tag on its
## [ItemDef] rather than a script, so the whole vocabulary is here and adding to
## it is mechanical:
##
## [codeblock]
##   1. const MY_EFFECT := &"my_effect"          add the tag
##   2. add it to EFFECTS                        so authoring can validate it
##   3. one arm in _can() and one in _do()       what it needs, and what it does
##   4. one arm in describe()                    what the player is told
##   5. an authoring rule in authoring_errors()  if it has one
## [/codeblock]
##
## Effects mutate the SIMULATION objects only — no nodes, no network, no RNG.
## That is what makes them safe to run inside a [code]_clt_*[/code] handler: every
## peer applies the identical effect to identical state at the identical moment,
## so nothing about the result has to cross the wire.
##
## [b]No randomness, ever.[/b] If an effect needs a die, the SERVER rolls it and
## the result travels as an argument. An effect that rolled its own would diverge
## on the first use.
class_name ItemEffects
extends RefCounted

## Spend a charge, get another action this turn.
const EXTRA_ACTION := &"extra_action"
## Spend a charge, your piece is back on the entrance tile.
const RECALL := &"recall"
## Spend a charge, move one trait's clip back up its track.
## Args: [code]trait[/code] (from [constant Traits.ALL]) and [code]steps[/code].
const HEAL := &"heal"

## Every known tag. Authoring is validated against this, so a typo in the catalog
## is a line of `--items` output rather than an item that silently does nothing.
const EFFECTS: Array[StringName] = [EXTRA_ACTION, RECALL, HEAL]

## Default distance [constant HEAL] moves a clip when an item does not say.
const HEAL_STEPS := 1


static func is_known(effect: StringName) -> bool:
	return EFFECTS.has(effect)


## Whether firing [param effect] right now would actually change anything.
##
## Checked by the server BEFORE it broadcasts, so a charge is never burned on
## nothing — and by the HUD, so an item that would do nothing is offered greyed
## out rather than as a trap.
##
## [param context] carries everything an effect could need. Passing one bag rather
## than a fixed argument list is deliberate: a new effect that needs something
## else adds a key here instead of changing every call site in the project.
static func can_apply(effect: StringName, args: Dictionary, context: Dictionary) -> bool:
	var pawns: PawnRoster = context.get("pawns")
	var slot_id := int(context.get("slot_id", -1))
	match effect:
		EXTRA_ACTION:
			return pawns != null and pawns.get_pawn(slot_id) != null
		RECALL:
			# Already standing on the entrance: there is nowhere to be recalled to.
			return pawns != null and pawns.room_of(slot_id) != Pawn.START_ROOM_ID
		HEAL:
			# A clip already at the top of its track cannot go higher, and an item
			# that fired on it would burn a charge for nothing.
			var pawn := pawns.get_pawn(slot_id) if pawns != null else null
			return pawn != null and pawn.can_shift(_heal_trait(args), _heal_steps(args))
	return false


## Fires the effect. Returns false if it did nothing, which the caller must treat
## as "do not spend the charge".
##
## Deterministic and side-effect-free beyond the sim state it is handed — see the
## note at the top of this file.
static func apply(effect: StringName, args: Dictionary, context: Dictionary) -> bool:
	if not can_apply(effect, args, context):
		return false
	var pawns: PawnRoster = context.get("pawns")
	var slot_id := int(context.get("slot_id", -1))
	match effect:
		EXTRA_ACTION:
			pawns.grant_actions(slot_id, int(args.get("actions", 1)))
			return true
		RECALL:
			pawns.place_in(slot_id, Pawn.START_ROOM_ID)
			return true
		HEAL:
			# Healing only ever moves a clip UP, so the death clamp cannot bind and
			# this needs to know nothing about whether the match has turned lethal.
			return pawns.shift_trait(slot_id, _heal_trait(args), _heal_steps(args)) != 0
	return false


## One line for the log and the HUD. Translated on the way out — these lines are
## embedded in log sentences and card rows, past a [Control]'s auto-translate.
static func describe(effect: StringName, args: Dictionary) -> String:
	match effect:
		EXTRA_ACTION:
			return String(TranslationServer.translate(&"+%d action this turn")) \
					% int(args.get("actions", 1))
		RECALL:
			return String(TranslationServer.translate(&"return to the entrance"))
		HEAL:
			return String(TranslationServer.translate(&"recover %d %s")) % [
				_heal_steps(args), Traits.display_name(_heal_trait(args))]
	return String(TranslationServer.translate(&"do nothing"))


static func _heal_trait(args: Dictionary) -> StringName:
	return StringName(args.get("trait", Traits.NERVE))


static func _heal_steps(args: Dictionary) -> int:
	return maxi(1, int(args.get("steps", HEAL_STEPS)))


## Authoring rules that belong to a particular effect rather than to items in
## general. Run by [method ItemDef.validation_errors].
static func authoring_errors(def: ItemDef) -> Array[String]:
	var errors: Array[String] = []
	if def.effect == HEAL:
		# A heal aimed at a trait that does not exist would report it can never fire
		# and simply sit in a satchel being useless, which is indistinguishable from
		# a balance decision until somebody reads the table.
		var trait_id := _heal_trait(def.effect_args)
		if not Traits.is_known(trait_id):
			errors.append("%s heals unknown trait %s" % [def.id, trait_id])
		if int(def.effect_args.get("steps", HEAL_STEPS)) < 1:
			errors.append("%s heals %d steps; use a positive count" % [
				def.id, int(def.effect_args.get("steps", HEAL_STEPS))])
		return errors

	if def.effect != EXTRA_ACTION:
		return errors

	# THE ECONOMY INVARIANT, and it now rests on the BRAKE rather than on a price.
	#
	# It used to be "an item may never grant more actions than the search that
	# found it cost". There is no search any more — items come out of a room's
	# symbol, and drawing one HALTS the piece that drew it (see
	# [method PawnRoster.halt]). So the thing an extra action is measured against
	# is that halt: a single action hands back a fraction of a turn that was
	# stopped, which is a consolation. Two would hand back more than the room took,
	# and then walking into item rooms would be the fastest way to have a long turn
	# — the exact opposite of what the brake is for.
	#
	# Single use for the same reason it always was: a repeatable action-granter is
	# a turn that never ends, and the AI is re-asked after every free verb.
	var granted := int(def.effect_args.get("actions", 1))
	if def.uses != 1:
		errors.append("%s grants actions and has %d uses; it must be single use" % [
			def.id, def.uses])
	if granted != 1:
		errors.append("%s grants %d actions; a halted turn buys back at most one" % [
			def.id, granted])
	return errors
