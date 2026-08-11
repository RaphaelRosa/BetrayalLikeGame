## The hand-made monsters. Content, not logic.
##
## Must be byte-identical on every peer: the network layer only ever ships foe
## *ids* and spawn order, never foe data — the same contract [RoomCatalog] has for
## rooms and [CurseCatalog] has for curses.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## Run [code]--haunt[/code] after editing: it validates every entry here before it
## checks anything else.
##
## [b]The numbers are written against the die.[/b] A roll of N dice averages N, so
## a foe with Might 5 beats a hero with Might 4 rather more often than not, and by
## about one point when it does. A fight is therefore several exchanges rather
## than one, which is what makes bringing a second piece worth the walk.
class_name FoeCatalog
extends RefCounted

const FOES: Array[Dictionary] = [
	{
		"id": &"bell_warden", "name": "The Bell-Warden",
		"blurb": "It has been standing in the dark with its hands over its ears for a hundred years, and now it can hear again.",
		"traits": {Traits.MIGHT: 5, Traits.SPEED: 3},
		"stamina": 4,
		"art": "res://scenes/foes/bell_warden.tscn",
	},
	{
		"id": &"toller", "name": "The Toller",
		"blurb": "It rings when the Bell-Warden cannot, and it never once misses a beat.",
		"traits": {Traits.MIGHT: 3, Traits.SPEED: 3},
		"stamina": 2,
		"art": "res://scenes/foes/toller.tscn",
	},
	{
		"id": &"gnawer", "name": "A Gnawer",
		"blurb": "Alone it is nothing. It has never once been alone.",
		"traits": {Traits.MIGHT: 3, Traits.SPEED: 4},
		"stamina": 2,
		"art": "res://scenes/foes/gnawer.tscn",
	},
	{
		"id": &"the_maw", "name": "The Maw",
		"blurb": "It does not chase. It waits for the dark to bring you to it, and the dark always does.",
		"traits": {Traits.MIGHT: 5, Traits.SPEED: 3},
		"stamina": 5,
		"art": "res://scenes/foes/the_maw.tscn",
	},
]

static var _by_id: Dictionary[StringName, FoeDef] = {}


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	for data in FOES:
		var def := FoeDef.from_dict(data)
		_by_id[def.id] = def


static func get_def(foe_id: StringName) -> FoeDef:
	_ensure_built()
	return _by_id.get(foe_id)


static func has(foe_id: StringName) -> bool:
	return get_def(foe_id) != null


static func all_ids() -> Array[StringName]:
	_ensure_built()
	var ids: Array[StringName] = []
	for foe_id in _by_id:
		ids.append(foe_id)
	return ids


static func size() -> int:
	return FOES.size()


## Translated on the way out — the English name is the key. The fallback is
## player-visible in the combat log, so it translates too.
static func display_name(foe_id: StringName) -> String:
	var def := get_def(foe_id)
	if def == null:
		return String(TranslationServer.translate(&"Something"))
	return String(TranslationServer.translate(StringName(def.display_name)))


## Authoring check for the whole catalog, run by the `--haunt` harness.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen: Dictionary[StringName, bool] = {}
	for data in FOES:
		var foe_id: StringName = data.get("id", &"")
		if seen.has(foe_id):
			errors.append("%s is in the catalog twice" % foe_id)
		seen[foe_id] = true
	for foe_id in _by_id:
		errors.append_array(_by_id[foe_id].validation_errors())
	return errors
