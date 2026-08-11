## The hand-made items. Content, not logic.
##
## Must be byte-identical on every peer: the network layer only ever ships item
## *ids*, never item data — the same contract [RoomCatalog] has for rooms and
## [code]Catalog[/code] has for characters. When this becomes real content, swap
## [constant ITEMS] for a directory of [Resource] files loaded here and nothing
## downstream notices.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## Run [code]--items[/code] after editing: it validates every entry here before it
## checks anything else.
class_name ItemCatalog
extends RefCounted

## The rolls an item may modify: the TASK, never the trait.
##
## A roll is a trait and a situation — you roll Wits for a [code]lore[/code] check
## and Might for a [code]combat[/code] one. These tags name the situation, which is
## what a satchel gets to help with; the trait is what the character brings and no
## item touches it. Keeping the two vocabularies apart is what lets Bent Lockpicks
## help with a lock and with nothing else. See [Traits].
##
## A modifier is worth that many extra DICE, not that many extra points — see
## [method MatchController.dice_for_roll]. With the die averaging exactly 1 the two
## read almost the same at the table, but extra dice keep every roll's scale tied
## to the number of dice in front of it, so a tier written as "5+" means the same
## thing however the bonus was earned.
##
## The list is validated against, so `{&"comabt": 1}` is a line of `--items` output
## rather than a bonus that silently never applies.
const ROLLS: Array[StringName] = [
	&"combat", &"defence", &"search", &"lore", &"lock", &"climb", &"escape", &"luck",
]

## What each roll tag is CALLED — written out rather than derived from the id,
## because a derived word is one [code]tr()[/code] can never reach, and these
## words are printed on every card test line, modifier row and dice caption.
## Validated against [constant ROLLS] by [method validation_errors].
const ROLL_NAMES: Dictionary[StringName, String] = {
	&"combat": "combat",
	&"defence": "defence",
	&"search": "search",
	&"lore": "lore",
	&"lock": "locks",
	&"climb": "climbing",
	&"escape": "escape",
	&"luck": "luck",
}


## "locks" for [code]&"lock"[/code] — translated, because a roll tag's name is
## embedded in format strings everywhere it appears. Falls back to the raw id so
## an unknown tag reads as itself rather than as nothing.
static func roll_display_name(tag: StringName) -> String:
	var name: String = ROLL_NAMES.get(tag, String(tag))
	return String(TranslationServer.translate(StringName(name)))

## Every item that can be found. Order is irrelevant — [ItemDeck] shuffles it from
## the match seed.
##
## Most of these are passive on purpose: they carry modifiers rather than a
## behaviour, and a modifier is worth an extra die on the task it names.
const ITEMS: Array[Dictionary] = [
	{
		"id": &"lockpicks", "name": "Bent Lockpicks",
		"blurb": "Somebody else's, and they did not need them again.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"lock": 2},
	},
	{
		"id": &"whetstone", "name": "Chipped Whetstone",
		"blurb": "An edge is an argument.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"combat": 1},
	},
	{
		"id": &"buckler", "name": "Dented Buckler",
		"blurb": "It has stopped worse than you.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"defence": 2},
	},
	{
		"id": &"luck_charm", "name": "Knucklebone Charm",
		"blurb": "Warm, which is not a good sign.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"luck": 1},
	},
	{
		"id": &"map_fragment", "name": "Torn Map",
		"blurb": "A corner of somewhere. Possibly here.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"search": 2},
	},
	{
		"id": &"rope", "name": "Coil of Rope",
		"blurb": "Forty feet, give or take the frayed end.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"climb": 2},
	},
	{
		"id": &"ledger", "name": "Water-Stained Ledger",
		"blurb": "Debts, mostly. One of them is circled.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"lore": 1},
	},
	{
		"id": &"boots", "name": "Soft-Soled Boots",
		"blurb": "For leaving quietly.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"escape": 2},
	},
	{
		"id": &"lantern", "name": "Guttering Lantern",
		"blurb": "Enough light to read by. Barely.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"search": 1, &"lore": 1},
	},
	{
		"id": &"grapnel", "name": "Iron Grapnel",
		"blurb": "Three prongs, two of them straight.",
		"uses": ItemDef.UNLIMITED, "modifiers": {&"climb": 1, &"combat": 1},
	},
	{
		"id": &"smelling_salts", "name": "Smelling Salts",
		"blurb": "A short, unkind clarity.",
		"uses": 2, "effect": ItemEffects.HEAL, "args": {"trait": Traits.NERVE, "steps": 1},
	},
	{
		"id": &"poultice", "name": "Field Poultice",
		"blurb": "Moss, spit and confidence.",
		"uses": 2, "effect": ItemEffects.HEAL, "args": {"trait": Traits.MIGHT, "steps": 1},
	},
	{
		"id": &"draught", "name": "Bitter Draught",
		"blurb": "You will regret this later. Later is fine.",
		"uses": 1, "effect": ItemEffects.EXTRA_ACTION,
	},
	{
		"id": &"waystone", "name": "Waystone",
		"blurb": "It only ever points one way: back.",
		"uses": 1, "effect": ItemEffects.RECALL, "modifiers": {&"lore": 1},
	},
	{
		"id": &"chalk", "name": "Stick of Chalk",
		"blurb": "Mark the walls and the walls will mark you back.",
		"uses": 3, "effect": ItemEffects.RECALL,
	},
	{
		"id": &"signal_horn", "name": "Signal Horn",
		"blurb": "Someone always comes. Not always someone you wanted.",
		"uses": 2, "effect": ItemEffects.RECALL, "modifiers": {&"escape": 1},
	},
]

static var _by_id: Dictionary[StringName, ItemDef] = {}
static var _all: Array[ItemDef] = []


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	for data in ITEMS:
		var def := ItemDef.from_dict(data)
		_by_id[def.id] = def
		_all.append(def)


static func all() -> Array[ItemDef]:
	_ensure_built()
	return _all


static func size() -> int:
	return ITEMS.size()


static func all_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for def in all():
		ids.append(def.id)
	return ids


static func get_def(item_id: StringName) -> ItemDef:
	_ensure_built()
	return _by_id.get(item_id)


static func has_item(item_id: StringName) -> bool:
	_ensure_built()
	return _by_id.has(item_id)


## Translated on the way out — an item's name is embedded in log lines and slot
## labels, past a [Control]'s auto-translate. The English name is the key.
static func display_name(item_id: StringName) -> String:
	var def := get_def(item_id)
	if def == null:
		return "—"
	return String(TranslationServer.translate(StringName(def.display_name)))


## Authoring check, run by the `--items` harness. Catches duplicate ids and every
## malformed entry before one can reach a match.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	for tag in ROLLS:
		if not ROLL_NAMES.has(tag):
			errors.append("no display name for roll tag %s" % tag)
	for key: StringName in ROLL_NAMES:
		if not ROLLS.has(key):
			errors.append("a display name is keyed off unknown roll tag %s" % key)
	var seen := {}
	for data in ITEMS:
		var item_id: StringName = data["id"]
		if seen.has(item_id):
			errors.append("duplicate item id %s" % item_id)
		seen[item_id] = true
	for def in _all:
		errors.append_array(def.validation_errors())

	# A pool smaller than one satchel means Search can fill a seat and then never
	# work again for anyone, which reads as a bug rather than as scarcity.
	if ITEMS.size() < Inventory.CAPACITY:
		errors.append("only %d items for a satchel that holds %d" % [
			ITEMS.size(), Inventory.CAPACITY])
	return errors
