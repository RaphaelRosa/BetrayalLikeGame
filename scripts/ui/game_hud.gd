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
## Only on screen while the board has been pushed off what it was following — see
## [method _build_recentre_button].
var _recentre_button: Button = null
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

## Who is on screen and who is not — see [HudStage]. Every overlay below is a
## layer of it, and none of them sets its own visibility.
var _stage: HudStage = null
var _card_stage: CardStage = null
var _dice: DiceView = null
var _banner: TurnBanner = null
var _curse: CurseRoll = null
var _herald: PhaseHerald = null
var _result: MatchResult = null
var _sheet_layer: Control = null
var _sheet: CharacterSheet = null
## The Esc menu: Leave Match lives here now, Settings will. The button's toggle
## state IS the open/closed state, exactly as the sheet's is.
var _menu_layer: Control = null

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
	# Both halves of the match announce themselves. Connected here rather than in
	# _ready for the reason everything else in this method is: the controller emits
	# before this script's @onready vars have resolved, and the first of these is
	# the very first thing that happens in a match.
	controller.exploration_begun.connect(_on_exploration_begun)
	controller.haunt_begun.connect(_on_haunt_begun)
	# And the whole table having finished reading one. The only thing that takes a
	# herald down in an ordinary match — see [PhaseHerald].
	controller.herald_closed.connect(_on_herald_closed)
	# The dungeon's turn is announced exactly as a seat's is. It is the one turn in
	# the round with nobody's name on it, and it used to arrive as a line in a log
	# that is off by default while monsters crossed the board behind it.
	controller.dungeon_turn_begun.connect(_on_dungeon_turn_begun)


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
	_build_recentre_button()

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
	# Leave Match is IN the menu now, not on the bar — see _build_menu.
	%MenuButton.toggled.connect(_on_menu_toggled)

	# Last, because it walks the rows above and has to find them wired.
	_dress_buttons()

	# [b]Every signal that can change what this seat MAY DO belongs in this list.[/b]
	# It is not a list of interesting events — it is the answer to "when could the
	# turn menu have gone out of date", and a signal missing from it is a menu left
	# offering something the server will refuse.
	#
	# [code]cards_offered[/code] and [code]curse_roll_owed[/code] were both missing,
	# and both had the same symptom: three backs went down in the middle of the
	# screen, or the dungeon's dice did, and the turn menu stayed live underneath
	# them offering End Turn. Neither is a state a player can act in.
	for signal_name in ["board_changed", "pawns_changed", "items_changed", "draft_offered",
			"draft_choice_changed", "draft_cleared", "cards_offered", "card_drawn",
			"curses_changed", "curse_roll_owed", "curse_thrown", "curse_rolled",
			"foes_changed", "haunt_begun", "exploration_begun", "herald_closed"]:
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
			else tr("%s — dice on any %s roll.") % [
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


## Every overlay, and the one thing that decides which of them is on screen.
##
## [b]Nothing here sets its own visibility.[/b] Each of these answers whether it
## HAS anything to show and [HudStage] settles who gets the screen — see the note
## at the top of that file. Before it, a turn banner would wipe across a card
## somebody was still reading with the last turn's dice settling underneath it,
## because no part of the interface knew what any other part was doing.
##
## None of them is in the scene, because all of them are built out of nodes whose
## shape depends on their contents.
func _build_overlays() -> void:
	# Added after the scene's own Margin, so everything it holds draws over the
	# header and the turn menu. Within it, [constant HudStage.ORDER] is the order.
	_stage = HudStage.build()
	_root.add_child(_stage)
	# The chrome is the one layer that is NOT adopted: it lives in the scene and
	# keeps its place in the tree, and only the question of whether it is on screen
	# is taken over. It always wants to be — it is only ever taken off.
	_stage.add_layer(HudStage.CHROME, $HUD/Root/Margin, func() -> bool: return true, false)

	# The dice, on the LEFT. The card stage is on the right and the camera keeps
	# the active piece in the middle, so this is the one part of the screen a roll
	# can land on without covering either the thing it happened to or the card
	# explaining what it meant.
	_dice = DiceView.build(_controller, _stage)
	# Sized by its own contents — a caption, a table and a total — so the panel is
	# anchored at one corner and left to be as big as it needs. Anchoring all four
	# and stating offsets would be stating a size the panel already knows.
	_dice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_dice.position = Vector2(48.0, _dice.position.y)
	_dice.grow_horizontal = Control.GROW_DIRECTION_END
	_dice.grow_vertical = Control.GROW_DIRECTION_BOTH
	_stage.add_layer(HudStage.DICE, _dice, _dice.wants_screen)

	_card_stage = CardStage.build(_controller, _stage)
	_stage.add_layer(HudStage.CARD, _card_stage, _card_stage.wants_screen)
	# An event's dice are the CARD's dice: the stage throws them docked to the
	# card, and the panel on the left stands aside for exactly those. This is the
	# one place that knows both parties — see [member DiceView.claim].
	_dice.claim = _card_stage.claims_roll

	_banner = TurnBanner.build(_stage)
	_stage.add_layer(HudStage.BANNER, _banner, _banner.wants_screen)

	# Built by the card stage and put ABOVE the banner. Three backs are the one
	# thing the whole match is stopped waiting for, and nothing may cover them —
	# see [constant HudStage.PICK].
	_stage.add_layer(HudStage.PICK, _card_stage.picks, _card_stage.wants_pick)

	# The dungeon's dice, dead centre and above the banner. It does NOT cover the
	# dice panel it is a verdict on — see [constant HudStage.CURSE].
	_curse = CurseRoll.build(_controller, _stage)
	_stage.add_layer(HudStage.CURSE, _curse, _curse.wants_screen)

	_herald = PhaseHerald.build(_controller, _stage)
	_stage.add_layer(HudStage.HERALD, _herald, _herald.wants_screen)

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
	# The toggle IS the state: the sheet has no life of its own beyond the button
	# that opens it, so that is what the stage asks.
	_stage.add_layer(HudStage.SHEET, _sheet_layer,
		func() -> bool: return _sheet_button.button_pressed)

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

	# The Esc menu. A place you have GONE, like the sheet — STOP, its own dim,
	# and the button's toggle state is the whole of its state.
	_menu_layer = _build_menu()
	_stage.add_layer(HudStage.MENU, _menu_layer,
		func() -> bool: return (%MenuButton as Button).button_pressed)

	# Last of all, and it covers the lot. Nothing that was open during the match is
	# worth being on top of the end of it.
	_result = MatchResult.build(_stage)
	_stage.add_layer(HudStage.RESULT, _result, _result.wants_screen)

	# What being covered MEANS is a different answer for each layer, and this is the
	# one place that knows both halves of it. Dice belong to the turn that has just
	# finished and are gone for good; a card is something you have not finished
	# reading and comes back.
	_stage.layer_changed.connect(_on_layer_changed)
	_stage.refresh()


## Icons on the verbs, and a glint on everything with a hover.
##
## The icon is not decoration: Move, Open Door and End Turn are buttons a player
## reaches for in a hurry every turn for a whole match, and after the first match
## they are found by shape rather than read.
## The way back, for a player who has slid the board aside or pulled it right out
## to see the whole dungeon. Space does it too — this is the same verb offered to
## a hand that is already on the mouse.
##
## Built here rather than put in the scene because it is only ever on screen when
## it has something to do: a button that says "back" while nothing has moved is a
## button that teaches the player it means nothing. It sits at the far end of the
## bottom row, away from the three that are always there, so it never appears
## under a finger reaching for Menu.
func _build_recentre_button() -> void:
	_recentre_button = Button.new()
	_recentre_button.name = "RecentreButton"
	_recentre_button.text = "Back to the Action"
	_recentre_button.tooltip_text = "Space — put the board back on whoever is taking their turn."
	_recentre_button.visible = false
	_recentre_button.pressed.connect(_board.recentre)
	var row := %SheetButton.get_parent() as HBoxContainer
	row.add_child(_recentre_button)
	row.move_child(_recentre_button, 0)
	_board.adrift_changed.connect(
		func(adrift: bool) -> void: _recentre_button.visible = adrift)


func _dress_buttons() -> void:
	_move_button.icon = UiSkin.verb_icon(&"move")
	_open_door_button.icon = UiSkin.verb_icon(&"door")
	_end_turn_button.icon = UiSkin.verb_icon(&"end_turn")
	_cancel_button.icon = UiSkin.icon(UiSkin.ICON_CANCEL)
	_sheet_button.icon = UiSkin.icon(UiSkin.ICON_SHEET)
	_log_button.icon = UiSkin.icon(UiSkin.ICON_LOG)
	# No icon on the Menu toggle: the exit sign moved into the menu with the verb
	# it belongs to.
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
		var button := node as Button
		UiMotion.wire_hover(button)
		# And none of them takes the keyboard. A focused Button answers Space
		# itself, so the last verb pressed would swallow the key that puts the
		# board back — and press itself again while it was at it. Nothing in a
		# match is reached by tabbing; every one of these is a thing pointed at.
		button.focus_mode = Control.FOCUS_NONE
	# Ellipsis on the two rows whose text is an ITEM's name, and only those: an
	# overrun behaviour also lets Godot shrink a button below its own label, which
	# on a fixed row is what was wanted and everywhere else is a button that loses
	# its words. Both rows carry the full name in a tooltip — see _render_satchel.
	for button in _item_buttons + _floor_buttons:
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_dress_slots()


## The satchel and the floor as SLOTS rather than as buttons.
##
## They wore the button plate, which is the shape of a thing you press — so three
## empty satchel slots read as three things to press that do nothing, and a full
## one read as a press rather than as a card you are holding. On a table a satchel
## is a row of places a card GOES, and the pack has a frame that is exactly that.
##
## Done here in code rather than in the scene because it is one rule applied to
## seven controls, and seven copies of it in a .tscn is seven things to keep in
## step.
func _dress_slots() -> void:
	for button in _item_buttons + _floor_buttons:
		# 68, which is the slot frame's own minimum — its corners are 34 px and a
		# 9-slice cannot draw them smaller. Anything shorter would silently inflate
		# to this anyway; stating it is what stops the row from mysteriously growing.
		button.custom_minimum_size.y = 68.0
		button.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		# The slot frame, dark, for the resting state — a recess. Hover and press
		# warm it the way the button plate does, so it is still obviously live when
		# there is something in it.
		button.add_theme_stylebox_override(&"normal",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.STONE_LIT, UiSkin.SLOT_PAD))
		button.add_theme_stylebox_override(&"hover",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.GILT.darkened(0.25), UiSkin.SLOT_PAD))
		button.add_theme_stylebox_override(&"pressed",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.GILT, UiSkin.SLOT_PAD))
		button.add_theme_stylebox_override(&"focus",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.GILT.darkened(0.25), UiSkin.SLOT_PAD))
		# An EMPTY slot is the disabled state, and it must not look broken — a slot
		# with nothing in it is a normal thing for a satchel to have.
		button.add_theme_stylebox_override(&"disabled",
			UiSkin.sliced(UiSkin.FRAME_SLOT, UiSkin.STONE, UiSkin.SLOT_PAD))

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


