## Where a piece can actually stand and walk inside one authored room.
##
## [b]This is presentation, not simulation.[/b] The rules move a piece from room
## to room and never care where inside one it is — see [PawnRoster]. This is the
## other half of the sentence [BoardView] has always been finishing on its own:
## the piece has to get there, and it should not walk through the wellhead on the
## way.
##
## Built in the room's OWN unrotated space — the same space [RoomDef] doors and
## the art scene are authored in — so one field serves every placement of that
## room at every rotation. [BoardView] converts through
## [method BoardConfig.room_transform], which is the only place that maths is
## written down.
##
## [b]Obstacles are MEASURED, never declared.[/b] A blocker is a mesh the art
## scene actually draws, standing in the band a person occupies. Nothing has to be
## tagged, so the field can never drift from the dressing the way a hand-written
## list would — the same argument [code]--art[/code] already makes for measuring
## the tile rather than trusting it.
##
## The field is of piece CENTRES: walls and props are inflated by
## [constant BoardConfig.PIECE_RADIUS] on the way in, so a point path through it is
## already a body path and nothing downstream has to think about width.
class_name RoomNav
extends RefCounted

## Sample spacing, in metres. A 3x2 room is 48x32 samples — the whole deck is a
## few tens of thousands, built once per room id per process.
const SAMPLE := 0.25

## The band of heights a standing piece occupies, and therefore the only heights
## at which a mesh is in its way.
##
## Below [constant KNEE] is floor dressing — rugs, grates, spilled planks, the
## mushrooms in the well room — and a piece walks over it. Above
## [constant HEAD] is ceiling dressing — chandeliers, arches, hanging banners —
## and it walks under it. Only what is between the two is an obstacle.
const KNEE := 0.30
const HEAD := 1.55

## Distance under which a query point is treated as already at its destination.
const NEAR := 0.05

## The room this field was built for, and its unrotated footprint in metres.
var def_id: StringName = &""
var span: Vector2 = Vector2.ZERO

var _width: int = 0
var _height: int = 0
var _free: PackedByteArray = PackedByteArray()

## Every prop that took floor away, as [code]{name, rect}[/code] — the rect already
## grown by a piece's radius. Kept so the harness can name the thing to move: "the
## east door is blocked" says the room is wrong, "BrazierEast is in it" says what
## to do about it.
var _blockers: Array[Dictionary] = []

## One field per room id, built the first time somebody asks. Rooms are content
## and never change during a match, so this is a load-time cost paid once.
static var _cache: Dictionary[StringName, RoomNav] = {}


## The field for [param def], building it if this is the first ask.
##
## Instantiating the art to measure it is why this lives here and not in
## [BoardConfig]: the board layer must stay loadable with no meshes in the
## process, and this deliberately is not. Only [BoardView] and the harness call
## it.
static func of(def: RoomDef) -> RoomNav:
	if def == null:
		return null
	if _cache.has(def.id):
		return _cache[def.id]
	var nav := RoomNav.new()
	nav._build(def)
	_cache[def.id] = nav
	return nav


## Drops the cache. Authoring tools and the harness only — a match never needs it.
static func forget() -> void:
	_cache.clear()


#region Building

func _build(def: RoomDef) -> void:
	def_id = def.id
	span = Vector2(def.size.x, def.size.y) * BoardConfig.CELL_SIZE
	_width = int(ceil(span.x / SAMPLE))
	_height = int(ceil(span.y / SAMPLE))
	_free.resize(_width * _height)
	_free.fill(0)

	_carve_interior(def)
	for socket in def.doors:
		_carve_doorway(Vector2i(socket.x, socket.y), int(socket.z))
	_blockers = _measure(def)
	for blocker in _blockers:
		_block(blocker["rect"])


## Everything the walls' inner faces leave, pulled in by a piece's radius. A
## footprint is a rectangle by construction — [RoomDef] has a [code]size[/code]
## and nothing else — so the whole interior is one rectangle too.
func _carve_interior(_def: RoomDef) -> void:
	var margin := BoardConfig.TILE_INSET + BoardConfig.WALL_THICKNESS \
		+ BoardConfig.PIECE_RADIUS
	_carve(Rect2(Vector2.ONE * margin, span - Vector2.ONE * margin * 2.0))


