## The dice, thrown where everybody can see them.
##
## Every roll in this game already crossed the wire as FACES rather than as a
## total — see [method MatchController.server_roll] — precisely so that the table
## sees the evidence and not just the verdict. Until now the evidence only reached
## the log. This is the same faces, on the table.
##
## Purely presentational and driven entirely by signals: it reads
## [signal MatchController.dice_rolled] alone, and never speaks back. The simulation
## runs identically with this node absent, which is how every headless mode runs
## it.
##
## [b]The die is [constant Dice.FACES] — 0 0 1 1 2 2 — and the cubes say so.[/b]
## Each one carries all six of those values, with the rolled one turned towards
## the camera and the other five distributed over the remaining faces. That is not
## decoration: a player who can see the other faces can see that half of them are
## blank, which is the single most important thing to know about this die and the
## hardest thing to explain in a tooltip.
##
## [b]No pip texture is vendored.[/b] The packs ship none, and a die face is three
## filled circles on a square — cheaper to draw than to find. See
## [method face_texture].
## [b]It says what it is for.[/b] Dice landing on a board with no caption are dice
## you have to work backwards from — whose are they, what was being tested, and
## against what. The panel round them carries all three, and it is the same panel
## every other framed thing in the game wears.
class_name DiceView
extends FramedPanel

## Cube size in the viewport's own metres, and the gap between two of them.
const DIE := 0.62
const GAP := 0.8

## How long the throw takes to settle, and how long the dice stay on the table
## afterwards. The dwell is generous because the total is what a player is doing
## arithmetic on, and arithmetic is slower than reading. The tumble is long
## enough to be SEEN as a tumble — a settle nobody caught is a number appearing.
const TUMBLE := 0.8
const DWELL := 2.4

## How much of the well's width a throw is allowed to fill, and the hardest a
## small throw may be blown up to fill it. The camera stands where all
## [constant Dice.MAX_DICE] fit, which left the common two-to-four-die throw a
## row of pebbles in an empty room — so the TABLE is scaled per throw instead:
## few dice, big dice. Capped so one die is a die and not a billboard, and so a
## die at the top of its hop stays inside the well.
const FILL := 0.9
const SCALE_CAP := 1.7

## Where the camera stands: far enough back for [constant Dice.MAX_DICE] of them
## in a row, which is the widest throw the game can make, and high enough to look
## DOWN on them. The height is what makes them cubes — seen dead on, a die is a
## square with a dot in it.
const EYE := Vector3(0.0, 1.35, 3.1)

## How far a die is tilted back once it has settled. NEGATIVE tips the rolled face
## UP towards the camera, which is looking down on it.
##
## Roughly half the camera's own elevation (which is `atan2(EYE.y, EYE.z)`, about
## 0.41 — a const cannot call it) and half is the whole point. The full amount
## squares the rolled face to the lens and hides the top, so a die reads as a
## square with a dot on it. None at all leaves the rolled face so foreshortened
## you have to work at it. Half shows the answer straight on with a sliver of the
## top still catching the light, which is what says "cube".
const SETTLE_PITCH := -0.2

## A few degrees of yaw, alternating, so a row of dice is a handful of thrown
## objects rather than a printed strip.
const SETTLE_YAW := 0.14

## Face colours. Bone with a dark pip, so the dice read as objects on a table
## rather than as another panel.
const BONE := Color(0.88, 0.85, 0.78)
const PIP := Color(0.12, 0.10, 0.10)

## How big a face texture is. Small on purpose — it is three circles seen at
## about forty pixels, and the mipmaps do the rest.
const FACE_PIXELS := 64

