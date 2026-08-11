## The dungeon's dice: what is being rolled for, the throw itself, and what it cost.
##
## [b]This is not a trait roll and it must not look like one.[/b] Every other throw
## in the game is somebody's character being tested and lands in [DiceView] on the
## left with a gilt rim. This one tests nobody — the dungeon is being counted — the
## whole table is on the wrong side of it, and nothing anybody carries helps.
##
## It got a different rim colour on the shared panel to begin with and nothing else,
## which meant the most dangerous roll in a match arrived looking like the Nerve
## check at the end of every turn, in the corner, next to a second box explaining
## it. So it takes the middle of the screen and it brings its own dice.
##
## [b]Its own dice, and the same die.[/b] Bone-black with blood on it, half again the
## size, thrown into a well of its own — but built by
## [method DiceView.build_die], so there is still exactly one object in this game
## with [constant Dice.FACES] on it. A second implementation would eventually be a
## second answer to what this die is.
##
## [b]It is thrown by hand.[/b] The seat on the clock holds the dice and the match
## waits on the button — see [method MatchController.request_curse_roll]. An AI seat
## presses its own after the longest pause any agent takes. The roll used to fire
## the instant a turn was handed in, which put the dice, the verdict and the next
## seat's turn into a single frame.
##
## [b]Three states, and the last one is two.[/b]
## [codeblock]
##   owed      the count, the number to beat, an empty well and a button
##   thrown    the cubes tumbling, the total held back until they stop
##   held      RELIEF   verdigris, a glint, and gone in a moment
##   broken    DREAD    blood, a shudder, and the night takes the screen
## [/codeblock]
## Relief and dread are the same fact with opposite signs, and an interface that
## drew them the same way would be saying the roll did not matter.
class_name CurseRoll
extends Control

## How wide the panel sits. Fixed, because everything on it is one of a small
## number of short lines and a panel that resized between "six against 4" and "THE
## DUNGEON HAS NOTICED" would jump at the exact moment it is being read.
const WIDTH := 520.0

## The well the dungeon's dice land in, in pixels.
const WELL := Vector2i(408, 136)

## Cube size and spacing, in the well's own metres. Half again [constant
## DiceView.DIE]: there are only ever [constant CurseTrack.ROLL_DICE] of these and
## they are the point of the panel rather than a footnote under a caption.
const DIE := 0.7
const GAP := 0.82

## Where the lens stands. Closer than [constant DiceView.EYE], because this well
## never has to hold eight.
const EYE := Vector3(0.0, 1.2, 2.7)

## Bone-black with blood in the pips. The party's dice are bone with a dark dot;
## these are the same object carved out of something else.
const BONE := Color(0.09, 0.085, 0.10)
const PIP := Color(0.86, 0.26, 0.24)

## How long the cubes take to settle. Slower than [constant DiceView.TUMBLE] on
## purpose — this is the throw everybody is watching, and it is allowed to take its
## time landing.
const TUMBLE := 0.85

## The most skulls drawn in the count. Six dice cannot pass twelve and the catalog
## is thirteen, so the thirteenth curse is a certainty — but a row that silently
## stopped counting would be the worst possible thing for this number to do, so the
## cap is stated and [method authoring_errors] holds it against the catalog.
const MAX_PIPS := 13

var _controller: MatchController = null
var _hud: HudStage = null
var _panel: FramedPanel = null
var _title: Label = null
var _pips: HBoxContainer = null
var _stakes: Label = null
var _total: Label = null
var _verdict: Label = null
var _throw: Button = null

var _viewport: SubViewport = null
var _table: Node3D = null
var _dice: Array[Node3D] = []
var _from: Array[Basis] = []
var _tumbled := 0.0
var _rolling := false
## The total, held back until the cubes stop — the same decision [DiceView] makes,
## and for the same reason: a number that faded in over a tumble is the answer
## arriving before the dice have.
var _total_due := ""

## Whether the panel is up at all. The whole of what this widget knows about being
## on screen — see [HudStage].
var _showing: bool = false
## Bumped every time the panel is put up, so a withdrawal armed for one curse roll
## does nothing if another has replaced it.
var _generation: int = 0


static func build(controller: MatchController, hud: HudStage = null) -> CurseRoll:
	var node := CurseRoll.new()
	node.name = "CurseRoll"
	node._controller = controller
	node._hud = hud
	node.set_anchors_preset(Control.PRESET_FULL_RECT)
	# IGNORE, like every other HUD layer: only the button takes the mouse.
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.visible = false
	node._build()
	return node


## Whether the dungeon's dice are in front of the table. [HudStage] asks this and
## nothing else.
func wants_screen() -> bool:
	return _showing


