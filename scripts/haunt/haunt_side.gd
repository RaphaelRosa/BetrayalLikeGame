## Who is playing against whom once the haunt begins.
##
## A namespace like [RoomSymbol] and [Traits] — no state, no instances, and no
## dependencies, which is the whole reason it is its own file: everything else in
## the haunt layer names a side, and a vocabulary that named them back would be a
## cycle.
##
## [b]There are two sides and one of them has no seat.[/b] Today every seat is a
## hero and the dungeon is played by the server. That is not a simplification of
## the model, it is a value in it: [method HauntState.side_of] exists from the
## first haunt and answers [constant HEROES] for everybody, so the day a haunt
## names a traitor, the only thing that changes is what that method returns. No
## goal, no RPC, no HUD and no rule has to learn a new case.
class_name HauntSide
extends RefCounted

## Everyone who came in through the gate and would like to leave.
const HEROES := &"heroes"

## Whatever the curses were counting down to. It holds the foes, it wins by
## default when the doom runs out, and it has no seat — yet.
const DUNGEON := &"dungeon"

## Both, in display order. Authoring is validated against this.
const ALL: Array[StringName] = [HEROES, DUNGEON]


static func is_known(side: StringName) -> bool:
	return ALL.has(side)


## Translated on the way out — a side's name is embedded in verdict sentences
## where a [Control]'s auto-translate cannot reach it.
static func display_name(side: StringName) -> String:
	match side:
		HEROES:
			return String(TranslationServer.translate(&"the living"))
		DUNGEON:
			return String(TranslationServer.translate(&"the dungeon"))
	return "—"


## The one that is not this one. Two sides, so the loser of a verdict never has to
## be sent — it is arithmetic on the winner.
static func other(side: StringName) -> StringName:
	return DUNGEON if side == HEROES else HEROES
