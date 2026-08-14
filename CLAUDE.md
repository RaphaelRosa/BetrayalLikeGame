# CLAUDE.md

Godot 4.7 multiplayer dungeon crawler with tabletop feel. 3–6 seats per match
(lobby owner picks); every seat without a human is played by an AI.

Deep dives: `docs/networking.md`, `docs/board.md`, `docs/items.md`,
`docs/dice.md`, `docs/events.md`, `docs/haunt.md`, `docs/ui.md`. This file is the
working minimum.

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
`DungeonRoom`, `DungeonDoor`, `BoardGrid`, `Pawn`, `PawnRoster`, `Traits`, `Dice`,
`TraitRoll`, `ItemDef`, `ItemCatalog`, `ItemDeck`, `ItemEffects`, `Item`,
`Inventory`, `RoomSymbol`, `EventDef`, `EventCatalog`, `CurseDef`,
`CurseCatalog`, `CardDeck`, `CurseTrack`, `HauntSide`, `HauntDef`,
`HauntCatalog`, `HauntGoal`, `HauntState`, `FoeDef`, `FoeCatalog`, `Foe`,
`FoeRoster`, `RoomView`, `BoardView`, `PawnView`,
`PawnAnimation`, `RoomArtScaffold` (`@tool`, editor-only), `Locale`, `UiSkin`, `UiMotion`,
`FramedPanel` (`@tool`), `HudStage`, `CardView`, `CardStage`, `DiceView`,
`TurnBanner`, `PhaseHerald`, `CurseRoll`, `MatchResult`, `CharacterSheet`,
`TraitTrack`, `CharacterPortrait`.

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
  `Vector2i(1, 3)` is 1 column × 3 rows. It also carries a `RoomSymbol` — what
  happens the first time somebody walks in — written out even when it is `NONE`,
  because a quiet room is a decision. See "Rooms that do something".
- The **entrance** is placed at `BoardConfig.ENTRANCE_ORIGIN`, never drafted —
  every seat starts on the same tile and it is identical every match.
- **A pawn stands in a room, not on a cell**; cells give rooms a size and shape.
- **Touching ≠ connected.** Rooms are neighbours in play only when two door
  sockets meet. Ask `BoardGrid.neighbours(room_id)`, never a footprint test.
- **Key off `room_id`** (index in `BoardGrid.rooms`, entrance is 0) and
  `def_id` — the board's equivalents of `slot_id`/`character_id`.
- **Draft flow** (server-side, `RoomDeck` is server-only): draw → 0 legal
  placements ⇒ bottom of deck, draw again (the player never sees an unplaceable
  room); 1 ⇒ place it, no prompt; 2+ ⇒ offer the choice of *where*. Deck empty ⇒
  seal the door. A room sent to the bottom stays in the game. **Rooms never
  repeat.**
- **There is no re-draft.** Cycling the deck is the pre-check's job, never the
  player's: by the time a room is offered it is already placeable here, so the
  only choice left is Rotate and Place. Re-rolling a room that fits would make
  every draft a slot machine.
- **Placements are broadcast as facts, never snapshotted.** Every peer replays
  `_clt_place_room(door_id, def_id, origin, rotation)` onto the same fixed
  starting board; only the ORDER matters, and reliable RPCs already guarantee it.
  `_clt_offer_draft` ships only the room id — peers recompute the options.
- **All turn actions ride one wire entry**, `_srv_submit_action`; AI joins at
  `_server_perform`, below the ownership check. Never add a second entry point.
- Placements never change once made, so unlike `PlayerSlot`, `DungeonRoom` refs
  are safe to hold.
- All grid↔world conversion and all rotation maths, **including where a pawn
  stands inside a room** (`pawn_stand`), goes through `BoardConfig`.
  Never open-code a `CELL_SIZE` multiply or re-derive the rotation.
- `BoardView`/`RoomView` are read-only views; the sim runs identically headless
  with them absent.
- Room **art** is a scene under `scenes/rooms/`, never code — an optional `"art"`
  path on the `RoomCatalog` entry, kept a path (not a `PackedScene`) so the
  catalog stays loadable headless. It **dresses only**: floor, walls and sealed
  doors stay `RoomView`'s, because door state is per-placement. Art is moved into
  place by `BoardConfig.room_transform()` — never open-code it. `RoomArtScaffold`
  is the `@tool` node that generates the shell to dress against; it calls
  `RoomView.build_template()` rather than re-deriving geometry, and frees its
  `Shell` at runtime. See `docs/board.md` §4.
- Every room is dressed from the vendored Synty packs under `assets/synty/`
  (each has a `README.md`, and those are the contract). Props are **metre-scale,
  pivot on the floor** — the same scale the pieces are drawn at, so never scale a
  pack to fit the board. **Every collider is stripped on the way in**; keep it
  that way, there are no physics bodies anywhere in this game. Art must stay
  inside the `TILE_INSET` tile and out of the middle, where the pieces stand —
  `--art` measures both.
