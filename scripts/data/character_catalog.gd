## Autoload: [code]Catalog[/code] — the pickable characters.
##
## Static data only, no state, no networking. It must be byte-identical on every
## peer: the network layer only ever ships character *ids*, never character
## data. When this becomes real content, swap the const array for a directory of
## [Resource] files loaded here — the rest of the stack will not notice.
##
## Invariant: [code]size() >= NetConfig.MAX_PLAYERS[/code], because characters
## are unique per seat and the table can hold up to MAX_PLAYERS seats.
##
## [b]Traits.[/b] A character is four tracks — Might, Speed, Wits, Nerve — and the
## index each one's clip starts on. [Traits] owns what a track means and every
## rule about moving along one; this file only holds the numbers. They belong to
## the SEAT, not to the player: a human dropping out leaves the character behind,
## so an AI takeover inherits the same four numbers and whatever has happened to
## them.
##
## [b]Speed is also the turn budget.[/b] It is a trait like the other three and is
## rolled like the other three, but its current value is additionally the number
## of actions the seat gets when its turn begins. That double duty is deliberate
## and comes straight from the tabletop: taking a beating should slow a piece
## down, not merely make it worse at rolling.
##
## [b]Prose.[/b] Two fields, read in two places. [code]blurb[/code] is one line and
## has to fit on a row; [code]flavour[/code] is the paragraph the character gallery
## puts beside the model, read once while choosing and never again. Both are
## required — see [method validation_errors] — because a character with neither is
## a name and four numbers, and four numbers do not make anybody want to be
## anybody.
##
## [b]Art.[/b] An optional [code]art[/code] path names a scene for the piece, the
## same contract [RoomCatalog] has for rooms: a path and never a [PackedScene], so
## loading this catalog never drags a mesh into the headless harness. That is where
## a skeletal mesh goes. No character has one yet; [PawnView] draws a placeholder.
extends Node

## Actions per turn for a character whose Speed cannot be read at all. Only ever
## reached by a malformed table, which [method validation_errors] reports.
const DEFAULT_SPEED := 3
## Bounds a Speed track's living values are checked against. The lower one keeps a
## living piece able to act; the upper one keeps one turn from being a whole match.
const MIN_SPEED := 1
const MAX_SPEED := 6

