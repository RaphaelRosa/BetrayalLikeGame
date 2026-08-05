## Where every item in the match is: in somebody's satchel, or lying on a room's
## floor where somebody left it.
##
## Custody is one question with two answers, so it is one object. An item is
## always in exactly one place, its [member Item.item_uid] identifies it in both,
## and moving between them — dropping, picking up — is a single operation rather
## than a hand-off between two systems that could disagree.
##
## [b]Replication.[/b] Replicated the way the board and the roster are, and for
## the same reason: NEVER snapshotted. Every peer builds the identical empty
## inventory and replays the same ordered stream of facts — grant, use, give,
## drop, take. [member _next_uid] therefore has to be derived in grant order
## rather than sent, exactly like [member DungeonRoom.room_id].
##
## No nodes, no scenes, no network. [MatchController] owns the one instance.
class_name Inventory
extends RefCounted

## How much a seat can carry at once.
const CAPACITY := 3

## Indexed by [member PlayerSlot.slot_id], mirroring [member PawnRoster.pawns].
## Each entry is an [code]Array[Item][/code], in the order they were acquired.
var satchels: Array[Array] = []

## Items left on the floor, keyed by [member DungeonRoom.room_id], in the order
## they were dropped. Rooms nobody has dropped anything in are absent.
##
## A dropped item does NOT go back to the pool: it stays exactly where it was
## left, for whoever walks through next.
var floors: Dictionary[int, Array] = {}

## Next [member Item.item_uid]. Only ever goes up, and only in grant order, so
## every peer hands out the same ids without being told any of them.
var _next_uid: int = 0

## Items taken out of the pool. Nothing ever goes back in — a dropped item is on
## a floor, not in the deck — so this alone tells every peer how many are left.
## See [method pool_left].
var granted: int = 0


## One empty satchel per seat. Reads the seats once and keeps nothing: a
## [PlayerSlot] reference must never be cached.
static func create(slots: Array[PlayerSlot]) -> Inventory:
	var inventory := Inventory.new()
	for _slot in slots:
		inventory.satchels.append([] as Array[Item])
	return inventory


#region Queries

func has_seat(slot_id: int) -> bool:
	return slot_id >= 0 and slot_id < satchels.size()


func items_of(slot_id: int) -> Array[Item]:
	if not has_seat(slot_id):
		return [] as Array[Item]
	return satchels[slot_id]


func count(slot_id: int) -> int:
	return items_of(slot_id).size()


func has_room(slot_id: int) -> bool:
	return has_seat(slot_id) and count(slot_id) < CAPACITY


func find(slot_id: int, item_uid: int) -> Item:
	for item in items_of(slot_id):
		if item.item_uid == item_uid:
			return item
	return null


## Which seat is carrying it, or -1 — which also means "nobody", since an item
## not in a satchel is on a floor. Ownership is a question the server answers
## before it will act on any item intent.
func owner_of(item_uid: int) -> int:
	for slot_id in satchels.size():
		if find(slot_id, item_uid) != null:
			return slot_id
	return -1


## What is lying on a room's floor, oldest first.
func floor_items(room_id: int) -> Array[Item]:
	var here: Array = floors.get(room_id, [])
	var out: Array[Item] = []
	for item: Item in here:
		out.append(item)
	return out


func floor_count(room_id: int) -> int:
	return (floors.get(room_id, []) as Array).size()


func find_on_floor(room_id: int, item_uid: int) -> Item:
	for item in floor_items(room_id):
		if item.item_uid == item_uid:
			return item
	return null


## Which room it is lying in, or -1 if somebody is carrying it.
func room_holding(item_uid: int) -> int:
	for room_id: int in floors:
		if find_on_floor(room_id, item_uid) != null:
			return room_id
	return -1


## Items in this satchel that would actually do something if used right now.
## [param context] is passed through to [method ItemEffects.can_apply].
func usable_items(slot_id: int, context: Dictionary) -> Array[Item]:
	var out: Array[Item] = []
	for item in items_of(slot_id):
		if not item.can_be_used():
			continue
		var def := item.def()
		if ItemEffects.can_apply(def.effect, def.effect_args, context):
			out.append(item)
	return out


## Total bonus this seat's satchel gives to [param roll].
##
## The hook the whole modifier system exists for. Nothing calls it yet: no dice
## are rolled anywhere in this game. When they are, this is the one question to
## ask, and every item that already carries a modifier will already answer it.
func roll_bonus(slot_id: int, roll: StringName) -> int:
	var total := 0
	for item in items_of(slot_id):
		var def := item.def()
		if def != null:
			total += def.modifier(roll)
	return total