var _controller: MatchController = null
## Who decides whether this is on screen. Null when there is none.
var _hud: HudStage = null
## Asked before showing a roll that arrived off the wire: somebody else may own
## it. [CardStage] claims an event's dice — they are the CARD's dice, and this
## panel showing them on the far side of the screen (dimmed, under the card
## stage's own veil) severed the roll from the card it belonged to. Set by the
## composition root, which is the one place that knows both parties.
var claim: Callable = Callable()
var _frame: SubViewportContainer = null
var _caption: Label = null
var _rule: Panel = null
var _well: PanelContainer = null
var _total: Label = null
var _viewport: SubViewport = null
var _table: Node3D = null
## One entry per die currently on the table, each its own tumble progress.
var _dice: Array[Node3D] = []
var _from: Array[Basis] = []
var _tumbled := 0.0
var _showing := false
## The total, held back until the cubes stop. Empty once it has been shown.
var _total_due := ""
## The withdrawal fade, held so the next throw can kill it. A tween writes its
## property every frame until it finishes, so one left running would undo the very
## thing the next throw just set.
var _fade: Tween = null
## Bumped per throw, so a withdrawal armed for one set of dice does not clear the
## next — the same guard [CardStage] uses, for the same reason.
var _generation := 0
## Built once and shared by every face of every die. Keyed by the value on it.
static var _faces: Dictionary[int, ImageTexture] = {}


## The well the dice land in. Wide enough for [constant Dice.MAX_DICE] in a row,
## and no taller than they need — a well with a lot of empty above and below the
## dice reads as a hole somebody forgot to fill.
static func build(controller: MatchController, hud: HudStage = null,
		size: Vector2i = Vector2i(460, 150)) -> DiceView:
	var view := DiceView.new()
	view.name = "DiceView"
	view._controller = controller
	view._hud = hud
	# The board underneath stays clickable. Dice are something that happened, not
	# something to press — see the note on mouse_filter in game_hud.gd.
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.modulate.a = 0.0
	view.visible = false
	view._build(size)
	return view


## Whether there are dice on the table, settling or fading. [HudStage] asks this
## and nothing else — see the note there.
func wants_screen() -> bool:
	return _showing or (_fade != null and _fade.is_valid())


## Hands the question of whether this is on screen back to [HudStage], or answers
## it here when there is no stage.
func _settle() -> void:
	if _hud != null:
		_hud.refresh()
	else:
		visible = wants_screen()


