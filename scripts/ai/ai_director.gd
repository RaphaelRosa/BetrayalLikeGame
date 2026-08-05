## Owns one [AIAgent] per AI-driven seat. SERVER ONLY.
##
## This is the seam between "who is playing" and "what happens". The match
## controller asks the director for a decision the same way it waits for a
## human's RPC; the director answers on [signal action_ready]. Clients never
## instantiate agents at all — AI decisions reach them as ordinary authority
## broadcasts, indistinguishable from human moves.
class_name AIDirector
extends Node

signal action_ready(slot_id: int, action: Dictionary)

var _agents: Dictionary[int, AIAgent] = {}
## Incremented on every request/cancel so a stale think-timer that fires after
## the turn already moved on is silently discarded.
var _token: int = 0


## (Re)build agents for the seats that are currently AI-driven.
func rebuild(match_seed: int) -> void:
	if not Net.is_server():
		return
	_agents.clear()
	for slot in Session.slots:
		if slot.is_ai():
			var agent := AIAgent.new()
			agent.setup(slot.slot_id, slot.character_id, match_seed)
			_agents[slot.slot_id] = agent


## Make sure a seat that just flipped from human to AI (a disconnect) has a
## brain, without disturbing the agents that already exist.
func ensure_agent(slot_id: int, match_seed: int) -> void:
	if not Net.is_server() or _agents.has(slot_id):
		return
	var slot := Session.get_slot(slot_id)
	if slot == null or not slot.is_ai():
		return
	var agent := AIAgent.new()
	agent.setup(slot_id, slot.character_id, match_seed)
	_agents[slot_id] = agent


## Ask the seat's agent to play. Answers asynchronously via [signal action_ready].
func request_turn(slot_id: int, context: Dictionary) -> void:
	if not Net.is_server():
		return
	var agent: AIAgent = _agents.get(slot_id)
	if agent == null:
		push_warning("AIDirector: no agent for seat %d" % slot_id)
		return

	_token += 1
	var my_token := _token
	var action := agent.decide_turn(context)

	await get_tree().create_timer(agent.think_time(action)).timeout
	# Deliberately re-checked after the wait, not before: cancel() bumps the token
	# the moment a turn moves on.
	# The turn may have been cancelled, or a human may have dropped into this
	# seat, while we were "thinking".
	if not is_inside_tree() or my_token != _token:
		return
	action_ready.emit(slot_id, action)


## Invalidate any in-flight decision (match ended, turn force-advanced).
func cancel() -> void:
	_token += 1
