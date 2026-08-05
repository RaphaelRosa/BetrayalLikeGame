# Networking Layer

The foundation this game is built on. It defines *who decides things*, *how a
decision travels*, and *who is sitting at the table*. Gameplay systems added
later should not need to invent any of that — they plug into the patterns here.

- **Engine:** Godot 4.7, high-level multiplayer (`MultiplayerAPI` + `ENetMultiplayerPeer`)
- **Model:** authoritative listen-server (the host plays as well as arbitrates)
- **Table:** 3–6 seats, chosen by the lobby owner; every seat without a human is played by an AI
- **Scale:** turn-scale state, not frame-scale — full snapshots, all reliable

---

## 1. Why this shape

This is a digital tabletop game, not a shooter. That drives every decision:

| Property | Consequence |
|---|---|
| Turn-based, low message rate | Full-state snapshots beat deltas. No interpolation, no prediction, no rollback. |
| The table is always full | Empty seats are AI, so the rules never need a "3-player variant". |
| A dropped player must not end the match | Seats outlive the people in them. A drop is a handover, not a hole. |
| Procedural content | One shared seed replaces megabytes of replicated level data. |

The whole session is a handful of small dictionaries, so the entire thing is
re-sent on every change. That trades a few hundred bytes for the elimination of
an entire bug class (partial updates arriving out of order).

---

## 2. Topology

```mermaid
flowchart TB
	subgraph HOST["Host process — authority"]
		direction TB
		HS["Session (autoload)<br/>seats · phase · seed"]
		HM["MatchController<br/>turn loop"]
		HD["AIDirector → AIAgent × N<br/>SERVER ONLY"]
		HU["UI: Lobby / HUD"]
		HD -->|"action"| HM
		HM <--> HS
		HU -->|"intent"| HS
	end

	subgraph C1["Client process"]
		CS1["Session (mirror)"]
		CM1["MatchController"]
		CU1["UI: Lobby / HUD"]
		CU1 -->|"intent"| CS1
		CM1 <--> CS1
	end

	subgraph C2["Client process"]
		CS2["Session (mirror)"]
		CM2["MatchController"]
	end

	HS -. "_clt_* facts (authority)" .-> CS1
	HS -. "_clt_* facts (authority)" .-> CS2
	CS1 -. "_srv_* intents (any_peer)" .-> HS
	CS2 -. "_srv_* intents (any_peer)" .-> HS
```

Clients hold a **read-only mirror**. They never write session state; they ask.
The AI lives only on the host — clients cannot tell an AI's move from a human's,
because both arrive as the same authority broadcast.

---

## 3. Autoloads

Declared in `project.godot` in dependency order. Each may only use the ones
above it, because Godot instantiates them in order and runs each `_ready()`
before adding the next.

| Autoload | Script | Owns | Knows about |
|---|---|---|---|
| `Catalog` | `scripts/data/character_catalog.gd` | The pickable characters (static data) | nothing |
| `Net` | `scripts/net/net_manager.gd` | The `MultiplayerPeer`, peer lifecycle signals | nothing |
| `Session` | `scripts/net/session.gd` | Seats, phase, seed — **the authority** | `Net` |
| `Flow` | `scripts/app/game_flow.gd` | Scene routing, the three "start a session" verbs | `Session` |
| `SmokeTest` | `scripts/dev/smoke_test.gd` | Headless test harness (inert without CLI args) | all |

`Net` deliberately knows nothing about seats or gameplay, so the transport can
be swapped (ENet → WebRTC → Steam) without touching game logic.

> **Autoload scripts must not declare `class_name`.** A `class_name` matching an
> autoload's name makes Godot fail with *"hides an autoload singleton"*. This is
> also why `Session.Phase` works as a *value* but not as a static *type hint* —
> annotate phase parameters as `int`.

---

## 4. The seat model

A **seat** (`PlayerSlot`) is a stable, match-long identity. Who drives it can
change at any moment.

