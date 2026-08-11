## Autoload: [code]Session[/code] — the authoritative match session.
##
## Owns the seats, the lobby/game phase, and the match seed. The server is
## the single source of truth; clients hold a read-only mirror and may only ask
## for changes via [code]request_*[/code] methods.
##
## RPC naming convention used across this project:
##   [code]_srv_*[/code]  client -> server intent. `@rpc("any_peer")`, ALWAYS
##                        re-validates the sender. Never trust the arguments.
##   [code]_clt_*[/code]  server -> client fact. `@rpc("authority", "call_local")`,
##                        so the host runs the exact same handler as everyone else.
##
## Replication strategy: the whole session is ~6 small dictionaries, so every
## change ships a full snapshot. No deltas, no [MultiplayerSynchronizer], no
## partial-update ordering bugs. Per-frame gameplay state later on should use
## [MultiplayerSynchronizer] instead — this pattern is for turn-scale data.
##
## NOTE: no [code]class_name[/code] — it would collide with the autoload name.
extends Node

## Any seat data, the phase, or the seed changed. UI should just re-render.
signal state_changed()
## The phase changed. [code]Flow[/code] listens to this to swap scenes.
signal phase_changed(phase: Phase)
## Client only: the host refused our connection (match full, etc).
signal join_rejected(reason: String)
## Server declared that every peer has finished loading the current scene.
## Match logic must wait for this before sending any scene-scoped RPC.
signal all_peers_in_scene()

enum Phase {
	MENU,     ## No session. Main menu.
	LOBBY,    ## Seats, character picking, readiness.
	IN_GAME,  ## A match is running.
	POST_GAME, ## Results are shown; server will bounce back to LOBBY.
}

## Read-only outside this script. Always index by [member PlayerSlot.slot_id].
## Do NOT cache [PlayerSlot] references: applying a snapshot rebuilds them.
## Invariant: [code]slots.size() == seat_count[/code] on every peer.
var slots: Array[PlayerSlot] = []

## How many seats this table has, [constant NetConfig.MIN_PLAYERS] to
## [constant NetConfig.MAX_PLAYERS]. Only the lobby owner can change it, and
## only while in [constant Phase.LOBBY].
var seat_count: int = NetConfig.DEFAULT_PLAYERS

var phase: Phase = Phase.MENU

## Shared RNG seed for the match. Every peer derives identical procedural
## content and turn order from it, so the wire only ever carries this one int.
var match_seed: int = 0

## Name this player typed at the main menu. Local-only, sent in the hello.
var local_player_name: String = "Player"

# --- server-only bookkeeping ---
var _peers_in_scene: Dictionary[int, bool] = {}
var _seated_peers: Dictionary[int, bool] = {}
## Latches once the barrier has been announced, so a mid-match drop-in reporting
## its scene does not re-fire the "everyone is loaded" broadcast.
var _scene_barrier_released: bool = false

## The last phase we actually announced via [signal phase_changed].
##
## This exists because the server writes [member phase] directly and only THEN
## broadcasts. Diffing the incoming snapshot against [member phase] would
## therefore find no change on the host, and the host would never swap scenes.
## Diff against what was last announced instead — correct on every peer.
var _notified_phase: Phase = Phase.MENU


func _ready() -> void:
	# Net is declared before Session in the autoload list, so it already exists.
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.client_connected.connect(_on_client_connected)
	Net.client_connect_failed.connect(_on_client_connect_failed)
	Net.client_disconnected.connect(_on_client_disconnected)


#region Queries (safe on every peer)

func get_slot(slot_id: int) -> PlayerSlot:
	if slot_id < 0 or slot_id >= slots.size():
		return null
	return slots[slot_id]


func get_slot_for_peer(peer_id: int) -> PlayerSlot:
	for slot in slots:
		if slot.peer_id == peer_id and slot.is_human():
			return slot
	return null


