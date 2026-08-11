## One hand-made curse — the tabletop's omen, renamed once and behaving the same.
##
## Content, not logic, exactly like [ItemDef]. A curse is [b]a bargain and a
## clock[/b]: it costs the seat that took it something immediately (the
## [member bite]), it changes what that seat is worth from then on (the
## [member modifiers]), and it moves the whole table one step nearer whatever the
## dungeon is waiting to do.
##
## [codeblock]
##   bite       -1 nerve, once, the moment it is drawn
##   modifiers  +1 combat for the rest of the match — or -1 luck, forever
##   the clock   every curse drawn raises the number the curse roll has to beat
## [/codeblock]
##
## [b]A curse is not an item.[/b] It cannot be dropped, handed over or used up,
## it does not take a satchel slot, and there is no way to be rid of one. That is
## the whole difference between a thing you are carrying and a thing that is
## carrying you, and it is why [CurseTrack] exists beside [Inventory] rather than
## inside it.
class_name CurseDef
extends RefCounted

var id: StringName = &""
var display_name: String = "—"
var blurb: String = ""

## What taking it costs, once, immediately:
## [code]{"trait": StringName, "steps": int}[/code]. Always damage — the steps
## are a positive count and the clip moves DOWN by them.
##
## Applied on every peer inside [code]MatchController._clt_draw_card[/code], not
## broadcast: the curse id is the fact, and what that card does to a trait is
## content every peer already holds.
var bite: Dictionary = {}

## Standing modifiers, keyed by the roll they apply to, exactly like
## [member ItemDef.modifiers] — and summed alongside them by
## [method MatchController.dice_for_roll].
##
## [b]These may be negative.[/b] That is the difference between a curse and a
## trinket: a bargain gives with one hand, and some of them only take.
var modifiers: Dictionary[StringName, int] = {}


static func from_dict(data: Dictionary) -> CurseDef:
	var def := CurseDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", "—"))
	def.blurb = String(data.get("blurb", ""))
	def.bite = data.get("bite", {})
	for roll: StringName in data.get("modifiers", {}):
		def.modifiers[roll] = int(data["modifiers"][roll])
	return def


func bites() -> bool:
	return not bite.is_empty()


func bite_trait() -> StringName:
	return StringName(bite.get("trait", Traits.NERVE))


func bite_steps() -> int:
	return maxi(1, int(bite.get("steps", 1)))


func modifier(roll: StringName) -> int:
	return int(modifiers.get(roll, 0))


func describe() -> String:
	var parts: Array[String] = []
	if bites():
		parts.append("-%d %s" % [bite_steps(), bite_trait()])
	for roll: StringName in modifiers:
		parts.append("%+d %s" % [modifiers[roll], roll])
	return "%s (%s)" % [id, ", ".join(parts) if not parts.is_empty() else "inert"]


## One line for the log and the HUD: what carrying it is worth from now on.
## The roll tags go out under their display names — this line reaches the
## character sheet, past a [Control]'s auto-translate.
func describe_standing() -> String:
	var parts: Array[String] = []
	for roll: StringName in modifiers:
		parts.append("%+d %s" % [modifiers[roll], ItemCatalog.roll_display_name(roll)])
	if parts.is_empty():
		return String(TranslationServer.translate(&"nothing you can use"))
	return ", ".join(parts)


## Authoring check, run by the `--events` harness.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if id == &"":
		errors.append("a curse has no id")
	if not bites() and modifiers.is_empty():
		# Neither a cost nor a consequence: drawing it would be indistinguishable
		# from drawing nothing, except that it still moved the clock.
		errors.append("%s is inert: no bite and no modifiers" % id)

	if bites():
		if not Traits.is_known(bite_trait()):
			errors.append("%s bites unknown trait %s" % [id, bite_trait()])
		if int(bite.get("steps", 1)) < 1:
			errors.append("%s bites for %d steps; use a positive count" % [
				id, int(bite.get("steps", 1))])

	for roll: StringName in modifiers:
		if not ItemCatalog.ROLLS.has(roll):
			errors.append("%s modifies unknown roll %s" % [id, roll])
		if modifiers[roll] == 0:
			errors.append("%s modifies %s by zero" % [id, roll])
	return errors
