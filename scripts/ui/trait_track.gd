## One trait, drawn as the track it actually is.
##
## A trait is not a number — it is an array of values with a clip sliding along
## it, exactly as on a tabletop character card. The HUD has always shown the value
## under the clip; this shows the WHOLE track, which is the only way a player can
## see that the next point of damage costs two and the one after it costs nothing.
## See [Traits] for why a track rather than an integer.
##
## [codeblock]
##   Might   [ ☠ ][ 2 ][ 3 ][ 4 ][(5)][ 5 ][ 6 ][ 7 ]
##             ^                    ^
##             index 0 is death     the clip is here, and Might is worth 5
## [/codeblock]
##
## Purely presentational and built in code — the number of cells is the character's
## and cannot be a scene. Reads a [Pawn] when there is one and a [code]Catalog[/code]
## entry when there is not, which is what lets the lobby show a character's track
## before anybody is standing on it.
class_name TraitTrack
extends HBoxContainer

## Cell geometry. Small: four of these stack in a sheet beside a portrait, and a
## track wide enough to read from across the room is a sheet nothing else fits on.
const CELL := Vector2(26, 26)
const CELL_GAP := 3

var trait_id: StringName = &""

var _icon: TextureRect = null
var _name_label: Label = null
var _value_label: Label = null
var _cells: Array[Panel] = []
var _cell_labels: Array[Label] = []
var _track: PackedInt32Array = PackedInt32Array()
## Where the clip was last drawn, so a change can be animated instead of cut to.
## -1 until the first render, which is deliberately never animated: a sheet
## opening is not four traits all taking damage at once.
var _shown_index: int = -1


static func build(p_trait_id: StringName) -> TraitTrack:
	var row := TraitTrack.new()
	row.trait_id = p_trait_id
	row.name = "Track_%s" % p_trait_id
	# PASS on the whole row rather than a tooltip on the icon: Godot hands a hover
	# to the first control under the pointer that is not IGNORE, so this one line
	# gives the icon, the number and every cell the same explanation — and PASS
	# still lets a click carry on past to whatever is behind.
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.tooltip_text = row.tr("%s. Index 0 is the skull; the lit cell is what it is worth now, and the cells past it are what is left to lose.") % Traits.display_name(p_trait_id)
	row.add_theme_constant_override(&"separation", 8)
	# Stated rather than derived. The tallest thing in the row is a cell, and a
	# cell's height comes from a Panel's custom_minimum_size — which a container
	# will happily honour while still handing the ROW less than the sum of its
	# parts, and four tracks that each lost four pixels overlap each other.
	row.custom_minimum_size.y = CELL.y + 6
	row._build()
	return row


func _build() -> void:
	_icon = TextureRect.new()
	_icon.name = "Icon"
	_icon.texture = UiSkin.trait_icon(trait_id)
	_icon.custom_minimum_size = Vector2(22, 22)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.modulate = UiSkin.INK
	# IGNORE: a TextureRect defaults to STOP, and one left alone would answer the
	# hover with its own empty tooltip instead of letting the row's through.
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(_icon)

	_name_label = Label.new()
	_name_label.name = "Name"
	_name_label.text = Traits.display_name(trait_id)
	_name_label.custom_minimum_size = Vector2(64, 0)
	_name_label.add_theme_color_override(&"font_color", UiSkin.INK)
	_name_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_name_label)

	# The live value, big, and BEFORE the track. It is the number every roll is
	# made on and the one thing a player checks in a hurry; the track behind it is
	# for the decision that is not in a hurry.
	_value_label = Label.new()
	_value_label.name = "Value"
	_value_label.text = "—"
	_value_label.custom_minimum_size = Vector2(30, 0)
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_value_label.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
	_value_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_value_label)

	var cells := HBoxContainer.new()
	cells.name = "Cells"
	cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cells.add_theme_constant_override(&"separation", CELL_GAP)
	cells.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(cells)

	# Built to the longest track any character has, then hidden down to the one
	# actually being shown. A row of cells that is rebuilt as the sheet switches
	# characters is a row that flickers, and in the lobby it switches every click.
	for i in Traits.MAX_TRACK:
		var cell := Panel.new()
		cell.name = "Cell%d" % i
		cell.custom_minimum_size = CELL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_child(cell)
		_cells.append(cell)

		var mark := Label.new()
		mark.name = "Mark"
		mark.set_anchors_preset(Control.PRESET_FULL_RECT)
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(mark)
		_cell_labels.append(mark)


## Draws one character's track. [param pawn] may be null, and then the clip is
## shown where that character STARTS — which is the honest thing in a lobby, where
## nothing has happened to anybody yet.
func render(character_id: StringName, pawn: Pawn = null) -> void:
	_track = Catalog.track_of(character_id, trait_id)
	var index: int = pawn.trait_index.get(trait_id, Traits.DEAD_INDEX) if pawn != null \
		else Catalog.start_index_of(character_id, trait_id)
	var value := Traits.value_at(_track, index)
	_value_label.text = "%d" % value

	for i in _cells.size():
		var cell := _cells[i]
		var mark := _cell_labels[i]
		cell.visible = i < _track.size()
		if not cell.visible:
			continue
		# Index 0 is the skull and always holds nothing — see [Traits]. Drawn as a
		# mark rather than as "0", because a track that ends in a zero reads as a
		# track with a weak end and this one ends in a dead character.
		mark.text = "☠" if i == Traits.DEAD_INDEX else "%d" % _track[i]
		cell.add_theme_stylebox_override(&"panel", _cell_style(i, index))
		mark.add_theme_color_override(&"font_color", _mark_colour(i, index))

	_icon.modulate = UiSkin.INK_BRIGHT if index > Traits.MIN_LIVING_INDEX else UiSkin.BLOOD

	# Animated only when it MOVED, and never on the first render. A sheet being
	# opened must not look like four things just happened.
	if _shown_index >= 0 and _shown_index != index:
		_announce(index - _shown_index, index)
	_shown_index = index


## The clip just moved. The cell it landed on flashes in the direction's colour
## and the number punches, which between them say both "this changed" and "this
## changed for the worse" without a word.
func _announce(delta: int, index: int) -> void:
	var tint := UiSkin.delta_colour(delta)
	if index >= 0 and index < _cells.size():
		UiMotion.flash(_cells[index], tint)
	UiMotion.flash(_value_label, tint)
	if delta < 0:
		UiMotion.shake(self, 1.2, 0.22)


## What a cell looks like. Three states and each says one thing: the clip is here,
## this is still available to lose, this has already been lost.
func _cell_style(i: int, index: int) -> StyleBoxFlat:
	if i == index:
		return UiSkin.flat(UiSkin.GILT.darkened(0.25), 3)
	if i == Traits.DEAD_INDEX:
		return UiSkin.flat(UiSkin.BLOOD.darkened(0.6), 3)
	# Everything ABOVE the clip is headroom this character still has; everything
	# below it is track already walked down. Dimmer below, because that is the part
	# that cannot be got back cheaply.
	return UiSkin.flat(UiSkin.STONE_LIT if i > index else UiSkin.STONE_DEEP, 3)


static func _mark_colour(i: int, index: int) -> Color:
	if i == index:
		return Color(0.08, 0.07, 0.06)
	if i == Traits.DEAD_INDEX:
		return UiSkin.BLOOD.lightened(0.3)
	return UiSkin.INK_DIM if i > index else UiSkin.INK_FAINT
