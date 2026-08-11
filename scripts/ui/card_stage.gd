## Where a drawn card is put in front of the table.
##
## Owns the dimmer and exactly one [CardView] at a time, and nothing else. Purely
## presentational: it listens to [MatchController] and never speaks to it, so the
## simulation runs identically with this node absent — which is how every headless
## mode runs it.
##
## [b]The card does not take the board hostage.[/b] The dimmer and the card are
## both [constant Control.MOUSE_FILTER_IGNORE], so every click still reaches the
## board underneath, and the card is anchored to the RIGHT rather than the middle —
## the camera keeps the active piece in the centre of the screen, and a card parked
## on top of it would make "read what happened" and "carry on playing" two things
## you cannot do at once. Only the dismiss button takes the mouse.
##
## [b]An event is shown twice and rebuilt never.[/b] It comes up as a test with its
## whole ladder unlit, and the same card is updated in place when the dice land —
## see [method CardView.mark_outcome]. Rebuilding would blink the card at the exact
## moment the player is reading it.
##
## [b]The dice are thrown by hand.[/b] Between those two showings the card sits
## there with a Roll button under it, and nothing happens until somebody presses
## it (an AI seat presses its own after a think delay). The button appears only
## once the reveal has finished — see [method _offer_roll] — and a card owing a
## throw has no withdrawal timer at all, because it must not take the button with
## it while the whole match is waiting on that press.
##
## [b]The flow putting the card away is a step of the ritual[/b], and the ritual
## is: the card, its dice, its outcome, the card put away, THEN the curse roll,
## THEN the turn transition. So the two facts that mean "the flow has moved past
## this card" — the dungeon's dice being owed, and the turn resolving — both
## clear the stage, and both arrive a whole [method MatchController.card_beat]
## after the card did, because the server holds that beat before either. The
## withdrawal timers below are only the ceiling for a card whose turn is still
## going on around it, and yours is generous because your own turn is yours to
## spend. [code]--flow[/code] asserts the whole ordering.
##
## [b]A turn BEGINNING still must not take a card down[/b] — that fact arrives on
## every peer for every seat, long before anybody has read anything. It is the
## turn RESOLVING, on the far side of the server's beat, that ends the card.
class_name CardStage
extends Control

## How long another seat's card stays up before it withdraws is not a constant
## here at all: it is [method MatchController.card_beat] for the seat that drew it.
##
## That is the point rather than an omission. The server holds the whole table for
## exactly that long before the next turn begins, so the card comes off the stage
## in the same moment the clock starts again — and the beat is longer for a card
## nobody at a keyboard turned over, because nobody spent any time turning it over.
## Two different numbers here would mean either a card vanishing into a pause with
## nothing in it, or one still up while somebody else was already moving.

## How long your own may stay WHILE YOUR TURN IS STILL GOING — the flow ends it
## sooner the moment the turn resolves or the curse roll is owed. Generous,
## because a turn with free verbs left in it is yours to spend reading; finite,
## so a player who wandered off does not come back to a card over their board.
const OWN_SECONDS := 14.0

var _controller: MatchController = null
## Who decides whether this is on screen. Null when there is none — every headless
## mode runs without one, and [code]--hud[/code] builds widgets on their own.
var _hud: HudStage = null
var _dim: ColorRect = null
var _pick_dim: ColorRect = null
var _holder: Control = null
var _card: CardView = null
## The node the face-down row hangs off. Built here, but NOT a child of this node:
## the HUD registers it as [constant HudStage.PICK], a layer of its own that
## nothing is allowed to cover. See [method wants_pick].
var picks: Control = null
## The face-down row and the container that centres it, while a room is offering a
## choice. Both null the rest of the time.
var _backs_centre: CenterContainer = null
var _backs_row: HBoxContainer = null
## How far each back is currently lifted, so a hover tween knows what it is
## undoing. A container owns its children's positions and would fight a tween that
## kept adding to them.
var _lifted: Dictionary[Button, float] = {}
var _buttons: HBoxContainer = null
var _dismiss: Button = null
var _roll: Button = null
## The card's own dice, docked flush against its left edge. An event's dice are
## the CARD's dice — see [method claims_roll].
var _card_dice: DiceView = null
## The seat whose card is on the stage. Kept so a second card arriving for a
## different seat replaces rather than updates.
var _card_slot_id: int = -1
## Bumped every time a card is shown, so a withdrawal timer that has been waiting
## through a card being replaced under it does nothing when it finally fires.
var _generation: int = 0
## True for the few lines of [method _stage] in which the stage is being told it
## has something to show — see [method re_enter].
var _staging: bool = false


