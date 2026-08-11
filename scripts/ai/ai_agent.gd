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


## How long this agent "thinks" before [param action] lands. Pure pacing — a
## tabletop game feels wrong when the AI answers instantly, but sliding a piece
## one room is not a decision and should not be paced like one.
## How long this agent "thinks" before [param action] lands.
##
## [b]Paced by how much a human has to READ, not by how hard the choice was.[/b]
## Nothing here is really being deliberated over — the agent decided in a
## microsecond — so the only honest thing to tune against is how long it takes
## somebody watching to work out what just happened, and how long it will take
## them to notice the next thing if these two arrive together.
##
## [codeblock]
##   move, satchel   a piece slides one room     nothing to read
##   place, explore  the board changes shape     a new room to take in
##   pick a card     three backs, one turned     a decision to watch being made
##   roll            the card is being read      do not step on it
## [/codeblock]
func think_time(action: Dictionary) -> float:
	match String(action.get("kind", "")):
		"move":
			# Paced against the WALK, not against the decision. A piece crosses a
			# room in about a second and a half ([constant PawnView.MOVE_SPEED]);
			# an agent that asked for its next move in half that was three rooms
			# ahead of its own piece, and a board racing its own animation is the
			# single biggest reason watching the AI felt like noise.
			return _rng.randf_range(1.1, 1.7)
		"use", "give", "drop", "take":
			return _rng.randf_range(0.6, 1.0)
		"attack":
			# Paced against the dice, not the decision. Two sets of faces land, and
			# they have to be added up by whoever is watching before the next swing
			# lands on top of them.
			return _rng.randf_range(1.4, 2.0)
		"pick_card":
			# Long enough that the backs are seen to go down, be considered, and one
			# of them chosen. Instant would make three cards look like a flicker
			# between the room appearing and its card being face up.
			return _rng.randf_range(1.6, 2.4)
		"roll":
			# The longest pause this agent ever takes, and the only one that is not
			# pretending to think. A card has just landed in front of the table and
			# everyone is reading it; the dice going straight up would step on the
			# one moment the card exists for. A human reaches for them about now.
			return _rng.randf_range(1.8, 2.6)
		"curse_roll":
			# Longer still, and the only pause here that is not about reading. The
			# dungeon's dice are the one throw the whole table is on the wrong side
			# of, and a human hesitates before those — so this one is a flinch
			# rather than a think, and it is the only place an agent is allowed one.
			return _rng.randf_range(2.2, 3.0)
	return _rng.randf_range(1.0, 1.8)


## Returns an action dictionary. Keys must match what the server's action
## handler accepts; see MatchController._server_perform — an AI action and a
## human's action are the same dictionary and take the same path.
##
## Asked once per action, not once per turn: a turn is a budget of actions and
## the agent spends them one at a time. The order below is the order the
## decisions actually arrive in — a pending draft is the question currently on
## the table, so it is checked first.
##
## Every option is taken from the context, which the server has already narrowed
## to what is legal. An agent that invents a move gets it dropped, and a dropped
## AI action is a turn nobody ever ends.
func decide_turn(context: Dictionary) -> Dictionary:
	if int(context.get("pending_options", 0)) > 0:
		return _decide_placement(context)

	# Cards face down in front of this seat. Genuinely a coin toss — that is what
	# face down MEANS, and an agent that could do better than chance here would be
	# reading the deck.
	var backs := int(context.get("pick_cards", 0))
	if backs > 0:
		return {"kind": "pick_card", "index": _rng.randi_range(0, backs - 1)}

	# The dungeon's dice. Before everything, including the card's: this seat's turn
	# is already over and the whole table is waiting on the throw. Not a decision in
	# any sense — there is nothing to weigh and nothing that could help — which is
	# why the only thing [method think_time] puts in front of it is a flinch.
	if bool(context.get("owes_curse", false)):
		return {"kind": "curse_roll"}

	# Dice owed on a card in front of this seat. Not a decision — there is nothing
	# else it may do until they are thrown — so it comes before everything, and
	# [method think_time] is where the pause that makes it look like one lives.
	if bool(context.get("owes_roll", false)):
		return {"kind": "roll"}

	# Free actions first: they cost no budget, so anything they are worth is worth
	# having before the budget decides what else fits.
	var use := _decide_use(context)
	if not use.is_empty():
		return use

	# Somebody's leavings, underfoot. Taken greedily and before exploring: it costs
	# the same action and the item is already known rather than a gamble.
	if bool(context.get("can_take", false)):
		var floor_here: PackedInt32Array = context.get("floor_here", PackedInt32Array())
		if not floor_here.is_empty():
			return {"kind": "take", "item": floor_here[0]}

	# Something is in the room. Swinging comes before exploring and before walking
	# away, and for a blunt reason: a monster that is not dealt with follows, and a
	# seat that walked spends its next turn being caught halfway.
	#
	# [b]But only a fight worth having.[/b] [code]swings_worth_it[/code] is the
	# server's shortlist — what this seat is not outmatched by, plus anything its
	# side was sent to destroy — and it is read for the reason
	# [code]targets_with_doors[/code] is: the weighing was already done by the only
	# thing that can see the goal, the satchel and the monster's Might at once. A
	# haunt whose living must ENDURE is lost by an agent that walks up to a Might 5
	# monster every turn and takes turns losing to it.
	#
	# Cornered — nowhere to step and nothing to open — it swings regardless of
	# whether it likes the odds, because standing still while something hits you is
	# not a better option and there is no third one.
	var swings: PackedInt32Array = context.get("attack_targets", PackedInt32Array())
	var worth: PackedInt32Array = context.get("swings_worth_it", PackedInt32Array())
	if worth.is_empty() and bool(context.get("cornered", false)):
		worth = swings
	if not worth.is_empty():
		return {"kind": "attack", "foe": worth[_rng.randi_range(0, worth.size() - 1)]}

	# Standing at an unopened door: take it. Costs the same as a step and leaves
	# the turn running, so there is no reason to save it for later.
	var here: PackedInt32Array = context.get("doors_here", PackedInt32Array())
	if not here.is_empty():
		return {"kind": "explore", "door": here[_rng.randi_range(0, here.size() - 1)]}

	var move := _decide_move(context)
	if not move.is_empty():
		return move

	const FLAVOURS := [
		"turns the room over and finds nothing",
		"presses deeper into the dark",
		"listens at the door",
		"pockets something shiny",
		"marks the wall and moves on",
	]
	return {
		"kind": "end_turn",
		"flavour": String(TranslationServer.translate(
			FLAVOURS[_rng.randi_range(0, FLAVOURS.size() - 1)])),
	}


