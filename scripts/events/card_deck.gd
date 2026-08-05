## A shuffled stack of card ids, drawn from the top and discarded to the bottom.
##
## SERVER ONLY, exactly like [RoomDeck] and [ItemDeck]. Clients never need one —
## they learn what was drawn from the fact the server broadcasts — and keeping it
## here keeps the undrawn order secret, which it should be.
##
## Generic on purpose: events and curses differ in what a card MEANS and in
## whether it ever comes back, not in how a stack of them is shuffled. The two
## rules that do differ live at the call sites in [MatchController]:
##
## [codeblock]
##   events   drawn, resolved, then bottom()ed  -> the deck never runs dry
##   curses   drawn and kept                    -> the deck is a hard ceiling
## [/codeblock]
##
## [param stream] separates the two orders. A deck seeded straight off the match
## seed would deal its cards in lockstep with every other deck built the same
## way, so each one is salted with its own name — the same trick [ItemDeck] uses
## and the same reason [member MatchController._roll_rng] is its own stream.
class_name CardDeck
extends RefCounted

## Remaining cards, front first. Undrawn order is server-private.
var _order: Array[StringName] = []


static func build(ids: Array[StringName], stream: String, match_seed: int) -> CardDeck:
	var deck := CardDeck.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:%d" % [stream, match_seed])

	var indices: Array[int] = []
	for i in ids.size():
		indices.append(i)
	for i in NetConfig.deterministic_shuffle(indices, rng):
		deck._order.append(ids[i])
	return deck


func size() -> int:
	return _order.size()


func is_empty() -> bool:
	return _order.is_empty()


## Takes the top card. Empty id when there is nothing left, which every caller
## must treat as "the room turns up nothing" rather than as an error — a curse
## deck runs out on purpose.
func draw() -> StringName:
	return _order.pop_front() if not _order.is_empty() else &""


## Puts a card back underneath everything. A discard, not a destruction.
func bottom(card_id: StringName) -> void:
	if card_id != &"":
		_order.append(card_id)


func describe() -> String:
	return "%d cards left" % size()
