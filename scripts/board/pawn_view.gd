## The 3D half of one [Pawn]: a piece standing on a tile, and a ring under it
## while its seat is the one on the clock.
##
## Purely presentational, like [RoomView]. It reads the roster and never writes
## to it, so the simulation runs identically with this node absent — which is
## exactly how the headless harness runs.
##
## [b]A piece is a model on a base.[/b] The model is a scene, never code: an
## optional [code]art[/code] path on the character's [Catalog] entry, instantiated
## here as an [code]Art[/code] child. The base under it is built here and is always
## there, model or not, because the base is what carries the SEAT's colour — and a
## seat outlives whoever is driving it. Take the base away and a table of six
## characters is six strangers.
##
## Art is authored standing at the origin, feet on [code]y == 0[/code], facing
## [code]+Z[/code], and at the pack's own scale — the same metres the props and the
## board are in. It is rotated only about Y, and only to face where the piece is
## walking; see [method move_to].
class_name PawnView
extends Node3D

## Placeholder body, used only by characters with no model.
const HEIGHT := 1.15
const RADIUS := 0.36
const BASE_HEIGHT := 0.07
const BASE_RADIUS := 0.52
## The turn highlight is a disc, not an outline: the camera looks at a whole room
## at a time, and a ring thin enough to look tidy up close is a sub-pixel smudge
## from up there.
const HIGHLIGHT_RADIUS := 1.05
const HIGHLIGHT_HEIGHT := 0.02

## How fast a piece walks, in metres per second. Constant along the whole route
## rather than eased into each waypoint: a piece that slowed down at every
## doorway would read as hesitating at every doorway.
##
## Paired with [constant PawnAnimation.WALK_LENGTH] — one stride at this speed
## should cover about one stride's worth of ground, or the legs scrub.
const MOVE_SPEED := 4.0

## How fast a piece turns to face where it is going, in radians per second. Faster
## than the slide, so it is pointing the right way for most of the walk.
const TURN_SPEED := 9.0

## Below this, a slide is over. Also what [method _process] uses to decide whether
## the piece is walking or standing, so it has to be small enough that the last
## crawling millimetres of a lerp do not keep the walk cycle running.
const ARRIVED := 0.02

## What every monster wears. One colour for the whole dungeon rather than one per
## kind: the question a player asks across a dim board is "is that mine", not
## "which sort is that", and the model answers the second.
const FOE_COLOUR := Color(0.62, 0.16, 0.18)

## How far a piece that is down is tipped over, in radians. It is left ON its
## base and still on the tile — a stunned monster can be hit and a dead piece is
## still in the way — so it lies down rather than disappearing. This is the
## tabletop's flipped-over token, said in the only way a standing figure can.
const DOWNED_PITCH := -1.4

## Seat this piece belongs to, or -1 on a monster. Never a peer id — see [Pawn].
var slot_id: int = -1

## Monster this piece belongs to, or -1 on a seat's. Exactly one of the two is
## set; the piece itself behaves identically either way.
var foe_id: int = -1

## Where this piece still has to get to, in order. The last one is where it is
## going; the ones before it are the doorways it goes through on the way. Empty
## means it has arrived.
var _path: PackedVector3Array = PackedVector3Array()
var _highlight: MeshInstance3D = null
## What is standing on the base: the authored model, or the placeholder capsule
## when there is none. Kept apart from [member _art] because everything that turns
## a piece or tips it over wants "the figure" rather than "the model", and a piece
## with no model still has one of those.
var _figure: Node3D = null
var _art: Node3D = null
var _animator: AnimationPlayer = null
var _heading := 0.0
var _target_heading := 0.0


## Geometry is built before the node enters the tree, so nothing here depends on
## _ready() ordering — the same contract [RoomView] keeps.
static func build(pawn: Pawn) -> PawnView:
	var view := PawnView.new()
	view.slot_id = pawn.slot_id
	view.name = "Pawn%d" % pawn.slot_id
	var tint := seat_colour(pawn.slot_id)
	view._add_base(tint)
	if not view._add_art(Catalog.art_path(pawn.character_id), pawn.character_id):
		view._add_body(tint)
	view._add_highlight(tint)
	return view


