## Autoload: [code]Flow[/code] — scene routing + the three "start a session" verbs.
##
## The scene tree is a pure function of [member Session.phase]. Nothing else in
## the project is allowed to call [method SceneTree.change_scene_to_packed];
## scenes change because the authoritative phase changed, which means the host
## and every client always converge on the same screen.
##
## NOTE: no [code]class_name[/code] — it would collide with the autoload name.
extends Node

const MAIN_MENU_SCENE := preload("res://scenes/main_menu.tscn")
const LOBBY_SCENE := preload("res://scenes/lobby.tscn")
const GAME_SCENE := preload("res://scenes/game.tscn")

## Human-readable result of the last connection attempt, shown by the main menu.
var last_status: String = ""


func _ready() -> void:
	# Before anything renders: the main menu must come up already in the saved
	# language, not flash English on its way to it.
	Locale.apply_saved()
	Session.phase_changed.connect(_on_phase_changed)
	Session.join_rejected.connect(_on_join_rejected)


#region Session verbs (called by the main menu)

## One human, the rest AI, no socket, no packets. Same code path as a real match.
func play_solo(player_name: String, seats: int = NetConfig.DEFAULT_PLAYERS) -> bool:
	last_status = ""
	if Net.start_solo() != OK:
		last_status = "Could not start a solo session."
		return false
	Session.server_open_lobby(player_name, seats)
	return true


func host_game(player_name: String, seats: int = NetConfig.DEFAULT_PLAYERS, port: int = NetConfig.DEFAULT_PORT) -> bool:
	last_status = ""
	if Net.host(port) != OK:
		last_status = tr("Port %d is already in use.") % port
		return false
	Session.server_open_lobby(player_name, seats)
	return true


## Asynchronous: we land in the lobby only once the host seats us and the first
## state snapshot arrives (which flips the phase to LOBBY).
func join_game(player_name: String, address: String, port: int = NetConfig.DEFAULT_PORT) -> bool:
	last_status = ""
	Session.local_player_name = player_name
	if Net.join(address, port) != OK:
		last_status = "Invalid address."
		return false
	last_status = tr("Connecting to %s:%d…") % [address, port]
	return true

#endregion


func _on_join_rejected(reason: String) -> void:
	last_status = reason


## Typed as [int], not [code]Session.Phase[/code]: autoload scripts have no
## [code]class_name[/code], so their enums are usable as values but not as
## static type annotations.
func _on_phase_changed(phase: int) -> void:
	match phase:
		Session.Phase.MENU:
			_goto(MAIN_MENU_SCENE)
		Session.Phase.LOBBY:
			_goto(LOBBY_SCENE)
		Session.Phase.IN_GAME:
			_goto(GAME_SCENE)
		Session.Phase.POST_GAME:
			pass # Results are shown in place by the game scene.


## Always deferred: this runs from inside an RPC handler, i.e. mid-frame while
## the current scene is still being iterated. Freeing it right there is a
## use-after-free waiting to happen.
func _goto(scene: PackedScene) -> void:
	get_tree().change_scene_to_packed.call_deferred(scene)