func _build(size: Vector2i) -> void:
	# The game's own panel, in its HEAVY weight — ornamented corners, not just a
	# torn rim. Dice are a MOMENT: every roll stops the table to watch, and the
	# light frame dressed that moment like another HUD row. The rim is still
	# retinted per throw ([method _throw]), which is the one piece of look dev
	# here that is also information: a trait roll is edged in gilt and the curse
	# roll in the dungeon's colour, so what kind of throw this is can be read
	# from the far side of the screen.
	weight = FramedPanel.Weight.HEAVY

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override(&"margin_left", 22)
	margin.add_theme_constant_override(&"margin_right", 22)
	margin.add_theme_constant_override(&"margin_top", 16)
	margin.add_theme_constant_override(&"margin_bottom", 16)
	add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 6)
	margin.add_child(column)

	# Who, and what for. Above the dice rather than below them, because it is what
	# a reader needs BEFORE the faces mean anything.
	_caption = Label.new()
	_caption.name = "Caption"
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Body size and full ink, not a small dim whisper: it is the TITLE of the
	# moment the whole table has stopped for, and it was reading as a tooltip.
	_caption.add_theme_font_size_override(&"font_size", UiSkin.SIZE_BODY)
	_caption.add_theme_color_override(&"font_color", UiSkin.INK)
	column.add_child(_caption)

	# A hairline under the caption, in the throw's own colour. The same rule a card
	# has under its title, and the same job: it says the line above is a heading.
	_rule = Panel.new()
	_rule.name = "Rule"
	_rule.custom_minimum_size = Vector2(0, 1)
	_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_rule)

	# The table itself, sunk into the panel. A slot frame round it so the dice read
	# as lying IN something rather than floating over the panel's own fill. The
	# fill is re-washed with each throw's colour ([method _throw]) so the well is
	# felt, not a hole.
	_well = PanelContainer.new()
	_well.name = "Well"
	_well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_well.add_theme_stylebox_override(&"panel",
		UiSkin.sliced(UiSkin.FRAME_SLOT_FILL, Color(0.03, 0.03, 0.04, 0.92), Vector4i.ZERO))
	column.add_child(_well)

	_frame = SubViewportContainer.new()
	_frame.name = "Table"
	_frame.custom_minimum_size = size
	_frame.stretch = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_well.add_child(_frame)

	# The total, under the dice. The faces are the evidence and this is what they
	# come to — both, because a player checking the arithmetic is a player who
	# trusts the next roll.
	_total = Label.new()
	_total.name = "Total"
	_total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_total.custom_minimum_size = Vector2(0, 30)
	_total.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_total.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	column.add_child(_total)

	_viewport = SubViewport.new()
	_viewport.name = "Viewport"
	_viewport.size = size
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.own_world_3d = true
	_frame.add_child(_viewport)

	var world := Node3D.new()
	world.name = "World"
	_viewport.add_child(world)

	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.fov = 40.0
	camera.look_at_from_position(EYE, Vector3.ZERO, Vector3.UP)
	world.add_child(camera)

	# One key from above-front so the top faces catch the light and the sides fall
	# away — which is the whole of what makes a cube read as a cube.
	var key := DirectionalLight3D.new()
	key.name = "Key"
	key.light_energy = 1.6
	key.light_color = Color(1.0, 0.96, 0.9)
	key.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(26.0), 0.0)
	world.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_energy = 0.45
	fill.light_color = Color(0.6, 0.66, 0.9)
	fill.rotation = Vector3(deg_to_rad(-8.0), deg_to_rad(-140.0), 0.0)
	world.add_child(fill)

	_table = Node3D.new()
	_table.name = "Table"
	world.add_child(_table)


func _ready() -> void:
	# [FramedPanel] does its own setup in _ready — clearing the theme's stylebox so
	# it can draw the panel itself — and an override that forgets to call it gets a
	# panel with two backgrounds and no rim.
	super()
	if _controller == null:
		return
	_controller.dice_rolled.connect(_on_dice_rolled)
	# And NOT the curse roll, which used to land here too.
	#
	# The dungeon's dice are thrown into [CurseRoll]'s own well now, in its own
	# colours, in the middle of the screen. This panel showing them as well put the
	# most dangerous roll in a match in the corner with a second box beside it
	# explaining what the first box meant — two halves of one moment, neither of
	# them the moment.


#region Throwing

## A roll off the wire. Skipped when somebody else has claimed it — see
## [member claim]: an event's dice belong on the event's card, not here.
func _on_dice_rolled(roll: TraitRoll) -> void:
	if claim.is_valid() and claim.call(roll):
		return
	present(roll)


## A trait roll. The caption names the seat, the trait, and what the trait is
## being rolled FOR — which are three different things and all three matter: a
## Wits roll for a lock and a Wits roll for lore are the same dice and not the
## same moment.
##
## Public, because not every instance of this panel listens to the wire: the one
## [CardStage] docks against its card is handed the card's rolls directly.
func present(roll: TraitRoll) -> void:
	if roll == null:
		return
	var who := Session.get_slot(roll.slot_id)
	var task := tr(" for %s") % ItemCatalog.roll_display_name(roll.situation) \
		if roll.situation != &"" else ""
	_throw(roll.faces, UiSkin.GILT, tr("%s rolls %s%s") % [
		who.display_name if who != null else tr("Seat %d") % roll.slot_id,
		Traits.display_name(roll.trait_id), task])