## The same piece for a monster.
##
## [b]A foe is a model on a base too[/b], and it is the same class rather than a
## parallel one because everything below this line — the walk, the facing, the
## route through doorways, the built-in-code idle — is about a figure crossing a
## board and knows nothing about seats. What differs is one colour: every monster
## wears [constant FOE_COLOUR], so the board never has to be read to work out
## which pieces are yours.
##
## It gets no highlight. The highlight means "this seat is on the clock", and the
## dungeon's turn is not a seat's.
static func build_foe(foe: Foe) -> PawnView:
	var view := PawnView.new()
	view.slot_id = -1
	view.foe_id = foe.foe_id
	view.name = "Foe%d" % foe.foe_id
	view._add_base(FOE_COLOUR)
	var def := foe.def()
	if not view._add_art(def.art if def != null else "", foe.def_id):
		view._add_body(FOE_COLOUR)
	return view


## Seat colours, distinct enough to tell six pieces apart on a dim board. Keyed
## off the seat rather than the character so a piece keeps its colour when a
## human drops and an AI takes the seat over.
static func seat_colour(slot_id: int) -> Color:
	const SEAT_COLOURS: Array[Color] = [
		Color(0.90, 0.36, 0.30), Color(0.36, 0.66, 0.92), Color(0.52, 0.80, 0.42),
		Color(0.92, 0.76, 0.32), Color(0.72, 0.48, 0.90), Color(0.36, 0.84, 0.80),
	]
	return SEAT_COLOURS[posmod(slot_id, SEAT_COLOURS.size())]


## Goes straight to a new spot. For shuffling within the room a piece is already
## standing in, where there is nothing to route around, and for [param instant] —
## the first placement, and any rebuild of the view, where there is no previous
## position worth animating from.
func move_to(spot: Vector3, instant: bool = false) -> void:
	_path = PackedVector3Array([spot])
	_aim_at(spot)
	if instant:
		_path.clear()
		position = spot
		_heading = _target_heading
		_apply_heading()


## How many waypoints may be queued before the piece gives up on walking the
## backlog and catches up in one step. A seat with five actions can be four rooms
## ahead of its own piece; past this the piece is no longer showing anybody what
## happened, it is just late.
const MAX_QUEUED := 8


## Walks a route: the doorways to go through, then where to stand at the end.
##
## [b]Appended, not replaced.[/b] The route was computed from the room the piece
## is logically LEAVING, and the walk already in progress ends at that room's
## stand point — so the two join up, and following both in order is what keeps a
## piece going through doorways instead of across the wall between them.
##
## Replacing was the original behaviour and it is what put pieces through walls: a
## seat with four actions is three rooms away before its piece has finished the
## first leg, and a fresh route starting from the middle of some other room is a
## straight line drawn across whatever happens to be in between.
##
## The backlog is bounded rather than unbounded-but-correct. Past
## [constant MAX_QUEUED] the piece jumps to the end of what it owes and walks the
## new route properly from there: one visible cut, instead of a piece trailing a
## turn and a half behind the board.
func walk_along(points: PackedVector3Array) -> void:
	if points.is_empty():
		return
	if _path.is_empty():
		_path = points
		_aim_at(_path[0])
		return

	if _path.size() + points.size() > MAX_QUEUED:
		position = _path[_path.size() - 1]
		_path = points
		_aim_at(_path[0])
		return
	# Mid-leg: do NOT re-aim. The piece is already turning towards the waypoint it
	# is walking to, and the new legs are behind that one.
	_path.append_array(points)


## What the piece is facing. A walk cycle on a model gliding sideways reads as
## broken in a way a featureless capsule never did, so the piece turns into each
## leg of the route — and keeps the last heading after it arrives, because a
## piece that snaps back to north the moment it stops is just as wrong.
func _aim_at(spot: Vector3) -> void:
	var step := spot - position
	if step.length() > ARRIVED:
		_target_heading = atan2(step.x, step.z)


## Whether this seat is the one on the clock. The camera follows this piece, so
## the highlight is what says "and this one is yours to move".
func set_active(active: bool) -> void:
	if _highlight != null:
		_highlight.visible = active


## Whether this piece is down: a stunned monster, or a dead seat's piece.
##
## Faded rather than hidden, because it is still on the tile and still in the way
## — a stunned monster can be hit, and a dead piece is what the others have to
## walk round. It is the tabletop's flipped-over token, said in the only way a
## figure standing on a board can say it.
func set_downed(downed: bool) -> void:
	if _figure != null:
		_figure.rotation.x = DOWNED_PITCH if downed else 0.0


