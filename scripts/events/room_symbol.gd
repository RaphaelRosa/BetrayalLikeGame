## What is printed in the corner of a room tile, and therefore what happens the
## first time somebody walks into it.
##
## A namespace like [BoardConfig] and [Traits] — no state, no instances.
##
## [b]A symbol is a promise about the room, not a thing in it.[/b] It belongs to
## the [RoomDef] and is therefore content: identical on every peer, never sent,
## and fixed for the whole life of a match. What the symbol makes you DRAW comes
## out of a server-only deck, which is the only part that has to be broadcast.
##
## The three are the tabletop's three, renamed once: an omen is a [b]curse[/b]
## here. See [code]docs/events.md[/code].
class_name RoomSymbol
extends RefCounted

## No symbol. A room you walk into and nothing happens — the corridors and
## landings that let a turn keep going, and the reason a symbol means something.
const NONE := &""

## Draw an event: something happens to you, usually on a roll.
const EVENT := &"event"

## Draw a curse. You keep it, it marks you, and the whole table is one step
## closer to whatever the dungeon is waiting to do.
const CURSE := &"curse"

## Draw from the item pool. The same pool a Search draws from, for free.
const ITEM := &"item"

## Every symbol that makes you draw something. [constant NONE] is deliberately
## not in it: this is the list of things that HAPPEN.
const ALL: Array[StringName] = [EVENT, CURSE, ITEM]


static func is_known(symbol: StringName) -> bool:
	return symbol == NONE or ALL.has(symbol)


static func display_name(symbol: StringName) -> String:
	match symbol:
		EVENT:
			return "Event"
		CURSE:
			return "Curse"
		ITEM:
			return "Item"
	return "—"


## The mark. One glyph, so it can sit in front of a label without taking a line.
##
## All three are picked out of Latin-1 and General Punctuation on purpose. The
## obvious choices — dingbats, geometric shapes, anything in the ✦✖◆ range — are
## either missing from the default font or carry EMOJI presentation, and a mark
## that turns up as a colour emoji beside a Label's text colour looks like a bug.
static func glyph(symbol: StringName) -> String:
	match symbol:
		EVENT:
			return "§"
		CURSE:
			return "†"
		ITEM:
			return "¤"
	return ""