## Escape backs out of one thing at a time, innermost first: the menu, the
## sheet, then a card, then a half-made action — and with nothing left to back
## out of, it OPENS the menu, which is what makes it the Esc menu. Unhandled, so
## it never steals the key from anything focused. Always handled: every branch
## now does something.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	var menu := %MenuButton as Button
	if menu.button_pressed:
		menu.button_pressed = false
	elif _sheet_button.button_pressed:
		_sheet_button.button_pressed = false
	elif _card_stage != null and _card_stage.is_showing():
		_card_stage.dismiss()
	elif _action != Action.NONE:
		_cancel_action()
	else:
		menu.button_pressed = true
	get_viewport().set_input_as_handled()

#endregion


#region The Esc menu

## The match, set aside for a moment. Nothing in here is a turn action: Leave
## Match moved off the bar because a destructive verb sitting beside Character
## and Log was a misclick waiting to happen, and Settings will join it — the
## menu exists so both have somewhere to be together.
func _build_menu() -> Control:
	var layer := Control.new()
	layer.name = "MenuLayer"
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.visible = false
	# STOP, like the sheet: a board click through the pause is a piece moved by
	# somebody who thought the match was set aside.
	layer.mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := UiMotion.overlay(layer, UiMotion.SHADER_DREAD)
	if dim != null:
		dim.material.set_shader_parameter(&"centre_dim", 0.82)

	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(centre)

	var panel := FramedPanel.new()
	panel.name = "MenuPanel"
	panel.weight = FramedPanel.Weight.HEAVY
	centre.add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 44)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.add_theme_constant_override(&"separation", 14)
	margin.add_child(column)

	var title := Label.new()
	title.name = "Title"
	title.text = "Menu"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	title.add_theme_color_override(&"font_color", UiSkin.INK_BRIGHT)
	column.add_child(title)

	var resume := Button.new()
	resume.name = "ResumeButton"
	resume.text = "Back to the Match"
	resume.icon = UiSkin.icon(UiSkin.ICON_CANCEL)
	resume.custom_minimum_size = Vector2(280, 52)
	resume.pressed.connect(func() -> void: (%MenuButton as Button).button_pressed = false)
	UiMotion.wire_hover(resume)
	column.add_child(resume)

	# Settings will slot in here, between resuming and leaving — the ordinary
	# thing above the destructive one.

	var leave := Button.new()
	leave.name = "LeaveButton"
	leave.text = "Leave Match"
	leave.icon = UiSkin.icon(UiSkin.ICON_EXIT)
	leave.custom_minimum_size = Vector2(280, 52)
	leave.pressed.connect(Session.leave)
	UiMotion.wire_hover(leave)
	column.add_child(leave)

	return layer


