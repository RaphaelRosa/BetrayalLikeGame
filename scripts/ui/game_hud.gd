## Root of the gameplay scene: wires the HUD to [MatchController] and to the
## board the player clicks on.
##
## Nothing here is authoritative. The HUD renders what the controller broadcasts
## and offers intents, every one of which the server is free to ignore — the
## buttons below are only ever a convenience, never the thing that decides what
## is legal.
##
## [b]A turn action is two steps.[/b] Pick a verb from the menu (Move, Open Door,
## End Turn), then click the room, the door or the piece on the board. The verb is
## the only state this script keeps: [BoardView] lights up the targets and reports
## the click, [MatchController] decides whether it was allowed. Backing out before
## the second click costs nothing, which is why it is always offered. End Turn
## needs no target and resolves on the spot.
##
## The satchel works the same way one level down: clicking an item selects it and
## offers what can be done with it, and Give is another board pick — the piece you
## are handing it to.
##
## [b]Three things here have no buttons at all.[/b] The card a room turned over,
## the dread it added to, and the four numbers a character is. All three are things
## that happened TO the seat, so they are rendered and never offered — the card on
## [CardStage], the other two in the header, all of them always visible, because
## the log is off by default and none of it is something a player can go and look
## up.
##
## [b]What is built here and not in the scene.[/b] The trait chips (one per
## [constant Traits.ALL]), the action pips (one per point of Speed), the card stage
## and the character sheet. Each is a row whose LENGTH is content — a fifth trait,
## a faster character, a longer curse list — and a scene can only hold one shape.
##
## Everything the controller emits is stored first and rendered second, guarded
## by [method Node.is_node_ready]. Child nodes run _ready() BEFORE their parent,
## so the controller can (and does) emit before this script's @onready vars are
## resolved.
extends Node

const MAX_LOG_LINES := 40

## The verb the player has chosen, and is now choosing a target for. Purely
## local: nothing about a half-made decision is anybody else's business.
enum Action { NONE, MOVE, OPEN_DOOR, ATTACK, GIVE }

@onready var _controller: MatchController = $MatchController
@onready var _board: BoardView = $World/Board
@onready var _root: Control = $HUD/Root
@onready var _round_label: Label = %RoundLabel
@onready var _turn_label: Label = %TurnLabel
@onready var _trait_row: HBoxContainer = %TraitRow
@onready var _log: RichTextLabel = %Log
@onready var _log_button: Button = %LogButton
@onready var _sheet_button: Button = %SheetButton
@onready var _pawn_panel: PanelContainer = %PawnPanel
@onready var _moves_label: Label = %MovesLabel
@onready var _action_pips: HBoxContainer = %ActionPips
@onready var _satchel_label: Label = %SatchelLabel
@onready var _item_row: HBoxContainer = %ItemRow
@onready var _item_label: Label = %ItemLabel
@onready var _use_button: Button = %UseButton
@onready var _give_button: Button = %GiveButton
@onready var _drop_button: Button = %DropButton
@onready var _floor_row: HBoxContainer = %FloorRow
@onready var _floor_label: Label = %FloorLabel
@onready var _floor_more_label: Label = %FloorMoreLabel
@onready var _move_button: Button = %MoveButton
@onready var _open_door_button: Button = %OpenDoorButton
@onready var _attack_button: Button = %AttackButton
@onready var _end_turn_button: Button = %EndTurnButton
@onready var _prompt_label: Label = %PromptLabel
@onready var _cancel_button: Button = %CancelButton
@onready var _draft_panel: PanelContainer = %DraftPanel
@onready var _draft_badge: TextureRect = %DraftBadge
@onready var _draft_label: Label = %DraftLabel

## One button per satchel slot. Fixed at [constant Inventory.CAPACITY], so they
## live in the scene and are shown or hidden — no rebuilding a row of buttons
## under the player's cursor.
var _item_buttons: Array[Button] = []

## Buttons for what is lying on this floor. A floor has no capacity — six seats
## could empty their satchels into one room — so this shows the oldest few and
## counts the rest. Static buttons for the same reason the satchel uses them:
## a row that rebuilt itself under the cursor would be unclickable.
var _floor_buttons: Array[Button] = []

## The header chips, keyed by trait. Built once from [constant Traits.ALL].
var _trait_chips: Dictionary[StringName, Control] = {}
var _curse_chip: Control = null