## The slot through one wall a door leaves, from the interior out to the tile
## edge — which is exactly where [method DungeonDoor.world_position] puts the
## point a piece walks to.
##
## Carved for EVERY socket, open or not: which of them a placement leaves usable
## is decided per placement, and a field is per room id. A sealed one costs
## nothing — it is a dead-end alcove less than half a metre deep, and no shortest
## path ever detours into one.
func _carve_doorway(cell: Vector2i, dir: int) -> void:
	var half := BoardConfig.CELL_SIZE * BoardConfig.DOOR_WIDTH_RATIO * 0.5 \
		- BoardConfig.PIECE_RADIUS
	if half <= 0.0:
		return
	var centre := Vector2(cell.x + 0.5, cell.y + 0.5) * BoardConfig.CELL_SIZE
	# Deep enough to meet the interior region carved above, or the doorway would be
	# an island the piece could never reach.
	var depth := BoardConfig.TILE_INSET + BoardConfig.WALL_THICKNESS \
		+ BoardConfig.PIECE_RADIUS + SAMPLE
	var outward := BoardConfig.step(dir)
	var edge := centre + Vector2(outward.x, outward.y) * BoardConfig.CELL_SIZE * 0.5

	var along := Vector2(absi(outward.y), absi(outward.x)) * half
	var into := Vector2(outward.x, outward.y) * depth
	_carve(_rect_between(edge - along, edge - into + along))


## Every mesh the art draws that a standing piece would walk into, as a rectangle
## on the floor grown by the piece's radius.
##
## The AABB is a deliberate over-estimate: a bench turned 30 degrees blocks the
## box it turns inside. A piece brushing past thin air is invisible; a piece
## clipping through a bench is the whole reason this file exists.
static func _measure(def: RoomDef) -> Array[Dictionary]:
	var boxes: Array[Dictionary] = []
	if def.art_path.is_empty():
		return boxes
	var packed := ResourceLoader.load(def.art_path) as PackedScene
	if packed == null:
		return boxes
	var art := packed.instantiate()
	if art is Node3D:
		# Started from the children rather than the root, so a prop is named after
		# the node an author would grab — the root is the whole room and naming it
		# says nothing about what to move.
		for prop in art.get_children():
			_gather(prop, (art as Node3D).transform, "", boxes)
	art.free()
	return boxes


## [param dressing] is the name of the top-level prop this mesh belongs to, not the
## mesh's own — a Synty prefab is a handful of meshes under one node, and the thing
## an author moves is the node they dragged in.
static func _gather(node: Node, parent: Transform3D, dressing: String,
		out: Array[Dictionary]) -> void:
	var xform := parent
	if node is Node3D:
		xform = parent * (node as Node3D).transform
	var named := dressing if not dressing.is_empty() else String(node.name)
	var mesh_node := node as MeshInstance3D
	if mesh_node != null and mesh_node.mesh != null and mesh_node.visible:
		var box := xform * mesh_node.mesh.get_aabb()
		if box.end.y > KNEE and box.position.y < HEAD:
			var grow := BoardConfig.PIECE_RADIUS
			out.append({
				"name": named,
				"rect": Rect2(
					box.position.x - grow, box.position.z - grow,
					box.size.x + grow * 2.0, box.size.z + grow * 2.0),
			})
	for child in node.get_children():
		_gather(child, xform, named, out)


## Every piece of dressing that took floor away, largest first, as
## [code]"Name x0.00..0.00 z0.00..0.00"[/code]. The rects are already grown by a
## piece's radius, so they read as "what this prop costs" rather than "how big it
## is" — which is the number an author is actually trading against.
func dressing_report() -> PackedStringArray:
	var merged: Dictionary[String, Rect2] = {}
	for blocker in _blockers:
		var named: String = blocker["name"]
		var rect: Rect2 = blocker["rect"]
		merged[named] = rect if not merged.has(named) else merged[named].merge(rect)
	var names := merged.keys()
	names.sort_custom(func(a, b): return merged[a].get_area() > merged[b].get_area())
	var out := PackedStringArray()
	for named in names:
		var rect: Rect2 = merged[named]
		out.append("%-16s x %5.2f..%5.2f  z %5.2f..%5.2f" % [
			named, rect.position.x, rect.end.x, rect.position.y, rect.end.y])
	return out


