## Shared, immutable constants for the board layer, plus the grid<->world and
## rotation maths every other script must go through.
##
## Plain [RefCounted] used as a namespace ([code]BoardConfig.CELL_SIZE[/code]),
## exactly like [NetConfig]. Not an autoload, so board code can be used from
## anywhere with no initialization-order concerns.
##
## [b]Axes.[/b] The board is a grid of cells laid flat on the world XZ plane:
## [codeblock]
##     grid +X  ->  world +X    (columns)
##     grid +Y  ->  world +Z    (rows)
## [/codeblock]
## A cell is therefore always a [Vector2i] and never a [Vector3]. Cell (0,0)
## owns the world square from (0,0) to (CELL_SIZE, CELL_SIZE), and every floor
## surface sits at [code]y == 0[/code]. The grid is UNBOUNDED and coordinates
## may go negative: the dungeon grows outwards from the entrance as it is
## explored.
class_name BoardConfig
extends RefCounted

## World size of one grid cell, in metres.
const CELL_SIZE := 4.0

## Direction indices. Named from the grid's point of view, reading +Y as "south"
## the way a map does. Rooms connect through edges, never corners, so there are
## exactly four and a diagonal is not a move.
##
## The order is clockwise, which is what makes [method rotate_direction] a plain
## addition.
const DIR_EAST := 0   ## +X
const DIR_SOUTH := 1  ## +Y
const DIR_WEST := 2   ## -X
const DIR_NORTH := 3  ## -Y

## Indexed by the DIR_* constants above.
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
]

## Quarter turns a drafted room may be placed at.
const ROTATIONS := 4

## Where the entrance room is pinned. Fixed, so every match starts on the exact
## same tile at the exact same spot — the one part of the board that is never
## drafted.
const ENTRANCE_ORIGIN := Vector2i(0, 0)
const ENTRANCE_ROTATION := 0


#region Presentation
# Purely visual. Nothing in the simulation may read these.

const FLOOR_THICKNESS := 0.25
const WALL_HEIGHT := 0.9
const WALL_THICKNESS := 0.18

## Each room is drawn slightly smaller than its true footprint so neighbouring
## rooms read as separate tiles laid out on a table instead of one welded mesh.
## The visible gap between two touching rooms is twice this.
const TILE_INSET := 0.22

const DOOR_WIDTH_RATIO := 0.55
const DOOR_THICKNESS := 0.07

## Radius of the circle pieces sharing a tile stand on, as a fraction of the
## room's shorter side.
const PAWN_RING_RATIO := 0.26

## How much floor a standing piece needs to itself, in metres. A shade wider than
## the placeholder capsule, because the authored models are people with shoulders
## and the point of the margin is that a piece looks like it CLEARED the barrel.
##
## Everything in [RoomNav] is a field of piece centres, which is what this buys:
## walls and props are grown by this on the way in, so a path through the field is
## already a path a body fits down.
const PIECE_RADIUS := 0.42

## How far apart two pieces sharing a tile must end up, in metres — a base's width,
## so the discs touch and never overlap. Overlapping bases are the one crowding
## artefact a player reads as a bug rather than as a crowd.
const PAWN_APART := 1.05

## How far in from a room's far corner dropped items are piled, as a fraction of
## a cell.
const DROPPED_CORNER_RATIO := 0.42

#endregion


#region Rotation
# A room is authored once, unrotated, and may be placed at any of four quarter
# turns. These are the only place that transform is written down.

## Footprint after rotating: odd quarter turns swap the axes.
static func rotate_size(size: Vector2i, rotation: int) -> Vector2i:
	return size if posmod(rotation, 2) == 0 else Vector2i(size.y, size.x)


## Maps a cell of an unrotated [param size] footprint to its cell in the rotated
## footprint. Clockwise, matching [method rotate_direction].
static func rotate_cell(cell: Vector2i, size: Vector2i, rotation: int) -> Vector2i:
	match posmod(rotation, ROTATIONS):
		1:
			return Vector2i(size.y - 1 - cell.y, cell.x)
		2:
			return Vector2i(size.x - 1 - cell.x, size.y - 1 - cell.y)
		3:
			return Vector2i(cell.y, size.x - 1 - cell.x)
	return cell


## DIR_* constants are ordered clockwise, so rotating is addition.
static func rotate_direction(direction: int, rotation: int) -> int:
	return posmod(direction + rotation, ROTATIONS)


static func opposite_direction(direction: int) -> int:
	return posmod(direction + 2, ROTATIONS)


static func step(direction: int) -> Vector2i:
	return DIRECTIONS[posmod(direction, ROTATIONS)]


## Translated on the way out: a direction only ever reaches a player inside a
## door description, embedded in a formatted sentence.
static func direction_name(direction: int) -> String:
	var name: String = ["east", "south", "west", "north"][posmod(direction, ROTATIONS)]
	return String(TranslationServer.translate(StringName(name)))

#endregion


#region Grid <-> world

## Centre of a cell, on the floor plane.
static func cell_center(cell: Vector2i, y: float = 0.0) -> Vector3:
	var half := CELL_SIZE * 0.5
	return Vector3(cell.x * CELL_SIZE + half, y, cell.y * CELL_SIZE + half)


## Minimum (−X, −Z) corner of a cell.
static func cell_corner(cell: Vector2i, y: float = 0.0) -> Vector3:
	return Vector3(cell.x * CELL_SIZE, y, cell.y * CELL_SIZE)