## One pip per point of the ACTIVE pawn's Speed. Rebuilt only when the budget's
## SIZE changes, never when it is merely spent — a row of nodes rebuilt on every
## action is a row that cannot be animated.
var _pips: Array[Panel] = []

var _card_stage: CardStage = null
var _sheet_layer: Control = null
var _sheet: CharacterSheet = null

var _lines: PackedStringArray = []
var _round_number: int = 0
var _turn_slot_id: int = -1
var _match_finished: bool = false
## Which side won, or empty for a match that ended without a verdict. Only the
## final standings read it.
var _winner: StringName = &""
var _action: Action = Action.NONE
## The item the satchel row has open, or -1. A [member Item.item_uid], so it
## survives the satchel being reordered under it.
var _selected_item: int = -1
## The pulse marking the local seat as the one on the clock. Held so it can be
## stopped — see [method UiMotion.breathe], the one looping effect in the game.
var _turn_pulse: Tween = null


## Connect in _enter_tree, not _ready: by _ready the controller has already
## emitted its first lines and we would miss them.
func _enter_tree() -> void:
	var controller: MatchController = $MatchController
	controller.log_line.connect(_append_line)
	controller.turn_changed.connect(_on_turn_changed)
	controller.match_over.connect(_on_match_over)


func _ready() -> void:
	# One theme, set once, inherited by every Control below. Godot propagates a
	# theme down the tree, so this is the whole of the wiring — see [UiSkin].
	_root.theme = UiSkin.theme()
	_build_header()
	_build_overlays()

	_move_button.pressed.connect(_choose_action.bind(Action.MOVE))
	_open_door_button.pressed.connect(_choose_action.bind(Action.OPEN_DOOR))
	_attack_button.pressed.connect(_choose_action.bind(Action.ATTACK))
	_end_turn_button.pressed.connect(_on_end_turn_pressed)
	_cancel_button.pressed.connect(_cancel_action)
	# Off by default. The log is a record of what has already happened; the board
	# is where everything you can still do about it is.
	_log_button.toggled.connect(func(on: bool) -> void: _log.visible = on)
	_sheet_button.toggled.connect(_on_sheet_toggled)
	_board.target_picked.connect(_on_target_picked)
	_board.pick_cancelled.connect(_cancel_action)

	_item_buttons = [%ItemButton0, %ItemButton1, %ItemButton2]
	for slot in _item_buttons.size():
		_item_buttons[slot].pressed.connect(_on_item_slot_pressed.bind(slot))
	_floor_buttons = [%FloorButton0, %FloorButton1, %FloorButton2, %FloorButton3]
	for slot in _floor_buttons.size():
		_floor_buttons[slot].pressed.connect(_on_floor_slot_pressed.bind(slot))
	_use_button.pressed.connect(_on_use_pressed)
	_give_button.pressed.connect(_choose_action.bind(Action.GIVE))
	_drop_button.pressed.connect(_on_drop_pressed)
	%CloseItemButton.pressed.connect(_close_item)

	# Rotate and Place, and nothing else: the drafted room is always placeable,
	# because the deck cycled past everything that was not before offering it.
	%RotateButton.pressed.connect(_on_rotate_pressed)
	%PlaceButton.pressed.connect(_controller.request_confirm_placement)
	%LeaveButton.pressed.connect(Session.leave)

	# Last, because it walks the rows above and has to find them wired.
	_dress_buttons()

	for signal_name in ["board_changed", "pawns_changed", "items_changed", "draft_offered",
			"draft_choice_changed", "draft_cleared", "card_drawn", "curses_changed",
			"curse_rolled", "foes_changed", "haunt_begun"]:
		_controller.connect(signal_name, func(..._args: Array) -> void: _render())
	# A trait moving gets its own handler rather than a re-render: the chip has to
	# say WHICH WAY it moved, and a render only ever knows where things now are.
	_controller.trait_changed.connect(_on_trait_changed)
	Session.state_changed.connect(_render)
	_render()


#region Building what the scene cannot hold