```gdscript
slot_id      # 0..seat_count-1, NEVER changes during a match
peer_id      # 1 = host, >1 = remote human, 0 = AI
display_name
character_id # unique across the table
is_ready
```

**Gameplay code keys off `slot_id`, never `peer_id`.** That single rule is what
makes drop-in/drop-out free.

```mermaid
stateDiagram-v2
    [*] --> AI: table created / resized up
    AI --> Human: peer sends hello and is seated
    Human --> AI: peer disconnects (character is kept)
    AI --> [*]: table resized down
    Human --> [*]: table resized down (relocated first)
```

Rules the server enforces:

- Seats are handed out **lowest free index first**, so seat order stays stable.
- A joining human takes over an **AI seat**, inheriting its character.
- A disconnecting human's seat **reverts to AI**, keeping its character — the
  table is never short a player, mid-match or otherwise.
- Characters are **unique per match**; the catalog must hold at least
  `NetConfig.MAX_PLAYERS` entries.
- Only the **lobby owner** resizes the table, and only in `LOBBY`. Shrinking
  relocates humans out of doomed seats and is refused outright if there are more
  humans than requested seats.

---

## 5. Phases and scene routing

The scene tree is a **pure function of `Session.phase`**. Nothing else in the
project calls `change_scene_to_packed`, so host and clients always converge on
the same screen.

```mermaid
stateDiagram-v2
	[*] --> MENU
	MENU --> LOBBY: host / join / solo
	LOBBY --> IN_GAME: host starts (all humans ready)
	IN_GAME --> POST_GAME: final round resolved
	POST_GAME --> LOBBY: server, after ~5s
	LOBBY --> MENU: leave / host quit
	IN_GAME --> MENU: leave / host quit
```

| Phase | Scene |
|---|---|
| `MENU` | `scenes/main_menu.tscn` |
| `LOBBY` | `scenes/lobby.tscn` |
| `IN_GAME` | `scenes/game.tscn` |
| `POST_GAME` | *(no change — results are shown in place)* |

> **Gotcha, already handled:** the server writes `phase` directly and *then*
> broadcasts, so diffing the incoming snapshot against `phase` finds no change
> on the host and the host never swaps scenes. `Session` diffs against
> `_notified_phase` — the last phase actually announced — instead.

---

## 6. RPC conventions

Two prefixes, no exceptions:

| Prefix | Direction | Annotation | Rule |
|---|---|---|---|
| `_srv_*` | client → server | `@rpc("any_peer", "call_remote", "reliable")` | **Untrusted.** Re-check `Net.is_server()`, resolve the sender with `multiplayer.get_remote_sender_id()`, validate everything. |
| `_clt_*` | server → clients | `@rpc("authority", "call_local", "reliable")` | A statement of fact. `call_local` means the host runs the identical handler. |

Public `request_*` wrappers branch instead of calling `rpc_id(1, …)` on the
host, so the host's own input takes an unambiguous path:

```gdscript
func request_set_ready(ready: bool) -> void:
    if Net.is_server():
        _server_set_ready(Net.local_peer_id(), ready)   # direct, no wire
    else:
        _srv_set_ready.rpc_id(NetConfig.HOST_PEER_ID, ready)
```

### RPC inventory

| RPC | Node | Payload |
|---|---|---|
| `_srv_hello` | `Session` | display name — triggers seating |
| `_srv_set_character` | `Session` | character id |
| `_srv_set_ready` | `Session` | bool |
| `_srv_set_seat_count` | `Session` | int (host only, server-checked) |
| `_srv_start_match` | `Session` | — (host only, server-checked) |
| `_srv_scene_ready` | `Session` | — (scene-load barrier) |
| `_clt_sync_state` | `Session` | **full snapshot**: phase, seed, seat count, all seats |
| `_clt_all_in_scene` | `Session` | — (barrier released) |
| `_clt_rejected` | `Session` | reason string |
| `_srv_submit_action` | `MatchController` | action dictionary — the ONE untrusted entry, however many verbs the UI grows |
| `_clt_begin_turn` | `MatchController` | turn index, round |
| `_clt_resolve_turn` | `MatchController` | seat, points, flavour |
| `_clt_match_over` | `MatchController` | standings |