func _build() -> void:
	# Its own dimmer, dead centre. The dread behind a curse roll is the point of the
	# curse roll, and it is what lifts this off a board that is otherwise still lit.
	var dim := UiMotion.overlay(self, UiMotion.SHADER_DREAD)
	if dim != null:
		dim.name = "Dim"
		# The dread uniform is left where it starts, and that is a lesson learned
		# twice: driven to 1.0 it is a lilac field over the whole window with the
		# panel in a hole in the middle of it, and the thing a player is meant to be
		# reading comes second to the backdrop. The centre dim does the work.
		dim.material.set_shader_parameter(&"centre_dim", 0.74)

	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)

	# HEAVY, unlike the dice panel's LIGHT rim. This is the one throw that is worth
	# the full ornament — see [FramedPanel]'s two weights.
	_panel = FramedPanel.new()
	_panel.name = "Panel"
	_panel.weight = FramedPanel.Weight.HEAVY
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.custom_minimum_size = Vector2(WIDTH, 0.0)
	_panel.resized.connect(func() -> void: _panel.pivot_offset = _panel.size * 0.5)
	centre.add_child(_panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 44)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 38)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 8)
	margin.add_child(column)

	_title = _label("Title", UiSkin.SIZE_HEADING, UiSkin.DREAD)
	_title.text = tr("THE CURSE ROLL")
	column.add_child(_title)

	# One skull per curse on the table. The number is already in the header and
	# already in the sentence below; this is the only place it can be COUNTED, which
	# is the difference between knowing the threshold and feeling it go up.
	_pips = HBoxContainer.new()
	_pips.name = "Pips"
	_pips.alignment = BoxContainer.ALIGNMENT_CENTER
	_pips.add_theme_constant_override(&"separation", 5)
	# PASS, not IGNORE: this row is nothing but pictures, so it has to be able to
	# say what they mean — and PASS still lets the click reach the board.
	_pips.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_child(_pips)

	_stakes = _label("Stakes", UiSkin.SIZE_BODY, UiSkin.INK)
	_stakes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stakes.custom_minimum_size = Vector2(WIDTH - 100.0, 0.0)
	column.add_child(_stakes)

	# The well, sunk into the panel behind a slot frame, so the dice read as lying
	# IN something rather than floating on the fill.
	var well := PanelContainer.new()
	well.name = "Well"
	well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	well.add_theme_stylebox_override(&"panel",
		UiSkin.sliced(UiSkin.FRAME_SLOT_FILL, Color(0.02, 0.015, 0.025, 0.96), Vector4i.ZERO))
	column.add_child(well)

	var frame := SubViewportContainer.new()
	frame.name = "Table"
	frame.custom_minimum_size = WELL
	frame.stretch = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	well.add_child(frame)

	_viewport = SubViewport.new()
	_viewport.name = "Viewport"
	_viewport.size = WELL
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.own_world_3d = true
	frame.add_child(_viewport)
	_build_world()

	_total = _label("Total", UiSkin.SIZE_TITLE, UiSkin.INK_BRIGHT)
	_total.custom_minimum_size = Vector2(0.0, 40.0)
	column.add_child(_total)

	_verdict = _label("Verdict", UiSkin.SIZE_BODY, UiSkin.INK_DIM)
	_verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_verdict.custom_minimum_size = Vector2(WIDTH - 100.0, 0.0)
	column.add_child(_verdict)

	_throw = Button.new()
	_throw.name = "ThrowButton"
	_throw.text = "Throw the dungeon's dice"
	_throw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_throw.icon = UiSkin.icon(UiSkin.ICON_SKULL)
	_throw.pressed.connect(_on_throw_pressed)
	UiMotion.wire_hover(_throw, UiSkin.DREAD)
	column.add_child(_throw)


func _label(node_name: String, size: int, tint: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", tint)
	return label


## The little world the cubes are thrown into. Lit colder and dimmer than
## [DiceView]'s — these are not being read off a table by lamplight.
func _build_world() -> void:
	var world := Node3D.new()
	world.name = "World"
	_viewport.add_child(world)

	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.fov = 40.0
	camera.look_at_from_position(EYE, Vector3.ZERO, Vector3.UP)
	world.add_child(camera)

	var key := DirectionalLight3D.new()
	key.name = "Key"
	key.light_energy = 1.5
	# Not white. The light in here has the dungeon in it, which is what stops black
	# dice from reading as holes cut in the panel.
	key.light_color = Color(1.0, 0.86, 0.86)
	key.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(26.0), 0.0)
	world.add_child(key)

	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.light_energy = 0.6
	fill.light_color = UiSkin.DREAD
	fill.rotation = Vector3(deg_to_rad(-8.0), deg_to_rad(-140.0), 0.0)
	world.add_child(fill)

	_table = Node3D.new()
	_table.name = "Table"
	world.add_child(_table)


