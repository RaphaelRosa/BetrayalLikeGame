## Autoload: [code]Catalog[/code] — the pickable characters.
##
## Static data only, no state, no networking. It must be byte-identical on every
## peer: the network layer only ever ships character *ids*, never character
## data. When this becomes real content, swap the const array for a directory of
## [Resource] files loaded here — the rest of the stack will not notice.
##
## Invariant: [code]size() >= NetConfig.MAX_PLAYERS[/code], because characters
## are unique per seat and the table can hold up to MAX_PLAYERS seats.
extends Node

const CHARACTERS: Array[Dictionary] = [
	{"id": &"warden", "name": "The Warden", "blurb": "Holds the line. Slow, unmovable."},
	{"id": &"seer", "name": "The Seer", "blurb": "Reads the dungeon a room ahead."},
	{"id": &"ratcatcher", "name": "The Ratcatcher", "blurb": "Cheap tricks, cheaper allies."},
	{"id": &"knave", "name": "The Gilded Knave", "blurb": "Takes the loot, takes the risk."},
	{"id": &"emberwright", "name": "The Emberwright", "blurb": "Burns problems, and bridges."},
	{"id": &"tidecaller", "name": "The Tidecaller", "blurb": "Moves the board, not the pieces."},
	{"id": &"oracle", "name": "The Bone Oracle", "blurb": "Trades certainty for power."},
	{"id": &"vagrant", "name": "The Vagrant", "blurb": "Starts with nothing. Ends with everything."},
]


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


func display_name(character_id: StringName) -> String:
	var entry := get_character(character_id)
	return String(entry.get("name", "—"))