---

## 7. Connection and seating

A peer completing the ENet handshake is **not** seated. It must introduce
itself first, which gives the server one clean place to accept or refuse.

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant N as Net (client)
    participant S as Session (server)

    C->>N: Flow.join_game(name, address)
    N->>S: ENet handshake
    S-->>S: peer_connected — deliberately does nothing
    N->>C: connected_to_server
    C->>S: _srv_hello(name)

    alt a free (AI) seat exists
		S->>S: seat peer, inherit the seat's character
		S-->>C: _clt_sync_state(snapshot)
		Note over C: phase flips to LOBBY → Flow loads the lobby scene
	else every seat holds a human
		S-->>C: _clt_rejected("Match is full (3/3 players).")
		Note over C: client closes its own socket, returns to MENU
		S->>S: kick() after a 0.4s flush window
	end
```

The flush window exists because closing the socket immediately would discard the
undelivered rejection reason. `Net.kick()` also verifies the peer is still
connected first — a rejected client usually leaves on its own, and ENet errors
on disconnecting an unknown peer.

---

## 8. Starting a match — the scene-load barrier

The single most important piece of timing in the whole layer.

`MatchController` lives at `/root/Game/MatchController`. RPCs resolve **by node
path**, so a broadcast sent before a peer has finished loading `game.tscn` hits
a node that does not exist yet and is dropped with an error.

The barrier is handled in `Session` (an autoload, so it always exists) rather
than in the match scene (which is exactly the thing that might not).

```mermaid
sequenceDiagram
	autonumber
	participant H as Host
	participant S as Session (server)
	participant A as Client A
	participant B as Client B

	H->>S: _srv_start_match / direct
	S->>S: match_seed = randi(); phase = IN_GAME
	S-->>H: _clt_sync_state
	S-->>A: _clt_sync_state
	S-->>B: _clt_sync_state
	Note over H,B: every peer loads game.tscn independently

	H->>S: notify_scene_ready()
	A->>S: _srv_scene_ready
	B->>S: _srv_scene_ready
	Note over S: all human seats accounted for
	S-->>H: _clt_all_in_scene (deferred one frame)
	S-->>A: _clt_all_in_scene
	S-->>B: _clt_all_in_scene
	Note over H,B: MatchController starts the turn loop
```

Two refinements that are easy to get wrong:

- **The release is deferred by one frame.** Child nodes run `_ready()` before
  their parents, and the host is often the *last* peer to report — from inside
  its own match scene's `_ready()`. Releasing synchronously would run the turn
  loop while that scene was still building itself.
- **The barrier latches.** A player dropping in mid-match is released
  individually via `rpc_id`, instead of re-firing the broadcast for everyone.

---

## 9. The turn loop

```mermaid
sequenceDiagram
    autonumber
    participant M as MatchController (server)
    participant D as AIDirector
    participant P as All peers

    M->>P: _clt_begin_turn(index, round)
    Note over P: every peer hands the seat its movement budget<br/>HUD enables its buttons only for the local seat

    loop until the turn ends — a turn is a budget of actions
        alt seat is human
            P->>M: _srv_submit_action({kind:"move"|"explore"|"place"|"end_turn"|…})
            M->>M: sender owns the active seat?
        else seat is AI
            M->>D: request_turn(slot, context)
            D->>D: agent.decide_turn() then think_time(action) delay
            D->>M: action_ready(slot, action)
        end

        M->>M: _server_perform(slot, action)  ← single funnel
        Note over M,P: "move" and "explore" cost one action each and NEITHER ends<br/>the turn — and "explore" walks the piece through into the room<br/>it revealed. It ends on "end_turn", or when the seat has no<br/>legal action left. See docs/board.md §5 and §6.
    end

    M->>P: _clt_resolve_turn(slot, points, flavour)
    M->>P: _clt_begin_turn(next index, round)

    Note over M,P: after the last seat of the last round
    M->>P: _clt_match_over(standings)
