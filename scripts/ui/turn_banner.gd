## The moment a turn changes hands, said out loud.
##
## A turn used to change by a word in the header going from one name to another,
## which is the least a change of turn can be told in — and against AI seats it
## was told four or five times a round to a player who was not looking at the
## header. So it is announced: a band wipes across the middle of the screen, a
## plaque comes up on it in the seat's own colour saying whose turn it is, and
## both go away again.
##
## [b]It is exactly as long as [constant MatchController.TURN_BEAT].[/b] That beat
## is the pause the SERVER holds before an AI seat's first action, and this is what
## goes in it — a banner shorter than the beat leaves a gap of nothing before the
## piece moves, and one longer than it has a piece moving underneath the
## announcement of its own turn. The two numbers are tied together here rather than
## tuned separately, the same way [CardStage]'s clock is tied to the card beat.
##
## [b]It never takes the board.[/b] Full-rect and
## [constant Control.MOUSE_FILTER_IGNORE] throughout, like every other overlay in
## the HUD — your own turn beginning must not cost you the first click of it.
##
## [b]And it clears nothing away by hand.[/b] It says it is playing, and [HudStage]
## takes the screen off the card and the dice for as long as it is — which is the
## whole reason that class exists. A plaque wiping across a card somebody was still
## reading, with the last turn's dice settling underneath it, is what this looked
## like before anything arbitrated between the two.
##
## Purely presentational otherwise: handed a seat and a line to print, and knows
## nothing else. [code]game_hud.gd[/code] decides when to call it.
class_name TurnBanner
extends Control

## How long the band takes to wipe open, and to wipe shut again.
const IN := 0.30
const OUT := 0.26

## How long it simply stands there, being read. Whatever is left of the beat.
const HOLD := MatchController.TURN_BEAT - IN - OUT

## The whole announcement, which IS the server's turn beat — see the note at the
## top. [method authoring_errors] is what keeps that true if either is retuned.
const DURATION := MatchController.TURN_BEAT

## Where the plaque's opening is, as fractions of the sprite — left, top, right,
## bottom. MEASURED off [constant UiSkin.FRAME_BANNER] rather than guessed, the
## same way [constant UiSkin.SLICE] is: this is a property of the art.
##
## Walk the alpha down the middle column and across the middle row of the 512 × 256
## sprite and it goes gap, ink, GAP, ink, gap both ways. The inner gap is this:
## [codeblock]
##   x  172 … 335   of 512     →  0.336 in from the left, 0.344 from the right
##   y   95 … 174   of 256     →  0.371 from the top,     0.316 from the bottom
## [/codeblock]
## [b]So the hole is a third of the sprite, not most of it.[/b] It was guessed at
## roughly a fifth in from each edge to begin with, which put the line under the
## name flat across the frame's lower bar — and a subtitle printed onto ornament
## is the one thing a scaled frame cannot survive. The asymmetry is real too: the
## lower bar is thinner than the upper one, so a column centred in the plaque's
## whole rect sits high in the hole it is meant to be sitting in.
const OPENING := Vector4(0.336, 0.371, 0.344, 0.316)

## The plaque, at the shape the sprite is drawn at (512 × 256, so 2:1). A scaled
## frame has ONE shape — see [code]docs/ui.md[/code] §4 — and stretching this one
## would smear the wings that make it a banner.
##
## [b]Big, because the hole in the middle is small.[/b] Two lines of type need
## about 260 × 130 to sit in without touching anything, and by [constant OPENING]
## that is a third of the sprite — so the sprite has to be three times that. There
## is no version of this where a modest plaque holds a name and a round.
const PLAQUE := Vector2(820.0, 410.0)

## The band behind it, and the hairline along each edge of it. Shorter than the
## plaque on purpose: the wings hang past it top and bottom, which is what stops
## the two reading as one rectangle drawn twice.
const BAND_HEIGHT := 300.0
const EDGE := 2.0

var _band: ColorRect = null
var _edges: Array[ColorRect] = []
var _stack: Control = null
var _plaque: TextureRect = null
var _who: Label = null
var _what: Label = null
var _tween: Tween = null
## Whether there is an announcement in flight. This is the whole of what this
## widget knows about being on screen — see [HudStage]: a layer says what it has,
## and something else decides who gets the middle of the screen.
var _playing: bool = false
var _stage: HudStage = null


