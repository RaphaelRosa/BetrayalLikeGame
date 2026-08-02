## Lobby: six seats, character select, readiness, start.
##
## Pure view + intent. It reads [code]Session[/code] and calls
## [code]Session.request_*[/code]; it never writes session state, which is why
## the host and a client can share this exact script.
extends Control

@onready var _title: Label = %Title
@onready var _slot_list: VBoxContainer = %SlotList
@onready var _character_picker: OptionButton = %CharacterPicker
@onready var _ready_toggle: CheckButton = %ReadyToggle
@onready var _start_button: Button = %StartButton
@onready var _hint: Label = %Hint
@onready var _seat_picker: OptionButton = %SeatPicker


func _ready() -> void:
	for character_id in Catalog.all_ids():
		_character_picker.add_item(Catalog.display_name(character_id))
		_character_picker.set_item_metadata(_character_picker.item_count - 1, String(character_id))

	for count in range(NetConfig.MIN_PLAYERS, NetConfig.MAX_PLAYERS + 1):
		_seat_picker.add_item("%d players" % count)
		_seat_picker.set_item_metadata(_seat_picker.item_count - 1, count)
	_seat_picker.item_selected.connect(_on_seat_count_selected)

	_character_picker.item_selected.connect(_on_character_selected)
	_ready_toggle.toggled.connect(Session.request_set_ready)
	_start_button.pressed.connect(Session.request_start_match)
	%LeaveButton.pressed.connect(Session.leave)

	Session.state_changed.connect(_refresh)
	_refresh()


func _on_character_selected(index: int) -> void:
	Session.request_set_character(StringName(_character_picker.get_item_metadata(index)))


func _on_seat_count_selected(index: int) -> void:
	Session.request_set_seat_count(int(_seat_picker.get_item_metadata(index)))


func _refresh() -> void:
	if Session.slots.is_empty():
		return

	var humans := Session.human_slots().size()
	_title.text = "Table of %d — %d human, %d AI" % [
		Session.seat_count, humans, Session.seat_count - humans,
	]
	_rebuild_slot_rows()
	_refresh_character_picker()
	_refresh_seat_picker()

	var local := Session.local_slot()
	_ready_toggle.disabled = local == null
	# set_pressed_no_signal: this is a mirror of authoritative state, so echoing
	# it back to the server as a new intent would cause a feedback loop.
	_ready_toggle.set_pressed_no_signal(local != null and local.is_ready)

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


func _rebuild_slot_rows() -> void:
	for child in _slot_list.get_children():
		_slot_list.remove_child(child)
		child.queue_free()

	for slot in Session.slots:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var seat := Label.new()
		seat.text = "Seat %d" % (slot.slot_id + 1)
		seat.custom_minimum_size = Vector2(70, 0)
		row.add_child(seat)

		var who := Label.new()
		who.text = slot.display_name
		if Session.is_local_slot(slot.slot_id):
			who.text += "  (you)"
		if slot.is_host():
			who.text += "  ★"
		who.custom_minimum_size = Vector2(190, 0)
		row.add_child(who)

		var kind := Label.new()
		kind.text = "AI" if slot.is_ai() else "Human"
		kind.custom_minimum_size = Vector2(60, 0)
		row.add_child(kind)

		var character := Label.new()
		character.text = Catalog.display_name(slot.character_id)
		character.custom_minimum_size = Vector2(160, 0)
		row.add_child(character)

		var status := Label.new()
		status.text = "READY" if slot.is_ready else "…"
		row.add_child(status)

		_slot_list.add_child(row)


func _refresh_character_picker() -> void:
	var local := Session.local_slot()
	var taken := Session.taken_characters(local.slot_id if local != null else -1)
	for i in _character_picker.item_count:
		var character_id := StringName(_character_picker.get_item_metadata(i))
		_character_picker.set_item_disabled(i, taken.has(character_id))
		if local != null and local.character_id == character_id:
			_character_picker.select(i)
	_character_picker.disabled = local == null
