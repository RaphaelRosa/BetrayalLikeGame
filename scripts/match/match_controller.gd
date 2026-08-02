## Server-authoritative turn loop and dungeon exploration. Lives at the fixed
## path [code]/root/Game/MatchController[/code] on every peer — identical node
## paths are what makes its RPCs resolve.
##
## The scoring is still a PLACEHOLDER. The shape is not, and it is the shape
## every future system should copy:
##
##   1. Clients never mutate state. They send intents ([code]_srv_*[/code]).
##   2. The server validates, mutates, then broadcasts facts ([code]_clt_*[/code]).
##   3. AI seats submit through the SAME server-side funnel as humans, so no
##      downstream code branches on human-vs-AI.
##   4. Nothing is sent until every peer confirms its scene is loaded.
##
## [b]The board is grown, not generated.[/b] Every peer starts from the same
## fixed entrance tile and applies the same ordered stream of placement facts.
## Nothing but room ids, origins and rotations ever crosses the wire, and the
## ORDER of those facts is part of the contract — they are all reliable RPCs on
## this one node, so the transport already guarantees it.
class_name MatchController
extends Node

signal turn_changed(slot_id: int, round_number: int)
signal turn_resolved(slot_id: int, points: int, text: String)
signal match_over(standings: Array)
signal log_line(text: String)

## A room was placed or a door was sealed: the board changed shape.
signal board_changed()
## A drafted room is waiting on the active seat to choose a placement.
signal draft_offered(def_id: StringName, option_count: int)
## The active seat is previewing a different one of the offered placements.
signal draft_choice_changed(index: int)
## The pending draft resolved, one way or another.
signal draft_cleared()

const ROUNDS_PER_MATCH := 3
## How long the results stay up before the server pulls everyone back to lobby.
const POST_GAME_SECONDS := 5.0

## Seat order for the whole match. Derived from [member Session.match_seed], so
## every peer computes the same array without a single packet.
var turn_order: Array[int] = []
var round_number: int = 0
var current_slot_id: int = -1
var scores: Dictionary[int, int] = {}
var is_running: bool = false

## Pending draft. Mirrored on every peer — the server broadcasts which room was
## drafted and every peer recomputes the legal placements for itself, because
## they all hold the same board. Only the choice needs to be told.
var pending_door_id: int = -1
var pending_def_id: StringName = &""
var pending_options: Array[RoomPlacement] = []
var pending_choice: int = 0

var _order_index: int = -1
var _awaiting_ai: bool = false
var _board: BoardGrid = null

# --- server-only ---
var _deck: RoomDeck = null
## Seat whose turn is being spent on the exploration currently in flight.
var _exploring_slot_id: int = -1
var _redrafts_used: int = 0

@onready var _ai_director: AIDirector = $AIDirector


func _ready() -> void:
	_derive_turn_order()
	for slot_id in turn_order:
		scores[slot_id] = 0

	# Connect BEFORE announcing. Session defers the barrier release by a frame,
	# but this peer may well be the last one the server was waiting on, so the
	# release can arrive almost immediately after we report in.
	Session.all_peers_in_scene.connect(_on_all_peers_in_scene, CONNECT_ONE_SHOT)
	Session.state_changed.connect(_on_session_state_changed)
	_ai_director.action_ready.connect(_on_ai_action_ready)

	log_line.emit("Loading… waiting for all %d players." % Session.seat_count)
	Session.notify_scene_ready()


## The board. Starts as the entrance tile alone — the same tile at the same spot
## in every match — and grows as doors are opened.
##
## Built lazily rather than in _ready(): child nodes run _ready() BEFORE their
## parent, so [BoardView] can ask for the board before this node has started.
func get_board() -> BoardGrid:
	if _board == null:
		_board = BoardGrid.create_starting_board()
	return _board


## Identical on every peer: same seed in, same order out.
func _derive_turn_order() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Session.match_seed
	var ids: Array[int] = []
	for i in Session.slots.size():
		ids.append(i)
	turn_order = NetConfig.deterministic_shuffle(ids, rng)


#region Local intent (called by the HUD)
# Every one of these funnels into the single _srv_submit_action wire entry, so
# there is exactly one untrusted door into this node no matter how many verbs
# the UI grows.

func can_act_locally() -> bool:
	return is_running and Session.is_local_slot(current_slot_id)


func has_pending_draft() -> bool:
	return pending_door_id != -1


## True while the local seat is the one being asked where to put a drafted room.
func is_choosing_locally() -> bool:
	return can_act_locally() and has_pending_draft()


func request_end_turn() -> void:
	_submit({"kind": "end_turn", "flavour": "ends the turn"})