func _throw(faces: PackedByteArray, tint: Color, caption: String) -> void:
	if faces.is_empty() or not is_inside_tree():
		return
	# The previous throw's fade, if it is still running. Setting the alpha back to
	# one is not enough on its own: a tween keeps writing the property every frame
	# until it is done, so a roll landing inside the last one's withdrawal came up
	# invisible — which is a bug that only appears when two rolls happen close
	# together, which is exactly when nobody is looking for it.
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null

	_clear()
	_generation += 1
	_tumbled = 0.0
	_showing = true
	_caption.text = caption
	_caption.add_theme_color_override(&"font_color", tint.lerp(UiSkin.INK, 0.45))
	# The panel takes the throw's colour too, so what KIND of roll this is can be
	# read off the frame before a word of the caption has been.
	rim_tint = tint.darkened(0.4)
	var rule := tint
	rule.a = 0.45
	_rule.add_theme_stylebox_override(&"panel", UiSkin.flat(rule, 0))
	# The well takes a wash of the same colour — dark felt in the throw's own
	# light rather than a black hole with dice in it.
	_well.add_theme_stylebox_override(&"panel", UiSkin.sliced(UiSkin.FRAME_SLOT_FILL,
		Color(0.03, 0.03, 0.04, 0.92).lerp(tint, 0.10), Vector4i.ZERO))
	# Blank until the dice have settled. A total printed over cubes that are still
	# tumbling is the answer arriving before the question has finished being asked.
	_total.text = ""
	_total.add_theme_color_override(&"font_color", tint.lerp(UiSkin.INK_BRIGHT, 0.5))
	# [method Dice.describe] already ends in "= n". Adding the total again is how
	# "0+1+1+0 = 2 = 2" happened.
	_total_due = Dice.describe(faces)

	# Seeded off the faces, so every peer watching the same roll sees the same
	# throw. Nothing depends on it — it is a view — but two players describing the
	# same dice to each other should be describing the same picture.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(faces)

	var span := float(faces.size() - 1) * GAP
	for i in faces.size():
		var die := build_die(int(faces[i]), tint, rng)
		die.position = Vector3(-span * 0.5 + float(i) * GAP, 0.0, 0.0)
		_table.add_child(die)
		_dice.append(die)
		# Somewhere else entirely, so the settle is a tumble rather than a nudge.
		# Whole turns about each axis, which is what stops a die from appearing to
		# rotate backwards into place.
		_from.append(Basis.from_euler(Vector3(
			rng.randf_range(-1.0, 1.0) * TAU,
			rng.randf_range(-1.0, 1.0) * TAU,
			rng.randf_range(-1.0, 1.0) * TAU)))

	# Few dice, big dice. The camera stands where [constant Dice.MAX_DICE] fit,
	# which left the common two-to-four-die throw a row of pebbles in an empty
	# room — so the TABLE is scaled to fill the well with THIS throw instead.
	# The hop scales with it, which is what [constant SCALE_CAP] is sized
	# against: a die at the top of its jump stays inside the well.
	var view_height := 2.0 * EYE.z * tan(deg_to_rad(20.0))
	var view_width := view_height * float(_viewport.size.x) / maxf(1.0, float(_viewport.size.y))
	_table.scale = Vector3.ONE * clampf(view_width * FILL / (span + DIE), 1.0, SCALE_CAP)

	modulate.a = 1.0
	var mine := _generation
	get_tree().create_timer(TUMBLE + DWELL).timeout.connect(func() -> void:
		if is_instance_valid(self) and _generation == mine:
			withdraw())
	_settle()


