## Headless verification harness. NOT shipped logic.
##
## Inert unless a mode is passed after `--`. Drives the whole loop without a
## window, so the net layer can be regression-tested from a terminal:
##
##   godot --headless --path . -- --solo
##   godot --headless --path . -- --host --quit-after=40
##   godot --headless --path . -- --client --name=Alice
##   godot --headless --path . -- --client --name=Bob --no-play --quit-after=14
##   godot --headless --path . -- --extra          # expects to be rejected
##   godot --headless --path . -- --board          # board invariants, no sockets
##   godot --path . -- --shot                      # renders → user://board_shot.png
extends Node

var _tag := "?"
var _controller: MatchController = null
var _quit_after := 0.0
## --shot drives its own turns; the auto-play below would end them first.
var _shot_mode := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	var mode := args[0]
	for a in args:
		if a.begins_with("--name="):
			_tag = a.substr(7)
		if a.begins_with("--quit-after="):
			_quit_after = float(a.substr(13))

	Session.phase_changed.connect(func(p): _say("phase -> %d" % p))
	Session.state_changed.connect(_on_state)
	Session.join_rejected.connect(func(r): _say("REJECTED: %s" % r))
	await get_tree().process_frame

	match mode:
		"--solo": await _run_solo()
		"--host": await _run_host()
		"--client": await _run_client()
		"--extra": await _run_extra()
		"--board": _run_board()
		"--shot": await _run_shot()


func _say(text: String) -> void:
	print("[%s] %s" % [_tag, text])


#region modes

func _run_solo() -> void:
	_tag = "SOLO"
	Flow.play_solo("Tester")
	await get_tree().process_frame
	_dump()
	Session.request_set_seat_count(3)
	await get_tree().process_frame
	_dump()
	Session.request_set_ready(true)
	await get_tree().process_frame
	_say("can_start=%s" % Session.can_start_match())
	Session.request_start_match()
	await get_tree().create_timer(30.0).timeout
	_say("final phase=%d scene=%s" % [Session.phase, get_tree().current_scene])
	get_tree().quit()


func _run_host() -> void:
	_tag = "HOST"
	Flow.host_game("Host", 3)
	_say("hosting, 3 seats")
	while Session.human_slots().size() < 3:
		await get_tree().create_timer(0.25).timeout
	_say("table full of humans, readying up")
	_dump()
	Session.request_set_ready(true)
	while not Session.can_start_match():
		await get_tree().create_timer(0.25).timeout
	_say("starting match")
	Session.request_start_match()
	await get_tree().create_timer(float(_quit_after if _quit_after > 0 else 45.0)).timeout
	_say("final phase=%d" % Session.phase)
	_dump()
	get_tree().quit()


func _run_client() -> void:
	Flow.join_game(_tag, "127.0.0.1")
	await get_tree().create_timer(1.5).timeout
	_say("seated at %d" % Session.local_slot_id())
	Session.request_set_ready(true)
	if _quit_after > 0.0:
		await get_tree().create_timer(_quit_after).timeout
		_say("*** simulating a crash/drop ***")
		get_tree().quit()
	else:
		await get_tree().create_timer(60.0).timeout
		get_tree().quit()


func _run_extra() -> void:
	_tag = "EXTRA"
	Flow.join_game("Gatecrasher", "127.0.0.1")
	await get_tree().create_timer(4.0).timeout
	_say("final phase=%d (0 == bounced back to menu)" % Session.phase)
	get_tree().quit()

## Plays solo until the local seat is being asked where to put a drafted room,
## then screenshots — so the picture shows the board, the ghost preview and the
## draft UI at once. Falls back to shooting whatever is on screen if the deck
## keeps handing out rooms with only one legal placement.
func _run_shot() -> void:
	_tag = "SHOT"
	_shot_mode = true
	Flow.play_solo("Tester", 3)
	await get_tree().process_frame
	Session.request_set_ready(true)
	await get_tree().process_frame
	Session.request_start_match()

	for _frame in 1200:
		await get_tree().process_frame
		if _controller == null:
			continue
		if _controller.is_choosing_locally():
			# Let a few rooms land first, so the picture shows a dungeon and not
			# just the entrance with a ghost stuck to it.
			if _controller.get_board().room_count() >= 5:
				_say("stopped on a placement choice: %s" % _controller.pending_def_id)
				break
			_controller.request_confirm_placement()
		elif _controller.can_act_locally() and not _controller.has_pending_draft():
			_controller.request_open_door(_controller.next_frontier_door_id())

	for _frame in 3:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("user://board_shot.png")
	_say("saved %s" % ProjectSettings.globalize_path("user://board_shot.png"))
	get_tree().quit()