func request_open_door(door_id: int) -> void:
	_submit({"kind": "explore", "door": door_id})


func request_choose_placement(index: int) -> void:
	_submit({"kind": "choose", "choice": index})


func request_confirm_placement() -> void:
	_submit({"kind": "place"})


func request_redraft() -> void:
	_submit({"kind": "redraft"})


## Frontier door the HUD offers to open. A placeholder for picking a door with a
## pawn: until pieces exist, the active seat explores the oldest open door.
func next_frontier_door_id() -> int:
	var open_doors := get_board().frontier_doors()
	return open_doors[0].door_id if not open_doors.is_empty() else -1


func _submit(action: Dictionary) -> void:
	if not can_act_locally():
		return
	if Net.is_server():
		_server_submit_action(Net.local_peer_id(), action)
	else:
		_srv_submit_action.rpc_id(NetConfig.HOST_PEER_ID, action)

#endregion


#region Server: the turn loop

func _on_all_peers_in_scene() -> void:
	is_running = true
	log_line.emit("All %d seats filled. Match seed %d." % [Session.seat_count, Session.match_seed])
	var board := get_board()
	log_line.emit("The party stands on %s. %d doors lead out." % [
		RoomCatalog.display_name(board.rooms[0].def_id), board.frontier_doors().size(),
	])
	if not Net.is_server():
		return
	_ai_director.rebuild(Session.match_seed)
	_server_begin_turn(0, 1)


func _server_begin_turn(order_index: int, round_no: int) -> void:
	if round_no > ROUNDS_PER_MATCH:
		_server_finish_match()
		return
	if Net.is_online():
		_clt_begin_turn.rpc(order_index, round_no)
	else:
		_clt_begin_turn(order_index, round_no)


## Wire entry for a client's turn action. Resolves ownership, then hands over to
## the same funnel the AI uses.
func _server_submit_action(peer_id: int, action: Dictionary) -> void:
	if not is_running:
		return
	var slot := Session.get_slot(current_slot_id)
	# Authority check: only the peer that owns the ACTIVE seat may act.
	if slot == null or slot.peer_id != peer_id:
		return
	_server_perform(current_slot_id, action)


## The ONE place a turn action is applied. Humans arrive here after their peer id
## was checked; AI seats arrive here directly. Nothing below this line knows the
## difference.
func _server_perform(slot_id: int, action: Dictionary) -> void:
	match String(action.get("kind", "")):
		"explore":
			_server_open_door(slot_id, int(action.get("door", -1)))
		"choose":
			_server_choose_placement(slot_id, int(action.get("choice", 0)))
		"place":
			_server_confirm_placement(slot_id, int(action.get("choice", -1)))
		"redraft":
			_server_redraft(slot_id)
		_:
			if has_pending_draft():
				return # Finish placing the drafted room first.
			_server_resolve_action(slot_id, action)


## The one place a turn is applied — humans and AI both arrive here.
func _server_resolve_action(slot_id: int, action: Dictionary) -> void:
	if not is_running or slot_id != current_slot_id:
		return
	_awaiting_ai = false
	_exploring_slot_id = -1
	_ai_director.cancel()

	# Placeholder scoring, derived from the seed so a replay matches exactly.
	var points := ((Session.match_seed + round_number * 13 + slot_id * 7) % 5) + 1
	var flavour := String(action.get("flavour", "acts"))
	if Net.is_online():
		_clt_resolve_turn.rpc(slot_id, points, flavour)
	else:
		_clt_resolve_turn(slot_id, points, flavour)

	var next_index := _order_index + 1
	var next_round := round_number
	if next_index >= turn_order.size():
		next_index = 0
		next_round += 1
	_server_begin_turn(next_index, next_round)


func _server_finish_match() -> void:
	is_running = false
	_ai_director.cancel()
	var standings := _build_standings()
	if Net.is_online():
		_clt_match_over.rpc(standings)
	else:
		_clt_match_over(standings)

	Session.server_end_match()
	await get_tree().create_timer(POST_GAME_SECONDS).timeout
	if is_inside_tree():
		Session.server_return_to_lobby()

#endregion


#region Server: exploration and the draft
# Opening a door IS the seat's turn. It resolves when the drafted room is placed
# (or when the door turns out to be a dead end), not when the door is opened.

func _server_open_door(slot_id: int, door_id: int) -> void:
	if has_pending_draft():
		return
	var door := get_board().get_door(door_id)
	if door == null or not door.is_frontier():
		return
	_exploring_slot_id = slot_id
	_redrafts_used = 0
	_server_offer_from_deck(door_id)