func _ready() -> void:
	if _controller == null:
		return
	_controller.curse_roll_owed.connect(_on_owed)
	_controller.curse_thrown.connect(_on_thrown)
	_controller.curse_rolled.connect(_on_rolled)


#region The three states

## The dungeon's dice are owed, or the debt has just been paid. [param slot_id] of
## -1 is the second, and it is NOT a withdrawal: the panel stays up through the
## throw and the verdict, which is the whole of what it exists to show.
func _on_owed(slot_id: int) -> void:
	if slot_id < 0:
		return
	show_owed(slot_id, _controller.get_curses().threshold())


## The same thing with the number handed in rather than looked up.
##
## Split out so [code]--hud[/code] can put this panel on screen without a match
## behind it — the roll that BREAKS is reached by playing a whole match to the
## break, which is not something a check can ask for.
func show_owed(slot_id: int, threshold: int) -> void:
	_generation += 1
	_clear_dice()
	_panel.rim_tint = UiSkin.DREAD.darkened(0.35)
	_panel.frame_tint = UiSkin.DREAD.darkened(0.15)
	_title.text = tr("THE CURSE ROLL")
	_title.add_theme_color_override(&"font_color", UiSkin.DREAD)
	_render_pips(threshold)
	_total.text = ""
	_verdict.text = ""

	# Says what is being rolled FOR, in the terms the rule is written in. "Six dice"
	# rather than the number, because the count of dice never changes and the number
	# to beat is the only thing that does — putting the two in one sentence is what
	# makes the second readable as a threat.
	var mine := Session.is_local_slot(slot_id)
	var slot := Session.get_slot(slot_id)
	_stakes.text = tr("Six dice must BEAT %d. Fall short and the night begins.") % threshold \
		if mine else tr("%s throws. Six dice must BEAT %d.") % [
			slot.display_name if slot != null else tr("Somebody"), threshold]
	_throw.visible = mine
	_throw.disabled = false

	_showing = true
	_settle()
	UiMotion.pop_in(_panel, 0.9)
	if mine:
		UiMotion.sweep(_throw, UiSkin.DREAD, UiMotion.DWELL)


## The dice are on the table and have not been read yet. A whole
## [constant MatchController.ROLL_BEAT] of this, which is the point of it being its
## own state: the cubes are still turning, and the total does not arrive until they
## stop.
func _on_thrown(faces: PackedByteArray, _threshold: int) -> void:
	if not _showing or faces.is_empty():
		return
	_throw.visible = false
	_clear_dice()

	# Seeded off the faces, so every peer's cubes tumble identically — the same
	# decision [DiceView] makes. A view is allowed no opinions of its own about a
	# roll, even about which way up the other five sides landed.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(faces)
	for i in faces.size():
		var die := DiceView.build_die(int(faces[i]), UiSkin.DREAD, rng, DIE, BONE, PIP)
		die.position = Vector3((float(i) - float(faces.size() - 1) * 0.5) * GAP, 0.0, 0.0)
		_table.add_child(die)
		_dice.append(die)
		# Whole turns about each axis, which is what stops a die from appearing to
		# rotate backwards into place.
		_from.append(Basis.from_euler(Vector3(
			rng.randf_range(-1.0, 1.0) * TAU,
			rng.randf_range(-1.0, 1.0) * TAU,
			rng.randf_range(-1.0, 1.0) * TAU)))

	_tumbled = 0.0
	_rolling = true
	_total_due = "%d" % Dice.total(faces)
	_stakes.text = "Thrown."
	UiMotion.flash(_title, UiSkin.DREAD)


## And the dungeon answers. Two outcomes drawn as differently as the palette
## allows, because they are the same fact with opposite signs.
func _on_rolled(total: int, threshold: int, broken: bool) -> void:
	show_verdict(total, threshold, broken)