```

`_server_perform` is the **only** place a turn action is applied, and
`_srv_submit_action` is the only untrusted wire entry into the match, however
many verbs the UI grows. Humans reach the funnel through an RPC (after their
peer id is checked against the active seat), AI through a signal, and nothing
downstream branches on which. That is the property to preserve as real mechanics
land — an AI's action and a human's are the same dictionary.

`AIDirector` guards its own asynchrony with a token: a think-timer that fires
after the turn already moved on (or after a human dropped into that seat) is
discarded rather than applied.

An AI seat has no UI to press twice, so the server asks it again after every
action it spends. That loop is bounded by the budget, which only ever goes down
— and the agent only ever picks from options the server already narrowed to the
legal ones, because a dropped AI action would be a turn nobody ends.

---

## 10. Disconnection and AI takeover

The hardest real case: the loop is blocked waiting on a human who vanishes.

```mermaid
sequenceDiagram
    autonumber
    participant B as Bob (seat 2)
    participant S as Session (server)
    participant M as MatchController
    participant D as AIDirector

    Note over M: waiting on seat 2 to act
    B--xS: connection lost
    S->>S: seat 2 → AI, character kept
    S->>M: state_changed
    M->>M: active seat is now AI and nothing is pending
    M->>D: ensure_agent(2) then request_turn(2)
    D->>M: action_ready(2, action)
    M->>M: the match continues
```

Verified end-to-end: a client that holds the very first turn, never acts, then
disconnects, is taken over by the AI which plays out all of its remaining turns.
The other peers see one uninterrupted, identical match log.

Host departure is not migration — the host leaving ends the session and every
client returns to the main menu.

---

## 11. Determinism and the shared seed

`Session.match_seed` is generated once by the server and shipped in the state
snapshot. Everything reproducible is derived from it locally, so **no packets
are spent on generated content**.

```gdscript
var rng := RandomNumberGenerator.new()
rng.seed = Session.match_seed
turn_order = NetConfig.deterministic_shuffle(ids, rng)   # identical on all peers
```

Rules:

- Use an explicitly seeded `RandomNumberGenerator`, never the global functions.
- **Never `Array.shuffle()`** — it uses the global RNG and will desync peers.
  Use `NetConfig.deterministic_shuffle()`.
- Derive per-entity streams from the shared seed (`hash("%d:%d" % [seed, id])`),
  as `AIAgent.setup()` does, so seats differ from each other yet a replayed
  match makes identical decisions.
- Anything that *cannot* be derived deterministically must be broadcast by the
  server as a fact.

The dungeon uses the *last* of those rules rather than the first. Where the room
deck sits is derived from the seed, but where rooms go is a player decision, so
the board is not generated — it is grown from a fixed starting tile by a stream
of broadcast placement facts. See [board.md §6](board.md#6-replication-facts-not-snapshots).

---

## 12. Solo play is not a special case

"Play Solo" installs an `OfflineMultiplayerPeer`. Godot then reports
`is_server() == true` with unique id 1, so **every code path is the networked
one** — same phases, same barrier, same authority checks, zero packets.

The only accommodation is in the three broadcast helpers, because `rpc()` has no
transport to travel over:

```gdscript
if Net.is_online():
    _clt_sync_state.rpc(snapshot)
else:
    _clt_sync_state(snapshot)     # same handler, called directly
```

`Net.shutdown()` also restores an `OfflineMultiplayerPeer` rather than leaving
`multiplayer_peer` null, which would make every later `rpc()` push errors.

---

## 13. Adding a new networked action

The recipe, in `MatchController` or any scene node with an identical path on all
peers:

```gdscript
# 1. Local intent — the ONLY thing the UI calls.
func request_move(room_id: int) -> void:
    if not can_act_locally():
        return
    if Net.is_server():
        _server_move(Net.local_peer_id(), room_id)
    else:
        _srv_move.rpc_id(NetConfig.HOST_PEER_ID, room_id)