## Draws until something can actually be placed here. Three outcomes, and the
## player is only ever asked about the third:
##   nothing in the deck fits  -> the door is a dead end, seal it
##   exactly one way to place  -> no decision to make, place it
##   several ways              -> offer the choice
func _server_offer_from_deck(door_id: int) -> void:
	var offer := _server_deck().next_offer(get_board(), door_id)
	var options: Array[RoomPlacement] = offer["options"]
	if options.is_empty():
		_broadcast_seal(door_id)
	elif options.size() == 1:
		_broadcast_place(door_id, options[0])
	else:
		_broadcast_offer(door_id, offer["def_id"])


func _server_choose_placement(slot_id: int, index: int) -> void:
	if not has_pending_draft() or slot_id != _exploring_slot_id:
		return
	if index < 0 or index >= pending_options.size() or index == pending_choice:
		return
	if Net.is_online():
		_clt_set_choice.rpc(index)
	else:
		_clt_set_choice(index)


## [param index] of -1 means "whatever is currently previewed", which is what a
## human clicking Place sends. An AI names its pick outright in the same action,
## sparing it a round trip through the preview it cannot see anyway.
func _server_confirm_placement(slot_id: int, index: int = -1) -> void:
	if not has_pending_draft() or slot_id != _exploring_slot_id:
		return
	var chosen := pending_choice if index < 0 else index
	if chosen < 0 or chosen >= pending_options.size():
		return
	_broadcast_place(pending_door_id, pending_options[chosen])


## Rejecting sends the room to the BOTTOM of the deck, not out of the game: the
## board keeps changing shape, so it may fit somewhere else later.
func _server_redraft(slot_id: int) -> void:
	if not has_pending_draft() or slot_id != _exploring_slot_id:
		return
	var door_id := pending_door_id
	_redrafts_used += 1
	_server_deck().bottom(pending_def_id)
	_server_offer_from_deck(door_id)


## An exploration finished. It cost the seat its turn, so end it now — but only
## if that seat is still the one on the clock (a drop could have moved things on).
func _server_finish_exploration(flavour: String) -> void:
	if not Net.is_server() or _exploring_slot_id == -1:
		return
	if _exploring_slot_id != current_slot_id:
		_exploring_slot_id = -1
		return
	_server_resolve_action(current_slot_id, {"flavour": flavour})


func _server_deck() -> RoomDeck:
	if _deck == null:
		_deck = RoomDeck.build(Session.match_seed)
	return _deck


func _broadcast_offer(door_id: int, def_id: StringName) -> void:
	if Net.is_online():
		_clt_offer_draft.rpc(door_id, String(def_id))
	else:
		_clt_offer_draft(door_id, String(def_id))


func _broadcast_place(door_id: int, placement: RoomPlacement) -> void:
	if Net.is_online():
		_clt_place_room.rpc(door_id, String(placement.def_id), placement.origin, placement.rotation)
	else:
		_clt_place_room(door_id, String(placement.def_id), placement.origin, placement.rotation)


func _broadcast_seal(door_id: int) -> void:
	if Net.is_online():
		_clt_seal_door.rpc(door_id)
	else:
		_clt_seal_door(door_id)

#endregion


#region Server: AI

## A seat may flip to AI mid-turn when its human drops. If that seat is the one
## we are waiting on, hand it to the director instead of stalling forever.
func _on_session_state_changed() -> void:
	if not Net.is_server() or not is_running or _awaiting_ai:
		return
	var slot := Session.get_slot(current_slot_id)
	if slot != null and slot.is_ai():
		_ai_director.ensure_agent(slot.slot_id, Session.match_seed)
		_server_request_ai_turn(slot.slot_id)


func _server_request_ai_turn(slot_id: int) -> void:
	_awaiting_ai = true
	var board := get_board()
	var frontier := PackedInt32Array()
	for door in board.frontier_doors():
		frontier.append(door.door_id)
	_ai_director.request_turn(slot_id, {
		"round": round_number,
		"scores": scores.duplicate(),
		"turn_order": turn_order.duplicate(),
		"frontier_doors": frontier,
		"pending_options": pending_options.size() if has_pending_draft() else 0,
		"pending_room": String(pending_def_id),
		"redrafts_used": _redrafts_used,
	})


func _on_ai_action_ready(slot_id: int, action: Dictionary) -> void:
	if not Net.is_server():
		return
	var slot := Session.get_slot(slot_id)
	if slot == null or not slot.is_ai():
		return # A human dropped into this seat while the agent was thinking.
	_awaiting_ai = false
	_server_perform(slot_id, action)