## Which pieces of dressing reach [param point]. The harness's other half: a
## failure names the prop to move rather than the coordinate it went wrong at.
func culprits(point: Vector2) -> PackedStringArray:
	var names := PackedStringArray()
	for blocker in _blockers:
		if (blocker["rect"] as Rect2).has_point(point) and not names.has(blocker["name"]):
			names.append(blocker["name"])
	return names


## The same, for anything reaching within [param radius] of [param point] — what a
## corked doorway wants asked, since the prop in the way is beside the mouth
## rather than exactly on it.
func culprits_near(point: Vector2, radius: float) -> PackedStringArray:
	var names := PackedStringArray()
	for blocker in _blockers:
		var rect: Rect2 = (blocker["rect"] as Rect2).grow(radius)
		if rect.has_point(point) and not names.has(blocker["name"]):
			names.append(blocker["name"])
	return names


static func _rect_between(a: Vector2, b: Vector2) -> Rect2:
	return Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (b - a).abs())


func _carve(rect: Rect2) -> void:
	_paint(rect, 1)


func _block(rect: Rect2) -> void:
	_paint(rect, 0)


func _paint(rect: Rect2, value: int) -> void:
	var x0 := maxi(int(floor(rect.position.x / SAMPLE)), 0)
	var y0 := maxi(int(floor(rect.position.y / SAMPLE)), 0)
	var x1 := mini(int(ceil(rect.end.x / SAMPLE)), _width - 1)
	var y1 := mini(int(ceil(rect.end.y / SAMPLE)), _height - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			# Sample CENTRES, so a rectangle covers what it actually covers rather
			# than every cell it clips a corner of.
			var point := Vector2(x + 0.5, y + 0.5) * SAMPLE
			if rect.has_point(point):
				_free[y * _width + x] = value

#endregion


#region Asking

## Whether a piece standing here would be clear of the walls and the dressing.
func walkable(point: Vector2) -> bool:
	return _is_free(_index_of(point))


## Whether a piece could walk straight from [param from] to [param to] — which is
## what turns a staircase of grid steps back into a line somebody would take.
func clear_line(from: Vector2, to: Vector2) -> bool:
	var step := to - from
	var length := step.length()
	if length < NEAR:
		return walkable(from)
	var steps := int(ceil(length / (SAMPLE * 0.5)))
	for i in range(steps + 1):
		if not walkable(from + step * (float(i) / float(steps))):
			return false
	return true


## The way from [param from] to [param to] as points to walk, [param to] last and
## [param from] NOT included.
##
## Empty only when there is genuinely nowhere to go. A start or end standing in
## something — a piece already inside a prop, a door the dressing has blocked — is
## snapped to the nearest place it could be instead of refusing, because a piece
## that will not move is a worse bug than a piece that steps out of a barrel.
func path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if from.distance_to(to) < NEAR:
		return out
	if clear_line(from, to):
		out.append(to)
		return out

	var start := _nearest_free(from)
	var goal := _nearest_free(to)
	if start < 0 or goal < 0:
		out.append(to)
		return out

	var grid := _search(start, goal)
	if grid.is_empty():
		out.append(to)
		return out

	var points := PackedVector2Array()
	for index in grid:
		points.append(_point_of(index))
	points.append(to)
	return _straighten(from, points)


## Where [param count] pieces sharing this room stand.
##
## The ring in [method BoardConfig.pawn_stand] is still the arrangement — this
## only moves a piece that the ring would have stood inside something. A prop in
## the middle of a room is allowed, and this is the rule that makes it allowed:
## the pieces gather round it instead of in it.
func stand_point(rect: Rect2i, index: int, count: int, taken: PackedVector2Array) -> Vector2:
	var world := BoardConfig.pawn_stand(rect, index, count)
	var wanted := _to_local(rect, world)
	if _is_free(_index_of(wanted)) and _apart_from(wanted, taken):
		return wanted

	var centre := span * 0.5
	var radial := wanted - centre
	if radial.length() < NEAR:
		radial = Vector2(0.0, -1.0)
	var angle := radial.angle()
	var ring := radial.length()
	# Round the ring first, THEN off it. A crowded ring wants somebody to shuffle
	# along it, not to step out of the circle — the circle is the arrangement, and
	# leaving it is what a piece does only when the dressing gives it no choice.
	for scale: float in [1.0, 1.3, 0.7, 1.6, 0.4, 1.9]:
		for turn: float in [0.0, 0.35, -0.35, 0.7, -0.7, 1.4, -1.4]:
			var probe := centre + Vector2.from_angle(angle + turn) * (ring * scale)
			if _is_free(_index_of(probe)) and _apart_from(probe, taken):
				return probe

	# The ring is an arrangement, not a search. A small room crowded by its own
	# dressing has room for six — just not on a circle — so once the circle is out
	# of ideas, take the free sample NEAREST to where the ring wanted this piece
	# and far enough from everybody already down. The ring still decides the shape
	# wherever it can; this only decides where it cannot.
	var best := -1
	var best_score := INF
	for sample in _free.size():
		if _free[sample] != 1:
			continue
		var loose := _point_of(sample)
		if not _apart_from(loose, taken):
			continue
		var score := loose.distance_squared_to(wanted)
		if score < best_score:
			best_score = score
			best = sample
	if best >= 0:
		return _point_of(best)

	# Genuinely nowhere left. Standing on somebody is still better than standing in
	# a wall — the harness is what says a room got here, and a room should not.
	var fallback := _nearest_free(wanted)
	return _point_of(fallback) if fallback >= 0 else wanted


## The whole ring at once, so each piece is placed knowing where the others went.
func stand_points(rect: Rect2i, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in count:
		out.append(stand_point(rect, i, count, out))
	return out


## Every sample a piece standing at [param point] could get to. The harness's
## question: a room whose doors are not all in one of these is a room the
## dressing has cut in two, and half of it can never be walked to.
func region(point: Vector2) -> Dictionary[int, bool]:
	var seen: Dictionary[int, bool] = {}
	var start := _nearest_free(point)
	if start < 0:
		return seen
	seen[start] = true
	var queue := PackedInt32Array([start])
	while not queue.is_empty():
		var at := queue[queue.size() - 1]
		queue.remove_at(queue.size() - 1)
		for next in _neighbours(at):
			if not seen.has(next):
				seen[next] = true
				queue.append(next)
	return seen


## Whether [param point] can be reached from [param from_region] — a region
## already flooded, so a room's doors are flooded once and asked many times.
func within(from_region: Dictionary[int, bool], point: Vector2) -> bool:
	return from_region.has(_nearest_free(point))


## How far [param point] is from the nearest place a piece could stand. Zero when
## it is already clear; anything else is how badly the dressing is in the way.
func intrusion(point: Vector2) -> float:
	if _is_free(_index_of(point)):
		return 0.0
	var nearest := _nearest_free(point)
	return INF if nearest < 0 else _point_of(nearest).distance_to(point)


## How much of the tile a piece can stand on, as a fraction. Authoring feedback —
## a room under a third walkable is dressed like a storeroom, not a room.
func walkable_ratio() -> float:
	var free := 0
	for i in _free.size():
		free += _free[i]
	return float(free) / float(maxi(_free.size(), 1))


## The field as characters, one per [param metres] square, north at the top and
## west on the left — the same way up as the room is authored.
##
## Authoring output, and the reason `--nav` is usable rather than merely correct.
## "The east door is blocked 0.64m deep" says a room is wrong; only a picture says
## WHICH prop to move, and a screenshot of a room with nobody in it cannot show
## the shape of the space at all.
func ascii(marks: Dictionary[Vector2, String] = {}, metres: float = 0.5) -> PackedStringArray:
	var step := maxi(int(round(metres / SAMPLE)), 1)
	var out := PackedStringArray()
	for y in range(0, _height, step):
		var line := ""
		for x in range(0, _width, step):
			line += "." if _free[y * _width + x] == 1 else "#"
		out.append(line)
	for point: Vector2 in marks:
		# Clamped rather than dropped: a door's mouth sits exactly on the tile edge,
		# so the east and south ones round up to one past the last column and would
		# silently never be drawn — the half of the map you most want to see.
		var x := clampi(int(point.x / SAMPLE) / step, 0, maxi(_width / step - 1, 0))
		var y := clampi(int(point.y / SAMPLE) / step, 0, maxi(out.size() - 1, 0))
		if out.is_empty() or x >= out[y].length():
			continue
		var line: String = out[y]
		out[y] = line.substr(0, x) + marks[point] + line.substr(x + 1)
	return out


func free_samples() -> int:
	var free := 0
	for i in _free.size():
		free += _free[i]
	return free


## Where a piece stands to use one of this room's doors, in the room's own space.
## The point itself is on the tile edge; getting to it is [method path]'s job.
func door_point(cell: Vector2i, dir: int) -> Vector2:
	var centre := Vector2(cell.x + 0.5, cell.y + 0.5) * BoardConfig.CELL_SIZE
	var outward := BoardConfig.step(dir)
	return centre + Vector2(outward.x, outward.y) * BoardConfig.CELL_SIZE * 0.5

#endregion


#region Space

## A board-space point in this room's own unrotated space. [param rect] is the
## placement's board footprint, which is all [BoardView] has to hand.
##
## Goes through [method BoardConfig.room_transform] rather than re-deriving the
## turn — the same transform the art itself is moved by, inverted.
static func to_local_of(size: Vector2i, origin: Vector2i, rotation: int,
		world: Vector3) -> Vector2:
	var local := BoardConfig.room_transform(size, origin, rotation).affine_inverse() * world
	return Vector2(local.x, local.z)


static func to_world_of(size: Vector2i, origin: Vector2i, rotation: int,
		local: Vector2, y: float = 0.0) -> Vector3:
	return BoardConfig.room_transform(size, origin, rotation) * Vector3(local.x, y, local.y)


## The unrotated-space version of a board-space point when the caller has only the
## footprint — which is the case for [method BoardConfig.pawn_stand], whose ring is
## computed in board space and is rotation-agnostic anyway.
func _to_local(rect: Rect2i, world: Vector3) -> Vector2:
	var corner := BoardConfig.cell_corner(rect.position)
	var offset := Vector2(world.x - corner.x, world.z - corner.z)
	# The ring is symmetric about the room's centre, so an unrotated field can read
	# it off the placed rectangle directly as long as the axes are swapped when the
	# placement turned them.
	if rect.size.x == int(round(span.x / BoardConfig.CELL_SIZE)):
		return offset
	return Vector2(offset.y, offset.x)

#endregion


#region The search

## The sample a point falls in, or -1 outside the tile.
##
## The far edges are INCLUDED. A door's mouth sits exactly on the tile boundary,
## so a half-open interval would put every east and south door outside its own
## room's field and report it blocked — while the west and north ones, at
## coordinate zero, came out fine. Two of the four directions behaving differently
## is never the room's fault.
func _index_of(point: Vector2) -> int:
	var x := int(floor(point.x / SAMPLE))
	var y := int(floor(point.y / SAMPLE))
	if x == _width and point.x <= span.x + NEAR:
		x = _width - 1
	if y == _height and point.y <= span.y + NEAR:
		y = _height - 1
	if x < 0 or y < 0 or x >= _width or y >= _height:
		return -1
	return y * _width + x


func _point_of(index: int) -> Vector2:
	return Vector2(index % _width + 0.5, index / _width + 0.5) * SAMPLE


func _is_free(index: int) -> bool:
	return index >= 0 and _free[index] == 1


## The closest sample a piece could actually be, for a query that landed in a
## wall or a prop. Spirals outward by rings so the answer is the nearest one and
## not merely a near one.
func _nearest_free(point: Vector2) -> int:
	var index := _index_of(point)
	if _is_free(index):
		return index
	var cx := clampi(int(floor(point.x / SAMPLE)), 0, _width - 1)
	var cy := clampi(int(floor(point.y / SAMPLE)), 0, _height - 1)
	var reach := maxi(_width, _height)
	for radius in range(1, reach + 1):
		var best := -1
		var best_distance := INF
		for y in range(cy - radius, cy + radius + 1):
			for x in range(cx - radius, cx + radius + 1):
				# The ring only, not the filled square: the inside was searched last
				# time round.
				if absi(x - cx) != radius and absi(y - cy) != radius:
					continue
				if x < 0 or y < 0 or x >= _width or y >= _height:
					continue
				var candidate := y * _width + x
				if _free[candidate] != 1:
					continue
				var distance := _point_of(candidate).distance_squared_to(point)
				if distance < best_distance:
					best_distance = distance
					best = candidate
		if best >= 0:
			return best
	return -1


## Eight-connected, and a diagonal needs BOTH of its orthogonal neighbours — or a
## piece slips through the corner where two props touch.
func _neighbours(index: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := index % _width
	var y := index / _width
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var nx: int = x + dx
			var ny: int = y + dy
			if nx < 0 or ny < 0 or nx >= _width or ny >= _height:
				continue
			if _free[ny * _width + nx] != 1:
				continue
			if dx != 0 and dy != 0:
				if _free[y * _width + nx] != 1 or _free[ny * _width + x] != 1:
					continue
			out.append(ny * _width + nx)
	return out


## Plain A* over the samples. A room is a few thousand of them, so this is a
## rounding error next to instantiating the art it was measured from.
func _search(start: int, goal: int) -> PackedInt32Array:
	if start == goal:
		return PackedInt32Array()
	var came: Dictionary[int, int] = {}
	var cost: Dictionary[int, float] = {start: 0.0}
	var open: Array[Vector2] = [Vector2(_heuristic(start, goal), float(start))]
	while not open.is_empty():
		open.sort()
		var current := int(open.pop_front().y)
		if current == goal:
			return _unwind(came, start, goal)
		for next in _neighbours(current):
			var step := _point_of(current).distance_to(_point_of(next))
			var so_far: float = cost[current] + step
			if cost.has(next) and cost[next] <= so_far:
				continue
			cost[next] = so_far
			came[next] = current
			open.append(Vector2(so_far + _heuristic(next, goal), float(next)))
	return PackedInt32Array()


func _heuristic(from: int, to: int) -> float:
	return _point_of(from).distance_to(_point_of(to))


func _unwind(came: Dictionary[int, int], start: int, goal: int) -> PackedInt32Array:
	var reversed := PackedInt32Array([goal])
	var at := goal
	while at != start:
		at = came[at]
		reversed.append(at)
	var out := PackedInt32Array()
	for i in range(reversed.size() - 1, -1, -1):
		out.append(reversed[i])
	return out


## Turns the grid's staircase back into the handful of corners somebody would
## actually turn: keep a waypoint only when the piece cannot see past it.
func _straighten(from: Vector2, points: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var anchor := from
	var i := 0
	while i < points.size():
		var furthest := i
		for j in range(points.size() - 1, i - 1, -1):
			if clear_line(anchor, points[j]):
				furthest = j
				break
		out.append(points[furthest])
		anchor = points[furthest]
		i = furthest + 1
	return out

#endregion


#region Authoring

## [constant NEAR] of slack, and it is load-bearing rather than defensive:
## [method BoardConfig.pawn_ring] sizes a crowded ring to deliver EXACTLY
## [constant BoardConfig.PAWN_APART], so an exact comparison rejects the ideal
## arrangement on the last bit of the mantissa and scatters the whole table.
func _apart_from(point: Vector2, taken: PackedVector2Array) -> bool:
	for other in taken:
		if point.distance_to(other) < BoardConfig.PAWN_APART - NEAR:
			return false
	return true

#endregion
