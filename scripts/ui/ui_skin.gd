## What the game looks like: the vendored sprites, the palette, and the [Theme]
## every screen wears.
##
## Plain [RefCounted] used as a namespace ([code]UiSkin.theme()[/code]), exactly
## like [BoardConfig] and [Traits]. Not an autoload, so a headless harness can ask
## it questions without a rendering server having been started for it.
##
## [b]This is the only script that names a file under
## [code]assets/ui/[/code].[/b] Everything else asks for a ROLE — a panel, a card,
## the Might icon — and gets whatever sprite is currently behind it. That is what
## makes swapping the art a one-line change here rather than a search across every
## scene, and it is what lets [code]--hud[/code] check the whole set in one pass:
## walk [method every_path], load each one, report the ones that are gone.
##
## [b]Frames come in two kinds and they are not interchangeable.[/b]
## [codeblock]
##   sliced   panel, panel_fill, slot, button, torn, parchment   any size
##   scaled   card_curse, banner, vignette                       one fixed shape
## [/codeblock]
## A 9-slice keeps its corners at their authored size and stretches only the thin
## bar between them, which is what a border is for. It is the wrong tool for
## anything whose ornament sits in the MIDDLE of an edge or in only TWO corners —
## the banner's wings would smear into ribbons and the curse frame's two skulls
## would become four. Those are drawn whole, at a size the call site fixes, and
## their absence from [constant SLICE] is what says which is which.
##
## [b]The palette is small on purpose.[/b] Four inks and four accents. A colour
## that cannot be named after the thing it means is a colour that will be used for
## two different things and then changed for one of them.
class_name UiSkin
extends RefCounted

#region Sprites
# Roles, never pack names. See assets/ui/README.md for what is behind each one.

const DIR := "res://assets/ui/dark_fantasy/"

const FRAME_PANEL := DIR + "frames/panel.png"
const FRAME_PANEL_FILL := DIR + "frames/panel_fill.png"
## The skulled frame, and the ONLY thing that separates a curse card from the
## other two before a word of it is read. Scaled and hung PROUD of the card rather
## than 9-sliced: its ornament is two skulls at opposite corners, and a slice would
## put one of them in every corner.
const FRAME_CARD_CURSE := DIR + "frames/card_curse.png"
const FRAME_SLOT := DIR + "frames/slot.png"
const FRAME_SLOT_FILL := DIR + "frames/slot_fill.png"
## The plate a button is. Its own bevelled, cut-cornered shape and no ornament on
## top of it: the pack's matching frame is drawn round the OUTSIDE of a bar and put
## its spikes exactly where a two-word label goes. A button is the one control that
## is mostly text, and ornament that competes with the text loses.
const FRAME_BUTTON := DIR + "frames/button.png"
const FRAME_BANNER := DIR + "frames/banner.png"
## A solid torn-edged rectangle. The FILL behind every panel, so a panel has a
## hand-cut edge rather than the four right angles a [StyleBoxFlat] would give it.
const FRAME_PARCHMENT := DIR + "frames/parchment.png"
## The same torn shape as an outline. Drawn a few pixels PROUD of the fill, which
## is what turns two flat shapes into a card with a rim.
const FRAME_TORN := DIR + "frames/torn.png"
const FRAME_VIGNETTE := DIR + "frames/vignette.png"

const ICON_SATCHEL := DIR + "icons/satchel.png"
const ICON_SKULL := DIR + "icons/skull.png"
const ICON_CANCEL := DIR + "icons/cancel.png"
const ICON_SHEET := DIR + "icons/sheet.png"
const ICON_LOG := DIR + "icons/log.png"
const ICON_ROTATE := DIR + "icons/rotate.png"
const ICON_EXIT := DIR + "icons/exit.png"

## Keyed by [constant Traits.ALL]. A dictionary rather than four constants so
## [method trait_icon] cannot fall out of step with [Traits] without
## [method authoring_errors] noticing.
const TRAIT_ICONS: Dictionary[StringName, String] = {
	&"might": DIR + "icons/trait_might.png",
	&"speed": DIR + "icons/trait_speed.png",
	&"wits": DIR + "icons/trait_wits.png",
	&"nerve": DIR + "icons/trait_nerve.png",
}

