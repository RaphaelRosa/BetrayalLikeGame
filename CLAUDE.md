# CLAUDE.md

Godot 4.7 multiplayer dungeon crawler with tabletop feel. 3–6 seats per match
(lobby owner picks); every seat without a human is played by an AI.

Deep dives: `docs/networking.md`, `docs/board.md`. This file is the working
minimum.

## Architecture

Authoritative listen-server. The host arbitrates *and* plays. Clients hold a
read-only mirror and send intents. AI runs only on the server.

Autoloads (declaration order = dependency order; **never** give an autoload
script a `class_name`):

| Name | Script | Role |
|---|---|---|
| `Catalog` | `scripts/data/character_catalog.gd` | Static character list |
| `Net` | `scripts/net/net_manager.gd` | Transport only — peer lifecycle, no game knowledge |
| `Session` | `scripts/net/session.gd` | **Authority**: seats, phase, seed |
| `Flow` | `scripts/app/game_flow.gd` | Scene routing + host/join/solo verbs |
| `SmokeTest` | `scripts/dev/smoke_test.gd` | Headless harness (inert without CLI args) |

Non-autoload types: `NetConfig`, `PlayerSlot`, `MatchController`, `AIDirector`,
`AIAgent`, `BoardConfig`, `RoomDef`, `RoomCatalog`, `RoomDeck`, `RoomPlacement`,
`DungeonRoom`, `DungeonDoor`, `BoardGrid`, `RoomView`, `BoardView`.

## Non-negotiable rules

1. **Clients never mutate state.** UI calls `Session.request_*` /
   `MatchController.request_*`. Server validates, mutates, broadcasts.
2. **RPC naming.** `_srv_*` = client→server intent,
   `@rpc("any_peer", "call_remote", "reliable")`, must re-check
   `Net.is_server()` and resolve the sender via
   `multiplayer.get_remote_sender_id()`. `_clt_*` = server→client fact,
   `@rpc("authority", "call_local", "reliable")`.
3. **Key gameplay off `slot_id`, never `peer_id`.** Seats outlive players; a
   drop turns a seat into AI, a join takes an AI seat over.
4. **AI submits through the same server-side funnel as humans.** Never give the
   AI its own mutation path. Nothing downstream may branch on human-vs-AI.
5. **Broadcasts must branch on `Net.is_online()`** — solo mode has no transport
   for `rpc()`:
   ```gdscript
   if Net.is_online(): _clt_thing.rpc(a, b)
   else:               _clt_thing(a, b)
   ```
   (`Callable.rpcv()` does not exist. Only the vararg `rpc()`.)
6. **Determinism:** seeded `RandomNumberGenerator` from `Session.match_seed`.
   Never global RNG. Never `Array.shuffle()` — use
   `NetConfig.deterministic_shuffle()`.
7. **Never cache `PlayerSlot` references.** Snapshots rebuild them. Use
   `Session.get_slot(id)`.
8. **Only `Flow` changes scenes**, driven by `Session.phase`, always deferred.
9. **Nothing scene-scoped may be sent before `Session.all_peers_in_scene`.**
   RPCs resolve by node path; a peer still loading has no node to receive them.

## Adding a networked action

```gdscript
# 1. intent (UI calls only this)
func request_x(arg) -> void:
    if Net.is_server(): _server_x(Net.local_peer_id(), arg)
    else: _srv_x.rpc_id(NetConfig.HOST_PEER_ID, arg)

# 2. wire entry — untrusted
@rpc("any_peer", "call_remote", "reliable")
func _srv_x(arg) -> void:
    if not Net.is_server(): return
    _server_x(multiplayer.get_remote_sender_id(), arg)

# 3. validate + mutate + broadcast (single funnel; AI enters here too)
func _server_x(peer_id: int, arg) -> void:
    var slot := Session.get_slot(current_slot_id)
    if slot == null or slot.peer_id != peer_id: return   # ownership
    if not _is_legal(arg): return                        # legality
    if Net.is_online(): _clt_x.rpc(slot.slot_id, arg)
    else: _clt_x(slot.slot_id, arg)

# 4. fact — identical on every peer, host included
@rpc("authority", "call_local", "reliable")
func _clt_x(slot_id: int, arg) -> void: ...
```

## Board

Unbounded 3D grid on the world XZ plane: grid `+X → +X`, grid `+Y → +Z`, floors
at `y == 0`, coordinates may go negative. A cell is a `Vector2i`, never a
`Vector3`. Deep dive: `docs/board.md`.

