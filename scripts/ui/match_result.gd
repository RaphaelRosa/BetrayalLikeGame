## How a match ends: the one screen with something on it nobody can go and look
## up afterwards.
##
## [b]It is written from the local seat's point of view, not the table's.[/b] The
## same verdict is a victory on one side of the room and a defeat on the other, and
## a screen that announced "the dungeon wins" to everybody would be a scoreboard —
## true, and about somebody else. So the headline is yours and the standings are the
## table's, in that order.
##
## Three endings, not two. A match can also stop without a verdict — a host that
## went away, a session ended from outside — and pretending that was a defeat would
## be the interface lying about the only thing it was built to say.
##
## [b]It counts itself down.[/b] The server pulls everybody back to the lobby after
## [constant MatchController.POST_GAME_SECONDS] whatever this screen does, so the
## number is said out loud rather than left to arrive: a screen that vanished
## mid-sentence is one the player will assume they missed something on.
##
## Purely presentational, like [CardStage] and [TurnBanner] — handed the standings
## and the haunt, it renders them and speaks to nothing.
class_name MatchResult
extends Control

## How long the whole thing takes to arrive. Shorter than a card's reveal on
## purpose: a card is a thing to read and this is a thing to be told.
const ARRIVE := 0.5

## How long between one standings row appearing and the next. Dealt rather than
## printed, for the reason [CardStage] deals its backs one at a time.
const ROW_STAGGER := 0.09

## The three endings, and the colour each is said in.
const WON := &"won"
const LOST := &"lost"
const UNDECIDED := &"undecided"

var _panel: FramedPanel = null
var _verdict: Label = null
var _haunt_label: Label = null
var _goals: VBoxContainer = null
var _rows: VBoxContainer = null
var _countdown: Label = null
var _left: float = 0.0
## Whether the night is over. Set once and never cleared — a match does not
## un-end, and this is the whole of what [HudStage] asks about.
var _up: bool = false
var _hud: HudStage = null


static func build(hud: HudStage = null) -> MatchResult:
	var screen := MatchResult.new()
	screen._hud = hud
	screen.name = "MatchResult"
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	# STOP, unlike every other overlay in this HUD, and for the reason the character
	# sheet is: the match is over, so there is nothing underneath worth clicking and
	# a stray click on the board would be a click on a piece that can no longer move.
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.visible = false
	screen._build()
	return screen


func _build() -> void:
	# The same dimmer the character sheet uses, at the same settings. The dread
	# uniform is deliberately left where it starts — a still grey vignette.
	#
	# It was driven to 1.0 at first, on the reasoning that the dungeon had finished
	# being a number that creeps and this was what it crept to. On screen that is a
	# lilac wash over the whole window with the result in a hole in the middle of
	# it, and the thing a player is meant to be reading comes second to it. The end
	# of a match is the wrong moment for the interface to have an opinion.
	var dim := UiMotion.overlay(self, UiMotion.SHADER_DREAD)
	if dim != null:
		dim.name = "Dim"
		dim.material.set_shader_parameter(&"centre_dim", 0.86)

	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)

	_panel = FramedPanel.new()
	_panel.name = "Panel"
	_panel.weight = FramedPanel.Weight.HEAVY
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Wide enough for the one line that decides the width: a haunt's name and who
	# took the night, together. It wraps rather than clipping if a longer haunt is
	# ever written, but the common case reading as one sentence is worth 120 px.
	_panel.custom_minimum_size = Vector2(680.0, 0.0)
	# The pivot follows the panel's size rather than being read off it once. The
	# panel is as tall as however many seats were at the table, and that is not
	# known until the rows have been laid out — a pivot captured before then puts
	# the landing animation's centre somewhere above the frame.
	_panel.resized.connect(func() -> void: _panel.pivot_offset = _panel.size * 0.5)
	centre.add_child(_panel)

	# The panel draws its own frame and owns no content margins, so the inset is a
	# MarginContainer's — see the note at the top of [FramedPanel].
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 46)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 40)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 10)
	margin.add_child(column)

	_verdict = Label.new()
	_verdict.name = "Verdict"
	_verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_verdict.add_theme_font_size_override(&"font_size", UiSkin.SIZE_TITLE)
	column.add_child(_verdict)

	_haunt_label = Label.new()
	_haunt_label.name = "Haunt"
	_haunt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_haunt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_haunt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_haunt_label.add_theme_font_size_override(&"font_size", UiSkin.SIZE_HEADING)
	_haunt_label.add_theme_color_override(&"font_color", UiSkin.INK)
	column.add_child(_haunt_label)

	_goals = VBoxContainer.new()
	_goals.name = "Goals"
	_goals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goals.add_theme_constant_override(&"separation", 2)
	column.add_child(_goals)

	column.add_child(_rule())

	_rows = VBoxContainer.new()
	_rows.name = "Rows"
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override(&"separation", 6)
	column.add_child(_rows)

	column.add_child(_rule())

	var foot := HBoxContainer.new()
	foot.name = "Foot"
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(foot)

	_countdown = Label.new()
	_countdown.name = "Countdown"
	_countdown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_countdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
	_countdown.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	foot.add_child(_countdown)

	var leave := Button.new()
	leave.name = "LeaveButton"
	leave.text = "Leave now"
	leave.icon = UiSkin.icon(UiSkin.ICON_EXIT)
	leave.pressed.connect(Session.leave)
	UiMotion.wire_hover(leave)
	foot.add_child(leave)


