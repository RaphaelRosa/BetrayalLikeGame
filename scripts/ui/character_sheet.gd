## Everything a character IS, on one panel.
##
## The same widget in both places it is wanted, which is the reason it is a class
## rather than two layouts: the lobby needs it to CHOOSE a character and the match
## needs it to remember what one has become, and those are the same four tracks
## with different things having happened to them. Anything shown in one and not
## the other would be a thing a player learns twice.
##
## [codeblock]
##   lobby   character_id, no pawn   the tracks as authored, clips where they start
##   match   a live Pawn            the same tracks, clips where they now are,
##                                  plus the satchel, the curses and the dice
## [/codeblock]
##
## Purely presentational and built in code, like [CardView] — a character's tracks
## are as long as that character's tracks are, and a scene can hold only one shape.
## Everything below the tracks is skipped when it was not handed anything to show,
## so the lobby gets a sheet with no empty satchel on it rather than a sheet with a
## row saying nothing is in a satchel that does not exist yet.
class_name CharacterSheet
extends FramedPanel

var character_id: StringName = &""

var _portrait: CharacterPortrait = null
var _name_label: Label = null
var _seat_label: Label = null
var _flavour: Label = null
var _tracks: Dictionary[StringName, TraitTrack] = {}
var _budget_label: Label = null
var _extras: VBoxContainer = null


## [param with_portrait] is the lobby's; a sheet opened mid-turn over a board that
## already has the piece standing on it does not need a second picture of it.
static func build(with_portrait: bool = false) -> CharacterSheet:
	var sheet := CharacterSheet.new()
	sheet.name = "CharacterSheet"
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet._build(with_portrait)
	return sheet


func _build(with_portrait: bool) -> void:
	# The only HEAVY panel in the game that is not a menu. A sheet is the one thing
	# a player stops to read, so it is the one place the full ornament earns the
	# 112 px it costs — see [FramedPanel].
	weight = FramedPanel.Weight.HEAVY
	rim_tint = UiSkin.GILT.darkened(0.6)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Wide enough to clear the ornament's corners, which turn inwards — and deeper
	# at the bottom, where the frame's bar is heaviest and where the sheet's last
	# line (the roll table, which is as long as the curses make it) ends up.
	margin.add_theme_constant_override(&"margin_left", 34)
	margin.add_theme_constant_override(&"margin_right", 34)
	margin.add_theme_constant_override(&"margin_top", 32)
	margin.add_theme_constant_override(&"margin_bottom", 46)
	add_child(margin)

	var columns := HBoxContainer.new()
	columns.name = "Columns"
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_theme_constant_override(&"separation", 20)
	margin.add_child(columns)

	if with_portrait:
		var framed := PanelContainer.new()
		framed.name = "PortraitFrame"
		framed.mouse_filter = Control.MOUSE_FILTER_IGNORE
		framed.add_theme_stylebox_override(&"panel",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.INK_DIM))
		framed.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_portrait = CharacterPortrait.build()
		framed.add_child(_portrait)
		columns.add_child(framed)

	var body := VBoxContainer.new()
	body.name = "Body"
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 6)
	columns.add_child(body)

	_name_label = Label.new()
	_name_label.name = "Name"
	_name_label.text = "—"
	_name_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_TITLE)
	_name_label.add_theme_color_override(&"font_color", UiSkin.GILT)
	body.add_child(_name_label)

	# Who is driving it, and never who it IS. A seat outlives its player — see the
	# note in [Pawn] — so the two names have to be separable on screen as well.
	_seat_label = Label.new()
	_seat_label.name = "Seat"
	_seat_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_seat_label.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	_seat_label.visible = false
	body.add_child(_seat_label)

	_flavour = Label.new()
	_flavour.name = "Flavour"
	_flavour.custom_minimum_size = Vector2(380, 0)
	_flavour.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flavour.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_flavour.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	body.add_child(_flavour)

	body.add_child(_gap(10))
	for trait_id in Traits.ALL:
		var track := TraitTrack.build(trait_id)
		_tracks[trait_id] = track
		body.add_child(track)

	# Speed's double duty, said once, right under the track it is about. It is the
	# single least guessable rule in the game and the one a new player most needs
	# — see the note in [Catalog].
	_budget_label = Label.new()
	_budget_label.name = "Budget"
	_budget_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_budget_label.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
	body.add_child(_budget_label)

	_extras = VBoxContainer.new()
	_extras.name = "Extras"
	_extras.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_extras.add_theme_constant_override(&"separation", 4)
	body.add_child(_extras)