## Walks the route at a constant pace, spending whatever is left of this frame's
## travel on the next leg when it reaches a corner — so a doorway is a turn, not
## a stop, and a short leg cannot eat a whole frame.
func _process(delta: float) -> void:
	var walking := not _path.is_empty()
	var budget := delta * MOVE_SPEED
	# Bounded by the path length: without it a route of many tiny legs could spin
	# here, and a piece that has arrived must not keep consuming the budget.
	while budget > 0.0 and not _path.is_empty():
		var leg := _path[0] - position
		var distance := leg.length()
		if distance <= maxf(budget, ARRIVED):
			position = _path[0]
			budget -= distance
			_path.remove_at(0)
			if not _path.is_empty():
				_aim_at(_path[0])
		else:
			position += leg / distance * budget
			budget = 0.0

	if not is_equal_approx(_heading, _target_heading):
		_heading = rotate_toward(_heading, _target_heading, TURN_SPEED * delta)
		_apply_heading()
	_set_clip(PawnAnimation.WALK if walking else PawnAnimation.IDLE)


func _apply_heading() -> void:
	if _figure != null:
		_figure.rotation.y = _heading


## Cross-fades rather than cuts: the walk starts as the piece pulls away and the
## idle takes back over as it settles, which hides the fact that neither clip has
## any idea where the other one is in its loop.
func _set_clip(clip: StringName) -> void:
	if _animator == null or _animator.current_animation == String(clip):
		return
	_animator.play(String(clip), 0.15)


#region Geometry

## The authored scene at [param path], if there is one. [param who] is only ever
## used to say whose art failed to load — a character id or a foe id, because both
## kinds of piece are dressed by exactly this function.
func _add_art(path: String, who: StringName) -> bool:
	if path.is_empty():
		return false
	var packed := ResourceLoader.load(path) as PackedScene
	if packed == null:
		push_warning("PawnView: %s has no art scene at %s" % [who, path])
		return false
	var art := packed.instantiate()
	if not art is Node3D:
		push_warning("PawnView: art root of %s is %s, not a Node3D" % [
			who, art.get_class()])
		art.free()
		return false
	art.name = "Art"
	# Clear of the base disc, so the model stands ON its base rather than in it.
	(art as Node3D).position = Vector3(0.0, BASE_HEIGHT, 0.0)
	add_child(art)
	_art = art as Node3D
	_figure = _art
	_add_animator(_art)
	return true


## Wires the piece up to move. The packs ship rigged models and no clips, so the
## clips are built — see [method PawnAnimation.attach], which owns the whole of
## the wiring because the character gallery needs the identical thing done to the
## identical models.
func _add_animator(art: Node3D) -> void:
	_animator = PawnAnimation.attach(self, art)


## The disc a piece stands on. Always present: it is the seat's colour, and with a
## real model on top it is the ONLY thing that is.
func _add_base(tint: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = BASE_RADIUS
	mesh.bottom_radius = BASE_RADIUS
	mesh.height = BASE_HEIGHT

	var base := MeshInstance3D.new()
	base.name = "Base"
	base.mesh = mesh
	base.material_override = _material(tint.darkened(0.45), false)
	base.position = Vector3(0.0, BASE_HEIGHT * 0.5, 0.0)
	add_child(base)


## A capsule — a token on a table, deliberately not a character. Only reached by a
## character with no model, and it keeps the board readable while one is authored.
func _add_body(tint: Color) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = RADIUS
	mesh.height = HEIGHT

	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	body.material_override = _material(tint, false)
	body.position = Vector3(0.0, BASE_HEIGHT + HEIGHT * 0.5, 0.0)
	add_child(body)
	_figure = body


## A pool of seat colour on the floor, hidden until it is this seat's turn.
func _add_highlight(tint: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = HIGHLIGHT_RADIUS
	mesh.bottom_radius = HIGHLIGHT_RADIUS
	mesh.height = HIGHLIGHT_HEIGHT

	var glow := tint.lightened(0.3)
	glow.a = 0.5

	_highlight = MeshInstance3D.new()
	_highlight.name = "TurnHighlight"
	_highlight.mesh = mesh
	_highlight.material_override = _material(glow, true)
	# Just clear of the floor plane, so it reads as painted on the tile rather
	# than z-fighting with it.
	_highlight.position = Vector3(0.0, HIGHLIGHT_HEIGHT, 0.0)
	_highlight.visible = false
	add_child(_highlight)


## Per piece rather than shared: there are at most six of them, and each carries
## its own seat colour.
static func _material(tint: Color, flat: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.55
	if flat:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if tint.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


#endregion