## Every character. Each track is read by [Traits]: index 0 is the skull and holds
## 0, the values never fall, and the clip starts on [code]start[/code].
##
## The four starting values deliberately add up to the same total for everybody —
## a character is a SHAPE, not a tier. The Warden is worth as much as the Vagrant;
## they are simply wrong for different rooms.
const CHARACTERS: Array[Dictionary] = [
	{"id": &"warden", "name": "The Warden",
		"art": "res://scenes/pawns/warden.tscn",
		"blurb": "Holds the line. Slow, unmovable.",
		"flavour": "Forty years on a door nobody came through. He was not told what "
			+ "was behind it and never asked, which is the whole of the job. Now the "
			+ "door is open and he is on the wrong side of it, and he is walking "
			+ "towards the noise because that is the only direction he knows.",
		"tracks": {
			&"might": [0, 2, 3, 4, 5, 5, 6, 7],
			&"speed": [0, 1, 1, 2, 2, 3, 3, 4],
			&"wits":  [0, 1, 2, 2, 3, 3, 4, 4],
			&"nerve": [0, 2, 3, 4, 4, 5, 5, 6],
		},
		"start": {&"might": 4, &"speed": 3, &"wits": 3, &"nerve": 4}},

	{"id": &"seer", "name": "The Seer",
		"art": "res://scenes/pawns/seer.tscn",
		"blurb": "Reads the dungeon a room ahead.",
		"flavour": "She has seen every room in here, once, in the wrong order and "
			+ "without knowing which was which. Walking it is only the tedious part "
			+ "of finding out. The trouble with knowing what is coming is that it "
			+ "still comes.",
		"tracks": {
			&"might": [0, 1, 2, 2, 3, 3, 4, 4],
			&"speed": [0, 1, 2, 3, 3, 4, 4, 5],
			&"wits":  [0, 3, 4, 4, 5, 6, 6, 7],
			&"nerve": [0, 2, 2, 3, 4, 4, 5, 5],
		},
		"start": {&"might": 3, &"speed": 3, &"wits": 4, &"nerve": 3}},

	{"id": &"ratcatcher", "name": "The Ratcatcher",
		"art": "res://scenes/pawns/ratcatcher.tscn",
		"blurb": "Cheap tricks, cheaper allies.",
		"flavour": "Paid by the tail, and the cellars under the city pay better than "
			+ "the streets over it. Every passage down here is a passage she has "
			+ "already crawled after something smaller and faster than she is. She "
			+ "is not brave. She is simply not surprised by much.",
		"tracks": {
			&"might": [0, 1, 2, 2, 3, 3, 4, 5],
			&"speed": [0, 2, 3, 3, 4, 4, 5, 6],
			&"wits":  [0, 2, 3, 3, 4, 4, 5, 5],
			&"nerve": [0, 2, 3, 4, 4, 5, 5, 6],
		},
		"start": {&"might": 3, &"speed": 4, &"wits": 3, &"nerve": 3}},

	{"id": &"knave", "name": "The Gilded Knave",
		"art": "res://scenes/pawns/knave.tscn",
		"blurb": "Takes the loot, takes the risk.",
		"flavour": "Third son of a house with nothing left but the name on the gate, "
			+ "and he intends to buy it back one room at a time. The armour is real. "
			+ "The confidence is mostly real. He has never once left a chest unopened "
			+ "and does not consider this a flaw.",
		"tracks": {
			&"might": [0, 2, 2, 3, 4, 4, 5, 5],
			&"speed": [0, 2, 3, 4, 4, 5, 5, 6],
			&"wits":  [0, 1, 2, 3, 3, 4, 4, 5],
			&"nerve": [0, 1, 2, 3, 3, 4, 5, 5],
		},
		"start": {&"might": 3, &"speed": 3, &"wits": 3, &"nerve": 3}},

	{"id": &"emberwright", "name": "The Emberwright",
		"art": "res://scenes/pawns/emberwright.tscn",
		"blurb": "Burns problems, and bridges.",
		"flavour": "Guild-trained, guild-expelled, and the guild will not say for "
			+ "what. Fire solves a remarkable number of problems and creates exactly "
			+ "one, and she has always been willing to make that trade. Stand behind "
			+ "her. Not beside her.",
		"tracks": {
			&"might": [0, 2, 3, 3, 4, 5, 5, 6],
			&"speed": [0, 1, 2, 3, 3, 4, 4, 5],
			&"wits":  [0, 2, 3, 4, 4, 5, 5, 6],
			&"nerve": [0, 1, 2, 2, 3, 3, 4, 4],
		},
		"start": {&"might": 4, &"speed": 3, &"wits": 3, &"nerve": 3}},

	{"id": &"tidecaller", "name": "The Tidecaller",
		"art": "res://scenes/pawns/tidecaller.tscn",
		"blurb": "Moves the board, not the pieces.",
		"flavour": "There is water under this place, and it was here first. He does "
			+ "not push people around; he changes where the room is and lets them "
			+ "arrive somewhere else. Patient in the way a river is patient, which is "
			+ "to say not patient at all — simply slower than you.",
		"tracks": {
			&"might": [0, 1, 2, 3, 3, 4, 4, 5],
			&"speed": [0, 1, 2, 3, 4, 4, 5, 5],
			&"wits":  [0, 2, 3, 4, 5, 5, 6, 6],
			&"nerve": [0, 2, 2, 3, 3, 4, 4, 5],
		},
		"start": {&"might": 3, &"speed": 3, &"wits": 3, &"nerve": 3}},

	{"id": &"oracle", "name": "The Bone Oracle",
		"art": "res://scenes/pawns/oracle.tscn",
		"blurb": "Trades certainty for power.",
		"flavour": "Asks the bones, and the bones answer — not always the question "
			+ "asked, and never for free. She came down here because something below "
			+ "started answering before she threw them. She would very much like to "
			+ "know what, and she is aware that this is how it starts.",
		"tracks": {
			&"might": [0, 1, 1, 2, 2, 3, 3, 4],
			&"speed": [0, 1, 1, 2, 2, 3, 4, 4],
			&"wits":  [0, 3, 4, 5, 5, 6, 7, 7],
			&"nerve": [0, 2, 3, 4, 4, 5, 5, 6],
		},
		"start": {&"might": 3, &"speed": 3, &"wits": 3, &"nerve": 4}},

	{"id": &"vagrant", "name": "The Vagrant",
		"art": "res://scenes/pawns/vagrant.tscn",
		"blurb": "Starts with nothing. Ends with everything.",
		"flavour": "No house, no guild, no name worth giving twice, and therefore "
			+ "nothing down here that can be taken off him. He walks fast because he "
			+ "always has, and he picks things up because he always has. By the end "
			+ "he will be the richest person in the room. He usually is.",
		"tracks": {
			&"might": [0, 1, 2, 2, 3, 3, 4, 5],
			&"speed": [0, 2, 3, 4, 5, 5, 6, 6],
			&"wits":  [0, 1, 2, 2, 3, 4, 4, 5],
			&"nerve": [0, 2, 3, 3, 4, 4, 5, 6],
		},
		"start": {&"might": 3, &"speed": 4, &"wits": 3, &"nerve": 4}},
]

## Tracks converted once, keyed by character then trait. Built lazily because an
## autoload's [method _ready] ordering is not something the rest of the stack
## should have to know about.
var _tracks: Dictionary[StringName, Dictionary] = {}


func _ensure_built() -> void:
	if not _tracks.is_empty():
		return
	for entry in CHARACTERS:
		var per_trait: Dictionary[StringName, PackedInt32Array] = {}
		var authored: Dictionary = entry.get("tracks", {})
		for trait_id: StringName in authored:
			per_trait[trait_id] = PackedInt32Array(authored[trait_id])
		_tracks[entry["id"]] = per_trait