## Keyed by [constant RoomSymbol.ALL]. Same contract as [constant TRAIT_ICONS].
const SYMBOL_ICONS: Dictionary[StringName, String] = {
	&"event": DIR + "icons/symbol_event.png",
	&"curse": DIR + "icons/symbol_curse.png",
	&"item": DIR + "icons/symbol_item.png",
	&"boon": DIR + "icons/symbol_boon.png",
}

## The turn verbs. Keyed by the string the button says, because the HUD's
## [code]Action[/code] enum is local to that script and has no business being
## imported here — a skin that knows what an action IS is a skin that has to
## change when the rules do.
const VERB_ICONS: Dictionary[StringName, String] = {
	&"move": DIR + "icons/verb_move.png",
	&"door": DIR + "icons/verb_door.png",
	&"end_turn": DIR + "icons/verb_end_turn.png",
}

#endregion


#region Palette
# Named after what they MEAN, never after what they look like. "gold" would have
# to be renamed the day the accent stops being gold; "ink_bright" would not.

## Page colours: the stone the interface is cut out of.
const STONE_DEEP := Color(0.055, 0.052, 0.066, 0.94)
const STONE := Color(0.11, 0.105, 0.125, 0.96)
const STONE_LIT := Color(0.19, 0.185, 0.21, 0.98)

## Text. Four weights and no more — anything needing a fifth is trying to say
## something a colour cannot.
const INK_BRIGHT := Color(0.96, 0.94, 0.88)
const INK := Color(0.80, 0.79, 0.75)
const INK_DIM := Color(0.58, 0.57, 0.56)
const INK_FAINT := Color(0.40, 0.40, 0.42)

## The accents, one meaning each.
const GILT := Color(0.86, 0.72, 0.38)      ## Yours, live, chosen.
const BLOOD := Color(0.80, 0.28, 0.26)     ## Costs you something. Curses.
const VERDIGRIS := Color(0.42, 0.76, 0.62)  ## Pays you something. Items, healing.
const DREAD := Color(0.62, 0.44, 0.82)     ## The dungeon's own colour.

## What a symbol is worth, in ink. The card frame, its glyph and its title all
## take this, which is what makes a curse readable across a room before a word of
## it has been.
static func symbol_colour(symbol: StringName) -> Color:
	match symbol:
		RoomSymbol.EVENT:
			return GILT
		RoomSymbol.CURSE:
			return BLOOD
		RoomSymbol.ITEM:
			return VERDIGRIS
		RoomSymbol.BOON:
			# The same ink as items on purpose: both PAY you, and a boon never
			# reaches a card, so the two are never side by side to confuse.
			return VERDIGRIS
	return INK_DIM


## What a trait shift is worth, in ink. Healing and damage are the same call in
## the simulation and must never be the same colour on screen.
static func delta_colour(delta: int) -> Color:
	if delta > 0:
		return VERDIGRIS
	if delta < 0:
		return BLOOD
	return INK_DIM

#endregion


#region Slicing
# Measured against each sprite at the size it is vendored at, and part of the
# asset rather than a tuning knob — see assets/ui/README.md rule 4. A margin that
# cuts through ornament stretches the ornament.

## Left, top, right, bottom, in texture pixels. Only the SLICED frames are here;
## a scaled frame has no margins by definition, and its absence from this table
## is what says so.
##
## [b]A margin is also a minimum size.[/b] A 9-slice cannot draw its corners
## smaller than they are, so a frame with 56 px corners cannot be put round
## anything shorter than 112 px — which is the whole reason [FramedPanel] has two
## weights rather than one. The numbers are measured off the sprite; the
## consequences are listed beside them so nobody has to re-derive them at a
## layout that has mysteriously inflated.
const SLICE: Dictionary[String, Vector4i] = {
	FRAME_PANEL: Vector4i(56, 56, 56, 56),          # min 112 × 112
	FRAME_PANEL_FILL: Vector4i(60, 60, 60, 60),     # a soft fill; nothing to cut
	FRAME_SLOT: Vector4i(34, 34, 34, 34),           # min 68 × 68
	FRAME_SLOT_FILL: Vector4i(30, 30, 30, 30),
	FRAME_BUTTON: Vector4i(26, 12, 26, 12),         # min 52 × 24
	FRAME_TORN: Vector4i(12, 12, 12, 12),           # min 24 × 24
	FRAME_PARCHMENT: Vector4i(70, 70, 70, 70),
}