## The seat this client is sitting in, or null before seating completes.
func local_slot() -> PlayerSlot:
	return get_slot_for_peer(Net.local_peer_id())


func local_slot_id() -> int:
	var slot := local_slot()
	return slot.slot_id if slot != null else -1


func is_local_slot(slot_id: int) -> bool:
	return slot_id >= 0 and slot_id == local_slot_id()


func human_slots() -> Array[PlayerSlot]:
	var humans: Array[PlayerSlot] = []
	for slot in slots:
		if slot.is_human():
			humans.append(slot)
	return humans


func taken_characters(excluding_slot_id: int = -1) -> Array[StringName]:
	var taken: Array[StringName] = []
	for slot in slots:
		if slot.slot_id != excluding_slot_id and slot.character_id != &"":
			taken.append(slot.character_id)
	return taken


## Whether the host may start.
##
## Only HUMAN seats are asked for a character. An AI seat is deliberately holding
## none in the lobby — it is dealt one out of whatever is left the instant the
## match begins ([method _server_assign_missing_characters]) — so requiring one
## here would mean no match could ever start.
func can_start_match() -> bool:
	if phase != Phase.LOBBY or slots.size() != seat_count:
		return false
	for slot in slots:
		if not slot.is_human():
			continue
		if slot.character_id == &"" or not slot.is_ready:
			return false
	return true

#endregion


#region Client intents — call these from UI on ANY peer

func request_set_character(character_id: StringName) -> void:
	if Net.is_server():
		_server_set_character(Net.local_peer_id(), character_id)
	else:
		_srv_set_character.rpc_id(NetConfig.HOST_PEER_ID, String(character_id))


func request_set_ready(ready: bool) -> void:
	if Net.is_server():
		_server_set_ready(Net.local_peer_id(), ready)
	else:
		_srv_set_ready.rpc_id(NetConfig.HOST_PEER_ID, ready)


## Host only — resize the table. Clients may call it; the server drops it.
func request_set_seat_count(count: int) -> void:
	if Net.is_server():
		_server_set_seat_count(Net.local_peer_id(), count)
	else:
		_srv_set_seat_count.rpc_id(NetConfig.HOST_PEER_ID, count)


## Host only in practice — the server re-checks anyway.
func request_start_match() -> void:
	if Net.is_server():
		_server_start_match(Net.local_peer_id())
	else:
		_srv_start_match.rpc_id(NetConfig.HOST_PEER_ID)


## Called by every peer once its gameplay scene finished loading. Until every
## seated human has reported in, the server must not send scene-scoped RPCs —
## the target node would not exist yet on late peers and Godot would drop the
## call with an error.
func notify_scene_ready() -> void:
	if Net.is_server():
		_server_mark_in_scene(Net.local_peer_id())
	else:
		_srv_scene_ready.rpc_id(NetConfig.HOST_PEER_ID)


## Leave whatever we are in and return to the main menu. On the host this ends
## the session for everyone.
func leave() -> void:
	Net.shutdown()
	_reset_to_menu()

#endregion


#region Server: session lifecycle

## Create the table. Called on the host right after [method Net.host] or
## [method Net.start_solo] succeeded.
func server_open_lobby(host_name: String, requested_seats: int = NetConfig.DEFAULT_PLAYERS) -> void:
	if not Net.is_server():
		push_error("Session: server_open_lobby called on a client")
		return
	local_player_name = host_name
	seat_count = clampi(requested_seats, NetConfig.MIN_PLAYERS, NetConfig.MAX_PLAYERS)
	_seated_peers.clear()
	_peers_in_scene.clear()
	_scene_barrier_released = false
	slots.clear()

	for i in seat_count:
		var slot := PlayerSlot.new()
		slot.slot_id = i
		_make_ai(slot)
		slots.append(slot)

	# Seat 0 is always the host.
	slots[0].peer_id = NetConfig.HOST_PEER_ID
	slots[0].display_name = host_name
	slots[0].is_ready = false
	_seated_peers[NetConfig.HOST_PEER_ID] = true

	# The host gets one because the host is a human. Every other seat is an AI and
	# is deliberately left empty-handed until the match starts — see
	# [method _server_deal_character].
	_server_deal_character(slots[0])
	phase = Phase.LOBBY
	_server_broadcast()