func _on_menu_toggled(open: bool) -> void:
	# The button is the state and [HudStage] reads it — the same single answer the
	# sheet has.
	if _stage != null:
		_stage.refresh()
	if open and _menu_layer != null:
		UiMotion.pop_in(_menu_layer.get_node(^"Centre"))

#endregion


#region The character sheet

func _on_sheet_toggled(open: bool) -> void:
	# The button is the state and [HudStage] reads it — see [method _build_overlays].
	# Setting the layer's visibility here as well would be a second opinion about
	# something there is now exactly one answer to.
	if open:
		_render_sheet()
	if _stage != null:
		_stage.refresh()
	if open:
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
	_raise_banner()


## The turn transition itself: a band across the screen saying whose turn it is.
##
## [b]Nothing is cleared away by hand here.[/b] It used to be — the card was
## dismissed first if the incoming seat was an AI one — and that was a patch over
## the real problem, which was that four overlays could want the middle of the
## screen and none of them knew about the others. The banner now simply says it is
## playing, and [HudStage] takes the screen off the card and the dice for as long
## as it is. What happens to each of them when it does is in
## [method _on_layer_changed].
func _raise_banner() -> void:
	if _banner == null or _match_finished or _turn_slot_id < 0:
		return
	if _result != null and _result.is_showing():
		return
	_banner.announce(_turn_slot_id, _banner_subtitle())