func size() -> int:
	return CHARACTERS.size()


func all_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry in CHARACTERS:
		ids.append(entry["id"])
	return ids


func has_character(character_id: StringName) -> bool:
	for entry in CHARACTERS:
		if entry["id"] == character_id:
			return true
	return false


func get_character(character_id: StringName) -> Dictionary:
	for entry in CHARACTERS:
		if entry["id"] == character_id:
			return entry
	return {}


## Translated on the way out — the English name is the key. Character names ride
## inside lobby rows, log lines and banners, past a [Control]'s auto-translate.
func display_name(character_id: StringName) -> String:
	var entry := get_character(character_id)
	var name := String(entry.get("name", "—"))
	if name == "—":
		return name
	return String(TranslationServer.translate(StringName(name)))


## This character's track for one trait, or empty if either is unknown. The array
## is the built copy, so callers must treat it as read-only — it is content, and
## content is identical on every peer for the whole match.
func track_of(character_id: StringName, trait_id: StringName) -> PackedInt32Array:
	_ensure_built()
	var per_trait: Dictionary = _tracks.get(character_id, {})
	return per_trait.get(trait_id, PackedInt32Array())


## Which index this character's clip starts on. Clamped rather than trusted, so a
## typo in the table above cannot put a piece on the skull at the start of a match.
func start_index_of(character_id: StringName, trait_id: StringName) -> int:
	var track := track_of(character_id, trait_id)
	if track.is_empty():
		return Traits.DEAD_INDEX
	var start := int(get_character(character_id).get("start", {}).get(trait_id, 0))
	return clampi(start, Traits.MIN_LIVING_INDEX, Traits.top_index(track))


## What this trait is worth before anything has happened to it.
func trait_start_value(character_id: StringName, trait_id: StringName) -> int:
	var track := track_of(character_id, trait_id)
	return Traits.value_at(track, start_index_of(character_id, trait_id))


## Actions this character gets in a turn before anything has happened to it — its
## starting Speed, and nothing else. The LIVE budget comes off the pawn's current
## Speed ([method Pawn.action_budget]), because damage is supposed to slow a piece
## down; this is only the number a fresh piece starts with.
##
## Clamped rather than trusted, so a typo in the table above cannot hand a seat an
## unbounded turn.
func speed_of(character_id: StringName) -> int:
	var track := track_of(character_id, Traits.SPEED)
	if track.is_empty():
		return DEFAULT_SPEED
	return clampi(trait_start_value(character_id, Traits.SPEED), MIN_SPEED, MAX_SPEED)


## Scene for this character's piece, or "" for the placeholder. A path, never a
## [PackedScene] — see the note at the top of this file.
func art_path(character_id: StringName) -> String:
	return String(get_character(character_id).get("art", ""))


## Authoring check, run by the `--dice` harness. Catches every malformed track
## before one can reach a match as a character who cannot be damaged, cannot be
## healed, or starts dead.
func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen := {}
	for entry in CHARACTERS:
		var character_id: StringName = entry["id"]
		var who := String(entry.get("name", character_id))
		if seen.has(character_id):
			errors.append("duplicate character id %s" % character_id)
		seen[character_id] = true

		# A character with no prose is a name and four numbers, which is what the
		# lobby was before the gallery. Checked here rather than left to whoever
		# eventually notices the blank half of a panel.
		if String(entry.get("blurb", "")).is_empty():
			errors.append("%s has no blurb" % who)
		if String(entry.get("flavour", "")).is_empty():
			errors.append("%s has no flavour text for the gallery" % who)

		var authored: Dictionary = entry.get("tracks", {})
		for trait_id in Traits.ALL:
			if not authored.has(trait_id):
				errors.append("%s has no %s track" % [who, trait_id])
				continue
			errors.append_array(Traits.track_errors(who, trait_id,
				track_of(character_id, trait_id),
				int(entry.get("start", {}).get(trait_id, 0))))
		for trait_id: StringName in authored:
			if not Traits.is_known(trait_id):
				errors.append("%s has a track for unknown trait %s" % [who, trait_id])

		# Speed doubles as the turn budget, so its whole LIVING range has to be a
		# sane number of actions — not merely the value it happens to start on.
		var speed_track := track_of(character_id, Traits.SPEED)
		for i in range(Traits.MIN_LIVING_INDEX, speed_track.size()):
			if speed_track[i] < MIN_SPEED or speed_track[i] > MAX_SPEED:
				errors.append("%s's Speed reaches %d; the budget must stay %d..%d" % [
					who, speed_track[i], MIN_SPEED, MAX_SPEED])
				break

	if CHARACTERS.size() < NetConfig.MAX_PLAYERS:
		errors.append("only %d characters for a table of %d" % [
			CHARACTERS.size(), NetConfig.MAX_PLAYERS])
	return errors