func server_return_to_lobby() -> void:
	if not Net.is_server():
		return
	for slot in slots:
		# A human's character carries over between matches; readiness does not.
		slot.is_ready = slot.is_ai()
	_server_release_ai_characters()
	phase = Phase.LOBBY
	_peers_in_scene.clear()
	_scene_barrier_released = false
	_server_broadcast()


func server_end_match() -> void:
	if not Net.is_server():
		return
	phase = Phase.POST_GAME
	_server_broadcast()

#endregion


#region Server: seat management

func _make_ai(slot: PlayerSlot) -> void:
	slot.peer_id = NetConfig.AI_PEER_ID
	slot.display_name = "CPU %d" % (slot.slot_id + 1)
	slot.is_ready = true


func _find_free_seat() -> PlayerSlot:
	# Lowest AI seat wins, so seat order stays stable and predictable.
	for slot in slots:
		if slot.is_ai():
			return slot
	return null


## Hands every seat still without a character one of whatever is left.
##
## [b]Called at the START of a match and nowhere else.[/b] An AI seat holds no
## character for the whole of the lobby, on purpose: seats are filled by AI by
## default and there are only eight characters, so a table of six that assigned on
## sight would have locked five of them away from the humans who had not arrived
## yet. A player must never be told they cannot be The Warden because nobody is
## sitting in seat four.
##
## Humans are served first regardless, since by here every human already has one
## — see [method can_start_match], which will not let a match begin otherwise.
func _server_assign_missing_characters() -> void:
	for slot in slots:
		_server_deal_character(slot)


## Gives one seat a character out of whatever nobody is holding.
##
## Cannot fail in practice: [code]Catalog[/code] is validated to hold at least
## [constant NetConfig.MAX_PLAYERS] characters and a table is never larger than
## that, so there is always one left for the seat being dealt to.
##
## Dealt to a HUMAN the moment it sits down, and to an AI only when the match
## starts. That asymmetry is the rule — a player is never made to wait behind an
## empty seat for a character.
func _server_deal_character(slot: PlayerSlot) -> void:
	if slot.character_id != &"":
		return
	var free := Catalog.all_ids().filter(
		func(id: StringName) -> bool: return not taken_characters().has(id)
	)
	if free.is_empty():
		push_error("Session: character catalog is smaller than NetConfig.MAX_PLAYERS")
		return
	slot.character_id = free[RandomNumberGenerator.new().randi_range(0, free.size() - 1)]


## Takes back every character no human is holding.
##
## Run whenever the lobby is (re)entered. A character an AI ended the last match
## with belongs to nobody now, and leaving it claimed would shrink the pool a
## little more after every match until a returning player could not pick at all.
func _server_release_ai_characters() -> void:
	for slot in slots:
		if slot.is_ai():
			slot.character_id = &""


func _on_peer_joined(_peer_id: int) -> void:
	# Intentionally empty. A peer is seated only once it sends its hello, which
	# carries the display name and lets us reject cleanly before it exists to
	# the rest of the game.
	pass