## One chip per trait, plus the dread. Built from [constant Traits.ALL] so a fifth
## trait needs no scene edit — the same reason [CharacterSheet] builds its tracks.
func _build_header() -> void:
	for trait_id in Traits.ALL:
		# Speed's tooltip is the odd one out because Speed is: it is the only trait
		# that is also the turn budget, and that is the least guessable rule here.
		var says := "Speed — dice on a Speed roll, and the number of actions your turn is worth." \
			if trait_id == Traits.SPEED \
			else "%s — dice on any %s roll." % [
				Traits.display_name(trait_id), Traits.display_name(trait_id)]
		var chip := _build_chip(UiSkin.trait_icon(trait_id), UiSkin.INK, says)
		chip.name = "Chip_%s" % trait_id
		_trait_chips[trait_id] = chip
		_trait_row.add_child(chip)

	# A divider, because the dread is not a fifth trait: it belongs to the table
	# rather than to the character, and a row of five identical chips would say it
	# does.
	var rule := Panel.new()
	rule.name = "Rule"
	rule.custom_minimum_size = Vector2(1, 22)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_theme_stylebox_override(&"panel", UiSkin.flat(UiSkin.INK_FAINT, 0))
	_trait_row.add_child(rule)

	_curse_chip = _build_chip(UiSkin.icon(UiSkin.ICON_SKULL), UiSkin.BLOOD,
		"Curses drawn, out of the whole deck.")
	_curse_chip.name = "Chip_curse"
	_trait_row.add_child(_curse_chip)


## An icon with a number after it. Returns the row; the value [Label] is its
## second child and is fetched back by [method _chip_value] rather than stored in
## a second dictionary parallel to the first.
##
## [param says] goes on the chip and not on the glyph inside it: Godot hands a
## hover to the first control under the pointer that is not
## [constant Control.MOUSE_FILTER_IGNORE], so an ignoring glyph inside a PASSing
## chip shows the chip's tooltip — which is where it belongs, because the icon and
## the number beside it are one thing to point at. PASS rather than STOP so the
## click still reaches the board.
func _build_chip(texture: Texture2D, tint: Color, says: String) -> Control:
	var chip := HBoxContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	chip.tooltip_text = says
	chip.add_theme_constant_override(&"separation", 5)

	var glyph := TextureRect.new()
	glyph.name = "Glyph"
	glyph.texture = texture
	glyph.custom_minimum_size = Vector2(20, 20)
	glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	glyph.modulate = tint
	# IGNORE, and this is not a detail: a TextureRect defaults to STOP, so a glyph
	# left alone both swallows the board click underneath it AND hides the chip's
	# tooltip behind its own empty one.
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(glyph)

	var value := Label.new()
	value.name = "Value"
	value.text = "—"
	value.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	value.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(value)
	return chip


static func _chip_value(chip: Control) -> Label:
	return chip.get_node(^"Value") as Label


## The card stage and the character sheet, both full-screen and both added over
## everything else. Neither is in the scene because both are built out of nodes
## whose shape depends on their contents.
func _build_overlays() -> void:
	_card_stage = CardStage.build(_controller)
	_root.add_child(_card_stage)

	# The dice, on the LEFT. The card stage is on the right and the camera keeps
	# the active piece in the middle, so this is the one part of the screen a roll
	# can land on without covering either the thing it happened to or the card
	# explaining what it meant.
	var dice := DiceView.build(_controller)
	# Sized by its own contents — a caption, a table and a total — so the panel is
	# anchored at one corner and left to be as big as it needs. Anchoring all four
	# and stating offsets would be stating a size the panel already knows.
	dice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	dice.position = Vector2(48.0, dice.position.y)
	dice.grow_horizontal = Control.GROW_DIRECTION_END
	dice.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(dice)

	# A Control rather than a Panel: the dimmer under the sheet is a shader, and
	# the sheet itself brings its own frame.
	_sheet_layer = Control.new()
	_sheet_layer.name = "SheetLayer"
	_sheet_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_layer.visible = false
	# STOP, unlike everything else in this file: the sheet is the one overlay that
	# is a place you have GONE rather than something shown to you, and a board
	# click through it would move a piece the player cannot see.
	_sheet_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_sheet_layer)

	var dim := UiMotion.overlay(_sheet_layer, UiMotion.SHADER_DREAD)
	if dim != null:
		dim.material.set_shader_parameter(&"centre_dim", 0.82)

	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet_layer.add_child(centre)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override(&"separation", 12)
	centre.add_child(column)

	_sheet = CharacterSheet.build(true)
	column.add_child(_sheet)

	var close := Button.new()
	close.name = "CloseSheetButton"
	close.text = "Close"
	close.icon = UiSkin.icon(UiSkin.ICON_CANCEL)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func() -> void: _sheet_button.button_pressed = false)
	UiMotion.wire_hover(close)
	column.add_child(close)