## No sockets, no scenes: validates the authored rooms, then explores whole
## dungeons the way the server would and asserts the invariants everything
## downstream relies on.
func _run_board() -> void:
	_tag = "BOARD"
	var failures := 0

	for error in RoomCatalog.validation_errors():
		_say("  FAIL catalog: %s" % error)
		failures += 1
	_say("catalog: %d draftable rooms + %s" % [
		RoomCatalog.draftable().size(), RoomCatalog.entrance().describe()])

	failures += _check_starting_board()
	for match_seed in [1, 7, 12345, 999999]:
		failures += _check_exploration(int(match_seed))

	_say("%s" % ("ALL BOARD CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## The one part of the board nobody drafts. If this ever varies, "every player
## starts on the same tile, and it is the same every match" is a lie.
func _check_starting_board() -> int:
	var failures := 0
	var board := BoardGrid.create_starting_board()
	if board.fingerprint() != BoardGrid.create_starting_board().fingerprint():
		_say("  FAIL: the starting board differs between matches")
		failures += 1

	var entrance := board.get_room(0)
	if entrance == null or entrance.def_id != RoomCatalog.ENTRANCE_ID \
			or entrance.origin != BoardConfig.ENTRANCE_ORIGIN \
			or board.room_count() != 1:
		_say("  FAIL: a match does not start on the entrance tile at the fixed origin")
		failures += 1
		return failures

	var ways_out := board.frontier_doors().size()
	var authored := RoomCatalog.entrance().door_count()
	if ways_out != authored:
		_say("  FAIL: entrance offers %d ways out, authored %d" % [ways_out, authored])
		failures += 1

	_say("start: %s, %s" % [entrance.describe(), board.describe()])
	return failures


func _check_exploration(match_seed: int) -> int:
	var failures := 0
	var run := _explore(match_seed, 0)
	var board: BoardGrid = run["board"]

	# Replaying the same seed and the same choices must rebuild the same board:
	# that is exactly what every peer does from the broadcast placement facts.
	if _explore(match_seed, 0)["fingerprint"] != run["fingerprint"]:
		_say("  FAIL seed=%d: replaying the same choices gives a different board" % match_seed)
		failures += 1

	failures += _check_invariants(match_seed, board)
	# The rejection path puts rooms back at the bottom of the deck, so run it too.
	var with_redrafts := _explore(match_seed, 3)
	failures += _check_invariants(match_seed, with_redrafts["board"])

	_say("seed=%-7d %d doors opened -> %s | with re-drafts -> %s" % [
		match_seed, int(run["opened"]), board.describe(),
		(with_redrafts["board"] as BoardGrid).describe(),
	])
	return failures


## Mirrors what the server does on every explore action: open the oldest frontier
## door, take the deck's offer, place the first option. [param redraft_every]
## injects rejections so the back-of-the-deck path is exercised as well.
##
## Terminates because the deck is finite: once it is empty every remaining
## frontier door can only be sealed, and sealing never creates a new one.
func _explore(match_seed: int, redraft_every: int) -> Dictionary:
	const HARD_CAP := 4096
	var board := BoardGrid.create_starting_board()
	var deck := RoomDeck.build(match_seed)
	var opened := 0

	while opened < HARD_CAP:
		var frontier := board.frontier_doors()
		if frontier.is_empty():
			break
		var door_id := frontier[0].door_id
		var offer := deck.next_offer(board, door_id)
		if redraft_every > 0 and opened % redraft_every == 0 and offer["def_id"] != &"":
			deck.bottom(offer["def_id"])
			offer = deck.next_offer(board, door_id)

		var options: Array[RoomPlacement] = offer["options"]
		if options.is_empty():
			board.seal_door(door_id)
		else:
			board.place(RoomCatalog.get_def(offer["def_id"]), options[0].origin, options[0].rotation)
		opened += 1

	return {"board": board, "opened": opened, "fingerprint": board.fingerprint()}


func _check_invariants(match_seed: int, board: BoardGrid) -> int:
	var failures := 0
	var owner_of: Dictionary[Vector2i, int] = {}
	var used: Dictionary[StringName, bool] = {}

	for room in board.rooms:
		# Rooms don't repeat: the deck holds each id once and never gets it back.
		if used.has(room.def_id):
			_say("  FAIL seed=%d: %s placed twice" % [match_seed, room.def_id])
			failures += 1
		used[room.def_id] = true
		for cell in room.cells():
			if owner_of.has(cell):
				_say("  FAIL seed=%d: rooms %d and %d overlap at (%d,%d)" % [
					match_seed, owner_of[cell], room.room_id, cell.x, cell.y])
				failures += 1
			owner_of[cell] = room.room_id
			if board.room_id_at(cell) != room.room_id:
				_say("  FAIL seed=%d: (%d,%d) is not indexed to room %d" % [
					match_seed, cell.x, cell.y, room.room_id])
				failures += 1

	for door in board.doors:
		var room := board.get_room(door.room_id)
		if room == null or not room.contains_cell(door.cell) \
				or room.contains_cell(door.target_cell()):
			_say("  FAIL seed=%d: %s does not sit on its room's edge" % [match_seed, door.describe()])
			failures += 1
			continue
		if door.is_linked():
			# Links are mutual, and the partner faces back across the same wall.
			var partner := board.get_door(door.link_id)
			if partner == null or partner.link_id != door.door_id \
					or partner.cell != door.target_cell() \
					or partner.dir != BoardConfig.opposite_direction(door.dir):
				_say("  FAIL seed=%d: %s has a broken link" % [match_seed, door.describe()])
				failures += 1
		elif door.is_frontier() and board.room_id_at(door.target_cell()) != -1:
			# A door onto an occupied cell is either linked or sealed, never open.
			_say("  FAIL seed=%d: %s is open onto a placed room" % [match_seed, door.describe()])
			failures += 1

	# Every room arrived attached to a door, so nothing can be walled off.
	if not board.is_fully_connected():
		_say("  FAIL seed=%d: dungeon is not fully connected" % match_seed)
		failures += 1
	return failures

#endregion


## Grab the match controller as soon as the gameplay scene exists, and play this
## peer's turns automatically.
func _on_state() -> void:
	if Session.phase != Session.Phase.IN_GAME:
		_controller = null
		return
	if _controller != null:
		return
	_attach_controller.call_deferred()


func _attach_controller() -> void:
	if _controller != null:
		return
	var node := get_tree().root.get_node_or_null("Game/MatchController")
	if node == null:
		await get_tree().create_timer(0.2).timeout
		_attach_controller()
		return
	_controller = node
	_say("controller attached, turn order=%s" % [node.turn_order])
	node.log_line.connect(func(t): _say("  log: %s" % t))
	node.match_over.connect(func(st):
		_say("STANDINGS %s" % [st])
		# Printed by every peer: differing boards here means replay diverged.
		_say("BOARD %s" % _controller.get_board().describe()))
	node.turn_changed.connect(func(s, _r):
		if Session.is_local_slot(s):
			_play_turn())
	# A drafted room needing a placement is a second decision inside one turn.
	node.draft_offered.connect(func(_def_id, _options): _play_turn())
	if Session.is_local_slot(node.current_slot_id):
		_play_turn()


## Explores while there is anywhere left to explore, so the draft RPCs actually
## cross the wire in the networked modes.
func _play_turn() -> void:
	if _shot_mode:
		return
	if OS.get_cmdline_user_args().has("--no-play"):
		_say("  >> my turn, but I am unresponsive (never ending it)")
		return
	await get_tree().create_timer(0.4).timeout
	if _controller == null:
		return

	if _controller.is_choosing_locally():
		_say("  >> placing %s (option 1 of %d)" % [
			_controller.pending_def_id, _controller.pending_options.size()])
		_controller.request_confirm_placement()
		return
	if not _controller.can_act_locally():
		return

	var door_id := _controller.next_frontier_door_id()
	if door_id != -1:
		_say("  >> opening door %d" % door_id)
		_controller.request_open_door(door_id)
	else:
		_say("  >> ending my turn")
		_controller.request_end_turn()


func _dump() -> void:
	var rows: Array[String] = []
	for s in Session.slots:
		rows.append("%d:%s[%s]%s%s" % [
			s.slot_id, s.display_name, s.character_id,
			"AI" if s.is_ai() else "HUMAN", "/R" if s.is_ready else "/-",
		])
	_say("  seats=%d %s" % [Session.seat_count, rows])