## What being taken off the screen means, layer by layer.
##
## The stage knows WHO is on screen and deliberately not what any of them is, so
## this is where the two halves are joined — and it is a short list on purpose. A
## layer that needs a paragraph here is a layer that is doing something the model
## does not cover, and that is worth finding out about.
func _on_layer_changed(layer: StringName, shown: bool) -> void:
	if layer == HudStage.DICE and not shown and _dice != null:
		# Gone for good. Dice belong to the turn they were thrown in, and a throw
		# that came back out from behind a turn banner would be the answer to a
		# question the table has stopped asking.
		_dice.withdraw()
	elif layer == HudStage.CARD and _card_stage != null:
		if shown:
			# Back, and seen coming back. A card is something you have not finished
			# reading — its own clock is what ends it, not somebody else's turn — so
			# it returns, and it slides rather than cuts.
			_card_stage.re_enter()
		else:
			# The card left — dismissed, timed out, or the flow moved past it — and
			# the turn menu it was holding down (see _render_pawn) may come back.
			_render()
	elif layer == HudStage.BANNER and not shown:
		# The transition has finished, and only now is the seat open for
		# business — the turn menu waits this moment out (see _render_pawn), so
		# the band never wipes across the verbs it is announcing.
		_render()


## The dungeon opens. The very first thing that happens in a match, and the server
## holds every peer for [constant MatchController.HERALD_BEAT] while it plays — so
## no piece moves under it and the first turn's banner does not land on top of it.
func _on_exploration_begun() -> void:
	if _herald != null:
		_herald.open_exploration()


