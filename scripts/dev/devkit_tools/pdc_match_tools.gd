extends RefCounted
## PDC-specific devkit tools. This is where game vocabulary lives — the addon
## under addons/godot_devkit/ never names a game type. Wired in through the
## `devkit/registration_scripts` project setting.
##
## Every mutation goes through the same request_* funnel the HUD and the AI
## use (CLAUDE.md rule 1 by construction): the devkit is a CLIENT of the
## match, never a second authority. The lobby ritual mirrors
## smoke_test._run_solo(); the controller discovery mirrors _attach_controller.

const DevkitTool := preload("res://addons/godot_devkit/core/devkit_tool.gd")

const START_TIMEOUT_SECONDS := 30.0

## submit_action kinds -> how they land on MatchController. Kept in one table
## so the tool's schema description and the dispatch cannot disagree.
const ACTION_KINDS := [
	"end_turn", "move", "explore", "pick_card", "curse_roll", "roll",
	"use", "give", "drop", "take", "attack", "choose", "place", "ack_herald",
]


static func register(registry: RefCounted, runtime: Node) -> void:
	registry.register_toolset("match",
		"Drive a PDC match: lobby, turn actions through the server funnel, and full state readback.")

	registry.register(DevkitTool.create("start_solo_match",
		"Open a solo lobby (AI fills the other seats), ready up and start. Waits until the match scene is running.")
		.in_toolset("match")
		.arg("seats", TYPE_INT, "seats at the table, 3..6", {"default": 3})
		.arg("player_name", TYPE_STRING, "name for the human seat", {"default": "Devkit"})
		.with_handler(func(seats: int, player_name: String) -> Dictionary:
			if Session.phase != Session.Phase.MENU:
				return {"error": "phase is %d, not MENU — leave the current match first" % Session.phase}
			Flow.play_solo(player_name)
			await runtime.get_tree().process_frame
			Session.request_set_seat_count(clampi(seats, 3, 6))
			await runtime.get_tree().process_frame
			Session.request_set_ready(true)
			await runtime.get_tree().process_frame
			if not Session.can_start_match():
				return {"error": "lobby refused to start (can_start_match false)"}
			Session.request_start_match()
			var deadline := Time.get_ticks_msec() + int(START_TIMEOUT_SECONDS * 1000.0)
			while Time.get_ticks_msec() < deadline:
				await runtime.get_tree().process_frame
				if Session.phase == Session.Phase.IN_GAME and _controller(runtime) != null:
					return {
						"phase": "IN_GAME",
						"seats": Session.seat_count,
						"match_seed": Session.match_seed,
						"local_slot_id": Session.local_slot_id(),
					}
			return {"error": "match did not reach IN_GAME within %.0fs" % START_TIMEOUT_SECONDS}))

	registry.register(DevkitTool.create("get_match_state",
		"Full mirrored match state: session, turn, board rooms/doors, pawns, what the local seat may legally do.")
		.in_toolset("match")
		.with_handler(func() -> Dictionary:
			return _match_state(runtime)))

	registry.register(DevkitTool.create("wait_for",
		"Block (up to timeout_seconds) until a match condition holds: my_turn, pick_pending, draft_pending, roll_owed, curse_owed, match_over, phase:<n>. Saves poll round-trips across the server's pacing beats.")
		.in_toolset("match")
		.arg("condition", TYPE_STRING, "one of the conditions above")
		.arg("timeout_seconds", TYPE_FLOAT, "give up after this long", {"default": 20.0})
		.with_handler(func(condition: String, timeout_seconds: float) -> Dictionary:
			var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
			while Time.get_ticks_msec() < deadline:
				var verdict := _condition_holds(runtime, condition)
				if verdict.get("error", "") != "":
					return verdict
				if verdict.holds:
					return {"condition": condition, "held": true, "state": _match_state(runtime)}
				await runtime.get_tree().process_frame
			return {"condition": condition, "held": false, "timed_out": true}))

	registry.register(DevkitTool.create("submit_action",
		"Submit one turn action through the server funnel. Kinds: %s. args by kind: move{room}, explore{door}, pick_card{index}, use/give/drop/take{item, give also to}, attack{foe}, choose{choice}." % ", ".join(ACTION_KINDS))
		.in_toolset("match")
		.arg("kind", TYPE_STRING, "one of: %s" % ", ".join(ACTION_KINDS))
		.arg("args", TYPE_DICTIONARY, "kind-specific arguments", {"default": {}})
		.with_handler(func(kind: String, args: Dictionary) -> Dictionary:
			return _submit(runtime, kind, args)))


static func _controller(runtime: Node) -> Node:
	return runtime.get_tree().root.get_node_or_null("Game/MatchController")