static func build(controller: MatchController, hud: HudStage = null) -> CardStage:
	var stage := CardStage.new()
	stage.name = "CardStage"
	stage._controller = controller
	stage._hud = hud
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.visible = false
	stage._build()
	return stage


## Whether there is a card up. [HudStage] asks this and nothing else — see the
## note there: a layer says what it HAS, and something else decides who gets the
## middle of the screen.
func wants_screen() -> bool:
	return _card != null


## Whether a room is waiting on this table to turn one of its cards over.
##
## A separate question from [method wants_screen] because the backs are a separate
## LAYER, and they are a separate layer because nothing may cover them: a card is
## being shown to somebody and can wait, backs are being asked of somebody and the
## whole match has stopped until one is up. They hang off [member picks] rather
## than off this node for the same reason.
func wants_pick() -> bool:
	return _backs_row != null


## Hands the question of whether this is on screen back to [HudStage], or answers
## it here when there is no stage.
func _settle() -> void:
	if _hud != null:
		_hud.refresh()
		return
	visible = wants_screen()
	picks.visible = wants_pick()


## Slides the card back on after something took the screen from it — a turn
## banner, most of the time. Cutting back to it would read as a glitch: the card
## left and came back, and the second should be seen as much as the first.
##
## Does nothing while a card is being staged, and that is not an optimisation.
## [method UiMotion.slide_in] captures a home coordinate at the moment it starts
## and animates back to it, so a second one begun over the top of the first
## captures the first's displaced position as home and leaves the card sitting
## permanently off to one side. A card arriving is already sliding.
func re_enter() -> void:
	if _card != null and not _staging:
		UiMotion.slide_in(_holder, Vector2(48.0, 0.0))


func _build() -> void:
	# Built here and handed to the HUD to put where it belongs, which is above the
	# turn banner rather than inside this node. Everything about a pick is this
	# class's business except how far up the screen it sits.
	picks = Control.new()
	picks.name = "PickLayer"
	picks.set_anchors_preset(Control.PRESET_FULL_RECT)
	picks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picks.visible = false
	# Its own dimmer, because it is its own layer now and the dread behind a choice
	# is the point of the choice. Both are set from the same number in
	# [method _refresh_dread]; a card and a pick being up together is brief enough
	# that two of them darkening the same screen is not worth a third state.
	_pick_dim = UiMotion.overlay(picks, UiMotion.SHADER_DREAD)
	if _pick_dim != null:
		_pick_dim.name = "Dim"

	_dim = UiMotion.overlay(self, UiMotion.SHADER_DREAD)
	if _dim != null:
		_dim.name = "Dim"

	# Right-hand column, vertically centred. Anchored rather than laid out by a
	# container so the card's fixed shape is never negotiated with anything.
	_holder = VBoxContainer.new()
	_holder.name = "Holder"
	_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holder.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	# Inset by more than a margin needs to be: a curse card's skull frame hangs
	# outside the card by CURSE_OVERHANG, and the window edge is the one thing it
	# must not hang over.
	const EDGE := 48.0 + UiSkin.CARD_SIZE.x * UiSkin.CURSE_OVERHANG
	_holder.offset_left = -(UiSkin.CARD_SIZE.x + EDGE)
	_holder.offset_right = -EDGE
	_holder.offset_top = -(UiSkin.CARD_SIZE.y * 0.5 + 30.0)
	_holder.offset_bottom = UiSkin.CARD_SIZE.y * 0.5 + 30.0
	_holder.add_theme_constant_override(&"separation", 10)
	add_child(_holder)

	# The card's own dice, docked against its left edge — one widget, not a
	# neighbour. An event's dice used to land in the HUD's panel on the far side
	# of the screen, DIMMED under this stage's own veil, which severed the roll
	# from the card that owns it. Built without a controller: nothing off the
	# wire reaches it, only what [method _on_dice_rolled] hands over — and being
	# a child of this stage it sits above the dimmer and leaves with the card.
	_card_dice = DiceView.build(null, null, Vector2i(400, 132))
	# Its own name: there are two of these in the tree now, and the harness has
	# to be able to ask which one a roll landed in.
	_card_dice.name = "CardDice"
	_card_dice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_card_dice.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card_dice.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card_dice.offset_left = _holder.offset_left - 12.0
	_card_dice.offset_right = _holder.offset_left - 12.0
	add_child(_card_dice)

	# One row under the card holding both buttons, so neither moves when the other
	# appears. A Roll button that pushed Put-it-away sideways would move a target
	# out from under a pointer that was already on its way to it.
	_buttons = HBoxContainer.new()
	_buttons.name = "Buttons"
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_buttons.add_theme_constant_override(&"separation", 12)
	_holder.add_child(_buttons)

	_roll = Button.new()
	_roll.name = "RollButton"
	_roll.text = "Roll the dice"
	_roll.custom_minimum_size = Vector2(200, 52)
	_roll.visible = false
	_roll.pressed.connect(_on_roll_pressed)
	UiMotion.wire_hover(_roll)
	_buttons.add_child(_roll)

	_dismiss = Button.new()
	_dismiss.name = "DismissButton"
	_dismiss.text = "Put it away"
	_dismiss.icon = UiSkin.icon(UiSkin.ICON_CANCEL)
	_dismiss.pressed.connect(dismiss)
	UiMotion.wire_hover(_dismiss)
	_buttons.add_child(_dismiss)