func _on_peer_left(peer_id: int) -> void:
	if not Net.is_server():
		return
	_seated_peers.erase(peer_id)
	_peers_in_scene.erase(peer_id)
	var slot := get_slot_for_peer(peer_id)
	if slot != null:
		# Drop-out: an AI takes the seat over, so the table always seats exactly
		# seat_count players, mid-match included.
		#
		# Whether the character goes with it depends on where we are, and the two
		# answers are opposites for good reasons. MID-MATCH the seat MUST keep it:
		# there is a pawn on the board built from it, with wounds and a satchel, and
		# it belongs to the seat rather than to whoever was driving it. In the LOBBY
		# there is no pawn, and holding a character for a player who has left would
		# lock it away from the next one to arrive.
		var character := slot.character_id
		_make_ai(slot)
		slot.character_id = character if phase != Phase.LOBBY else &""
		_server_broadcast()
	# A departure can complete a pending scene-load barrier.
	_server_check_scene_barrier()


func _on_client_connected() -> void:
	# We reached the host. Introduce ourselves; seating happens server-side.
	_srv_hello.rpc_id(NetConfig.HOST_PEER_ID, local_player_name)


func _on_client_connect_failed() -> void:
	join_rejected.emit("Could not reach the host.")
	_reset_to_menu()


func _on_client_disconnected() -> void:
	_reset_to_menu()


func _reset_to_menu() -> void:
	slots.clear()
	_seated_peers.clear()
	_peers_in_scene.clear()
	_scene_barrier_released = false
	match_seed = 0
	seat_count = NetConfig.DEFAULT_PLAYERS
	var changed := _notified_phase != Phase.MENU
	phase = Phase.MENU
	_notified_phase = Phase.MENU
	state_changed.emit()
	if changed:
		phase_changed.emit(phase)

#endregion


#region Server: validated intent handlers
# Every handler below takes an already-resolved peer_id. They are the ONLY place
# session state is mutated, which is what makes "trust nothing from the wire"
# auditable: validate here, mutate here, broadcast here.

func _server_seat_peer(peer_id: int, requested_name: String) -> void:
	if _seated_peers.has(peer_id):
		return # Duplicate hello; ignore.
	if phase == Phase.MENU:
		_server_reject(peer_id, "Host is not in a session.")
		return

	var slot := _find_free_seat()
	if slot == null:
		# Every seat holds a human. The table only grows if the host resizes it.
		_server_reject(peer_id, tr("Match is full (%d/%d players).") % [seat_count, seat_count])
		return

	# Taking over an AI keeps whatever it was holding — which mid-match is the
	# character its pawn is already built from, and in the lobby is nothing at all,
	# because AI seats do not claim one until a match starts. So a player arriving
	# in a lobby always has the whole remaining pool to choose from.
	var character := slot.character_id
	slot.peer_id = peer_id
	slot.display_name = _sanitize_name(requested_name, slot.slot_id)
	slot.character_id = character
	slot.is_ready = false
	_seated_peers[peer_id] = true

	# A human always arrives holding something. Mid-match the seat already has one
	# (its pawn is built from it); in the lobby it has none, and dealing one here
	# means a player can ready up the moment they sit down rather than being
	# stopped by a form they did not know they had to fill in.
	_server_deal_character(slot)

	if phase == Phase.IN_GAME:
		# Mid-match drop-in: the newcomer must confirm its scene like everyone
		# else, but the turn loop is already running and does not wait for it.
		slot.is_ready = true

	_server_broadcast()


func _server_set_character(peer_id: int, character_id: StringName) -> void:
	if phase != Phase.LOBBY:
		return
	var slot := get_slot_for_peer(peer_id)
	if slot == null:
		return
	if not Catalog.has_character(character_id):
		return
	if taken_characters(slot.slot_id).has(character_id):
		return # Characters are unique per match.
	slot.character_id = character_id
	slot.is_ready = false # Changing your pick un-readies you.
	_server_broadcast()


func _server_set_ready(peer_id: int, ready: bool) -> void:
	if phase != Phase.LOBBY:
		return
	var slot := get_slot_for_peer(peer_id)
	if slot == null or slot.character_id == &"":
		return
	slot.is_ready = ready
	_server_broadcast()