## Icons on the verbs, and a glint on everything with a hover.
##
## The icon is not decoration: Move, Open Door and End Turn are buttons a player
## reaches for in a hurry every turn for a whole match, and after the first match
## they are found by shape rather than read.
func _dress_buttons() -> void:
	_move_button.icon = UiSkin.verb_icon(&"move")
	_open_door_button.icon = UiSkin.verb_icon(&"door")
	_end_turn_button.icon = UiSkin.verb_icon(&"end_turn")
	_cancel_button.icon = UiSkin.icon(UiSkin.ICON_CANCEL)
	_sheet_button.icon = UiSkin.icon(UiSkin.ICON_SHEET)
	_log_button.icon = UiSkin.icon(UiSkin.ICON_LOG)
	(%LeaveButton as Button).icon = UiSkin.icon(UiSkin.ICON_EXIT)
	(%RotateButton as Button).icon = UiSkin.icon(UiSkin.ICON_ROTATE)
	(%SatchelIcon as TextureRect).texture = UiSkin.icon(UiSkin.ICON_SATCHEL)
	(%SatchelIcon as TextureRect).modulate = UiSkin.INK_DIM

	# Tooltips on everything that is only a picture. A HUD is allowed to be terse;
	# it is not allowed to be a quiz, and an icon nobody can name is a control
	# nobody presses. Both of these must be PASS rather than IGNORE — a tooltip is
	# only offered by a Control that sees the pointer — and PASS lets the click
	# carry on down to the board, which is the rule this file is built around.
	_action_pips.mouse_filter = Control.MOUSE_FILTER_PASS
	(%SatchelIcon as TextureRect).mouse_filter = Control.MOUSE_FILTER_PASS
	(%SatchelIcon as TextureRect).tooltip_text = \
		"Your satchel. Taking something off the floor costs an action; using, giving and dropping are free."
	_draft_badge.mouse_filter = Control.MOUSE_FILTER_PASS

	# One pass rather than one line each, so a button added to the scene later is
	# dressed by existing.
	for node in _root.find_children("*", "Button", true, false):
		UiMotion.wire_hover(node as Button)
	# Ellipsis on the two rows whose text is an ITEM's name, and only those: an
	# overrun behaviour also lets Godot shrink a button below its own label, which
	# on a fixed row is what was wanted and everywhere else is a button that loses
	# its words. Both rows carry the full name in a tooltip — see _render_satchel.
	for button in _item_buttons + _floor_buttons:
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

#endregion


#region Choosing an action
# Step one is a verb, step two is a target on the board. Nothing is sent until
# both are in — and the server re-checks both anyway.

func _choose_action(action: Action) -> void:
	if not _controller.can_act_locally() or _controller.has_pending_draft():
		return
	_action = action
	_render()


func _cancel_action() -> void:
	if _action == Action.NONE:
		return
	_action = Action.NONE
	_render()


## The verbs that need no target, so they resolve on the spot.

func _on_end_turn_pressed() -> void:
	_action = Action.NONE
	_selected_item = -1
	_controller.request_end_turn()

#endregion


#region The satchel
# Clicking an item opens it; the row underneath is what can be done with it. Use
# and Discard resolve on the spot, Give needs a piece picked on the board.

func _on_item_slot_pressed(slot: int) -> void:
	var items := _local_items()
	if slot >= items.size():
		return
	# Clicking the open one closes it, which is the obvious thing for it to do.
	_selected_item = -1 if items[slot].item_uid == _selected_item else items[slot].item_uid
	_action = Action.NONE
	_render()


func _close_item() -> void:
	_selected_item = -1
	_action = Action.NONE
	_render()


func _on_use_pressed() -> void:
	var uid := _selected_item
	_close_item()
	_controller.request_use_item(uid)


func _on_drop_pressed() -> void:
	var uid := _selected_item
	_close_item()
	_controller.request_drop_item(uid)


## Picking something up needs no confirmation step: the item is right there and
## the button already says which one.
func _on_floor_slot_pressed(slot: int) -> void:
	var here := _controller.floor_here()
	if slot >= here.size():
		return
	_close_item()
	_controller.request_take_item(here[slot].item_uid)


