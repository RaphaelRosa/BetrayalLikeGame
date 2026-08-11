## Lobby: the table, the character gallery, readiness, start.
##
## Pure view + intent. It reads [code]Session[/code] and calls
## [code]Session.request_*[/code]; it never writes session state, which is why
## the host and a client can share this exact script.
##
## [b]A character is chosen from a gallery, not a dropdown.[/b] A dropdown of
## eight names asks a player to pick between eight strings — and a character in
## this game is four tracks, a paragraph and a model, none of which fit in a
## dropdown row. So the list picks, and the [CharacterSheet] beside it shows the
## whole of whoever the list is pointing at.
##
## [b]Highlighting and choosing are two different things.[/b] The sheet follows
## the pointer, because reading about somebody must not cost you the character you
## had already settled on. Only a CLICK sends
## [method Session.request_set_character]. Take the pointer away and the sheet goes
## back to showing what you actually are.
extends Control

@onready var _slot_list: VBoxContainer = %SlotList
@onready var _gallery: GridContainer = %Gallery
@onready var _sheet_slot: MarginContainer = %SheetSlot
@onready var _ready_toggle: Button = %ReadyToggle
@onready var _start_button: Button = %StartButton
@onready var _hint: Label = %Hint
@onready var _seat_picker: OptionButton = %SeatPicker

## One button per character, in [code]Catalog[/code] order.
var _gallery_buttons: Dictionary[StringName, Button] = {}
var _sheet: CharacterSheet = null
## Who the sheet is showing. Follows the pointer while it is over the gallery and
## falls back to the local seat's own character when it is not.
var _previewed: StringName = &""


func _ready() -> void:
	theme = UiSkin.theme()
	_build_backdrop()
	_build_gallery()

	_sheet = CharacterSheet.build(true)
	_sheet_slot.add_child(_sheet)

	for count in range(NetConfig.MIN_PLAYERS, NetConfig.MAX_PLAYERS + 1):
		_seat_picker.add_item(tr("%d at the table") % count)
		_seat_picker.set_item_metadata(_seat_picker.item_count - 1, count)
	_seat_picker.item_selected.connect(_on_seat_count_selected)

	_ready_toggle.toggled.connect(Session.request_set_ready)
	_start_button.pressed.connect(Session.request_start_match)
	%LeaveButton.pressed.connect(Session.leave)
	(%LeaveButton as Button).icon = UiSkin.icon(UiSkin.ICON_EXIT)
	for node in find_children("*", "Button", true, false):
		UiMotion.wire_hover(node as Button)

	Session.state_changed.connect(_refresh)
	_refresh()


## The same vignette the menu and the card stage use, so the three screens are lit
## by one thing. Held at nought: nobody has drawn a curse yet.
func _build_backdrop() -> void:
	var dark := UiMotion.overlay(self, UiMotion.SHADER_DREAD)
	if dark == null:
		return
	dark.name = "Backdrop"
	dark.material.set_shader_parameter(&"dread", 0.0)
	dark.material.set_shader_parameter(&"centre_dim", 0.0)
	move_child(dark, 0)


## One button per character, built from [code]Catalog[/code] so a ninth needs no
## scene edit.
##
## Each carries its own blurb as a tooltip as well as under its name: the row is
## narrow, the one-line blurb is what the row is FOR, and a name that has been
## trimmed to an ellipsis needs somewhere to say the rest.
func _build_gallery() -> void:
	for character_id in Catalog.all_ids():
		var entry := Catalog.get_character(character_id)
		var button := Button.new()
		button.name = "Pick_%s" % character_id
		button.toggle_mode = true
		button.text = Catalog.display_name(character_id)
		button.tooltip_text = String(entry.get("blurb", ""))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.custom_minimum_size = Vector2(215, 42)
		button.pressed.connect(_on_character_picked.bind(character_id))
		# Highlighting is a hover and choosing is a click, and the sheet follows
		# the first. Reading about somebody must not cost you the character you had
		# already settled on.
		button.mouse_entered.connect(_preview.bind(character_id))
		button.mouse_exited.connect(_preview.bind(&""))
		button.focus_entered.connect(_preview.bind(character_id))
		_gallery_buttons[character_id] = button
		_gallery.add_child(button)


#region Intents

func _on_character_picked(character_id: StringName) -> void:
	Session.request_set_character(character_id)
	# Not applied locally: the server decides, and the refresh that follows its
	# broadcast is what moves the tick. A button that ticked itself would lie for
	# one frame every time somebody picked a character that was already taken.
	_refresh()


func _on_seat_count_selected(index: int) -> void:
	Session.request_set_seat_count(int(_seat_picker.get_item_metadata(index)))


## Points the sheet at somebody. An empty [param character_id] means "back to
## whoever I actually am", which is what taking the pointer off the list does.
func _preview(character_id: StringName) -> void:
	if _previewed == character_id:
		return
	_previewed = character_id
	_refresh_sheet()

#endregion


