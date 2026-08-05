## The pool a Search draws from: every hand-made item, shuffled, drawn one at a
## time.
##
## SERVER ONLY, exactly like [RoomDeck]. Clients never need it — they learn what
## was found from the grant the server broadcasts. Keeping it here also keeps the
## undrawn order secret, which it should be.
##
## [b]Unlike rooms, items come back.[/b] A discarded item returns to the bottom of
## the pool rather than leaving the game: rooms are geometry and may only exist
## once, but a rope somebody dropped is just a rope somebody else can find. That
## also means the pool can never be permanently drained by hoarding.
##
## How many are left is not secret, and every peer works it out for itself from
## the grants and discards it has already seen — see [method Inventory.pool_left].
class_name ItemDeck
extends RefCounted

## Remaining items, front first. Undrawn order is server-private.
var _order: Array[StringName] = []


## Deterministic shuffle from the match seed, for the same reason [RoomDeck] uses
## one: a match must replay exactly from its seed.
static func build(match_seed: int) -> ItemDeck:
	var deck := ItemDeck.new()
	var rng := RandomNumberGenerator.new()
	# Offset so the item order is not a mirror of the room order on the same seed.
	rng.seed = hash("items:%d" % match_seed)

	var ids := ItemCatalog.all_ids()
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


## Takes the top item. Empty id when there is nothing left, which the caller must
## treat as "the search finds nothing".
func draw() -> StringName:
	return _order.pop_front() if not _order.is_empty() else &""


## Puts an item back at the bottom — a discard, not a destruction.
func bottom(item_id: StringName) -> void:
	if item_id != &"":
		_order.append(item_id)


func describe() -> String:
	return "%d items left" % size()