## The local seat's satchel — the one the row shows. Empty unless it is our turn:
## another seat's satchel is none of our business to act on, and showing it while
## the buttons do nothing would be a lie.
func _local_items() -> Array[Item]:
	if not _controller.can_act_locally():
		return [] as Array[Item]
	return _controller.get_items().items_of(Session.local_slot_id())


## A target was clicked. The kind is checked against the verb rather than
## trusted: [BoardView] only ever offers what this script asked it to, but a
## stale click arriving after a re-render should do nothing rather than something
## surprising.
func _on_target_picked(kind: StringName, id: int) -> void:
	# Cleared BEFORE the intent goes out, not after: in solo the intent resolves
	# synchronously and re-renders on the way back, and the verb must already be
	# spent by then or the board re-lights targets for a pick that is over.
	var chosen := _action
	var item := _selected_item
	_action = Action.NONE
	if kind == BoardView.PICK_ROOMS and chosen == Action.MOVE:
		_controller.request_move_pawn(id)
	elif kind == BoardView.PICK_DOORS and chosen == Action.OPEN_DOOR:
		_controller.request_open_door(id)
	elif kind == BoardView.PICK_FOES and chosen == Action.ATTACK:
		_controller.request_attack(id)
	elif kind == BoardView.PICK_PAWNS and chosen == Action.GIVE:
		_selected_item = -1
		_controller.request_give_item(item, id)
	_render()


## Escape backs out of one thing at a time, innermost first: the sheet, then a
## card, then a half-made action. Unhandled, so it never steals the key from
## anything focused — and only marked handled when it actually did something,
## or a match with nothing open would swallow the key.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _sheet_button.button_pressed:
		_sheet_button.button_pressed = false
	elif _card_stage != null and _card_stage.is_showing():
		_card_stage.dismiss()
	elif _action != Action.NONE:
		_cancel_action()
	else:
		return
	get_viewport().set_input_as_handled()

#endregion


#region The character sheet

func _on_sheet_toggled(open: bool) -> void:
	_sheet_layer.visible = open
	if open:
		_render_sheet()
		UiMotion.pop_in(_sheet)


## The local seat as it stands right now: its tracks with the clips where damage
## has left them, its satchel in full, its curses and what they are costing it.
## Rendered on opening and on every render while open, so a trait shifting behind
## an open sheet moves the clip on it.
func _render_sheet() -> void:
	var slot_id := Session.local_slot_id()
	var pawn := _controller.get_pawns().get_pawn(slot_id)
	if pawn == null:
		return
	_sheet.render(pawn.character_id, pawn, _controller.get_items(),
		_controller.get_curses(), slot_id)

#endregion


## Cycles the previewed placement. The offered options are already deduplicated,
## so every press visibly changes something.
func _on_rotate_pressed() -> void:
	var count := _controller.pending_options.size()
	if count > 1:
		_controller.request_choose_placement((_controller.pending_choice + 1) % count)


func _on_turn_changed(slot_id: int, round_number: int) -> void:
	_turn_slot_id = slot_id
	_round_number = round_number
	_match_finished = false
	_render()
	_announce_turn()


## Marks the turn beginning, and only the local seat's.
##
## A glint across the menu, and the pulse on the turn label for as long as it
## lasts. Both stop the moment somebody else is on the clock: a HUD where things
## pulse during other people's turns is a HUD where the pulse has stopped meaning
## "you".
func _announce_turn() -> void:
	if _turn_pulse != null and _turn_pulse.is_valid():
		_turn_pulse.kill()
		_turn_pulse = null
	_turn_label.modulate.a = 1.0
	if not Session.is_local_slot(_turn_slot_id) or _match_finished:
		return
	_turn_pulse = UiMotion.breathe(_turn_label)
	UiMotion.sweep(_pawn_panel, UiSkin.GILT, UiMotion.DWELL * 1.6)


## A trait moved. The chip flashes in the direction's colour and the sheet, if it
## is open, slides the clip — the two are the same fact at two levels of detail.
func _on_trait_changed(slot_id: int, trait_id: StringName, delta: int) -> void:
	if not Session.is_local_slot(slot_id):
		return
	var chip: Control = _trait_chips.get(trait_id)
	if chip != null:
		UiMotion.flash(chip, UiSkin.delta_colour(delta))
	_render()


