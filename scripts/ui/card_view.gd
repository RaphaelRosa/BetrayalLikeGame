## One card, laid out and readable: what it is, what it says, and what it does.
##
## Built in code and never from a scene, exactly like [PawnView] and [RoomView] —
## an event's body is a ladder of however many rungs that card was authored with,
## and a scene can only ever hold one shape. Purely presentational: it reads
## catalogs, it holds no state the simulation can see, and it can be built,
## measured and thrown away by the headless harness with no viewport at all.
##
## [b]A card is a fixed shape.[/b] [constant UiSkin.CARD_SIZE] and nothing else,
## because the frame behind it is scaled rather than 9-sliced — see the note in
## [UiSkin] about which frames are which. That is also the honest thing for a card:
## on a table a card does not grow to fit what is printed on it.
##
## [b]The three kinds are one layout.[/b] Kind, title, flavour, then what it DOES.
## Only the last part differs, and each of the three gets exactly the thing that
## matters about it:
## [codeblock]
##   event   the test, then the whole ladder, with the rung it came to lit
##   curse   the bite, then what carrying it is worth for the rest of the match
##   item    the charges, what spending one does, and what it is worth held
## [/codeblock]
## The event shows its WHOLE ladder rather than only the rung reached, which is
## the tabletop's own behaviour and the reason events are interesting: knowing
## what you missed by two is what makes the next roll of that trait mean anything.
class_name CardView
extends Control

## Rungs are laid out as their own rows so the reached one can be lit. Anything
## below this and a long ladder pushes the flavour text off the card; the
## catalogs are authored well inside it and [method authoring_errors] says so.
const MAX_RUNGS := 6

## What the card is showing.
var symbol: StringName = RoomSymbol.NONE
var card_id: StringName = &""

## Which rung is lit, or -1 for a card that has not been resolved. Only ever
## meaningful for an event.
var outcome_index: int = -1

var _body: VBoxContainer = null
var _rung_rows: Array[PanelContainer] = []
var _roll_label: Label = null


## Builds a whole card. Returns a card saying so rather than null for an id that
## is not in its catalog: an unknown card is a content bug, and a content bug that
## draws a card reading "unknown" is one somebody reports, where one that crashes
## the HUD mid-turn is one somebody rage-quits.
static func build(p_symbol: StringName, p_card_id: StringName) -> CardView:
	var card := CardView.new()
	card.symbol = p_symbol
	card.card_id = p_card_id
	card.name = "Card"
	card.custom_minimum_size = UiSkin.CARD_SIZE
	card.size = UiSkin.CARD_SIZE
	# A card is looked at, never clicked: dismissing is the stage's button, and a
	# card that swallowed board clicks would break the rule that the board is
	# always live. See the HUD's note on mouse_filter.
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card._build()
	return card


## How big a face-down card is drawn.
##
## About four tenths of a face-up one. Three go side by side and there is nothing
## on a back to READ — only a shape to point at — so the size that matters is the
## one a hand can hit, not the one an eye can parse. Bigger than this and three of
## them are a wall in front of the board rather than a hand held out towards you.
const BACK_SIZE := Vector2(196.0, 264.0)


## A card with its face down: the frame, the body, and the kind of deck it came
## off. Nothing else — which is the whole point.
##
## The KIND is shown and the card is not, and that is not a compromise. Every seat
## already knows what a room's corner said before the backs go down: the symbol is
## on the [RoomDef] and is content. Hiding it would be hiding something nobody was
## in doubt about, and it is what makes three backs a decision with stakes rather
## than three identical rectangles.
static func build_back(p_symbol: StringName) -> CardView:
	var card := CardView.new()
	card.symbol = p_symbol
	card.name = "Back"
	card.custom_minimum_size = BACK_SIZE
	card.size = BACK_SIZE
	# The stage wraps each of these in a button; the back itself is a picture.
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card._build_back()
	return card