static func build(stage: HudStage = null) -> TurnBanner:
	var banner := TurnBanner.new()
	banner.name = "TurnBanner"
	banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	banner._stage = stage
	banner._build()
	return banner


## Whether there is a turn being announced. [HudStage] asks this and nothing else.
func wants_screen() -> bool:
	return _playing


func _build() -> void:
	# Anchored rather than laid out by a container, all the way down. The wipe is a
	# tween on the band's own anchors and the plaque's own scale, and a container
	# would re-sort both out from under it — the same reason
	# [method UiMotion.shake] rotates rather than moves.
	_band = ColorRect.new()
	_band.name = "Band"
	_band.color = Color(UiSkin.STONE_DEEP, 0.88)
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_band.anchor_top = 0.5
	_band.anchor_bottom = 0.5
	_band.offset_top = -BAND_HEIGHT * 0.5
	_band.offset_bottom = BAND_HEIGHT * 0.5
	add_child(_band)

	for i in 2:
		var edge := ColorRect.new()
		edge.name = "Edge%d" % i
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.anchor_top = 0.5
		edge.anchor_bottom = 0.5
		var at := -BAND_HEIGHT * 0.5 if i == 0 else BAND_HEIGHT * 0.5 - EDGE
		edge.offset_top = at
		edge.offset_bottom = at + EDGE
		add_child(edge)
		_edges.append(edge)

	# One control holding the plaque and its words, so the pop is one tween on one
	# node rather than three that can drift apart.
	_stack = Control.new()
	_stack.name = "Stack"
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack.set_anchors_preset(Control.PRESET_CENTER)
	_stack.offset_left = -PLAQUE.x * 0.5
	_stack.offset_right = PLAQUE.x * 0.5
	_stack.offset_top = -PLAQUE.y * 0.5
	_stack.offset_bottom = PLAQUE.y * 0.5
	_stack.pivot_offset = PLAQUE * 0.5
	add_child(_stack)

	_plaque = TextureRect.new()
	_plaque.name = "Plaque"
	_plaque.texture = UiSkin.icon(UiSkin.FRAME_BANNER)
	_plaque.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# KEEP_ASPECT_CENTERED, not STRETCH: this is a scaled frame and it has one
	# shape. A banner drawn to whatever rectangle it was given is a banner with its
	# wings pulled off.
	_plaque.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# IGNORE, and it is the trap this file is most likely to fall into: a
	# TextureRect defaults to STOP, and this one covers the middle of the screen.
	_plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plaque.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stack.add_child(_plaque)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 6)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Inset to the opening rather than to the plaque. The wings are three quarters of
	# the sprite's width at the ends and none of it in the middle, so a column given
	# the whole rect prints the long half of a subtitle over the ornament.
	column.offset_left = PLAQUE.x * OPENING.x
	column.offset_top = PLAQUE.y * OPENING.y
	column.offset_right = -PLAQUE.x * OPENING.z
	column.offset_bottom = -PLAQUE.y * OPENING.w
	_stack.add_child(column)

	_who = Label.new()
	_who.name = "Who"
	_who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_who.add_theme_font_size_override(&"font_size", UiSkin.SIZE_TITLE)
	# Trimmed rather than wrapped. A seat's name is somebody's typing and can be any
	# length; a title that wrapped to two lines would push itself off a plaque whose
	# shape is fixed, and a title is one line by definition.
	_who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_who)

	_what = Label.new()
	_what.name = "What"
	_what.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_what.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_what.add_theme_font_size_override(&"font_size", UiSkin.SIZE_BODY)
	_what.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	# NOT trimmed, unlike the name above it. This line is the game's own words —
	# a round and a character — so it has to fit on the plaque, and
	# [code]--hud[/code] is what says whether it does. Only the name is somebody's
	# typing, and only somebody's typing gets to be cut short.
	column.add_child(_what)


## Says whose turn it is. [param subtitle] is the line under the name — the round,
## the character, or what the seat is about to fail to do.
##
## Called again before the last one has finished, it starts over rather than
## queueing: the turn it was announcing is over, and an announcement of a turn that
## has already been played is worse than none.
func announce(slot_id: int, subtitle: String) -> void:
	var mine := Session.is_local_slot(slot_id)
	var slot := Session.get_slot(slot_id)
	# The seat's own colour, the one its piece stands on — so which seat it is can
	# be told across the room before a word of it is read. Yours is gilt, because
	# gilt means yours everywhere else in the interface too.
	_play(tr("YOUR TURN") if mine else (slot.display_name if slot != null else tr("Seat %d") % slot_id),
		subtitle, UiSkin.GILT if mine else PawnView.seat_colour(slot_id))