func _on_match_over(standings: Array, winner: StringName) -> void:
	_match_finished = true
	_winner = winner
	_append_line("")
	if winner != &"":
		_append_line("The night belongs to %s." % HauntSide.display_name(winner))
	for i in standings.size():
		var row: Dictionary = standings[i]
		# The placeholder score only means anything in a match that never reached a
		# haunt. Once there is a verdict, what a seat is worth is whether it is still
		# standing at the end of it.
		var worth := str(int(row.get("score", 0)))
		if winner != &"":
			worth = "dead" if bool(row.get("dead", false)) else "standing"
		_append_line("%d. %s — %s" % [i + 1, row["name"], worth])
	_render()


## What the round counter says.
##
## [b]The exploration has no total to count towards[/b], so it does not pretend to
## one — "ROUND 4 / 3" was a lie the moment the cap came off, and "ROUND 4" is the
## honest version of a half of the match that ends when the dungeon decides. Once
## the haunt begins there IS a number, and it is the only clock in the game.
func _round_text() -> String:
	var haunt := _controller.get_haunt()
	if not haunt.running():
		return "ROUND %d" % _round_number
	var left := haunt.rounds_left(_round_number)
	if left <= 0:
		return "ROUND %d — LAST" % _round_number
	return "ROUND %d — %d LEFT" % [_round_number, left]


func _append_line(text: String) -> void:
	_lines.append(text)
	if _lines.size() > MAX_LOG_LINES:
		_lines.remove_at(0)
	_render()


func _render() -> void:
	if not is_node_ready():
		return

	if _match_finished:
		_turn_label.text = "Final standings"
		_turn_label.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
	elif _turn_slot_id >= 0:
		var slot := Session.get_slot(_turn_slot_id)
		# The name and nothing else. "Alice's turn ← you" spent four words saying
		# what the row is FOR — a header that only ever holds the seat on the clock
		# does not also have to say that is what it is holding. Whether it is yours
		# is said in colour and in the pulse, both of which are read faster than a
		# sentence and neither of which takes any room.
		_turn_label.text = slot.display_name if slot != null else "Seat %d" % _turn_slot_id
		_turn_label.add_theme_color_override(&"font_color",
			UiSkin.GILT if Session.is_local_slot(_turn_slot_id) else UiSkin.INK_BRIGHT)
		_round_label.text = _round_text()

	_render_traits()
	_render_curses()
	_render_pawn()
	_render_draft()
	if _sheet_layer.visible:
		_render_sheet()
	_log.text = "\n".join(_lines)
	_log.scroll_to_line(maxi(_log.get_line_count() - 1, 0))


## The local seat's four numbers, in the header and therefore on screen the whole
## time — including while somebody else is moving, which is exactly when a player
## most wants to know what their character is still worth.
func _render_traits() -> void:
	var pawn := _controller.get_pawns().get_pawn(Session.local_slot_id())
	for trait_id in Traits.ALL:
		var chip: Control = _trait_chips[trait_id]
		chip.visible = pawn != null
		if pawn != null:
			_chip_value(chip).text = "%d" % pawn.trait_value(trait_id)


## The dread, and what the local seat is carrying of it.
##
## Beside the traits and always on screen for the same reason they are: it is the
## number the curse roll has to beat at the end of any turn a curse comes up in,
## it belongs to the whole table, and there is nothing anybody can do about it. A
## number you can only watch belongs where it can be watched. What the seat's own
## curses ARE is a line on the character sheet, which is where there is room to
## say what each one costs.
func _render_curses() -> void:
	var curses := _controller.get_curses()
	_chip_value(_curse_chip).text = "%d/%d" % [curses.drawn, CurseCatalog.size()]
	var glyph := _curse_chip.get_node(^"Glyph") as TextureRect
	# Two states and no scale between them: the clock is either running or it has
	# already gone off, and a gradient would make the second unremarkable.
	glyph.modulate = UiSkin.DREAD if curses.broken else UiSkin.BLOOD
	_curse_chip.tooltip_text = "The dungeon has noticed." if curses.broken \
		else "The curse roll must beat %d." % curses.threshold()