func _ready() -> void:
	if _controller == null:
		return
	_controller.cards_offered.connect(_on_cards_offered)
	_controller.card_drawn.connect(_on_card_drawn)
	_controller.dice_rolled.connect(_on_dice_rolled)
	_controller.curses_changed.connect(_refresh_dread)
	# The flow moving past a card is what puts it away — see _on_curse_owed and
	# _on_turn_resolved. The timers below are only the ceiling for a card whose
	# turn is still going on around it.
	_controller.curse_roll_owed.connect(_on_curse_owed)
	_controller.turn_resolved.connect(_on_turn_resolved)
	_refresh_dread()


#region The blind pick

## A room dealt its cards face down. [param count] of 0 takes them away again.
##
## Centred rather than parked on the right like a face-up card, and that is
## deliberate: everything else on this stage is something to READ while play goes
## on, and this is the one thing play is waiting for. It should be in the way.
func _on_cards_offered(slot_id: int, symbol: StringName, count: int) -> void:
	_clear_backs()
	if count <= 0:
		_settle()
		return

	# A CenterContainer rather than an anchored row, and that is the difference
	# between "roughly in the middle" and centred. A container sizes its child to
	# the child's OWN minimum and puts it dead centre; an anchored row with offsets
	# is a rectangle that then stretches its children to fill it, which is how
	# three small cards became three enormous ones running off the screen.
	_backs_centre = CenterContainer.new()
	_backs_centre.name = "BacksCentre"
	_backs_centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backs_centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picks.add_child(_backs_centre)

	_backs_row = HBoxContainer.new()
	_backs_row.name = "Backs"
	_backs_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backs_row.add_theme_constant_override(&"separation", 22)
	_backs_centre.add_child(_backs_row)

	# Only the seat it was dealt to may turn one over. Everybody else is watching
	# somebody make a decision, which is worth watching and not worth interrupting.
	var mine := Session.is_local_slot(slot_id)
	for i in count:
		_backs_row.add_child(_build_back(symbol, i, mine))

	_settle()
	_refresh_dread()
	for i in _backs_row.get_child_count():
		# Dealt one after another rather than all at once. Three cards appearing
		# together is a row; three cards appearing in order is a deal.
		var back := _backs_row.get_child(i) as Control
		back.modulate.a = 0.0
		var tween := back.create_tween()
		tween.tween_interval(float(i) * 0.14)
		tween.tween_callback(func() -> void:
			if is_instance_valid(back):
				UiMotion.pop_in(back, 0.86))