## Resizing is a lobby-only operation and must preserve the "every human keeps a
## seat" guarantee. Growing just appends AI seats; shrinking relocates any human
## sitting in a doomed seat down into a free one, and is refused outright if
## there are more humans than the requested table size.
func _server_set_seat_count(peer_id: int, count: int) -> void:
	if peer_id != NetConfig.HOST_PEER_ID:
		return # Only the lobby owner sets the table size.
	if phase != Phase.LOBBY:
		return
	count = clampi(count, NetConfig.MIN_PLAYERS, NetConfig.MAX_PLAYERS)
	if count == slots.size():
		return

	if count > slots.size():
		_server_grow_table(count)
	elif not _server_shrink_table(count):
		return # Too many humans seated; leave the table untouched.

	seat_count = count
	# Resizing adds and removes AI seats, and an AI seat holds no character in the
	# lobby — so there is nothing to assign, and a seat that has just been vacated
	# by a shrink must give its character back to the pool.
	_server_release_ai_characters()
	_server_broadcast()


func _server_grow_table(count: int) -> void:
	for i in range(slots.size(), count):
		var slot := PlayerSlot.new()
		slot.slot_id = i
		_make_ai(slot)
		slots.append(slot)


func _server_shrink_table(count: int) -> bool:
	var displaced: Array[PlayerSlot] = []
	for i in range(count, slots.size()):
		if slots[i].is_human():
			displaced.append(slots[i])

	var vacancies: Array[PlayerSlot] = []
	for i in count:
		if slots[i].is_ai():
			vacancies.append(slots[i])

	if displaced.size() > vacancies.size():
		return false

	for i in displaced.size():
		var from := displaced[i]
		var to := vacancies[i]
		# The player takes their pick with them, character included. This only ever
		# runs in the lobby — a table cannot be resized mid-match — so there is no
		# pawn built from it yet and nothing is being moved out from under the
		# board. The seat they are moving INTO is an AI seat, which holds no
		# character to be overwritten. Leaving the pick behind would silently undo
		# a choice somebody had already made because the host resized the table.
		to.peer_id = from.peer_id
		to.display_name = from.display_name
		to.is_ready = from.is_ready
		to.character_id = from.character_id

	slots.resize(count)
	return true


func _server_start_match(peer_id: int) -> void:
	if peer_id != NetConfig.HOST_PEER_ID:
		return # Only the host may start.
	if not can_start_match():
		return
	# The one place AI seats are dealt characters. Every human has already chosen,
	# so this only ever picks out of what nobody wanted — which is the whole point
	# of leaving it until now.
	_server_assign_missing_characters()
	match_seed = randi()
	phase = Phase.IN_GAME
	_peers_in_scene.clear()
	_scene_barrier_released = false
	_server_broadcast()


func _server_mark_in_scene(peer_id: int) -> void:
	_peers_in_scene[peer_id] = true
	if _scene_barrier_released:
		# Drop-in after the match already started: release this peer alone so its
		# match scene stops waiting. It joins an in-progress turn loop.
		if peer_id == Net.local_peer_id():
			_clt_all_in_scene.call_deferred()
		else:
			_clt_all_in_scene.rpc_id(peer_id)
		return
	_server_check_scene_barrier()


func _server_check_scene_barrier() -> void:
	if not Net.is_server() or phase != Phase.IN_GAME or _scene_barrier_released:
		return
	if _peers_in_scene.is_empty():
		return
	for slot in slots:
		if slot.is_human() and not _peers_in_scene.has(slot.peer_id):
			return
	_scene_barrier_released = true
	# Deferred on purpose. The host is often the LAST peer to report, and it
	# reports from its match scene's _ready(). Releasing synchronously would run
	# the whole turn loop while that scene is still building itself (children
	# run _ready() before their parents). One frame of delay makes the release
	# land on a fully-built tree, on every peer, in every mode.
	_release_scene_barrier.call_deferred()


func _release_scene_barrier() -> void:
	if Net.is_online():
		_clt_all_in_scene.rpc()
	else:
		_clt_all_in_scene()


