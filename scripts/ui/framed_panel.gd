## A panel with a torn edge, which Godot will not otherwise give you.
##
## A [Control] has exactly one [StyleBox] and this needs two or three drawn over
## one rect, so they are drawn rather than stacked:
## [codeblock]
##   1. the rim    a torn outline, a couple of pixels PROUD of everything else
##   2. the fill   the same torn shape, dark, inset
##   3. ornament   HEAVY only: the corner-pieces from the menu pack
## [/codeblock]
## Steps 1 and 2 are the whole trick. Two flat shapes with the outer one lighter is
## a card with a rim, and because both shapes are the vendored torn rectangle it is
## a card with a hand-cut edge rather than the four right angles a [StyleBoxFlat]
## gives you. The dungeon is not made of rounded rectangles.
##
## Drawn rather than added as child nodes on purpose. A [NinePatchRect] child of a
## [PanelContainer] is not a background — the container lays every child into its
## content rect, so the frame would be inset by its own padding and grow the panel
## each time it was measured. ([method UiSkin.ornament] adds a child instead, and
## is for [Button]s, which lay nothing out. The two are not interchangeable.)
##
## [b]Two weights, and the difference is how much room the ornament needs.[/b]
## [constant UiSkin.FRAME_PANEL] has 56 px corners and a 9-slice cannot draw its
## corners smaller than they are, so HEAVY cannot go round anything shorter than
## 112 px. Putting it on a 60 px header would not make a heavier header, it would
## make a 112 px one — a layout that silently inflates. That is why the weight is
## declared on the node rather than guessed from its size.
@tool
class_name FramedPanel
extends PanelContainer

enum Weight {
	LIGHT, ## A torn card. Anything that has to be short — every HUD row.
	HEAVY, ## Ornamented corners as well. Sheets, menus, anything with room.
}

## How far the rim stands proud of the fill, in pixels. Small: this is an edge,
## and anything thicker reads as a second panel behind the first.
const RIM := 3.0

@export var weight: Weight = Weight.LIGHT:
	set(value):
		weight = value
		queue_redraw()

## The rim's colour. The frames are near-white masks, so this is what they are —
## see `assets/ui/README.md` rule 3.
@export var rim_tint: Color = Color(0.42, 0.41, 0.40):
	set(value):
		rim_tint = value
		queue_redraw()

@export var fill_tint: Color = Color(0.075, 0.072, 0.088, 0.97):
	set(value):
		fill_tint = value
		queue_redraw()

## Ornament colour, HEAVY only.
@export var frame_tint: Color = Color(0.58, 0.57, 0.56):
	set(value):
		frame_tint = value
		queue_redraw()


func _ready() -> void:
	# Empty, not a fill: everything this panel looks like is drawn below, and a
	# stylebox here would put a second background under it AND contribute content
	# margins that each panel's own MarginContainer has already accounted for.
	add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	queue_redraw()


## Over nothing and behind the children. Every child is a separate canvas item
## drawn after this one, so all of this lands under the words — which is where a
## background goes, ornament included.
func _draw() -> void:
	var whole := Rect2(Vector2.ZERO, size)
	# The rim is what gives a LIGHT panel an edge at all. A HEAVY one already has
	# ornament running round it, and a rim behind that reads as a grey rectangle
	# somebody has drawn a nice frame on top of.
	if weight == Weight.LIGHT:
		_paint(UiSkin.FRAME_TORN, rim_tint, whole)
	_paint(UiSkin.FRAME_PARCHMENT, fill_tint, whole.grow(-RIM))
	if weight == Weight.HEAVY:
		_paint(UiSkin.FRAME_PANEL, frame_tint, whole)


## One 9-slice, tinted, over one rect. Built per draw rather than cached: a
## [StyleBoxTexture] is a handful of ints and a texture reference, the texture
## itself is cached by [UiSkin], and a cached box would have to be invalidated
## every time one of three exported colours changed.
func _paint(path: String, tint: Color, rect: Rect2) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	draw_style_box(UiSkin.sliced(path, tint, Vector4i.ZERO), rect)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
