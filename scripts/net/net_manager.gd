## Autoload: [code]Net[/code] — transport ownership only.
##
## This node owns the [MultiplayerPeer] lifecycle and re-emits Godot's raw
## multiplayer signals as friendlier ones. It deliberately knows NOTHING about
## seats, characters, phases or gameplay — that is [code]Session[/code]'s job.
## Keeping the split means the transport can be swapped (ENet -> WebRTC ->
## Steam) without touching a single line of game logic.
##
## NOTE: no [code]class_name[/code] here. A script with a `class_name` that
## matches its autoload name makes Godot error with "hides an autoload
## singleton".
extends Node

## Emitted on the host after the peer is up and accepting connections.
signal server_started()
## Emitted on any peer after the transport is torn down locally.
signal server_stopped()
## Client only: our connection to the host was accepted.
signal client_connected()
## Client only: we never reached the host.
signal client_connect_failed()
## Client only: an established connection dropped (host quit, timeout, kick).
signal client_disconnected()
## Host only: a remote peer completed the ENet handshake. It has NOT yet been
## seated — seating happens when the peer sends its hello (see Session).
signal peer_joined(peer_id: int)
## Host only: a remote peer went away.
signal peer_left(peer_id: int)

enum Role {
	OFFLINE, ## No session at all (main menu).
	SOLO,    ## Authority, but no real socket: 1 human + 5 AI, zero networking.
	SERVER,  ## Authority with a listening ENet socket.
	CLIENT,  ## Connected to a remote authority.
}

var role: Role = Role.OFFLINE

var _peer: ENetMultiplayerPeer = null


func _ready() -> void:
	# These are the only five signals Godot's high-level API gives us. Everything
	# else in the stack is built on top of them.
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


#region Public API

## Authority with no socket. RPCs still resolve locally (call_local runs, remote
## targets are no-ops), so the exact same game code drives a solo match.
func start_solo() -> Error:
	shutdown()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	role = Role.SOLO
	server_started.emit()
	return OK


func host(port: int = NetConfig.DEFAULT_PORT) -> Error:
	shutdown()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, NetConfig.MAX_CLIENTS)
	if err != OK:
		push_error("Net: failed to open server on port %d (%s)" % [port, error_string(err)])
		_reset_peer()
		return err
	multiplayer.multiplayer_peer = peer
	_peer = peer
	role = Role.SERVER
	server_started.emit()
	return OK


func join(address: String = NetConfig.DEFAULT_ADDRESS, port: int = NetConfig.DEFAULT_PORT) -> Error:
	shutdown()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		push_error("Net: failed to reach %s:%d (%s)" % [address, port, error_string(err)])
		_reset_peer()
		return err
	multiplayer.multiplayer_peer = peer
	_peer = peer
	role = Role.CLIENT
	# Success is asynchronous: wait for connected_to_server / connection_failed.
	return OK


## Tear the transport down and go back to an offline-but-usable state.
func shutdown() -> void:
	if role == Role.OFFLINE:
		return
	_reset_peer()
	server_stopped.emit()


## Host only. Politely disconnects a peer; ENet flushes pending reliable packets
## first, so a rejection RPC sent just before this still arrives.
##
## The peer may already be gone — a rejected client closes its own socket the
## moment it is told why — and ENet errors on disconnecting an unknown peer, so
## check before asking.
func kick(peer_id: int) -> void:
	if _peer == null or not multiplayer.is_server():
		return
	if not multiplayer.get_peers().has(peer_id):
		return
	_peer.disconnect_peer(peer_id)


func is_server() -> bool:
	# True for SOLO too: OfflineMultiplayerPeer reports unique id 1.
	return multiplayer.multiplayer_peer != null and multiplayer.is_server()


func is_online() -> bool:
	return role == Role.SERVER or role == Role.CLIENT


func local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return NetConfig.HOST_PEER_ID
	return multiplayer.get_unique_id()

#endregion


#region Godot multiplayer signal plumbing

func _on_peer_connected(peer_id: int) -> void:
	if multiplayer.is_server():
		peer_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if multiplayer.is_server():
		peer_left.emit(peer_id)


func _on_connected_to_server() -> void:
	client_connected.emit()


func _on_connection_failed() -> void:
	_reset_peer()
	client_connect_failed.emit()


func _on_server_disconnected() -> void:
	_reset_peer()
	client_disconnected.emit()


func _reset_peer() -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	# Never leave multiplayer_peer as null: rpc() would then push errors. An
	# OfflineMultiplayerPeer keeps the API valid and self-authoritative.
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	role = Role.OFFLINE

#endregion