## The cell a world point falls in.
static func world_to_cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL_SIZE), floori(point.z / CELL_SIZE))


## Distance along a ray to the floor plane, or -1.0 if it never gets there —
## parallel to the floor, or pointing away from it.
##
## Every floor surface is at [code]y == 0[/code], so this is the whole of the
## maths behind clicking on the board: no collision shapes, no physics bodies,
## and nothing for a room's art to accidentally block. Feed the point it gives
## you to [method world_to_cell] and ask [BoardGrid] what is there.
static func ray_floor_distance(from: Vector3, direction: Vector3) -> float:
	if is_zero_approx(direction.y):
		return -1.0
	var distance := -from.y / direction.y
	return distance if distance >= 0.0 else -1.0


## Centre of a whole rectangle of cells, on the floor plane.
static func rect_center(rect: Rect2i, y: float = 0.0) -> Vector3:
	return Vector3(
		(rect.position.x + rect.size.x * 0.5) * CELL_SIZE,
		y,
		(rect.position.y + rect.size.y * 0.5) * CELL_SIZE
	)


## World extents of a rectangle of cells. Y is left at 0 — a board has no height.
static func rect_extents(rect: Rect2i) -> Vector3:
	return Vector3(rect.size.x * CELL_SIZE, 0.0, rect.size.y * CELL_SIZE)


## Where a piece stands inside a room.
##
## A [Pawn] is in a ROOM, not on a cell, so several of them routinely share one
## tile. They are spread around its centre on a small circle, indexed by a stable
## order, so nobody is drawn inside anybody else. Purely presentational — the
## simulation only ever knows which room a piece is in.
static func pawn_stand(rect: Rect2i, index: int, count: int, y: float = 0.0) -> Vector3:
	var center := rect_center(rect, y)
	if count <= 1:
		return center
	var angle := TAU * float(index) / float(count)
	return center + Vector3(cos(angle), 0.0, sin(angle)) * pawn_ring(rect, count)


## Radius of the circle [method pawn_stand] arranges a crowd on.
##
## [b]The ring answers to the crowd, not only to the tile.[/b] A fraction of the
## room is the look wanted — pieces gathered near the middle of a hall rather than
## backed against its walls — but a fixed fraction seats a fixed number, and six
## pieces on a one-cell room's ring stood inside each other. Neighbours on a ring
## of N are [code]2 * r * sin(PI / N)[/code] apart, so the second term is that
## solved for the radius at which their bases stop overlapping.
##
## Clamped to what the room actually has, so the answer to "six will not fit" is
## never "then stand in the wall" — [RoomNav] takes it from there and moves the
## ones the dressing is under.
static func pawn_ring(rect: Rect2i, count: int) -> float:
	if count <= 1:
		return 0.0
	# Sized off the SHORTER side, so a long corridor spreads its pieces no wider
	# than it is deep and none of them end up standing in a wall.
	var short := float(mini(rect.size.x, rect.size.y)) * CELL_SIZE
	var wanted := short * PAWN_RING_RATIO
	var needed := PAWN_APART / (2.0 * sin(PI / float(count)))
	var room_for := short * 0.5 - (TILE_INSET + WALL_THICKNESS + PIECE_RADIUS)
	return minf(maxf(wanted, needed), maxf(room_for, 0.0))


## Where things left on a room's floor are piled.
##
## Off to one corner rather than the middle, because the middle is where the
## pieces stand — a pile under somebody's feet reads as part of them.
static func dropped_spot(rect: Rect2i, y: float = 0.0) -> Vector3:
	var inset := CELL_SIZE * DROPPED_CORNER_RATIO
	var corner := cell_corner(rect.position + rect.size, y)
	return corner - Vector3(inset, 0.0, inset)


## Turns a grid step into its world direction on the floor plane.
static func step_to_world(direction: int) -> Vector3:
	var grid_step := step(direction)
	return Vector3(grid_step.x, 0.0, grid_step.y)


## Where a room's own authored space lands on the board once placed.
##
## Room art is built unrotated with its footprint starting at the grid origin —
## the same space [RoomDef] doors are written in. This is the transform that puts
## it where [param origin] and [param rotation] say, and it is the ONLY place
## that maths is written down. [param size] is the room's UNROTATED footprint.
##
## Composes with the cell maths above rather than duplicating it: for every cell,
## [code]room_transform(...) * cell_center(cell)[/code] equals
## [code]cell_center(origin + rotate_cell(cell, size, rotation))[/code], which is
## what the `--board` harness asserts.
static func room_transform(size: Vector2i, origin: Vector2i, rotation: int) -> Transform3D:
	var turns := posmod(rotation, ROTATIONS)
	# Quarter turns are clockwise on the grid, which is negative about world +Y.
	var basis := Basis(Vector3.UP, -TAU * 0.25 * turns)
	var span_x := size.x * CELL_SIZE
	var span_z := size.y * CELL_SIZE
	# Turning about the origin sweeps the footprint out of the +X/+Z quadrant.
	# This brings its minimum corner back to (0,0) before the placement offset.
	var correction := Vector3.ZERO
	match turns:
		1: correction = Vector3(span_z, 0.0, 0.0)
		2: correction = Vector3(span_x, 0.0, span_z)
		3: correction = Vector3(0.0, 0.0, span_x)
	return Transform3D(basis, correction + cell_corner(origin))

#endregion