- Vendored art lives in **git-lfs** (`.gitattributes` tracks by extension).
  Godot's own `.tscn` / `.tres` / `.import` deliberately do not: they diff, and a
  scene you cannot open without a second server is a bad trade.
- Interface art is vendored the same way but under `assets/ui/`, and unlike the
  3D packs it IS resized on the way in — a `StyleBoxTexture` draws its corners at
  the texture's own pixel size, so a 1024 px frame puts a 128 px ornament on a
  1280 px screen. See `assets/ui/README.md`.

## Pawns and the turn

One `Pawn` per seat, all starting in the entrance, all keyed off `slot_id` —
never `peer_id`, so a drop leaves the piece exactly where it stood. `PawnRoster`
holds them and owns every legality question. Deep dive: `docs/board.md` §6.

- A pawn stands **in a room**: `room_id` is the whole of its position. Where it
  is *drawn* inside that room is `BoardView`'s business alone.
- A turn is a budget of **actions**, and everything costs one. `_clt_begin_turn`
  sets `actions_left = Pawn.action_budget()` — the pawn's **live Speed**, so
  damage costs a piece actions; a step to a **linked** neighbour is one, opening a
  door is one. Never ask "do the footprints touch" — ask `BoardGrid.neighbours()`.
- **Neither moving nor exploring ends the turn.** It ends when the seat says so,
  or when `MatchController.has_action_left()` is false. `_spend_action()` is the
  only place the budget goes down, whatever it was spent on. A carried usable
  item counts as something left to do, or a `+1 action` item could never be spent
  at nought actions.
- **A turn that drew a card does not roll straight into the next.** The server
  holds the whole table for `MatchController.card_beat(slot_id)` before beginning
  the next turn — a draw HALTS the pawn, so without it the card and the next seat's
  turn arrive in the same breath. Held server-side, because a pause each client took
  for itself is a pause each takes at a different moment. `_turn_open` closes the
  gap on every peer and is DERIVED from `_clt_resolve_turn` / `_clt_begin_turn`,
  never sent. A card nobody at a keyboard drew is held far longer — see "Cadence".
- **But drawing a card stops the piece where it stands** — `PawnRoster.halt()`
  takes the whole remaining budget, and it is the only thing that does. Not the
  same as ending the turn: the free verbs survive it. See "Rooms that do
  something".
- **Opening a door needs a pawn standing in its room** *and* an action to pay for
  it. Free doors would mean parking on the entrance and opening all six every
  turn — movement would be pointless and the deck gone in three turns.
- **You step through the door you open**, into the room that appears. Not a
  choice, so not a separate action — `PawnRoster.place_in()`, which skips the
  move checks on purpose. It is what makes exploring a journey instead of a
  starburst. Derived inside `_clt_place_room` on every peer, never broadcast: a
  fact that can be derived must not be sent. A sealed door has nowhere to step,
  so the pawn stays and the action is still spent.
- The roster replicates exactly like the board: **never snapshotted**. Every peer
  builds the identical starting roster and replays `_clt_move_pawn`. The budget
  never crosses the wire — every peer spends it in the same handler.
- The AI is handed only what is already legal (`move_targets`, `doors_here`). A
  dropped AI action is a turn nobody ever ends.
- Character traits live in `Catalog` as **tracks** — see Dice below. A
  character's model is a scene (optional `"art"` path), never code — the same
  contract rooms have. All eight have one, under `scenes/pawns/`.
- **A piece is a model on a base.** `PawnView` always builds the base disc, model
  or not: the base carries the *seat's* colour, and with a model on top it is the
  only thing that does. Pieces walk (`PawnAnimation`) and **face where they
  walk** — only the model turns, never the base or the highlight.
- **A piece walks through the doors, never across the walls.** `BoardGrid.route()`
  is a BFS over the door graph; `BoardView` turns it into doorways and `PawnView`
  follows them. The search is for the VIEW, which is allowed to fall behind a fast
  seat — the rules only ever move a piece to a neighbour.
- **No vendored pack ships a single animation clip**, so `idle` and `walk` are
  built in code. A swing is authored about an axis in the *skeleton's* space and
  converted per bone; never hand-tune a quaternion, and never assume the bind
  pose is a resting pose (it is a T). `--pawns` is the only view that can tell a
  walk cycle from a broken one.
- **A turn action is a verb then a target.** The HUD menu (Move / Open Door / End
  Turn — there is no Search) sets the verb; `BoardView.begin_pick(kind, ids)` lights up the targets and
  reports the click. The view decides nothing — the server re-checks both. Cancel,
  right-click and Escape all back out.
- Picking is `BoardConfig.ray_floor_distance()` against `y == 0`, never a physics
  raycast — no collision shapes anywhere, so room art can never block a click.
- **The player owns the wheel, a right-drag and a left-drag, and nothing else
  about the camera.** Zoom is a FACTOR on the framed size, orbit is an OFFSET on
  `CAMERA_YAW_DEGREES`, and the slide is a CENTRE of its own — so all three
  compose with the auto-framing that fires on every turn, placement and pick
  instead of being wiped by it. The pitch never moves.