**There is no generation pass.** A match starts with one fixed room and every
other room arrives because a door was opened.

- Rooms are **hand-made** (`RoomCatalog`): a `RoomDef` is a rectangle footprint
  plus door sockets, authored unrotated, `Vector3i(cell_x, cell_y, dir)`.
  `Vector2i(1, 3)` is 1 column × 3 rows.
- The **entrance** is placed at `BoardConfig.ENTRANCE_ORIGIN`, never drafted —
  every seat starts on the same tile and it is identical every match.
- **A pawn stands in a room, not on a cell**; cells give rooms a size and shape.
- **Touching ≠ connected.** Rooms are neighbours in play only when two door
  sockets meet. Ask `BoardGrid.neighbours(room_id)`, never a footprint test.
- **Key off `room_id`** (index in `BoardGrid.rooms`, entrance is 0) and
  `def_id` — the board's equivalents of `slot_id`/`character_id`.
- **Draft flow** (server-side, `RoomDeck` is server-only): draw → 0 legal
  placements ⇒ bottom of deck, draw again (the player never sees an unplaceable
  room); 1 ⇒ place it, no prompt; 2+ ⇒ offer the choice. Deck empty ⇒ seal the
  door. Re-draft = bottom of deck, never out of the game. **Rooms never repeat.**
- **Placements are broadcast as facts, never snapshotted.** Every peer replays
  `_clt_place_room(door_id, def_id, origin, rotation)` onto the same fixed
  starting board; only the ORDER matters, and reliable RPCs already guarantee it.
  `_clt_offer_draft` ships only the room id — peers recompute the options.
- **All turn actions ride one wire entry**, `_srv_submit_action`; AI joins at
  `_server_perform`, below the ownership check. Never add a second entry point.
- Placements never change once made, so unlike `PlayerSlot`, `DungeonRoom` refs
  are safe to hold.
- All grid↔world conversion and all rotation maths goes through `BoardConfig`.
  Never open-code a `CELL_SIZE` multiply or re-derive the rotation.
- `BoardView`/`RoomView` are read-only views; the sim runs identically headless
  with them absent.

## Session API

Queries (any peer): `get_slot(id)`, `local_slot()`, `local_slot_id()`,
`is_local_slot(id)`, `human_slots()`, `taken_characters(except)`,
`can_start_match()`, `slots`, `phase`, `seat_count`, `match_seed`.

Intents (any peer): `request_set_character(id)`, `request_set_ready(bool)`,
`request_set_seat_count(3..6)`, `request_start_match()`, `notify_scene_ready()`,
`leave()`.

Signals: `state_changed`, `phase_changed(int)`, `join_rejected(String)`,
`all_peers_in_scene`.

Server-only: `server_open_lobby(name, seats)`, `server_end_match()`,
`server_return_to_lobby()`.

Phases: `MENU=0 → LOBBY=1 → IN_GAME=2 → POST_GAME=3 → LOBBY`.

## Gotchas already solved — do not reintroduce

- Autoload `class_name` collides with the singleton name → parse error. Also why
  `Session.Phase` is a valid *value* but not a valid *type hint*; annotate `int`.
- The server writes `phase` directly then broadcasts, so diffing the snapshot
  against `phase` finds no change on the host and it never swaps scenes.
  `Session` diffs against `_notified_phase` instead.
- Children `_ready()` before parents, and the host is often the last peer to
  report scene-ready — so the barrier release is **deferred one frame**.
  `game_hud.gd` connects in `_enter_tree` and guards renders with
  `is_node_ready()` for the same reason.
- `Net.kick()` checks the peer is still connected; ENet errors otherwise, and a
  rejected client closes its own socket first.
- `Net.shutdown()` restores an `OfflineMultiplayerPeer`, never null — a null
  peer makes every later `rpc()` error.

## Verify

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"
"$GODOT" --headless --quit-after 3 --path .     # parse check
"$GODOT" --headless --path . -- --solo          # full loop, one process
"$GODOT" --headless --path . -- --board         # board invariants, no sockets
"$GODOT" --path . -- --shot                     # renders → user://board_shot.png
```

New `class_name` scripts are invisible to a plain headless run until the project
is rescanned — the parse check reports bogus "Could not find type" errors.
Rescan once with `"$GODOT" --headless --editor --quit --path .`.

Networked (host + clients + drop + rejection): see `docs/networking.md` §14.
In-editor: `Debug → Run Multiple Instances` (preset to 2).
