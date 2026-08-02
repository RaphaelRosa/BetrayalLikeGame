## One of the six seats at the table.
##
## A seat is a stable, match-long identity ([member slot_id] 0..5). Who is
## *driving* the seat can change at runtime: a human peer can drop and the seat
## keeps playing as an AI; a joining human can take over an AI seat. Gameplay
## code should key off [member slot_id] and never off [member peer_id].
class_name PlayerSlot
extends RefCounted

## Stable seat index, 0..PLAYER_COUNT-1. Never changes during a match.
var slot_id: int = -1

## Peer currently driving this seat, or [constant NetConfig.AI_PEER_ID] for an AI.
var peer_id: int = NetConfig.AI_PEER_ID

var display_name: String = ""

## Id from the character catalog. Unique across seats within a match.
var character_id: StringName = &""

## Lobby readiness. AI seats are always ready.
var is_ready: bool = false


func is_ai() -> bool:
	return peer_id == NetConfig.AI_PEER_ID


func is_human() -> bool:
	return peer_id != NetConfig.AI_PEER_ID


func is_host() -> bool:
	return peer_id == NetConfig.HOST_PEER_ID


## Wire format. Keys are short and the values are plain Variants so the payload
## stays cheap and version-tolerant.
func to_dict() -> Dictionary:
	return {
		"s": slot_id,
		"p": peer_id,
		"n": display_name,
		"c": String(character_id),
		"r": is_ready,
	}


static func from_dict(data: Dictionary) -> PlayerSlot:
	var slot := PlayerSlot.new()
	slot.slot_id = int(data.get("s", -1))
	slot.peer_id = int(data.get("p", NetConfig.AI_PEER_ID))
	slot.display_name = String(data.get("n", ""))
	slot.character_id = StringName(data.get("c", ""))
	slot.is_ready = bool(data.get("r", false))
	return slot
