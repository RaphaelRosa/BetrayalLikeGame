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
##   godot --headless --path . -- --events         # room symbols, events, curses
##   godot --headless --path . -- --flow           # a discovery's whole ritual, in order
##   godot --headless --path . -- --art            # every room's art fits its tile
##   godot --headless --path . -- --nav            # every room is still walkable dressed
##   godot --path . -- --shot                      # renders → user://board_shot.png
##   godot --path . -- --pawns                     # every piece, idle and walking
##   godot --path . -- --ui                        # the turn menu mid-pick → user://ui_*.png
##   godot --path . -- --hud                       # the skin, every card, and nothing clipped
##   godot --headless --path . -- --deps           # which vendored art the game reaches
extends Node

var _tag := "?"
var _controller: MatchController = null
var _quit_after := 0.0
## --shot drives its own turns; the auto-play below would end them first.
var _shot_mode := false
## An action is already queued. See [method _play_turn].
var _acting := false
## Each satchel verb is exercised once per process. See [method _try_satchel].
var _used_item := false
var _gave_item := false
var _dropped_item := false
## The last card any room turned over, for --hud. A member rather than a local
## because it is written from a signal handler — see [method _check_card_stage].
var _card_seen: StringName = &""
## How many dice the last roll put on the table, for --hud. A member for the same
## reason [member _card_seen] is: a GDScript lambda captures locals by value, so a
## closure could not report back into one.
var _dice_seen: int = 0
## Whether a card owing a roll arrived with its Roll button already up. Sampled
## from the signal, because it is a question about one frame — see
## [method _on_card_for_roll].
var _roll_offered_early: bool = false
## Whether the turn banner was up in the instant a turn changed hands, for --hud.
## Sampled in the signal handler for the reason [member _roll_offered_early] is: it
## is a question about ONE instant, and a poll has already missed it.
var _banner_up: bool = false
## --flow: the whole match as an ordered stream of flow facts, each stamped with
## the millisecond it arrived. The recorder writes, [method _check_flow] reads.
var _flow_mode := false
var _flow_events: Array[Dictionary] = []
## --flow: which room each piece was last seen in, so pawns_changed can be turned
## into "entered a room" events. Budget spends fire the same signal and move nobody.
var _flow_rooms: Dictionary[int, int] = {}
## --flow: the live CardStage, found once. Sampled at the two instants the flow
## says it must be empty — the dungeon's dice arriving, and the turn changing.
var _flow_stage: CardStage = null


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	var mode := args[0]
	# `--devkit` as the MODE means "MCP harness only": the devkit is driving and
	# this harness must stay inert, or _play_turn plays the human seat out from
	# under the agent. `--devkit` BESIDE a real mode (e.g. `--solo --devkit`)
	# still runs that mode with the devkit observing — that pairing is the point.
	if mode == "--devkit":
		return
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
		"--art": _run_art()
		"--nav": _run_nav()
		"--items": _run_items()
		"--dice": _run_dice()
		"--events": _run_events()
		"--flow": await _run_flow()
		"--haunt": _run_haunt()
		"--shot": await _run_shot()
		"--pawns": await _run_pawns()
		"--ui": await _run_ui()
		"--hud": await _run_hud()
		"--deps": _run_deps()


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
	# Waits for the match to be OVER rather than for a number of seconds, with the
	# number only as a backstop. A turn is several actions long, every one of them
	# paced for somebody to read ([method AIAgent.think_time]), a card holds the
	# whole table for CARD_BEAT and its dice for ROLL_BEAT again — so how long a
	# match takes is now a property of how it is paced, and a fixed wait was a
	# number that had to be raised every time any of that was tuned.
	# Waited all the way back to the LOBBY, not merely out of IN_GAME: the results
	# stay up for POST_GAME_SECONDS afterwards, and the round trip back to a lobby
	# is half of what this mode exists to prove.
	# Fifteen minutes of headroom on a match that takes about half of it. The number
	# is a BACKSTOP and not a budget — what a match costs is now a property of how it
	# is paced, and the pacing is deliberately slow: a card nobody drew is held for
	# [constant MatchController.AI_CARD_BEAT], the dungeon's dice have a human pause
	# in front of them, and both phase announcements wait on a button. Every one of
	# those was a decision; this number is just the thing that stops a genuine hang
	# from running forever.
	for _tick in 9000:
		await get_tree().create_timer(0.1).timeout
		if Session.phase == Session.Phase.LOBBY:
			break
	# The phase flipping and the scene changing are not the same frame: only [Flow]
	# changes scenes and it always defers, because it runs from inside an RPC
	# handler while the current scene is still being iterated. Reporting on the
	# frame the phase changed reports the scene that is on its way out.
	for _frame in 2:
		await get_tree().process_frame
	_say("final phase=%d scene=%s" % [Session.phase, get_tree().current_scene])
	get_tree().quit()


