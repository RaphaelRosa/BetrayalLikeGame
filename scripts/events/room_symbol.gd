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
## The first three are the tabletop's three, renamed once: an omen is a
## [b]curse[/b] here. The fourth, [constant BOON], is the 3rd edition's
## trait-gain rooms (its Gymnasium, its Library) — a discovery with no deck
## behind it. See [code]docs/events.md[/code].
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

## Gain a step of one trait — which trait is on the [RoomDef], and there is no
## deck at all. Everything about it is content, so unlike the other three it is
## derived on every peer and nothing about it is ever sent. It does NOT halt the
## piece: the brake is on the card, and a boon has none.
const BOON := &"boon"

## Every symbol that makes something HAPPEN on discovery. [constant NONE] is
## deliberately not in it. The first three deal off a server-only deck;
## [constant BOON] is the odd one out with no deck behind it — anything that
## maps symbols to decks must skip it, and [method draws_card] is how.
const ALL: Array[StringName] = [EVENT, CURSE, ITEM, BOON]

## The symbols that deal a card off a server-only deck — the reason only these
## three ever appear on a [CardView] or in a face-down offer.
const CARD_SYMBOLS: Array[StringName] = [EVENT, CURSE, ITEM]


static func is_known(symbol: StringName) -> bool:
	return symbol == NONE or ALL.has(symbol)


## Whether discovering this symbol deals off a deck. The one question that
## separates [constant BOON] from the other three, asked instead of listing the
## three at every call site that cares.
static func draws_card(symbol: StringName) -> bool:
	return CARD_SYMBOLS.has(symbol)


## Translated on the way out: a symbol's name is upper-cased onto card headers
## and embedded in draft captions, both out of reach of a [Control]'s
## auto-translate.
static func display_name(symbol: StringName) -> String:
	match symbol:
		EVENT:
			return String(TranslationServer.translate(&"Event"))
		CURSE:
			return String(TranslationServer.translate(&"Curse"))
		ITEM:
			return String(TranslationServer.translate(&"Item"))
		BOON:
			return String(TranslationServer.translate(&"Boon"))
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
		BOON:
			# ASCII on purpose, where the others dodge emoji presentation: a boon
			# is a gain, and nothing says so plainer than the sign for one.
			return "+"
	return ""