## And the track broke. The same announcement in the same shape, in the dungeon's
## colour, with the night's own words on it.
func _on_haunt_begun(_haunt_id: StringName) -> void:
	if _herald != null:
		_herald.open_haunt(_controller.get_haunt(), Session.local_slot_id())


func _on_herald_closed() -> void:
	if _herald != null:
		_herald.close()


## The dungeon takes its turn. Announced with the same banner, in its own colour,
## and the camera follows whatever moves — see [BoardView]'s focus.
func _on_dungeon_turn_begun(round_no: int) -> void:
	_round_number = round_no
	_turn_slot_id = -1
	_render()
	if _banner != null and not _match_finished:
		var haunt := _controller.get_haunt()
		var left := haunt.rounds_left(round_no)
		_banner.announce_dungeon(tr("ROUND %d  ·  %s") % [
			round_no, tr("LAST ROUND") if left <= 0 else tr("%d LEFT") % left])


## The line under the name: which round it is, and who is standing up.
##
## The ROUND only, not [method _round_text] — the doom countdown lives in the
## header and it does not fit the plaque's opening beside a character's name. A
## banner is a title, and a title that has to be trimmed is a title that said too
## much.
func _banner_subtitle() -> String:
	var pawns := _controller.get_pawns()
	if pawns.is_dead(_turn_slot_id):
		# Said before the turn is spent rather than after, because a turn that is
		# only a piece failing to get up is over before anybody looks at the log.
		return tr("ROUND %d  ·  does not get up") % _round_number
	var pawn := pawns.get_pawn(_turn_slot_id)
	if pawn == null:
		return tr("ROUND %d") % _round_number
	return tr("ROUND %d  ·  %s") % [_round_number, Catalog.display_name(pawn.character_id)]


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
	# Everything that was mid-sentence when the night ended stops there. A banner
	# announcing a turn nobody will take and a card about a match that is over are
	# both worse than nothing, and the result screen goes over the top of them
	# whatever they do — so they come down rather than being covered up.
	if _banner != null:
		_banner.withdraw()
	if _herald != null:
		_herald.withdraw()
	if _curse != null:
		_curse.withdraw()
	if _card_stage != null:
		_card_stage.dismiss()
	if _turn_pulse != null and _turn_pulse.is_valid():
		_turn_pulse.kill()
		_turn_pulse = null
		_turn_label.modulate.a = 1.0
	if _result != null:
		_result.show_result(standings, winner, _controller.get_haunt(),
			Session.local_slot_id(), _controller.goal_context(_round_number))
	_append_line("")
	if winner != &"":
		_append_line(tr("The night belongs to %s.") % HauntSide.display_name(winner))
	for i in standings.size():
		var row: Dictionary = standings[i]
		# The placeholder score only means anything in a match that never reached a
		# haunt. Once there is a verdict, what a seat is worth is whether it is still
		# standing at the end of it.
		var worth := str(int(row.get("score", 0)))
		if winner != &"":
			worth = tr("dead") if bool(row.get("dead", false)) else tr("standing")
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
		return tr("ROUND %d") % _round_number
	var left := haunt.rounds_left(_round_number)
	if left <= 0:
		return tr("ROUND %d — LAST") % _round_number
	return tr("ROUND %d — %d LEFT") % [_round_number, left]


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
	elif _controller.dungeon_turn:
		# The one turn in the round with nobody's name on it. The header says so
		# rather than leaving the last seat's name up over somebody else's move.
		_turn_label.text = "The dungeon"
		_turn_label.add_theme_color_override(&"font_color", UiSkin.DREAD)
		_round_label.text = _round_text()
	elif _turn_slot_id >= 0:
		var slot := Session.get_slot(_turn_slot_id)
		# The name and nothing else. "Alice's turn ← you" spent four words saying
		# what the row is FOR — a header that only ever holds the seat on the clock
		# does not also have to say that is what it is holding. Whether it is yours
		# is said in colour and in the pulse, both of which are read faster than a
		# sentence and neither of which takes any room.
		_turn_label.text = slot.display_name if slot != null else tr("Seat %d") % _turn_slot_id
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
		else tr("The curse roll must beat %d.") % curses.threshold()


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
	# The dungeon's dice hide the menu for the same reason a pending pick does: the
	# turn has been handed in, there is exactly one thing this seat may do, and it
	# is not on this row — it is on the panel in the middle of the screen. The
	# server refuses everything else anyway; this is so the buttons do not have to
	# be pressed to find that out.
	var acting := _controller.can_act_locally() \
		and not _controller.has_pending_draft() and not picking_card \
		and _controller.owed_curse_slot < 0 \
		and (_banner == null or not _banner.wants_screen()) \
		and not (_card_stage != null and _card_stage.is_showing())
	# The last two lines: the menu waits out the transition, and it stays down
	# while a card is on the stage. A turn's verbs appearing under the band that
	# is still announcing the turn read as two things happening at once — and a
	# row of greyed-out verbs behind a card owing its dice was a menu answering a
	# question nobody asked; the card IS the turn until it is put away.
	# _on_layer_changed re-renders when either leaves the screen.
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
		else tr("%s stands in %s") % [
			Catalog.display_name(pawn.character_id) if pawn != null else "—",
			RoomCatalog.display_name(room.def_id) if room != null else tr("the dark"),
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
			# A token, not a dot. Round, big enough to be a thing on a mat rather
			# than a bullet in a sentence, and drawn as a rim over a fill so a spent
			# one is visibly the same token turned face down rather than a gap.
			var pip := Panel.new()
			pip.custom_minimum_size = Vector2(18, 18)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_action_pips.add_child(pip)
			_pips.append(pip)
	for i in _pips.size():
		var spent := i >= left
		var token := UiSkin.flat(UiSkin.STONE_DEEP if spent else UiSkin.GILT, 9)
		token.border_width_left = 2
		token.border_width_top = 2
		token.border_width_right = 2
		token.border_width_bottom = 2
		token.border_color = UiSkin.INK_FAINT if spent else UiSkin.GILT.lightened(0.4)
		_pips[i].add_theme_stylebox_override(&"panel", token)
	_action_pips.tooltip_text = tr("%d of %d actions left") % [left, budget]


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
		_floor_more_label.text = tr("+%d more") % hidden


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
	_draft_badge.tooltip_text = (tr("%s — the first piece in gains a step of a trait, and walks on.") % RoomSymbol.display_name(symbol)) if symbol == RoomSymbol.BOON \
		else tr("%s — you draw one the first time anybody walks in, and it stops you where you stand.") % RoomSymbol.display_name(symbol)
	_draft_label.text = tr("Drafted %s%s — option %d of %d") % [
		RoomCatalog.display_name(_controller.pending_def_id),
		"  ·  %s" % RoomSymbol.display_name(symbol) if symbol != RoomSymbol.NONE else "",
		_controller.pending_choice + 1, _controller.pending_options.size(),
	]
