## Main menu. The only screen that decides *how* a session begins; everything
## after this point is driven by the authoritative phase.
##
## Two things here are built rather than authored: the backdrop and the title.
## Both are art with no state — a vignette and a banner with a word on it — and
## putting them in the scene would mean a [Control] whose entire job is to hold a
## texture path that [UiSkin] already holds.
extends Control

@onready var _name_edit: LineEdit = %NameEdit
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _status: Label = %StatusLabel
@onready var _title_plate: Control = %TitlePlate


func _ready() -> void:
	theme = UiSkin.theme()
	_build_backdrop()
	_build_title()

	_name_edit.text = Session.local_player_name
	_address_edit.text = NetConfig.DEFAULT_ADDRESS

	%SoloButton.pressed.connect(_on_solo_pressed)
	%HostButton.pressed.connect(_on_host_pressed)
	%JoinButton.pressed.connect(_on_join_pressed)
	%QuitButton.pressed.connect(get_tree().quit)
	(%QuitButton as Button).icon = UiSkin.icon(UiSkin.ICON_EXIT)
	for node in find_children("*", "Button", true, false):
		UiMotion.wire_hover(node as Button)

	# Surfaces "match is full", "could not reach the host", etc.
	Session.join_rejected.connect(_set_status)
	_set_status(Flow.last_status)


## The dark closing in, held at nought.
##
## The same shader the card stage and the character sheet dim with, so the whole
## game is lit by one thing. Nought dread on purpose and not as a placeholder:
## this is the one screen where nobody has drawn a curse yet, and the vignette
## having somewhere to go from here is the point of it.
func _build_backdrop() -> void:
	var dark := UiMotion.overlay(self, UiMotion.SHADER_DREAD)
	if dark == null:
		return
	dark.name = "Backdrop"
	dark.material.set_shader_parameter(&"dread", 0.0)
	dark.material.set_shader_parameter(&"centre_dim", 0.0)
	move_child(dark, 0)


## The banner, with the game's name across it.
##
## The banner sprite is drawn whole rather than 9-sliced — its wings ARE the
## middle of its edges, and a slice would stretch them into ribbons. See the note
## in [UiSkin] about which frames are which.
func _build_title() -> void:
	var banner := TextureRect.new()
	banner.name = "Banner"
	banner.texture = UiSkin.icon(UiSkin.FRAME_BANNER)
	banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Dimmed well below the title it sits behind. The banner is the only purely
	# decorative sprite on the screen, and decoration brighter than the words it is
	# decorating is decoration that has become the subject.
	banner.modulate = UiSkin.GILT.darkened(0.55)
	_title_plate.add_child(banner)

	var title := Label.new()
	title.name = "Title"
	title.text = "THE DUNGEON"
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override(&"font_size", UiSkin.SIZE_TITLE)
	title.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
	title.add_theme_constant_override(&"outline_size", 8)
	_title_plate.add_child(title)
	# One glint as the menu comes up, and never again. It is the first thing on
	# screen and the only thing here that moves.
	UiMotion.sweep(_title_plate, UiSkin.GILT, UiMotion.DWELL * 2.2)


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


## Shown rather than made room for: the label keeps its height whether or not it
## says anything, so nothing under it moves when it does.
func _set_status(text: String) -> void:
	_status.text = text
	if not text.is_empty():
		UiMotion.flash(_status, UiSkin.BLOOD.lightened(0.4))