func _build_back() -> void:
	var tint := UiSkin.symbol_colour(symbol)
	_add_ember(tint)

	var glyph := TextureRect.new()
	glyph.name = "Glyph"
	glyph.texture = UiSkin.symbol_icon(symbol)
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Inset hard: the glyph is the card's whole face and still must not touch the
	# frame, which on a back is the only other thing there is.
	var inset := BACK_SIZE.x * 0.30
	glyph.offset_left = inset
	glyph.offset_right = -inset
	glyph.offset_top = inset
	glyph.offset_bottom = -inset
	glyph.modulate = tint.darkened(0.35)
	add_child(glyph)

	var kind := Label.new()
	kind.name = "Kind"
	kind.text = RoomSymbol.display_name(symbol).to_upper()
	kind.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kind.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	# Clear of the frame's bottom bar, which is the thickest part of it. Set
	# against the card's own height so the gap survives the card being resized.
	kind.offset_top = -BACK_SIZE.y * 0.32
	kind.offset_bottom = -BACK_SIZE.y * 0.20
	kind.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kind.add_theme_color_override(&"font_color", tint)
	kind.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	add_child(kind)

	_add_frame(tint)


func _build() -> void:
	var tint := UiSkin.symbol_colour(symbol)
	_add_ember(tint)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad := UiSkin.CARD_PAD_CURSE if symbol == RoomSymbol.CURSE else UiSkin.CARD_PAD
	margin.add_theme_constant_override(&"margin_left", pad.x)
	margin.add_theme_constant_override(&"margin_top", pad.y)
	margin.add_theme_constant_override(&"margin_right", pad.z)
	margin.add_theme_constant_override(&"margin_bottom", pad.w)
	add_child(margin)

	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_theme_constant_override(&"separation", 8)
	margin.add_child(_body)

	_add_head(tint)
	_add_title(tint)
	_add_rule(tint)
	_add_flavour()
	_body.add_child(_spacer())

	match symbol:
		RoomSymbol.EVENT:
			_build_event(tint)
		RoomSymbol.CURSE:
			_build_curse(tint)
		RoomSymbol.ITEM:
			_build_item(tint)
		_:
			_add_line(tr("Nothing was in it."), UiSkin.INK_DIM, UiSkin.SIZE_BODY)

	_add_frame(tint)


#region The parts every card has

## The card itself: a rim, a body, and a frame, drawn in that order over one rect.
##
## The same three-layer draw [FramedPanel] makes, and for the same reason — a
## [Control] gets exactly one [StyleBox] and this needs three. Drawn rather than
## composed of child nodes, so it lands under every word on the card without any
## of it having to be a sibling that a container would try to lay out.
##
## [b]Nine-sliced, not scaled.[/b] An earlier version stretched a card-shaped frame
## sprite over the whole card, which distorted its ornament in proportion to how
## tall the card was and left an opening a sixth of the card wide on every side —
## a border thicker than the text it was framing. A slice keeps the ornament at its
## authored size in the corners and stretches only the thin bar between them, which
## is what a border is supposed to do.
func _draw() -> void:
	var tint := UiSkin.symbol_colour(symbol)
	var whole := Rect2(Vector2.ZERO, size)
	# A wash of the symbol's colour into near-black, so a curse card is a dark red
	# thing and an item card a dark green one before anything is read off it.
	var body := UiSkin.STONE_DEEP.lerp(tint.darkened(0.74), 0.6)
	body.a = 0.985
	draw_style_box(UiSkin.sliced(UiSkin.FRAME_TORN, tint.darkened(0.55), Vector4i.ZERO), whole)
	draw_style_box(UiSkin.sliced(UiSkin.FRAME_PARCHMENT, body, Vector4i.ZERO), whole.grow(-3.0))
	draw_style_box(UiSkin.sliced(UiSkin.FRAME_PANEL,
		tint.lerp(UiSkin.INK_BRIGHT, 0.3), Vector4i.ZERO), whole)


## Motes drifting up behind the text. Skipped without complaint when the shader is
## missing — see [method UiMotion.overlay].
func _add_ember(tint: Color) -> void:
	var motes := UiMotion.overlay(self, UiMotion.SHADER_EMBER)
	if motes == null:
		return
	motes.name = "Ember"
	motes.material.set_shader_parameter(&"tint", tint)
	# A curse card is not a place for sparkle. The strength is the one number that
	# says which of the three kinds you are looking at without a word being read.
	motes.material.set_shader_parameter(&"strength",
		0.16 if symbol == RoomSymbol.CURSE else 0.34)