func _refresh() -> void:
	if Session.slots.is_empty():
		return

	_rebuild_slot_rows()
	_refresh_gallery()
	_refresh_seat_picker()
	_refresh_sheet()

	var local := Session.local_slot()
	_ready_toggle.disabled = local == null
	# set_pressed_no_signal: this is a mirror of authoritative state, so echoing
	# it back to the server as a new intent would cause a feedback loop.
	_ready_toggle.set_pressed_no_signal(local != null and local.is_ready)
	_ready_toggle.text = "Ready" if local == null or not local.is_ready else "Ready ✓"

	var is_host := Net.is_server()
	_start_button.visible = is_host
	_start_button.disabled = not Session.can_start_match()
	_hint.text = _hint_text(is_host)


func _hint_text(is_host: bool) -> String:
	if Session.can_start_match():
		return "Ready to start." if is_host else "Waiting for the host to start."
	if is_host:
		return "Waiting for every human player to ready up. Empty seats are played by the AI."
	return "Pick a character and ready up. Empty seats are played by the AI."


## Whoever the pointer is over, or failing that whoever this seat has chosen, or
## failing that the first character in the catalog — so the sheet is never blank
## and a player arriving in a lobby has something to read immediately.
func _refresh_sheet() -> void:
	if _sheet == null:
		return
	var local := Session.local_slot()
	var showing := _previewed
	if showing == &"" and local != null:
		showing = local.character_id
	if showing == &"" or not Catalog.has_character(showing):
		var ids := Catalog.all_ids()
		showing = ids[0] if not ids.is_empty() else &""
	if showing != &"":
		_sheet.render(showing)


## Which characters are still going, and who has the rest.
##
## A taken character is disabled and SAYS WHO BY rather than simply going grey:
## in a six-seat lobby half the list is gone by the time the last player arrives,
## and "taken" without a name is a list of things that have stopped working.
func _refresh_gallery() -> void:
	var local := Session.local_slot()
	var mine := local.character_id if local != null else &""
	var holder: Dictionary[StringName, String] = {}
	for slot in Session.slots:
		if slot.character_id != &"" and slot.slot_id != (local.slot_id if local != null else -1):
			holder[slot.character_id] = slot.display_name

	for character_id: StringName in _gallery_buttons:
		var button := _gallery_buttons[character_id]
		var taken: String = holder.get(character_id, "")
		button.disabled = local == null or not taken.is_empty()
		button.set_pressed_no_signal(character_id == mine)
		button.text = "%s%s" % [Catalog.display_name(character_id),
			"  —  %s" % taken if not taken.is_empty() else ""]
		# The row is narrow and trims to an ellipsis, so the tooltip carries the
		# whole of it — the name, who has it, and the one line that says why
		# anybody would want it.
		var blurb := String(Catalog.get_character(character_id).get("blurb", ""))
		button.tooltip_text = "%s\n%s" % [
			Catalog.display_name(character_id) if taken.is_empty()
				else tr("%s — taken by %s") % [Catalog.display_name(character_id), taken],
			blurb]


## Only the lobby owner may resize the table, and only while nobody would lose a
## seat — the server enforces both, this just keeps the UI honest.
func _refresh_seat_picker() -> void:
	var humans := Session.human_slots().size()
	for i in _seat_picker.item_count:
		var count := int(_seat_picker.get_item_metadata(i))
		_seat_picker.set_item_disabled(i, count < humans)
		if count == Session.seat_count:
			_seat_picker.select(i)
	_seat_picker.disabled = not Net.is_server()


## One row per seat: who, what kind, which character, and whether they are ready.
##
## Rebuilt wholesale on every state change rather than diffed. A table is at most
## six rows, none of them is under the cursor while it is being rebuilt (the only
## things a player clicks are elsewhere on this screen), and a diff would be more
## code than the thing it is diffing.
func _rebuild_slot_rows() -> void:
	for child in _slot_list.get_children():
		_slot_list.remove_child(child)
		child.queue_free()

	for slot in Session.slots:
		var row := PanelContainer.new()
		var mine := Session.is_local_slot(slot.slot_id)
		row.add_theme_stylebox_override(&"panel", UiSkin.flat(
			UiSkin.GILT.darkened(0.72) if mine else UiSkin.STONE_DEEP, 3, 8))

		var line := HBoxContainer.new()
		line.add_theme_constant_override(&"separation", 12)
		row.add_child(line)

		var seat := Label.new()
		seat.text = "%d" % (slot.slot_id + 1)
		seat.custom_minimum_size = Vector2(22, 0)
		seat.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		seat.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
		line.add_child(seat)

		var who := Label.new()
		who.text = "%s%s%s" % [slot.display_name, tr("  (you)") if mine else "",
			"  ★" if slot.is_host() else ""]
		who.custom_minimum_size = Vector2(200, 0)
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		who.tooltip_text = slot.display_name
		who.add_theme_color_override(&"font_color",
			UiSkin.GILT if mine else UiSkin.INK)
		line.add_child(who)

		var kind := Label.new()
		kind.text = "AI" if slot.is_ai() else "Human"
		kind.custom_minimum_size = Vector2(56, 0)
		kind.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		kind.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
		line.add_child(kind)

		var character := Label.new()
		character.text = Catalog.display_name(slot.character_id)
		character.custom_minimum_size = Vector2(170, 0)
		character.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		character.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(character)

		var status := Label.new()
		status.text = tr("READY") if slot.is_ready else "…"
		status.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		status.add_theme_color_override(&"font_color",
			UiSkin.VERDIGRIS if slot.is_ready else UiSkin.INK_FAINT)
		line.add_child(status)

		_slot_list.add_child(row)