## Walks towards somewhere worth being: a neighbour that still has a door to
## open, or failing that anywhere at all, so a piece boxed into explored rooms
## still wanders instead of standing still. Empty when it cannot move, which is
## the caller's cue to end the turn.
func _decide_move(context: Dictionary) -> Dictionary:
	if int(context.get("actions_left", 0)) <= 0:
		return {}
	var promising: PackedInt32Array = context.get("targets_with_doors", PackedInt32Array())
	var targets: PackedInt32Array = promising if not promising.is_empty() \
		else context.get("move_targets", PackedInt32Array())
	if targets.is_empty():
		return {}
	return {"kind": "move", "room": targets[_rng.randi_range(0, targets.size() - 1)]}


## Spends a charge, but only on something that pays for itself right now.
##
## The agent reads [code]effect[/code] as a tag and nothing more. It knows exactly
## two things: a trait about to give out is worth mending, and an extra action is
## worth having when it is nearly out of them. A new effect is invisible to it until somebody
## teaches it one here, which is the correct default: an agent firing effects it
## does not understand is worse than one ignoring them.
##
## Every entry in [code]usable_items[/code] was already checked with
## [method ItemEffects.can_apply], so nothing chosen here can be dropped by the
## server — and a dropped AI action is a turn nobody ends.
func _decide_use(context: Dictionary) -> Dictionary:
	# Patching up comes first and is not conditional on the budget: a trait on its
	# lowest living value is the only thing here that is not merely inefficient.
	# Anything still in `usable_items` has already passed can_apply, so a heal
	# offered here is one that would genuinely move the clip.
	var critical: PackedStringArray = context.get("critical_traits", PackedStringArray())
	if not critical.is_empty():
		for entry: Dictionary in context.get("usable_items", []):
			if String(entry.get("effect", "")) != ItemEffects.HEAL:
				continue
			var args: Dictionary = entry.get("args", {})
			if critical.has(String(args.get("trait", Traits.NERVE))):
				return {"kind": "use", "item": int(entry["uid"])}

	if int(context.get("actions_left", 0)) > 1:
		return {} # No hurry; the budget is not the thing that is short.
	for entry: Dictionary in context.get("usable_items", []):
		if String(entry.get("effect", "")) == ItemEffects.EXTRA_ACTION:
			return {"kind": "use", "item": int(entry["uid"])}
	# Everything else is left alone on purpose. Firing an effect it does not
	# understand would be worse than ignoring it — an agent that spent RECALL for
	# want of anything better would end every turn back where it started.
	return {}


## Where to put the drafted room. The only decision a draft offers — the room
## itself is not up for debate, because the deck already filtered out everything
## that could not be placed here. Placeholder taste: any of the offered spots.
func _decide_placement(context: Dictionary) -> Dictionary:
	var options := int(context["pending_options"])
	return {"kind": "place", "choice": _rng.randi_range(0, options - 1)}


## Called during character select for seats with no human in them.
func choose_character(available: Array[StringName]) -> StringName:
	if available.is_empty():
		return &""
	return available[_rng.randi_range(0, available.size() - 1)]