## The skulls, and only on a curse.
##
## Hung outside the card by [constant UiSkin.CURSE_OVERHANG] rather than fitted
## inside it: the sprite's own opening sits about a tenth in from its edges, so
## growing the rect by that much puts the opening on the card's edge and leaves the
## skulls proud of two opposite corners — which is the whole reason this sprite was
## vendored. Last in the tree, so nothing is cropping it.
##
## Every other kind of card gets no extra frame at all. A curse is the one draw
## that costs the whole table something, and being the only card that looks
## different is how it says so from across a room.
func _add_frame(tint: Color) -> void:
	if symbol != RoomSymbol.CURSE:
		return
	var frame := TextureRect.new()
	frame.name = "Frame"
	frame.texture = UiSkin.icon(UiSkin.FRAME_CARD_CURSE)
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	# EXPAND_IGNORE_SIZE, and it is not cosmetic. A TextureRect's minimum size is
	# its TEXTURE's size by default, and Godot will not draw a Control smaller than
	# its minimum — so on anything smaller than the 320 px sprite this frame simply
	# refused to shrink, and three face-down cards came out wearing one enormous
	# frame between them.
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Off this card's own size, not the constant: a face-down card is smaller, and
	# an overhang measured against a face-up one would hang the skulls halfway
	# across its neighbour.
	var overhang := size * UiSkin.CURSE_OVERHANG
	frame.offset_left = -overhang.x
	frame.offset_top = -overhang.y
	frame.offset_right = overhang.x
	frame.offset_bottom = overhang.y
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.modulate = tint.lerp(UiSkin.INK_BRIGHT, 0.35)
	add_child(frame)


## The glyph and the word for what kind of card this is. Both, rather than one:
## the icon is what is recognised at a glance across a table and the word is what
## makes the icon learnable in the first place.
func _add_head(tint: Color) -> void:
	var head := HBoxContainer.new()
	head.name = "Head"
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override(&"separation", 8)

	var glyph := TextureRect.new()
	glyph.name = "Glyph"
	glyph.texture = UiSkin.symbol_icon(symbol)
	glyph.custom_minimum_size = Vector2(26, 26)
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.modulate = tint
	head.add_child(glyph)

	var kind := Label.new()
	kind.name = "Kind"
	kind.text = RoomSymbol.display_name(symbol).to_upper()
	kind.add_theme_color_override(&"font_color", tint)
	kind.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	kind.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(kind)
	_body.add_child(head)


func _add_title(tint: Color) -> void:
	var title := Label.new()
	title.name = "Title"
	title.text = _display_name()
	title.add_theme_color_override(&"font_color", tint.lerp(UiSkin.INK_BRIGHT, 0.55))
	title.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = UiSkin.CARD_TEXT_WIDTH
	_body.add_child(title)


## The card's own line of prose. Dim and small on purpose: it is the reason the
## card is worth reading and never the reason it is worth acting on, and a player
## deciding what to do next must be able to skip straight past it.
func _add_flavour() -> void:
	var blurb := _blurb()
	if blurb.is_empty():
		return
	var flavour := Label.new()
	flavour.name = "Flavour"
	flavour.text = blurb
	flavour.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	flavour.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	flavour.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flavour.custom_minimum_size.x = UiSkin.CARD_TEXT_WIDTH
	_body.add_child(flavour)


## A hairline in the card's colour. A [Panel] rather than an [HSeparator] because
## a separator's thickness is a theme constant and this one wants to be one pixel
## whatever the theme says.
func _add_rule(tint: Color) -> void:
	var rule := Panel.new()
	rule.name = "Rule"
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var faded := tint
	faded.a = 0.4
	rule.add_theme_stylebox_override(&"panel", UiSkin.flat(faded, 0))
	_body.add_child(rule)

#endregion


#region What the card does

## An event is a test and a ladder.
##
## The test line first, because it is what a player can still do something about —
## a satchel is spent before the dice, never after. Then every rung, lowest first,
## so the ladder is read the way it is climbed.
func _build_event(tint: Color) -> void:
	var def := EventCatalog.get_def(card_id)
	if def == null:
		_add_line(tr("This card is not in the deck it came from."), UiSkin.BLOOD, UiSkin.SIZE_SMALL)
		return

	if def.rolls():
		var test := HBoxContainer.new()
		test.name = "Test"
		test.mouse_filter = Control.MOUSE_FILTER_IGNORE
		test.add_theme_constant_override(&"separation", 6)

		var glyph := TextureRect.new()
		glyph.texture = UiSkin.trait_icon(def.trait_id)
		glyph.custom_minimum_size = Vector2(20, 20)
		glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glyph.modulate = tint
		test.add_child(glyph)

		var says := Label.new()
		says.name = "Test"
		says.text = tr("%s, for %s") % [Traits.display_name(def.trait_id),
			ItemCatalog.roll_display_name(def.situation)]
		says.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
		says.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		test.add_child(says)
		_body.add_child(test)
	else:
		_add_line(tr("No roll. It simply happens."), UiSkin.INK_DIM, UiSkin.SIZE_SMALL)

	# The dice actually thrown, filled in by [method show_roll] when they land.
	# Built empty rather than added later so the card does not change height under
	# the player between being drawn and being resolved.
	_roll_label = _add_line("", tint, UiSkin.SIZE_SMALL)
	_body.add_child(_spacer(4))

	for i in def.outcomes.size():
		var row := _build_rung(def, i, tint)
		_rung_rows.append(row)
		_body.add_child(row)
	_light_rung()


