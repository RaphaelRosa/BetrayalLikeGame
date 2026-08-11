## The hand-made curses — the tabletop's omen deck. Content, not logic.
##
## Must be byte-identical on every peer: the network layer only ever ships curse
## *ids*, never card data — the same contract [RoomCatalog] has for rooms and
## [ItemCatalog] has for items.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## Run [code]--events[/code] after editing: it validates every entry here before
## it checks anything else.
##
## [b]Curses do not come back.[/b] Each id is drawn at most once in a match and
## nothing ever returns one to the deck, exactly like [RoomDeck] and unlike
## [ItemDeck] — so the deck is also the hard ceiling on how far the dread can
## climb, and how deep it is decides how long a match can stay quiet.
class_name CurseCatalog
extends RefCounted

## Thirteen, which is the tabletop's number and is not an accident: the curse roll
## throws [constant CurseTrack.ROLL_DICE] dice, which can never total more than
## twelve, so the thirteenth curse drawn is a certainty rather than a gamble. The
## deck ending in a certainty is what stops a table getting away with it forever;
## [method validation_errors] holds the two numbers together.
const CURSES: Array[Dictionary] = [
	{
		"id": &"black_dog", "name": "The Black Dog",
		"blurb": "It followed you in. It will not be shooed, and it is not a dog.",
		"bite": {"trait": Traits.NERVE, "steps": 1},
		"modifiers": {&"combat": 1},
	},
	{
		"id": &"cracked_bell", "name": "The Cracked Bell",
		"blurb": "It rings once when you lift it, and once more when you set it down.",
		"bite": {"trait": Traits.WITS, "steps": 1},
		"modifiers": {&"lore": 2, &"luck": -1},
	},
	{
		"id": &"dead_mans_ring", "name": "A Dead Man's Ring",
		"blurb": "It came off easily. That is the part to think about.",
		"bite": {"trait": Traits.MIGHT, "steps": 1},
		"modifiers": {&"luck": 2},
	},
	{
		"id": &"mourning_mask", "name": "The Mourning Mask",
		"blurb": "Wearing it, nothing looks at you. Nothing looks away, either.",
		"bite": {"trait": Traits.NERVE, "steps": 1},
		"modifiers": {&"defence": 1, &"search": -1},
	},
	{
		"id": &"thirteenth_key", "name": "The Thirteenth Key",
		"blurb": "Twelve doors in this place have locks. You have counted twice.",
		"bite": {"trait": Traits.SPEED, "steps": 1},
		"modifiers": {&"lock": 2},
	},
	{
		"id": &"weeping_girl", "name": "The Weeping Girl",
		"blurb": "She knows the way out. She would rather show you the way down.",
		"bite": {"trait": Traits.NERVE, "steps": 1},
		"modifiers": {&"escape": 1, &"combat": -1},
	},
	{
		"id": &"long_shadow", "name": "The Long Shadow",
		"blurb": "Yours, but slower, and it arrives after you do.",
		"bite": {"trait": Traits.SPEED, "steps": 1},
		"modifiers": {&"escape": -2},
	},
	{
		"id": &"open_grave", "name": "The Open Grave",
		"blurb": "Dug to your measurements. Recently.",
		"bite": {"trait": Traits.MIGHT, "steps": 1},
		"modifiers": {&"lore": 1, &"defence": -1},
	},
	{
		"id": &"the_bite", "name": "The Bite",
		"blurb": "It has closed over. It closes over every time.",
		"bite": {"trait": Traits.MIGHT, "steps": 1},
		"modifiers": {&"combat": 2, &"defence": -1},
	},
	{
		"id": &"salt_line", "name": "The Broken Salt Line",
		"blurb": "Somebody drew it from the inside.",
		"bite": {"trait": Traits.NERVE, "steps": 1},
		"modifiers": {&"defence": 2, &"climb": -1},
	},
	{
		"id": &"the_ledger", "name": "The Other Ledger",
		"blurb": "Every room you have been in, written down before you got there.",
		"bite": {"trait": Traits.WITS, "steps": 1},
		"modifiers": {&"search": 2, &"luck": -1},
	},
	{
		"id": &"unquiet_candle", "name": "The Unquiet Candle",
		"blurb": "It will not go out, and it will not stop leaning towards something.",
		"bite": {"trait": Traits.NERVE, "steps": 1},
		"modifiers": {&"search": 1, &"escape": -1},
	},
	{
		"id": &"second_shadow", "name": "The Second Shadow",
		"blurb": "You have two now. Only one of them is doing what you are doing.",
		"bite": {"trait": Traits.SPEED, "steps": 1},
		"modifiers": {&"climb": 2, &"luck": -1},
	},
]

static var _by_id: Dictionary[StringName, CurseDef] = {}
static var _all: Array[CurseDef] = []


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	for data in CURSES:
		var def := CurseDef.from_dict(data)
		_by_id[def.id] = def
		_all.append(def)


static func all() -> Array[CurseDef]:
	_ensure_built()
	return _all


static func size() -> int:
	return CURSES.size()


static func all_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for def in all():
		ids.append(def.id)
	return ids


static func get_def(curse_id: StringName) -> CurseDef:
	_ensure_built()
	return _by_id.get(curse_id)


static func has_curse(curse_id: StringName) -> bool:
	_ensure_built()
	return _by_id.has(curse_id)


## Translated on the way out — the English name is the key.
static func display_name(curse_id: StringName) -> String:
	var def := get_def(curse_id)
	if def == null:
		return "—"
	return String(TranslationServer.translate(StringName(def.display_name)))


## Authoring check, run by the `--events` harness.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen := {}
	for data in CURSES:
		var curse_id: StringName = data["id"]
		if seen.has(curse_id):
			errors.append("duplicate curse id %s" % curse_id)
		seen[curse_id] = true
	for def in _all:
		errors.append_array(def.validation_errors())

	# THE CLOCK MUST RUN OUT. The curse roll throws a fixed number of dice, so it
	# has a fixed maximum; a deck no deeper than that maximum is one a table could
	# empty and still never break. See the note on CURSES.
	var ceiling := Dice.best_of(CurseTrack.ROLL_DICE)
	if CURSES.size() <= ceiling:
		errors.append("%d curses against a curse roll that can reach %d; the last one must be a certainty" % [
			CURSES.size(), ceiling])
	return errors