## One cube, with [param value] turned towards the camera.
##
## The other five faces get what is left of [constant Dice.FACES] once this value
## is taken out of it, so the die a player is looking at is genuinely the die
## being rolled rather than a prop with the answer written on every side.
## [b]Static, and parameterised by its own colours and size.[/b] There is one die in
## this game and there must go on being one — every face of it carries a value out
## of [constant Dice.FACES], and a second implementation would eventually be a
## second answer to what this die is. But the DUNGEON's dice are not the party's:
## [CurseRoll] throws the same object in bone-black with blood on it, at twice the
## size, and it gets there by calling this rather than by owning a copy of it.
static func build_die(value: int, tint: Color, rng: RandomNumberGenerator,
		size: float = DIE, bone: Color = BONE, pip: Color = PIP) -> Node3D:
	var die := Node3D.new()
	die.name = "Die"

	var body := MeshInstance3D.new()
	body.name = "Body"
	var box := BoxMesh.new()
	# A shade under the faces, so the seams read as edges rather than as gaps.
	box.size = Vector3(size, size, size) * 0.985
	body.mesh = box
	var shell := StandardMaterial3D.new()
	shell.albedo_color = bone.darkened(0.25) * tint.lightened(0.25)
	shell.roughness = 0.7
	body.material_override = shell
	die.add_child(body)

	var rest := _remaining_faces(value, rng)
	# +Z first: that is the one the camera is looking at, and the one the server
	# actually rolled.
	var values: Array[int] = [value]
	values.append_array(rest)
	for i in _FACE_PLACES.size():
		die.add_child(_build_face(values[i], _FACE_PLACES[i], tint, size, bone, pip))
	return die


## [constant Dice.FACES] with one instance of [param value] removed, shuffled.
static func _remaining_faces(value: int, rng: RandomNumberGenerator) -> Array[int]:
	var pool: Array[int] = []
	var dropped := false
	for face in Dice.FACES:
		if not dropped and int(face) == value:
			dropped = true
			continue
		pool.append(int(face))
	# A view, so a plain shuffle is fine — but seeded, so it is the same shuffle
	# on every peer. See the note in [method _throw].
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := pool[i]
		pool[i] = pool[j]
		pool[j] = swap
	return pool


## Where each face sits and which way it looks, in the order [method build_die]
## fills them: +Z (towards the camera) first, then the rest.
const _FACE_PLACES: Array[Array] = [
	[Vector3(0, 0, 1), Vector3(0, 0, 0)],
	[Vector3(0, 0, -1), Vector3(0, PI, 0)],
	[Vector3(1, 0, 0), Vector3(0, PI * 0.5, 0)],
	[Vector3(-1, 0, 0), Vector3(0, -PI * 0.5, 0)],
	[Vector3(0, 1, 0), Vector3(-PI * 0.5, 0, 0)],
	[Vector3(0, -1, 0), Vector3(PI * 0.5, 0, 0)],
]


static func _build_face(value: int, place: Array, tint: Color, size: float,
		bone: Color, pip: Color) -> MeshInstance3D:
	var face := MeshInstance3D.new()
	face.name = "Face%d" % value
	var quad := PlaneMesh.new()
	quad.size = Vector2(size, size)
	# FACE_Z puts the quad in the XY plane looking down +Z, which is what the
	# rotations in _FACE_PLACES are written against.
	quad.orientation = PlaneMesh.FACE_Z
	face.mesh = quad
	face.position = (place[0] as Vector3) * size * 0.5
	face.rotation = place[1]

	var paint := StandardMaterial3D.new()
	paint.albedo_texture = face_texture(value, bone, pip)
	paint.albedo_color = tint.lerp(Color.WHITE, 0.55)
	paint.roughness = 0.55
	# Every face is a flat quad with no thickness, so the back of one is the
	# inside of the die and nobody is ever looking at it.
	paint.cull_mode = BaseMaterial3D.CULL_BACK
	face.material_override = paint
	return face

#endregion


#region The faces themselves