## Plays one whole solo match and asserts the ORDER of everything a discovery
## sets in motion. This is the ritual, and it has been broken twice:
##
##   pawn enters the room -> the cards are dealt and one is drafted -> the card's
##   dice are thrown (if it rolls) -> the outcome lands -> the card is put away ->
##   the curse roll (if one is owed) -> the turn transition.
##
## Every step is recorded off the same signals the HUD listens to, stamped with
## the millisecond it arrived, and [method _check_flow] walks the stream once the
## match is over. The beats are asserted as LOWER bounds — a timer can fire a
## frame late but never early — and the card being "put away" is sampled off the
## real [CardStage], which is exactly why this mode never dismisses a card
## itself: the flow has to hold for a player who never touches the button.
func _run_flow() -> void:
	_tag = "FLOW"
	_flow_mode = true
	Flow.play_solo("Tester")
	await get_tree().process_frame
	Session.request_set_seat_count(3)
	await get_tree().process_frame
	Session.request_set_ready(true)
	await get_tree().process_frame
	Session.request_start_match()
	# The same backstop --solo uses, and a backstop for the same reason: how long a
	# match takes is a property of how it is paced, and the pacing is the thing
	# under test.
	for _tick in 9000:
		await get_tree().create_timer(0.1).timeout
		if Session.phase == Session.Phase.LOBBY:
			break
	for _frame in 2:
		await get_tree().process_frame
	var failures := _check_flow()
	_say("%s" % ("ALL FLOW CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _flow_note(event: Dictionary) -> void:
	event["t"] = Time.get_ticks_msec()
	_flow_events.append(event)


## --flow with a window: photographs the moments the ritual is made of, so a
## look-dev pass has frames to look at rather than adjectives. Headless runs
## skip it; the cap keeps a whole match from filling a directory.
var _flow_shots := 0

func _flow_snap(what: String, delay: float) -> void:
	if DisplayServer.get_name() == "headless" or _flow_shots >= 14:
		return
	_flow_shots += 1
	var index := _flow_shots
	await get_tree().create_timer(delay).timeout
	if not is_inside_tree():
		return
	for _frame in 2:
		await RenderingServer.frame_post_draw
	var path := "user://flow_%02d_%s.png" % [index, what]
	get_viewport().get_texture().get_image().save_png(path)
	_say("snap: %s" % ProjectSettings.globalize_path(path))


func _flow_stage_showing() -> bool:
	if _flow_stage == null or not is_instance_valid(_flow_stage):
		_flow_stage = get_tree().root.find_child("CardStage", true, false) as CardStage
	return _flow_stage != null and _flow_stage.is_showing()


## Turns pawns_changed into "a piece entered a room" events. The signal also
## fires for every action spent, so only an actual change of room is recorded.
func _flow_track_rooms() -> void:
	if _controller == null:
		return
	for slot in Session.slots:
		var room := _controller.get_pawns().room_of(slot.slot_id)
		if _flow_rooms.get(slot.slot_id, -1) != room:
			_flow_rooms[slot.slot_id] = room
			_flow_note({"k": "enter", "slot": slot.slot_id, "room": room})


## Wires the recorder onto a freshly attached controller. Every connection here
## is a FACT the flow is made of; the sampled fields (stage, picks, debts) are
## questions about one instant, asked inside the handler because a poll has
## already missed it.
func _flow_attach(node: MatchController) -> void:
	for slot in Session.slots:
		_flow_rooms[slot.slot_id] = node.get_pawns().room_of(slot.slot_id)
	node.pawns_changed.connect(_flow_track_rooms)
	node.turn_changed.connect(func(s: int, r: int) -> void:
		_flow_note({"k": "turn", "slot": s, "round": r,
			"stage": _flow_stage_showing(), "picks": node.pending_pick_count,
			"owes_roll": node.owes_roll(), "owes_curse": node.owed_curse_slot})
		# Mid-wipe, which is exactly when the turn menu must NOT be up.
		_flow_snap("banner", 0.6))
	node.dungeon_turn_begun.connect(func(r: int) -> void:
		_flow_note({"k": "dungeon", "round": r, "stage": _flow_stage_showing()}))
	node.cards_offered.connect(func(s: int, symbol: StringName, count: int) -> void:
		_flow_note({"k": "offer", "slot": s, "symbol": symbol, "count": count}))
	# The beat is recorded WITH the card: it depends on who drew it, and by the
	# time the stream is checked the seats are back in a lobby.
	node.card_drawn.connect(func(s: int, symbol: StringName, card_id: StringName) -> void:
		_flow_note({"k": "card", "slot": s, "symbol": symbol, "id": card_id,
			"beat": node.card_beat(s)})
		_flow_snap("card", 1.2))
	node.dice_rolled.connect(func(roll: TraitRoll) -> void:
		_flow_note({"k": "roll", "slot": roll.slot_id,
			"trait": roll.trait_id, "situation": roll.situation})
		_flow_snap("dice", 1.1))
	node.curse_roll_owed.connect(func(s: int) -> void:
		_flow_note({"k": "owe", "slot": s, "stage": _flow_stage_showing()})
		if s >= 0:
			_flow_snap("curse", 1.0))
	node.curse_thrown.connect(func(_faces: PackedByteArray, _threshold: int) -> void:
		_flow_note({"k": "thrown"}))
	node.curse_rolled.connect(func(_total: int, _threshold: int, broken: bool) -> void:
		_flow_note({"k": "verdict", "broken": broken}))


## Walks the recorded stream once and asserts the ritual held every single time.
## Beats are lower bounds in milliseconds; EPS absorbs frame quantisation, which
## can only ever make a wait LONGER.
func _check_flow() -> int:
	const EPS := 150
	var failures := 0
	var fail := func(t: int, msg: String) -> void:
		_say("  FAIL @%dms: %s" % [t, msg])

	var seg_slot := -1        # whose turn the stream is inside
	var entered := false      # that seat entered a room this turn
	var offer_open := false   # cards dealt, none drafted yet
	var last_card_ms := -1    # the most recent card fact this turn
	var last_card_beat := 0.0 # and the beat the table was owed for it
	var pending_event: EventDef = null # an event shown but not yet resolved
	var pending_event_id: StringName = &""
	var event_roll_ms := -1
	var outcome_just := false # the previous card fact was an event's outcome
	var owed_slot := -1
	var thrown_ms := -1
	var turns := 0
	var offers := 0
	var cards := 0
	var rolled_events := 0
	var curse_rolls := 0

	for e in _flow_events:
		var t := int(e["t"])
		var kind := String(e["k"])
		if kind == "turn" or kind == "dungeon":
			# The transition is the LAST thing. Every debt the previous turn ran up
			# must be settled before the clock moves on.
			if pending_event != null:
				fail.call(t, "the turn moved on while %s still owed its outcome" % pending_event_id)
				failures += 1
			if owed_slot >= 0:
				fail.call(t, "the turn moved on while seat %d still held the dungeon's dice" % owed_slot)
				failures += 1
			if bool(e["stage"]):
				fail.call(t, "a card was still on the stage as the turn changed hands")
				failures += 1
			if last_card_ms >= 0 and t - last_card_ms < int(last_card_beat * 1000.0) - EPS:
				fail.call(t, "the next turn began %dms after a card owed a %.1fs beat" % [
					t - last_card_ms, last_card_beat])
				failures += 1
			if kind == "turn":
				turns += 1
				if int(e["picks"]) > 0:
					fail.call(t, "a turn began with a pick still pending")
					failures += 1
				if int(e["owes_roll"]) >= 0:
					fail.call(t, "a turn began with dice still owed on a card")
					failures += 1
				if int(e["owes_curse"]) >= 0:
					fail.call(t, "a turn began with the curse roll still owed")
					failures += 1
			seg_slot = int(e.get("slot", -2))
			entered = false
			offer_open = false
			last_card_ms = -1
			pending_event = null
			event_roll_ms = -1
			outcome_just = false
		elif kind == "enter":
			if int(e["slot"]) == seg_slot:
				entered = true
		elif kind == "offer":
			if int(e["count"]) > 0:
				offers += 1
				if int(e["slot"]) != seg_slot:
					fail.call(t, "cards dealt to seat %d during seat %d's turn" % [
						int(e["slot"]), seg_slot])
					failures += 1
				if not entered:
					fail.call(t, "cards dealt before the pawn had entered a room")
					failures += 1
				offer_open = true
		elif kind == "card":
			var card_id: StringName = e["id"]
			if card_id == &"":
				# A deck with nothing left: a log line, no card, no halt, no beat.
				continue
			var symbol: StringName = e["symbol"]
			if pending_event != null and symbol == RoomSymbol.EVENT \
					and card_id == pending_event_id:
				# The same card again: the outcome landing. See CardStage — the card
				# is updated in place, and this second fact is what updates it.
				if pending_event.rolls():
					if event_roll_ms < 0:
						fail.call(t, "%s resolved before its dice were thrown" % card_id)
						failures += 1
					elif t - event_roll_ms < int(MatchController.ROLL_BEAT * 1000.0) - EPS:
						fail.call(t, "%s's rung lit %dms after the dice — the table never got ROLL_BEAT" % [
							card_id, t - event_roll_ms])
						failures += 1
					else:
						rolled_events += 1
				pending_event = null
				outcome_just = true
				last_card_ms = t
				last_card_beat = float(e["beat"])
			else:
				cards += 1
				if int(e["slot"]) != seg_slot:
					fail.call(t, "a card for seat %d during seat %d's turn" % [
						int(e["slot"]), seg_slot])
					failures += 1
				# An item can arrive with no offer in exactly one way: an event's
				# outcome turned it up. Everything else is drafted from a deal.
				if not offer_open and not (symbol == RoomSymbol.ITEM and outcome_just):
					fail.call(t, "%s turned up with no cards dealt before it" % card_id)
					failures += 1
				offer_open = false
				outcome_just = false
				if symbol == RoomSymbol.EVENT:
					pending_event = EventCatalog.get_def(card_id)
					pending_event_id = card_id
					event_roll_ms = -1
					if pending_event == null:
						fail.call(t, "%s is not an event the catalog knows" % card_id)
						failures += 1
				last_card_ms = t
				last_card_beat = float(e["beat"])
		elif kind == "roll":
			if pending_event != null and int(e["slot"]) == seg_slot \
					and StringName(e["trait"]) == pending_event.trait_id \
					and StringName(e["situation"]) == pending_event.situation:
				event_roll_ms = t
			elif last_card_ms >= 0 and pending_event == null:
				# The card is done — its dice thrown, its outcome lit, or it never
				# had any — and NOTHING else in the ritual rolls after that: the card
				# is put away, the curse roll (its own fact, never a trait roll) is
				# made, and the turn moves on. A trait roll landing here reads as the
				# card's dice arriving out of order, whatever it is actually for.
				fail.call(t, "%s %s dice landed after this turn's card was done — nothing in the ritual rolls there" % [
					e["trait"], e["situation"]])
				failures += 1
		elif kind == "owe":
			if int(e["slot"]) < 0:
				owed_slot = -1
			else:
				curse_rolls += 1
				if pending_event != null:
					fail.call(t, "the dungeon's dice arrived while %s still owed its outcome" % pending_event_id)
					failures += 1
				if int(e["slot"]) != seg_slot:
					fail.call(t, "the dungeon's dice handed to seat %d during seat %d's turn" % [
						int(e["slot"]), seg_slot])
					failures += 1
				if last_card_ms < 0:
					fail.call(t, "the dungeon's dice arrived with no card drawn this turn")
					failures += 1
				elif t - last_card_ms < int(last_card_beat * 1000.0) - EPS:
					fail.call(t, "the dungeon's dice arrived %dms after the card — before the table's %.1fs beat" % [
						t - last_card_ms, last_card_beat])
					failures += 1
				if bool(e["stage"]):
					fail.call(t, "the dungeon's dice arrived while a card was still on the stage")
					failures += 1
				owed_slot = int(e["slot"])
				thrown_ms = -1
		elif kind == "thrown":
			if owed_slot < 0:
				fail.call(t, "the dungeon's dice landed with nobody holding them")
				failures += 1
			thrown_ms = t
		elif kind == "verdict":
			# A forced break settles with no throw; only an honest one owes the beat.
			if thrown_ms >= 0 and t - thrown_ms < int(MatchController.ROLL_BEAT * 1000.0) - EPS:
				fail.call(t, "the dungeon answered %dms after its dice landed — the table never added them up" % [
					t - thrown_ms])
				failures += 1
			thrown_ms = -1

	# The stream has to have EXERCISED the ritual to vouch for it. A match with no
	# cards in it proves nothing, and a pass it printed would be a lie.
	if cards == 0:
		_say("  FAIL: no card was ever drawn — the flow was never exercised")
		failures += 1
	if curse_rolls == 0:
		_say("  FAIL: no curse roll was ever owed — the back half of the ritual was never exercised")
		failures += 1
	if rolled_events == 0:
		_say("  note: no event with dice on it came up this match; that leg went unmeasured")
	_say("flow: %d turns, %d deals, %d cards, %d rolled events, %d curse rolls measured" % [
		turns, offers, cards, rolled_events, curse_rolls])
	return failures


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
	await get_tree().create_timer(float(_quit_after if _quit_after > 0 else 90.0)).timeout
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

	for _frame in 2400:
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
			_take_pawn_action()

	for _frame in 3:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("user://board_shot.png")
	_say("saved %s" % ProjectSettings.globalize_path("user://board_shot.png"))
	get_tree().quit()


## Every character's piece, lined up, half of them standing and half mid-stride.
##
## `--shot` frames a whole dungeon, at which zoom a piece is thirty pixels tall
## and a walk cycle with a knee bending the wrong way looks exactly like a walk
## cycle with a knee bending the right way. This is the only view that can tell
## them apart, which is the entire reason it exists: the animation is authored in
## code against a rig nobody in this repo modelled, so it has to be LOOKED at.
##
## It also asserts the parts a picture cannot: that every character resolves to a
## real model rather than silently falling back to the capsule, and that the rig
## it carries is one [PawnAnimation] can actually drive.
func _run_pawns() -> void:
	_tag = "PAWNS"
	_shot_mode = true
	var failures := 0
	# The menu is still the current scene and its HUD is a CanvasLayer over
	# everything, so without this the line-up is photographed through it.
	if get_tree().current_scene != null:
		get_tree().current_scene.queue_free()
		await get_tree().process_frame
	var world := Node3D.new()
	get_tree().root.add_child(world)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.06, 0.06, 0.08)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.42, 0.45, 0.55)
	environment.ambient_light_energy = 0.9
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	world.add_child(world_environment)

	var key := DirectionalLight3D.new()
	key.transform = Transform3D(Basis.from_euler(Vector3(-0.9, 0.7, 0.0)), Vector3(0, 8, 0))
	key.light_energy = 1.3
	world.add_child(key)

	# Two rows: the seats in front, the monsters behind them. A foe is a piece by
	# exactly the same contract — a model on a base, walking and facing where it
	# walks — so it is checked by exactly the same three questions, and this is the
	# only view at which a stride can be told from a broken one.
	var ids := Catalog.all_ids()
	var walkers: Array[PawnView] = []
	var spots: Array[Vector3] = []
	# One row, alternating: every other piece is walking, so the same picture
	# carries both clips and the difference between them is side by side.
	for i in ids.size():
		var pawn := Pawn.create(i, ids[i])
		var view := PawnView.build(pawn)
		var spot := Vector3(float(i) * 2.0 - float(ids.size() - 1), 0.0, 0.0)
		world.add_child(view)
		view.move_to(spot, true)
		view.set_active(i % 4 == 1)
		if i % 2 == 1:
			# Aimed a long way off to the side so the walk clip keeps running and
			# the piece is turned across the camera rather than towards it, which
			# is the angle a stride actually reads at.
			view.move_to(spot + Vector3(40.0, 0.0, 0.0))
			walkers.append(view)
			spots.append(spot)
		failures += _check_piece_art(ids[i], view)

	var foe_ids := FoeCatalog.all_ids()
	for i in foe_ids.size():
		var foe := Foe.create(i, foe_ids[i], 0, true)
		var view := PawnView.build_foe(foe)
		var spot := Vector3(float(i) * 2.6 - float(foe_ids.size() - 1), 0.0, -4.0)
		world.add_child(view)
		view.move_to(spot, true)
		# Every other one laid out, so the stun reads in the same picture as the
		# stride. A stunned monster is still on its tile and still hittable.
		view.set_downed(i % 2 == 1)
		if i % 2 == 0:
			view.move_to(spot + Vector3(40.0, 0.0, 0.0))
			walkers.append(view)
			spots.append(spot)
		failures += _check_piece_art(foe_ids[i], view)

	var camera := Camera3D.new()
	camera.transform = Transform3D(
		Basis.from_euler(Vector3(-0.22, 0.0, 0.0)), Vector3(0.0, 2.2, 13.0))
	camera.fov = 50.0
	world.add_child(camera)
	camera.make_current()

	# Long enough for the cross-fade into `walk` to finish and the stride to be
	# somewhere in the middle of itself rather than at the loop point. The walkers
	# are pinned back to their marks every frame: they have to keep BELIEVING they
	# are going somewhere for the clip to run, but they must not leave the shot.
	for _frame in 40:
		await get_tree().process_frame
		for i in walkers.size():
			walkers[i].position = spots[i]
	failures += _check_pawn_facing(walkers)
	for _frame in 3:
		await RenderingServer.frame_post_draw
		for i in walkers.size():
			walkers[i].position = spots[i]
	get_viewport().get_texture().get_image().save_png("user://pawns.png")
	_say("saved %s" % ProjectSettings.globalize_path("user://pawns.png"))
	_say("%s" % ("ALL PAWN CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Every walking piece is pointed the way it is walking.
##
## In a still, a figure walking away and a figure walking towards you are the same
## silhouette, and a model whose art faces -Z looks perfectly fine right up until
## it moonwalks across the board. So this is asserted rather than eyeballed: the
## walkers above are all aimed at +X, and art faces +Z, so each one's rotated
## forward vector has to come out pointing along +X.
func _check_pawn_facing(walkers: Array[PawnView]) -> int:
	var failures := 0
	for view in walkers:
		var art := view.get_node_or_null(^"Art") as Node3D
		if art == null:
			continue
		var facing := art.global_transform.basis.z.normalized()
		if facing.dot(Vector3.RIGHT) < 0.9:
			_say("  FAIL pawn %d: walking +X but facing %v" % [view.slot_id, facing])
			failures += 1
	if failures == 0:
		_say("facing: %d walking pieces all pointed the way they are going"
			% walkers.size())
	return failures


## A character that quietly falls back to the capsule looks fine in a screenshot
## and is a character with no model. Named parts, not a node count: the point is
## that the art resolved AND that it brought a rig the clips can drive.
func _check_piece_art(character_id: StringName, view: PawnView) -> int:
	var failures := 0
	if view.get_node_or_null(^"Base") == null:
		_say("  FAIL %s: no seat-coloured base" % character_id)
		failures += 1
	var art := view.get_node_or_null(^"Art")
	if art == null:
		_say("  FAIL %s: fell back to the placeholder capsule" % character_id)
		return failures + 1
	var animator := view.get_node_or_null(^"Animator") as AnimationPlayer
	if animator == null:
		_say("  FAIL %s: model has no animator" % character_id)
		return failures + 1
	for clip in [PawnAnimation.IDLE, PawnAnimation.WALK]:
		if not animator.has_animation(String(clip)):
			_say("  FAIL %s: no %s clip" % [character_id, clip])
			failures += 1
	# An animator whose tracks resolve to nothing plays happily and moves no
	# bones at all, which is the failure this whole mode exists to catch.
	var idle := animator.get_animation(String(PawnAnimation.IDLE))
	if idle != null and idle.get_track_count() == 0:
		_say("  FAIL %s: idle clip has no tracks" % character_id)
		failures += 1
	return failures


## Both halves of the turn menu, with the board's targets lit up behind it.
##
## A turn action is a verb then a click, so a screenshot of the buttons alone
## says nothing. This presses the REAL buttons through their `pressed` signal —
## which means it breaks loudly if the HUD moves, and that is the point.
func _run_ui() -> void:
	const PAWN_ROW := "Game/HUD/Root/Margin/VBox/PawnPanel/PawnMargin/PawnRow/"
	const MENU := PAWN_ROW + "ActionRow/"
	const SATCHEL := PAWN_ROW + "SatchelRow/"
	const ITEM := PAWN_ROW + "ItemRow/"
	_tag = "UI"
	_shot_mode = true
	var failures := 0
	Flow.play_solo("Tester", 3)
	await get_tree().process_frame
	Session.request_set_ready(true)
	await get_tree().process_frame
	Session.request_start_match()

	# Play on until the local seat is on the clock with a dungeon behind it, both
	# verbs live, and enough budget for both halves of this test — a menu with one
	# live option is not worth a picture.
	#
	# Bounded in SECONDS. Every pause in this game is a real timer — the AI's think,
	# the card beat, ROLL_BEAT — so a frame budget is a budget in whatever units the
	# machine happens to be rendering in.
	#
	# Generous, and it has had to grow: a round is as long as the pacing says it is,
	# and an AI seat's card now holds the table for [constant
	# MatchController.AI_CARD_BEAT]. What this waits for is two or three whole rounds
	# of that, so the ceiling has to be several times what a round costs rather than
	# a number that was comfortable at the last set of beats.
	var opening := Time.get_ticks_msec() + 150000
	while Time.get_ticks_msec() < opening:
		await get_tree().process_frame
		if _controller == null:
			continue
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
			continue
		if not _free_to_act():
			continue
		if _controller.get_board().room_count() >= 4 \
				and _controller.active_actions_left() >= 2 \
				and not _controller.move_targets().is_empty() \
				and _controller.next_frontier_door_id() != -1 \
				and _menu_on_screen():
			_say("stopped on a live turn menu: %d rooms to walk to, %d doors here, %d actions" % [
				_controller.move_targets().size(), _controller.doors_here().size(),
				_controller.active_actions_left()])
			break
		_take_pawn_action()

	# The satchel row, opened on whatever this seat is carrying. Optional: items
	# come out of a room's ITEM symbol now that there is no Search, so a seat can
	# genuinely reach this point empty-handed — and a stop condition nobody could
	# ever satisfy is worse than a missing picture.
	if _controller.get_items().count(Session.local_slot_id()) > 0:
		await _press_and_shoot(SATCHEL + "ItemButton0", "ui_item.png")
		await _press_and_shoot(ITEM + "CloseItemButton", "")

	# Doors first: opening one walks the piece through, so it would not be
	# standing at these doors afterwards to photograph them.
	await _press_and_shoot(MENU + "OpenDoorButton", "ui_door.png")
	failures += await _check_step_through()

	# The room it walked into may well have turned a card over, and a draw stops a
	# piece where it stands — so the turn is very often OVER by here. Play on until
	# this seat is back on the clock with somewhere to walk, rather than assuming
	# the door left it any budget at all.
	var walkable := false
	var over := false
	# When the barren-turn state (see below) started, or 0 while it is not on.
	var barren_since := 0
	# Four minutes, and it has had to grow twice. A round now costs a turn beat, a
	# card beat per card, the resolve beat, and — on any turn a curse came up — the
	# whole curse ritual with a human pause in the middle of it. What this waits for
	# is two or three of those, so the ceiling is a multiple of a round rather than a
	# number that was comfortable at the last set of beats.
	var patience := Time.get_ticks_msec() + 240000
	while Time.get_ticks_msec() < patience:
		if _free_to_act() and not _controller.move_targets().is_empty() \
				and _menu_on_screen():
			walkable = true
			break
		if not _controller.is_running:
			# The night ended while this was waiting for another go. A NOTE, not a
			# failure, and the same call every other check in this file makes: the
			# match is not obliged to last as long as the harness would like, and a
			# test that fails because the game finished is a test measuring itself.
			over = true
			break
		if _controller.get_pawns().is_dead(Session.local_slot_id()):
			# And this seat is never getting another go. A dead piece still comes
			# round on the clock and its turn is that it does not get up, so
			# [method MatchController.move_targets] is empty forever — the loop would
			# spin out its whole patience and then report a failure whose cause was a
			# monster. Damage has been lethal since the haunt landed, so this became
			# reachable the day the second half of a match did.
			over = true
			break
		if _free_to_act() and _controller.move_targets().is_empty() \
				and _controller.doors_here().is_empty() \
				and _controller.attack_targets().is_empty():
			# Alive, on the clock, and able to do nothing at all — the haunt has
			# eaten this piece's Speed, or the board has closed around it. Down but
			# not dead is a legitimate state the match can leave a seat in for the
			# rest of the night, and four minutes of watching it end empty turns is
			# the same "failure whose cause was a monster" as the branch above.
			#
			# HELD for a while before it counts: the tail of every ordinary turn
			# passes through this exact state — budget spent, End Turn in flight,
			# the card beat holding the resolve — and that tail can honestly last
			# a card beat plus change. Only a seat stuck like this across whole
			# turns is actually crippled.
			if barren_since == 0:
				barren_since = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - barren_since > 20000:
				over = true
				break
		else:
			barren_since = 0
		await get_tree().process_frame
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
		elif _free_to_act() or _controller.owes_roll_locally() \
				or _controller.owes_curse_locally() or _mine_to_pick():
			_take_pawn_action()
	if over:
		_say("note: the match ended, or this seat died or was crippled, before it came round again; the board click was not exercised")
		_say("UI CHECKS PASSED")
		get_tree().quit(0)
		return
	if not walkable:
		_say("  FAIL: never came round to a turn with anywhere to walk")
		_say("1 FAILURES")
		get_tree().quit(1)
		return

	await _press_and_shoot(MENU + "MoveButton", "ui_move.png")

	failures += await _wheel_board()
	# Orbit the board WITH THE PICK OPEN, which is the one moment the two meanings
	# of the right button collide. It asserts both of them at once and neither
	# needs a line of its own: if the drag were mistaken for a cancel the verb
	# would be gone and the click below would land on nothing, and if the pick
	# still used a hard-coded angle instead of the live camera the click would land
	# on the wrong room. Either way the move assertion fails.
	failures += await _orbit_board()
	# And slide it aside and ask for it back, which is the OTHER button that means
	# two things — and the one that can lose the player, so the way back is
	# asserted in the same breath as the way out.
	failures += await _drag_board()

	# The camera is settled BEFORE a target is chosen, by aiming at the room the
	# piece is already standing in. Aiming waits, and up to 180 frames of waiting
	# is long enough for this seat's turn to end — so a target picked before the
	# wait is a target that may not be legal by the time it is clicked, and the
	# assertion below would then be measuring the harness rather than the game.
	var standing := _controller.get_board().get_room(
		_controller.get_pawns().room_of(Session.local_slot_id()))
	await _aim_world(standing.world_center())
	# Two attempts, and the second is not papering over a bug. The camera eases and
	# frequently has not finished by the time this runs (it says so above); a click
	# aimed through a moving camera lands a little off the room it was aimed at, and
	# missing a tile is the harness's aim being wrong rather than the game's picking
	# being wrong. A move that fails TWICE is worth failing over.
	var landed := -1
	var target := -1
	for _attempt in 2:
		if not _controller.can_act_locally() or _controller.move_targets().is_empty():
			break
		target = _controller.move_targets()[0]
		var room := _controller.get_board().get_room(target)
		# Already settled, so this usually returns without waiting.
		await _push_click(await _aim_world(room.world_center()))
		landed = _controller.get_pawns().room_of(Session.local_slot_id())
		if landed == target:
			break

	if target < 0:
		_say("note: the turn passed while the camera settled; no move assertion made")
	elif landed == target:
		_say("clicked room %d on the board and the piece walked there" % target)
	else:
		_say("  FAIL: clicked room %d twice, the piece is in room %d" % [target, landed])
		_say("       seat=%d local=%d acting=%s actions=%d targets=%s" % [
			_controller.current_slot_id, Session.local_slot_id(),
			_controller.can_act_locally(), _controller.active_actions_left(),
			_controller.move_targets()])
		failures += 1

	_say("%s" % ("UI CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Clicks a door and checks the piece ended up on the other side of it.
##
## Opening a door and walking through it is ONE action: the step is not offered,
## it is a consequence. So the thing to assert is that the piece is standing in
## the room that just appeared, and that the whole thing cost exactly one action.
##
## Unless the room turned a card over, and then it cost the REST OF THE TURN — the
## two are the same rule seen from either end, and both are worth asserting: a
## draw must take the whole budget, and a quiet room must take exactly one action.
func _check_step_through() -> int:
	var door := _controller.doors_here()[0]
	# AIMED first, then sampled, then clicked — in that order and for a reason.
	# Aiming waits for the camera to stop easing, which is up to 180 frames of the
	# other seats playing on; a budget read on the near side of that wait belongs
	# to a turn that may well be over by the time the click lands, and the
	# assertion below would then read a fresh turn's budget as a spend.
	var at := await _aim_world(door.world_position(0.0))
	var seat_before := _controller.current_slot_id
	var rooms_before := _controller.get_board().room_count()
	var actions_before := _controller.active_actions_left()

	await _push_click(at)
	# Several ways to fit it means the seat is still being asked where it goes.
	if _controller.is_choosing_locally():
		_controller.request_confirm_placement()
		await get_tree().process_frame

	if _controller.current_slot_id != seat_before:
		# The turn moved on under the test. Nothing was proved and nothing was
		# disproved, so say so rather than reporting a fresh budget as a spend.
		_say("note: the turn passed to seat %d mid-click; no budget assertion made" % [
			_controller.current_slot_id])
		return 0

	var rooms_after := _controller.get_board().room_count()
	if rooms_after == rooms_before:
		# The deck had nothing for this door, so it was sealed and there is
		# nowhere to have stepped. Still an action spent, just not a journey.
		_say("clicked door %d — it was a dead end, piece stays put" % door.door_id)
		return 0

	var standing := _controller.get_pawns().room_of(Session.local_slot_id())
	var arrived := rooms_after - 1
	var failures := 0
	if standing != arrived:
		_say("  FAIL: opened door %d onto room %d, the piece is in room %d" % [
			door.door_id, arrived, standing])
		failures += 1
	# Asserted off the room's AUTHORED symbol rather than off what was drawn: a
	# symbol room whose deck had nothing to give draws no card and so does not
	# halt, and that is a legal outcome rather than a missed one.
	var left := _controller.active_actions_left()
	var symbol := RoomCatalog.symbol_of(_controller.get_board().get_room(arrived).def_id)
	# A boon room is as free of the brake as a quiet one: the halt is on the
	# card, and neither of these draws one.
	var quiet := not RoomSymbol.draws_card(symbol)
	if quiet and left != actions_before - 1:
		_say("  FAIL: a %s door cost %d actions, should cost 1" % [
			symbol if symbol != RoomSymbol.NONE else &"quiet", actions_before - left])
		failures += 1
	elif not quiet and left != 0 and left != actions_before - 1:
		_say("  FAIL: room %d is a %s room and left %d of %d actions" % [
			arrived, symbol, left, actions_before])
		failures += 1
	if failures == 0:
		_say("clicked door %d and the piece stepped through into room %d (%s) for 1 action%s" % [
			door.door_id, arrived, symbol if not quiet else "quiet",
			", and the draw stopped it there" if left == 0 else ""])
	return failures


#region --deps
# Which of the vendored art the game can actually reach, and what that means for
# what has to be shipped.

## The vendored tree the export filter is about.
const VENDORED := "res://assets/synty/"


## Walks out from everything loaded BY PATH AT RUNTIME and reports what is
## reachable under [constant VENDORED].
##
## [b]Why this cannot be worked out by the exporter.[/b] Godot's "export selected
## resources" mode follows dependencies from the scenes it is given — and almost
## none of this game's art is a dependency of a scene. Room art, character art and
## every interface sprite are PATHS in a catalog, loaded by string at runtime
## ([method RoomCatalog.art_path], [method Catalog.art_path],
## [method UiSkin.every_path]). That is a deliberate design — it is what keeps the
## catalogs loadable in a headless process — and the price is that the export has
## to be told, which is what this mode is for.
##
## Prints directories that are entirely unreachable, largest first. Those are safe
## to put in `exclude_filter`; see docs/building.md §3.
func _run_deps() -> void:
	_tag = "DEPS"
	var reached := {}
	var queue: Array[String] = []
	for character_id in Catalog.all_ids():
		queue.append(Catalog.art_path(character_id))
	queue.append(RoomCatalog.entrance().art_path)
	for def in RoomCatalog.draftable():
		queue.append(def.art_path)
	# Monsters are a root too, and they are exactly the kind this mode exists for:
	# a foe's model is a PATH in a catalog loaded at runtime, so nothing in the
	# scene tree depends on it and the exporter cannot work it out. Forget this and
	# --deps reports a whole pack unreachable, the filter excludes it, and the
	# haunt's monsters come up as bare bases in the build and nowhere else.
	for foe_id in FoeCatalog.all_ids():
		var foe_def := FoeCatalog.get_def(foe_id)
		if foe_def != null:
			queue.append(foe_def.art)
	queue.append_array(UiSkin.every_path())
	queue.append_array(UiMotion.every_path())

	# Breadth-first over ResourceLoader's own dependency list, which is the same
	# answer the exporter would compute — asked of the roots it cannot know about.
	while not queue.is_empty():
		var path: String = queue.pop_back()
		if path.is_empty() or reached.has(path) or not ResourceLoader.exists(path):
			continue
		reached[path] = true
		for dep in ResourceLoader.get_dependencies(path):
			# "uid::abc::res://real/path.res" — the path is the last field.
			queue.append(dep.get_slice("::", dep.get_slice_count("::") - 1))

	var vendored: Array[String] = []
	_gather_files(VENDORED, vendored)

	# Rolled up the whole way: every file counts towards each of its ancestors, so
	# a directory knows whether anything ANYWHERE beneath it is reached. Counting
	# only a directory's own files would call a folder of subfolders dead because
	# it happens to hold nothing but a README.
	var files := {}
	var live := {}
	var bytes := {}
	var wanted := 0
	for path in vendored:
		var hit := reached.has(path)
		wanted += 1 if hit else 0
		var size := _file_size(path)
		var dir := path.get_base_dir()
		while dir.begins_with(VENDORED.trim_suffix("/")):
			files[dir] = int(files.get(dir, 0)) + 1
			bytes[dir] = int(bytes.get(dir, 0)) + size
			if hit:
				live[dir] = int(live.get(dir, 0)) + 1
			dir = dir.get_base_dir()

	_say("reached %d of %d files under %s" % [wanted, vendored.size(), VENDORED])
	_say("")
	_say("Entirely unreachable, and therefore safe in exclude_filter:")
	# Topmost dead directories only. A dead branch reported twenty times over is a
	# filter nobody will keep in step with the tree.
	var dead: Array[String] = []
	for dir: String in files:
		if int(live.get(dir, 0)) > 0:
			continue
		var parent := dir.get_base_dir()
		if int(files.get(parent, 0)) > 0 and int(live.get(parent, 0)) == 0:
			continue # The parent is dead too and will be reported instead.
		dead.append(dir)
	dead.sort_custom(func(a: String, b: String) -> bool:
		return int(bytes.get(a, 0)) > int(bytes.get(b, 0)))

	var saved := 0
	for dir in dead:
		saved += int(bytes.get(dir, 0))
		_say("  %-58s %5.1f MB  (%d files)" % [
			dir.trim_prefix("res://") + "/*",
			float(bytes.get(dir, 0)) / 1048576.0, int(files.get(dir, 0))])
	if dead.is_empty():
		_say("  (nothing — every directory holds something the game reaches)")
	else:
		_say("")
		_say("%.0f MB of source, out of %.0f MB vendored." % [
			float(saved) / 1048576.0,
			float(bytes.get(VENDORED.trim_suffix("/"), 0)) / 1048576.0])
	get_tree().quit()


static func _file_size(path: String) -> int:
	var handle := FileAccess.open(path, FileAccess.READ)
	return handle.get_length() if handle != null else 0


## Every file under [param root], recursively. Skips Godot's own sidecars: an
## `.import` is shipped or not shipped with the thing it describes, never on its
## own, and counting them would double every number above.
func _gather_files(root: String, into: Array[String]) -> void:
	var dir := DirAccess.open(root)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var path := root.path_join(name)
		if dir.current_is_dir():
			_gather_files(path, into)
		elif not name.ends_with(".import") and not name.ends_with(".uid"):
			into.append(path)
		name = dir.get_next()
	dir.list_dir_end()


#endregion


#region --hud
# Everything the interface is made of, checked without playing a match — and then
# the real HUD of a real match walked over for the two mistakes a screenshot never
# catches: a label wider than the thing holding it, and an icon with nothing to
# say what it means.

## Slack allowed before a control counts as too small for what is in it. One
## pixel, because layout arithmetic rounds and a whole-pixel overflow is the only
## kind anybody can see.
const FITS_SLACK := 1.0


func _run_hud() -> void:
	_tag = "HUD"
	_shot_mode = true
	var failures := 0

	failures += _report("skin", UiSkin.authoring_errors())
	failures += _report("motion", UiMotion.authoring_errors())
	failures += _report("cards", CardView.authoring_errors())
	failures += _report("banner", TurnBanner.authoring_errors())
	failures += _report("herald", PhaseHerald.authoring_errors())
	failures += _report("curse roll", CurseRoll.authoring_errors())
	failures += _report("stage", HudStage.authoring_errors())
	_say("skin: %d sprites, %d shaders, %d cards to print" % [
		UiSkin.every_path().size(), UiMotion.every_path().size(),
		EventCatalog.size() + CurseCatalog.size() + ItemCatalog.size()])

	failures += await _check_every_card()
	failures += await _check_every_sheet()
	failures += await _check_endings()
	failures += await _check_heralds()

	# Then every screen in the game, in the order a player meets them. Each is
	# walked for the two mistakes a screenshot never catches, because the content
	# on them is only at its real length once something real is in them — the
	# longest item name a deck actually deals, the widest character name, a room
	# label at full stretch.
	failures += await _check_screen("MainMenu", "hud_menu.png")

	Flow.play_solo("Tester", 3)
	await get_tree().process_frame
	for _frame in 4:
		await get_tree().process_frame
	failures += await _check_screen("Lobby", "hud_lobby.png")

	Session.request_set_ready(true)
	await get_tree().process_frame
	Session.request_start_match()
	# Played on only until the local seat is on the clock with a dungeon behind it.
	# It used to wait for a satchel with something in it, which Search made a
	# certainty and the item symbol does not — a seat can go a whole match without
	# walking into an item room, and the wait would then burn the match instead.
	for _frame in 4000:
		await get_tree().process_frame
		if _controller == null:
			continue
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
			continue
		if not _controller.can_act_locally() or _controller.has_pending_draft():
			continue
		if _controller.get_board().room_count() >= 3:
			break
		_take_pawn_action()

	failures += await _check_turn_banner()

	# The ritual first — deal, pick, throw — because it is the pickiest thing here
	# and a match is only three rounds long. Everything after it will find what it
	# needs on more or less any turn.
	failures += await _check_card_ritual()

	failures += await _check_card_stage()

	# Then the HUD, with the sheet open — half of it only exists while something
	# is open, and a check that skips what it cannot see passes for the wrong
	# reason.
	var sheet_button := get_tree().root.find_child("SheetButton", true, false) as Button
	if sheet_button != null:
		sheet_button.button_pressed = true
	failures += await _check_screen("Game", "hud_sheet.png")
	if sheet_button != null:
		sheet_button.button_pressed = false
	failures += await _check_dice()

	_say("%s" % ("HUD CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Plays on until a room turns a card over, and checks the card got on the stage.
##
## The one part of the interface with no button anywhere near it: a card arrives
## because somebody walked into a room, and everything between that and a card on
## screen is signal wiring. So it is checked by making the thing HAPPEN and looking,
## rather than by building a [CardView] and trusting the wiring around it.
func _check_card_stage() -> int:
	if _controller == null or not is_instance_valid(_controller):
		# A note, not a failure. The card stage has already been exercised by
		# [method _check_card_ritual] — backs and the roll button both live on it —
		# and a three-round match is allowed to be over by the time this runs.
		_say("note: the match was over before the card stage could be re-checked")
		return 0
	var stage := get_tree().root.find_child("CardStage", true, false) as CardStage
	if stage == null:
		_say("  FAIL: the HUD has no card stage")
		return 1

	# A MEMBER, not a local. A GDScript lambda captures locals by VALUE, so a
	# closure assigning to one here would be writing to its own copy and this loop
	# would run until the match ended without ever noticing a card.
	_card_seen = &""
	_controller.card_drawn.connect(_on_card_seen)

	# Bounded in seconds, like every other wait in this file: what is being waited
	# on is a chain of real timers, so a frame budget is a budget in whatever units
	# the machine happens to be rendering in.
	var until := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		if _card_seen != &"":
			break
		if _controller == null or not is_instance_valid(_controller):
			# A note for the same reason the two above are: the stage has already
			# been exercised by [method _check_card_ritual], and a three-round match
			# is allowed to be over by the time this gets its own turn.
			_say("note: the match ended before this check got a card of its own")
			return 0
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
		elif _free_to_act() or _controller.owes_roll_locally() \
				or _controller.owes_curse_locally() or _mine_to_pick():
			_take_pawn_action()
	if _card_seen == &"":
		_say("  FAIL: played a whole match and no room ever turned a card over")
		return 1

	if not stage.is_showing():
		_say("  FAIL: %s was drawn and nothing reached the stage" % _card_seen)
		return 1
	_say("stage: %s was drawn and is on screen" % _card_seen)
	# The card comes out from under a veil that takes UiMotion.REVEAL to sweep off
	# it — measuring or photographing before that is over gets a card that is still
	# half covered.
	await get_tree().create_timer(UiMotion.REVEAL + 0.15).timeout
	# Checked while it is UP, so the card's own labels are measured at the width
	# they are actually drawn at.
	var failures := _check_fits(stage) + _check_tooltips(stage)
	await _shoot("hud_card.png")
	return failures


## The whole card ritual, in one pass over a real match.
##
## A room deals backs, somebody turns one over, and if it is an event somebody
## throws its dice. That is one sequence and it is checked as one, because
## checking the halves separately meant each half had to find its OWN discovery
## in a three-round match — and the second half kept running out of match.
##
## Both halves are optional and reported honestly. Rooms come off a shuffled deck
## and a seat can genuinely go a whole match without meeting an event; a check
## that failed on that would be a check that fails on the dice.
func _check_card_ritual() -> int:
	var stage := get_tree().root.find_child("CardStage", true, false) as CardStage
	if stage == null:
		_say("  FAIL: the HUD has no card stage")
		return 1
	var button := stage.find_child("RollButton", true, false) as Button
	if button == null:
		_say("  FAIL: the card stage has no Roll button")
		return 1

	# Sampled from the signal, not from the loop. Whether the Roll button was up
	# "before the reveal finished" is a question about ONE instant — the one the
	# card was staged in — and a poll that notices a few frames later has missed it.
	_roll_offered_early = false
	_controller.card_drawn.connect(_on_card_for_roll.bind(button))

	var failures := 0
	var saw_backs := false
	var saw_roll := false
	# Bounded in SECONDS, not frames. Every pause in this game is a real timer —
	# the AI's think, CARD_BEAT, ROLL_BEAT — so a frame budget is a budget in
	# whatever units the machine happens to be rendering in, and it either expires
	# instantly or eats the whole match. This leaves the rest of it for the checks
	# that come after.
	var until := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < until:
		if _controller == null or not is_instance_valid(_controller):
			break
		if not saw_backs and _mine_to_pick():
			saw_backs = true
			failures += await _check_backs(stage)
			continue
		# Checked before playing on: _take_pawn_action throws the dice itself, and
		# the loop would otherwise beat this check to the thing it is here to watch.
		if not saw_roll and _controller.owes_roll_locally():
			saw_roll = true
			failures += await _check_roll(button)
			continue
		if saw_backs and saw_roll:
			break
		await get_tree().process_frame
		if _controller == null or not is_instance_valid(_controller):
			break
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
		elif _free_to_act() or _controller.owes_roll_locally() \
				or _controller.owes_curse_locally() or _mine_to_pick():
			_take_pawn_action()

	if not saw_backs:
		_say("note: no room dealt this seat a card; the backs were not exercised")
	if not saw_roll:
		_say("note: no event came round to this seat; the roll button was not exercised")
	return failures


func _mine_to_pick() -> bool:
	return _controller.pending_pick_count > 0 \
		and Session.is_local_slot(_controller.pending_pick_slot)


## Cards face down, and the seat they were dealt to may turn one over.
##
## The count is the deck's business and can legitimately be fewer than three near
## the end of one, so what is asserted is that the row MATCHES what the controller
## says — a row that quietly drew a different number of backs than were dealt
## would be offering a choice that does not exist.
func _check_backs(stage: CardStage) -> int:
	# From the root, not from the card stage. The backs hang off a layer of their
	# own now ([constant HudStage.PICK]) rather than off the stage that builds
	# them, precisely so that nothing — a turn banner above all — can cover the one
	# thing the whole match is stopped waiting for.
	var row := get_tree().root.find_child("Backs", true, false) as HBoxContainer
	if row == null:
		_say("  FAIL: cards were dealt and no backs reached the table")
		return 1
	var failures := 0
	var dealt := _controller.pending_pick_count
	if row.get_child_count() != dealt:
		_say("  FAIL: %d cards dealt and %d backs on the table" % [
			dealt, row.get_child_count()])
		failures += 1
	for child in row.get_children():
		if (child as Button).disabled:
			_say("  FAIL: %s was dealt to this seat and cannot be turned over" % child.name)
			failures += 1
			break

	# And the turn menu is NOT up underneath them. There is exactly one thing this
	# seat may do and it is not on that row — the server refuses everything else, so
	# a live End Turn button is an offer that cannot be taken.
	#
	# This is checked rather than trusted because it was broken by omission: the
	# HUD re-renders on a list of signals and [signal MatchController.cards_offered]
	# was not on it, so three backs went down in the middle of the screen and the
	# menu simply never heard about it.
	var menu := get_tree().root.find_child("PawnPanel", true, false) as Control
	if menu != null and menu.visible:
		_say("  FAIL: the turn menu is live under a pick the match is waiting on")
		failures += 1
	# Given a moment to finish being dealt — they arrive one after another.
	await get_tree().create_timer(0.6).timeout

	# Small, centred, and evenly spaced, which are three separate promises and each
	# is one a container will quietly break: a row that stretches its children, an
	# anchored rectangle that is only roughly in the middle, or a separation that
	# is not the same between every pair.
	var first := row.get_child(0) as Control
	if not first.size.is_equal_approx(CardView.BACK_SIZE):
		_say("  FAIL: a back's button is %.0fx%.0f; a back is %.0fx%.0f" % [
			first.size.x, first.size.y, CardView.BACK_SIZE.x, CardView.BACK_SIZE.y])
		failures += 1
	# The CARD inside the button, separately. A Control will not draw itself
	# smaller than its own minimum size, and a child that quietly refuses to shrink
	# is a card that is the right size to click and the wrong size to look at.
	var art := first.get_node_or_null(^"Back") as Control
	if art != null and not art.size.is_equal_approx(CardView.BACK_SIZE):
		_say("  FAIL: a back's art is %.0fx%.0f inside a %.0fx%.0f button" % [
			art.size.x, art.size.y, first.size.x, first.size.y])
		failures += 1
	var screen := get_viewport().get_visible_rect().size
	var middle := row.global_position.x + row.size.x * 0.5
	if absf(middle - screen.x * 0.5) > 2.0:
		_say("  FAIL: the backs are centred on %.0f, the screen on %.0f" % [
			middle, screen.x * 0.5])
		failures += 1
	for i in range(1, row.get_child_count()):
		var gap := (row.get_child(i) as Control).global_position.x \
			- (row.get_child(i - 1) as Control).global_position.x
		var first_gap := (row.get_child(1) as Control).global_position.x \
			- first.global_position.x
		if absf(gap - first_gap) > 1.0:
			_say("  FAIL: the backs are unevenly spaced (%.0f then %.0f)" % [first_gap, gap])
			failures += 1
			break
	if failures == 0:
		_say("backs: %d dealt face down at %.0fx%.0f, centred and evenly spaced" % [
			dealt, first.size.x, first.size.y])
	await _shoot("hud_backs.png")

	(row.get_child(0) as Button).pressed.emit()
	await get_tree().create_timer(0.4).timeout
	if _controller.pending_pick_count != 0:
		_say("  FAIL: a back was turned over and the offer is still on the table")
		failures += 1
	return failures


## The Roll button: not before the reveal, yes after it, and it resolves the card.
func _check_roll(button: Button) -> int:
	var failures := 0
	if _roll_offered_early:
		_say("  FAIL: the Roll button was up in the same frame the card was staged")
		failures += 1
	# Waited on the CLOCK, not on frames. The button is put up by a real timer, and
	# a frame count only matches one if the frame rate is what you assumed it was —
	# which in a windowed harness it is not, so counting frames made this check
	# pass or fail on how busy the machine was.
	await get_tree().create_timer(UiMotion.REVEAL + 0.3).timeout
	if not button.visible:
		_say("  FAIL: the card revealed and never offered its dice")
		return failures + 1
	_say("roll: the card revealed, then offered its dice")
	await _shoot("hud_roll.png")

	button.pressed.emit()
	# The dice land, stand there for ROLL_BEAT, and only then does the rung light.
	await get_tree().create_timer(MatchController.ROLL_BEAT + 0.6).timeout
	if _controller != null and is_instance_valid(_controller) \
			and _controller.last_card_outcome < 0 and _controller.owes_roll() >= 0:
		_say("  FAIL: the dice were thrown and the card never resolved")
		failures += 1
	elif failures == 0:
		_say("roll: pressing it threw the dice and lit the rung")
	return failures


## Was the Roll button already up the moment a card owing one was staged?
##
## [CardStage] is connected to [signal MatchController.card_drawn] before this is,
## so by the time this runs the card has been built and the button set — which is
## exactly the instant worth sampling.
func _on_card_for_roll(_slot_id: int, _symbol: StringName, card_id: StringName,
		button: Button) -> void:
	if card_id != &"" and _controller.owes_roll_locally() and button.visible:
		_roll_offered_early = true


## Waits for a roll and checks the dice reached the table.
##
## Every turn ends on one ([method MatchController.server_roll] for the score), so
## this never waits long. Checked by making it HAPPEN rather than by building a
## [DiceView] and trusting the wiring — the tray has no button anywhere near it,
## and everything between the server rolling and cubes on screen is signal
## plumbing.
func _check_dice() -> int:
	if _controller == null or not is_instance_valid(_controller):
		_say("note: the match was over before the dice could be checked")
		return 0
	var tray := get_tree().root.find_child("DiceView", true, false) as DiceView
	if tray == null:
		_say("  FAIL: the HUD has no dice tray")
		return 1

	_dice_seen = 0
	# Only rolls the LEFT tray owns. An event's dice are claimed by the card
	# stage and leave the screen with their card — sampling one of those is a
	# race against the card's own clock, and what it measures is the harness's
	# timing rather than the tray. The docked dice are --flow's to assert.
	var card_stage := get_tree().root.find_child("CardStage", true, false) as CardStage
	_controller.dice_rolled.connect(func(roll: TraitRoll) -> void:
		if roll != null and (card_stage == null or not card_stage.claims_roll(roll)):
			_dice_seen = roll.faces.size())
	# Longer than it used to be, and a miss is a NOTE now: a turn that drew a
	# card throws no score dice any more (see MatchController._card_turn), so a
	# stretch of discovery-heavy turns can honestly contain no trait roll at all.
	# A minute of that used to be impossible; now it is Tuesday.
	var until := Time.get_ticks_msec() + 150000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		if _dice_seen > 0:
			break
		if _controller == null or not is_instance_valid(_controller):
			_say("note: the match ended before anybody rolled; the tray was not exercised")
			return 0
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
		elif _free_to_act() or _controller.owes_roll_locally() \
				or _controller.owes_curse_locally() or _mine_to_pick():
			_take_pawn_action()
	if _dice_seen <= 0:
		_say("note: every turn in the window drew a card, so nothing rolled; the tray was not exercised")
		return 0

	# Photographed once the tumble has settled: a cube caught mid-throw proves the
	# tween is running and proves nothing about which face it landed on. On the
	# clock rather than on frames, for the reason in [method _check_roll_button].
	await get_tree().create_timer(DiceView.TUMBLE + 0.15).timeout
	if not tray.is_visible_in_tree() or tray.modulate.a <= 0.0:
		# The whole state, because "never came up" has three different causes —
		# the stage keeping the layer down, a withdrawal, and a fade — and the
		# line has to say which without another run.
		var stage := get_tree().root.find_child("HudStage", true, false) as HudStage
		_say("  FAIL: %d dice were rolled and the tray never came up (visible=%s in_tree=%s alpha=%.2f wants=%s dice_shown=%s centre=%s)" % [
			_dice_seen, tray.visible, tray.is_visible_in_tree(), tray.modulate.a,
			tray.wants_screen(),
			stage.is_shown(HudStage.DICE) if stage != null else "?",
			stage.centre() if stage != null else "?"])
		return 1
	_say("dice: %d thrown and on the table" % _dice_seen)
	await _shoot("hud_dice.png")
	return 0


## The last card any seat turned over, or empty. A [param card_id] of nothing
## means the deck it came from had nothing left, which is a real outcome and not
## a card — see [code]MatchController._clt_draw_card[/code].
func _on_card_seen(_slot_id: int, _symbol: StringName, card_id: StringName) -> void:
	if card_id != &"":
		_card_seen = card_id


## Walks whatever screen is currently up and photographs it.
##
## Every screen goes through the same two checks, because the two mistakes are the
## same everywhere: a label smaller than what is written in it, and a picture with
## nothing to say what it means. A screen that is not up is a failure rather than a
## skip — a check that quietly passes because it found nothing to check is worse
## than no check at all.
func _check_screen(root_name: String, file_name: String) -> int:
	var screen := get_tree().root.get_node_or_null(NodePath(root_name))
	if screen == null:
		_say("  FAIL: %s is not the screen that is up" % root_name)
		return 1
	# Two frames for the layout, then a third: a container that resized in the
	# first frame only tells its children about it in the second.
	for _frame in 3:
		await get_tree().process_frame
	var failures := _check_fits(screen)
	failures += _check_tooltips(screen)
	if failures == 0:
		_say("%s: nothing clipped, every icon says what it is" % root_name)
	await _shoot(file_name)
	return failures


## Builds a card for every card in every deck and checks it fits on a card.
##
## The catalogs are authored as data and nothing about the rules cares how long a
## rung's text is — so the only thing standing between a wordy event and a card
## with its ladder hanging off the bottom is this. Built for real, laid out for
## real, and measured; [method CardView.authoring_errors] catches the ones that are
## wrong on paper, and this catches the ones that are only wrong on screen.
func _check_every_card() -> int:
	var stage := ColorRect.new()
	stage.name = "CardProof"
	stage.color = Color(0.03, 0.03, 0.04)
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.theme = UiSkin.theme()
	get_tree().root.add_child(stage)

	var failures := 0
	# One of each kind is kept on screen for the picture; every other card is
	# measured and thrown away, or the whole deck would be stacked on one spot.
	var kept: Dictionary[StringName, bool] = {}
	var work: Array[Array] = []
	for def in EventCatalog.all():
		work.append([RoomSymbol.EVENT, def.id])
	for def in CurseCatalog.all():
		work.append([RoomSymbol.CURSE, def.id])
	for def in ItemCatalog.all():
		work.append([RoomSymbol.ITEM, def.id])

	for entry in work:
		var card := CardView.build(entry[0], entry[1])
		stage.add_child(card)
		# An event is shown twice — a test, and then the rung it came to. The
		# second is the taller of the two on every card that has a payoff, so it is
		# the one worth measuring.
		card.mark_outcome(0)
		for _frame in 2:
			await get_tree().process_frame
		var needed := card.get_combined_minimum_size()
		if needed.y > UiSkin.CARD_SIZE.y + FITS_SLACK \
				or needed.x > UiSkin.CARD_SIZE.x + FITS_SLACK:
			_say("  FAIL: %s card %s needs %.0fx%.0f; a card is %.0fx%.0f" % [
				entry[0], entry[1], needed.x, needed.y,
				UiSkin.CARD_SIZE.x, UiSkin.CARD_SIZE.y])
			failures += 1
		if kept.has(entry[0]):
			card.queue_free()
			continue
		# Laid out across the window at whatever scale three of them fit at, so the
		# picture is a comparison of the three kinds rather than a crop of one.
		var across := float(RoomSymbol.CARD_SYMBOLS.size())
		var shrink := minf(1.0, (get_viewport().get_visible_rect().size.x - 48.0)
			/ (across * UiSkin.CARD_SIZE.x + (across - 1.0) * 16.0))
		card.scale = Vector2(shrink, shrink)
		card.position = Vector2(
			24.0 + kept.size() * shrink * (UiSkin.CARD_SIZE.x + 16.0), 40.0)
		kept[entry[0]] = true
	for _frame in 3:
		await get_tree().process_frame
	await _shoot("hud_cards.png")
	stage.queue_free()
	if failures == 0:
		_say("cards: all %d print inside %.0fx%.0f" % [
			work.size(), UiSkin.CARD_SIZE.x, UiSkin.CARD_SIZE.y])
	return failures


## Every way a match can end, on the screen that says so.
##
## Built rather than played to, and that is not a shortcut. Reaching a real verdict
## means reaching a haunt and then finishing it, which is a whole match plus a
## doom's worth of rounds — and the thing worth checking here is not that the
## server reaches a verdict ([code]--haunt[/code] already asserts that) but that
## all three verdicts FIT and are legible when they arrive. So all three are put on
## screen in turn.
func _check_endings() -> int:
	var stage := ColorRect.new()
	stage.name = "EndingProof"
	stage.color = Color(0.03, 0.03, 0.04)
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.theme = UiSkin.theme()
	get_tree().root.add_child(stage)

	var screen := MatchResult.build()
	stage.add_child(screen)

	# A full table rather than the three seats this harness plays with: six rows is
	# the tallest the panel is ever asked to be, and a panel that fits three and not
	# six is a panel that fits until somebody fills a lobby.
	var standings: Array = []
	for i in NetConfig.MAX_PLAYERS:
		standings.append({
			"slot": i, "name": "Player %d" % (i + 1), "score": 7 * i,
			"side": String(HauntSide.HEROES), "dead": i % 2 == 1,
		})

	var failures := 0
	# Won, lost, and stopped without a verdict — the third being the one an
	# interface written for two outcomes gets wrong, because it is the one nobody
	# plays their way to on purpose.
	#
	# EVERY NIGHT, not just the default one. What sits under the headline is the
	# haunt's own two goal lines and whatever each of them counted, and those are
	# content — a second haunt is a second pair of sentences nothing had measured.
	var endings: Array[Array] = []
	for def in HauntCatalog.all():
		var haunt := _staged_haunt(def.id)
		var shot := def.id == HauntCatalog.DEFAULT_HAUNT
		endings.append([HauntSide.HEROES, haunt, "hud_won.png" if shot else ""])
		endings.append([HauntSide.DUNGEON, haunt, "hud_lost.png" if shot else ""])
	# And the one with no haunt behind it at all, which is nobody's night.
	endings.append([&"", null, ""])

	for ending in endings:
		var haunt: HauntState = ending[1]
		screen.show_result(standings, ending[0], haunt, 0,
			_staged_goal_context(haunt) if haunt != null else {})
		# Waited out rather than sampled on the next frame. The standings are DEALT,
		# one row after another, so a shot taken straight away is a picture of a
		# panel with a hole where the table should be — which is exactly what it
		# was, and looked like six rows that had failed to render.
		await get_tree().create_timer(MatchResult.ARRIVE
			+ float(standings.size()) * MatchResult.ROW_STAGGER + UiMotion.DWELL).timeout
		failures += _check_fits(screen) + _check_tooltips(screen)
		if String(ending[2]) != "":
			await _shoot(String(ending[2]))
	stage.queue_free()
	if failures == 0:
		_say("endings: %d nights won, lost and undecided all fit %d seats" % [
			HauntCatalog.size(), NetConfig.MAX_PLAYERS])
	return failures


## A night that never happened, staged for a widget to print: begun on round four,
## a full table on the heroes' side. The two screens that say what a haunt was both
## need one and neither can play its way to it.
func _staged_haunt(haunt_id: StringName) -> HauntState:
	var haunt := HauntState.new()
	for _i in NetConfig.MAX_PLAYERS:
		haunt.sides.append(HauntSide.HEROES)
	haunt.begin(haunt_id, 4, CurseCatalog.all_ids()[0], 0, 0)
	return haunt


## What [method MatchController.goal_context] would have been, built by hand: the
## haunt's own monsters on the board and a full table on its feet. Enough for
## [method HauntGoal.progress] to have something to count, which is the half of the
## goal line a screenshot of an empty roster would never measure.
func _staged_goal_context(haunt: HauntState) -> Dictionary:
	var foes := FoeRoster.create()
	haunt.populate(foes)
	return {
		"pawns": PawnRoster.create(_fake_slots(NetConfig.MAX_PLAYERS)), "foes": foes,
		"round": haunt.began_round, "doom_round": haunt.doom_round(),
		"sides": haunt.sides,
	}


## Both phase announcements and the dungeon's dice, built rather than played to.
##
## Reaching the haunt reveal for real means playing a whole match to the break, and
## reaching the curse roll's DREAD half means playing one where the roll comes up
## short — neither is something a check can ask for. What is worth checking is that
## all four of these fit and are legible when they arrive, so all four are put on
## screen in turn.
func _check_heralds() -> int:
	var stage := ColorRect.new()
	stage.name = "HeraldProof"
	stage.color = Color(0.03, 0.03, 0.04)
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.theme = UiSkin.theme()
	get_tree().root.add_child(stage)

	var herald := PhaseHerald.build()
	stage.add_child(herald)
	var failures := 0

	herald.open_exploration()
	# Waited past the WHOLE arrival, not just [constant PhaseHerald.IN]. The gate
	# goes up on the last callback of a chain whose parallel legs run on delays, so
	# a shot taken at the nominal in-time is a picture with no button on it — and,
	# worse, every check below it would then be measuring a hidden control, which
	# [method _check_fits] skips.
	await get_tree().create_timer(PhaseHerald.IN * 2.0 + 0.3).timeout
	failures += _check_fits(herald) + _check_tooltips(herald)
	await _shoot("hud_open.png")

	# And the night, on haunts built by hand — the reveal's words are the def's own
	# and they are the longest thing this widget is ever asked to print.
	#
	# EVERY ONE OF THEM, because that is a claim about content rather than about the
	# widget: the tome goes into a fixed-width autowrapped label, and one night's is
	# twice the length of another's. Checking the default alone checked the shortest
	# one that had ever been written.
	#
	# AND IN EVERY LANGUAGE, for the same reason one step further along. The tome is
	# catalog content that goes through tr() on its way to that label, so the string
	# which actually overflows is unlikely to be the one written in the source — a
	# translation runs longer than its English key more often than it runs shorter.
	# The locale is put back afterwards: everything below this reads it too.
	var spoken := Locale.current()
	for code in Locale.ALL:
		TranslationServer.set_locale(String(code))
		for def in HauntCatalog.all():
			herald.open_haunt(_staged_haunt(def.id), 0)
			await get_tree().create_timer(PhaseHerald.IN * 2.0 + 0.3).timeout
			failures += _check_fits(herald) + _check_tooltips(herald)
			if def.id == HauntCatalog.DEFAULT_HAUNT and code == spoken:
				await _shoot("hud_haunt.png")
	TranslationServer.set_locale(String(spoken))

	# Every line the gate can wear, not just the one it rolled. The button says a
	# different thing each time it comes up, so a check that measured whichever one
	# turned up would pass five times out of six on a line that does not fit.
	var gate := herald.find_child("ContinueButton", true, false) as Button
	if gate == null:
		_say("  FAIL: the herald has no gate to press")
		failures += 1
	else:
		for kind: StringName in PhaseHerald.READY_LINES:
			for line in PhaseHerald.READY_LINES[kind]:
				gate.text = String(line)
				await get_tree().process_frame
				failures += _check_fits(herald)
	herald.withdraw()

	# The dungeon's dice, in the two states that matter: what is being rolled for,
	# and what it cost. The relief half is the one nobody would otherwise see, since
	# the roll that BREAKS is the one every screenshot ends up being of.
	# No controller: this runs before there is a match, which is the whole reason
	# the panel takes its numbers rather than looking them up.
	var panel := CurseRoll.build(null)
	stage.add_child(panel)
	for shot: Array in [[false, "hud_curse_holds.png"], [true, "hud_curse_breaks.png"]]:
		var broke := bool(shot[0])
		# Six faces adding to the total the verdict is about, so the well in the
		# picture has the evidence in it. A panel photographed with an empty well is
		# a panel that looks broken, and the well is half of what it is FOR.
		var faces := PackedByteArray([0, 1, 0, 1, 0, 1] if broke else [2, 1, 2, 1, 2, 1])
		panel.show_owed(Session.local_slot_id(), 6)
		for _frame in 3:
			await get_tree().process_frame
		failures += _check_fits(panel) + _check_tooltips(panel)
		panel._on_thrown(faces, 6)
		await get_tree().create_timer(CurseRoll.TUMBLE + 0.2).timeout
		panel.show_verdict(Dice.total(faces), 6, broke)
		for _frame in 3:
			await get_tree().process_frame
		failures += _check_fits(panel) + _check_tooltips(panel)
		await _shoot(String(shot[1]))
		# Let the verdict's own effect finish before the next one is set up, or the
		# second picture catches the first one's glint still crossing the panel.
		await get_tree().create_timer(UiMotion.DWELL * 1.6).timeout
	stage.queue_free()
	if failures == 0:
		_say("phases: the dungeon opening, the night, and the curse roll both ways all fit")
	return failures


## The turn transition, in a real match rather than in a proof.
##
## Sampled FROM THE SIGNAL, not polled: the banner is up for
## [constant MatchController.TURN_BEAT] and a loop that looked a few frames later
## would find it already gone and report that it never came. The HUD connects to
## [signal MatchController.turn_changed] in its _enter_tree and this connects
## afterwards, so by the time this handler runs the HUD has already raised it.
func _check_turn_banner() -> int:
	var banner := get_tree().root.find_child("TurnBanner", true, false) as TurnBanner
	if banner == null:
		_say("  FAIL: the HUD has no turn banner")
		return 1
	if _controller == null or not is_instance_valid(_controller):
		_say("note: the match was over before a turn could be watched changing hands")
		return 0

	_banner_up = false
	_controller.turn_changed.connect(_on_turn_for_banner.bind(banner))
	var until := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < until and not _banner_up:
		await get_tree().process_frame
		if _controller == null or not is_instance_valid(_controller):
			break
		if _controller.is_choosing_locally():
			_controller.request_confirm_placement()
		elif _free_to_act() or _controller.owes_roll_locally() \
				or _controller.owes_curse_locally() or _mine_to_pick():
			_take_pawn_action()
	if is_instance_valid(_controller):
		_controller.turn_changed.disconnect(_on_turn_for_banner)
	if not _banner_up:
		_say("  FAIL: a turn changed hands and nothing announced it")
		return 1

	# Then one raised by hand, with the worst name anybody could type in it, so the
	# plaque is measured at full stretch rather than at whatever the harness's own
	# seat happens to be called.
	banner.announce(0, "ROUND 12 — 12 LEFT  ·  %s" % Catalog.display_name(Catalog.all_ids()[0]))
	# Measured and photographed at the middle of the HOLD, not on the next frame.
	# The band is still wiping and the plaque still fading up for the first third of
	# an announcement, so a shot taken straight away is a picture of an empty band —
	# which is exactly what it looked like, and looked like a broken plaque.
	await get_tree().create_timer(TurnBanner.IN + TurnBanner.HOLD * 0.5).timeout
	var failures := _check_fits(banner) + _check_tooltips(banner)
	failures += _check_nothing_stacked()
	await _shoot("hud_turn.png")
	banner.withdraw()
	if failures == 0:
		_say("banner: a turn changing hands is announced, and the plaque fits it")
	return failures


## Nothing is on screen underneath the turn transition.
##
## The check this whole layer model exists for. A screenshot cannot catch it —
## a card behind a half-open band looks like a card — and it came back twice by
## hand, because four overlays each setting their own visibility is four places
## that have to agree and none of them knows about the other three.
##
## Asked of [HudStage] rather than of the nodes, and then of the nodes as well:
## the first says the model believes it, the second says the screen agrees.
func _check_nothing_stacked() -> int:
	var stage := get_tree().root.find_child("HudStage", true, false) as HudStage
	if stage == null:
		_say("  FAIL: the HUD has no stage to arbitrate its overlays")
		return 1
	if stage.centre() != HudStage.BANNER:
		_say("  FAIL: a turn banner is up and the middle of the screen holds %s" % [
			stage.centre() if stage.centre() != &"" else "nothing"])
		return 1

	var failures := 0
	# The side panels, which a banner takes with it: they belonged to the turn it is
	# announcing the end of.
	for layer: StringName in [HudStage.DICE, HudStage.CARD]:
		if not stage.is_shown(layer):
			continue
		_say("  FAIL: %s is still on screen under the turn banner" % layer)
		failures += 1

	# And the structural half, asserted against the TABLE rather than against a
	# match: everything that can want the middle of the screen shares ONE stack, and
	# a stack holds one thing. Two of them being up at once is not a state that can
	# be arranged — which is the difference between this and the list of
	# who-covers-whom it replaced, where forgetting a line was a bug that only
	# showed up on a shuffled deck and a fast click.
	var centre := PackedStringArray()
	for layer: StringName in [HudStage.BANNER, HudStage.PICK, HudStage.CURSE,
			HudStage.HERALD, HudStage.SHEET, HudStage.RESULT]:
		if HudStage.stack_of(layer) != HudStage.STACK_CENTRE:
			_say("  FAIL: %s can want the middle and is not in the centre stack" % layer)
			failures += 1
		centre.append(String(layer))
	if failures == 0:
		_say("stacking: the banner has the middle, the table is off it, and %s share one slot" % \
			", ".join(centre))
	return failures


func _on_turn_for_banner(_slot_id: int, _round_number: int, banner: TurnBanner) -> void:
	_banner_up = banner.visible


## Every character on a sheet, before anybody has touched them. Catches a flavour
## paragraph long enough to push the tracks off the panel, and a track too long
## for the row of cells that draws it.
func _check_every_sheet() -> int:
	var stage := ColorRect.new()
	stage.name = "SheetProof"
	stage.color = Color(0.03, 0.03, 0.04)
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.theme = UiSkin.theme()
	get_tree().root.add_child(stage)

	var sheet := CharacterSheet.build(true)
	sheet.position = Vector2(40.0, 40.0)
	stage.add_child(sheet)

	var failures := 0
	for character_id in Catalog.all_ids():
		sheet.render(character_id)
		for _frame in 2:
			await get_tree().process_frame
		for trait_id in Traits.ALL:
			var track := Catalog.track_of(character_id, trait_id)
			if track.size() > Traits.MAX_TRACK:
				_say("  FAIL: %s's %s track is %d long; a sheet draws %d cells" % [
					character_id, trait_id, track.size(), Traits.MAX_TRACK])
				failures += 1
		failures += _check_fits(sheet)
	await _shoot("hud_characters.png")
	stage.queue_free()
	if failures == 0:
		_say("sheets: all %d characters fit theirs" % Catalog.size())
	return failures


## Nothing on screen is smaller than what is written in it.
##
## The one mistake a screenshot never catches, because a clipped label looks like
## a short label. Only measures controls whose text CANNOT reflow: a wrapping
## label is allowed to be narrow and a button set to trim to an ellipsis is
## trimming on purpose (and carries the whole name in its tooltip — see the
## satchel).
func _check_fits(root: Node) -> int:
	var failures := 0
	for node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree() or control.size == Vector2.ZERO:
			continue
		if not _must_fit(control):
			continue
		var needed := control.get_combined_minimum_size()
		if needed.x > control.size.x + FITS_SLACK or needed.y > control.size.y + FITS_SLACK:
			_say("  FAIL: %s is %.0fx%.0f and needs %.0fx%.0f — \"%s\"" % [
				control.name, control.size.x, control.size.y, needed.x, needed.y,
				_text_of(control).left(40)])
			failures += 1
	return failures


static func _must_fit(control: Control) -> bool:
	if control is Label:
		var label := control as Label
		# A label set to trim is trimming on purpose, exactly as a button set to trim
		# is — and for the same reason, which is that the text in it is somebody's
		# typing rather than the game's own words. A seat's name on a turn banner or
		# in the standings is the whole of the list.
		return label.autowrap_mode == TextServer.AUTOWRAP_OFF \
			and label.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING \
			and not label.text.is_empty()
	if control is Button:
		return (control as Button).text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING \
			and not (control as Button).text.is_empty()
	return false


static func _text_of(control: Control) -> String:
	if control is Label:
		return (control as Label).text
	if control is Button:
		return (control as Button).text
	return ""


## Every ICON on screen says what it means.
##
## An icon is faster than a word for somebody who already knows it and useless to
## everybody else, so a tooltip is not a nicety — it is the whole of how the first
## one is learned. Checked on anything showing one of [method UiSkin.icon_paths]
## and no text, and on any button whose label is an icon alone.
##
## [b]Frames are exempt, and that is the line.[/b] A frame is the shape a thing is
## drawn in; an icon IS a thing. Nobody needs to be told what a banner means, and
## demanding a tooltip on one leads to tooltips that say "a banner".
##
## [b]The tooltip does not have to be on the icon.[/b] Godot hands a hover to the
## first control under the pointer that is not
## [constant Control.MOUSE_FILTER_IGNORE], so an ignoring icon inside a chip that
## PASSes shows the CHIP's tooltip — which is the right place for it, because the
## chip is the whole thing a player is pointing at. So this walks up to whichever
## control will actually receive the pointer and asks THAT one. And if nothing up
## the chain can receive it, the icon is unhoverable by design (a card, which is
## all words anyway) and there is nothing to check.
func _check_tooltips(root: Node) -> int:
	var failures := 0
	for node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not control.is_visible_in_tree():
			continue
		var wordless := control is TextureRect and UiSkin.is_icon((control as TextureRect).texture)
		if control is Button:
			var button := control as Button
			wordless = UiSkin.is_icon(button.icon) and button.text.is_empty()
		if not wordless:
			continue
		var hovered := _hover_target(control)
		if hovered == null:
			continue
		if hovered.tooltip_text.strip_edges().is_empty():
			_say("  FAIL: %s is a picture with nothing to say what it means (hover lands on %s)" % [
				control.name, hovered.name])
			failures += 1
	return failures


## Which control a pointer over [param control] actually reaches, or null when the
## whole chain ignores the mouse.
static func _hover_target(control: Control) -> Control:
	var walk: Node = control
	while walk is Control:
		if (walk as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			return walk as Control
		walk = walk.get_parent()
	return null


func _report(what: String, errors: Array[String]) -> int:
	for error in errors:
		_say("  FAIL: %s: %s" % [what, error])
	return errors.size()


func _shoot(file_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for _frame in 2:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://" + file_name)
	_say("saved %s" % ProjectSettings.globalize_path("user://" + file_name))

#endregion


func _press_and_shoot(node_path: String, file_name: String) -> void:
	var button := get_tree().root.get_node_or_null(node_path) as Button
	if button == null:
		_say("  FAIL: no button at %s" % node_path)
		return
	button.pressed.emit()
	for _frame in 3:
		await RenderingServer.frame_post_draw
	if file_name.is_empty():
		return
	get_viewport().get_texture().get_image().save_png("user://" + file_name)
	_say("saved %s" % ProjectSettings.globalize_path("user://" + file_name))


func _click_room(room_id: int) -> void:
	var room := _controller.get_board().get_room(room_id)
	if room == null:
		_say("  FAIL: nothing to aim at for room %d" % room_id)
		return
	await _click_world(room.world_center())


## Clicks a point on the board the way a player does — a real mouse event pushed
## through the viewport, aimed with the real camera. So this covers the whole
## path: the ray against the floor plane, what the point lands on, and
## [BoardView]'s _unhandled_input. Calling the intent directly would test none of
## it, and would not notice a HUD container swallowing clicks.
##
## Split into aim and push because the aim WAITS — see [method _settle_camera] —
## and a caller that samples game state around a click needs to do it inside that
## wait rather than either side of it.
func _click_world(point: Vector3) -> void:
	await _push_click(await _aim_world(point))


## Where on screen a point on the board is, once the camera has stopped moving.
## Returns a negative position when there is no camera, which [method _push_click]
## treats as nothing to do.
func _aim_world(point: Vector3) -> Vector2:
	var camera := get_tree().root.get_node_or_null("Game/World/Board/Camera3D") as Camera3D
	if camera == null:
		_say("  FAIL: no camera to aim with")
		return Vector2(-1.0, -1.0)
	await _settle_camera(camera)
	return camera.unproject_position(point)


func _push_click(at: Vector2) -> void:
	if at.x < 0.0:
		return
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		get_viewport().push_input(event)
	await get_tree().process_frame


## Spins the wheel in, then straight back out, and reports whether the camera's
## zoom answered at all.
##
## Net zero on purpose. What is under test is that a notch reaches the view and
## survives the re-framing that a turn brings with it — not where the zoom ends up
## — and a harness that walked away leaving the board pulled right out would then
## be aiming its click at a room off the edge of the window.
func _wheel_board() -> int:
	const NOTCHES := 3
	# Enough frames for the ease to have visibly started. It converges rather than
	# arrives, so this looks for a change and never for an arrival.
	const SETTLING := 12
	var camera := get_tree().root.get_node_or_null("Game/World/Board/Camera3D") as Camera3D
	if camera == null:
		_say("  FAIL: no camera to zoom")
		return 1
	var at := get_viewport().get_visible_rect().size * 0.5
	# Sample a STILL camera. Opening the pick just re-framed onto every room being
	# offered, and the ease from that is still running: measured against a size on
	# its way UP, three notches inwards read as the camera getting bigger.
	await _settle_camera(camera)
	var before := camera.size

	var pulled := before
	for direction in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		for _notch in NOTCHES:
			# A wheel notch is a press AND a release, and the view has to swallow
			# both — a release left to fall through would reach the pick as a stray
			# click on whatever is under the pointer.
			for pressed in [true, false]:
				var event := InputEventMouseButton.new()
				event.button_index = direction
				event.pressed = pressed
				event.position = at
				get_viewport().push_input(event)
		for _frame in SETTLING:
			await get_tree().process_frame
		if direction == MOUSE_BUTTON_WHEEL_UP:
			pulled = camera.size

	# Judged only once the board has been handed back, never in the middle. A
	# failure that returned early left it three notches in, and the click further
	# down then aimed at a room that had gone off the edge of the window — one
	# broken thing reported as two.
	if pulled >= before:
		_say("  FAIL: %d notches of wheel and the camera framed %.2f, was %.2f"
			% [NOTCHES, pulled, before])
		return 1
	_say("wheeled in: the board went from %.1f m of view to %.1f, then back out"
		% [before, pulled])
	return 0


## Drags the board round with the right button held, the way a player looking
## behind a wall does, and reports whether the camera actually turned.
##
## Pushed as real events through the viewport for the same reason the click is:
## the thing under test is [BoardView]'s _unhandled_input deciding, at the
## RELEASE, whether that button press was an orbit or a cancel. Calling the setter
## would test neither half of that.
##
## Aimed at the middle of the window, which is where the board is and where no HUD
## button ever sits — a drag that starts on a button is a drag [BoardView] never
## sees, and would leave this quietly asserting nothing.
func _orbit_board() -> int:
	const STEPS := 8
	const ACROSS := 240.0
	var camera := get_tree().root.get_node_or_null("Game/World/Board/Camera3D") as Camera3D
	if camera == null:
		_say("  FAIL: no camera to orbit")
		return 1
	# Flattened onto the ground, because what is being measured is the YAW. The
	# angle between the two view vectors in 3D is a good deal smaller than the turn
	# — they share a pitch, so most of their length is the part that did not move.
	var before := _camera_heading(camera)
	var at := get_viewport().get_visible_rect().size * 0.5

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	press.position = at
	get_viewport().push_input(press)
	# In steps, and each carrying its own `relative`: a view that orbits by how far
	# the mouse MOVED gets nothing at all out of one enormous jump with no relative
	# on it, which is what a single event would be.
	for i in STEPS:
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(ACROSS / STEPS, 0.0)
		motion.position = at + Vector2(ACROSS * (i + 1) / STEPS, 0.0)
		get_viewport().push_input(motion)
		await get_tree().process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_RIGHT
	release.pressed = false
	release.position = at + Vector2(ACROSS, 0.0)
	get_viewport().push_input(release)
	await get_tree().process_frame

	var turned := rad_to_deg(before.angle_to(_camera_heading(camera)))
	if is_zero_approx(turned):
		_say("  FAIL: dragged %.0f px with the right button and the camera did not turn" % ACROSS)
		return 1
	_say("orbited the board %.0f degrees with the pick open" % absf(turned))
	return 0


## Drags the board aside with the left button held, then presses the one key that
## puts it back — the whole of the arrangement that lets a player look wherever
## they like without losing the turn.
##
## Three things are under test and each of them has broken this before in the
## right-button version of the same rule:
## [br]— a drag with the pick OPEN must move the board, not the piece. The left
##   button now picks a target as well as sliding the board, and a press that
##   decided which it was would have walked the piece to wherever the drag started.
## [br]— the slide must survive the re-framing a turn brings, exactly as the zoom
##   and the orbit do.
## [br]— the key must put it back, because nothing else does: the board no longer
##   follows the turn on its own once it has been taken hold of.
func _drag_board() -> int:
	const STEPS := 8
	const ACROSS := 200.0
	## How near the board has to come back to count as back. A tile is four metres
	## across, so this is comfortably inside the room it was framing.
	const HOME := 0.5
	var camera := get_tree().root.get_node_or_null("Game/World/Board/Camera3D") as Camera3D
	if camera == null:
		_say("  FAIL: no camera to slide")
		return 1
	await _settle_camera(camera)
	var before := _camera_ground(camera)
	var stood_in := _controller.get_pawns().room_of(Session.local_slot_id())
	var seat := _controller.current_slot_id
	var at := get_viewport().get_visible_rect().size * 0.5

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	get_viewport().push_input(press)
	# Each motion carries its own `relative`, like the orbit's: a slide measured in
	# how far the mouse MOVED gets nothing from one jump with no relative on it.
	for i in STEPS:
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(ACROSS / STEPS, ACROSS / STEPS)
		# The mask a real drag carries. The view reads it rather than the press,
		# because a release that lands on a HUD button never reaches it — so a
		# motion without it is a mouse holding nothing, and is ignored.
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = at + Vector2(ACROSS, ACROSS) * float(i + 1) / STEPS
		get_viewport().push_input(motion)
		await get_tree().process_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = at + Vector2(ACROSS, ACROSS)
	get_viewport().push_input(release)
	await get_tree().process_frame

	var failures := 0
	var slid := before.distance_to(_camera_ground(camera))
	if is_zero_approx(slid):
		_say("  FAIL: dragged %.0f px with the left button and the board did not move" % ACROSS)
		failures += 1
	var landed := _controller.get_pawns().room_of(Session.local_slot_id())
	if landed != stood_in:
		_say("  FAIL: the drag was taken for a click — the piece left room %d for room %d"
			% [stood_in, landed])
		failures += 1

	# And the one key back. Pushed as a real event for the same reason everything
	# else here is: what is under test is the view answering it.
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	get_viewport().push_input(key)
	await _settle_camera(camera)
	if _controller.current_slot_id != seat:
		# Settling waits, and the wait is long enough for the turn to pass. The
		# board is then home to somewhere else entirely, and measuring it would be
		# measuring the harness.
		_say("note: the turn passed while the board settled; no assertion made about it coming back")
		return failures
	var home := before.distance_to(_camera_ground(camera))
	if home > HOME:
		_say("  FAIL: asked for the board back and it settled %.1f m off where it was" % home)
		return failures + 1
	_say("slid the board %.1f m aside with the pick open, and one key brought it back" % slid)
	return failures


## Where the camera is standing, flattened onto the board's plane. Its height
## never changes, so the two axes that do are the whole of where it is looking.
static func _camera_ground(camera: Camera3D) -> Vector2:
	var at := camera.global_position
	return Vector2(at.x, at.z)


## Which way the camera is looking, flattened onto the board's plane.
static func _camera_heading(camera: Camera3D) -> Vector2:
	var back := camera.global_basis.z
	return Vector2(back.x, back.z)


## Waits for the camera to stop easing before anything is aimed with it.
##
## It re-frames whenever the board grows, a piece moves or a pick opens, and eases
## rather than snapping. Aiming mid-slide computes a screen position from a view
## that has already moved on — which makes this harness flaky, not the game wrong:
## a player looking at the board would simply have waited for it to settle.
## Settled means STILL, to within a millimetre, for several frames running.
##
## It used to mean "exactly equal to last frame", which an eased camera never is:
## [code]lerp[/code] converges but does not arrive, so the test almost never
## passed and every click was aimed through a camera that was still moving. A
## board tile is four metres across and the camera can be most of one out while
## the piece it is following finishes walking — which is how a click aimed at one
## room landed in the next.
##
## Bounded in seconds because everything it is waiting on is: a walk, an ease, and
## whatever the AI is doing while it happens.
func _settle_camera(camera: Camera3D) -> void:
	const STILL := 0.001
	const NEEDED := 4
	var last := camera.global_position
	var last_size := camera.size
	var still := 0
	var until := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var moved := camera.global_position.distance_to(last) > STILL \
			or absf(camera.size - last_size) > STILL
		last = camera.global_position
		last_size = camera.size
		still = 0 if moved else still + 1
		if still >= NEEDED:
			return
	_say("  note: the camera never settled; the click below may be aimed loosely")


## No sockets, no scenes: validates the authored items, then exercises the
## satchel rules and every effect against a real board.
func _run_dice() -> void:
	_tag = "DICE"
	var failures := 0

	for error in Catalog.validation_errors():
		_say("  FAIL characters: %s" % error)
		failures += 1
	_say("catalog: %d characters, %d traits, an 8-die ceiling" % [
		Catalog.size(), Traits.ALL.size()])

	failures += _check_die()
	failures += _check_tracks()
	failures += _check_budget_follows_speed()
	failures += _check_roll_bonus()

	_say("%s" % ("ALL DICE CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## The die itself: what its faces can be, that a roll of N averages N — which is
## the whole reason for the 0/0/1/1/2/2 face set — and that it is seeded.
func _check_die() -> int:
	var failures := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 99

	const ROLLS := 20000
	const DICE := 4
	var sum := 0
	var blanks := 0
	for _i in ROLLS:
		var faces := Dice.roll(rng, DICE)
		if faces.size() != DICE:
			_say("  FAIL: asked for %d dice, got %d" % [DICE, faces.size()])
			failures += 1
			break
		for face in faces:
			if not Dice.FACES.has(face):
				_say("  FAIL: rolled a %d, which is not a face of this die" % face)
				failures += 1
				break
		sum += Dice.total(faces)
		blanks += Dice.blanks(faces)

	# A roll of N dice must average N, or every tier ever authored against a trait
	# number means something other than what its author thought.
	var mean := float(sum) / float(ROLLS)
	if absf(mean - float(DICE)) > 0.1:
		_say("  FAIL: %d dice average %.3f, expected %d" % [DICE, mean, DICE])
		failures += 1
	# Two of six faces are blank, so a third of them should be.
	var blank_rate := float(blanks) / float(ROLLS * DICE)
	if absf(blank_rate - 1.0 / 3.0) > 0.02:
		_say("  FAIL: %.3f of dice came up blank, expected a third" % blank_rate)
		failures += 1

	# Clamped at both ends: a dead trait rolls nothing, and nothing rolls past the
	# ceiling however loaded the satchel.
	if Dice.roll(rng, -3).size() != 0:
		_say("  FAIL: a negative trait still rolled dice")
		failures += 1
	if Dice.roll(rng, 999).size() != Dice.MAX_DICE:
		_say("  FAIL: a roll went past the %d-die ceiling" % Dice.MAX_DICE)
		failures += 1

	# Seeded, and actually shuffled by the seed — the server's rolls are replayed
	# by nobody, but a match with the same seed and the same choices must be the
	# same match.
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	var c := RandomNumberGenerator.new()
	a.seed = 4242
	b.seed = 4242
	c.seed = 7
	var same_seed := true
	var diff_seed := false
	for _i in 50:
		var fa := Dice.roll(a, 5)
		if fa != Dice.roll(b, 5):
			same_seed = false
		if fa != Dice.roll(c, 5):
			diff_seed = true
	if not same_seed:
		_say("  FAIL: the same seed rolled different dice")
		failures += 1
	if not diff_seed:
		_say("  FAIL: two seeds rolled the identical dice")
		failures += 1

	_say("die: %d rolls of %d, mean %.3f, %.1f%% blank, seeded" % [
		ROLLS, DICE, mean, blank_rate * 100.0])
	return failures


## A trait is a track a clip slides along. Damage moves it down, healing moves it
## up, and both stop where they are supposed to.
func _check_tracks() -> int:
	var failures := 0
	var pawn := Pawn.create(0, &"warden")
	var track := pawn.track_of(Traits.MIGHT)
	var started := int(pawn.trait_index[Traits.MIGHT])

	# One point of damage is one step, and the value follows the track rather than
	# simply counting down — that is the whole reason it is a track.
	pawn.shift_trait(Traits.MIGHT, -1)
	if int(pawn.trait_index[Traits.MIGHT]) != started - 1:
		_say("  FAIL: a point of damage did not move the clip one step")
		failures += 1
	if pawn.trait_value(Traits.MIGHT) != track[started - 1]:
		_say("  FAIL: the clip is at index %d but reads %d" % [
			started - 1, pawn.trait_value(Traits.MIGHT)])
		failures += 1
	pawn.shift_trait(Traits.MIGHT, 1)

	# Damage stops one step above the skull while the match is not lethal, however
	# much of it arrives — nobody may die before there is anything to die of.
	pawn.shift_trait(Traits.MIGHT, -99)
	if int(pawn.trait_index[Traits.MIGHT]) != Traits.MIN_LIVING_INDEX:
		_say("  FAIL: damage stopped at index %d, not %d" % [
			pawn.trait_index[Traits.MIGHT], Traits.MIN_LIVING_INDEX])
		failures += 1
	if pawn.is_dead():
		_say("  FAIL: a piece died while the match is not lethal")
		failures += 1
	if pawn.can_shift(Traits.MIGHT, -1):
		_say("  FAIL: a clip against the stop still claims it can be damaged")
		failures += 1

	# ...and all the way to the skull once it is.
	if pawn.shift_trait(Traits.MIGHT, -1, true) != -1:
		_say("  FAIL: a lethal hit did not reach the skull")
		failures += 1
	if not pawn.is_dead():
		_say("  FAIL: a piece on index 0 is not dead")
		failures += 1
	if pawn.trait_value(Traits.MIGHT) != Traits.DEAD_VALUE:
		_say("  FAIL: the skull is worth %d, not %d" % [
			pawn.trait_value(Traits.MIGHT), Traits.DEAD_VALUE])
		failures += 1
	if pawn.can_act():
		_say("  FAIL: a dead piece can still act")
		failures += 1

	# Healing stops at the top of the track, so no satchel makes anybody into
	# everybody, and a shift that cannot move reports that it moved nothing.
	var healed := Pawn.create(1, &"seer")
	healed.shift_trait(Traits.NERVE, 99)
	if int(healed.trait_index[Traits.NERVE]) != Traits.top_index(healed.track_of(Traits.NERVE)):
		_say("  FAIL: healing went past the top of the track")
		failures += 1
	if healed.shift_trait(Traits.NERVE, 1) != 0 or healed.can_shift(Traits.NERVE, 1):
		_say("  FAIL: a clip at the top of its track still heals")
		failures += 1
	if healed.shift_trait(&"charisma", -1) != 0:
		_say("  FAIL: an unknown trait was damaged")
		failures += 1

	# The fingerprint is the counterpart of the board's and the satchels': it has
	# to notice a wound, or a divergence in traits would replicate silently.
	var one := PawnRoster.create(_fake_slots(3))
	var two := PawnRoster.create(_fake_slots(3))
	if one.fingerprint() != two.fingerprint():
		_say("  FAIL: two identical rosters fingerprint differently")
		failures += 1
	one.shift_trait(0, Traits.NERVE, -1)
	if one.fingerprint() == two.fingerprint():
		_say("  FAIL: the fingerprint did not notice a wound")
		failures += 1

	_say("tracks: damage clamps at %d, heals cap at the top, wounds fingerprint" % [
		Traits.MIN_LIVING_INDEX])
	return failures


## Speed is the turn budget, so damaging it has to cost actions. This is the one
## consequence a player feels without anything else in the game existing yet.
func _check_budget_follows_speed() -> int:
	var failures := 0
	var roster := PawnRoster.create(_fake_slots(3))
	var pawn := roster.get_pawn(0)
	var full := pawn.action_budget()

	roster.begin_turn(0)
	if roster.actions_left(0) != full:
		_say("  FAIL: a fresh turn is %d actions, speed is %d" % [roster.actions_left(0), full])
		failures += 1

	roster.shift_trait(0, Traits.SPEED, -1)
	var hurt := pawn.action_budget()
	if hurt >= full:
		_say("  FAIL: losing Speed did not cost the piece anything (%d -> %d)" % [full, hurt])
		failures += 1
	roster.begin_turn(0)
	if roster.actions_left(0) != hurt:
		_say("  FAIL: a hurt piece got %d actions, its Speed is %d" % [
			roster.actions_left(0), hurt])
		failures += 1

	# The budget still comes off the SEAT, so a drop-out inherits the wound too —
	# there is no path by which a takeover heals anybody.
	if roster.speed_of(0) != hurt:
		_say("  FAIL: the roster reports %d speed, the piece has %d" % [roster.speed_of(0), hurt])
		failures += 1

	_say("budget: Speed %d -> %d costs an action a turn" % [full, hurt])
	return failures


## A modifier is worth an extra DIE on the task it names, and on no other task —
## which is the whole reason traits and rolls are separate vocabularies.
func _check_roll_bonus() -> int:
	var failures := 0
	var slots := _fake_slots(3)
	var roster := PawnRoster.create(slots)
	var items := Inventory.create(slots)
	var pawn := roster.get_pawn(0)

	var base := pawn.trait_value(Traits.WITS)
	if items.roll_bonus(0, &"lock") != 0:
		_say("  FAIL: an empty satchel already helps with a lock")
		failures += 1

	# Bent Lockpicks are +2 lock and nothing else.
	items.add(0, &"lockpicks")
	if items.roll_bonus(0, &"lock") != 2:
		_say("  FAIL: lockpicks are worth %d dice on a lock, expected 2" % items.roll_bonus(0, &"lock"))
		failures += 1
	if items.roll_bonus(0, &"combat") != 0:
		_say("  FAIL: lockpicks help with combat, which is not their job")
		failures += 1

	# Two items naming the same roll stack, because roll_bonus sums the satchel.
	items.add(0, &"lantern")
	if items.roll_bonus(0, &"lore") != 1:
		_say("  FAIL: the lantern's lore bonus is %d, expected 1" % items.roll_bonus(0, &"lore"))
		failures += 1

	# ...and the dice a roll actually gets are the trait plus that, clamped.
	var wits_lock := Dice.dice_for(pawn.trait_value(Traits.WITS) + items.roll_bonus(0, &"lock"))
	if wits_lock != mini(base + 2, Dice.MAX_DICE):
		_say("  FAIL: Wits %d + 2 lock came to %d dice" % [base, wits_lock])
		failures += 1

	# Every authored modifier must name a roll that exists, or the bonus is a
	# number nobody will ever ask for.
	for def in ItemCatalog.all():
		for roll: StringName in def.modifiers:
			if not ItemCatalog.ROLLS.has(roll):
				_say("  FAIL: %s modifies %s, which is not a roll" % [def.id, roll])
				failures += 1
			if Traits.is_known(roll):
				# A tag that is BOTH a trait and a task would make "+2 might" mean
				# two different things depending on who read it.
				_say("  FAIL: %s modifies %s, which is a trait, not a task" % [def.id, roll])
				failures += 1

	_say("bonuses: Wits %d, +2 lock -> %d dice, %d roll tags all distinct from traits" % [
		base, wits_lock, ItemCatalog.ROLLS.size()])
	return failures


## No sockets, no scenes: validates the authored symbols, event cards and curses,
## then exercises the ladder, the deck, the dread clock and the brake.
func _run_events() -> void:
	_tag = "EVENTS"
	var failures := 0

	for error in RoomCatalog.validation_errors():
		_say("  FAIL rooms: %s" % error)
		failures += 1
	for error in EventCatalog.validation_errors():
		_say("  FAIL events: %s" % error)
		failures += 1
	for error in CurseCatalog.validation_errors():
		_say("  FAIL curses: %s" % error)
		failures += 1

	var spread: PackedStringArray = []
	for symbol in RoomSymbol.ALL:
		spread.append("%d %s" % [RoomCatalog.rooms_with(symbol).size(), symbol])
	spread.append("%d quiet" % RoomCatalog.rooms_with(RoomSymbol.NONE).size())
	_say("catalog: %d event cards, %d curses, rooms: %s" % [
		EventCatalog.size(), CurseCatalog.size(), ", ".join(spread)])

	failures += _check_card_decks()
	failures += _check_event_ladders()
	failures += _check_curse_clock()
	failures += _check_draw_halts()

	_say("%s" % ("ALL EVENT CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


#region --haunt
# The second half of a match, with no sockets and no scenes: the catalogs, the
# reveal, the monsters, an opposed fight, the stun rule, the doom and — the one
# that matters most now that the round cap is gone — that exploration always ends.

func _run_haunt() -> void:
	_tag = "HAUNT"
	var failures := 0

	failures += _report("foes", FoeCatalog.validation_errors())
	failures += _report("haunts", HauntCatalog.validation_errors())
	_say("catalog: %d haunts, %d foes, %d goal kinds, %d curses reveal" % [
		HauntCatalog.size(), FoeCatalog.size(), HauntGoal.GOALS.size(),
		HauntCatalog.REVEAL.size()])

	failures += _check_reveal()
	failures += _check_foe_rigs()
	failures += _check_damage_split()
	failures += _check_fight()
	failures += _check_stun_rule()
	failures += _check_slaughter()
	failures += _check_verdict_order()
	failures += _check_haunt_state()
	failures += _check_exploration_ends()

	_say("%s" % ("ALL HAUNT CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Every curse names a night, every night can be reached, and the forced break has
## somewhere to fall. This is pure content, and it is the whole of what the reveal
## is — so if it is right, no peer can derive a different haunt from another.
func _check_reveal() -> int:
	var failures := 0
	for curse_id in CurseCatalog.all_ids():
		var haunt_id := HauntCatalog.reveal(curse_id)
		if not HauntCatalog.has(haunt_id):
			_say("  FAIL: %s reveals %s, which is not a haunt" % [curse_id, haunt_id])
			failures += 1

	# The break with no curse behind it. Rare, reachable, and it must still be a
	# match rather than an error — see CurseTrack.force_break.
	if not HauntCatalog.has(HauntCatalog.reveal(&"")):
		_say("  FAIL: a break with no curse reveals nothing")
		failures += 1
	if not HauntCatalog.has(HauntCatalog.reveal(&"a_curse_that_does_not_exist")):
		_say("  FAIL: an unknown curse reveals nothing")
		failures += 1

	# And every haunt has to be able to put its monsters somewhere. WHERE_BREAKING
	# with no breaking room falls back to the entrance, which every board has.
	for def in HauntCatalog.all():
		var state := HauntState.create(_fake_slots(3))
		state.begin(def.id, 1, &"", -1, -1)
		var foes := FoeRoster.create()
		state.populate(foes)
		var wanted := 0
		for spawn in def.spawns:
			wanted += HauntDef.spawn_count_of(spawn)
		if foes.size() != wanted:
			_say("  FAIL: %s spawns %d of %d monsters" % [def.id, foes.size(), wanted])
			failures += 1
		for foe in foes.foes:
			if foe.room_id < 0:
				_say("  FAIL: %s put %s nowhere" % [def.id, foe.def_id])
				failures += 1

	_say("reveal: %d curses -> %d nights, and a forced break still names one" % [
		CurseCatalog.size(), HauntCatalog.size()])
	return failures


## Every monster's model brings a rig the clips can actually drive.
##
## [b]"This pack needs no correction" is a claim about a skeleton[/b], written at
## the top of every wrapper under [code]scenes/foes/[/code], and
## [method PawnAnimation.missing_bones] is the only thing that can falsify it. A
## rig one bone short is not an error anywhere: [method PawnAnimation.attach]
## pushes a warning and hands back null, and the result is a monster that stands
## perfectly still while everything around it walks — which reads as a design
## decision rather than as a broken import.
##
## [code]--pawns[/code] catches this too, and catches more of it: a clip that
## resolves is not a clip that looks like walking, and only a picture can tell
## those apart. But [code]--pawns[/code] needs a window, and a wrapper pointed at
## a rig nobody checked is exactly the kind of thing that gets added in a headless
## afternoon. Bones need no renderer, so the bones are asserted here.
func _check_foe_rigs() -> int:
	var failures := 0
	var rigged := 0
	for foe_id in FoeCatalog.all_ids():
		var def := FoeCatalog.get_def(foe_id)
		if def.art.is_empty():
			continue
		if not ResourceLoader.exists(def.art):
			_say("  FAIL %s: no scene at %s" % [def.id, def.art])
			failures += 1
			continue
		var scene := load(def.art) as PackedScene
		var art: Node = null
		if scene != null:
			art = scene.instantiate()
		if art == null:
			_say("  FAIL %s: %s is not a scene that instantiates" % [def.id, def.art])
			failures += 1
			continue
		var skeleton := PawnAnimation.find_skeleton(art)
		if skeleton == null:
			_say("  FAIL %s: %s brought no rig; it can never walk" % [def.id, def.art])
			failures += 1
		else:
			var missing := PawnAnimation.missing_bones(skeleton)
			if missing.is_empty():
				rigged += 1
			else:
				_say("  FAIL %s: the rig under %s is missing %s" % [def.id, def.art, missing])
				failures += 1
		art.free()
	_say("rigs: %d of %d monsters carry a %d-bone rig the clips can drive" % [
		rigged, FoeCatalog.size(), PawnAnimation.REQUIRED.size()])
	return failures


## A hit lands on whatever the piece can best afford, and it spreads.
##
## The single most load-bearing property is that it is DETERMINISTIC: it runs
## inside a _clt_* handler on every peer with nothing sent, so two peers computing
## a different split would kill different pieces.
func _check_damage_split() -> int:
	var failures := 0
	var even: Dictionary[StringName, int] = {
		Traits.MIGHT: 4, Traits.SPEED: 4, Traits.WITS: 4, Traits.NERVE: 4}

	var one := Traits.split_damage(even, 3, true)
	if one != Traits.split_damage(even, 3, true):
		_say("  FAIL: the same hit split two different ways")
		failures += 1

	var total := 0
	for trait_id: StringName in one:
		total += one[trait_id]
		if not Traits.is_physical(trait_id):
			_say("  FAIL: physical damage landed on %s" % trait_id)
			failures += 1
	if total != 3:
		_say("  FAIL: 3 damage was shared out as %d" % total)
		failures += 1

	# It has to SPREAD. Three points into one trait is how a piece dies to a single
	# blow while the rest of its sheet is untouched.
	if one.size() < 2:
		_say("  FAIL: 3 damage all landed on one trait of an even sheet: %s" % [one])
		failures += 1

	# And it has to go where there is most to give. A lopsided sheet takes its first
	# point off the tall trait, never the one that is nearly out.
	var lopsided: Dictionary[StringName, int] = {
		Traits.MIGHT: 5, Traits.SPEED: 1, Traits.WITS: 3, Traits.NERVE: 3}
	if int(Traits.split_damage(lopsided, 1, true).get(Traits.MIGHT, 0)) != 1:
		_say("  FAIL: one point of damage did not land on the tallest trait")
		failures += 1

	# Mental damage exists and stays out of the body, even though nothing throws it
	# yet — the day something does, this is the line that was already true.
	var mental := Traits.split_damage(even, 2, false)
	for trait_id: StringName in mental:
		if Traits.is_physical(trait_id):
			_say("  FAIL: mental damage landed on %s" % trait_id)
			failures += 1

	if not Traits.split_damage(even, 0, true).is_empty():
		_say("  FAIL: a hit of nothing still took something")
		failures += 1

	_say("damage: 3 physical spreads as %s, and the same way twice" % [one])
	return failures


## The opposed roll: higher total hurts lower by the difference, tie hurts nobody,
## and it does not care who swung. Checked against the arithmetic rather than
## against the controller, because the controller needs a scene and this does not.
func _check_fight() -> int:
	var failures := 0
	var cases: Array[Array] = [
		# hero, foe, expected damage, expected on_foe
		[PackedByteArray([2, 2, 2]), PackedByteArray([0, 0, 0]), 6, true],
		[PackedByteArray([0, 0]), PackedByteArray([1, 1, 2]), 4, false],
		[PackedByteArray([1, 1]), PackedByteArray([2, 0]), 0, false],
	]
	for case in cases:
		var hero: PackedByteArray = case[0]
		var foe: PackedByteArray = case[1]
		var damage := absi(Dice.total(hero) - Dice.total(foe))
		var on_foe := Dice.total(hero) > Dice.total(foe)
		if damage != int(case[2]):
			_say("  FAIL: %s against %s came to %d, not %d" % [
				Dice.describe(hero), Dice.describe(foe), damage, int(case[2])])
			failures += 1
		if damage > 0 and on_foe != bool(case[3]):
			_say("  FAIL: %s against %s hurt the wrong side" % [
				Dice.describe(hero), Dice.describe(foe)])
			failures += 1

	# A foe throws its Might and nothing else — it carries nothing and is cursed by
	# nothing, which is exactly the difference between its half and a seat's.
	for foe_id in FoeCatalog.all_ids():
		var def := FoeCatalog.get_def(foe_id)
		if def.combat_dice() != Dice.dice_for(def.trait_value(Traits.MIGHT)):
			_say("  FAIL: %s throws %d dice for a Might of %d" % [
				foe_id, def.combat_dice(), def.trait_value(Traits.MIGHT)])
			failures += 1

	_say("fight: higher total hurts lower by the difference, a tie hurts nobody")
	return failures


## Down is not dead unless the haunt said so, and a stun costs exactly one turn.
func _check_stun_rule() -> int:
	var failures := 0
	var foes := FoeRoster.create()
	var mortal := foes.spawn(&"bell_warden", 3, true)
	var hardy := foes.spawn(&"bell_warden", 3, false)
	if mortal == null or hardy == null:
		_say("  FAIL: could not spawn the bell_warden")
		return failures + 1

	if foes.hurt(mortal.foe_id, mortal.stamina() - 1) != Foe.HIT:
		_say("  FAIL: a hit short of stamina put a monster down")
		failures += 1
	if foes.hurt(mortal.foe_id, 1) != Foe.SLAIN:
		_say("  FAIL: a mortal monster taken to stamina was not destroyed")
		failures += 1
	# Two on the board and one down. "Every one of them" has to mean every one.
	if foes.all_slain(&"bell_warden"):
		_say("  FAIL: one of two down read as all of them")
		failures += 1

	if foes.hurt(hardy.foe_id, hardy.stamina() + 3) != Foe.STUNNED:
		_say("  FAIL: an unslayable monster taken past stamina was not stunned")
		failures += 1
	if hardy.slain:
		_say("  FAIL: a monster the haunt did not mark mortal was destroyed anyway")
		failures += 1
	if hardy.wounds != 0:
		_say("  FAIL: a stun left %d wounds on the sheet" % hardy.wounds)
		failures += 1
	if not foes.in_room(3).has(hardy):
		_say("  FAIL: a stunned monster left the room; it is flipped over, not gone")
		failures += 1

	# The stun costs one turn and exactly one.
	foes.begin_dungeon_turn()
	if hardy.can_act() or hardy.stunned:
		_say("  FAIL: a stunned monster acted, or stayed flipped for a second turn")
		failures += 1
	foes.begin_dungeon_turn()
	if not hardy.can_act() or hardy.actions_left != hardy.action_budget():
		_say("  FAIL: a monster did not get back up with a full budget")
		failures += 1
	if mortal.can_act():
		_say("  FAIL: a destroyed monster got a turn")
		failures += 1

	# And the goal is met only when every one of them is down.
	var context := {"foes": foes}
	var goal := {"kind": HauntGoal.SLAY, "foe": &"bell_warden"}
	if HauntGoal.is_met(goal, context):
		_say("  FAIL: slay was met with one of two still standing")
		failures += 1
	foes.hurt(hardy.foe_id, 99)
	if HauntGoal.is_met(goal, context):
		# hardy is not mortal, so 99 damage stuns it again and it is still standing.
		_say("  FAIL: an unslayable monster counted as slain")
		failures += 1

	# A goal aimed at nothing must never read as already met.
	if HauntGoal.is_met({"kind": HauntGoal.SLAY, "foe": &"nothing"}, context):
		_say("  FAIL: slaying something that was never spawned counted as done")
		failures += 1

	# The fingerprint is the counterpart of the roster's and the board's.
	var twin := FoeRoster.create()
	twin.spawn(&"bell_warden", 3, true)
	twin.spawn(&"bell_warden", 3, false)
	if twin.fingerprint() == foes.fingerprint():
		_say("  FAIL: the fingerprint did not notice a wounded monster")
		failures += 1

	_say("stun: down is not dead, a stun costs one turn, %d/%d slain" % [
		foes.slain_count(&"bell_warden"), foes.count(&"bell_warden")])
	return failures


## The dungeon's own verb: every hero down, and not one short.
##
## The counterpart of the slay checks above, and it needs the same two edges. A
## side with one piece still standing has not won, and a side with nobody to kill
## has not won either — an empty roster reading as met would hand the dungeon the
## match in the same breath the haunt began.
func _check_slaughter() -> int:
	var failures := 0
	var roster := PawnRoster.create(_fake_slots(3))
	var goal := {"kind": HauntGoal.SLAUGHTER}
	var context := {"pawns": roster}

	if HauntGoal.is_met(goal, context):
		_say("  FAIL: slaughter was met with three pieces on their feet")
		failures += 1
	if HauntGoal.describe(goal) == "—":
		_say("  FAIL: slaughter cannot say what it wants")
		failures += 1

	# Deadly, because that is the only thing that puts a clip on the skull — the
	# same flag the haunt turns on when it begins. Might, so a piece is dead rather
	# than merely slow.
	for slot_id: int in [0, 1]:
		roster.shift_trait(slot_id, Traits.MIGHT, -99, true)
		if not roster.is_dead(slot_id):
			_say("  FAIL: seat %d survived its own trait going to the skull" % slot_id)
			failures += 1
	if HauntGoal.is_met(goal, context):
		_say("  FAIL: slaughter was met with one piece still standing")
		failures += 1
	# The expectation is BUILT from the same key rather than written out in English.
	# What is under test is the two numbers, not the language the banner says them
	# in — a run under any other locale would otherwise fail on a correct count.
	var counted := HauntGoal.progress(goal, context)
	var expected := String(TranslationServer.translate(&"%d of %d down")) % [2, 3]
	if counted != expected:
		_say("  FAIL: slaughter counts '%s' with two of three down" % counted)
		failures += 1

	roster.shift_trait(2, Traits.MIGHT, -99, true)
	if not HauntGoal.is_met(goal, context):
		_say("  FAIL: slaughter was not met with the whole table down")
		failures += 1

	# A goal aimed at nobody must never read as already met — the same refusal
	# all_slain() makes about a foe that was never spawned.
	if HauntGoal.is_met(goal, {"pawns": PawnRoster.create(_fake_slots(0))}):
		_say("  FAIL: a table with nobody in it counted as slaughtered")
		failures += 1
	if HauntGoal.is_met(goal, {}):
		_say("  FAIL: slaughter was met with no roster to read")
		failures += 1

	_say("slaughter: %s, and an empty table is not a finished one" % [
		HauntGoal.progress(goal, context)])
	return failures


## WHO IS ASKED FIRST, driven through the whole matrix.
##
## [method HauntGoal.winner] is the only thing in this layer whose behaviour is a
## four-way matrix — heroes standing or not, against whichever kind each side
## holds — and every other check here exercises its pieces in isolation:
## [method _check_slaughter] asks [method HauntGoal.is_met] on a bare roster,
## [method _check_haunt_state] does the outlast arithmetic on a bare dictionary.
## Neither ever asks the question those two answers get ORDERED by, and the
## ordering is where both of the bends live.
##
## Driven on the goal pairs the two authored nights actually hold, so this is a
## check on the content as well as on the rule: the day a haunt is written whose
## sides hold a pair nobody thought about, the pair itself is what turns up here.
func _check_verdict_order() -> int:
	var failures := 0
	var slay := {"kind": HauntGoal.SLAY, "foe": &"bell_warden"}
	var outlast := {"kind": HauntGoal.OUTLAST}
	var slaughter := {"kind": HauntGoal.SLAUGHTER}

	# Every case: a table, whether it is still on its feet, the two goals, the
	# round against a doom of 10, and who that has to come out as.
	for case: Array in [
		# THE HUNGRY DARK — the living hold the clock and the dungeon holds the kill.
		["a table inside its doom", 3, true, outlast, slaughter, 4, &""],
		["a table that outlasted the night", 3, true, outlast, slaughter, 11, HauntSide.HEROES],
		# The first bend. A dead table is not asked whether it outlasted, so the
		# doom running out past its bodies is still the dungeon's night.
		["a dead table on a doom that ran out", 3, false, outlast, slaughter, 11, HauntSide.DUNGEON],
		["a dead table inside its doom", 3, false, outlast, slaughter, 4, HauntSide.DUNGEON],
		# The second bend, and the one nothing else in this file can see. Nobody at
		# the table at all: SLAUGHTER refuses it, so the annihilation shortcut has to
		# stand down and leave it a match rather than hand the night over.
		["a table with nobody in it", 0, false, outlast, slaughter, 4, &""],

		# WHAT THE BELL WOKE — the pair pointed the other way.
		["a night still being fought", 3, true, slay, outlast, 4, &""],
		["a doom that ran out with the warden up", 3, true, slay, outlast, 11, HauntSide.DUNGEON],
		# The ordering itself: the last monster down and the last hero down in the
		# same exchange is a win, because somebody got there and it cost everything.
		["the last blow, paid for with everybody", 3, false, slay, outlast, 4, HauntSide.HEROES],
		# And the shortcut, which for this dungeon is the only thing that answers.
		["a wiped table with the warden still up", 3, false, slay, outlast, 4, HauntSide.DUNGEON],
	]:
		var who := String(case[0])
		var seats := int(case[1])
		var standing := bool(case[2])
		var wanted := StringName(case[6])
		var pawns := PawnRoster.create(_fake_slots(seats))
		if not standing:
			for slot_id in seats:
				pawns.shift_trait(slot_id, Traits.MIGHT, -99, true)
		var foes := FoeRoster.create()
		var warden := foes.spawn(&"bell_warden", 3, true)
		# The warden goes down only for the case that is ABOUT it going down — the
		# one where the last blow lands as the table falls.
		if wanted == HauntSide.HEROES and StringName(case[3].get("kind")) == HauntGoal.SLAY:
			foes.hurt(warden.foe_id, 99)
		var context := {
			"pawns": pawns, "foes": foes, "round": int(case[5]), "doom_round": 10,
			"sides": HauntState.create(_fake_slots(seats)).sides,
		}
		var got := HauntGoal.winner(case[3], case[4], context)
		if got != wanted:
			_say("  FAIL: %s came out %s, expected %s" % [
				who, "still a match" if got == &"" else got,
				"still a match" if wanted == &"" else wanted])
			failures += 1

	# And no authored night can produce a verdict on the round it begins in — a
	# haunt that is already over when the herald goes up is a second half nobody
	# gets to play.
	for def in HauntCatalog.all():
		var haunt := _staged_haunt(def.id)
		var context := _staged_goal_context(haunt)
		var got := HauntGoal.winner(haunt.goal_of(HauntSide.HEROES),
			haunt.goal_of(HauntSide.DUNGEON), context)
		if got != &"":
			_say("  FAIL: %s was already won by %s the round it began" % [def.id, got])
			failures += 1

	_say("verdict: the living are asked first, a dead table cannot outlast, and an empty one is not slaughtered")
	return failures


## The haunt begins once, everybody starts on the same side, and the doom is a
## real number counted from the round it arrived in.
func _check_haunt_state() -> int:
	var failures := 0
	var state := HauntState.create(_fake_slots(4))
	if state.running() or state.begun() or state.over():
		_say("  FAIL: a fresh match is already haunted")
		failures += 1
	for slot_id in 4:
		if state.side_of(slot_id) != HauntSide.HEROES:
			_say("  FAIL: seat %d did not start on the heroes' side" % slot_id)
			failures += 1
	if state.seats_on(HauntSide.HEROES).size() != 4:
		_say("  FAIL: %d of 4 seats are heroes" % state.seats_on(HauntSide.HEROES).size())
		failures += 1
	if not state.seats_on(HauntSide.DUNGEON).is_empty():
		_say("  FAIL: somebody is already on the dungeon's side")
		failures += 1

	if not state.begin(HauntCatalog.DEFAULT_HAUNT, 5, &"black_dog", 1, 9):
		_say("  FAIL: the haunt refused to begin")
		failures += 1
	if state.begin(HauntCatalog.DEFAULT_HAUNT, 6, &"salt_line", 2, 3):
		# A forced break arriving on top of an honest one must not restart the night.
		_say("  FAIL: the haunt began twice")
		failures += 1
	if not state.running():
		_say("  FAIL: a begun haunt is not running")
		failures += 1

	var def := state.def()
	if state.doom_round() != 5 + def.doom_rounds:
		_say("  FAIL: doom is round %d, expected %d" % [state.doom_round(), 5 + def.doom_rounds])
		failures += 1
	if state.rounds_left(state.doom_round()) != 0:
		_say("  FAIL: the last round did not read as the last")
		failures += 1

	# The dungeon outlasts them one round PAST the doom, not on it — the doom round
	# is the last one the heroes get, not the first one they have lost.
	var outlast := {"kind": HauntGoal.OUTLAST}
	if HauntGoal.is_met(outlast, {"round": state.doom_round(), "doom_round": state.doom_round()}):
		_say("  FAIL: the dungeon won on the last round the heroes still had")
		failures += 1
	if not HauntGoal.is_met(outlast,
			{"round": state.doom_round() + 1, "doom_round": state.doom_round()}):
		_say("  FAIL: the dungeon did not win when the doom ran out")
		failures += 1

	if not state.finish(HauntSide.HEROES) or state.finish(HauntSide.DUNGEON):
		_say("  FAIL: the night ended twice, or refused to end once")
		failures += 1
	if state.running() or not state.over():
		_say("  FAIL: a finished haunt is still running")
		failures += 1

	# And every haunt has a describable objective for both sides, because the herald
	# prints one and a side that cannot say what it wants cannot be played.
	for haunt in HauntCatalog.all():
		for side in HauntSide.ALL:
			if HauntGoal.describe(haunt.goal_of(side), side) == "—":
				_say("  FAIL: %s cannot tell %s what to do" % [haunt.id, side])
				failures += 1

	# The same goal, said to the two sides, must not be the same sentence. OUTLAST
	# is the dungeon's patience in one haunt and the living's endurance in the next,
	# and one line for both told the living to let it finish what it started.
	if HauntGoal.describe(outlast, HauntSide.HEROES) \
			== HauntGoal.describe(outlast, HauntSide.DUNGEON):
		_say("  FAIL: outlast tells both sides the same thing")
		failures += 1

	_say("state: begins once, doom is %d rounds, and both sides know their goal" % [
		def.doom_rounds])
	return failures


## THE ONE THAT REPLACES THE ROUND CAP.
##
## There is no cap on the exploration any more, so a match ends only because the
## curse track broke — and the ONLY thing that draws curses is opening doors. A
## dungeon that runs out of doors before the roll ever comes up short would be a
## table walking in circles forever. This asserts the two conditions that catch it
## are reachable and that one of them always is.
func _check_exploration_ends() -> int:
	var failures := 0

	# The certainty first, and it is arithmetic rather than a simulation: six dice
	# cannot pass twelve, so the thirteenth curse breaks the track outright. That is
	# already checked by --events; what matters here is that the DECK can deal
	# enough of them for it to be reached, and today it cannot.
	var curse_rooms := RoomCatalog.rooms_with(RoomSymbol.CURSE).size()
	var certain := Dice.best_of(CurseTrack.ROLL_DICE) + 1
	if curse_rooms >= certain:
		_say("  the board carries %d curse rooms; the break is a certainty" % curse_rooms)
	else:
		# Not a failure. It is the tuning lever, and the backstop below is what makes
		# it safe to leave here — but it must be SAID, because a break that is merely
		# likely looks exactly like one that is guaranteed until a table proves it is
		# not.
		_say("  the board carries %d curse rooms of the %d that would make the break certain; the backstop covers the rest" % [
			curse_rooms, certain])

	# The backstop: a track that never broke honestly still breaks when there is
	# nothing left to reveal, and it names a night when it does.
	var track := CurseTrack.create(_fake_slots(3))
	if track.broken:
		_say("  FAIL: a fresh track is already broken")
		failures += 1
	if not track.force_break():
		_say("  FAIL: an unbroken track refused to be forced")
		failures += 1
	if track.force_break():
		_say("  FAIL: a broken track was forced a second time")
		failures += 1
	if track.pending_roll:
		_say("  FAIL: a forced break left a roll owed")
		failures += 1
	if not HauntCatalog.has(HauntCatalog.reveal(track.last_curse)):
		_say("  FAIL: a break with no curse drawn revealed nothing")
		failures += 1

	# The omen room is remembered by the track, not read off the card on the table —
	# by the end of a turn that card may have moved on.
	var marked := CurseTrack.create(_fake_slots(3))
	if not marked.take(1, CurseCatalog.all_ids()[0], 7):
		_say("  FAIL: a curse could not be taken")
		failures += 1
	if marked.last_slot != 1 or marked.last_room != 7 \
			or marked.last_curse != CurseCatalog.all_ids()[0]:
		_say("  FAIL: the track did not remember the omen and its room")
		failures += 1
	var plain := CurseTrack.create(_fake_slots(3))
	plain.take(1, CurseCatalog.all_ids()[0], -1)
	if plain.fingerprint() == marked.fingerprint():
		_say("  FAIL: the fingerprint did not notice the omen room")
		failures += 1

	# And a board that has placed every room really does run out of frontier — the
	# other half of the backstop's condition.
	var board := BoardGrid.create_starting_board()
	var deck := RoomDeck.build(4242)
	var guard := 400
	while not board.frontier_doors().is_empty() and guard > 0:
		guard -= 1
		var door := board.frontier_doors()[0]
		var offer := deck.next_offer(board, door.door_id)
		var options: Array[RoomPlacement] = offer["options"]
		if options.is_empty():
			board.seal_door(door.door_id)
		else:
			board.place(RoomCatalog.get_def(offer["def_id"]), options[0].origin,
				options[0].rotation)
	if guard <= 0:
		_say("  FAIL: a dungeon opened 400 doors without running out; exploration may not end")
		failures += 1
	elif not (deck.is_empty() or board.frontier_doors().is_empty()):
		_say("  FAIL: exploration stopped with the deck and the frontier both alive")
		failures += 1

	_say("ends: the backstop breaks an unbroken track, and a full board leaves %d doors and %d rooms in the deck" % [
		board.frontier_doors().size(), deck.size()])
	return failures

#endregion


## The two decks are shuffled from the seed and hold each card exactly once. The
## difference between them is not in here — it is at the call sites: an event is
## bottomed the moment it resolves, a curse never is.
func _check_card_decks() -> int:
	var failures := 0
	for spec: Array in [["events", EventCatalog.all_ids()], ["curses", CurseCatalog.all_ids()]]:
		var stream: String = spec[0]
		var ids: Array[StringName] = spec[1]
		var deck := CardDeck.build(ids, stream, 4242)
		if deck.size() != ids.size():
			_say("  FAIL: the %s deck holds %d of %d cards" % [stream, deck.size(), ids.size()])
			failures += 1

		var seen: Dictionary[StringName, bool] = {}
		var order: Array[StringName] = []
		while not deck.is_empty():
			var id := deck.draw()
			if seen.has(id):
				_say("  FAIL: %s is in the %s deck twice" % [id, stream])
				failures += 1
			seen[id] = true
			order.append(id)
		if deck.draw() != &"":
			_say("  FAIL: an empty %s deck still dealt a card" % stream)
			failures += 1

		var replay := CardDeck.build(ids, stream, 4242)
		for id in order:
			if replay.draw() != id:
				_say("  FAIL: the same seed deals a different %s deck" % stream)
				failures += 1
				break
		var other := CardDeck.build(ids, stream, 7)
		var same := true
		for id in order:
			if other.draw() != id:
				same = false
				break
		if same:
			_say("  FAIL: two seeds deal the identical %s deck" % stream)
			failures += 1

	# The two decks are salted apart, or events and curses would come off the top
	# in lockstep on every seed — the same reason the item pool is salted.
	var same_seed_events := CardDeck.build(EventCatalog.all_ids(), "events", 99)
	var as_curses := CardDeck.build(EventCatalog.all_ids(), "curses", 99)
	var lockstep := true
	for _i in EventCatalog.size():
		if same_seed_events.draw() != as_curses.draw():
			lockstep = false
			break
	if lockstep:
		_say("  FAIL: the event and curse streams shuffle in lockstep")
		failures += 1

	# An event card goes to the bottom when it resolves, so a deck of one deals
	# forever and a long match never runs out of things for a room to do.
	var recycled := CardDeck.build(EventCatalog.all_ids(), "events", 1)
	for _i in EventCatalog.size() * 3:
		var id := recycled.draw()
		if id == &"":
			_say("  FAIL: a recycled event deck ran dry")
			failures += 1
			break
		recycled.bottom(id)
	if recycled.size() != EventCatalog.size():
		_say("  FAIL: recycling changed the event deck's size to %d" % recycled.size())
		failures += 1

	_say("decks: %d events (recycled), %d curses (one way), both seeded" % [
		EventCatalog.size(), CurseCatalog.size()])
	return failures


## Every total lands on exactly one rung, the rungs climb, and the bottom one
## catches a roll of nothing — which is the roll the card exists to punish.
func _check_event_ladders() -> int:
	var failures := 0
	var checked := 0
	var ceiling := Dice.best_of(Dice.MAX_DICE)
	for def in EventCatalog.all():
		var last := -1
		for total in range(0, ceiling + 1):
			var index := def.outcome_index(total)
			checked += 1
			if index < 0 or index >= def.outcomes.size():
				_say("  FAIL: %s sends a total of %d to rung %d" % [def.id, total, index])
				failures += 1
				break
			# The rung reached may only ever go UP as the total does, or a better
			# roll would buy a worse result.
			if index < last:
				_say("  FAIL: %s falls from rung %d to %d at a total of %d" % [
					def.id, last, index, total])
				failures += 1
				break
			last = index
			if total < int(def.outcomes[index].get("at", 0)):
				_say("  FAIL: %s gives a total of %d a rung that needs %d" % [
					def.id, total, int(def.outcomes[index].get("at", 0))])
				failures += 1
				break
		if def.outcome_index(0) != 0:
			_say("  FAIL: %s does not catch a roll of nothing on its bottom rung" % def.id)
			failures += 1
		# Every rung has to be reachable by SOME roll, or it is an outcome nobody
		# will ever read.
		if last != def.outcomes.size() - 1:
			_say("  FAIL: %s's top rung needs more than %d, which %d dice cannot reach" % [
				def.id, ceiling, Dice.MAX_DICE])
			failures += 1
		if def.outcome(-1) != {} or def.outcome(def.outcomes.size()) != {}:
			_say("  FAIL: %s answers for a rung it does not have" % def.id)
			failures += 1

	# A card that does not roll has exactly one rung, and it is the one that fires.
	for def in EventCatalog.all():
		if def.rolls():
			continue
		if def.outcomes.size() != 1 or def.outcome_index(0) != 0:
			_say("  FAIL: %s does not roll but does not resolve to its only outcome" % def.id)
			failures += 1

	_say("ladders: %d cards, %d totals, every rung reachable and none skipped" % [
		EventCatalog.size(), checked])
	return failures


## The dread clock: curses stick, they stack, they raise the number, and the roll
## that breaks it breaks it exactly once.
func _check_curse_clock() -> int:
	var failures := 0
	var slots := _fake_slots(3)
	var track := CurseTrack.create(slots)

	if track.drawn != 0 or track.broken or track.pending_roll:
		_say("  FAIL: a fresh curse track is not empty")
		failures += 1
	if track.pool_left() != CurseCatalog.size():
		_say("  FAIL: a fresh track reports %d curses left of %d" % [
			track.pool_left(), CurseCatalog.size()])
		failures += 1

	# Taking one marks that seat and nobody else, and owes a roll.
	var first := CurseCatalog.all_ids()[0]
	if not track.take(0, first):
		_say("  FAIL: a legal curse was refused")
		failures += 1
	if not track.carries(0, first) or track.count(1) != 0:
		_say("  FAIL: a curse landed on the wrong seat")
		failures += 1
	if track.drawn != 1 or track.threshold() != 1 or not track.pending_roll:
		_say("  FAIL: taking a curse did not move the clock")
		failures += 1
	if track.take(0, &"not_a_curse"):
		_say("  FAIL: a curse that does not exist was taken")
		failures += 1

	# Equalling the count is a hold, not a break — which is why the first curse is
	# never dangerous.
	if track.would_break(1):
		_say("  FAIL: a roll equal to the count broke the track")
		failures += 1
	if track.settle_roll(1) or track.broken:
		_say("  FAIL: a roll that held broke the track anyway")
		failures += 1
	if track.pending_roll:
		_say("  FAIL: settling the roll left the debt owed")
		failures += 1

	# Modifiers stack across a seat's curses, and they may take dice away — which
	# is the whole difference between a curse and a trinket.
	var bonuses := CurseTrack.create(slots)
	var negatives := 0
	for def in CurseCatalog.all():
		bonuses.take(0, def.id)
		for roll: StringName in def.modifiers:
			if def.modifiers[roll] < 0:
				negatives += 1
	if negatives == 0:
		_say("  FAIL: not one authored curse costs anything standing")
		failures += 1
	for roll in ItemCatalog.ROLLS:
		var summed := 0
		for def in CurseCatalog.all():
			summed += def.modifier(roll)
		if bonuses.roll_bonus(0, roll) != summed:
			_say("  FAIL: %s bonuses sum to %d, the track says %d" % [
				roll, summed, bonuses.roll_bonus(0, roll)])
			failures += 1
	if bonuses.roll_bonus(1, ItemCatalog.ROLLS[0]) != 0:
		_say("  FAIL: one seat's curses helped another seat")
		failures += 1

	# Every authored curse bites, and the bite is damage a real piece can take.
	var pawn := Pawn.create(0, Catalog.all_ids()[0])
	for def in CurseCatalog.all():
		if not def.bites():
			continue
		var was := int(pawn.trait_index.get(def.bite_trait(), -1))
		pawn.shift_trait(def.bite_trait(), -def.bite_steps())
		if int(pawn.trait_index.get(def.bite_trait(), -1)) > was:
			_say("  FAIL: %s's bite healed instead of hurting" % def.id)
			failures += 1
		pawn.shift_trait(def.bite_trait(), def.bite_steps())

	# The break: strictly below, once, and it stops the clock rather than firing
	# every turn afterwards.
	var breaking := CurseTrack.create(slots)
	var ids := CurseCatalog.all_ids()
	for i in 5:
		breaking.take(0, ids[i])
	if not breaking.would_break(4):
		_say("  FAIL: a roll under the count did not break")
		failures += 1
	if not breaking.settle_roll(4) or not breaking.broken:
		_say("  FAIL: the breaking roll did not break")
		failures += 1
	if breaking.settle_roll(0) or breaking.would_break(0):
		_say("  FAIL: a broken track broke a second time")
		failures += 1
	breaking.take(0, ids[5])
	if breaking.pending_roll:
		_say("  FAIL: a broken track still owes a roll")
		failures += 1

	# THE CLOCK MUST RUN OUT. Six dice can never total more than twelve, so a deck
	# of thirteen ends in a certainty — that is the whole reason for the number.
	var ceiling := Dice.best_of(CurseTrack.ROLL_DICE)
	if CurseCatalog.size() <= ceiling:
		_say("  FAIL: %d curses against a roll that reaches %d — the deck never runs out" % [
			CurseCatalog.size(), ceiling])
		failures += 1

	# What a seat throws is its trait plus its satchel plus its curses — ONE sum,
	# made the same way by the server that rolls it and by the line the player
	# reads afterwards. A bonus counted into the dice and left out of the label is
	# a roll that does not add up on screen.
	var roster := PawnRoster.create(slots)
	var satchel := Inventory.create(slots)
	var marked := CurseTrack.create(slots)
	satchel.add(0, &"luck_charm")           # +1 luck
	marked.take(0, &"dead_mans_ring")       # +2 luck
	var trait_dice := roster.trait_value(0, Traits.NERVE)
	var bonus_dice := satchel.roll_bonus(0, &"luck") + marked.roll_bonus(0, &"luck")
	if bonus_dice != 3:
		_say("  FAIL: a satchel and a curse on the same task came to %d dice, not 3" % bonus_dice)
		failures += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var roll := TraitRoll.create(0, Traits.NERVE, &"luck",
		Dice.roll(rng, Dice.dice_for(trait_dice + bonus_dice)), trait_dice, bonus_dice)
	if roll.dice_count() != Dice.dice_for(roll.trait_dice + roll.bonus_dice):
		_say("  FAIL: a roll of %d dice describes itself as %d + %d" % [
			roll.dice_count(), roll.trait_dice, roll.bonus_dice])
		failures += 1
	# ...and a curse that takes dice away has to actually take them.
	marked.take(0, &"long_shadow")          # -2 escape
	if marked.roll_bonus(0, &"escape") >= 0:
		_say("  FAIL: a curse that costs escape dice gave %d" % marked.roll_bonus(0, &"escape"))
		failures += 1

	# The fingerprint is the counterpart of the board's and the satchels': it has
	# to notice a curse, or the dread would replicate silently.
	var one := CurseTrack.create(slots)
	var two := CurseTrack.create(slots)
	if one.fingerprint() != two.fingerprint():
		_say("  FAIL: two identical tracks fingerprint differently")
		failures += 1
	one.take(1, ids[0])
	if one.fingerprint() == two.fingerprint():
		_say("  FAIL: the fingerprint did not notice a curse")
		failures += 1

	_say("clock: %d curses, %d dice reach %d, %s" % [
		CurseCatalog.size(), CurseTrack.ROLL_DICE, ceiling, breaking.describe()])
	return failures


## The brake. Drawing a card stops you where you stand: the budget goes, and with
## it every action — not just the step that would have carried you on.
func _check_draw_halts() -> int:
	var failures := 0
	var board: BoardGrid = _explore(12345, 0)["board"]
	var roster := PawnRoster.create(_fake_slots(3))
	roster.begin_turn(0)
	roster.place_in(0, 1)

	if roster.actions_left(0) == 0:
		_say("  FAIL: the piece had nothing to halt")
		return failures + 1
	if not roster.has_action(board, 0):
		_say("  FAIL: a fresh piece in a finished dungeon can already do nothing")
		failures += 1

	roster.halt(0)
	if roster.actions_left(0) != 0:
		_say("  FAIL: a halted piece kept %d actions" % roster.actions_left(0))
		failures += 1
	if not roster.move_targets(board, 0).is_empty():
		_say("  FAIL: a halted piece is still offered somewhere to walk")
		failures += 1
	if not roster.doors_here(board, 0).is_empty():
		_say("  FAIL: a halted piece is still offered a door")
		failures += 1
	if roster.has_action(board, 0):
		_say("  FAIL: a halted piece claims it can still act")
		failures += 1

	# It is a stop, not a wound: the next turn is the piece's full Speed again.
	roster.begin_turn(0)
	if roster.actions_left(0) != roster.get_pawn(0).action_budget():
		_say("  FAIL: a halt cost the piece its next turn as well")
		failures += 1

	# And it is not the end of the turn. A free verb still works, which is what
	# lets a seat spend an extra-action item on the far side of a nasty room.
	var items := Inventory.create(_fake_slots(3))
	roster.halt(0)
	var draught := items.add(0, &"draught")
	var context := {"board": board, "pawns": roster, "items": items, "slot_id": 0}
	if not ItemEffects.can_apply(draught.def().effect, draught.def().effect_args, context):
		_say("  FAIL: a halted seat cannot spend the one item that would unhalt it")
		failures += 1
	elif ItemEffects.apply(draught.def().effect, draught.def().effect_args, context) \
			and roster.actions_left(0) != 1:
		_say("  FAIL: an extra action after a halt left %d actions" % roster.actions_left(0))
		failures += 1

	_say("brake: a draw zeroes the budget, survives a free verb, and does not carry over")
	return failures


func _run_items() -> void:
	_tag = "ITEMS"
	var failures := 0

	for error in ItemCatalog.validation_errors():
		_say("  FAIL catalog: %s" % error)
		failures += 1
	_say("catalog: %d items, %d effects, %d roll tags" % [
		ItemCatalog.size(), ItemEffects.EFFECTS.size(), ItemCatalog.ROLLS.size()])

	failures += _check_item_deck()
	failures += _check_satchels()
	failures += _check_floors()
	failures += _check_effects()

	_say("%s" % ("ALL ITEM CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## The pool is shuffled from the seed and holds every item exactly once, so a
## match replays identically and no item is unreachable.
func _check_item_deck() -> int:
	var failures := 0
	var deck := ItemDeck.build(4242)
	if deck.size() != ItemCatalog.size():
		_say("  FAIL: pool holds %d of %d items" % [deck.size(), ItemCatalog.size()])
		failures += 1

	var drawn: Dictionary[StringName, bool] = {}
	var order: Array[StringName] = []
	while not deck.is_empty():
		var id := deck.draw()
		if drawn.has(id):
			_say("  FAIL: %s is in the pool twice" % id)
			failures += 1
		drawn[id] = true
		order.append(id)

	var replay := ItemDeck.build(4242)
	for id in order:
		if replay.draw() != id:
			_say("  FAIL: the same seed deals a different pool")
			failures += 1
			break
	# A different seed must actually shuffle differently, or "seeded" is a lie.
	var other := ItemDeck.build(7)
	var same := true
	for id in order:
		if other.draw() != id:
			same = false
			break
	if same:
		_say("  FAIL: two seeds deal the identical pool")
		failures += 1

	_say("pool: %d items, seeded and repeatable" % order.size())
	return failures


## Capacity, ownership and hand-overs. Every rule the server leans on when it
## decides whether to broadcast an item fact at all.
func _check_satchels() -> int:
	var failures := 0
	var slots := _fake_slots(3)
	var items := Inventory.create(slots)
	var ids := ItemCatalog.all_ids()

	# Capacity is a hard stop, and a refused grant must change nothing at all.
	for i in Inventory.CAPACITY:
		if items.add(0, ids[i]) == null:
			_say("  FAIL: seat 0 refused item %d of %d" % [i + 1, Inventory.CAPACITY])
			failures += 1
	var before := items.fingerprint()
	if items.add(0, ids[Inventory.CAPACITY]) != null:
		_say("  FAIL: seat 0 carried %d items" % (Inventory.CAPACITY + 1))
		failures += 1
	if items.fingerprint() != before:
		_say("  FAIL: a refused grant still changed the satchels")
		failures += 1
	if items.has_room(0):
		_say("  FAIL: a full satchel still reports room")
		failures += 1

	# Uids are unique and identify exactly one holder.
	var seen: Dictionary[int, bool] = {}
	for item in items.items_of(0):
		if seen.has(item.item_uid):
			_say("  FAIL: uid %d handed out twice" % item.item_uid)
			failures += 1
		seen[item.item_uid] = true
		if items.owner_of(item.item_uid) != 0:
			_say("  FAIL: %s is not owned by the seat holding it" % item.describe())
			failures += 1

	# A hand-over moves it and nothing else; the pool is not involved either way.
	var moved: Item = items.items_of(0)[0]
	var pool_before := items.pool_left()
	if not items.transfer(0, 1, moved.item_uid):
		_say("  FAIL: a legal hand-over was refused")
		failures += 1
	if items.owner_of(moved.item_uid) != 1 or items.count(0) != Inventory.CAPACITY - 1:
		_say("  FAIL: a hand-over did not move the item")
		failures += 1
	if items.pool_left() != pool_before:
		_say("  FAIL: a hand-over changed how many items are left in the pool")
		failures += 1
	if items.transfer(1, 1, moved.item_uid):
		_say("  FAIL: a seat handed an item to itself")
		failures += 1

	# A hand-over into a full satchel must be refused, never silently destroy it.
	while items.has_room(2):
		items.add(2, ids[0])
	if items.transfer(1, 2, moved.item_uid):
		_say("  FAIL: an item was pushed into a full satchel")
		failures += 1
	if items.owner_of(moved.item_uid) != 1:
		_say("  FAIL: a refused hand-over lost the item")
		failures += 1

	_say("satchels: %s" % items.describe())
	return failures


## What is dropped stays where it was dropped, and only somebody standing in that
## room can pick it up. The pool never gets any of it back.
func _check_floors() -> int:
	var failures := 0
	var slots := _fake_slots(3)
	var items := Inventory.create(slots)
	var ids := ItemCatalog.all_ids()
	const HERE := 4
	const ELSEWHERE := 9

	var mine := items.add(0, ids[0])
	var pool_before := items.pool_left()
	if items.drop(0, mine.item_uid, HERE) == null:
		_say("  FAIL: a legal drop was refused")
		failures += 1

	# It is on that floor, in that room, and nobody is carrying it.
	if items.count(0) != 0 or items.owner_of(mine.item_uid) != -1:
		_say("  FAIL: a dropped item is still in a satchel")
		failures += 1
	if items.room_holding(mine.item_uid) != HERE or items.floor_count(HERE) != 1:
		_say("  FAIL: a dropped item is not on the floor it was dropped on")
		failures += 1
	if items.floor_count(ELSEWHERE) != 0:
		_say("  FAIL: a drop landed in a room nobody was standing in")
		failures += 1

	# Dropping is not discarding: the pool is finite and never gets it back.
	if items.pool_left() != pool_before:
		_say("  FAIL: a drop changed how many items are left in the pool")
		failures += 1

	# Only from the room it is actually in.
	if items.take(1, mine.item_uid, ELSEWHERE):
		_say("  FAIL: an item was picked up from another room")
		failures += 1
	if items.room_holding(mine.item_uid) != HERE:
		_say("  FAIL: a refused pick-up moved the item anyway")
		failures += 1

	# And only into a satchel with space, or it would be destroyed.
	while items.has_room(2):
		items.add(2, ids[1])
	if items.take(2, mine.item_uid, HERE):
		_say("  FAIL: a full satchel picked something up")
		failures += 1
	if items.room_holding(mine.item_uid) != HERE:
		_say("  FAIL: a pick-up refused for want of space lost the item")
		failures += 1

	# Somebody else walking through takes it, and the floor is empty after.
	if not items.take(1, mine.item_uid, HERE):
		_say("  FAIL: a legal pick-up was refused")
		failures += 1
	if items.owner_of(mine.item_uid) != 1 or items.floor_count(HERE) != 0:
		_say("  FAIL: a pick-up did not move the item off the floor")
		failures += 1
	if items.floors.has(HERE):
		_say("  FAIL: an emptied floor is still tracked")
		failures += 1

	# A used-up item is gone rather than left lying about as an empty one.
	var chalk := items.add(1, &"chalk")
	for _i in chalk.uses_left:
		items.consume(1, chalk.item_uid)
	if items.room_holding(chalk.item_uid) != -1 or items.owner_of(chalk.item_uid) != -1:
		_say("  FAIL: a spent item ended up somewhere instead of gone")
		failures += 1

	_say("floors: %s" % items.describe())
	return failures


## Every effect fires, is refused when it would do nothing, and spends exactly
## one charge. Passive items are never consumed and never claim to be usable.
func _check_effects() -> int:
	var failures := 0
	var board: BoardGrid = _explore(12345, 0)["board"]
	var slots := _fake_slots(3)

	for def in ItemCatalog.all():
		var pawns := PawnRoster.create(slots)
		var items := Inventory.create(slots)
		pawns.begin_turn(0)
		var item := items.add(0, def.id)
		var context := {"board": board, "pawns": pawns, "items": items, "slot_id": 0}

		if not def.is_usable():
			if item.can_be_used():
				_say("  FAIL: passive %s claims to be usable" % def.id)
				failures += 1
			if items.roll_bonus(0, def.modifiers.keys()[0]) <= 0:
				_say("  FAIL: %s carries a modifier that does not add up" % def.id)
				failures += 1
			continue

		# RECALL is refused on the entrance and works anywhere else, so walk the
		# piece off it first — otherwise half the effects here would be no-ops.
		pawns.place_in(0, board.room_count() - 1)
		if not ItemEffects.can_apply(def.effect, def.effect_args, context):
			_say("  FAIL: %s cannot fire even in the best case" % def.id)
			failures += 1
			continue

		var charges := item.uses_left
		var actions := pawns.actions_left(0)
		# Asserted on the INDEX, not the value: a track may plateau, so a heal that
		# genuinely moved the clip can leave the number where it was.
		var mends := StringName(def.effect_args.get("trait", Traits.NERVE))
		var before := int(pawns.get_pawn(0).trait_index.get(mends, -1))
		if not ItemEffects.apply(def.effect, def.effect_args, context):
			_say("  FAIL: %s reported it could fire and then did not" % def.id)
			failures += 1
			continue
		items.consume(0, item.item_uid)
		if def.effect == ItemEffects.EXTRA_ACTION and pawns.actions_left(0) != actions + 1:
			_say("  FAIL: %s did not hand back exactly one action" % def.id)
			failures += 1
		if def.effect == ItemEffects.RECALL and pawns.room_of(0) != Pawn.START_ROOM_ID:
			_say("  FAIL: %s did not put the piece on the entrance" % def.id)
			failures += 1
		if def.effect == ItemEffects.HEAL:
			var moved := int(pawns.get_pawn(0).trait_index.get(mends, -1)) - before
			if moved != int(def.effect_args.get("steps", ItemEffects.HEAL_STEPS)):
				_say("  FAIL: %s moved %s %d steps, not the %d it promises" % [
					def.id, mends, moved, def.effect_args.get("steps", ItemEffects.HEAL_STEPS)])
				failures += 1

		var left := items.find(0, item.item_uid)
		if charges == 1:
			if left != null:
				_say("  FAIL: one-shot %s survived being used" % def.id)
				failures += 1
		elif left == null or left.uses_left != charges - 1:
			_say("  FAIL: %s did not spend exactly one charge" % def.id)
			failures += 1

	# A used-up effect must be refused rather than firing off an empty item.
	var pawns_dry := PawnRoster.create(slots)
	var items_dry := Inventory.create(slots)
	pawns_dry.begin_turn(0)
	pawns_dry.place_in(0, 1)
	var chalk := items_dry.add(0, &"chalk")
	for _i in chalk.uses_left + 2:
		pawns_dry.place_in(0, 1)
		items_dry.consume(0, chalk.item_uid)
	if items_dry.find(0, chalk.item_uid) != null:
		_say("  FAIL: a spent multi-use item stayed in the satchel")
		failures += 1

	# The refusals that keep a charge from being wasted on nothing.
	var pawns_home := PawnRoster.create(slots)
	var context_home := {
		"board": board, "pawns": pawns_home, "items": Inventory.create(slots), "slot_id": 0,
	}
	if ItemEffects.can_apply(ItemEffects.RECALL, {}, context_home):
		_say("  FAIL: recall offered to a piece already on the entrance")
		failures += 1

	# A trait at the top of its track has nothing left to mend, and the Use button
	# has to know that BEFORE the charge is gone.
	var topped := pawns_home.get_pawn(0)
	topped.shift_trait(Traits.NERVE, 99)
	if ItemEffects.can_apply(ItemEffects.HEAL, {"trait": Traits.NERVE}, context_home):
		_say("  FAIL: a heal offered to a trait already at the top of its track")
		failures += 1
	if ItemEffects.apply(ItemEffects.HEAL, {"trait": Traits.NERVE}, context_home):
		_say("  FAIL: a heal that could not fire fired anyway")
		failures += 1

	_say("effects: %d items exercised against a %d-room dungeon" % [
		ItemCatalog.size(), board.room_count()])
	return failures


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

	failures += _check_room_transform()
	failures += _check_starting_board()
	failures += _check_starting_roster()
	for match_seed in [1, 7, 12345, 999999]:
		failures += _check_exploration(int(match_seed))
		failures += _check_pawns(int(match_seed))

	_say("%s" % ("ALL BOARD CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## Every authored art scene, measured against the tile it dresses.
##
## Its own mode rather than part of `--board`, on purpose: `--board` validates the
## catalog and must stay loadable with no meshes in the process, and this is the
## one check that has to instantiate scenes to answer anything.
##
## A room is drawn [constant BoardConfig.TILE_INSET] smaller than its footprint so
## neighbouring tiles read as separate pieces on a table. Art that spills past that
## inset hangs in the gutter between two rooms — and because rooms are placed at
## four rotations against whatever is already down, it hangs over a DIFFERENT
## neighbour every match. Eyeballing one screenshot cannot catch that; this can.
func _run_art() -> void:
	_tag = "ART"
	var failures := 0
	var dressed := 0
	var ids: Array[StringName] = [RoomCatalog.ENTRANCE_ID]
	ids.append_array(RoomCatalog.draftable_ids())
	for room_id in ids:
		var def := RoomCatalog.get_def(room_id)
		if def == null or def.art_path.is_empty():
			continue
		var packed := ResourceLoader.load(def.art_path) as PackedScene
		if packed == null:
			_say("  FAIL %s: %s does not load as a scene" % [room_id, def.art_path])
			failures += 1
			continue
		var art := packed.instantiate()
		var bounds := _art_bounds(art, Transform3D.IDENTITY)
		art.free()
		dressed += 1
		if bounds.size == Vector3.ZERO:
			_say("  FAIL %s: art scene draws nothing" % room_id)
			failures += 1
			continue
		failures += _check_art_bounds(def, bounds)
	if failures == 0:
		_say("art: %d dressed rooms, every prop inside its own tile" % dressed)
	_say("%s" % ("ALL ART CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _check_art_bounds(def: RoomDef, bounds: AABB) -> int:
	var inset := BoardConfig.TILE_INSET
	var span := Vector2(def.size) * BoardConfig.CELL_SIZE
	var over := PackedStringArray()
	if bounds.position.x < inset:
		over.append("%.2fm past the west edge" % (inset - bounds.position.x))
	if bounds.position.z < inset:
		over.append("%.2fm past the north edge" % (inset - bounds.position.z))
	if bounds.end.x > span.x - inset:
		over.append("%.2fm past the east edge" % (bounds.end.x - span.x + inset))
	if bounds.end.z > span.y - inset:
		over.append("%.2fm past the south edge" % (bounds.end.z - span.y + inset))
	# The floor slab hangs below the walkable surface, so anything above its
	# underside is buried rather than showing under the tile.
	if bounds.position.y < -BoardConfig.FLOOR_THICKNESS:
		over.append("%.2fm below the floor slab" % -bounds.position.y)
	if over.is_empty():
		return 0
	# The measured box comes with it: "0.12 m past the west edge" tells you the
	# room is wrong, and only the numbers tell you which prop to move.
	_say("  FAIL %s: art reaches %s — box x %.2f..%.2f z %.2f..%.2f y %.2f..%.2f, tile %.1f x %.1f" % [
		def.id, ", ".join(over), bounds.position.x, bounds.end.x,
		bounds.position.z, bounds.end.z, bounds.position.y, bounds.end.y,
		span.x, span.y])
	return 1


## World-space extent of everything an art scene actually draws. Lights and empty
## nodes contribute nothing — an omni light reaching past the tile edge is exactly
## what a brazier in a corner is supposed to do.
func _art_bounds(node: Node, parent_xform: Transform3D) -> AABB:
	var xform := parent_xform
	if node is Node3D:
		xform = parent_xform * (node as Node3D).transform
	var bounds := AABB()
	var seeded := false
	var mesh_node := node as MeshInstance3D
	if mesh_node != null and mesh_node.mesh != null:
		bounds = xform * mesh_node.mesh.get_aabb()
		seeded = true
	for child in node.get_children():
		var child_bounds := _art_bounds(child, xform)
		if child_bounds.size == Vector3.ZERO:
			continue
		bounds = bounds.merge(child_bounds) if seeded else child_bounds
		seeded = true
	return bounds


## Every room's dressing, measured as the floor a piece can actually cross.
##
## `--art` asks whether the art stays inside its tile. This asks the question that
## comes after it: with the art where it is, can a piece still get from every door
## to every other door, and can a full table of six still stand in the room without
## anybody standing inside a sarcophagus?
##
## A prop in the middle of a room is allowed and always was — the pieces ring it,
## which is what the wellhead in `well_room` was authored to demonstrate. What is
## not allowed is dressing that cuts the room in two, corks a doorway, or leaves
## nowhere for six pieces to stand. None of the three is visible in a screenshot of
## an empty room, which is exactly why they are measured.
func _run_nav() -> void:
	_tag = "NAV"
	var failures := 0
	var ids: Array[StringName] = [RoomCatalog.ENTRANCE_ID]
	ids.append_array(RoomCatalog.draftable_ids())
	# `--room=crypt` narrows it to one while that one is being dressed. The whole
	# deck is the check; a single room is the authoring loop.
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--room="):
			only = arg.substr(7)
	var checked := 0
	for room_id in ids:
		var def := RoomCatalog.get_def(room_id)
		if def == null or (not only.is_empty() and String(room_id) != only):
			continue
		checked += 1
		failures += _check_room_nav(def)
	if failures == 0:
		_say("nav: %d rooms, every door reachable and room for six pieces in each" % checked)
	_say("%s" % ("ALL NAV CHECKS PASSED" if failures == 0 else "%d FAILURES" % failures))
	get_tree().quit(1 if failures > 0 else 0)


## The full table. Six is the seat ceiling, so a room that holds six holds any
## match — and the monsters share the same ring, so it is the number to check.
const _NAV_SEATS := 6


func _check_room_nav(def: RoomDef) -> int:
	var nav := RoomNav.of(def)
	var problems := PackedStringArray()

	# 1. Every door has somewhere to stand. A prop grown by a piece's radius that
	#    reaches into the doorway corks it, and a corked door is a room a seat can
	#    walk into and never walk out of.
	var mouths: Array[Vector2] = []
	for socket in def.doors:
		var mouth := nav.door_point(Vector2i(socket.x, socket.y), int(socket.z))
		mouths.append(mouth)
		var blocked := nav.intrusion(mouth)
		if blocked > RoomNav.SAMPLE * 1.5:
			problems.append("the %s door on cell (%d,%d) is corked %.2fm deep by %s" % [
				BoardConfig.direction_name(int(socket.z)), socket.x, socket.y, blocked,
				", ".join(nav.culprits_near(mouth, BoardConfig.PIECE_RADIUS))])

	# 2. One room, not two. Every door in the same flooded region as the first, or
	#    the dressing has built a wall the layout never authored.
	var reachable: Dictionary[int, bool] = {}
	if not mouths.is_empty():
		reachable = nav.region(mouths[0])
		for i in range(1, mouths.size()):
			if not nav.within(reachable, mouths[i]):
				problems.append("the %s door on cell (%d,%d) is cut off from the others" % [
					BoardConfig.direction_name(int(def.doors[i].z)),
					def.doors[i].x, def.doors[i].y])

	# 3. Room for the whole table. The stand points are allowed to move — that is
	#    the point of a centrepiece — but they have to end up somewhere real, far
	#    enough apart to read as six pieces, and on the walkable side of the room.
	var rect := Rect2i(Vector2i.ZERO, def.size)
	var stands := nav.stand_points(rect, _NAV_SEATS)
	for i in stands.size():
		if not nav.walkable(stands[i]):
			problems.append("piece %d of %d has nowhere to stand" % [i + 1, _NAV_SEATS])
		elif not reachable.is_empty() and not nav.within(reachable, stands[i]):
			problems.append("piece %d of %d stands where no door reaches" % [i + 1, _NAV_SEATS])
		for j in range(i + 1, stands.size()):
			if stands[i].distance_to(stands[j]) < BoardConfig.PAWN_APART - RoomNav.NEAR:
				problems.append("pieces %d and %d stand %.2fm apart" % [
					i + 1, j + 1, stands[i].distance_to(stands[j])])

	var ratio := nav.walkable_ratio()
	if problems.is_empty():
		_say("  ok   %-14s %2.0f%% walkable, %d doors, six stand" % [
			def.id, ratio * 100.0, def.doors.size()])
		return 0
	_say("  FAIL %-14s %2.0f%% walkable — %s" % [def.id, ratio * 100.0, ", ".join(problems)])
	# The map, not just the verdict: `#` is somewhere a piece cannot stand, a digit
	# is where one of the six ends up, `D` is a doorway. Which prop to move is a
	# question only the shape of the room answers.
	var marks: Dictionary[Vector2, String] = {}
	for mouth in mouths:
		marks[mouth] = "D"
	for i in stands.size():
		marks[stands[i]] = str(i + 1)
	for line in nav.ascii(marks):
		_say("       %s" % line)
	for line in nav.dressing_report():
		_say("       - %s" % line)
	return 1


## Room art is authored in the room's own unrotated space and moved into place by
## [method BoardConfig.room_transform]. That transform has to agree exactly with
## the cell maths the simulation uses, or art slides off its own floor the moment
## a room is placed turned — and only for some rotations, which is the kind of bug
## that reaches a build. Every cell of every authored room, at every rotation.
func _check_room_transform() -> int:
	var failures := 0
	var origins: Array[Vector2i] = [Vector2i.ZERO, Vector2i(3, -5), Vector2i(-7, 2)]
	var checked := 0
	for def in [RoomCatalog.entrance()] + RoomCatalog.draftable():
		for rotation in BoardConfig.ROTATIONS:
			for origin in origins:
				var to_board := BoardConfig.room_transform(def.size, origin, rotation)
				for y in def.size.y:
					for x in def.size.x:
						var cell := Vector2i(x, y)
						var moved: Vector3 = to_board * BoardConfig.cell_center(cell)
						var expected := BoardConfig.cell_center(
							origin + BoardConfig.rotate_cell(cell, def.size, rotation))
						checked += 1
						if moved.distance_to(expected) > 0.001:
							_say("  FAIL: %s cell %s r%d -> %s, expected %s" % [
								def.id, cell, rotation, moved, expected])
							failures += 1
	if failures == 0:
		_say("art transform: %d cell placements land on their own floor" % checked)
	return failures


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


## Every piece starts on the entrance, and its speed comes from the seat's
## character. If this ever varies, "every player starts on the same tile" is a
## lie for pawns the way it would be for the board.
func _check_starting_roster() -> int:
	var failures := 0
	var slots := _fake_slots(NetConfig.MAX_PLAYERS)
	var roster := PawnRoster.create(slots)

	if roster.fingerprint() != PawnRoster.create(_fake_slots(NetConfig.MAX_PLAYERS)).fingerprint():
		_say("  FAIL: the starting roster differs between matches")
		failures += 1

	for slot in slots:
		var pawn := roster.get_pawn(slot.slot_id)
		if pawn == null or pawn.room_id != Pawn.START_ROOM_ID:
			_say("  FAIL: seat %d does not start on the entrance" % slot.slot_id)
			failures += 1
			continue
		if pawn.action_budget() != Catalog.speed_of(slot.character_id):
			_say("  FAIL: seat %d acts %d times, its character %d" % [
				slot.slot_id, pawn.action_budget(), Catalog.speed_of(slot.character_id)])
			failures += 1
		# An undamaged piece is on the index its character was authored to start on,
		# for every trait — not merely for the one that happens to be the budget.
		for trait_id in Traits.ALL:
			var started := Catalog.start_index_of(slot.character_id, trait_id)
			if int(pawn.trait_index.get(trait_id, -1)) != started:
				_say("  FAIL: seat %d starts its %s at %d, its character at %d" % [
					slot.slot_id, trait_id, pawn.trait_index.get(trait_id, -1), started])
				failures += 1
		if pawn.actions_left != 0:
			_say("  FAIL: seat %d starts with a budget before its turn" % slot.slot_id)
			failures += 1

	_say("pawns: %s" % roster.describe())
	return failures


## Pieces move room-to-room through LINKED doors only — never because two
## footprints touch — and never further in one turn than their character's speed.
func _check_pawns(match_seed: int) -> int:
	var failures := 0
	var board: BoardGrid = _explore(match_seed, 0)["board"]
	var roster := PawnRoster.create(_fake_slots(3))
	var rng := RandomNumberGenerator.new()
	rng.seed = match_seed
	var steps := 0

	for pawn in roster.pawns:
		roster.begin_turn(pawn.slot_id)
		if roster.actions_left(pawn.slot_id) != pawn.action_budget():
			_say("  FAIL seed=%d: seat %d got %d actions, speed is %d" % [
				match_seed, pawn.slot_id, roster.actions_left(pawn.slot_id), pawn.action_budget()])
			failures += 1

		# Standing somewhere is what makes a door openable, and it must hold with
		# a full budget: doors of any other room are refused even so.
		for door in board.doors:
			var reachable := door.room_id == pawn.room_id and door.is_frontier()
			if roster.can_open(board, pawn.slot_id, door.door_id) != reachable:
				_say("  FAIL seed=%d: seat %d disagrees about door %d" % [
					match_seed, pawn.slot_id, door.door_id])
				failures += 1
				break

		var spent := 0
		while true:
			var targets := roster.move_targets(board, pawn.slot_id)
			if targets.is_empty():
				break
			var from := pawn.room_id
			var to := targets[rng.randi_range(0, targets.size() - 1)]
			# The offered target must be a door-graph neighbour, never merely a
			# room whose footprint happens to touch this one.
			if not board.neighbours(from).has(to):
				_say("  FAIL seed=%d: room %d offered as a neighbour of %d, it is not" % [
					match_seed, to, from])
				failures += 1
			roster.move_to(board, pawn.slot_id, to)
			roster.spend(pawn.slot_id)
			spent += 1
			steps += 1
			if spent > pawn.action_budget():
				_say("  FAIL seed=%d: seat %d acted %d times on %d speed" % [
					match_seed, pawn.slot_id, spent, pawn.action_budget()])
				failures += 1
				break

		if roster.actions_left(pawn.slot_id) < 0:
			_say("  FAIL seed=%d: seat %d overspent its budget" % [match_seed, pawn.slot_id])
			failures += 1

		# An empty budget buys nothing at all — not a step, and not a door either,
		# since the two cost the same.
		if roster.actions_left(pawn.slot_id) == 0 and roster.has_action(board, pawn.slot_id):
			_say("  FAIL seed=%d: seat %d can still act on an empty budget" % [
				match_seed, pawn.slot_id])
			failures += 1

	# A pawn only ever reaches rooms the door graph connects, so a walk can never
	# leave the part of the dungeon that grew out of the entrance.
	for pawn in roster.pawns:
		if board.get_room(pawn.room_id) == null:
			_say("  FAIL seed=%d: seat %d walked off the board" % [match_seed, pawn.slot_id])
			failures += 1

	_say("seed=%-7d pawns walked %d rooms -> %s" % [match_seed, steps, roster.describe()])
	return failures


## Seats without a session. The roster only reads a seat's id and character, so
## this is enough to exercise it with no lobby and no transport.
func _fake_slots(count: int) -> Array[PlayerSlot]:
	var out: Array[PlayerSlot] = []
	var ids := Catalog.all_ids()
	for i in count:
		var slot := PlayerSlot.new()
		slot.slot_id = i
		slot.display_name = "Seat %d" % i
		slot.character_id = ids[i % ids.size()]
		out.append(slot)
	return out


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
	failures += _check_routes(match_seed, board)
	# The deck's pre-check sends rooms to the bottom and draws again. Whether that
	# path runs at all on a given seed is luck, so force it and check the board is
	# still sound.
	var cycled := _explore(match_seed, 3)
	failures += _check_invariants(match_seed, cycled["board"])

	_say("seed=%-7d %d doors opened -> %s | deck cycled -> %s" % [
		match_seed, int(run["opened"]), board.describe(),
		(cycled["board"] as BoardGrid).describe(),
	])
	return failures


## Mirrors what the server does on every explore action: open the oldest frontier
## door, take the deck's offer, place the first option.
##
## [param cycle_every] forces the deck to bottom a room and draw again — the same
## thing [method RoomDeck.next_offer] does by itself when a drawn room fits
## nowhere. Nobody can ask for this in game: rooms are filtered before they are
## offered, so the player is never shown one it could reject.
##
## Terminates because the deck is finite: once it is empty every remaining
## frontier door can only be sealed, and sealing never creates a new one.
func _explore(match_seed: int, cycle_every: int) -> Dictionary:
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
		if cycle_every > 0 and opened % cycle_every == 0 and offer["def_id"] != &"":
			deck.bottom(offer["def_id"])
			offer = deck.next_offer(board, door_id)

		var options: Array[RoomPlacement] = offer["options"]
		if options.is_empty():
			board.seal_door(door_id)
		else:
			board.place(RoomCatalog.get_def(offer["def_id"]), options[0].origin, options[0].rotation)
		opened += 1

	return {"board": board, "opened": opened, "fingerprint": board.fingerprint()}


## Every room can be walked to from every other, through doors.
##
## This is what a piece follows across the board, and the one thing that must be
## true of it is that consecutive rooms are actually LINKED — a route that skips
## from one room to another because their footprints happen to touch walks a piece
## straight through a wall. Checked over a finished dungeon, both ends included,
## and a room to itself.
func _check_routes(match_seed: int, board: BoardGrid) -> int:
	var failures := 0
	var checked := 0
	for from_id in board.room_count():
		for to_id in board.room_count():
			var path := board.route(from_id, to_id)
			checked += 1
			if path.is_empty():
				_say("  FAIL seed=%d: no route from room %d to %d" % [
					match_seed, from_id, to_id])
				failures += 1
				continue
			if path[0] != from_id or path[path.size() - 1] != to_id:
				_say("  FAIL seed=%d: route %d->%d runs %s" % [
					match_seed, from_id, to_id, path])
				failures += 1
				continue
			for i in path.size() - 1:
				if not board.neighbours(path[i]).has(path[i + 1]):
					_say("  FAIL seed=%d: route %d->%d steps %d->%d with no door" % [
						match_seed, from_id, to_id, path[i], path[i + 1]])
					failures += 1
					break
	if failures == 0:
		_say("seed=%-8d %d routes, every step through a door" % [match_seed, checked])
	return failures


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
	node.match_over.connect(func(st, winner):
		_say("STANDINGS %s" % [st])
		_say("VERDICT %s" % [winner if winner != &"" else "no haunt"])
		# Printed by every peer: differing lines here mean replay diverged.
		_say("BOARD %s" % _controller.get_board().describe())
		_say("PAWNS %s" % _controller.get_pawns().describe())
		_say("ITEMS %s" % _controller.get_items().describe())
		_say("CURSES %s" % _controller.get_curses().describe())
		_say("FOES %s" % _controller.get_foes().describe())
		_say("HAUNT %s" % _controller.get_haunt().describe()))
	node.turn_changed.connect(func(s, _r):
		if Session.is_local_slot(s):
			_say("  >> my turn"))
	# A turn is now several actions long, so the harness has to be prodded after
	# each one rather than once per turn. pawns_changed covers the budget handed
	# out at the start of a turn and every action spent inside it; items_changed
	# covers the free satchel verbs, which spend nothing and would otherwise leave
	# this peer waiting for a prod that never comes.
	node.pawns_changed.connect(_play_turn)
	node.items_changed.connect(_play_turn)
	# A monster moving or going down is the third thing that can change what this
	# seat may do without moving its piece or touching its satchel.
	node.foes_changed.connect(_play_turn)
	# A drafted room needing a placement is another decision inside the same turn.
	node.draft_offered.connect(func(_def_id, _options): _play_turn())
	# So is a room dealing its cards face down. It spends nothing and moves no
	# piece, so neither of the two prods above fires for it — and a seat that is
	# never prodded to pick is a match that never gets to round two.
	node.cards_offered.connect(func(_slot, _symbol, _count): _play_turn())
	# And the dungeon's dice being put in front of this seat. Its turn is already
	# over, so no piece moves and no satchel changes for it — none of the prods
	# above fires, and a seat that is never prodded to throw is a match that stops
	# dead the first time a curse comes up.
	node.curse_roll_owed.connect(func(_slot): _play_turn())
	# A phase announcement is held until every HUMAN peer says it has read it, and
	# this harness is a human peer — so it has to answer or the match stops at the
	# dungeon opening and never reaches round one. It reads quickly.
	# A card is put away the way a player puts one away. Without this the harness
	# left every card it ever drew on the stage for its full clock, which produced
	# screens no real session would ever show — and a harness that can reach a state
	# play cannot is a harness that hides the states play CAN reach.
	#
	# EXCEPT in --flow, whose whole point is the opposite: the ritual has to hold
	# for a player who never touches the dismiss button, so there the stage is
	# only ever watched, and the recorder takes this connection's place.
	if _flow_mode:
		_flow_attach(node)
	else:
		node.card_drawn.connect(func(_slot, _symbol, card_id): _read_card(card_id))
	node.exploration_begun.connect(_ack_herald)
	node.haunt_begun.connect(func(_haunt_id): _ack_herald())
	if node.herald_serial > 0:
		# Attached AFTER the dungeon opened. This harness finds the controller by
		# polling for the node, so it routinely misses the very first signal a match
		# emits — and an announcement nobody answers is held for the whole of
		# [constant MatchController.HERALD_LIMIT], which was a silent minute on the
		# front of every headless run.
		_ack_herald()
	if Session.is_local_slot(node.current_slot_id):
		_play_turn()


## Walks to a door and opens it while there is anywhere left to explore, so the
## move and draft RPCs actually cross the wire in the networked modes.
##
## Re-entrancy matters here: it is driven by a signal that fires for every peer's
## piece, and it waits before acting, so two overlapping calls would double-submit.
## Reads a card and puts it away, which is what a player does with one.
##
## Long enough to be past everything [code]--hud[/code] measures on a staged card
## (the veil is [constant UiMotion.REVEAL] and the checks run just after it), and
## well short of the clock the stage would otherwise run down — an AI seat's card
## sits for [constant MatchController.AI_CARD_BEAT], and a harness that left every
## one of them up was manufacturing overlaps nothing else could.
const CARD_READ := 3.0


func _read_card(card_id: StringName) -> void:
	if card_id == &"":
		return
	await get_tree().create_timer(CARD_READ).timeout
	var stage := get_tree().root.find_child("CardStage", true, false) as CardStage
	if stage != null and stage.is_showing():
		stage.dismiss()


## Presses Continue on a phase announcement, after a beat.
##
## Not instantly: the server holds a floor of [constant
## MatchController.HERALD_BEAT] before it starts counting answers, and an
## acknowledgement that arrived inside it would be testing that the barrier can be
## short-circuited rather than that it works.
func _ack_herald() -> void:
	if _controller == null:
		return
	await get_tree().create_timer(MatchController.HERALD_BEAT + 0.3).timeout
	if _controller != null and is_instance_valid(_controller):
		_say("  >> read the announcement")
		_controller.request_ack_herald()


func _play_turn() -> void:
	if _shot_mode or _acting:
		return
	if OS.get_cmdline_user_args().has("--no-play"):
		_say("  >> my turn, but I am unresponsive (never ending it)")
		return
	_acting = true
	await get_tree().create_timer(0.4).timeout
	_acting = false
	if _controller == null:
		return

	if _controller.is_choosing_locally():
		_say("  >> placing %s (option 1 of %d)" % [
			_controller.pending_def_id, _controller.pending_options.size()])
		_controller.request_confirm_placement()
		return
	if not _controller.can_act_locally() or _controller.has_pending_draft():
		return
	_take_pawn_action()


## One action's worth of a turn: work the satchel, pick anything up, open a door
## where the piece stands, else walk towards one, else give up the turn. Shared
## with --shot, which drives itself.
## Whether the local seat may take an ORDINARY turn action right now.
##
## Not the same as [method MatchController.can_act_locally], which only asks whose
## turn it is. A seat can be on the clock with budget in hand and still have
## exactly one legal move: place the room it just drafted, turn over one of the
## three cards in front of it, or throw the dice a card is waiting on. Every one of
## those is a question the server will refuse anything else until it is answered.
func _free_to_act() -> bool:
	if not _controller.can_act_locally() or _controller.has_pending_draft():
		return false
	if _controller.pending_pick_count > 0 \
			and Session.is_local_slot(_controller.pending_pick_slot):
		return false
	if _controller.owes_curse_locally():
		return false
	return not _controller.owes_roll_locally()


## Whether the turn menu is actually on screen — asked before --ui presses its
## buttons. The harness presses through `pressed`, which works with the panel
## hidden; but a verb chosen while the banner or a card still holds the menu
## down (see game_hud._render_pawn) is wiped by the very next render, exactly as
## if the player had never chosen it. A player has to wait until they can SEE
## the buttons, so the harness does too.
func _menu_on_screen() -> bool:
	var panel := get_tree().root.find_child("PawnPanel", true, false) as Control
	return panel != null and panel.is_visible_in_tree()


func _take_pawn_action() -> void:
	# The dungeon's dice. This seat's turn is already over and the whole table is
	# waiting on the throw, so it comes before everything — a harness that never
	# pressed this button is a match that never reaches round two.
	if _controller.owes_curse_locally():
		_say("  >> throwing the dungeon's dice against %d" % _controller.get_curses().threshold())
		_controller.request_curse_roll()
		return
	# Cards face down in front of this seat. Nothing else is legal until one is
	# turned over, and which one is a coin toss by construction.
	if _controller.pending_pick_count > 0 \
			and Session.is_local_slot(_controller.pending_pick_slot):
		var pick := randi() % _controller.pending_pick_count
		_say("  >> turning over card %d of %d" % [pick + 1, _controller.pending_pick_count])
		_controller.request_pick_card(pick)
		return
	# Dice owed on a card in front of this seat. Nothing else is legal until they
	# are thrown, so this is first and there is nothing to choose about it.
	if _controller.owes_roll_locally():
		_say("  >> rolling for the card")
		_controller.request_roll()
		return
	if _try_satchel():
		return
	# Something is in the room. Swung at before anything else, for the same reason
	# the agent does it — and because a harness that walked away from every monster
	# would drive every haunt to its doom clock and never once exercise a fight.
	var swings := _controller.attack_targets()
	if not swings.is_empty():
		_say("  >> swinging at foe %d" % swings[0])
		_controller.request_attack(swings[0])
		return
	# Somebody's leavings, underfoot. Costs an action and the item is already
	# known rather than a gamble, so it goes before exploring.
	if _controller.can_take():
		var here := _controller.floor_here()
		_say("  >> picking up %s" % here[0].display_name())
		_controller.request_take_item(here[0].item_uid)
		return

	var door_id := _controller.next_frontier_door_id()
	if door_id != -1:
		_say("  >> opening door %d" % door_id)
		_controller.request_open_door(door_id)
		return

	var targets := _controller.move_targets()
	if not targets.is_empty():
		var to := _walk_target(targets)
		_say("  >> moving to room %d (%d actions left)" % [
			to, _controller.active_actions_left()])
		_controller.request_move_pawn(to)
		return

	_say("  >> ending my turn")
	_controller.request_end_turn()


## Fires each satchel verb exactly once per process, then leaves the satchel
## alone. That is enough for a networked run to prove all four item facts cross
## the wire and replay identically on every peer — and doing them every turn
## instead would drown the run in hand-overs.
##
## Giving works because every piece starts on the entrance together: on the first
## turn there is always somebody to hand something to.
func _try_satchel() -> bool:
	var me := Session.local_slot_id()
	var mine := _controller.get_items().items_of(me)
	if mine.is_empty():
		return false

	if not _used_item:
		for item in mine:
			var def := item.def()
			if not item.can_be_used():
				continue
			if not ItemEffects.can_apply(def.effect, def.effect_args,
					_controller.effect_context(me)):
				continue
			_used_item = true
			_say("  >> using %s" % item.display_name())
			_controller.request_use_item(item.item_uid)
			return true

	if not _gave_item:
		var targets := _controller.give_targets()
		if not targets.is_empty():
			_gave_item = true
			_say("  >> handing %s to seat %d" % [mine[0].display_name(), targets[0]])
			_controller.request_give_item(mine[0].item_uid, targets[0])
			return true

	# Only once there is something to spare: putting down the only item would stop
	# the two verbs above ever running.
	if not _dropped_item and mine.size() >= 2:
		_dropped_item = true
		_say("  >> leaving %s on the floor" % mine[0].display_name())
		_controller.request_drop_item(mine[0].item_uid)
		return true
	return false


## Prefers a neighbour that still has a door to open. Without this the harness
## takes the first target every time and paces between two explored rooms, so a
## human peer never exercises the draft RPCs at all.
func _walk_target(targets: PackedInt32Array) -> int:
	for room_id in targets:
		for door in _controller.get_board().doors_of(room_id):
			if door.is_frontier():
				return room_id
	return targets[0]


func _dump() -> void:
	var rows: Array[String] = []
	for s in Session.slots:
		rows.append("%d:%s[%s]%s%s" % [
			s.slot_id, s.display_name, s.character_id,
			"AI" if s.is_ai() else "HUMAN", "/R" if s.is_ready else "/-",
		])
	_say("  seats=%d %s" % [Session.seat_count, rows])