## Width of the "3+" gutter every rung's text is indented past.
const RUNG_GUTTER := 36


## One rung: the total it needs, what happens, and what that costs or pays.
##
## Two lines, not one. A rung's text and its payoff on the same row would be two
## things competing for one width — and since neither is bounded (an event's text
## is authored prose and a payoff can name three traits), the row that lost would
## be the one that overflowed the card. Stacked, each gets the whole width and the
## card's height is the only thing that has to be checked, which [code]--hud[/code]
## does for every card in the deck.
func _build_rung(def: EventDef, index: int, tint: Color) -> PanelContainer:
	var step := def.outcome(index)
	var row := PanelContainer.new()
	row.name = "Rung%d" % index
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override(&"separation", 1)
	row.add_child(stack)

	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 8)
	stack.add_child(line)

	var at := Label.new()
	at.name = "At"
	at.text = "%d+" % int(step.get("at", 0))
	at.custom_minimum_size = Vector2(RUNG_GUTTER - 8, 0)
	at.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	at.add_theme_color_override(&"font_color", tint)
	at.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	line.add_child(at)

	var text := Label.new()
	text.name = "Text"
	text.text = String(step.get("text", ""))
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = UiSkin.CARD_TEXT_WIDTH - RUNG_GUTTER
	text.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	line.add_child(text)

	var payoff := describe_outcome(step)
	if not payoff.is_empty():
		var paid := Label.new()
		paid.name = "Payoff"
		# Indented to line up under the text rather than under the gutter, so the
		# rung reads as one thing with a consequence and not as two rows.
		paid.text = "%s%s" % ["      ", payoff]
		paid.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		paid.custom_minimum_size.x = UiSkin.CARD_TEXT_WIDTH
		paid.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		# One colour for the whole payoff, decided by whether the rung is on
		# balance a good one — mixing green and red inside one short line reads as
		# noise at this size.
		paid.add_theme_color_override(&"font_color", _payoff_colour(step))
		stack.add_child(paid)
	return row


## A curse is a bargain and a clock. Both halves, in that order, because the bite
## has already happened by the time this is on screen and the modifiers have not.
func _build_curse(tint: Color) -> void:
	var def := CurseCatalog.get_def(card_id)
	if def == null:
		_add_line(tr("This card is not in the deck it came from."), UiSkin.BLOOD, UiSkin.SIZE_SMALL)
		return

	if def.bites():
		_add_heading(tr("It takes, once"))
		_add_shift_row(def.bite_trait(), -def.bite_steps())
	_body.add_child(_spacer(6))

	_add_heading(tr("And keeps taking"))
	if def.modifiers.is_empty():
		_add_line(tr("Nothing you can use."), UiSkin.INK_DIM, UiSkin.SIZE_SMALL)
	else:
		for roll: StringName in def.modifiers:
			_add_modifier_row(roll, def.modifiers[roll])
	_body.add_child(_spacer(6))

	# The clock. Shown ON the card rather than only in the header because this is
	# the moment it moved, and a number that changes off screen is a number nobody
	# connects to the thing that changed it.
	_add_heading(tr("And it is not yours alone"))
	_add_line(tr("There is no putting one of these down."), UiSkin.INK_DIM, UiSkin.SIZE_SMALL)
	_add_line(tr("Every curse drawn raises what the roll must beat."),
		tint.lerp(UiSkin.INK, 0.4), UiSkin.SIZE_SMALL)