## Sentinel for [method sliced]: pad the contents by the frame's own thickness.
## Not a legal margin, so it cannot collide with one a caller meant.
const SAME_AS_FRAME := Vector4i(-1, -1, -1, -1)

## How big a card is drawn. A constant rather than a size the content works out,
## because a card is a shape: on a table one does not grow to fit what is printed
## on it, and [code]--hud[/code] measures every card in every deck against this.
## [b]Big.[/b] A card is the thing the whole table stops for, and at 400 × 540 it
## was a postcard in the corner of a 1280 × 800 window with the board still
## competing for the eye. This is a hand of cards on a table, not an inventory
## tooltip — see also [constant CardView.BACK_SIZE], which grew with it.
##
## The ceiling is the window: [CardStage] hangs it from the vertical centre with
## room for the dismiss row under it, so a card much taller than this runs off the
## bottom of a short screen.
const CARD_SIZE := Vector2(452.0, 610.0)

## What a satchel or floor slot is padded by. The slot frame's corners are 34 px
## (see [constant SLICE]) and this clears them, so an item's name is set inside the
## recess rather than across its rim.
const SLOT_PAD := Vector4i(26, 14, 26, 14)

## How far inside a card its printing sits — clear of the panel frame's bar and of
## the part of its corner ornament that turns inwards.
const CARD_PAD := Vector4i(42, 40, 42, 44)

## The same, for the one card that wears a second frame.
##
## A curse card has the skulled frame hung over it as well ([constant
## FRAME_CARD_CURSE]), and that sprite's top bar reaches further into the card than
## the panel frame's does — far enough to sit across the word CURSE. Only the top
## differs: the sides are left alone so a curse card's text is the same width as
## every other card's, which is what keeps [constant CARD_TEXT_WIDTH] one number.
const CARD_PAD_CURSE := Vector4i(42, 68, 42, 44)

## How far the skull frame hangs OUTSIDE a curse card, as a fraction of the card.
## Its own opening sits about a tenth in from its edges, so growing the rect by
## that much puts the opening on the card's edge and the skulls off its corners.
const CURSE_OVERHANG := 0.11

## The width a card's text actually gets. Every wrapping label on a card is given
## this as a minimum width, and that is not cosmetic: a [Label] set to wrap reports
## a one-line minimum height until it knows how wide it will be, so without this
## the [code]--hud[/code] fit check would measure every card as fitting and every
## long one would still overflow on screen.
const CARD_TEXT_WIDTH := CARD_SIZE.x - CARD_PAD.x - CARD_PAD.z

#endregion


#region Building blocks
# Every style the game uses comes from one of these. Call sites pick a role and
# a tint; nobody else constructs a StyleBox.

## A 9-slice out of one of the [constant SLICE] frames.
##
## [param tint] multiplies the sprite, which is the whole trick behind the white
## masks in [code]assets/ui/[/code]: one frame becomes a gold event card and a red
## curse card with no second copy of it. See the README's rule 3.
## [param content] is the padding between the frame and whatever is inside it, and
## defaults to [constant SAME_AS_FRAME] — the ornament's own thickness, because
## text set flush against a frame reads as text that has escaped it. Pass
## [code]Vector4i.ZERO[/code] for none at all; a caller that owns its own margins
## (every [FramedPanel] does) must, or it pays for them twice.
static func sliced(path: String, tint: Color = Color.WHITE,
		content: Vector4i = SAME_AS_FRAME) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = _texture(path)
	box.modulate_color = tint
	var margins: Vector4i = SLICE.get(path, Vector4i.ZERO)
	box.set_texture_margin(SIDE_LEFT, margins.x)
	box.set_texture_margin(SIDE_TOP, margins.y)
	box.set_texture_margin(SIDE_RIGHT, margins.z)
	box.set_texture_margin(SIDE_BOTTOM, margins.w)
	var pad := margins if content == SAME_AS_FRAME else content
	box.set_content_margin(SIDE_LEFT, pad.x)
	box.set_content_margin(SIDE_TOP, pad.y)
	box.set_content_margin(SIDE_RIGHT, pad.z)
	box.set_content_margin(SIDE_BOTTOM, pad.w)
	return box