## A die face, drawn rather than vendored: bone, with [param value] pips on it.
##
## Built once per value and shared by every face of every die — there are three
## distinct values in [constant Dice.FACES] and no reason to hold more than three
## textures. Cached statically, so a whole match's dice cost three images.
static func face_texture(value: int, bone: Color = BONE, pip: Color = PIP) -> ImageTexture:
	# Keyed by the palette as well as the value, because there are two: the party's
	# bone and the dungeon's black. Still three textures per palette and no more.
	var key := hash([value, bone, pip])
	if _faces.has(key):
		return _faces[key]

	var image := Image.create(FACE_PIXELS, FACE_PIXELS, true, Image.FORMAT_RGBA8)
	image.fill(bone)
	# Pip layout. A blank face is genuinely blank — half this die is nothing, and
	# a "0" printed on it would read as a number rather than as an absence.
	var spots: Array[Vector2] = []
	if value == 1:
		spots.append(Vector2(0.5, 0.5))
	elif value >= 2:
		spots.append(Vector2(0.32, 0.32))
		spots.append(Vector2(0.68, 0.68))

	var radius := FACE_PIXELS * 0.13
	for spot in spots:
		var centre := spot * float(FACE_PIXELS)
		for y in FACE_PIXELS:
			for x in FACE_PIXELS:
				var away := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(centre)
				if away > radius + 1.0:
					continue
				# One pixel of feather, so a pip at this size is a dot and not a
				# staircase.
				var ink := pip
				ink.a = clampf(radius + 0.5 - away, 0.0, 1.0)
				image.set_pixel(x, y, image.get_pixel(x, y).lerp(pip, ink.a))

	# A dark rule round the edge, which is what stops two touching faces of a
	# tumbling die from reading as one continuous surface.
	for i in FACE_PIXELS:
		for edge in [0, FACE_PIXELS - 1]:
			image.set_pixel(i, edge, bone.darkened(0.45))
			image.set_pixel(edge, i, bone.darkened(0.45))

	image.generate_mipmaps()
	_faces[key] = ImageTexture.create_from_image(image)
	return _faces[key]

#endregion


func _process(delta: float) -> void:
	if not _showing or _dice.is_empty():
		return
	var was := _tumbled
	_tumbled = minf(_tumbled + delta, TUMBLE)
	if was < TUMBLE and _tumbled >= TUMBLE and not _total_due.is_empty():
		# The moment they stop. Said once, on the frame the dice settle, rather
		# than polled — a total that faded in over a tumble would be the answer
		# arriving early.
		_total.text = _total_due
		_total_due = ""
		UiMotion.flash(_total, Color(1.6, 1.5, 1.3))
	# Eased to a stop rather than lerped linearly: dice that decelerate look like
	# dice, and dice that arrive at constant speed look like a slideshow.
	var settled := ease(_tumbled / TUMBLE, 0.25)
	for i in _dice.size():
		if not is_instance_valid(_dice[i]):
			continue
		_dice[i].basis = _from[i].slerp(settle_basis(i), settled)
		# A small hop, highest in the middle of the throw. sin() over half a
		# period, so it starts and ends on the table.
		_dice[i].position.y = sin(settled * PI) * 0.55


## Where die [param index] comes to rest: tilted back to face the lens, and
## yawed a few degrees one way or the other so the row is not a ruler.
static func settle_basis(index: int) -> Basis:
	return Basis.from_euler(Vector3(
		SETTLE_PITCH, SETTLE_YAW * (1.0 if index % 2 == 0 else -1.0), 0.0))


## Takes the throw off the table.
##
## Public because being COVERED is a reason to do it and not only running out of
## time: a turn banner means the turn these dice belonged to is over, and dice that
## came back from behind a banner would be the answer to a question nobody is still
## asking. See [HudStage] — the composition root is what joins the two.
func withdraw() -> void:
	_showing = false
	if not is_inside_tree():
		_clear()
		_settle()
		return
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 0.0, UiMotion.DWELL * 0.6)
	_fade.tween_callback(_clear)
	_fade.tween_callback(_settle)


func _clear() -> void:
	for die in _dice:
		if is_instance_valid(die):
			die.queue_free()
	_dice.clear()
	_from.clear()