## One back, in a button the size of it.
##
## A [Button] rather than a clickable [CardView] because a button is the thing
## that already knows about hover, focus, disabled and the keyboard — and a card
## that reimplemented any of those would be reimplementing them worse.
func _build_back(symbol: StringName, index: int, mine: bool) -> Button:
	var button := Button.new()
	button.name = "Back%d" % index
	button.custom_minimum_size = CardView.BACK_SIZE
	# SHRINK_CENTER on both axes, or the row would hand each button all the height
	# it has and a card would be a tall thin panel. A minimum size is a floor, not
	# a size; this is what makes it both.
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_NONE
	# Every stylebox emptied: the card underneath IS the button's face, and a plate
	# behind it would be a plate behind a card.
	for state in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.disabled = not mine
	button.tooltip_text = tr("Turn this one over.") if mine \
		else tr("%s is choosing.") % _seat_name(_controller.pending_pick_slot)
	if not mine:
		# IGNORE, not merely disabled. A disabled Button still takes the mouse — it
		# just does nothing with it — and these sit in the middle of the screen,
		# which is exactly where the camera keeps the active piece. Somebody else's
		# choice must not eat your click on the board.
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if mine:
		button.pressed.connect(_on_back_pressed.bind(index))
		# Lifts under the pointer. The only feedback a face-down card can honestly
		# give is that it is the one you are about to take.
		button.mouse_entered.connect(func() -> void: _lift(button, -14.0))
		button.mouse_exited.connect(func() -> void: _lift(button, 0.0))

	var back := CardView.build_back(symbol)
	# ...AND_OFFSETS_, which is the whole fix. `set_anchors_preset` moves the
	# anchors and LEAVES the offsets alone — so a control that already had a size
	# (this one does; a card is built at its own size) ends up measuring its old
	# width out from the new right-hand anchor, and comes out exactly parent-plus-
	# itself. Three face-down cards were rendering at double size for that reason
	# while their buttons measured correctly, which is why `--hud` now checks the
	# art and the button separately.
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.add_child(back)
	return button


func _lift(button: Button, by: float) -> void:
	if not button.is_inside_tree():
		return
	button.create_tween().tween_property(button, "position:y",
		button.position.y + by - _lifted.get(button, 0.0), UiMotion.SNAP) \
		.set_trans(Tween.TRANS_CUBIC)
	_lifted[button] = by


func _on_back_pressed(index: int) -> void:
	# Everything goes dead the moment one is chosen. The pick is on its way to the
	# server and a second press would be a second pick.
	for child in _backs_row.get_children():
		(child as Button).disabled = true
	_controller.request_pick_card(index)


func _clear_backs() -> void:
	_lifted.clear()
	if _backs_centre != null:
		_backs_centre.queue_free()
		_backs_centre = null
	_backs_row = null


func _seat_name(slot_id: int) -> String:
	var slot := Session.get_slot(slot_id)
	return slot.display_name if slot != null else tr("Somebody")

#endregion


#region Showing

## A room turned something over. An empty [param card_id] means the deck it came
## from had nothing left — a real event with nothing to show, so it is logged and
## not staged.
func _on_card_drawn(slot_id: int, symbol: StringName, card_id: StringName) -> void:
	if card_id == &"":
		return
	if _card != null and _card.card_id == card_id and _card_slot_id == slot_id:
		# The same card again: this is an event coming back with its dice in.
		_card.mark_outcome(_controller.last_card_outcome)
		_card.show_roll(_roll_for_card())
		# The dice have been thrown, so the button that threw them is gone.
		_roll.visible = false
		# And NOW the card gets a clock. It had none while the throw was owed —
		# see [method _stage] — so this is the first one it has had, and the rung
		# that has just lit is the half worth reading, which is why yours gets the
		# long one.
		_arm_withdrawal(_seconds_for(slot_id))
		return
	_stage(slot_id, symbol, card_id)