## Ask the agent again once a draft lands in front of an AI seat: choosing a
## placement is a second decision, made through the same funnel as the first.
func _server_ask_ai_to_place() -> void:
	if not Net.is_server() or not has_pending_draft():
		return
	var slot := Session.get_slot(_exploring_slot_id)
	if slot != null and slot.is_ai():
		_server_request_ai_turn(slot.slot_id)

#endregion


#region RPCs

@rpc("any_peer", "call_remote", "reliable")
func _srv_submit_action(action: Dictionary) -> void:
	if not Net.is_server():
		return
	_server_submit_action(multiplayer.get_remote_sender_id(), action)


@rpc("authority", "call_local", "reliable")
func _clt_begin_turn(order_index: int, round_no: int) -> void:
	_order_index = order_index
	round_number = round_no
	current_slot_id = turn_order[order_index]
	_awaiting_ai = false
	turn_changed.emit(current_slot_id, round_number)

	if not Net.is_server():
		return
	var slot := Session.get_slot(current_slot_id)
	if slot != null and slot.is_ai():
		_server_request_ai_turn(current_slot_id)


@rpc("authority", "call_local", "reliable")
func _clt_resolve_turn(slot_id: int, points: int, flavour: String) -> void:
	scores[slot_id] = int(scores.get(slot_id, 0)) + points
	var slot := Session.get_slot(slot_id)
	var who := slot.display_name if slot != null else "Seat %d" % slot_id
	turn_resolved.emit(slot_id, points, flavour)
	log_line.emit("%s %s. (+%d)" % [who, flavour, points])


## A room was drafted and there is more than one way to place it. Every peer
## recomputes the options from its own board — identical input, identical list —
## so the wire only carries which room it is.
@rpc("authority", "call_local", "reliable")
func _clt_offer_draft(door_id: int, def_id: String) -> void:
	pending_door_id = door_id
	pending_def_id = StringName(def_id)
	pending_options = get_board().legal_placements(door_id, RoomCatalog.get_def(pending_def_id))
	pending_choice = 0
	log_line.emit("Drafted %s — %d ways to fit it." % [
		RoomCatalog.display_name(pending_def_id), pending_options.size(),
	])
	draft_offered.emit(pending_def_id, pending_options.size())
	if Net.is_server():
		_server_ask_ai_to_place()


@rpc("authority", "call_local", "reliable")
func _clt_set_choice(index: int) -> void:
	pending_choice = index
	draft_choice_changed.emit(index)


@rpc("authority", "call_local", "reliable")
func _clt_place_room(door_id: int, def_id: String, origin: Vector2i, rotation: int) -> void:
	var description := _door_description(door_id)
	var room := get_board().place(RoomCatalog.get_def(StringName(def_id)), origin, rotation)
	_clear_pending()
	if room == null:
		# The server only ever broadcasts placements it just validated, so this
		# means this peer's board is not the server's. Say so loudly, but still
		# release the turn: a desynced board is a bug, a hung match is worse.
		push_error("MatchController: rejected placement of %s at %s — board has diverged" % [
			def_id, origin])
	else:
		board_changed.emit()
		log_line.emit("%s opens onto %s." % [
			description, RoomCatalog.display_name(room.def_id),
		])
	if Net.is_server():
		_server_finish_exploration("opens the way to %s" % RoomCatalog.display_name(StringName(def_id)))


@rpc("authority", "call_local", "reliable")
func _clt_seal_door(door_id: int) -> void:
	var description := _door_description(door_id)
	get_board().seal_door(door_id)
	_clear_pending()
	board_changed.emit()
	log_line.emit("%s is bricked up — nothing fits behind it." % description)
	if Net.is_server():
		_server_finish_exploration("finds only rubble")


@rpc("authority", "call_local", "reliable")
func _clt_match_over(standings: Array) -> void:
	is_running = false
	current_slot_id = -1
	_clear_pending()
	match_over.emit(standings)
	log_line.emit("Match over. Returning to the lobby…")

#endregion


func _clear_pending() -> void:
	if not has_pending_draft():
		return
	pending_door_id = -1
	pending_def_id = &""
	pending_options = []
	pending_choice = 0
	draft_cleared.emit()


func _door_description(door_id: int) -> String:
	var door := get_board().get_door(door_id)
	if door == null:
		return "A door"
	var room := get_board().get_room(door.room_id)
	var where := RoomCatalog.display_name(room.def_id) if room != null else "the dungeon"
	return "The %s door of %s" % [BoardConfig.direction_name(door.dir), where]


func _build_standings() -> Array:
	var rows: Array = []
	for slot in Session.slots:
		rows.append({
			"slot": slot.slot_id,
			"name": slot.display_name,
			"score": int(scores.get(slot.slot_id, 0)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["score"]) > int(b["score"]))
	return rows