func _server_reject(peer_id: int, reason: String) -> void:
	_clt_rejected.rpc_id(peer_id, reason)
	# Give ENet a moment to flush the reason before closing the socket.
	await get_tree().create_timer(NetConfig.REJECT_FLUSH_SECONDS).timeout
	Net.kick(peer_id)


static func _sanitize_name(raw: String, slot_id: int) -> String:
	var clean := raw.strip_edges().substr(0, 24)
	return clean if not clean.is_empty() \
		else String(TranslationServer.translate(&"Player %d")) % (slot_id + 1)

#endregion


#region RPCs

@rpc("any_peer", "call_remote", "reliable")
func _srv_hello(player_name: String) -> void:
	if not Net.is_server():
		return
	_server_seat_peer(multiplayer.get_remote_sender_id(), player_name)


@rpc("any_peer", "call_remote", "reliable")
func _srv_set_character(character_id: String) -> void:
	if not Net.is_server():
		return
	_server_set_character(multiplayer.get_remote_sender_id(), StringName(character_id))


@rpc("any_peer", "call_remote", "reliable")
func _srv_set_ready(ready: bool) -> void:
	if not Net.is_server():
		return
	_server_set_ready(multiplayer.get_remote_sender_id(), ready)


@rpc("any_peer", "call_remote", "reliable")
func _srv_set_seat_count(count: int) -> void:
	if not Net.is_server():
		return
	_server_set_seat_count(multiplayer.get_remote_sender_id(), count)


@rpc("any_peer", "call_remote", "reliable")
func _srv_start_match() -> void:
	if not Net.is_server():
		return
	_server_start_match(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _srv_scene_ready() -> void:
	if not Net.is_server():
		return
	_server_mark_in_scene(multiplayer.get_remote_sender_id())


@rpc("authority", "call_local", "reliable")
func _clt_sync_state(snapshot: Dictionary) -> void:
	_apply_snapshot(snapshot)


@rpc("authority", "call_local", "reliable")
func _clt_all_in_scene() -> void:
	all_peers_in_scene.emit()


@rpc("authority", "call_remote", "reliable")
func _clt_rejected(reason: String) -> void:
	join_rejected.emit(reason)
	# The host will drop us right after; go back to the menu immediately so the
	# UI does not flash a half-built lobby.
	Net.shutdown()
	_reset_to_menu()

#endregion


#region Snapshot replication

## Authority broadcast of the whole session. In SOLO there is no transport for
## rpc() to travel over, so the handler is invoked directly — same handler, same
## effect, zero special cases downstream.
func _server_broadcast() -> void:
	if not Net.is_server():
		return
	var snapshot := _make_snapshot()
	if Net.is_online():
		_clt_sync_state.rpc(snapshot)
	else:
		_clt_sync_state(snapshot)


func _make_snapshot() -> Dictionary:
	var slot_data: Array = []
	for slot in slots:
		slot_data.append(slot.to_dict())
	return {
		"phase": int(phase),
		"seed": match_seed,
		"seats": seat_count,
		"slots": slot_data,
	}


func _apply_snapshot(snapshot: Dictionary) -> void:
	var raw_phase := int(snapshot.get("phase", 0))
	var new_phase: Phase = raw_phase as Phase
	match_seed = int(snapshot.get("seed", 0))
	seat_count = int(snapshot.get("seats", NetConfig.DEFAULT_PLAYERS))

	var rebuilt: Array[PlayerSlot] = []
	for entry: Dictionary in snapshot.get("slots", []):
		rebuilt.append(PlayerSlot.from_dict(entry))
	slots = rebuilt

	var phase_did_change := new_phase != _notified_phase
	phase = new_phase
	_notified_phase = new_phase
	state_changed.emit()
	if phase_did_change:
		phase_changed.emit(phase)

#endregion