func _rule() -> Panel:
	var rule := Panel.new()
	rule.name = "Rule"
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_theme_stylebox_override(&"panel", UiSkin.flat(UiSkin.INK_FAINT, 0))
	return rule


#region Showing

## Puts the ending on screen. [param standings] is what
## [method MatchController._build_standings] broadcast; [param winner] is the side
## that took the night, or empty for a match that stopped without one.
##
## [param goal_context] is [method MatchController.goal_context], handed in rather
## than looked up for the reason this whole screen takes its numbers: it is
## presentational and speaks to nothing. Empty is a valid answer — a match that
## stopped without a verdict has no count worth printing.
func show_result(standings: Array, winner: StringName, haunt: HauntState,
		local_slot_id: int, goal_context: Dictionary = {}) -> void:
	var outcome := _outcome(winner, haunt, local_slot_id)
	_render_headline(outcome, winner, haunt, standings, local_slot_id)
	_render_goals(winner, haunt, goal_context)
	_render_rows(standings, winner, haunt, local_slot_id)

	_left = MatchController.POST_GAME_SECONDS
	_tick()
	_up = true
	if _hud != null:
		_hud.refresh()
	else:
		visible = true
	_play(outcome)


## Which of the three endings this is, from where the local seat is sitting.
static func _outcome(winner: StringName, haunt: HauntState, local_slot_id: int) -> StringName:
	if winner == &"":
		return UNDECIDED
	return WON if haunt != null and haunt.side_of(local_slot_id) == winner else LOST


static func _outcome_colour(outcome: StringName) -> Color:
	match outcome:
		WON:
			return UiSkin.GILT
		LOST:
			return UiSkin.BLOOD
	return UiSkin.INK


func _render_headline(outcome: StringName, winner: StringName, haunt: HauntState,
		standings: Array, local_slot_id: int) -> void:
	var fell := false
	for row: Dictionary in standings:
		if int(row.get("slot", -1)) == local_slot_id:
			fell = bool(row.get("dead", false))

	match outcome:
		WON:
			# A win you did not live to see is still a win — the party got there and
			# it cost you. Saying so is the difference between a verdict and a score.
			_verdict.text = "THE NIGHT IS YOURS" if not fell else "WON, BUT NOT BY YOU"
		LOST:
			_verdict.text = "THE NIGHT TAKES YOU" if fell else "THE NIGHT IS LOST"
		_:
			_verdict.text = "THE NIGHT ENDS"
	_verdict.add_theme_color_override(&"font_color", _outcome_colour(outcome))

	if haunt == null or not haunt.begun():
		# No haunt ever came, so there is nothing to name. Said plainly rather than
		# left blank: a heading with nothing under it reads as a bug.
		_haunt_label.text = "The dungeon never showed its hand."
		return
	# "The night belongs to X" rather than "X take it", and that is not a style
	# choice: [method HauntSide.display_name] returns "the living" and "the
	# dungeon", one of which is plural and one of which is not, so any sentence
	# with a verb in it is ungrammatical for one side. The same line the log uses.
	_haunt_label.text = "%s — %s" % [
		haunt.display_name(),
		tr("the night belongs to %s") % HauntSide.display_name(winner) if winner != &"" \
			else tr("unfinished"),
	]


## What each side had to do, with the one that managed it marked.
##
## Both are printed, not just the winner's. The whole reason the second half of a
## match is a game rather than a chase is that the other side wanted something
## specific, and the end is the last chance anybody has to find out what it was.
##
## And how far it got, where the goal has anything to count — [method
## HauntGoal.progress]. This is the one place in the game that asks: a running
## count during the match would be the interface telling a side how close it is to
## losing, while a side that came two pieces short of the whole table is the only
## thing that makes an ending a near thing rather than a result.
func _render_goals(winner: StringName, haunt: HauntState,
		goal_context: Dictionary = {}) -> void:
	for child in _goals.get_children():
		child.queue_free()
	if haunt == null or not haunt.begun():
		return
	for side in HauntSide.ALL:
		var goal := haunt.goal_of(side)
		if goal.is_empty():
			continue
		var line := Label.new()
		line.name = "Goal_%s" % side
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_font_size_override(&"font_size", UiSkin.SIZE_SMALL)
		line.add_theme_color_override(&"font_color",
			UiSkin.INK_BRIGHT if side == winner else UiSkin.INK_FAINT)
		line.text = "%s — %s" % [
			HauntSide.display_name(side), HauntGoal.describe(goal, side)]
		var counted := HauntGoal.progress(goal, goal_context) if not goal_context.is_empty() \
			else ""
		if counted != "":
			line.text += " (%s)" % counted
		_goals.add_child(line)