func _stage(slot_id: int, symbol: StringName, card_id: StringName) -> void:
	_clear_card()
	_card_slot_id = slot_id
	_generation += 1

	_card = CardView.build(symbol, card_id)
	_holder.add_child(_card)
	_holder.move_child(_card, 0)
	# Everybody gets the button, not only the seat it happened to.
	#
	# It used to be the drawer's alone, on the grounds that putting away somebody
	# else's card is a chore. That held while another seat's card was up for three
	# seconds; it stopped holding the moment an AI seat's card started staying for
	# [constant MatchController.AI_CARD_BEAT], which is long enough to have finished
	# reading and be waiting on it. The button never advances the match — the server
	# holds the beat whatever anybody clicks — so this is only ever a way to stop
	# LOOKING at something, which nobody should have to ask permission for.
	_dismiss.visible = true
	_dismiss.tooltip_text = "" if Session.is_local_slot(slot_id) \
		else tr("Takes it off YOUR screen. The table is held either way.")
	# Hidden until the reveal is over — see [method _offer_roll]. A button that is
	# already there while the veil is still coming off invites a press that skips
	# the one moment the card exists for.
	_roll.visible = false

	_staging = true
	_settle()
	_staging = false
	_card.mark_outcome(_controller.last_card_outcome)
	_card.show_roll(_roll_for_card())
	_refresh_dread()

	UiMotion.slide_in(_holder, Vector2(64.0, 0.0))
	UiMotion.reveal_card(_card, UiSkin.symbol_colour(symbol))
	if symbol == RoomSymbol.CURSE:
		# The one thing in the interface that shudders. A curse is the only draw
		# that costs the whole table something, and it is worth flinching at.
		UiMotion.shake(_holder, 2.2)

	# A card with dice still to throw has no clock on it at all. The server holds
	# the whole turn until they are thrown, so a card that withdrew on a timer
	# would take the button with it and leave the match waiting on something
	# nobody can press any more. Its clock starts when the dice land instead.
	if _controller.owes_roll() == slot_id:
		_offer_roll()
	else:
		_arm_withdrawal(_seconds_for(slot_id))


## The clock a card gets, in seconds.
##
## Yours is generous and fixed; anybody else's is exactly as long as the server is
## holding the table for that seat's card, so the two come off together — see the
## note on the beat at the top of this file.
##
## A resolved event restarts this from the RESOLUTION rather than counting from the
## draw, which is why it is asked twice rather than applied once: the interesting
## half of an event card is the rung it lit, and a clock started at the draw would
## put the card away just as that arrived.
func _seconds_for(slot_id: int) -> float:
	if Session.is_local_slot(slot_id):
		return OWN_SECONDS
	return _controller.card_beat(slot_id)


## Puts the Roll button up, but only once the card has finished arriving.
##
## The wait is [constant UiMotion.REVEAL] — exactly as long as the veil takes to
## come off. Offering the throw over the top of the reveal would let a player
## dismiss the one moment the card exists for before it had finished happening,
## and the whole reason the roll is a button is to stop the card, the dice and the
## verdict landing in the same instant.
##
## Only the seat holding the dice gets one. For everybody else the throw is
## somebody else's to make, and they are watching.
func _offer_roll() -> void:
	if not is_inside_tree():
		return
	var mine := _generation
	get_tree().create_timer(UiMotion.REVEAL).timeout.connect(func() -> void:
		if not is_instance_valid(self) or _generation != mine:
			return
		if not _controller.owes_roll_locally():
			return
		_roll.visible = true
		# One glint as it becomes pressable, which is the only thing on screen
		# asking to be pressed.
		UiMotion.sweep(_roll, UiSkin.GILT))


func _on_roll_pressed() -> void:
	# Hidden on the way out rather than on the way back: the dice take a beat to
	# settle before the outcome arrives, and a button that stayed live through it
	# would take a second press.
	_roll.visible = false
	_controller.request_roll()


## Puts the card away after a wait, unless something else has been staged since.
##
## The generation check is the whole of it: a timer captured mid-flight is a timer
## that will fire long after the card it was started for has been replaced, and a
## card that vanishes a second after being drawn because of a previous one is a
## bug nobody can reproduce on purpose.
func _arm_withdrawal(seconds: float) -> void:
	if not is_inside_tree():
		return
	var mine := _generation
	var timer := get_tree().create_timer(seconds)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(self) and _generation == mine:
			dismiss())


