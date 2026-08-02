## Main menu. The only screen that decides *how* a session begins; everything
## after this point is driven by the authoritative phase.
extends Control

@onready var _name_edit: LineEdit = %NameEdit
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _status: Label = %StatusLabel


func _ready() -> void:
	_name_edit.text = Session.local_player_name
	_address_edit.text = NetConfig.DEFAULT_ADDRESS

	%SoloButton.pressed.connect(_on_solo_pressed)
	%HostButton.pressed.connect(_on_host_pressed)
	%JoinButton.pressed.connect(_on_join_pressed)
	%QuitButton.pressed.connect(get_tree().quit)

	# Surfaces "match is full", "could not reach the host", etc.
	Session.join_rejected.connect(_set_status)
	_set_status(Flow.last_status)


func _player_name() -> String:
	var typed := _name_edit.text.strip_edges()
	return typed if not typed.is_empty() else "Player"


func _on_solo_pressed() -> void:
	if not Flow.play_solo(_player_name()):
		_set_status(Flow.last_status)


func _on_host_pressed() -> void:
	if not Flow.host_game(_player_name()):
		_set_status(Flow.last_status)


func _on_join_pressed() -> void:
	var address := _address_edit.text.strip_edges()
	if address.is_empty():
		address = NetConfig.DEFAULT_ADDRESS
	Flow.join_game(_player_name(), address)
	_set_status(Flow.last_status)


func _set_status(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