- **Both mouse buttons mean two things and neither press can tell them apart** —
  right-click cancels a pick, left-click takes the target. So a press only starts
  watching and the RELEASE decides: inside `ORBIT_DEADZONE` it was a click, past
  it a drag. Deciding at the press closed the menu under every orbit and would
  walk the piece out from under every slide. `_camera_basis()` is the one place
  the yaw is known; the ray comes off the camera, so picking needs no angle of
  its own.
- **Sliding is the one verb that can lose the player, so ONE key answers it.**
  Space (`BoardView.recentre()`) puts the board back on whatever is happening and
  undoes the zoom with it; the orbit is left alone, because an angle is a
  preference and not a place. While the board is held aside the SIZE still follows
  the turn and only the centre is the player's, and that centre is clamped to
  `PAN_OVERSHOOT` past the dungeon's edge. The zoom's ceiling is DERIVED — as far
  out as it takes to hold the whole board — from the same `_fit_size()` the
  framing uses, so "show me all of it" is always reachable. The HUD's Back to the
  Action button is the same verb for a hand on the mouse, shown only while
  `adrift_changed` says so, and **every HUD button is `FOCUS_NONE`** or a focused
  Button eats the key.
- **Art faces +Z**, and this pack needs no correction to do it. The pawn scenes
  carried a half-turn on the assumption it faced -Z; the result was eight pieces
  that walked backwards and turned their backs on the character select.
- **`PawnView.walk_along()` APPENDS.** The route was computed from the room the
  piece is logically leaving and the walk in progress ends there, so the two join
  up — which is what keeps a piece going through doorways. Replacing drew a fresh
  straight line from wherever the piece happened to be, across whatever was in
  between. Bounded by `MAX_QUEUED`, past which it catches up in one step.
- **Every HUD container is `mouse_filter = IGNORE`.** A full-screen `Control` at
  the default `STOP` swallows every board click; only buttons take the mouse. See
  "The interface" below — `TextureRect` is the one that catches people out.

## Dice and traits

A character is four **tracks** — Might, Speed, Wits, Nerve — and a roll is a trait
plus a task. Deep dive: `docs/dice.md`.

- The die is `0 0 1 1 2 2`, so **N dice average N**: a trait's number is the
  number it tends to roll, and a tier like "5+" means the same thing at any scale.
  Ceiling of `Dice.MAX_DICE` (8).
- A trait is a **track a clip slides along**, not an integer. Index 0 is the skull
  and holds 0; values never fall as the index rises; a clip never starts at the
  top. A pawn stores the **index** — the track is content and identical everywhere.
- **Speed doubles as the turn budget** (`Pawn.action_budget()`), so damage costs a
  piece actions. `Catalog.speed_of()` now means only "starting Speed".
- **Traits are not rolls.** A trait is what you *have*; an `ItemCatalog.ROLLS` tag
  is what you are *doing*. You roll Wits for a `lore` check. `--dice` asserts no
  roll tag is ever also a trait name.
- **A modifier is worth an extra die, not an extra point** — that keeps a roll's
  scale tied to the dice in front of it. `MatchController.dice_for_roll()` is the
  sum and **any peer can ask it**; the HUD must be able to agree with the server.
- **Only the server rolls**, from its own stream (`_roll_rng`, separate from the
  decks and the seat order). The **faces** cross the wire, never the total — a
  total cannot be rerolled. `server_roll()` → `_clt_roll`.
- **An event's dice are thrown by hand.** The card comes up, a Roll button appears
  under it once the reveal finishes, and nothing happens until the seat presses it
  (an AI presses its own after a think delay). Then the faces land and stand there
  for `MatchController.ROLL_BEAT` before the rung lights — three moments instead
  of one frame in which everything was already true. The turn cannot end while
  dice are owed, and `owes_roll()` is derived on every peer from the mirrored card
  state, never sent.
- **Rolling and its consequence are two facts.** Act on the returned number on the
  server and broadcast what it *meant* separately (`server_shift_trait()` →
  `_clt_shift_trait`, delta not value).
- **Nothing can die yet.** `MatchController.is_lethal()` is false, so damage
  clamps one step above the skull. It is a question, not a constant: it is the one
  line that flips, and the turn loop already respects a dead pawn.
- Scoring is still a placeholder, but now a real one: a turn is worth what the
  seat rolls at the end of it — **except a turn that drew a card, which is worth
  the card and throws NO score dice**. The ritual ends card → curse roll →
  transition, and a trait roll after the curse roll read as the card's dice
  landing out of order (`_card_turn`, mirrored like `_turn_open`; `--flow`
  asserts nothing rolls once a turn's card is done).

## Items

`Inventory` holds every seat's satchel (`CAPACITY = 3`), keyed off `slot_id`.
Same fact-replay contract as the board and the roster — **never snapshotted**.
Deep dive: `docs/items.md`.

- **There is no Search action.** The reference has none, and a verb that bought a
  draw for one action undercut the whole point of the item symbol — that finding
  something costs you the rest of your turn. An item enters the game one way: a
  room's `ITEM` symbol, which halts the piece that discovered it.
- **Take costs one action. Use / Give / Drop are free**, because each strictly
  reduces what the seat holds, so no seat can take unboundedly many in one turn —
  that bound is what lets the AI be re-asked after every one without the turn
  hanging. Take costs precisely because it *adds*: free drop + free take would be
  an unbounded loop.
- Only the item symbol's outcome comes from the server (`ItemDeck` is
  server-only). Everything else is **derived on every peer** from the fact alone —
  including *which room* an item was dropped in or taken from, from the roster.