## The local seat's piece, and either the menu of verbs or the prompt for the
## target of the one already chosen.
##
## This is also where the board is told what to light up. [method
## BoardView.begin_pick] ignores an offer identical to the one it is already
## showing, so calling it on every render — and [method _render] runs on every
## log line — costs nothing and keeps the two in step with no extra bookkeeping.
func _render_pawn() -> void:
	# A pending pick hides the menu for the same reason a pending draft does: there
	# is exactly one thing this seat may do and it is not on this row. The cards are
	# on the stage, in the middle of the screen, waiting.
	var picking_card := _controller.pending_pick_count > 0 \
		and Session.is_local_slot(_controller.pending_pick_slot)
	var acting := _controller.can_act_locally() \
		and not _controller.has_pending_draft() and not picking_card
	if not acting:
		_action = Action.NONE
		_selected_item = -1
	_pawn_panel.visible = acting

	var targets := _controller.move_targets() if acting else PackedInt32Array()
	var foe_ids := _controller.attack_targets() if acting else PackedInt32Array()
	var give_targets := _controller.give_targets() if acting else PackedInt32Array()
	var door_ids := PackedInt32Array()
	if acting:
		for door in _controller.doors_here():
			door_ids.append(door.door_id)

	# A verb whose targets have gone — the last action spent the budget, a
	# placement sealed the only door here, the seat we were handing to walked off
	# — is no longer a choice to be halfway through.
	if (_action == Action.MOVE and targets.is_empty()) \
			or (_action == Action.OPEN_DOOR and door_ids.is_empty()) \
			or (_action == Action.ATTACK and foe_ids.is_empty()) \
			or (_action == Action.GIVE and give_targets.is_empty()):
		_action = Action.NONE

	match _action:
		Action.MOVE:
			_board.begin_pick(BoardView.PICK_ROOMS, targets)
			_prompt_label.text = "Click a room to move into."
		Action.OPEN_DOOR:
			_board.begin_pick(BoardView.PICK_DOORS, door_ids)
			_prompt_label.text = "Click a door to open."
		Action.ATTACK:
			_board.begin_pick(BoardView.PICK_FOES, foe_ids)
			_prompt_label.text = "Click what to swing at."
		Action.GIVE:
			_board.begin_pick(BoardView.PICK_PAWNS, give_targets)
			_prompt_label.text = "Click who to hand it to."
		_:
			_board.end_pick()

	if not acting:
		_render_satchel(give_targets)
		return

	var pawn := _controller.active_pawn()
	var room := _controller.get_board().get_room(pawn.room_id) if pawn != null else null
	var owes_roll := _controller.owes_roll_locally()
	_moves_label.text = "The dice are yours to throw." if owes_roll \
		else "%s stands in %s" % [
			Catalog.display_name(pawn.character_id) if pawn != null else "—",
			RoomCatalog.display_name(room.def_id) if room != null else "the dark",
		]
	_render_pips(_controller.active_actions_left(),
		pawn.action_budget() if pawn != null else 0)

	# The menu and the prompt are the same row in two states, never both at once:
	# once a verb is chosen the only things left to do are pick a target or back
	# out of it.
	var picking := _action != Action.NONE
	_move_button.visible = not picking
	_move_button.disabled = targets.is_empty()
	_open_door_button.visible = not picking
	_open_door_button.disabled = door_ids.is_empty()
	# Hidden rather than greyed out, and it is the only verb that is. Every other one
	# is something you always have and sometimes cannot use; Attack is one that does
	# not exist at all until something is standing in front of you.
	_attack_button.visible = not picking and not foe_ids.is_empty()
	_end_turn_button.visible = not picking
	# You cannot walk away from your own event. The server refuses it too — this
	# is only so the button does not have to be pressed to find that out. The Roll
	# button itself lives under the card, where the thing it is rolling for is.
	_end_turn_button.disabled = owes_roll
	_end_turn_button.tooltip_text = "Throw the dice on the card first." if owes_roll else ""
	_prompt_label.visible = picking
	_cancel_button.visible = picking
	_render_satchel(give_targets)


## The turn budget, as pips rather than as "2 of 4".
##
## A number has to be read; a row of pips is counted at a glance, which matters
## because the budget is checked before every single click of a turn. Rebuilt only
## when the BUDGET changes — spending an action dims a pip rather than replacing
## the row, so the one that just went out can be seen going out.
func _render_pips(left: int, budget: int) -> void:
	if _pips.size() != budget:
		for pip in _pips:
			pip.queue_free()
		_pips.clear()
		for i in budget:
			var pip := Panel.new()
			pip.custom_minimum_size = Vector2(11, 11)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_action_pips.add_child(pip)
			_pips.append(pip)
	for i in _pips.size():
		var spent := i >= left
		_pips[i].add_theme_stylebox_override(&"panel",
			UiSkin.flat(UiSkin.STONE_DEEP if spent else UiSkin.GILT, 6))
	_action_pips.tooltip_text = "%d of %d actions left" % [left, budget]


