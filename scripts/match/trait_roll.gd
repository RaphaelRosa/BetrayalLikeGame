## One roll, as every peer sees it.
##
## Plain data, no node, no scene — like [Pawn] and [DungeonRoom]. Built inside
## [code]MatchController._clt_roll[/code] on every peer from the same broadcast
## faces, so the log, the HUD and any future reroll are all looking at the same
## dice rather than at somebody's summary of them.
##
## [b]A roll is a trait and a task.[/b] [member trait_id] is what you HAVE — the
## number of dice your character brings. [member situation] is what you are DOING,
## a tag from [constant ItemCatalog.ROLLS], and it is what the satchel gets to
## modify. You roll Wits for a [code]lore[/code] check; a Water-Stained Ledger
## helps with the check, not with the Wits.
class_name TraitRoll
extends RefCounted

var slot_id: int = -1
## The trait rolled, from [constant Traits.ALL].
var trait_id: StringName = &""
## What it was rolled FOR, from [constant ItemCatalog.ROLLS]. May be empty: a
## plain trait roll with nothing in the satchel that could bear on it.
var situation: StringName = &""

## The dice as they landed, one face each. The whole roll, not a summary — a total
## cannot be rerolled, and rerolling is an entire category of item.
var faces: PackedByteArray = PackedByteArray()

## Dice the satchel added, already included in [member faces]. Kept separately
## only so the log can say where they came from.
var bonus_dice: int = 0
## Dice the trait itself was worth.
var trait_dice: int = 0


static func create(p_slot_id: int, p_trait_id: StringName, p_situation: StringName,
		p_faces: PackedByteArray, p_trait_dice: int, p_bonus_dice: int) -> TraitRoll:
	var roll := TraitRoll.new()
	roll.slot_id = p_slot_id
	roll.trait_id = p_trait_id
	roll.situation = p_situation
	roll.faces = p_faces
	roll.trait_dice = p_trait_dice
	roll.bonus_dice = p_bonus_dice
	return roll


## What the roll came to. Every bonus in this game is an extra die rather than an
## extra point, so this is the sum of the faces and nothing else — there is no
## second place a number could be added and forgotten.
func total() -> int:
	return Dice.total(faces)


func dice_count() -> int:
	return faces.size()


## "Wits 4 (+1 lore) → 2+0+1+2+1 = 6". The situation goes out under its display
## name — this line reaches the log.
func describe() -> String:
	var bonus := ""
	if bonus_dice != 0:
		bonus = " (%+d %s)" % [bonus_dice, ItemCatalog.roll_display_name(situation)]
	return "%s %d%s → %s" % [
		Traits.display_name(trait_id), trait_dice, bonus, Dice.describe(faces)]