## An item is charges, a verb and a bonus, and it may be any two of the three.
func _build_item(tint: Color) -> void:
	var def := ItemCatalog.get_def(card_id)
	if def == null:
		_add_line(tr("This card is not in the pool it came from."), UiSkin.BLOOD, UiSkin.SIZE_SMALL)
		return

	if def.is_usable():
		_add_heading(tr("Spend a charge"))
		_add_line(ItemEffects.describe(def.effect, def.effect_args),
			UiSkin.INK_BRIGHT, UiSkin.SIZE_BODY)
		_add_line(tr("∞ uses") if def.is_unlimited() else
			(tr("One use, then it is gone") if def.uses == 1 else tr("%d uses") % def.uses),
			UiSkin.INK_DIM, UiSkin.SIZE_SMALL)
		_body.add_child(_spacer(6))

	if def.modifiers.is_empty():
		if not def.is_usable():
			_add_line(tr("It does nothing at all."), UiSkin.BLOOD, UiSkin.SIZE_SMALL)
	else:
		_add_heading(tr("While it is on you"))
		for roll: StringName in def.modifiers:
			_add_modifier_row(roll, def.modifiers[roll])
		_body.add_child(_spacer(4))
		# The one thing about a modifier a player has to be told, because the die
		# is 0 0 1 1 2 2 and "+1 combat" would otherwise read as a point.
		_add_line(tr("A modifier is a die, not a point."), UiSkin.INK_FAINT, UiSkin.SIZE_SMALL)

	if not def.modifiers.is_empty() or def.is_usable():
		_body.add_child(_spacer())
		_add_line(tr("Take it, and it costs an action."), UiSkin.INK_FAINT, UiSkin.SIZE_SMALL)

#endregion


#region Resolution
# An event is shown twice: once as a test with nothing lit, and again once the
# dice are in. Updated in place rather than rebuilt, so the card does not blink.

## Lights the rung the roll came to. Anything out of range simply lights nothing,
## which is also what -1 means, so a card that never resolved and one that
## resolved to nonsense look the same rather than crashing differently.
func mark_outcome(index: int) -> void:
	outcome_index = index
	_light_rung()


func _light_rung() -> void:
	for i in _rung_rows.size():
		var row := _rung_rows[i]
		var lit := i == outcome_index
		var tint := UiSkin.symbol_colour(symbol)
		if lit:
			var wash := tint
			wash.a = 0.20
			row.add_theme_stylebox_override(&"panel", UiSkin.flat(wash, 3, 4))
		else:
			row.add_theme_stylebox_override(&"panel", UiSkin.flat(Color(0, 0, 0, 0), 0, 4))
		# Unreached rungs are dimmed rather than hidden. What you MISSED is half of
		# what an event told you, and it is the half that changes the next decision.
		row.modulate = Color.WHITE if lit or outcome_index < 0 else Color(1, 1, 1, 0.42)


## The faces that were thrown for this card, once they land. Faces rather than a
## total, for the same reason [MatchController] broadcasts faces: the total is a
## conclusion and the dice are the evidence.
##
## A null [param roll] blanks the line, and blanking is not a corner case — it is
## the state a card spends its first seconds in. The dice are thrown by hand now
## ([CardStage]), so between the card arriving and somebody pressing the button
## there is no roll to show, and the LAST one made (some other seat's score roll,
## most likely) must not be printed under this card's test as though it were it.
func show_roll(roll: TraitRoll) -> void:
	if _roll_label == null:
		return
	# [method Dice.describe] already ends in "= n" — appending the total again gave
	# "0+1+1+0 = 2 = 2".
	_roll_label.text = "" if roll == null else Dice.describe(roll.faces)


## Whether this card is still waiting on its dice. The stage uses it to decide
## whether a card can be dismissed yet — an event whose roll has not landed is a
## card that is not finished being a card.
func is_resolved() -> bool:
	if symbol != RoomSymbol.EVENT:
		return true
	return outcome_index >= 0

#endregion


#region Little pieces

func _add_heading(text: String) -> Label:
	var made := Label.new()
	made.text = text.to_upper()
	made.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
	made.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_body.add_child(made)
	return made


func _add_line(text: String, tint: Color, size: int) -> Label:
	var made := Label.new()
	made.text = text
	made.add_theme_color_override(&"font_color", tint)
	made.add_theme_font_size_override(&"font_size", size)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.custom_minimum_size.x = UiSkin.CARD_TEXT_WIDTH
	_body.add_child(made)
	return made