## Draws one character.
##
## Everything after [param pawn] is optional and each part is skipped when it is
## absent rather than shown empty. That is what lets the lobby and the match share
## this: the lobby hands in a character and nothing else, and gets a sheet with no
## holes in it.
func render(p_character_id: StringName, pawn: Pawn = null, items: Inventory = null,
		curses: CurseTrack = null, slot_id: int = -1) -> void:
	character_id = p_character_id
	_name_label.text = Catalog.display_name(character_id)
	_flavour.text = flavour_of(character_id)
	if _portrait != null:
		_portrait.show_character(character_id)

	var slot := Session.get_slot(slot_id) if slot_id >= 0 else null
	_seat_label.visible = slot != null
	if slot != null:
		_seat_label.text = tr("%s — seat %d") % [slot.display_name, slot_id]

	for trait_id in Traits.ALL:
		_tracks[trait_id].render(character_id, pawn)

	var speed := pawn.trait_value(Traits.SPEED) if pawn != null \
		else Catalog.trait_start_value(character_id, Traits.SPEED)
	_budget_label.text = tr("Speed is also the turn: %d action, and damage costs you them.") % speed \
		if speed == 1 \
		else tr("Speed is also the turn: %d actions, and damage costs you them.") % speed

	for child in _extras.get_children():
		child.queue_free()
	if items != null and slot_id >= 0:
		_add_satchel(items, slot_id)
	if curses != null and slot_id >= 0:
		_add_curses(curses, slot_id)
	if items != null and curses != null and slot_id >= 0:
		_add_bonuses(items, curses, slot_id)


#region What has happened to it

func _add_satchel(items: Inventory, slot_id: int) -> void:
	_extras.add_child(_gap(10))
	var carried := items.items_of(slot_id)
	_heading(tr("Satchel  %d / %d") % [carried.size(), Inventory.CAPACITY])
	if carried.is_empty():
		_line("Nothing but your hands.", UiSkin.INK_FAINT)
		return
	for item in carried:
		var def := item.def()
		# The label already carries the charges left; the blurb is what makes it
		# a thing rather than a row, and this is the one place there is room for it.
		_line("%s — %s" % [item.label(), def.blurb], UiSkin.INK)


func _add_curses(curses: CurseTrack, slot_id: int) -> void:
	_extras.add_child(_gap(10))
	var held := curses.curses_of(slot_id)
	_heading(tr("Curses  %d of %d on the table") % [curses.drawn, CurseCatalog.size()])
	if held.is_empty():
		_line("None of them are yours. Yet.", UiSkin.INK_FAINT)
	else:
		for curse_id in held:
			var def := CurseCatalog.get_def(curse_id)
			if def == null:
				continue
			_line("%s — %s" % [def.display_name, def.describe_standing()], UiSkin.BLOOD)
	if curses.broken:
		_line("The dungeon has noticed.", UiSkin.DREAD)


## Everything carried and everything carrying you, added up per task.
##
## Only the tasks with a bonus on them, because eight rows of "+0" is eight rows
## of nothing. This is also the one place a player can see a CURSE's negative
## sitting in the same column as an item's positive, which is the whole point of
## the two being the same kind of number — see [CurseDef].
func _add_bonuses(items: Inventory, curses: CurseTrack, slot_id: int) -> void:
	var rows: Array[Array] = []
	for roll in ItemCatalog.ROLLS:
		var total := items.roll_bonus(slot_id, roll) + curses.roll_bonus(slot_id, roll)
		if total != 0:
			rows.append([roll, total])
	if rows.is_empty():
		return
	_extras.add_child(_gap(10))
	_heading(tr("What you roll for"))
	for row in rows:
		var amount: int = row[1]
		_line(tr("%+d %s on %s") % [amount, tr("die") if absi(amount) == 1 else tr("dice"),
			ItemCatalog.roll_display_name(row[0])],
			UiSkin.delta_colour(amount))

#endregion


#region Little pieces

func _heading(text: String) -> void:
	var made := Label.new()
	made.text = text.to_upper()
	made.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	made.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
	_extras.add_child(made)


func _line(text: String, tint: Color) -> void:
	var made := Label.new()
	made.text = text
	made.custom_minimum_size = Vector2(380, 0)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	made.add_theme_color_override(&"font_color", tint)
	_extras.add_child(made)


func _gap(height: int) -> Control:
	var made := Control.new()
	made.custom_minimum_size = Vector2(0, height)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made

#endregion


## A character's prose, falling back to its one-line blurb.
##
## Two fields rather than one because they are read in different places: the blurb
## is a row in a list and has to fit on it, and the flavour is what somebody reads
## once, while choosing, and never again. A character with only the short one still
## works — it simply says less.
static func flavour_of(p_character_id: StringName) -> String:
	var entry := Catalog.get_character(p_character_id)
	var long := String(entry.get("flavour", ""))
	return long if not long.is_empty() else String(entry.get("blurb", ""))