## The dungeon's dice are being put in front of a seat, and nothing else may be
## on screen for the one roll the whole table is on the wrong side of. The server
## has already held [method MatchController.card_beat] between the card and this
## moment — [code]--flow[/code] asserts that gap — so the card has had its
## reading, yours included. This is the "card is put away" step of the ritual:
## card, then the dungeon's dice, then the turn moves on.
func _on_curse_owed(slot_id: int) -> void:
	if slot_id >= 0:
		dismiss()


## The turn wound itself up, which only happens once every card debt in it is
## settled and the beat has been held. A card that survived past this point sat
## through the score dice, the banner and the next seat's turn — your own worst
## of all, which used to ride its private clock straight through the curse roll
## and the transition. The ritual ends the card here; the withdrawal timers only
## matter while the turn that drew it is still going on.
func _on_turn_resolved(_slot_id: int, _points: int, _text: String) -> void:
	dismiss()


## Takes the card off the stage. Safe to call when there is nothing on it, which
## is why every route to it — the button, Escape, the flow moving past it, a
## timer — calls this one function rather than checking first.
func dismiss() -> void:
	_clear_card()
	# The backs survive a dismiss on purpose. They are not something being SHOWN to
	# the seat, they are something being ASKED of it, and the match is waiting on
	# the answer — Escape must not be able to make the question go away.
	_settle()


func _clear_card() -> void:
	if _card != null:
		_card.queue_free()
		_card = null
	_card_slot_id = -1
	# The dice leave with their card. Mostly redundant — the whole stage hides
	# when nothing is on it — but a card REPLACED mid-dwell must not hand the
	# newcomer the last card's dice.
	if _card_dice != null:
		_card_dice.withdraw()


## Whether there is anything to put away. Read by the HUD, which owns Escape and
## has to know whether the key belongs to a card or to a half-made action.
func is_showing() -> bool:
	return _card != null


## Whose card is up, or -1 when there is none.
func showing_slot() -> int:
	return _card_slot_id if _card != null else -1


## Whether this roll belongs to the card on the stage. The composition root
## points the HUD's own dice panel at this ([member DiceView.claim]) — a claimed
## roll is thrown HERE, docked to the card, and nowhere else.
func claims_roll(roll: TraitRoll) -> bool:
	return _card != null and _card.symbol == RoomSymbol.EVENT \
		and roll != null and roll.slot_id == _card_slot_id


## The dice for the event on the stage. Ignored for any other kind of card: only
## an event puts dice on the table, and a curse roll is not a trait roll — see the
## note in [CurseTrack].
func _on_dice_rolled(roll: TraitRoll) -> void:
	if _card != null and _card.symbol == RoomSymbol.EVENT:
		_card.show_roll(roll if roll != null and roll.slot_id == _card_slot_id else null)
	if claims_roll(roll):
		_card_dice.present(roll)


## The roll printed under this card's test, or null for one that has not been
## thrown yet.
##
## Two conditions, and it takes both. The roll must belong to the seat the card
## happened to — a score roll by whoever is on the clock is not this card's dice —
## and the card must actually have been RESOLVED, because until the button is
## pressed the most recent roll is by definition some earlier one.
func _roll_for_card() -> TraitRoll:
	if _controller.last_card_outcome < 0:
		return null
	var roll := _controller.last_roll
	return roll if roll != null and roll.slot_id == _card_slot_id else null

#endregion


## How far the dungeon has got, handed to the dimmer.
##
## The same number the header counts, said in a way that cannot be counted: at
## nought curses this is a still grey vignette and by the last one it has crept
## in, gone the dungeon's colour and started breathing. Nothing reads it back.
func _refresh_dread() -> void:
	if _controller == null:
		return
	var curses := _controller.get_curses()
	var total := maxi(1, CurseCatalog.size())
	var dread := clampf(float(curses.drawn) / float(total), 0.0, 1.0)
	for rect in [_dim, _pick_dim]:
		if rect != null:
			rect.material.set_shader_parameter(&"dread", dread)