## Three slots, always in the same places, filled or empty. A satchel that moved
## its buttons about as items came and went would be unclickable.
func _render_satchel(give_targets: PackedInt32Array) -> void:
	var items := _local_items()
	if _controller.get_items().find(Session.local_slot_id(), _selected_item) == null:
		_selected_item = -1 # Used up, handed over or thrown away under us.

	for slot in _item_buttons.size():
		var button := _item_buttons[slot]
		var held: Item = items[slot] if slot < items.size() else null
		button.text = held.label() if held != null else "—"
		# The full name in the tooltip, because the label is trimmed to an ellipsis
		# when it does not fit and a satchel slot is narrow by design.
		button.tooltip_text = "%s — %s" % [held.label(), held.def().blurb] if held != null else ""
		button.disabled = held == null
		button.button_pressed = held != null and held.item_uid == _selected_item

	var carried := _controller.get_items().count(Session.local_slot_id())
	_satchel_label.text = "%d / %d" % [carried, Inventory.CAPACITY]
	_render_floor()

	var open := _controller.get_items().find(Session.local_slot_id(), _selected_item)
	_item_row.visible = open != null and _action == Action.NONE
	if open == null:
		return

	var def := open.def()
	_item_label.text = "%s — %s" % [open.label(), def.blurb]
	_drop_button.disabled = false
	# Offered greyed out rather than hidden: an item that cannot be used right now
	# is worth knowing about, and an option that appears and disappears is worse
	# than one that is visibly unavailable.
	_use_button.disabled = not open.can_be_used() or not ItemEffects.can_apply(
		def.effect, def.effect_args, _controller.effect_context(Session.local_slot_id()))
	_give_button.disabled = give_targets.is_empty()


## What previous visitors left behind, and whether it can be picked up. Unlike
## every other satchel verb, taking costs an action — so the buttons go dead when
## the budget does, and say why by simply being unavailable.
func _render_floor() -> void:
	var here := _controller.floor_here()
	_floor_row.visible = not here.is_empty()
	if here.is_empty():
		return

	var can_take := _controller.can_take()
	_floor_label.text = "On the floor" if can_take else "On the floor (no room, or no action)"
	for slot in _floor_buttons.size():
		var button := _floor_buttons[slot]
		var item: Item = here[slot] if slot < here.size() else null
		button.visible = item != null
		if item != null:
			button.text = item.label()
			button.tooltip_text = "%s — %s" % [item.label(), item.def().blurb]
			button.disabled = not can_take

	# A floor has no capacity, so say how much is not shown rather than pretending
	# the four on offer are all of it.
	var hidden := here.size() - _floor_buttons.size()
	_floor_more_label.visible = hidden > 0
	if hidden > 0:
		_floor_more_label.text = "+%d more" % hidden


## A drafted room has to be placed before anything else can happen, so while one
## is pending the turn menu goes away rather than sitting there dead.
func _render_draft() -> void:
	var choosing := _controller.is_choosing_locally()

	_draft_panel.visible = choosing
	if not choosing:
		return
	# The symbol is shown WITH the room, before it is placed — you are about to
	# walk into it, and knowing what is printed in its corner is the difference
	# between a placement and a decision. As a badge rather than as a glyph in the
	# text, because it is the one thing in that sentence worth seeing first.
	var symbol := RoomCatalog.symbol_of(_controller.pending_def_id)
	_draft_badge.visible = symbol != RoomSymbol.NONE
	_draft_badge.texture = UiSkin.symbol_icon(symbol)
	_draft_badge.modulate = UiSkin.symbol_colour(symbol)
	_draft_badge.tooltip_text = "%s — you draw one the first time anybody walks in, and it stops you where you stand." % RoomSymbol.display_name(symbol)
	_draft_label.text = "Drafted %s%s — option %d of %d" % [
		RoomCatalog.display_name(_controller.pending_def_id),
		"  ·  %s" % RoomSymbol.display_name(symbol) if symbol != RoomSymbol.NONE else "",
		_controller.pending_choice + 1, _controller.pending_options.size(),
	]
