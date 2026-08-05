## One hand-made monster. Content, not logic — the same contract [RoomDef],
## [ItemDef], [EventDef] and [CurseDef] have.
##
## [b]A foe is not a character.[/b] A [Pawn] is four TRACKS with a clip sliding
## along each, because a character is a thing that gets worn down in four
## different ways and heals back. A foe is a flat number and a wound count: it
## hits, it takes so much, and then it stops. Giving monsters tracks would mean
## authoring four of them per monster to express something no rule ever reads.
##
## [codeblock]
##   might     5      dice it throws attacking, and defending
##   speed     3      actions it gets on the dungeon's turn
##   stamina   4      damage that puts it down
## [/codeblock]
##
## [b]Down is not dead.[/b] Taking [member stamina] damage STUNS a foe — it
## misses its next dungeon turn and its wounds reset — unless the haunt that
## spawned it marked it mortal, in which case the same blow destroys it. That is
## the tabletop's rule, and it is the difference between a haunt you survive and a
## haunt you win. See [Foe] and [HauntDef].
class_name FoeDef
extends RefCounted

## Traits a foe is required to have a number for. It rolls [constant Traits.MIGHT]
## to attack and to defend, and spends [constant Traits.SPEED] as actions —
## nothing asks a monster to know or to flinch, so nothing authors those.
const REQUIRED: Array[StringName] = [Traits.MIGHT, Traits.SPEED]

var id: StringName = &""
var display_name: String = "—"
var blurb: String = ""

## Flat values keyed by [constant Traits.ALL]. Read through [method trait_value],
## which answers 0 for anything unauthored — a foe with no Wits is not broken,
## it is a foe nothing ever asks about.
var traits: Dictionary[StringName, int] = {}

## Damage that puts it down. Wounds accumulate on the [Foe]; reaching this is
## either a stun or a death, and which one is the haunt's decision.
var stamina: int = 1

## Its model, exactly like a character's and a room's: a path to a scene, kept a
## PATH rather than a [PackedScene] so this catalog stays loadable headless.
## Empty is legal and draws the base alone — see [PawnView].
var art: String = ""


static func from_dict(data: Dictionary) -> FoeDef:
	var def := FoeDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", "—"))
	def.blurb = String(data.get("blurb", ""))
	def.stamina = int(data.get("stamina", 1))
	def.art = String(data.get("art", ""))
	for trait_id: StringName in data.get("traits", {}):
		def.traits[trait_id] = int(data["traits"][trait_id])
	return def


## What this foe's trait is worth. Flat — there is no track and no clip, so a
## wounded monster is not a weaker one, it is a nearer-to-stunned one.
func trait_value(trait_id: StringName) -> int:
	return int(traits.get(trait_id, 0))


## Dice it throws in a fight, attacking or defending. A foe carries nothing and
## is cursed by nothing, so unlike [method MatchController.dice_for_roll] this is
## the whole sum.
func combat_dice() -> int:
	return Dice.dice_for(trait_value(Traits.MIGHT))


## Actions it gets on the dungeon's turn. The same currency a seat spends, so a
## step and a swing cost a monster exactly what they cost a player.
func action_budget() -> int:
	return trait_value(Traits.SPEED)


func has_art() -> bool:
	return not art.is_empty()


func describe() -> String:
	var parts: PackedStringArray = []
	for trait_id in Traits.ALL:
		if traits.has(trait_id):
			parts.append("%s %d" % [String(trait_id).left(2), trait_value(trait_id)])
	return "%s (%s, %d stamina)" % [id, " ".join(parts), stamina]


## Authoring check, run by the `--haunt` harness. Everything here is a mistake
## that would otherwise reach a match as a monster that cannot act, cannot be hit,
## or cannot be got past.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if id == &"":
		errors.append("a foe has no id")
	if display_name == "—":
		errors.append("%s has no name" % id)
	if blurb.is_empty():
		# The one line the player is shown when it appears. A monster nobody can
		# describe is a monster nobody can be afraid of.
		errors.append("%s has no blurb" % id)

	for trait_id: StringName in traits:
		if not Traits.is_known(trait_id):
			errors.append("%s has unknown trait %s" % [id, trait_id])
	for trait_id in REQUIRED:
		if trait_value(trait_id) <= 0:
			# Might 0 is a monster that cannot win a fight it starts; Speed 0 is one
			# that never gets a turn. Both are indistinguishable from scenery.
			errors.append("%s has no %s; a foe needs both %s" % [
				id, trait_id, " and ".join(REQUIRED)])
	if trait_value(Traits.MIGHT) > Dice.MAX_DICE:
		errors.append("%s has Might %d; nothing rolls more than %d dice" % [
			id, trait_value(Traits.MIGHT), Dice.MAX_DICE])

	if stamina < 1:
		errors.append("%s has %d stamina; one blow must not be free" % [id, stamina])
	if art.is_empty():
		# Not an error. A foe with no model is drawn as a bare base, exactly like a
		# character with no scene — see [PawnView] — and that is a legitimate state
		# while an art pack is still being cut.
		pass
	elif not ResourceLoader.exists(art):
		errors.append("%s's art %s does not exist" % [id, art])
	return errors
