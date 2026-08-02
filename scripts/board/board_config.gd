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


static func direction_name(direction: int) -> String:
	return ["east", "south", "west", "north"][posmod(direction, ROTATIONS)]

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


## Turns a grid step into its world direction on the floor plane.
static func step_to_world(direction: int) -> Vector3:
	var grid_step := step(direction)
	return Vector3(grid_step.x, 0.0, grid_step.y)

#endregion