## Flat colour with rounded corners. For the small stuff a frame would shout at:
## a trait pip, a track's groove, a row of dice.
static func flat(tint: Color, radius: int = 3, pad: int = 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = tint
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(pad)
	return box


## A fill and a border over one rect is [FramedPanel]'s job, not a helper's — see
## the note at the top of that file.


## An icon, tinted. Returns null for an unknown role rather than erroring: a
## missing icon must degrade to a button with only words on it, never to a crash
## in the middle of somebody's turn.
static func icon(path: String) -> Texture2D:
	return _texture(path)


static func trait_icon(trait_id: StringName) -> Texture2D:
	return _texture(String(TRAIT_ICONS.get(trait_id, "")))


static func symbol_icon(symbol: StringName) -> Texture2D:
	return _texture(String(SYMBOL_ICONS.get(symbol, "")))


static func verb_icon(verb: StringName) -> Texture2D:
	return _texture(String(VERB_ICONS.get(verb, "")))


## The language flags, drawn in code rather than vendored — the same line
## [DiceView] walks for its pip faces: no pack ships one, and a flag is geometry
## with a fixed meaning, not art direction. Keyed by [constant Locale.ALL].
## Deliberately NOT in [method icon_paths]: those icons carry game vocabulary the
## interface has to teach; a flag teaches itself.
static var _flags: Dictionary[StringName, Texture2D] = {}

const _FLAG_SIZE := Vector2i(60, 42)


static func flag_icon(locale: StringName) -> Texture2D:
	if _flags.has(locale):
		return _flags[locale]
	var image := Image.create(_FLAG_SIZE.x, _FLAG_SIZE.y, false, Image.FORMAT_RGBA8)
	match locale:
		&"pt_BR":
			_draw_flag_brazil(image)
		&"en":
			_draw_flag_us(image)
		_:
			return null
	_frame_flag(image)
	var texture := ImageTexture.create_from_image(image)
	_flags[locale] = texture
	return texture


## Green field, yellow lozenge, blue disc. The lozenge is the taxicab ellipse
## [code]|dx|/a + |dy|/b <= 1[/code]; nothing here needs to be truer to the
## original than "read as Brazil at a glance".
static func _draw_flag_brazil(image: Image) -> void:
	var w := image.get_width()
	var h := image.get_height()
	var centre := Vector2((w - 1) / 2.0, (h - 1) / 2.0)
	var lozenge := Vector2(centre.x - 5.0, centre.y - 4.0)
	var radius := h * 0.21
	for y in h:
		for x in w:
			var d := Vector2(absf(x - centre.x), absf(y - centre.y))
			var colour := Color(0.0, 0.61, 0.23)
			if d.x / lozenge.x + d.y / lozenge.y <= 1.0:
				colour = Color(1.0, 0.87, 0.0)
			if Vector2(x - centre.x, y - centre.y).length() <= radius:
				colour = Color(0.0, 0.15, 0.46)
			image.set_pixel(x, y, colour)


## Thirteen stripes and a starred canton. The stars are single lit pixels on an
## offset grid — at sixty pixels wide that is what a star field IS.
static func _draw_flag_us(image: Image) -> void:
	var w := image.get_width()
	var h := image.get_height()
	var stripe := h / 13.0
	var canton := Vector2i(int(w * 0.4), int(ceilf(stripe * 7.0)))
	for y in h:
		for x in w:
			var colour := Color(0.7, 0.13, 0.2) if int(y / stripe) % 2 == 0 else Color.WHITE
			if x < canton.x and y < canton.y:
				colour = Color(0.23, 0.23, 0.43)
			image.set_pixel(x, y, colour)
	for row in 5:
		var offset := 3 if row % 2 == 0 else 5
		for star_x in range(offset, canton.x - 1, 5):
			var star_y := 2 + row * 4
			if star_y < canton.y - 1:
				image.set_pixel(star_x, star_y, Color.WHITE)


## A one-pixel rim, so a flag holds its shape against whatever it is drawn on —
## white stripes on a parchment panel otherwise bleed straight into it.
static func _frame_flag(image: Image) -> void:
	var rim := Color(0.08, 0.08, 0.1)
	var w := image.get_width()
	var h := image.get_height()
	for x in w:
		image.set_pixel(x, 0, rim)
		image.set_pixel(x, h - 1, rim)
	for y in h:
		image.set_pixel(0, y, rim)
		image.set_pixel(w - 1, y, rim)

#endregion


#region The theme
# One Theme, built once, worn by every root Control. Godot propagates a theme
# down the tree, so setting it on the HUD root and each menu root is the whole of
# the wiring — no per-node overrides for anything the theme already says.

## Font sizes. Named for the job rather than the number, so "make everything one
## step bigger" is four edits here and none anywhere else.
const SIZE_TITLE := 34
const SIZE_HEADING := 22
const SIZE_BODY := 16
const SIZE_SMALL := 13

static var _theme: Theme = null
static var _textures: Dictionary[String, Texture2D] = {}


## The theme, built on first ask and kept. Never built at load time: a
## [code]const[/code] cannot hold one, and a static initialiser would drag every
## sprite in the set into a headless process that is only here to check the board.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var built := Theme.new()
	built.default_font_size = SIZE_BODY

	_style_buttons(built)
	_style_panels(built)
	_style_labels(built)
	built.set_constant(&"separation", &"HBoxContainer", 10)
	built.set_constant(&"separation", &"VBoxContainer", 8)

	_theme = built
	return _theme


## The plate under a button, per state. The sprite is a near-white mask (221 grey),
## so these are read straight off the palette and multiply down.
const PLATE := Color(0.27, 0.26, 0.31, 0.98)
const PLATE_HOVER := Color(0.50, 0.42, 0.24, 1.0)
const PLATE_PRESSED := Color(0.68, 0.56, 0.30, 1.0)
const PLATE_DISABLED := Color(0.13, 0.13, 0.15, 0.85)


## A button is a plate with a light behind it. Four states and each says one
## thing: normal is a plate, hover warms it, pressed lights it, disabled drains
## the colour out rather than hiding the button — an option you cannot take right
## now is worth knowing about, which is why the HUD greys rather than hides.
static func _style_buttons(built: Theme) -> void:
	# Content margins, not the frame's. The plate's slice margins are 26 px and
	# exist to keep its pointed ends from stretching; the padding has to clear
	# those ends, because the plate is a cut-cornered bar and anything set closer
	# than its corner is set on a slope. An icon is what shows this up first — it
	# has no descender or side-bearing to hide behind.
	# 26 of this is the plate's own cut corner — the slice margin above — and the
	# rest is the gap between that corner and whatever the button says. Padding
	# equal to the corner puts an icon flush against the slope, which reads as an
	# icon that has fallen off the edge of its own button.
	#
	# The vertical was 10 and the words sat hard against the plate's top and bottom
	# edges — a bar with text wedged into it rather than text set on a bar. 18 is
	# enough to see the plate above and below the line, which is what makes a button
	# read as a raised thing rather than as a coloured rectangle behind a word.
	const PAD := Vector4i(38, 18, 38, 18)
	built.set_stylebox(&"normal", &"Button", sliced(FRAME_BUTTON, PLATE, PAD))
	built.set_stylebox(&"hover", &"Button", sliced(FRAME_BUTTON, PLATE_HOVER, PAD))
	built.set_stylebox(&"pressed", &"Button", sliced(FRAME_BUTTON, PLATE_PRESSED, PAD))
	built.set_stylebox(&"focus", &"Button", sliced(FRAME_BUTTON, PLATE_HOVER, PAD))
	built.set_stylebox(&"disabled", &"Button", sliced(FRAME_BUTTON, PLATE_DISABLED, PAD))

	# An OptionButton is not a Button as far as a Theme is concerned — it has its
	# own stylebox entries, and a theme that only dresses Button leaves it wearing
	# Godot's default. Same plate, plus room on the right for the arrow it draws
	# itself.
	const DROP_PAD := Vector4i(38, 18, 54, 18)
	built.set_stylebox(&"normal", &"OptionButton", sliced(FRAME_BUTTON, PLATE, DROP_PAD))
	built.set_stylebox(&"hover", &"OptionButton", sliced(FRAME_BUTTON, PLATE_HOVER, DROP_PAD))
	built.set_stylebox(&"pressed", &"OptionButton", sliced(FRAME_BUTTON, PLATE_PRESSED, DROP_PAD))
	built.set_stylebox(&"focus", &"OptionButton", sliced(FRAME_BUTTON, PLATE_HOVER, DROP_PAD))
	built.set_stylebox(&"disabled", &"OptionButton", sliced(FRAME_BUTTON, PLATE_DISABLED, DROP_PAD))
	built.set_constant(&"arrow_margin", &"OptionButton", 16)
	built.set_color(&"font_color", &"Button", INK_BRIGHT)
	built.set_color(&"font_hover_color", &"Button", GILT.lightened(0.35))
	built.set_color(&"font_pressed_color", &"Button", GILT.lightened(0.5))
	built.set_color(&"font_focus_color", &"Button", INK_BRIGHT)
	built.set_color(&"font_disabled_color", &"Button", INK_FAINT)
	built.set_color(&"icon_normal_color", &"Button", INK)
	built.set_color(&"icon_hover_color", &"Button", GILT.lightened(0.3))
	built.set_color(&"icon_pressed_color", &"Button", GILT.lightened(0.45))
	built.set_color(&"icon_disabled_color", &"Button", INK_FAINT)
	built.set_constant(&"h_separation", &"Button", 8)
	built.set_constant(&"icon_max_width", &"Button", 22)
	built.set_font_size(&"font_size", &"Button", SIZE_BODY)

	built.set_color(&"font_color", &"Button", INK_BRIGHT)


static func _style_panels(built: Theme) -> void:
	built.set_stylebox(&"panel", &"Panel", sliced(FRAME_PANEL_FILL, STONE))
	built.set_stylebox(&"panel", &"PanelContainer", sliced(FRAME_PANEL_FILL, STONE))
	built.set_stylebox(&"panel", &"PopupPanel", sliced(FRAME_PANEL_FILL, STONE_DEEP))
	# Flat, not a frame. A text field is a hole you type into and the only thing it
	# has to be is dark, bounded and unambiguous about where the caret can go —
	# every sliced frame here has ornament that arrives at the same size whatever
	# the field is, and on a 40 px row that is ornament instead of a field.
	var field := flat(Color(0.02, 0.02, 0.03, 0.9), 3)
	field.set_content_margin_all(10)
	field.set_border_width_all(1)
	field.border_color = INK_FAINT
	built.set_stylebox(&"normal", &"LineEdit", field)
	var focused := field.duplicate() as StyleBoxFlat
	focused.border_color = GILT
	built.set_stylebox(&"focus", &"LineEdit", focused)
	built.set_color(&"font_color", &"LineEdit", INK_BRIGHT)
	built.set_color(&"font_placeholder_color", &"LineEdit", INK_FAINT)
	built.set_color(&"caret_color", &"LineEdit", GILT)
	built.set_color(&"font_color", &"OptionButton", INK_BRIGHT)
	built.set_stylebox(&"panel", &"PopupMenu", sliced(FRAME_PANEL_FILL, STONE_DEEP))
	built.set_color(&"font_color", &"PopupMenu", INK)
	built.set_color(&"font_hover_color", &"PopupMenu", GILT)
	built.set_stylebox(&"panel", &"ScrollContainer", StyleBoxEmpty.new())


static func _style_labels(built: Theme) -> void:
	built.set_color(&"font_color", &"Label", INK)
	built.set_font_size(&"font_size", &"Label", SIZE_BODY)
	built.set_color(&"default_color", &"RichTextLabel", INK)
	built.set_font_size(&"normal_font_size", &"RichTextLabel", SIZE_BODY)
	# A label is read against a dark board as often as against a panel, so the
	# outline is not decoration — it is the only thing keeping the round counter
	# legible over a lit floor tile.
	built.set_color(&"font_outline_color", &"Label", Color(0.0, 0.0, 0.0, 0.75))
	built.set_constant(&"outline_size", &"Label", 4)

#endregion


#region Loading
# One cache, and one place a missing sprite is survivable.

## Loads and remembers. Returns null rather than erroring on a path that is not
## there: a UI that crashes because an icon was renamed is worse than one that
## draws a button with no icon on it, and [method authoring_errors] is where a
## missing sprite is supposed to be caught — before anything renders, not during.
static func _texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _textures.has(path):
		return _textures[path]
	var loaded: Texture2D = null
	if ResourceLoader.exists(path):
		loaded = ResourceLoader.load(path) as Texture2D
	_textures[path] = loaded
	return loaded


## Every frame. Decoration: a frame is the shape a thing is drawn in and never
## itself a thing, which is why [code]--hud[/code] demands a tooltip on an icon
## and not on one of these.
static func frame_paths() -> PackedStringArray:
	return PackedStringArray([
		FRAME_PANEL, FRAME_PANEL_FILL, FRAME_CARD_CURSE,
		FRAME_SLOT, FRAME_SLOT_FILL, FRAME_BUTTON, FRAME_BANNER,
		FRAME_PARCHMENT, FRAME_TORN, FRAME_VIGNETTE,
	])


## Every icon. Each of these MEANS something — a trait, a verb, a kind of card —
## and something a player has to learn is something the interface has to teach, so
## every one of them is expected to be reachable by a tooltip.
static func icon_paths() -> PackedStringArray:
	var paths := PackedStringArray([
		ICON_SATCHEL, ICON_SKULL, ICON_CANCEL, ICON_SHEET, ICON_LOG, ICON_ROTATE, ICON_EXIT,
	])
	for table in [TRAIT_ICONS, SYMBOL_ICONS, VERB_ICONS]:
		for key: StringName in table:
			paths.append(String(table[key]))
	return paths


## Whether a texture is one of the icons — the question
## [method SmokeTest._check_tooltips] asks of every picture on screen.
static func is_icon(texture: Texture2D) -> bool:
	return texture != null and icon_paths().has(texture.resource_path)


## Every sprite path the skin names, for the harness to walk. Built from the
## constants rather than from a directory listing on purpose: the question worth
## asking is "is everything the CODE wants still there", not "is everything on
## disk still on disk".
static func every_path() -> PackedStringArray:
	var paths := frame_paths()
	paths.append_array(icon_paths())
	return paths


## Authoring check, run by the [code]--hud[/code] harness. Everything here is a
## mistake that would otherwise reach a player as a blank button, an untinted
## frame, or a trait with no icon beside it — none of which look like bugs, which
## is exactly why they have to be caught here.
static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	for path in every_path():
		if not ResourceLoader.exists(path):
			errors.append("no sprite at %s" % path)

	# The three tables are keyed off other files' vocabularies, and a rename over
	# there must not silently leave an icon behind.
	for trait_id in Traits.ALL:
		if not TRAIT_ICONS.has(trait_id):
			errors.append("no icon for trait %s" % trait_id)
	for key: StringName in TRAIT_ICONS:
		if not Traits.is_known(key):
			errors.append("an icon is keyed off unknown trait %s" % key)
	for symbol in RoomSymbol.ALL:
		if not SYMBOL_ICONS.has(symbol):
			errors.append("no icon for symbol %s" % symbol)
	for key: StringName in SYMBOL_ICONS:
		if not RoomSymbol.is_known(key):
			errors.append("an icon is keyed off unknown symbol %s" % key)

	# A sliced frame with no margins is a frame drawn as a smear, and the failure
	# is silent — it renders, it is simply wrong.
	for path: String in SLICE:
		var margins: Vector4i = SLICE[path]
		if margins.x <= 0 or margins.y <= 0 or margins.z <= 0 or margins.w <= 0:
			errors.append("%s has a zero slice margin: %s" % [path, margins])
	return errors

#endregion