## The table, in the order the standings arrived in — which is the server's
## ordering and the only one every peer agrees on.
func _render_rows(standings: Array, winner: StringName, haunt: HauntState,
		local_slot_id: int) -> void:
	for child in _rows.get_children():
		child.queue_free()
	for row: Dictionary in standings:
		_rows.add_child(_build_row(row, winner, haunt, local_slot_id))


func _build_row(row: Dictionary, winner: StringName, haunt: HauntState,
		local_slot_id: int) -> Control:
	var slot_id := int(row.get("slot", -1))
	var mine := slot_id == local_slot_id
	var dead := bool(row.get("dead", false))

	var line := HBoxContainer.new()
	line.name = "Row%d" % slot_id
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 10)

	# The seat's own colour, the one its piece stood on. It is the only thing on
	# this screen that says which of these rows was the piece you were watching.
	var pip := Panel.new()
	pip.name = "Pip"
	pip.custom_minimum_size = Vector2(10, 10)
	pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pip.add_theme_stylebox_override(&"panel", UiSkin.flat(PawnView.seat_colour(slot_id), 5))
	line.add_child(pip)

	var who := Label.new()
	who.name = "Who"
	who.text = String(row.get("name", tr("Seat %d") % slot_id))
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Trimmed rather than wrapped, and the same decision [TurnBanner] makes: a seat
	# name is somebody's typing and a standings row is one line.
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.add_theme_color_override(&"font_color",
		UiSkin.GILT if mine else (UiSkin.INK_FAINT if dead else UiSkin.INK))
	line.add_child(who)

	var state := Label.new()
	state.name = "State"
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# What a seat is WORTH depends on which half of the match it got to. Once there
	# is a verdict, the placeholder score means nothing and whether the piece is
	# still standing means everything — the same line [code]game_hud.gd[/code]
	# draws in the log.
	if winner == &"":
		state.text = "%d" % int(row.get("score", 0))
		state.add_theme_color_override(&"font_color", UiSkin.INK_DIM)
	else:
		state.text = tr("fell") if dead else tr("standing")
		state.add_theme_color_override(&"font_color",
			UiSkin.BLOOD if dead else UiSkin.VERDIGRIS)
	line.add_child(state)

	var side := haunt.side_of(slot_id) if haunt != null else HauntSide.HEROES
	line.tooltip_text = "%s — %s" % [HauntSide.display_name(side), state.text]
	return line

#endregion


#region Arriving

func _play(outcome: StringName) -> void:
	if not is_inside_tree():
		return
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, ARRIVE * 0.5)

	# Down onto the table rather than up off it. A result that grew from small would
	# read as a reward popping; this lands.
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(1.12, 1.12)
	create_tween().tween_property(_panel, "scale", Vector2.ONE, ARRIVE) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	match outcome:
		WON:
			UiMotion.sweep(_verdict, UiSkin.GILT, ARRIVE * 1.6)
		LOST:
			# The second thing in the interface allowed to shudder, and for the same
			# reason the first is: losing the night is worth flinching at.
			UiMotion.shake(_verdict, 2.6, ARRIVE * 0.8)

	# Dealt one at a time, so the table is read as a list rather than seen as a
	# block. Alpha only — a container owns its children's positions.
	for i in _rows.get_child_count():
		var row := _rows.get_child(i) as Control
		row.modulate.a = 0.0
		var tween := row.create_tween()
		tween.tween_interval(ARRIVE * 0.6 + float(i) * ROW_STAGGER)
		tween.tween_property(row, "modulate:a", 1.0, UiMotion.DWELL * 0.6)


func _process(delta: float) -> void:
	if not visible or _left <= 0.0:
		return
	_left = maxf(0.0, _left - delta)
	_tick()


func _tick() -> void:
	if _countdown == null:
		return
	# The last second says something different, because "in 0 seconds" is a sentence
	# nobody has ever meant.
	_countdown.text = tr("Back to the lobby in %d…") % int(ceil(_left)) if _left > 0.0 \
		else tr("Back to the lobby.")

#endregion


## Whether the night is over. [HudStage] asks this and nothing else — see the note
## there. Also read by the HUD, which stops announcing turns once it is true: a
## banner sliding across a finished match would be announcing a turn nobody is
## going to take.
func wants_screen() -> bool:
	return _up


func is_showing() -> bool:
	return _up
