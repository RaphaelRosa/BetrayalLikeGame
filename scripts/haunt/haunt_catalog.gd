## The hand-made haunts, and the table that says which one you got.
##
## Must be byte-identical on every peer: nothing about a haunt crosses the wire at
## all — not the reveal, not the spawns, not the goals. The curse that broke the
## track is already a fact everybody has, and this table turns it into a match.
## Same contract [RoomCatalog] has for rooms and [CurseCatalog] has for curses.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## Run [code]--haunt[/code] after editing.
class_name HauntCatalog
extends RefCounted

const HAUNTS: Array[Dictionary] = [
	{
		"id": &"bell_woke", "name": "What the Bell Woke",
		"tome": "The bell above you has not been rung in a hundred years, and something below has been counting the silence. It has finished counting. It is coming up the stair, and it is coming for whoever rang.",
		"spawns": [
			{"foe": &"bell_warden", "where": HauntDef.WHERE_BREAKING, "mortal": true},
			# The escort. Might 3 answers Might 3 — a fair fight, on purpose, so the
			# table learns the opposed roll on something that goes down before it ever
			# has to try that roll against the warden's Might 5.
			{"foe": &"toller", "where": HauntDef.WHERE_BREAKING},
		],
		"goals": {
			HauntSide.HEROES: {"kind": HauntGoal.SLAY, "foe": &"bell_warden"},
			HauntSide.DUNGEON: {"kind": HauntGoal.OUTLAST},
		},
		"doom_rounds": 4,
	},
	{
		"id": &"hungry_dark", "name": "The Hungry Dark",
		"tome": "Nothing down here was ever asleep. It only waited for a door to open, and one just did. It does not want the bell rung or the warden avenged — it wants you, and it is patient the way a held breath is patient. Every room is closer to its teeth. Keep moving. Keep breathing. Outlasting it is the only victory this place has ever offered anyone.",
		"spawns": [
			{"foe": &"the_maw", "where": HauntDef.WHERE_BREAKING},
			{"foe": &"gnawer", "where": HauntDef.WHERE_BREAKING, "count": 3},
		],
		"goals": {
			HauntSide.HEROES: {"kind": HauntGoal.OUTLAST},
			HauntSide.DUNGEON: {"kind": HauntGoal.SLAUGHTER},
		},
		"doom_rounds": 6,
	},
]

## The one that comes up when the track breaks with no curse to blame.
##
## That is not a hypothetical: the exploration cap is gone, so a match ends only
## when the dungeon runs out of things to reveal — see
## [method MatchController.server_force_break] — and a table that sealed every
## door without ever drawing a curse would otherwise reach the reveal with nothing
## to look up. It is rare and it is still a match, so it gets a haunt rather than
## an error.
const DEFAULT_HAUNT := &"bell_woke"

## [b]The reveal.[/b] Which curse broke the track names which haunt — the
## tabletop's omen table, with one axis instead of two.
##
## The tabletop cross-references the omen AND the room it was found in, so the
## same omen can mean several different nights. That is a WIDER KEY, not a
## different mechanism: when there are enough haunts to want it, this becomes a
## dictionary of dictionaries and nothing that reads it changes.
##
## Written out in full, one line per curse, rather than defaulted. Thirteen lines
## pointing at two haunts is honest about how much content there is; a default
## would hide it, and worse, would let a curse added later silently inherit
## somebody else's night. [method validation_errors] holds this table and
## [constant CurseCatalog.CURSES] to exactly the same length.
const REVEAL: Dictionary[StringName, StringName] = {
	&"black_dog": &"hungry_dark",
	&"cracked_bell": &"bell_woke",
	&"dead_mans_ring": &"bell_woke",
	&"mourning_mask": &"bell_woke",
	&"thirteenth_key": &"bell_woke",
	&"weeping_girl": &"bell_woke",
	&"long_shadow": &"hungry_dark",
	&"open_grave": &"hungry_dark",
	&"the_bite": &"hungry_dark",
	&"salt_line": &"bell_woke",
	&"the_ledger": &"bell_woke",
	&"unquiet_candle": &"bell_woke",
	&"second_shadow": &"hungry_dark",
}

static var _by_id: Dictionary[StringName, HauntDef] = {}
static var _all: Array[HauntDef] = []


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	for data in HAUNTS:
		var def := HauntDef.from_dict(data)
		_by_id[def.id] = def
		_all.append(def)


static func all() -> Array[HauntDef]:
	_ensure_built()
	return _all


static func size() -> int:
	return HAUNTS.size()


static func get_def(haunt_id: StringName) -> HauntDef:
	_ensure_built()
	return _by_id.get(haunt_id)


static func has(haunt_id: StringName) -> bool:
	return get_def(haunt_id) != null


## Translated on the way out — the English name is the key.
static func display_name(haunt_id: StringName) -> String:
	var def := get_def(haunt_id)
	if def == null:
		return "—"
	return String(TranslationServer.translate(StringName(def.display_name)))


## Which haunt this curse wakes. [param curse_id] may be empty — that is the
## forced break, and it gets [constant DEFAULT_HAUNT].
##
## Pure content, called on every peer rather than broadcast. Never answers an
## unknown id: a reveal that fell through would be a match that broke its track
## and then carried on as though nothing had happened.
static func reveal(curse_id: StringName) -> StringName:
	var haunt_id: StringName = REVEAL.get(curse_id, DEFAULT_HAUNT)
	return haunt_id if has(haunt_id) else DEFAULT_HAUNT


## Authoring check for the whole catalog, run by the `--haunt` harness.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen: Dictionary[StringName, bool] = {}
	for data in HAUNTS:
		var haunt_id: StringName = data.get("id", &"")
		if seen.has(haunt_id):
			errors.append("duplicate haunt id %s" % haunt_id)
		seen[haunt_id] = true
	for def in _all:
		errors.append_array(def.validation_errors())

	if not has(DEFAULT_HAUNT):
		errors.append("the default haunt %s does not exist" % DEFAULT_HAUNT)

	# THE TABLE MUST COVER THE DECK. Every curse has to name a night, or drawing
	# the one that was forgotten reveals the default and looks like a bug in the
	# roll rather than a hole in a table.
	var named: Dictionary[StringName, bool] = {}
	for curse_id in CurseCatalog.all_ids():
		if not REVEAL.has(curse_id):
			errors.append("no haunt is revealed by %s" % curse_id)
	for curse_id: StringName in REVEAL:
		if not CurseCatalog.has_curse(curse_id):
			errors.append("the reveal names %s, which is not a curse" % curse_id)
		if not has(REVEAL[curse_id]):
			errors.append("%s reveals unknown haunt %s" % [curse_id, REVEAL[curse_id]])
		named[REVEAL[curse_id]] = true

	# And every haunt has to be reachable. An unreachable one is a night nobody
	# will ever play, which is indistinguishable from one that has not been written.
	for def in _all:
		if not named.has(def.id) and def.id != DEFAULT_HAUNT:
			errors.append("%s is revealed by no curse; nothing can ever play it" % def.id)
	return errors