## How many items are still in the (server-only) pool. Derived, never sent: the
## pool starts as the whole catalog and every grant — a broadcast fact — takes one
## out. Nothing ever goes back in, so a table that has found everything must trade
## and scavenge rather than keep searching.
func pool_left() -> int:
	return ItemCatalog.size() - granted

#endregion


#region Mutation
# Called from the _clt_* handlers only, so every peer applies the same change in
# the same order — see the replication note at the top.

## Puts a freshly found item in a satchel. The uid comes from grant order, which
## is identical on every peer. Returns null if there was no room.
func add(slot_id: int, def_id: StringName) -> Item:
	var def := ItemCatalog.get_def(def_id)
	if def == null or not has_room(slot_id):
		return null
	var item := Item.create(_next_uid, def)
	_next_uid += 1
	granted += 1
	satchels[slot_id].append(item)
	return item


## Takes an item out of a satchel and returns it, or null if that seat is not
## holding it. The caller is responsible for putting it somewhere: every item is
## always in exactly one place.
func remove(slot_id: int, item_uid: int) -> Item:
	var item := find(slot_id, item_uid)
	if item == null:
		return null
	satchels[slot_id].erase(item)
	return item


## Hands an item to another seat. Refused if the receiver has no room, so an item
## can never be destroyed by a give.
func transfer(from_slot: int, to_slot: int, item_uid: int) -> bool:
	if from_slot == to_slot or not has_room(to_slot):
		return false
	var item := remove(from_slot, item_uid)
	if item == null:
		return false
	satchels[to_slot].append(item)
	return true


## Puts an item down in a room. It stays there — the pool never gets it back —
## until somebody standing in that room picks it up.
func drop(slot_id: int, item_uid: int, room_id: int) -> Item:
	if room_id < 0:
		return null
	var item := remove(slot_id, item_uid)
	if item == null:
		return null
	var here: Array = floors.get(room_id, [] as Array[Item])
	here.append(item)
	floors[room_id] = here
	return item


## Picks an item up off a room's floor. Refused if that seat has no space, so an
## item is never destroyed by a failed pick-up.
func take(slot_id: int, item_uid: int, room_id: int) -> bool:
	if not has_room(slot_id):
		return false
	var item := find_on_floor(room_id, item_uid)
	if item == null:
		return false
	var here: Array = floors[room_id]
	here.erase(item)
	if here.is_empty():
		floors.erase(room_id) # Keep the map to rooms that actually hold something.
	else:
		floors[room_id] = here
	satchels[slot_id].append(item)
	return true


## Burns one charge and removes the item if that was the last one. Returns false
## if the item was not there or had nothing left to spend.
##
## A used-up item leaves the game entirely — it is spent, not dropped, so it does
## not end up on the floor for somebody else to find an empty version of.
func consume(slot_id: int, item_uid: int) -> bool:
	var item := find(slot_id, item_uid)
	if item == null or not item.can_be_used():
		return false
	item.consume()
	if item.is_spent():
		satchels[slot_id].erase(item)
	return true

#endregion


## Cheap checksum, the counterpart of [method BoardGrid.fingerprint]. Every peer
## replays the same facts onto the same empty inventory, so two peers printing
## different numbers means the satchels have diverged.
func fingerprint() -> int:
	var parts: Array = []
	for slot_id in satchels.size():
		for item in items_of(slot_id):
			parts.append([slot_id, item.item_uid, String(item.def_id), item.uses_left])
	# Sorted, because a Dictionary's iteration order is not part of the contract
	# and two peers must hash the same floors in the same order.
	var rooms := floors.keys()
	rooms.sort()
	for room_id: int in rooms:
		for item in floor_items(room_id):
			parts.append(["floor", room_id, item.item_uid, String(item.def_id), item.uses_left])
	parts.append([granted])
	return hash(parts)


func describe() -> String:
	var counts: Array[int] = []
	for slot_id in satchels.size():
		counts.append(count(slot_id))
	var dropped := 0
	for room_id: int in floors:
		dropped += floor_count(room_id)
	return "satchels %s, %d on floors in %d rooms, %d left in the pool, #%d" % [
		counts, dropped, floors.size(), pool_left(), fingerprint(),
	]