static func _condition_holds(runtime: Node, condition: String) -> Dictionary:
	if condition.begins_with("phase:"):
		return {"holds": Session.phase == int(condition.substr(6))}
	if condition == "match_over":
		return {"holds": Session.phase != Session.Phase.IN_GAME}
	var controller := _controller(runtime)
	if controller == null:
		return {"holds": false} if condition != "my_turn" else {"error": "no MatchController — is a match running?", "holds": false}
	match condition:
		"my_turn":
			return {"holds": controller.can_act_locally()}
		"pick_pending":
			return {"holds": controller.can_act_locally() and controller.pending_pick_count > 0}
		"draft_pending":
			return {"holds": controller.is_choosing_locally()}
		"roll_owed":
			return {"holds": controller.owes_roll() == Session.local_slot_id()}
		"curse_owed":
			return {"holds": controller.owed_curse_slot == Session.local_slot_id()}
		_:
			return {"error": "unknown condition '%s'" % condition, "holds": false}


## JSON keys must be strings; the sim keys everything off int slot ids.
static func _string_keyed(source: Dictionary) -> Dictionary:
	var out := {}
	for key in source:
		out[str(key)] = source[key]
	return out


static func _submit(runtime: Node, kind: String, args: Dictionary) -> Dictionary:
	var controller := _controller(runtime)
	if controller == null:
		return {"error": "no MatchController — is a match running?"}
	if kind != "ack_herald" and not controller.can_act_locally():
		return {"error": "local seat cannot act now (turn=%d, open=%s)" % [
			controller.current_slot_id, controller._turn_open]}
	match kind:
		"end_turn": controller.request_end_turn()
		"move": controller.request_move_pawn(int(args.get("room", -1)))
		"explore": controller.request_open_door(int(args.get("door", -1)))
		"pick_card": controller.request_pick_card(int(args.get("index", 0)))
		"curse_roll": controller.request_curse_roll()
		"roll": controller.request_roll()
		"use": controller.request_use_item(int(args.get("item", -1)))
		"give": controller.request_give_item(int(args.get("item", -1)), int(args.get("to", -1)))
		"drop": controller.request_drop_item(int(args.get("item", -1)))
		"take": controller.request_take_item(int(args.get("item", -1)))
		"attack": controller.request_attack(int(args.get("foe", -1)))
		"choose": controller.request_choose_placement(int(args.get("choice", 0)))
		"place": controller.request_confirm_placement()
		"ack_herald": controller.request_ack_herald()
		_:
			return {"error": "unknown kind '%s'; valid: %s" % [kind, ", ".join(ACTION_KINDS)]}
	return {"submitted": kind, "note": "intents are validated server-side; read get_match_state to see what actually happened"}


static func _match_state(runtime: Node) -> Dictionary:
	var out := {
		"phase": Session.phase,
		"seat_count": Session.seat_count,
		"local_slot_id": Session.local_slot_id(),
		"slots": [],
	}
	for slot in Session.slots:
		out.slots.append({
			"slot_id": slot.slot_id,
			"name": slot.display_name,
			"is_ai": slot.is_ai(),
			"character": String(slot.character_id),
		})
	var controller := _controller(runtime)
	if controller == null:
		return out
	var board: BoardGrid = controller.get_board()
	var pawns: PawnRoster = controller.get_pawns()
	out["turn"] = {
		"round": controller.round_number,
		"current_slot_id": controller.current_slot_id,
		"can_act_locally": controller.can_act_locally(),
		"dungeon_turn": controller.dungeon_turn,
		"pending_draft": controller.has_pending_draft(),
		"is_choosing_locally": controller.is_choosing_locally(),
		"pending_pick_count": controller.pending_pick_count,
		"owed_roll_slot": controller.owes_roll(),
		"owed_curse_slot": controller.owed_curse_slot,
		"scores": _string_keyed(controller.scores),
	}
	if board != null:
		var rooms := []
		for room_id in board.room_count():
			var room: DungeonRoom = board.get_room(room_id)
			rooms.append({
				"room_id": room_id,
				"def_id": String(room.def_id),
				"neighbours": Array(board.neighbours(room_id)),
			})
		out["board"] = {"rooms": rooms, "frontier_doors": board.frontier_doors().size()}
	if pawns != null:
		var pieces := []
		for slot in Session.slots:
			pieces.append({
				"slot_id": slot.slot_id,
				"room_id": pawns.room_of(slot.slot_id),
				"actions_left": pawns.actions_left(slot.slot_id),
				"dead": pawns.is_dead(slot.slot_id),
			})
		out["pawns"] = pieces
	if controller.can_act_locally():
		var doors := []
		for door in controller.doors_here():
			doors.append({"door_id": door.door_id, "state": door.state, "desc": door.describe()})
		out["legal"] = {
			"move_targets": Array(controller.move_targets()),
			"doors_here": doors,
		}
	return out
