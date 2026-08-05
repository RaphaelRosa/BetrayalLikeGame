## One monster on the board.
##
## The counterpart of [Pawn], and deliberately not the same thing. A pawn is a
## seat's piece and is keyed off [member Pawn.slot_id] so it outlives whoever is
## driving it; a foe belongs to nobody and is keyed off [member foe_id], which is
## SPAWN ORDER — exactly as [member DungeonRoom.room_id] is placement order and
## [member Item.item_uid] is grant order. Every peer walks the same
## [member HauntDef.spawns] once and arrives at the same ids, so the id never has
## to cross the wire.
##
## Plain data with no node and no scene, like [Pawn] and [DungeonRoom]: the
## server, the AI and the headless harness all reason about a monster with no
## renderer in the process.
##
## [b]It stands in a room[/b], never on a cell, for the same reason a pawn does.
##
## [b]Down is not dead.[/b] Wounds accumulate to [member FoeDef.stamina] and then
## it goes over — but a stunned foe misses one dungeon turn and gets back up with
## its wounds wiped, and only a [member mortal] one is destroyed. That is the
## tabletop's rule, and it is what makes "destroy it" a win condition a haunt has
## to grant rather than a thing any fight can achieve.
class_name Foe
extends RefCounted

## What [method hurt] came to, for the log. Three outcomes because they are three
## different things at the table: a hit that lands, a hit that puts it down for a
## turn, and a hit that ends it.
const HIT := &"hit"
const STUNNED := &"stunned"
const SLAIN := &"slain"

## Spawn order, and its index in [member FoeRoster.foes].
var foe_id: int = -1

## Its kind, from [FoeCatalog]. Read for its numbers and its art.
var def_id: StringName = &""

## Where it stands. A [member DungeonRoom.room_id], never a cell.
var room_id: int = Pawn.START_ROOM_ID

## Damage taken since it last went over. Wiped by a stun, kept by nothing else —
## a wounded monster rolls exactly what a fresh one rolls, because a foe is a flat
## number rather than a track. See [FoeDef].
var wounds: int = 0

## Flipped over. It misses its next dungeon turn and then gets back up.
var stunned: bool = false

## Destroyed, for good. Only ever reachable on a [member mortal] foe.
var slain: bool = false

## Whether going over destroys it instead of stunning it. Set by the [HauntDef]
## that spawned it, not by the [FoeDef] — the same monster may be a hazard in one
## night and the thing you came to kill in another.
var mortal: bool = false

## What is left of this dungeon turn's budget, in exactly the currency a seat
## spends: a step to a linked neighbour is one, a swing is one.
var actions_left: int = 0


static func create(p_foe_id: int, p_def_id: StringName, p_room_id: int,
		p_mortal: bool) -> Foe:
	var foe := Foe.new()
	foe.foe_id = p_foe_id
	foe.def_id = p_def_id
	foe.room_id = p_room_id
	foe.mortal = p_mortal
	return foe


func def() -> FoeDef:
	return FoeCatalog.get_def(def_id)


func display_name() -> String:
	return FoeCatalog.display_name(def_id)


#region Queries

## Dice it throws in a fight, attacking or defending. A slain foe throws none —
## and cannot be in one.
func combat_dice() -> int:
	var my_def := def()
	return my_def.combat_dice() if my_def != null and not slain else 0


func stamina() -> int:
	var my_def := def()
	return my_def.stamina if my_def != null else 1


## Actions it would get on a dungeon turn it did not miss.
func action_budget() -> int:
	var my_def := def()
	return my_def.action_budget() if my_def != null else 0


## On the board and able to be fought. A stunned foe is still very much here — it
## can be hit, it just cannot hit back this turn.
func is_standing() -> bool:
	return not slain


## Whether it can still spend anything this dungeon turn.
func can_act() -> bool:
	return actions_left > 0 and not slain and not stunned

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — the same contract PawnRoster and Inventory have.

## Takes damage. Returns [constant HIT], [constant STUNNED] or [constant SLAIN],
## which is what the log prints and the only difference between the three that
## anything downstream reads.
func hurt(damage: int) -> StringName:
	if damage <= 0 or slain:
		return HIT
	wounds += damage
	if wounds < stamina():
		return HIT
	# Over. Which of the two that means was decided when it was spawned.
	wounds = 0
	if mortal:
		slain = true
		actions_left = 0
		return SLAIN
	stunned = true
	actions_left = 0
	return STUNNED


## Hands it its budget for a dungeon turn — or takes the turn away, if it is
## flipped over. A stun costs exactly one turn: it is cleared HERE, on the turn it
## is being spent, so the monster is back on its feet for the next one.
func begin_dungeon_turn() -> void:
	if slain:
		actions_left = 0
		return
	if stunned:
		stunned = false
		actions_left = 0
		return
	actions_left = action_budget()


func spend() -> void:
	actions_left = maxi(0, actions_left - 1)

#endregion


func describe() -> String:
	return "foe %d (%s) in room %d, %d/%d wounds, %d actions%s%s" % [
		foe_id, def_id, room_id, wounds, stamina(), actions_left,
		", STUNNED" if stunned else "", ", SLAIN" if slain else "",
	]
