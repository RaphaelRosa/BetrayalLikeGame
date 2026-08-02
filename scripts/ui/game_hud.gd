## Root of the gameplay scene: wires the HUD to [MatchController].
##
## Nothing here is authoritative. The HUD renders what the controller broadcasts
## and offers exactly one intent (end turn), which the server is free to ignore.
##
## Everything the controller emits is stored first and rendered second, guarded
## by [method Node.is_node_ready]. Child nodes run _ready() BEFORE their parent,
## so the controller can (and does) emit before this script's @onready vars are
## resolved.
extends Node

const MAX_LOG_LINES := 40

@onready var _controller: MatchController = $MatchController
@onready var _round_label: Label = %RoundLabel
@onready var _turn_label: Label = %TurnLabel
@onready var _log: RichTextLabel = %Log
@onready var _end_turn_button: Button = %EndTurnButton
@onready var _explore_button: Button = %ExploreButton
@onready var _draft_row: HBoxContainer = %DraftRow
@onready var _draft_label: Label = %DraftLabel

var _lines: PackedStringArray = []
var _round_number: int = 0
var _turn_slot_id: int = -1
var _match_finished: bool = false


## Connect in _enter_tree, not _ready: by _ready the controller has already
## emitted its first lines and we would miss them.
func _enter_tree() -> void:
	var controller: MatchController = $MatchController
	controller.log_line.connect(_append_line)
	controller.turn_changed.connect(_on_turn_changed)
	controller.match_over.connect(_on_match_over)


func _ready() -> void:
	_end_turn_button.pressed.connect(_controller.request_end_turn)
	_explore_button.pressed.connect(_on_explore_pressed)
	%RotateButton.pressed.connect(_on_rotate_pressed)
	%PlaceButton.pressed.connect(_controller.request_confirm_placement)
	%RedraftButton.pressed.connect(_controller.request_redraft)
	%LeaveButton.pressed.connect(Session.leave)

	for signal_name in ["board_changed", "draft_offered", "draft_choice_changed", "draft_cleared"]:
		_controller.connect(signal_name, func(..._args: Array) -> void: _render())
	Session.state_changed.connect(_render)
	_render()


## Placeholder door pick: the controller hands back the oldest frontier door.
## Choosing WHICH door to open is a pawn's job, and pawns do not exist yet.
func _on_explore_pressed() -> void:
	_controller.request_open_door(_controller.next_frontier_door_id())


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


func _on_match_over(standings: Array) -> void:
	_match_finished = true
	_append_line("")
	for i in standings.size():
		var row: Dictionary = standings[i]
		_append_line("%d. %s — %d" % [i + 1, row["name"], row["score"]])
	_render()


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
	elif _turn_slot_id >= 0:
		var slot := Session.get_slot(_turn_slot_id)
		var who := slot.display_name if slot != null else "Seat %d" % _turn_slot_id
		var mine := "  ← you" if Session.is_local_slot(_turn_slot_id) else ""
		_turn_label.text = "%s's turn%s" % [who, mine]
		_round_label.text = "Round %d / %d" % [_round_number, MatchController.ROUNDS_PER_MATCH]

	_render_draft()
	_log.text = "\n".join(_lines)
	_log.scroll_to_line(maxi(_log.get_line_count() - 1, 0))


## A drafted room has to be placed before anything else can happen, so while one
## is pending the ordinary turn buttons go away rather than sitting there dead.
func _render_draft() -> void:
	var choosing := _controller.is_choosing_locally()
	var acting := _controller.can_act_locally() and not _controller.has_pending_draft()

	_draft_row.visible = choosing
	if choosing:
		_draft_label.text = "Drafted %s — option %d of %d" % [
			RoomCatalog.display_name(_controller.pending_def_id),
			_controller.pending_choice + 1, _controller.pending_options.size(),
		]

	_end_turn_button.disabled = not acting
	_explore_button.disabled = not acting or _controller.next_frontier_door_id() == -1