- `item_uid` comes from grant order, exactly like `room_id` comes from placement
  order. Never sent.
- Give needs both pieces **in the same room**. It is one-way; two gives make a
  trade. There is no accept prompt yet.
- **Dropped items stay in the room** for anyone passing through. Nothing ever
  returns to the pool, so `pool_left()` only falls — a table that has found
  everything must trade and scavenge. A *used-up* item leaves the game instead of
  landing on the floor.
- `Inventory.fingerprint()` sorts floor rooms before hashing — `Dictionary`
  iteration order is not part of the contract, and two peers must hash in the
  same order.
- **`ItemEffects` is the extension point.** A behaviour is a tag on the `ItemDef`,
  resolved by one `match` arm. Effects mutate sim objects only, take a `context`
  dictionary (add a key, don't change call sites), and **must never use RNG** —
  they run inside `_clt_*` on every peer. If an effect needs a die, the server
  rolls it and passes the result as an argument.
- **The economy invariant**, validated in `ItemEffects.authoring_errors()`: an
  item may never grant more actions than the halt that delivered it took. One
  hands back a fraction of a stopped turn; two would make walking into item rooms
  the fastest way to have a long one.
- `modifiers` are inert: nothing rolls dice yet. The vocabulary is fixed and
  typo-checked (`ItemCatalog.ROLLS`) so items authored now already answer
  `Inventory.roll_bonus()` when something finally rolls.

## Rooms that do something

Every room says in its corner what happens the **first time** somebody walks into
it: an event, an item, a curse, a boon, or nothing. This is Betrayal at House on the
Hill's discovery loop; the omen is called a **curse** here and the haunt roll the
**curse roll**. Deep dive: `docs/events.md`.

- A room is **discovered once**, by whoever opened the door onto it, in the same
  breath as stepping through. Walking back in later does nothing — that is what
  makes exploring the risk and moving the safe thing.
- **A room deals `CARDS_OFFERED` cards FACE DOWN and the seat picks one.** Fewer
  when the deck holds fewer; the ones not taken go back *under* it. Only the COUNT
  crosses the wire (`_clt_offer_cards`) — a deck's remaining size is the one thing
  about it a client cannot derive — and only the chosen card is ever named. A seat
  with a pick pending may do **nothing else**: the halt does not arrive until a
  card is turned over, so without that rule a seat could walk away from its own
  choice on the budget it still had.
- **`RoomSymbol` is content** on the `RoomDef`, identical everywhere and never
  sent. Only *which card came off the deck* is broadcast. `EventDeck`/`CurseDeck`
  are `CardDeck`s and **server-only**, like `RoomDeck` and `ItemDeck`.
- **Drawing a card stops the piece where it stands** — `PawnRoster.halt()`, the
  rest of the budget gone. That is the tabletop's rule and it is the only brake
  on exploration: without it a speed-5 seat strips five doors a turn and the deck
  is gone in three rounds. Free satchel verbs survive it; the turn ends itself a
  moment later. A room that turns up **empty-handed draws nothing and so does not
  halt** — the brake is on the card, not the symbol.
- **A `BOON` is the one symbol with no deck**: the discoverer gains one step of
  the trait named on the `RoomDef` (`boon_trait`) and walks on — no card, no
  halt. Fully derivable, so it resolves inside `_clt_place_room` on every peer
  and nothing about it is ever sent. `RoomSymbol.draws_card()` is the gate that
  keeps it out of the deck path.
- **An event is a roll and a ladder.** Trait + situation, then the highest rung
  the total reached. The bottom rung is always `at: 0`, so a roll of nothing
  lands somewhere. Outcomes shift traits (in `Traits.ALL` order) and may turn up
  an item. Resolved events go to the **bottom** of the deck; the deck never dries.
- **A curse is a bargain and a clock.** It bites once, modifies rolls forever
  (negatives allowed and used — otherwise an omen with no haunt is pure upside),
  and cannot be dropped, given or spent. `CurseTrack` sits beside `Inventory`
  because `take()` has no counterpart.
- **The curse roll** is at the end of any turn a curse came up in, once however
  many came up: `CurseTrack.ROLL_DICE` (6) against the number drawn, and it must
  *beat* it. Not a trait roll — nobody's character is tested — so it is its own
  fact, not a `TraitRoll`, and nothing carried helps.
- **And it is thrown by hand.** The turn does not end; it STOPS, `owed_curse_slot`
  goes out, and nothing happens until the seat on the clock presses. Same shape as
  an event's dice and for a stronger reason. `_curse_in_flight` guards the
  `ROLL_BEAT` between the throw and the verdict — without it a client that
  re-submitted End Turn in that window was handed the dice twice.
- **The throw and the verdict are two facts.** `_clt_curse_roll` carries the faces
  and decides nothing; `_clt_settle_curse` carries nothing at all, because every
  peer compares the same mirrored faces against the same count. `CurseRoll` says
  what is being rolled FOR before, and relief or dread after.
- **Thirteen curses is the design, not a round number.** Six dice cannot pass 12,
  so the thirteenth is a certainty. `CurseCatalog.validation_errors()` holds the
  two numbers together.
- `MatchController.haunt_enabled()` is now **true**, and the break is the whole
  boundary between the two halves of a match. See "The haunt" below.
- The **outcome index crosses the wire**; the shifts do not. A roll and what it
  *meant* are two facts — the same call `server_shift_trait()` makes.
- `CurseTrack` is **never snapshotted** and is fingerprinted alongside the other
  three.

## The haunt

The second half of a match. Deep dive: `docs/haunt.md`.

- **There is no round cap on the exploration.** The tabletop has none, and a match
  that stopped after three rounds was ending on a number rather than on anything
  that happened. It ends when the curse track breaks and nothing else — so how
  long it lasts is **how many rooms carry a curse symbol**, and that is the only
  tuning lever there is.
- Which means exactly one thing could hang a match: a dungeon out of doors before
  the roll ever came up short. `CurseTrack.force_break()` is the answer and it is
  a **rule, not a timeout** — when there is nothing left behind any door, the
  waiting is over. `--haunt` asserts it.
- **The reveal is content.** The curse that broke the track names the haunt
  (`HauntCatalog.REVEAL`), that names the monsters and where they stand, and that
  names a goal for each side. **Not one byte of it crosses the wire** — the curse
  is already on the track and the rest is a table. One broadcast fact becomes a
  whole second half of a match on every peer independently.
- **`is_lethal()` answers `HauntState.running()`.** That is the line the whole
  clamp in `Traits` was written as a question against. A dead piece still comes
  round on the clock and its turn is that it does not get up — an ordinary turn
  that ends immediately, never a skipped seat, or the doom would stop running.
- **A fight is the tabletop's opposed roll.** Both throw Might, higher total hurts
  lower by the *difference*, a tie hurts nobody, and **who attacked decides only
  who paid the action** — winning a fight you did not start is the point of a
  cornered piece. The seat's half goes through `dice_for_roll()`, so `combat`
  modifiers finally pay; a monster's does not, because it carries nothing.
- **The AI is handed which fights are worth having**, `swings_worth_it` — what it
  is not outmatched at, plus whatever its side was *sent* to destroy. Built
  server-side beside `move_targets`, because the goal, the satchel and the
  monster's Might are all questions only the server can ask; the agent still just
  reads a list, and cornered it swings at anything. A haunt whose living must
  ENDURE is otherwise played by seats that walk up to a Might 5 monster every turn
  and take turns losing to it.
- **The verdict asks the living first**, and that ordering bends twice, both times
  around annihilation: a dead table is not asked whether it *outlasted*, and the
  "nobody standing loses" shortcut stands down for a dungeon whose own goal is
  `SLAUGHTER` — a goal answered one line above it decides nothing.
- **Where damage lands is a rule, not a prompt.** `Traits.split_damage()` puts
  each point on whichever eligible trait is worth the most. Deterministic, so it
  runs in `_clt_*` with nothing sent; and it *spreads*, so a piece dies from
  several fights rather than one bad one.
- **Down is not dead.** `stamina` damage stuns a foe for exactly one dungeon turn
  and wipes its wounds, unless the `HauntDef` spawned it `mortal`.
  `HauntGoal.authoring_errors()` refuses a slay goal aimed at one that is not.
- **The dungeon's turn is a state of the loop, not an entry in `turn_order`** —
  once per round after the last seat, so the seat order stays seats-only and
  derived from the seed.
- **Attack rides the one wire entry**, `_srv_submit_action`, like every other verb.
- `HauntGoal` is the extension point and mirrors `ItemEffects` exactly, except
  that goals **read the sim and never write to it**: a verdict is a question, and
  asking it twice must give the same answer. No RNG, ever.
- `foe_id` is spawn order, exactly as `room_id` is placement order. Never sent.
- **A monster is a piece.** Same `PawnView`, same walk, same door graph, same
  optional `art` path (`scenes/foes/`) — only the colour differs, and it gets no
  turn highlight. Monsters come from `assets/synty/fantasy_rivals/`, whose rig is
  the one `fantasy_characters` already uses, so `PawnAnimation` drives them
  unchanged. `--pawns` renders them; `--deps` must count `FoeDef.art` as a root or
  an export strips the models.
- **Everybody is on `HauntSide.HEROES`, and `side_of()` is asked anyway.** That is
  the traitor-shaped hole: the day a reveal names one, that array is the only
  thing that changes. What is actually missing is hidden information.

## The interface

One skin, one theme, three screens. `UiSkin` is the **only** script that names a
file under `assets/ui/`; everything else asks for a role. Deep dive: `docs/ui.md`.

- **No overlay sets its own visibility.** Each answers `wants_screen()`; `HudStage`
  decides. **Layers that can never coexist share a STACK, and a stack shows exactly
  one thing** — `centre` holds banner, pick, curse, herald, sheet, menu, result in that
  order, so two of them being up is not a state that can be arranged. That is
  structural; the who-covers-whom list it replaced was a rule you could forget to
  write down, and forgetting it produced the bug twice. Across stacks there is one
  knob, `Takes` (NOTHING / TABLE / SCREEN). **Covering is not being above**: the
  banner is drawn over the header and does not take it. **The pick outranks the
  banner on purpose** — a card is *shown* to a seat, three backs are *asked* of it
  and the match has stopped until one is up. What being covered MEANS is per layer
  and lives in `game_hud.gd`: dice are withdrawn for good, a card slides back on.
- **Only buttons take the mouse.** Every HUD container, panel and label is
  `mouse_filter = IGNORE` so the board underneath stays clickable. Anything that
  wants a *tooltip* but not a *click* is `PASS`. Watch for `TextureRect`, which
  defaults to `STOP` — an icon left alone eats board clicks and hides its parent's
  tooltip behind its own empty one.
- **A `Control` gets one `StyleBox`,** and the vendored frames are ornament with a
  hole in the middle. So a fill *and* a border over one rect is drawn, never
  stacked: `FramedPanel._draw()`. A `NinePatchRect` child of a container is not a
  background — the container lays it out and the panel grows every measure.
- **Two kinds of frame.** *Sliced* (`panel`, `slot`, `button`, `torn`,
  `parchment`) at any size, margins in `UiSkin.SLICE`. *Scaled* (`card_curse`,
  `banner`, `vignette`) at one fixed shape — a slice would smear the banner's
  wings and turn the curse frame's two skulls into four. **A slice margin is also
  a minimum size**, which is why `FramedPanel` has a LIGHT and a HEAVY weight.
- **Tint is how one sprite becomes several.** The frames and every icon are
  near-white masks. `modulate_color` MULTIPLIES, so a palette colour works
  straight on a white sprite and has to *brighten* a dark one (the button plate).
- **Build a widget in code when its SHAPE depends on content** — a ladder of
  however many rungs, a track of however many cells, one chip per `Traits.ALL` —
  and in a scene when it does not. Same line `RoomView` and the room scenes sit on.
- **`UiMotion.shake()` rotates rather than moving.** A container owns its
  children's positions; a tween that captured `position` and wrote it back would
  snap a row onto its neighbour. Nothing touches `rotation`.
- **`breathe()` is the only looping effect** and marks exactly one thing: the seat
  on the clock.
- The `dread` shader's uniform is `CurseTrack.drawn / CurseCatalog.size()` — the
  header's number, said in a way that cannot be counted. Nothing reads it back.

**A half of the match beginning** is `PhaseHerald`: the dungeon opening, and the
night the track breaks into. **It has no duration** — a turn banner is a fixed beat
because a turn has nothing on it to read, and this has the haunt's `tome` and what
your side must do. So it is **gated on every human peer**: each presses Continue,
the server holds the table until the last of them has, and `HERALD_LIMIT` is the
cap that stops one absent player taking the match with them. The same barrier
`Session.all_peers_in_scene` is; the peer set is re-read every frame, never
snapshotted. `_srv_ack_herald` is the only wire entry that is **not** a turn action
and so the only one not riding `_srv_submit_action` — an ack is answered by
everybody at once, including seats whose turn it is not.

**The dungeon gets a proper turn.** Same banner in its own colour
(`dungeon_turn_begun`), the same `TURN_BEAT` before its first action, and the
camera follows whatever is moving — `BoardView` frames `acting_foe_id` while
`dungeon_turn` is true. Both are derived from the facts that bracket it, never sent.

**The turn transition and the end.** `TurnBanner` wipes a band across the middle
and says whose turn it is; `TurnBanner.DURATION` **is** `MatchController.TURN_BEAT`
rather than a number that matches it, so the announcement fills exactly the pause
the server already held and no piece moves under it. **The turn menu waits the
banner out and stays down while a card is up**: `_render_pawn` refuses while
`TurnBanner.wants_screen()` or `CardStage.is_showing()`, and either layer
dropping re-renders — the verbs never appear under the band announcing them,
and never sit greyed out behind a card owing its dice. **Leave Match lives in the Esc menu** (`HudStage.MENU`, above
the sheet, below the result): Escape backs out of things innermost-first and,
with nothing left to back out of, opens it — Settings will join it there. `MatchResult` is the ending,
written from the LOCAL seat's point of view — the same verdict is a victory on one
side of the room and a defeat on the other — with **three** outcomes, because a
match can also stop without one. It counts `POST_GAME_SECONDS` down out loud.

**Cadence.** Watching a match is watching one thing at a time, and the pacing is
held by the SERVER so every peer sees it at the same moment: `TURN_BEAT` before a
turn's first action, the card beat before the next turn when a card came up,
`ROLL_BEAT` between the dice landing and the rung lighting.
**The card beat depends on who drew it** (`MatchController.card_beat`):
`CARD_BEAT` for a seat with somebody at it, `AI_CARD_BEAT` — much longer — for one
without. A human's ritual is already minutes of pressing a back, throwing and
watching a rung light, most of it spent looking at the card; an AI's is three think
delays, so a curse that cost the table something arrived and left unread. It is
**not a rule branching on human-vs-AI** — nothing about legality, rolls or scoring
reads it — it is a question about who is READING, and it is the same number
`CardStage` uses to time the card off the screen. `AIAgent.think_time`
is paced by how long a HUMAN takes to read the thing, not by how hard the choice
was — a move waits about as long as the piece takes to walk it, because a board
racing its own animation is the main reason AI play read as noise.

**Dice.** `DiceView` throws the faces the server actually rolled, as cubes in a
`SubViewport`, in a framed panel that says whose roll it is and what it is FOR —
"CPU 2 rolls Nerve for luck" — with the total held back until the cubes stop. The
panel's rim takes the throw's colour, so a curse roll is recognisable before a
word of it is read. Anchored LEFT so a roll lands on neither the piece nor the
card — **except an event's dice, which are the CARD's dice**: `CardStage` docks
its own `DiceView` flush against the card and claims those rolls
(`DiceView.claim`, pointed at `CardStage.claims_roll` by the composition root),
so they are never dimmed under the card stage's veil and never read as a
separate widget. The table is scaled per throw — few dice, big dice — capped so
`Dice.MAX_DICE` still fit.
Each die carries all six values of `Dice.FACES` with the rolled one turned to the
lens — a player who can see the other faces can see that half of them are blank,
which is the hardest thing about this die to explain in words. No pip texture is
vendored: a face is three circles on a square, drawn once per value in
`_face_texture()`.

**Cards.** `CardStage` holds one `CardView`, anchored RIGHT so the card never
covers the piece the camera is centred on, and `IGNORE` so the board stays live.
- **A turn beginning must not dismiss a card** — that fact arrives before anybody
  has read anything. What ends a card is the flow moving PAST it: the curse roll
  being owed or the turn resolving, both of which the server holds `card_beat`
  before. The ritual is card → dice → outcome → card away → curse roll → turn
  transition, and `--flow` asserts every step of it. A card also leaves on
  dismiss, on its timer (the ceiling while its own turn still runs), or on
  replacement.
- **An event is shown twice and rebuilt never**: a test with its whole ladder
  unlit, then the same card updated in place when the dice land. The rung comes
  off `MatchController.last_card_outcome`, mirrored like `last_card_text` —
  nothing new crosses the wire.
- The **whole ladder** is printed, not just the rung reached. What you missed by
  two is what makes the next roll of that trait mean anything.

**The lobby is a gallery**, not a dropdown: the list picks and `CharacterSheet`
shows whoever it points at. **Highlighting follows the pointer; only a click
chooses** — reading about somebody must not cost you the character you had
settled on. The portrait is the character's own art scene in a `SubViewport`
running `PawnAnimation`'s idle, so a new character needs no second asset.

`Catalog` carries **two** prose fields: `blurb` fits a row, `flavour` is the
paragraph beside the model. Both are required and `--dice` says so.

## Languages

Two locales, `pt_BR` (the default — a fresh install speaks Portuguese, never the
OS locale) and `en`. `Locale` (`scripts/app/locale.gd`) is the only script that
talks to `TranslationServer`; the choice persists in `user://settings.cfg` and
the main menu's flag row (code-drawn flags, `UiSkin.flag_icon()`) switches it
live.

- **English text is the key.** `i18n/strings.csv` maps the English source string
  to pt-BR; there is no `en` column because the fallback IS the code's own
  string, and a missing row degrades to English rather than to a `KEY_NAME`.
- **Literal `text`/`tooltip_text` assignments are never wrapped** — Controls
  auto-translate them. Everything else — format templates, strings that are
  concatenated, upper-cased, or emitted through `log_line` — is
  `tr("template") % args`: translate the TEMPLATE, then format. In static funcs
  (no `tr()`), `String(TranslationServer.translate(&"..."))`.
- **Vocabulary helpers hand out translated words** — `Traits.display_name()`,
  `ItemCatalog.roll_display_name()`, `RoomSymbol`/`HauntSide`/catalog
  `display_name()`s, `ItemEffects.describe()`. An argument that arrives through
  one of these is already localized; never translate it again, and never print a
  raw tag/id.
- **No English plural hacks.** `"%d curse%s"` cannot survive translation — pick
  one of two whole templates by `count == 1`.
- **Log lines are built in `_clt_*` handlers**, so each peer reads its own
  language. The one exception: lobby rejection reasons cross the wire as text
  and arrive in the host's language. Accepted.
- Fixed-width surfaces (cards, plaques, the 64-char event rung, the trait-track
  name column) size against pt-BR now — the default locale is the one `--hud`
  measures.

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
- **GDScript type inference fails on Variant-returning calls** — `var x :=
  dict.value`, `:= image.duplicate()`, `:= untyped_node.method()` are parse
  errors. Annotate the type. And `match` cannot live inside a lambda body —
  hoist it into a named function. Both have broken devkit scripts.

## The devkit (MCP harness)

`addons/godot_devkit/` is an in-process MCP server (stateless HTTP, revision
2026-07-28, dual-era) armed ONLY when a debug build launches with `--devkit`
(port 3981; `.mcp.json` server name `godot-devkit`, stdio bridges under
`addons/godot_devkit/bridge/`). It is the interactive path beside the smoke
harness: drive a match through the `request_*` funnel (`start_solo_match`,
`submit_action`, `wait_for`), see it (`capture_viewport`, `diff_images`,
real board clicks via `click_room`), record it (flight recorder: per-frame
JPEGs + series + statistical findings correlated with game signals), and
lint it (`lint_project` over the catalogs' `validation_errors()` and the UI
`authoring_errors()` — the same checks smoke runs, second consumer).

Rules: the addon never names a game type — PDC vocabulary lives in
`scripts/dev/devkit_tools/*`, wired by the `devkit/registration_scripts`
setting. Mutations ride the funnel, never internals; `execute_gdscript` and
`set_node_property` are escape hatches that log to
`user://devkit/tool-gaps.jsonl` (review it: it is the tool roadmap). The
addon and `scripts/dev/devkit_tools/` are excluded from exports and build.sh
refuses to export without those globs. `--devkit` as the smoke MODE keeps
smoke inert; beside a real mode (`-- --solo --devkit`) both run. Agent-facing
manual: `addons/godot_devkit/AGENT_GUIDE.md` + `docs/DEVKIT_GUIDE_PDC.md`
(served by `get_usage_guide`). Subagents: `.claude/agents/godot-editor.md`
(operates the live session), `.claude/agents/godot-gdscript-reviewer.md`.

## Verify

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"
"$GODOT" --headless --quit-after 3 --path .     # parse check
"$GODOT" --headless --path . -- --solo          # full loop, one process
"$GODOT" --headless --path . -- --board         # board invariants, no sockets
"$GODOT" --headless --path . -- --art           # every room's art fits its tile
"$GODOT" --headless --path . -- --items         # item catalog, satchels, effects
"$GODOT" --headless --path . -- --dice          # the die, trait tracks, bonuses
"$GODOT" --headless --path . -- --events        # room symbols, events, the curse clock
"$GODOT" --headless --path . -- --flow          # a discovery's whole ritual, in order
"$GODOT" --headless --path . -- --haunt         # the reveal, the fight, the doom
"$GODOT" --path . -- --shot                     # renders → user://board_shot.png
"$GODOT" --path . -- --pawns                    # every piece, idle and walking
"$GODOT" --path . -- --ui                       # turn menu + a real board click
"$GODOT" --path . -- --hud                      # the skin, every card, nothing clipped
"$GODOT" --headless --path . -- --deps          # which vendored art the game reaches
```

## Building it for somebody else

```bash
tools/build.sh          # verify, then export  ->  Out/windows/TheDungeon.exe
```

Deep dive: `docs/building.md`.

- **Export templates are a separate ~1 GB install** and version-exact. Godot fails
  QUIETLY without them — exits 0 and writes no file — which is why the script
  checks the artefact exists rather than the exit code.
- **A fresh clone needs `git lfs pull`** or every mesh is a 130-byte pointer and
  the game comes up with no art.
- **One file**: `embed_pck=true`. An `.exe` beside a `.pck` is two things to send
  and one thing to lose.
- **`exclude_filter` is measured, not guessed.** The game reaches 180 of 4,549
  vendored files, and the exporter cannot work that out on its own because almost
  all art is a PATH in a catalog loaded at runtime rather than a scene dependency.
  `--deps` walks the real closure and prints the directories nothing reaches;
  those are what is in the filter. Change it and verify with
  `--export-pack` + `--main-pack ... -- --art`, which loads every room's art.

`--hud` is the one that catches what a screenshot cannot: a label smaller than
what is written in it, and an icon with nothing to say what it means. It also
prints every card in every deck and checks each fits, and plays on until a room
turns one over to prove it reached the stage.

New `class_name` scripts are invisible to a plain headless run until the project
is rescanned — the parse check reports bogus "Could not find type" errors.
Rescan once with `"$GODOT" --headless --editor --quit --path .`.

Networked (host + clients + drop + rejection): see `docs/networking.md` §14.
In-editor: `Debug → Run Multiple Instances` (preset to 2).