## One trait moving, with its icon. Icon and word both, for the same reason the
## head has both.
func _add_shift_row(trait_id: StringName, delta: int) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 6)

	var glyph := TextureRect.new()
	glyph.texture = UiSkin.trait_icon(trait_id)
	glyph.custom_minimum_size = Vector2(20, 20)
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.modulate = UiSkin.delta_colour(delta)
	row.add_child(glyph)

	var says := Label.new()
	says.text = "%+d %s" % [delta, Traits.display_name(trait_id)]
	says.add_theme_color_override(&"font_color", UiSkin.delta_colour(delta))
	says.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(says)
	_body.add_child(row)


## One roll modifier. No icon: a situation is not a trait and must not be dressed
## as one — see the note in [Traits] about keeping the two vocabularies apart.
func _add_modifier_row(roll: StringName, amount: int) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 8)

	var value := Label.new()
	value.text = "%+d" % amount
	value.custom_minimum_size = Vector2(28, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_color_override(&"font_color", UiSkin.delta_colour(amount))
	row.add_child(value)

	var says := Label.new()
	says.text = "%s %s" % [tr("die on") if absi(amount) == 1 else tr("dice on"),
		ItemCatalog.roll_display_name(roll)]
	says.add_theme_color_override(&"font_color", UiSkin.INK)
	row.add_child(says)
	_body.add_child(row)


func _spacer(height: int = 10) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


## Whether a rung is, on balance, worth landing on. Used for one colour across the
## whole payoff — an item found outweighs a point lost, because the point comes
## back and the item does not.
static func _payoff_colour(step: Dictionary) -> Color:
	if bool(step.get("item", false)):
		return UiSkin.VERDIGRIS
	var net := 0
	for shift in EventDef.shifts_of(step):
		net += int(shift[1])
	return UiSkin.delta_colour(net)


## What a rung pays, in the compact form a card is printed in. Shared with the
## HUD's log line, and static so the harness can check every card in every catalog
## without building a single node.
static func describe_outcome(step: Dictionary) -> String:
	var parts: PackedStringArray = []
	for shift in EventDef.shifts_of(step):
		parts.append("%+d %s" % [int(shift[1]), Traits.display_name(shift[0])])
	if bool(step.get("item", false)):
		# Static, so no Object.tr() — the TranslationServer is the same lookup.
		parts.append(TranslationServer.translate("and something to carry"))
	return "  ".join(parts)


func _display_name() -> String:
	match symbol:
		RoomSymbol.EVENT:
			return EventCatalog.display_name(card_id)
		RoomSymbol.CURSE:
			return CurseCatalog.display_name(card_id)
		RoomSymbol.ITEM:
			return ItemCatalog.display_name(card_id)
	return tr("Nothing")


func _blurb() -> String:
	match symbol:
		RoomSymbol.EVENT:
			var event := EventCatalog.get_def(card_id)
			return event.blurb if event != null else ""
		RoomSymbol.CURSE:
			var curse := CurseCatalog.get_def(card_id)
			return curse.blurb if curse != null else ""
		RoomSymbol.ITEM:
			var item := ItemCatalog.get_def(card_id)
			return item.blurb if item != null else ""
	return ""

#endregion


## Authoring check, run by the [code]--hud[/code] harness against every card in
## every catalog. Everything here is content that is legal by the simulation's
## rules and still cannot be PRINTED — a card the rules are happy with and the
## table cannot read is a card nobody finds until it turns up in a match.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	for def in EventCatalog.all():
		if def.outcomes.size() > MAX_RUNGS:
			errors.append("event %s has %d rungs; a card holds %d" % [
				def.id, def.outcomes.size(), MAX_RUNGS])
		for i in def.outcomes.size():
			var step: Dictionary = def.outcomes[i]
			if String(step.get("text", "")).length() > 64:
				errors.append("event %s rung %d is %d characters; a rung is one line" % [
					def.id, i, String(step["text"]).length()])
	for def in CurseCatalog.all():
		if def.blurb.is_empty():
			errors.append("curse %s has no flavour text; every card says something" % def.id)
	for def in ItemCatalog.all():
		if def.blurb.is_empty():
			errors.append("item %s has no flavour text; every card says something" % def.id)
		if def.is_usable() and not ItemEffects.is_known(def.effect):
			errors.append("item %s cannot describe its effect %s" % [def.id, def.effect])
	return errors