## The dungeon's turn, which belongs to no seat.
##
## It is a turn like any other — its pieces walk the same door graph on the same
## budget — so it is announced like any other, in the dungeon's own colour. It used
## to arrive as one line in a log that is off by default, with monsters crossing
## rooms behind it for no stated reason.
func announce_dungeon(subtitle: String) -> void:
	_play(tr("THE DUNGEON MOVES"), subtitle, UiSkin.DREAD)


func _play(headline: String, subtitle: String, tint: Color) -> void:
	if not is_inside_tree():
		return
	_who.text = headline
	_who.add_theme_color_override(&"font_color", tint)
	_what.text = subtitle
	_plaque.modulate = tint
	for edge in _edges:
		edge.color = Color(tint, 0.7)

	if _tween != null and _tween.is_valid():
		_tween.kill()
	_playing = true
	_settle()
	# From the constant, not from [member Control.size]: the first announcement of a
	# match happens before this node has ever been laid out, and a pivot of nought
	# makes the plaque grow out of its own top-left corner.
	_stack.pivot_offset = PLAQUE * 0.5
	_set_open(0.0)
	_stack.scale = Vector2(0.82, 0.82)
	_stack.modulate.a = 0.0

	_tween = create_tween()
	# The band opens from the middle out, which is a wipe rather than a fade — a
	# panel that faded up in the centre of the screen would read as a dialogue box.
	_tween.tween_method(_set_open, 0.0, 1.0, IN) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# The plaque lands a little after the band has started, and overshoots on the
	# way — TRANS_BACK settles by coming back DOWN onto its size, which is what
	# makes it read as put there rather than faded up.
	_tween.parallel().tween_property(_stack, "scale", Vector2.ONE, IN * 1.25) \
		.set_delay(IN * 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(_stack, "modulate:a", 1.0, IN * 0.8) \
		.set_delay(IN * 0.35)
	_tween.tween_callback(func() -> void: UiMotion.sweep(_plaque, tint, DURATION * 0.4))
	_tween.tween_interval(HOLD)
	_tween.tween_property(_stack, "modulate:a", 0.0, OUT * 0.7) \
		.set_trans(Tween.TRANS_SINE)
	_tween.parallel().tween_property(_stack, "scale", Vector2(1.06, 1.06), OUT) \
		.set_trans(Tween.TRANS_SINE)
	# And shuts the way it opened. Cleans up after itself like every other effect in
	# the game: the banner is hidden, not merely transparent, so nothing about it is
	# left over the board between turns.
	_tween.parallel().tween_method(_set_open, 1.0, 0.0, OUT) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_close)


## Takes it off screen at once, wherever it had got to. For a match ending under
## an announcement — the result screen is not something to slide a banner over.
func withdraw() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_close()


func _close() -> void:
	_playing = false
	_set_open(0.0)
	_settle()


## Hands the question of whether this is on screen back to [HudStage], or answers
## it here when there is no stage — which is how [code]--hud[/code] builds one of
## these on its own and how every headless mode gets away with never having one.
func _settle() -> void:
	if _stage != null:
		_stage.refresh()
	else:
		visible = _playing


## How far the band is open, 0 to 1, as a pair of anchors rather than a scale.
## Anchors survive the window being resized mid-wipe; a captured width does not.
func _set_open(amount: float) -> void:
	var half := clampf(amount, 0.0, 1.0) * 0.5
	_open_one(_band, half)
	for edge in _edges:
		_open_one(edge, half)


static func _open_one(rect: ColorRect, half: float) -> void:
	rect.anchor_left = 0.5 - half
	rect.anchor_right = 0.5 + half


## The one thing about this widget that can be got wrong by retuning something
## else: a wipe longer than the beat it has to play inside. Checked by
## [code]--hud[/code] alongside the skin and the shaders.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	if HOLD <= 0.0:
		errors.append("%.2fs of wipe in a %.2fs turn beat — nothing is left to read it in" % [
			IN + OUT, MatchController.TURN_BEAT])
	return errors
