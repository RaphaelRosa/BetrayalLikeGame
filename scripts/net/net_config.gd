## Shared, immutable constants for the whole networking layer.
##
## This is a plain [RefCounted] used as a namespace ([code]NetConfig.PLAYER_COUNT[/code]).
## It is NOT an autoload, so it can be referenced from autoloads without any
## initialization-order concerns.
class_name NetConfig
extends RefCounted

## A match has a FIXED number of seats, chosen by the lobby owner within this
## range. Humans fill seats from the top; every seat left over is driven by an
## AI, so the table is always exactly [member Session.seat_count] players.
const MIN_PLAYERS := 3
const MAX_PLAYERS := 6
const DEFAULT_PLAYERS := 6

## Peer id of the authority. In Godot's high-level multiplayer the server is
## always peer 1, including when running with an [OfflineMultiplayerPeer].
const HOST_PEER_ID := 1

## Sentinel peer id stored on a seat that is currently driven by an AI.
## Real peer ids are always >= 1, so 0 can never collide with a human.
const AI_PEER_ID := 0

const DEFAULT_PORT := 7777
const DEFAULT_ADDRESS := "127.0.0.1"

## ENet backlog. The host occupies one seat, so at most MAX_PLAYERS - 1 remote
## humans can ever be seated. The socket is always sized for the maximum; the
## server refuses the extras at seat time when the table is smaller.
const MAX_CLIENTS := MAX_PLAYERS - 1

## Grace period before force-closing a rejected connection, so the rejection
## reason RPC has time to flush through ENet.
const REJECT_FLUSH_SECONDS := 0.4


## Deterministic Fisher-Yates. [method Array.shuffle] uses the *global* RNG and
## would desync peers; this uses an explicitly seeded [RandomNumberGenerator] so
## every peer derives the same order from [member Session.match_seed] with zero
## extra network traffic.
static func deterministic_shuffle(items: Array[int], rng: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = items.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := out[i]
		out[i] = out[j]
		out[j] = tmp
	return out
