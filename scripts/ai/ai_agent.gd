## Brain for one AI-controlled seat. Runs ONLY on the server.
##
## An agent never touches the network and never mutates game state. It is handed
## a read-only context and returns an action dictionary — exactly the same shape
## a human client sends over the wire. That symmetry is the point: gameplay code
## downstream cannot tell a human from an AI.
##
## Subclass this (or swap [method decide_turn]) when real behaviour lands.
class_name AIAgent
extends RefCounted

var slot_id: int = -1
var character_id: StringName = &""

var _rng := RandomNumberGenerator.new()


func setup(p_slot_id: int, p_character_id: StringName, match_seed: int) -> void:
	slot_id = p_slot_id
	character_id = p_character_id
	# Per-seat stream derived from the shared match seed: agents differ from each
	# other, but a replayed match with the same seed makes the same decisions.
	_rng.seed = hash("%d:%d" % [match_seed, p_slot_id])


## How long this agent "thinks" before acting. Pure pacing — a tabletop game
## feels wrong when the AI answers instantly.
func think_time() -> float:
	return _rng.randf_range(0.6, 1.4)


## Returns an action dictionary. Keys must match what the server's action
## handler accepts; see MatchController._server_perform — an AI action and a
## human's action are the same dictionary and take the same path.
##
## Asked twice per exploring turn: once to pick a move, and again once a drafted
## room is waiting on a placement. The pending draft therefore has to be checked
## first, because that decision is the one currently on the table.
func decide_turn(context: Dictionary) -> Dictionary:
	if int(context.get("pending_options", 0)) > 0:
		return _decide_placement(context)

	var frontier: PackedInt32Array = context.get("frontier_doors", PackedInt32Array())
	if not frontier.is_empty():
		return {"kind": "explore", "door": frontier[_rng.randi_range(0, frontier.size() - 1)]}

	const FLAVOURS := [
		"searches the room",
		"presses deeper into the dark",
		"listens at the door",
		"pockets something shiny",
		"marks the wall and moves on",
	]
	return {
		"kind": "end_turn",
		"flavour": FLAVOURS[_rng.randi_range(0, FLAVOURS.size() - 1)],
	}


## Placeholder taste: usually take the room, occasionally send it back for
## something better. Capped at one rejection per door so the agent cannot cycle
## the deck forever — the server would happily keep offering.
func _decide_placement(context: Dictionary) -> Dictionary:
	var options := int(context["pending_options"])
	if int(context.get("redrafts_used", 0)) == 0 and _rng.randf() < 0.3:
		return {"kind": "redraft"}
	return {"kind": "place", "choice": _rng.randi_range(0, options - 1)}


## Called during character select for seats with no human in them.
func choose_character(available: Array[StringName]) -> StringName:
	if available.is_empty():
		return &""
	return available[_rng.randi_range(0, available.size() - 1)]
