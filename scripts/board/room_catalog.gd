## The hand-made rooms. Content, not logic.
##
## Must be byte-identical on every peer: the network layer only ever ships room
## *ids*, never room data — the same contract [code]Catalog[/code] has for
## characters. When this becomes real content, swap [constant ROOMS] for a
## directory of [Resource] files loaded here and nothing downstream notices.
##
## A namespace like [NetConfig] rather than an autoload, so it can be used from
## anywhere with no initialization-order concerns.
##
## [b]Authoring.[/b] Everything is written unrotated, footprint starting at
## (0,0). [code]size[/code] is [code]Vector2i(columns, rows)[/code], so
## [code]Vector2i(1, 3)[/code] is a tall corridor one cell wide. A door is
## [code]Vector3i(cell_x, cell_y, direction)[/code] and must face off the edge of
## the footprint. Run [code]--board[/code] after editing: it validates every
## entry here before it validates anything else.
##
## Every room appears at most once in a match — [RoomDeck] holds each id exactly
## once and a placed room never returns to it. The deck is therefore also the
## hard limit on how far a dungeon can be explored.
class_name RoomCatalog
extends RefCounted

# Shorthand, so the table below reads as a map rather than as code.
const _E := BoardConfig.DIR_EAST
const _S := BoardConfig.DIR_SOUTH
const _W := BoardConfig.DIR_WEST
const _N := BoardConfig.DIR_NORTH

## The tile every match starts on. Never drafted, never rotated, always at
## [constant BoardConfig.ENTRANCE_ORIGIN] — all seats begin here, and the board
## is identical at the start of every single match.
##
## One cell wide and three tall: the two long side walls carry three doors each,
## and the two short ends are solid. The south end is the gate the party came in
## through — lore only, it is a wall and nobody leaves that way. The north end is
## deliberately blank and reserved for a feature that does not exist yet.
const ENTRANCE_ID := &"threshold"

const ENTRANCE: Dictionary = {
	"id": ENTRANCE_ID,
	"name": "The Threshold",
	"size": Vector2i(1, 3),
	"kind": &"entrance",
	"doors": [
		Vector3i(0, 0, _W), Vector3i(0, 1, _W), Vector3i(0, 2, _W),
		Vector3i(0, 0, _E), Vector3i(0, 1, _E), Vector3i(0, 2, _E),
	],
	"wall_features": [
		{"cell": Vector2i(0, 2), "dir": _S, "feature": RoomDef.FEATURE_GATE},
	],
}

## The draft deck's contents. Order here is irrelevant — [RoomDeck] shuffles it
## from the match seed.
const ROOMS: Array[Dictionary] = [
	{
		"id": &"long_hall", "name": "Long Hall", "size": Vector2i(3, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E), Vector3i(1, 0, _S)],
	},
	{
		"id": &"guard_post", "name": "Guard Post", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(0, 0, _N), Vector3i(0, 0, _E)],
	},
	{
		"id": &"cistern", "name": "The Cistern", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N), Vector3i(1, 1, _E)],
	},
	{
		"id": &"armoury", "name": "Armoury", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _E), Vector3i(0, 0, _N)],
	},
	{
		"id": &"crypt", "name": "Crypt", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(1, 0, _E), Vector3i(0, 0, _N)],
	},
	{
		"id": &"scriptorium", "name": "Scriptorium", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _S), Vector3i(0, 0, _E)],
	},
	{
		"id": &"kennel", "name": "The Kennel", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 0, _S)],
	},
	{
		"id": &"shrine", "name": "Sunken Shrine", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 1, _S), Vector3i(0, 0, _N)],
	},
	{
		"id": &"stairwell", "name": "Broken Stairwell", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _E), Vector3i(0, 0, _W), Vector3i(0, 0, _N)],
	},
	{
		"id": &"gallery", "name": "The Gallery", "size": Vector2i(3, 2),
		"doors": [
			Vector3i(0, 0, _W), Vector3i(2, 1, _E),
			Vector3i(1, 0, _N), Vector3i(1, 1, _S),
		],
	},
	{
		"id": &"oubliette", "name": "Oubliette", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _N)],
	},
	{
		"id": &"refectory", "name": "Refectory", "size": Vector2i(2, 2),
		"doors": [
			Vector3i(0, 0, _N), Vector3i(1, 0, _E),
			Vector3i(1, 1, _S), Vector3i(0, 1, _W),
		],
	},
	{
		"id": &"workshop", "name": "Workshop", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _N), Vector3i(1, 0, _S)],
	},
	{
		"id": &"vault", "name": "The Vault", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W)], "kind": &"treasure",
	},
	{
		"id": &"passage", "name": "Narrow Passage", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _E), Vector3i(0, 0, _W)],
	},
	{
		"id": &"antechamber", "name": "Antechamber", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(0, 0, _E), Vector3i(0, 1, _W)],
	},
	{
		"id": &"undercroft", "name": "The Undercroft", "size": Vector2i(3, 2),
		"doors": [Vector3i(0, 1, _W), Vector3i(2, 0, _N), Vector3i(2, 1, _E)],
	},
	{
		"id": &"well_room", "name": "Well Room", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(1, 1, _E), Vector3i(0, 0, _W)],
	},
]

static var _by_id: Dictionary[StringName, RoomDef] = {}
static var _draftable: Array[RoomDef] = []


static func _ensure_built() -> void:
	if not _by_id.is_empty():
		return
	var entrance := RoomDef.from_dict(ENTRANCE)
	_by_id[entrance.id] = entrance
	for data in ROOMS:
		var def := RoomDef.from_dict(data)
		_by_id[def.id] = def
		_draftable.append(def)


static func entrance() -> RoomDef:
	_ensure_built()
	return _by_id[ENTRANCE_ID]


## Every room that can be drawn — the entrance is excluded, it is placed, not
## drafted.
static func draftable() -> Array[RoomDef]:
	_ensure_built()
	return _draftable


static func draftable_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for def in draftable():
		ids.append(def.id)
	return ids


static func get_def(room_id: StringName) -> RoomDef:
	_ensure_built()
	return _by_id.get(room_id)


static func has_room(room_id: StringName) -> bool:
	_ensure_built()
	return _by_id.has(room_id)


static func display_name(room_id: StringName) -> String:
	var def := get_def(room_id)
	return def.display_name if def != null else "—"


## Authoring check, run by the `--board` harness. Catches duplicate ids and any
## malformed door or wall feature before they can produce an unplaceable deck.
static func validation_errors() -> Array[String]:
	_ensure_built()
	var errors: Array[String] = []
	var seen := {}
	for data in [ENTRANCE] + ROOMS:
		var room_id: StringName = data["id"]
		if seen.has(room_id):
			errors.append("duplicate room id %s" % room_id)
		seen[room_id] = true
	for def in _by_id.values():
		errors.append_array(def.validation_errors())
	return errors