# 2. Wire entry point — untrusted, resolves the sender, nothing else.
@rpc("any_peer", "call_remote", "reliable")
func _srv_move(room_id: int) -> void:
    if not Net.is_server():
        return
    _server_move(multiplayer.get_remote_sender_id(), room_id)

# 3. Validation + mutation, server-side. The single funnel.
func _server_move(peer_id: int, room_id: int) -> void:
    var slot := Session.get_slot(current_slot_id)
    if slot == null or slot.peer_id != peer_id:
        return              # not your turn
    if not _is_legal_move(room_id):
        return              # not a legal move
    if Net.is_online():
        _clt_moved.rpc(slot.slot_id, room_id)
    else:
        _clt_moved(slot.slot_id, room_id)

# 4. The fact. Runs identically on every peer, host included.
@rpc("authority", "call_local", "reliable")
func _clt_moved(slot_id: int, room_id: int) -> void:
    ...
```

To let the AI perform the same action, have `AIAgent.decide_turn()` return
`{"kind": "move", "room": id}` and route it into `_server_move` — do **not**
give the AI its own mutation path.

Checklist:

- [ ] `_srv_*` re-checks `Net.is_server()` and uses `get_remote_sender_id()`
- [ ] Ownership check: does this peer own the seat it is acting for?
- [ ] Legality check: server-side, never client-side only
- [ ] Broadcast branches on `Net.is_online()` so solo still works
- [ ] Nothing sent before `Session.all_peers_in_scene`
- [ ] No `Array.shuffle()`, no global RNG
- [ ] No cached `PlayerSlot` references (snapshots rebuild them — use `Session.get_slot()`)

---

## 14. Testing

### Headless (fast, scriptable, no GUI)

`scripts/dev/smoke_test.gd` is an autoload that stays inert unless a mode is
passed after `--`:

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Full loop, one process, no sockets
"$GODOT" --headless --path . -- --solo

# Three-seat networked match, one player drops mid-turn, one gets rejected
"$GODOT" --headless --path . -- --host --quit-after=40 &
sleep 3
"$GODOT" --headless --path . -- --client --name=Alice &
"$GODOT" --headless --path . -- --client --name=Bob --no-play --quit-after=14 &
"$GODOT" --headless --path . -- --extra &     # 4th human → refused
wait
```

`--no-play` makes a client go unresponsive on its turn, which is how the AI
takeover path gets exercised.

**What to read in the output.** Every peer prints four fingerprints when the
match ends, over state that is replayed from facts and never snapshotted:

```
BOARD   rooms and doors        BoardGrid.fingerprint()
PAWNS   pieces and traits      PawnRoster.fingerprint()
ITEMS   satchels and floors    Inventory.fingerprint()
CURSES  the dread              CurseTrack.fingerprint()
```

All four must be identical across every peer. Any one of them differing means
replay diverged, and *which* one narrows it to a system immediately.

### In the editor

`Debug → Run Multiple Instances` is preconfigured for 2 windows
(`project.godot` → `[debug] multirun/*`). Host in one, join `127.0.0.1` in the
other. Raise the window count to test a fuller table.

---

## 15. Deliberately out of scope

Known gaps, listed so nobody mistakes them for oversights:

| Gap | Note |
|---|---|
| No authentication | `SceneMultiplayer.auth_callback` is the hardening path — password, version check, ban list — before seating. |
| No host migration | Host leaves → session ends. A dedicated-server mode is the cleaner answer than migration. |
| No mid-match state catch-up | A drop-in gets seats and seed, not accumulated scores. Add a `_clt_full_match_state` sent via `rpc_id` on seating. |
| No reconnection window | A dropped player's seat becomes AI immediately. A grace period reserving the seat by a token would be a small addition. |
| No protocol versioning | Snapshot keys are short and tolerant, but there is no explicit version handshake. |
| No frame-scale replication | Nothing here suits moving units. Use `MultiplayerSynchronizer` / `MultiplayerSpawner` for that, alongside — not instead of — this layer. |
| No rate limiting | A malicious client can spam intents. Cheap to add in the `_srv_*` handlers. |
