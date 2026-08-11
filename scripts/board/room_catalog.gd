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
	# Silent, and it has to be: every seat begins standing here, so a symbol on it
	# would fire for nobody (nothing is ever DISCOVERED here) or for everybody at
	# once. The dungeon starts the moment you go through a door.
	"symbol": RoomSymbol.NONE,
	"doors": [
		Vector3i(0, 0, _W), Vector3i(0, 1, _W), Vector3i(0, 2, _W),
		Vector3i(0, 0, _E), Vector3i(0, 1, _E), Vector3i(0, 2, _E),
	],
	"wall_features": [
		{"cell": Vector2i(0, 2), "dir": _S, "feature": RoomDef.FEATURE_GATE},
	],
	"art": "res://scenes/rooms/threshold.tscn",
}

## The draft deck's contents. Order here is irrelevant — [RoomDeck] shuffles it
## from the match seed.
##
## [b]Every room says what happens the first time somebody walks into it.[/b]
## [code]symbol[/code] is a [RoomSymbol], and it is written out even when it is
## [constant RoomSymbol.NONE] — a quiet room is a decision, not an omission. The
## quiet ones are the corridors and landings: they are what lets a turn keep going
## after a step, and they are the reason a symbol means anything.
##
## The spread is roughly the tabletop's — about a quarter each of curses, events
## and items, a handful of boons, and the rest silent. `--events` counts it and
## complains if any one symbol disappears. Two ceilings hold it in shape: event
## rooms may not outnumber event cards ([method EventCatalog.validation_errors]),
## and curse rooms past [CurseCatalog]'s thirteen would never all deal.
const ROOMS: Array[Dictionary] = [
	{
		"id": &"long_hall", "name": "Long Hall", "size": Vector2i(3, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E), Vector3i(1, 0, _S)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/long_hall.tscn",
	},
	{
		"id": &"guard_post", "name": "Guard Post", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(0, 0, _N), Vector3i(0, 0, _E)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/guard_post.tscn",
	},
	{
		"id": &"cistern", "name": "The Cistern", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N), Vector3i(1, 1, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/cistern.tscn",
	},
	{
		"id": &"armoury", "name": "Armoury", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _E), Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/armoury.tscn",
	},
	{
		"id": &"crypt", "name": "Crypt", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(1, 0, _E), Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/crypt.tscn",
	},
	{
		"id": &"scriptorium", "name": "Scriptorium", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _S), Vector3i(0, 0, _E)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/scriptorium.tscn",
	},
	{
		"id": &"kennel", "name": "The Kennel", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 0, _S)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/kennel.tscn",
	},
	{
		"id": &"shrine", "name": "Sunken Shrine", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 1, _S), Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/shrine.tscn",
	},
	{
		"id": &"stairwell", "name": "Broken Stairwell", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _E), Vector3i(0, 0, _W), Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/stairwell.tscn",
	},
	{
		"id": &"gallery", "name": "The Gallery", "size": Vector2i(3, 2),
		"doors": [
			Vector3i(0, 0, _W), Vector3i(2, 1, _E),
			Vector3i(1, 0, _N), Vector3i(1, 1, _S),
		],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/gallery.tscn",
	},
	{
		"id": &"oubliette", "name": "Oubliette", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/oubliette.tscn",
	},
	{
		"id": &"refectory", "name": "Refectory", "size": Vector2i(2, 2),
		"doors": [
			Vector3i(0, 0, _N), Vector3i(1, 0, _E),
			Vector3i(1, 1, _S), Vector3i(0, 1, _W),
		],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/refectory.tscn",
	},
	{
		"id": &"workshop", "name": "Workshop", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _N), Vector3i(1, 0, _S)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/workshop.tscn",
	},
	{
		"id": &"vault", "name": "The Vault", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W)], "kind": &"treasure",
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/vault.tscn",
	},
	{
		"id": &"passage", "name": "Narrow Passage", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _E), Vector3i(0, 0, _W)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/passage.tscn",
	},
	{
		"id": &"antechamber", "name": "Antechamber", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(0, 0, _E), Vector3i(0, 1, _W)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/antechamber.tscn",
	},
	{
		"id": &"undercroft", "name": "The Undercroft", "size": Vector2i(3, 2),
		"doors": [Vector3i(0, 1, _W), Vector3i(2, 0, _N), Vector3i(2, 1, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/undercroft.tscn",
	},
	{
		"id": &"well_room", "name": "Well Room", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(1, 1, _E), Vector3i(0, 0, _W)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/well_room.tscn",
	},

	# The gothic half of the deck, dressed out of the Dark Fantasy pack. Same
	# rules as everything above — these are rooms first and a theme second.
	# They carry most of the curses because that is what they look like.
	{
		"id": &"chapel", "name": "The Chapel", "size": Vector2i(2, 3),
		"doors": [Vector3i(0, 0, _N), Vector3i(1, 2, _S), Vector3i(0, 1, _W)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/chapel.tscn",
	},
	{
		"id": &"ossuary", "name": "The Ossuary", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(1, 1, _E), Vector3i(0, 1, _S)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/ossuary.tscn",
	},
	{
		"id": &"gaol", "name": "The Gaol", "size": Vector2i(1, 3),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _E), Vector3i(0, 2, _S)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/gaol.tscn",
	},
	{
		"id": &"ritual_chamber", "name": "Ritual Chamber", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/ritual_chamber.tscn",
	},
	{
		"id": &"bell_tower", "name": "Foot of the Bell Tower", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _S), Vector3i(0, 0, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/bell_tower.tscn",
	},
	{
		"id": &"sanctum", "name": "The Sanctum", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(0, 1, _E), Vector3i(0, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/sanctum.tscn",
	},
	{
		"id": &"gargoyle_walk", "name": "Gargoyle Walk", "size": Vector2i(3, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E), Vector3i(1, 0, _N)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/gargoyle_walk.tscn",
	},
	{
		"id": &"larder", "name": "The Larder", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _S), Vector3i(1, 0, _E)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/larder.tscn",
	},
	{
		"id": &"tomb_row", "name": "Row of Tombs", "size": Vector2i(3, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 1, _E), Vector3i(1, 1, _S)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/tomb_row.tscn",
	},

	# The tabletop's half of the deck: twenty rooms chosen from Betrayal at House
	# on the Hill's tile lists (2nd and 3rd edition) and renamed for a dungeon.
	# None of these has art yet — an undressed room is drawn as the plain shell,
	# which is the contract — and the four BOON rooms are the 3rd edition's
	# trait-gain tiles (Gymnasium, Larder, Library, Chapel), one per trait.

	# The connectors. The reference's landings and hallways: what lets a turn
	# keep going, and the reason a symbol means anything.
	{
		"id": &"crossing", "name": "The Crossing", "size": Vector2i(1, 1),
		"doors": [
			Vector3i(0, 0, _W), Vector3i(0, 0, _N),
			Vector3i(0, 0, _E), Vector3i(0, 0, _S),
		],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/crossing.tscn",
	},
	{
		"id": &"dusty_corridor", "name": "Dusty Corridor", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _E)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/dusty_corridor.tscn",
	},
	{
		"id": &"grand_stair", "name": "Grand Stair", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _S), Vector3i(0, 0, _W)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/grand_stair.tscn",
	},
	{
		"id": &"statuary_corridor", "name": "Statuary Corridor", "size": Vector2i(3, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E)],
		"symbol": RoomSymbol.NONE,
		"art": "res://scenes/rooms/statuary_corridor.tscn",
	},

	# The item rooms.
	{
		"id": &"dicing_den", "name": "The Dicing Den", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N), Vector3i(1, 1, _S)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/dicing_den.tscn",
	},
	{
		"id": &"surgeons_theatre", "name": "Surgeon's Theatre", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _W), Vector3i(1, 1, _E)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/surgeons_theatre.tscn",
	},
	{
		"id": &"wine_cellar", "name": "Wine Cellar", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _S)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/wine_cellar.tscn",
	},
	{
		"id": &"midden", "name": "The Midden", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(0, 0, _S)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/midden.tscn",
	},
	{
		"id": &"bloody_cell", "name": "Bloody Cell", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 0, _E), Vector3i(0, 1, _S)],
		"symbol": RoomSymbol.ITEM,
		"art": "res://scenes/rooms/bloody_cell.tscn",
	},

	# The event rooms. The Chasm's doors are at its two ends on purpose —
	# crossing it is the whole of what the room is.
	{
		"id": &"chasm", "name": "The Chasm", "size": Vector2i(3, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/chasm.tscn",
	},
	{
		"id": &"furnace", "name": "The Furnace", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/furnace.tscn",
	},
	{
		"id": &"black_lake", "name": "The Black Lake", "size": Vector2i(3, 2),
		"doors": [Vector3i(0, 1, _W), Vector3i(2, 0, _N), Vector3i(2, 1, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/black_lake.tscn",
	},
	{
		"id": &"organ_loft", "name": "The Organ Loft", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(1, 0, _E)],
		"symbol": RoomSymbol.EVENT,
		"art": "res://scenes/rooms/organ_loft.tscn",
	},

	# The curse rooms. The Great Hall is the deck's only 3x3 — a centrepiece
	# room ought to cost the table something.
	{
		"id": &"great_hall", "name": "The Great Hall", "size": Vector2i(3, 3),
		"doors": [
			Vector3i(1, 0, _N), Vector3i(0, 1, _W),
			Vector3i(2, 1, _E), Vector3i(1, 2, _S),
		],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/great_hall.tscn",
	},
	{
		"id": &"rookery", "name": "The Rookery", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 1, _S), Vector3i(0, 0, _E)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/rookery.tscn",
	},
	{
		"id": &"athenaeum", "name": "The Athenaeum", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _W), Vector3i(0, 1, _S), Vector3i(1, 0, _N)],
		"symbol": RoomSymbol.CURSE,
		"art": "res://scenes/rooms/athenaeum.tscn",
	},

	# The boon rooms — one per trait, so every shape of character has a door
	# worth hoping for behind.
	{
		"id": &"sparring_pit", "name": "The Sparring Pit", "size": Vector2i(2, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _S), Vector3i(1, 0, _E)],
		"symbol": RoomSymbol.BOON, "boon": Traits.SPEED,
		"art": "res://scenes/rooms/sparring_pit.tscn",
	},
	{
		"id": &"smokehouse", "name": "The Smokehouse", "size": Vector2i(2, 1),
		"doors": [Vector3i(0, 0, _W), Vector3i(1, 0, _N)],
		"symbol": RoomSymbol.BOON, "boon": Traits.MIGHT,
		"art": "res://scenes/rooms/smokehouse.tscn",
	},
	{
		"id": &"map_room", "name": "The Map Room", "size": Vector2i(1, 1),
		"doors": [Vector3i(0, 0, _S), Vector3i(0, 0, _E)],
		"symbol": RoomSymbol.BOON, "boon": Traits.WITS,
		"art": "res://scenes/rooms/map_room.tscn",
	},
	{
		"id": &"reliquary", "name": "The Reliquary", "size": Vector2i(1, 2),
		"doors": [Vector3i(0, 0, _N), Vector3i(0, 1, _W)],
		"symbol": RoomSymbol.BOON, "boon": Traits.NERVE,
		"art": "res://scenes/rooms/reliquary.tscn",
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


## Translated on the way out — the English name is the key. A room's name is
## almost always embedded in a log sentence or a draft caption.
static func display_name(room_id: StringName) -> String:
	var def := get_def(room_id)
	if def == null:
		return "—"
	return String(TranslationServer.translate(StringName(def.display_name)))


## What is printed in this room's corner, from [RoomSymbol]. The one question the
## discovery draw asks, and answerable on any peer — a symbol is content.
static func symbol_of(room_id: StringName) -> StringName:
	var def := get_def(room_id)
	return def.symbol if def != null else RoomSymbol.NONE


## Every draftable room carrying [param symbol]. Authoring and the harness only —
## the game never asks this, it asks one room at a time.
static func rooms_with(symbol: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for def in draftable():
		if def.symbol == symbol:
			out.append(def.id)
	return out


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

	# A symbol nothing carries is a whole card deck that never gets drawn from, and
	# it would look exactly like a deck that was simply unlucky. The entrance is
	# excluded on purpose: it is placed, never discovered.
	for symbol in RoomSymbol.ALL:
		if rooms_with(symbol).is_empty():
			errors.append("no draftable room carries the %s symbol" % symbol)
	if rooms_with(RoomSymbol.NONE).is_empty():
		# Without a quiet room every discovery halts the turn, and a turn is never
		# more than one door long — see docs/events.md §3.
		errors.append("every draftable room carries a symbol; leave some rooms quiet")
	return errors
