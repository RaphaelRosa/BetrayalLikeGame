## A hand-made room: the authored template a placed [DungeonRoom] is stamped from.
##
## Everything here is written in the room's OWN unrotated space. The footprint
## starts at (0,0); a door socket is a cell of that footprint plus the direction
## it faces, which must point off the edge of the footprint. Placing the room on
## the board rotates both (see [BoardConfig]) and offsets them by the origin.
##
## Rooms are content, not state. The set of them lives in [RoomCatalog] and is
## byte-identical on every peer — the wire only ever ships a room [member id].
class_name RoomDef
extends RefCounted

## Wall features are decorations on a wall that is NOT a door: the wall stays
## solid and impassable. They exist so a wall can mean something in the fiction
## and in the view without becoming a way through.
const FEATURE_GATE := &"gate"

var id: StringName = &""
var display_name: String = ""

## Footprint in cells, unrotated. [code]Vector2i(1, 3)[/code] is one cell wide
## and three tall.
var size: Vector2i = Vector2i.ONE

## Door sockets as [code]Vector3i(cell_x, cell_y, direction)[/code], where
## direction is a [BoardConfig] DIR_* constant. Packed rather than a struct
## because these are authored by hand in a table and compared by value a lot.
var doors: Array[Vector3i] = []

## Solid walls that carry a feature: entries of
## [code]{"cell": Vector2i, "dir": int, "feature": StringName}[/code].
var wall_features: Array[Dictionary] = []

var kind: StringName = &"chamber"

## What is printed in the corner of the tile, from [RoomSymbol]: the card the
## first explorer into this room has to draw. [constant RoomSymbol.NONE] for a
## room where nothing happens, which is what makes the others mean something.
##
## Content, exactly like the footprint — it is fixed for the whole life of a
## match and never crosses the wire. What the symbol makes you DRAW is a
## server-only deck's business; see [code]docs/events.md[/code].
var symbol: StringName = RoomSymbol.NONE

## Which trait a [constant RoomSymbol.BOON] room grants a step of. Content like
## the symbol itself, and meaningless — required empty, in fact — on any other
## kind of room. See [method validation_errors].
var boon_trait: StringName = &""

## Optional scene dressing this room: props, lights, particles, anything.
## Instantiated by [RoomView] and nothing else — the simulation never reads it,
## and a room without one is drawn as the plain shell.
##
## Deliberately a path and not a [PackedScene]: an exported scene would be a hard
## dependency, so loading the catalog would drag every mesh and material into the
## headless harness. A string stays inert until [RoomView] asks for it.
var art_path: String = ""


static func from_dict(data: Dictionary) -> RoomDef:
	var def := RoomDef.new()
	def.id = data.get("id", &"")
	def.display_name = String(data.get("name", ""))
	def.size = data.get("size", Vector2i.ONE)
	def.kind = data.get("kind", &"chamber")
	def.symbol = data.get("symbol", RoomSymbol.NONE)
	def.boon_trait = data.get("boon", &"")
	def.art_path = String(data.get("art", ""))
	for socket: Vector3i in data.get("doors", []):
		def.doors.append(socket)
	for feature: Dictionary in data.get("wall_features", []):
		def.wall_features.append(feature)
	return def


func footprint_after(rotation: int) -> Vector2i:
	return BoardConfig.rotate_size(size, rotation)


## Door sockets after [param rotation], still in the room's own space — add the
## placement origin to get board cells.
func sockets_after(rotation: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for socket in doors:
		var cell := BoardConfig.rotate_cell(Vector2i(socket.x, socket.y), size, rotation)
		out.append(Vector3i(cell.x, cell.y, BoardConfig.rotate_direction(socket.z, rotation)))
	return out


## Wall features after [param rotation], same convention as
## [method sockets_after] with the feature name carried along.
func features_after(rotation: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for feature in wall_features:
		var cell: Vector2i = BoardConfig.rotate_cell(feature["cell"], size, rotation)
		out.append({
			"cell": cell,
			"dir": BoardConfig.rotate_direction(int(feature["dir"]), rotation),
			"feature": feature["feature"],
		})
	return out


func door_count() -> int:
	return doors.size()


## Authoring mistakes this catches: a socket on a cell outside the footprint, a
## socket facing into the room's own interior rather than off its edge, and two
## sockets on the same wall. Reported by the `--board` harness, never at runtime.
func validation_errors() -> Array[String]:
	var errors: Array[String] = []
	if size.x < 1 or size.y < 1:
		errors.append("%s: footprint %s is empty" % [id, size])
	# A typo here is a room that draws nothing forever, which is indistinguishable
	# from a room deliberately authored quiet.
	if not RoomSymbol.is_known(symbol):
		errors.append("%s: unknown symbol %s" % [id, symbol])
	# A boon room that names no trait grants nothing forever; a trait named on any
	# other room is a boon somebody forgot to finish marking.
	if symbol == RoomSymbol.BOON and not Traits.is_known(boon_trait):
		errors.append("%s: a boon room must name a known trait, not %s" % [id, boon_trait])
	if symbol != RoomSymbol.BOON and boon_trait != &"":
		errors.append("%s: names boon trait %s but is not a boon room" % [id, boon_trait])
	# Checked, never loaded — a typo here would otherwise only surface as a
	# missing room the first time that room happens to be drafted.
	if not art_path.is_empty() and not ResourceLoader.exists(art_path):
		errors.append("%s: art scene %s does not exist" % [id, art_path])
	var seen := {}
	for entry: Array in _edges():
		var cell: Vector2i = entry[0]
		var direction: int = entry[1]
		var label: String = entry[2]
		if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
			errors.append("%s: %s at %s is outside the footprint" % [id, label, cell])
			continue
		var outside := cell + BoardConfig.step(direction)
		if outside.x >= 0 and outside.y >= 0 and outside.x < size.x and outside.y < size.y:
			errors.append("%s: %s at %s faces %s, which is inside the room" % [
				id, label, cell, BoardConfig.direction_name(direction)])
		var key := Vector3i(cell.x, cell.y, direction)
		if seen.has(key):
			errors.append("%s: two features share the wall %s %s" % [
				id, cell, BoardConfig.direction_name(direction)])
		seen[key] = true
	return errors


func _edges() -> Array[Array]:
	var out: Array[Array] = []
	for socket in doors:
		out.append([Vector2i(socket.x, socket.y), socket.z, "door"])
	for feature in wall_features:
		out.append([feature["cell"], int(feature["dir"]), "wall feature"])
	return out


func describe() -> String:
	return "%s (%dx%d, %d doors%s)" % [id, size.x, size.y, doors.size(),
		", %s" % symbol if symbol != RoomSymbol.NONE else ""]
