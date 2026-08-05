## One hand-made item: what it is, how many times it can be used, and what it
## does.
##
## Content, not logic — the same contract [RoomDef] has. An item's BEHAVIOUR is a
## tag resolved by [ItemEffects], never a script here, so adding an item is a row
## in a table and adding a new kind of behaviour is one arm of one match statement.
##
## An item is one of three shapes, and it may be more than one at once:
## [codeblock]
##   passive   no effect, only modifiers      carried for the bonus
##   one-shot  effect, uses == 1              gone when used
##   tool      effect, uses > 1               a limited number of charges
## [/codeblock]
class_name ItemDef
extends RefCounted

## [member uses] for something that is never consumed. Only legal on an item with
## no [member effect] — see [method validation_errors].
const UNLIMITED := -1

var id: StringName = &""
var display_name: String = "—"
var blurb: String = ""

## How many times [member effect] can fire before the item is gone.
var uses: int = 1

## What using it does, resolved by [ItemEffects]. Empty means it does nothing on
## use and is carried for its [member modifiers] alone.
var effect: StringName = &""

## Parameters for [member effect]. Its shape is the effect's business.
var effect_args: Dictionary = {}

## Passive bonuses keyed by the roll they apply to, summed across a seat's whole
## satchel by [method Inventory.roll_bonus].
##
## [b]Nothing rolls dice yet.[/b] These are deliberately inert data: the vocabulary
## is fixed and validated now ([constant ItemCatalog.ROLLS]) so that the day a roll
## exists, the items that modify it already do too and nothing has to be re-authored.
var modifiers: Dictionary[StringName, int] = {}


static func from_dict(data: Dictionary) -> ItemDef:
	var def := ItemDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", "—"))
	def.blurb = String(data.get("blurb", ""))
	def.uses = int(data.get("uses", 1))
	def.effect = data.get("effect", &"")
	def.effect_args = data.get("args", {})
	for roll: StringName in data.get("modifiers", {}):
		def.modifiers[roll] = int(data["modifiers"][roll])
	return def


## Whether using it does anything at all. A passive item is carried, never used.
func is_usable() -> bool:
	return effect != &""


func is_unlimited() -> bool:
	return uses == UNLIMITED


func modifier(roll: StringName) -> int:
	return int(modifiers.get(roll, 0))


func describe() -> String:
	var parts: Array[String] = []
	if is_usable():
		parts.append("%s x%s" % [effect, "∞" if is_unlimited() else uses])
	for roll: StringName in modifiers:
		parts.append("%+d %s" % [modifiers[roll], roll])
	return "%s (%s)" % [id, ", ".join(parts) if not parts.is_empty() else "inert"]


## Authoring check, run by the `--items` harness. Everything here is a mistake
## that would otherwise show up as an item that quietly does nothing, or as a
## turn that never ends.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if id == &"":
		errors.append("an item has no id")
	if uses == 0 or uses < UNLIMITED:
		errors.append("%s has %d uses; use a positive count or UNLIMITED" % [id, uses])

	if is_usable() and not ItemEffects.is_known(effect):
		errors.append("%s has unknown effect %s" % [id, effect])
	if not is_usable() and modifiers.is_empty():
		# No effect and no bonus is an item that does nothing whatsoever. Finding
		# one would be indistinguishable from finding nothing.
		errors.append("%s is inert: no effect and no modifiers" % id)
	if not is_usable() and uses != UNLIMITED:
		errors.append("%s has no effect, so its %d uses are meaningless" % [id, uses])

	# An unlimited USABLE item is a free effect with no bound on how many times a
	# seat may fire it in one turn. The AI is re-asked after every action, so that
	# is not a balance problem, it is a turn that never ends.
	if is_usable() and is_unlimited():
		errors.append("%s is usable and unlimited; give it a finite number of uses" % id)
	errors.append_array(ItemEffects.authoring_errors(self))

	for roll: StringName in modifiers:
		if not ItemCatalog.ROLLS.has(roll):
			errors.append("%s modifies unknown roll %s" % [id, roll])
		if modifiers[roll] == 0:
			errors.append("%s modifies %s by zero" % [id, roll])
	return errors
