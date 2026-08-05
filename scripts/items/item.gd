## One item actually in somebody's satchel: which [ItemDef] it is, and how much
## of it is left.
##
## Plain data with no node and no scene, like [DungeonRoom] and [Pawn] — the
## server, the AI and the headless harness all reason about satchels with no
## renderer in the process.
##
## [member item_uid] is to an item what [member DungeonRoom.room_id] is to a room:
## the stable identity every intent refers to. It has to exist because the same
## def can be held twice — two seats each carrying a rope, or one seat finding a
## second one after discarding the first — and "give away the rope" has to mean
## exactly one of them.
class_name Item
extends RefCounted

## Unique for the whole match, handed out in grant order by [Inventory]. Derived
## identically on every peer, so it never crosses the wire.
var item_uid: int = -1

var def_id: StringName = &""

## Charges remaining, or [constant ItemDef.UNLIMITED] for a passive item that is
## never consumed.
var uses_left: int = 0


static func create(uid: int, def: ItemDef) -> Item:
	var item := Item.new()
	item.item_uid = uid
	item.def_id = def.id
	item.uses_left = def.uses
	return item


func def() -> ItemDef:
	return ItemCatalog.get_def(def_id)


func display_name() -> String:
	return ItemCatalog.display_name(def_id)


func is_unlimited() -> bool:
	return uses_left == ItemDef.UNLIMITED


## Whether using it would fire an effect at all — it has one, and a charge for it.
func can_be_used() -> bool:
	var item_def := def()
	return item_def != null and item_def.is_usable() and (is_unlimited() or uses_left > 0)


## Burns a charge. Passive items are never consumed, so this is a no-op for them.
func consume() -> void:
	if not is_unlimited():
		uses_left -= 1


## Used up and due to leave the satchel.
func is_spent() -> bool:
	return not is_unlimited() and uses_left <= 0


## Short label for a button: "Chalk x2", or just the name when there is nothing
## to count.
func label() -> String:
	var item_def := def()
	if item_def == null or not item_def.is_usable() or is_unlimited():
		return display_name()
	return "%s x%d" % [display_name(), uses_left]


func describe() -> String:
	return "#%d %s (%s uses)" % [
		item_uid, def_id, "∞" if is_unlimited() else uses_left,
	]