## The same thing driven by hand, for the reason [method show_owed] exists.
func show_verdict(total: int, threshold: int, broken: bool) -> void:
	if not _showing:
		return
	_throw.visible = false
	# The cubes may still be mid-tumble if a beat was skipped. Whatever they were
	# going to say, the answer is here now.
	_total.text = "%d" % total
	_total_due = ""
	var mine := _generation

	if broken:
		_panel.rim_tint = UiSkin.BLOOD.darkened(0.2)
		_panel.frame_tint = UiSkin.BLOOD.darkened(0.1)
		_title.text = tr("THE DUNGEON HAS NOTICED")
		_title.add_theme_color_override(&"font_color", UiSkin.BLOOD)
		_total.add_theme_color_override(&"font_color", UiSkin.BLOOD)
		_stakes.text = tr("%d against %d.") % [total, threshold]
		_verdict.text = "Something has been waiting a long time for that."
		# The one other thing in the interface allowed to shudder, and the reason the
		# rule exists: if everything shakes, nothing is worth flinching at.
		UiMotion.shake(_panel, 3.0, 0.45)
		# Left up until [PhaseHerald] takes the screen off it — see [HudStage].
		# There is nothing after this that is not the night itself.
		_arm_withdrawal(MatchController.HERALD_BEAT, mine)
		return

	_panel.rim_tint = UiSkin.VERDIGRIS.darkened(0.3)
	_panel.frame_tint = UiSkin.VERDIGRIS.darkened(0.15)
	_title.text = tr("IT HOLDS")
	_title.add_theme_color_override(&"font_color", UiSkin.VERDIGRIS)
	_total.add_theme_color_override(&"font_color", UiSkin.VERDIGRIS)
	_stakes.text = tr("%d against %d.") % [total, threshold]
	_verdict.text = "The dark stays where it is. This time."
	UiMotion.sweep(_panel, UiSkin.VERDIGRIS, UiMotion.DWELL * 1.4)
	# Gone in a moment, and the same moment the server holds before the next turn —
	# relief is not something to sit in.
	_arm_withdrawal(MatchController.CURSE_BEAT, mine)


## One skull per curse on the table.
func _render_pips(count: int) -> void:
	for child in _pips.get_children():
		child.queue_free()
	var shown := mini(count, MAX_PIPS)
	for i in shown:
		var pip := TextureRect.new()
		pip.name = "Pip%d" % i
		pip.texture = UiSkin.icon(UiSkin.ICON_SKULL)
		pip.custom_minimum_size = Vector2(20, 20)
		pip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pip.modulate = UiSkin.BLOOD
		# IGNORE so the row's own tooltip is the one the pointer finds — a
		# TextureRect defaults to STOP and would hide it behind its own empty one.
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pips.add_child(pip)
	_pips.visible = shown > 0
	# Two whole templates rather than a suffix hack: pluralisation is not a letter.
	_pips.tooltip_text = tr("%d curse drawn. That is the number to beat.") % count \
		if count == 1 else tr("%d curses drawn. That is the number to beat.") % count


func _on_throw_pressed() -> void:
	# Dead on the way out rather than on the way back: the dice take a beat to
	# settle and a button still live through it would take a second press.
	_throw.disabled = true
	_throw.visible = false
	if _controller != null:
		_controller.request_curse_roll()

#endregion


#region The throw

## Eased to a stop rather than lerped linearly: dice that decelerate look like
## dice, and dice that arrive at constant speed look like a slideshow.
func _process(delta: float) -> void:
	if not _rolling or _dice.is_empty():
		return
	var was := _tumbled
	_tumbled = minf(_tumbled + delta, TUMBLE)
	if was < TUMBLE and _tumbled >= TUMBLE and not _total_due.is_empty():
		# The moment they stop. Said once, on the frame the dice settle, rather than
		# polled — a total that faded in over a tumble would be the answer arriving
		# before the evidence.
		_total.text = _total_due
		_total_due = ""
		UiMotion.flash(_total, Color(1.8, 1.2, 1.2))
	var settled := ease(_tumbled / TUMBLE, 0.25)
	for i in _dice.size():
		if not is_instance_valid(_dice[i]):
			continue
		_dice[i].basis = _from[i].slerp(DiceView.settle_basis(i), settled)
		# A hop, highest in the middle of the throw. sin() over half a period, so it
		# starts and ends on the table.
		_dice[i].position.y = sin(settled * PI) * 0.7
	if _tumbled >= TUMBLE:
		_rolling = false


func _clear_dice() -> void:
	for die in _dice:
		if is_instance_valid(die):
			die.queue_free()
	_dice.clear()
	_from.clear()
	_rolling = false
	_tumbled = 0.0
	_total_due = ""


func _arm_withdrawal(seconds: float, generation: int) -> void:
	if not is_inside_tree():
		return
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if is_instance_valid(self) and _generation == generation:
			withdraw())


func withdraw() -> void:
	_showing = false
	_clear_dice()
	_settle()


## Hands the question of whether this is on screen back to [HudStage], or answers
## it here when there is no stage.
func _settle() -> void:
	if _hud != null:
		_hud.refresh()
	else:
		visible = _showing

#endregion


## The numbers this panel draws have to agree with the ones the rules use.
##
## Six dice cannot pass twelve and the catalog is thirteen curses, so the
## thirteenth is a certainty — that is the design, and this row has to be able to
## draw every one of them or the count stops being countable exactly when it
## matters most.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	if MAX_PIPS < CurseCatalog.size():
		errors.append("the count draws %d skulls and the deck holds %d curses" % [
			MAX_PIPS, CurseCatalog.size()])
	return errors
