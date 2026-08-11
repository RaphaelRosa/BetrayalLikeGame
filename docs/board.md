# The Board

The dungeon the match is played on: how a room is authored, how the board grows
as it is explored, and how the 3D view relates to it.

Read [networking.md](networking.md) first — the board is grown by ordinary
server-validated actions and inherits every rule described there.
[events.md](events.md) is what a room *does* once you are standing in it.

---

## 1. The model in one paragraph

The board is an unbounded **grid of cells**. A **room** is an axis-aligned
rectangle of one or more cells, stamped from a hand-made **[RoomDef]** that also
says where its **doors** are. A pawn stands *in a room*, not on a cell: the room
is the unit of play, and cells exist so rooms can differ in size and so the floor
has a shape.

A match starts with a single fixed room — the entrance — and **every other room
arrives because somebody opened a door**. There is no generation pass. The
dungeon is only as big as the party has explored.

```
turn 1                    a door is opened          the room is placed
┌───┐                     ┌───┐                     ┌───┐┌──────┐
│ E │·  ·  ·              │ E │══>  ·  ·            │ E │║ Hall │
│ n │·  ·  ·              │ n │                     │ n │║      │
│ t │·  ·  ·              │ t │  drafts a room      │ t │╚══════╝
└───┘                     └───┘  from the deck      └───┘
```

Touching is **not** connecting. Two rooms sharing a wall are neighbours in
space; they are neighbours in play only when a pair of their door sockets meet.
`BoardGrid.neighbours()` answers the second question, which is the one movement
and the AI care about.

---

## 2. Axes, units and rotation

The grid lies flat on the world XZ plane:

| grid | world |
|---|---|
| `+X` (columns) | `+X` |
| `+Y` (rows) | `+Z` |
| — | `+Y` is up; every floor surface is at `y == 0` |

A cell is therefore always a `Vector2i`, never a `Vector3`, and one cell is
`BoardConfig.CELL_SIZE` metres square. Coordinates may go **negative**: the
dungeon grows outwards from the entrance in every direction.

Directions are the four `BoardConfig.DIR_*` constants, ordered clockwise
(`EAST, SOUTH, WEST, NORTH`) — which is what makes rotating a direction plain
addition. Rooms connect through edges, never corners; a diagonal is not a move.

**Every** grid↔world conversion and every rotation goes through `BoardConfig`
(`cell_center`, `world_to_cell`, `rect_center`, `rotate_cell`, `rotate_size`,
`rotate_direction`, …). No script may open-code a multiply by the cell size or
re-derive the rotation matrix.

---

## 3. The types

| Type | Script | Role |
|---|---|---|
| `BoardConfig` | `board_config.gd` | Constants, grid↔world, rotation. A namespace, like `NetConfig`. |
| `RoomDef` | `room_def.gd` | A hand-made room: footprint, door sockets, wall features. |
| `RoomCatalog` | `room_catalog.gd` | Every authored room, plus the fixed entrance. |
| `RoomDeck` | `room_deck.gd` | The draft deck. **Server only.** |
| `RoomPlacement` | `room_placement.gd` | One legal way to place a drafted room. |
| `DungeonRoom` | `dungeon_room.gd` | A `RoomDef` actually placed: where, at what rotation. |
| `DungeonDoor` | `dungeon_door.gd` | One door socket on one room: frontier, linked or sealed. |
| `BoardGrid` | `board_grid.gd` | The board so far: cell occupancy + the door graph. |
| `Pawn` | `pawn.gd` | One seat's piece: which room it is in, its four traits, what is left of its turn. |
| `PawnRoster` | `pawn_roster.gd` | Every seat's piece, and where one is allowed to go. |
| `Traits` | `traits.gd` | The four traits and the maths of a track. See [dice.md](dice.md). |
| `Dice` | `dice.gd` | The `0 0 1 1 2 2` die. Server-only rolling. |
| `TraitRoll` | `trait_roll.gd` | One roll, as every peer sees it. |
| `RoomView` | `room_view.gd` | 3D floor + walls for one room (or a ghost preview). |
| `PawnView` | `pawn_view.gd` | 3D piece for one pawn, and its turn highlight. |
| `BoardView` | `board_view.gd` | Draws rooms as they land, doors, pieces, the ghost, the camera. |

Everything above `RoomView` has no engine dependency beyond `RefCounted` — no
nodes, no scenes, no rendering. That is what lets the server, the AI and the
headless harness all reason about the board with no renderer in the process.

`room_id` is to the board what `slot_id` is to the seat model: the stable
identity everything else keys off. It is also the room's index in
`BoardGrid.rooms`, and the entrance is always room 0. A `Pawn` is keyed off
`slot_id` for exactly the same reason, and stores a `room_id` — the two ids meet
there and nowhere else.

---

## 4. Authoring a room

**The recipe.** Layout first, art second — the scaffold's room dropdown reads the
catalog, so the entry has to exist before the art scene can point at it.

1. Add the entry to `RoomCatalog.ROOMS` — `id`, `name`, `size`, `doors`.
2. `--board`. It validates the catalog before anything else, so a bad door is a
   line of output, not a mystery later.
3. Duplicate `scenes/rooms/room_template.tscn` → `scenes/rooms/<id>.tscn`.
4. Pick the room in the root node's **Room Id** dropdown, press **Generate
   shell**. Floor and walls appear, gaps where the doors are.
5. Dress it — meshes, lights, particles, whatever — as siblings *outside*
   `Shell`. Regenerating replaces `Shell` alone, so dressing survives a footprint
   change.
6. Add `"art": "res://scenes/rooms/<id>.tscn"` to the catalog entry.
7. `--board` again (it checks the path resolves), then `-- --shot` to look at it.

Going the other way — blocking out geometry before committing to a layout — leave
**Room Id** blank and set **Size**/**Doors** on the scaffold directly, then
transcribe them into the catalog once the shape is settled.

Steps 3–6 are optional per room: with no `art` key a room is drawn as the plain
shell, which is how all 19 started. Adding a room to `ROOMS` also deepens the
draft deck by one, since rooms never repeat.

### The layout

Rooms are content. They live in `RoomCatalog.ROOMS` and are written **unrotated**,
footprint starting at `(0,0)`:

```gdscript
{
    "id": &"long_hall", "name": "Long Hall", "size": Vector2i(3, 1),
    "doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E), Vector3i(1, 0, _S)],
    "symbol": RoomSymbol.NONE,
},
```

- `size` is `Vector2i(columns, rows)` — so `Vector2i(1, 3)` is a tall corridor
  one cell wide.
- A door is `Vector3i(cell_x, cell_y, direction)`. Its cell must be inside the
  footprint and it must face **off the edge** of it.
- `symbol` is what happens the first time somebody walks in — a `RoomSymbol`, one
  of `EVENT`, `CURSE`, `ITEM` or `NONE`. **Write it out even when it is `NONE`**:
  a quiet room is a decision and not an omission, and the quiet ones are the
  corridors and landings that let a turn keep going. See [events.md](events.md).
- `wall_features` decorate a wall that stays solid. They are fiction and
  rendering, never a way through.

Run `--board` after editing: it validates every entry — footprints, doors facing
inwards, two features on one wall, duplicate ids — before it checks anything else.

### A room's art

The table above is the room's *layout*. Its **visuals** are a separate scene,
pointed at by one optional key:

```gdscript
{
    "id": &"long_hall", ...,
    "art": "res://scenes/rooms/long_hall.tscn",
},
```

Art is optional per room — a room without it is drawn as the plain shell, which
is how all of them started. `RoomDef.art_path` is deliberately a **path, not a
`PackedScene`**: an exported scene would be a hard dependency, so loading the
catalog would drag every mesh and material into the headless harness.

All 28 rooms are dressed, out of the vendored Synty packs under `assets/synty/`.
The rules that apply to all of them are in [that directory's
README](../assets/synty/README.md); two are load-bearing here. Props are
**metre-scale with the pivot on the floor**, which is the scale the pieces are
already drawn at, so nothing gets scaled to fit — scale an individual prop that
is genuinely wrong for a tabletop, never a pack. And **every collider was
stripped on the way in**, because this game has no physics bodies anywhere and a
prefab that ships one is a trap for whoever drags it into a room next.

Which pack a room is dressed from is a matter of theme and nothing else: the
first eighteen come from `polygon_dungeon`, the nine gothic ones from
`polygon_dark_fantasy`, and a room is free to mix.

`RoomView` loads it, and `BoardConfig.room_transform()` puts it where the
placement says. That transform is the only place the art↔board maths is written
down, and `--board` asserts it agrees with the cell maths the simulation uses,
for every cell of every room at every rotation.

**Art only dresses.** The floor, the walls and the bricked-up sealed doors stay
`RoomView`'s job, because door state is decided per placement — a door can be
sealed by a room placed much later, long after the art is fixed. Ghost previews
are left bare on purpose: a dressed ghost reads as a room already placed.

#### Where things go when you dress

Art is authored in the room's own space: the footprint starts at the grid origin,
`CELL_SIZE` is 4 m, and the walkable floor is exactly `y == 0` (the slab hangs
below it). So a room of `Vector2i(cols, rows)` spans `0 .. cols * 4` in X and
`0 .. rows * 4` in Z, cell `(x, y)` is centred at `(x * 4 + 2, 0, y * 4 + 2)`, and
walls are `WALL_HEIGHT` = 0.9 tall — anything above that clears them.

Everything is placed unrotated. Rotation and the board offset are applied at
runtime by `room_transform()`; never bake either into the scene.

**Stay inside the inset.** A room is drawn `TILE_INSET` smaller than its
footprint so tiles read as separate pieces on a table, so art must fit
`0.22 .. cols * 4 - 0.22` in X and the same in Z. Art that spills past it hangs
in the gutter between two rooms — and since a room is placed at whatever rotation
fits against whatever is already down, it hangs over a *different* neighbour every
match. `--art` measures it; a screenshot cannot.

Two more things the tile shape decides for you:

- **The middle belongs to the pieces.** They stand on a ring of
  `PAWN_RING_RATIO` × the room's shorter side, so a 2×2 room only really has a
  ~1.4 m band around its walls to dress. Put something in the dead centre only
  when you want them gathered round it — the wellhead in `well_room` is the
  worked example, and the table in `refectory` is the deliberate near-miss.
- **Do not stand anything in a doorway.** A usable door is a whole missing wall
  segment, not a 2.2 m gap in one.

And one trap that has nothing to do with the board. A `Transform3D` written into
a `.tscn` by hand is **row-major**: the first three numbers are the basis's first
*row*, not its X axis. So the twelve numbers you would write for a rotation are
the ones for its transpose, which for a rotation is the opposite turn. It is
invisible on anything symmetric — a barrel, a coffin, a rug — and then a shelf
ends up backed into the wrong wall. `--art` catches it as an overrun when the
prop is asymmetric enough; nothing catches it when the prop merely faces the
wrong way, so check a screenshot.

### Scaffolding a room's art

`RoomArtScaffold` is the editor tool that gives you the shell to dress against.
Duplicate `scenes/rooms/room_template.tscn`, pick the room in the **Room Id**
dropdown on the root node, press **Generate shell**.

You get a `Shell` child holding the floor and one wall per solid edge, with a gap
at every door — built by `RoomView.build_template()`, the *same* code the game
runs, so the shell can never drift from what actually gets drawn. Regenerating
rebuilds `Shell` wholesale and leaves its siblings alone, so **dress outside
`Shell`** and it survives a footprint change. Authoring mistakes show up as a
scene-tree warning before you ever press the button.

The `Shell` is a reference, not shipped geometry: the scaffold frees it on
`_ready` outside the editor, because `RoomView` draws the real walls and is the
one that knows which doors got sealed. So committing a `Shell` is optional — the
scene opens with its walls either way and the game never draws them twice.

`scenes/rooms/long_hall.tscn` is the worked example: a runner, two braziers with
their lights, two pillars and some clutter against the one unbroken wall.

### The entrance

`RoomCatalog.ENTRANCE` is the one room nobody drafts. It is placed at
`BoardConfig.ENTRANCE_ORIGIN` at rotation 0, so **every seat starts on the same
tile and that tile is identical in every match**.

It is `Vector2i(1, 3)` — one cell wide, three tall — so the two long side walls
carry three doors each, six ways out in total, and the two short ends are solid:

```
		north — plain wall, reserved for a feature that does not exist yet
		┌───┐
	door│   │door
	door│   │door        6 doors, all on the long sides
	door│   │door
		╚═══╝
		south — the gate the party came in through.
		Lore only: it is a wall, and nobody leaves that way.
```

---

## 5. Exploration: draft, rotate, place

Opening a frontier door costs a seat **one action**, a seat may only open a door
of the room its piece is standing in, and it **walks through** into whatever
appears (§6). What happens next is entirely server-side, and the player is only
ever asked about the one case that is a real decision — *where* the room goes:

1. The server draws from the deck and asks `BoardGrid.legal_placements()` where
   that room could go against this door. A legal placement means one of the
   room's own doors meets the opened door **and** nothing overlaps.
2. **No legal placement** → the room goes to the bottom of the deck and the next
   is drawn. The player never sees it. A draft that cannot be placed is not a
   decision, it is noise.
3. **Exactly one legal placement** → it is placed. There is nothing to choose.
4. **Several** → the options are offered. The active seat cycles through them
   (each shown as a translucent ghost) and places one.
5. **Nothing in the whole deck fits** → the door is sealed. It is a dead end for
   the rest of the match.

`RoomDeck.next_offer()` bounds its search by the deck size, so a board where
nothing fits terminates instead of cycling forever.

### The player cannot reject a room

Cycling the deck is step 2's business and **nobody else's**. There is no
re-draft: by the time a room reaches the player it has already been checked
against this door, so the only question left is which of its legal placements to
use. Rotate and Place, and that is the whole of it.

That is not a UI simplification, it is the same principle as step 2 — *a draft
that cannot be placed is noise* — carried one step further. Letting a player
re-roll a room that fits would turn every draft into a slot machine, and it would
hand the deck's order to whoever was willing to spin longest.

Rooms sent to the bottom stay in the game. The board keeps changing shape, so a
room that fits nowhere against *this* door may fit perfectly against the next one.

**Rooms never repeat.** Each id enters the deck exactly once and a placed room
never returns to it, which also makes the deck the hard ceiling on how far a
dungeon can be explored.

### Options are deduplicated by result, not by rotation

A symmetric room has rotations that produce an identical board. Offering the
player four indistinguishable options to cycle through would be nonsense, so
`legal_placements()` compares the resulting footprint *and* door layout and keeps
one of each. Every press of Rotate visibly changes something.

### Doors have three states

```
FRONTIER  faces empty space. Opening it drafts a room.
LINKED    paired with another room's socket. This is a move.
SEALED    faces another room's blank wall, or the deck ran dry. Dead.
```

A doorway between two rooms is *two* sockets, one per room, paired through
`link_id` — the honest model when both rooms were authored with their own doors.

Wiring happens on arrival, on **every** side of the new room, not just the door
that triggered the draft. So a placed room whose side door happens to line up
with an existing frontier door auto-connects to it, and that is where loops and
shortcuts come from. The flip side: an existing frontier door that the new room
blocks with a blank wall gets sealed. A door into somebody's wall is dead.

---

## 6. Pieces, and what a turn is

Every seat has one `Pawn`. All of them start in the entrance — the same tile in
every match — and a pawn stands **in a room**: `room_id` is the whole of its
position. Where it is *drawn* inside that room is `BoardView`'s business and
nothing else's.

A pawn is keyed off `slot_id`, never a peer id, for the same reason everything
else is: a seat outlives whoever is driving it. A human dropping out leaves its
piece exactly where it stood, acting at exactly the same speed, because the
character belongs to the seat.

### The budget

A turn is a handful of **actions**, and everything costs exactly one:

```
turn begins         actions_left = Pawn.action_budget()          2..5 actions
step a linked door  actions_left -= 1                            turn continues
open a door here    actions_left -= 1, drafts a room, and you    turn continues
					step through into it
...and it has a     draw the card. actions_left = 0              turn STOPS here
symbol
pick something up   actions_left -= 1                            turn continues
say so              end_turn                                     turn ENDS
nothing left to do  no budget, or no legal action with it        turn ends itself
```

Using, giving away and putting down an item are **free** — see
[items.md](items.md) §3 for why that is safe, and why picking one up is not.

**Neither moving nor exploring ends a turn.** Open a door with actions to spare
and you carry on from the room you just walked into. The turn ends when the seat
says so, or when `PawnRoster.has_action()` comes back false and there is nothing
left to wait for.

**What does stop a turn is a card.** The room on the far side of a door usually
has something printed in its corner, and drawing anything takes the rest of the
budget — `PawnRoster.halt()`, and it is the only thing in the game that does.
That is the brake on the whole loop, and without it a speed-5 seat opens five
doors a turn. It is a stop and not an ending: the free satchel verbs survive it.
See [events.md](events.md) §3.

So speed is simply *how much a character gets done*, and walking somewhere is
paid for out of the same pocket as opening the door once you arrive. The Warden
gets two actions, the Vagrant five.

**The budget is the piece's Speed as it stands**, not its character's starting
Speed. Speed is a trait like the other three and slides down a track when the
piece is hurt, so a beaten piece gets less done — which is the one consequence of
damage a player can feel with no combat in the game yet. See
[dice.md](dice.md) §3.

### You go through the door you open

The step is not offered and cannot be declined — it is part of the action that
opened the door, and costs nothing extra. `PawnRoster.place_in()` exists for
exactly this and deliberately skips the checks a move gets: the new room was
placed against that very door, so it is a neighbour by construction, and the
action already paid for going through it.

This is what keeps exploration a **journey rather than a starburst**. Without it
a seat parks on the entrance and strips all six of its doors in a turn; with it,
after the first door it is somewhere else, opening *that* room's doors. Pieces
end a match spread through the dungeon instead of ringed around the tile they
started on.

And stepping through is **discovering** the room, which turns its symbol over —
so most of the time the turn stops right there, in the room it just found. See
[events.md](events.md).

If the door turns out to be a dead end — nothing in the deck fits, so it gets
sealed — there is nowhere to step and the piece stays put. The action is still
spent. Opening a door you cannot use is the risk.

Two more rules do the rest, and both of them are the door graph's:

- **You move through doors, not through walls.** A step is legal only to a
  `BoardGrid.neighbours()` room — a pair of door sockets that met. Rooms whose
  footprints merely touch are not neighbours, and a footprint test is never a
  substitute for asking.
- **You open the door you are standing at.** `PawnRoster.can_open()` is checked
  on the server, below the ownership check, so the HUD offering a button is never
  what makes it legal. This is what turns "which door" into a decision.

The budget itself never crosses the wire. It is handed out inside
`_clt_begin_turn` and charged inside `MatchController._spend_action()` — the one
place it ever goes down, whatever it was spent on — so every peer computes the
same number at the same moment from facts it already has.

### What a piece looks like

A character's model is a scene, pointed at by an optional `art` key on its
`Catalog` entry — exactly the contract rooms have, and for the same reason: a
path and never a `PackedScene`, so loading the catalog never drags a rig into the
headless harness. All eight characters have one now, out of
`assets/synty/fantasy_characters/`. A character without one still works; it gets
the capsule.

The models are at the pack's own scale, which is the same metres the props and
the board are in — a piece is a person's height next to a barrel's height,
because the alternative is a fudge factor that has to be re-tuned every time a
new pack arrives.

**Pieces walk.** Not one of the vendored packs ships a single animation clip —
every character arrives rigged and with a bind-pose `Take 001` and nothing else —
so `PawnAnimation` builds `idle` and `walk` and `PawnView` plays whichever
matches what the piece is doing. The one thing to understand before editing them:

> A swing is authored as an angle about an axis in the **skeleton's** space
> ("swing the thigh about the left-right axis"), and converted per bone into the
> parent-relative rotation a track actually stores.

Synty rigs run each bone's own axis down its length and are not consistent about
which way, so a quaternion hand-tuned until the left thigh looked right will snap
the right calf sideways. Doing the conversion once, in `_swing_track`, is what
lets one library drive all twelve models — and would let it drive a pack with a
different rig, provided the bone *names* in `PawnAnimation.REQUIRED` are there.
`missing_bones()` is checked before anything plays; a rig that does not match
gets left standing still rather than folded inside out.

Walking made **facing** necessary, which it had not been: a capsule gliding
sideways is fine, a person doing it is not. A piece turns into its move and keeps
that heading afterwards. Only the model rotates — the base and the turn highlight
stay square to the board, because they belong to the seat and not to the fiction.

### Replication

The roster is replicated exactly like the board, and for the same reason: it is
**never snapshotted**. Every peer builds the identical starting roster — one
piece per seat, all on the entrance — and replays one ordered stream of facts:

```
_clt_move_pawn(slot_id, room_id)
```

The forced step through an opened door is **not** on that list, and does not need
to be: it is derived inside `_clt_place_room` from the placement fact itself.
Every peer already knows which room appeared and which seat is on the clock, so
every peer works out the same destination without a byte crossing the wire. A
fact that can be derived should never be sent — sending it would just be a second
copy of the truth, free to disagree with the first.

`PawnRoster.fingerprint()` is the counterpart of `BoardGrid.fingerprint()`; both
are printed by every peer when a match ends, so a divergence is one obvious line
rather than a mystery.

### What the AI is told

An AI seat is asked once per *action*, not once per turn, and its context carries
only what is already legal: `move_targets`, `targets_with_doors`, `doors_here`,
`actions_left`, `can_take`, `usable_items`. That is deliberate — the agent picks from a list the server built,
so it cannot submit something the server would drop, and **a dropped AI action is
a turn nobody ever ends**. It walks towards a neighbour that still has a door to
open, and opens one when it is standing at it.

The re-ask loop is bounded by the budget, which only ever goes down, and every
action charges exactly once — so an AI turn always terminates without anything
having to count iterations.

---

## 7. Replication: facts, not snapshots

The board is **never snapshotted**. Every peer starts from the same fixed
entrance and applies the same ordered stream of placement facts:

```
_clt_place_room(door_id, def_id, origin, rotation)
_clt_seal_door(door_id)
```

Nothing but room ids, origins and rotations crosses the wire — no layout, ever.
The **order** of those facts is part of the contract; they are reliable RPCs on
one node, so the transport already guarantees it.

The pending draft is mirrored the same way. The server broadcasts only *which*
room was drafted (`_clt_offer_draft`); every peer recomputes the legal placements
from its own board and gets the same list, because the boards are identical.
Only the highlighted choice needs telling (`_clt_set_choice`).

The deck stays **server-only**. Clients never need it, and keeping it there keeps
the undrawn order secret — which it should be.

Every peer logs `BoardGrid.fingerprint()`; if two peers ever print different
numbers, replay has diverged.

Consequence: unlike `PlayerSlot`, a `DungeonRoom` reference is safe to hold for
the length of a match. Placements never change once made.

### Where the turn actions go

All of it rides the funnel that already existed. There is exactly **one**
untrusted wire entry (`_srv_submit_action`) no matter how many verbs the UI
grows, and AI seats join at `_server_perform`, below the ownership check:

```
HUD ──request_move_pawn()──┐
HUD ──request_open_door()──┼──> _srv_submit_action ──> _server_submit_action
HUD ──request_confirm()────┘         (untrusted)       (resolves ownership)
															  │
AI ──action dictionary───────────────────────────────> _server_perform
															  │
											  validate, mutate, broadcast _clt_*
```

An AI's action and a human's action are the same dictionary and take the same
path. Nothing downstream branches on which it was.

---

## 8. The 3D view

`BoardView` (`scenes/game.tscn` → `World/Board`) redraws whenever the controller
says the board changed. It never writes to the board and never touches the
network, so the simulation runs identically with the whole view absent — which is
exactly how the headless harness runs.

- Rooms are only ever added, so drawn ones are left alone. Doors *do* change
  state — a placement can seal a door several rooms away — so they are rebuilt
  wholesale.
- `RoomView` puts one wall segment on every outward-facing cell edge. A usable
  door gets **no** segment — that missing segment *is* the doorway. A sealed door
  gets one: it is bricked up, and it should look it.
- A room with an `art` scene gets it instantiated as an `Art` child, moved into
  place by `BoardConfig.room_transform()`. It dresses; it never replaces the
  floor, the walls or the sealed doors. See §4.
- The pending placement is drawn as a translucent ghost, and the camera frames
  the ghost too — otherwise the player is asked to judge a placement they cannot
  see.
- Each room is drawn slightly smaller than its footprint (`TILE_INSET`), so
  neighbouring rooms read as separate tiles on a table rather than one welded
  mesh.
- Pieces are built once — seats are fixed for the match — and only ever moved.
  Several sharing a tile are spread around its centre by
  `BoardConfig.pawn_stand()`, indexed by the roster's stable order, so nobody is
  hidden inside anybody else.
- **A piece walks there, through the doors.** The move is already a fact
  everywhere; the walk exists so the eye can follow which piece went where, and
  it goes the way a piece could actually go. `BoardGrid.route()` is a
  breadth-first search over the door graph, `BoardView` turns it into the
  doorways to pass through, and `PawnView` follows them at a constant pace,
  turning into each leg. Straight-lining it would send pieces through walls, and
  now that they are people rather than capsules, that reads as a bug.

  The search is not there for the *rules* — a legal move is always to a
  neighbour, which is a two-room route every time. It is there because **the view
  is allowed to fall behind.** A seat with five actions can be three rooms away
  before its piece has finished walking the first one, so the piece works out its
  own way there from wherever it actually is. `BoardView` remembers which room it
  last *drew* a piece in, and the gap between that and the roster is the journey
  still owed.
- **A piece is a model on a base.** The model comes from the character's `art`
  scene; the base disc under it is built in `PawnView` and is always there, model
  or not. That is not decoration — the base is what carries the *seat's* colour,
  and with a real model standing on it, the base is the only thing that does.
- The seat on the clock gets a pool of its seat colour under its piece. Colours
  are keyed off the *seat*, so a piece keeps its colour when a human drops and an
  AI takes over.
- **Pieces walk, and face where they are walking.** See §6.
- The camera is orthogonal and angled — a board seen from a chair — and it sits
  **close**: `CAMERA_MIN_CELLS` is the whole of the zoom, since an orthogonal
  camera's distance changes nothing about how big anything looks. Close enough
  that a piece reads as a figure and a dressed room is worth having dressed. It
  is a floor and not a fixed framing: whatever else has to be on screen is merged
  into the focus first, so the camera pulls back on its own when there is more to
  see and comes back in when there is not.
- The **log is off by default**, behind a toggle, and dimmed and narrowed when
  it is on. It used to cover a third of the window, which was survivable when the
  board was small and centred and is not now. It is a record of what has already
  happened; everything still to decide is in the rows under it.
- The camera **follows the piece whose turn it is**, not the whole dungeon. It frames that
  piece's room grown to at least `CAMERA_MIN_CELLS`, merged with the ghost when
  there is a placement to judge and with anything the player is being asked to
  click, and falls back to the whole board when no seat is on the clock. It is
  fitted by projecting those corners into camera space, eases in both zoom and
  position, and re-fits on window resize (an ortho camera keeps its *vertical*
  extent, so a narrower window would otherwise clip the sides). It is pulled back
  off the *whole* board's size rather than what it is framing: a distance sized to
  one room would put the near plane through the rooms in front of it.
- The player owns **three** things about it and no more: the **wheel zooms**, a
  **right-drag orbits**, and a **left-drag slides the board about**. None of them
  replaces a framing — the zoom is a factor on the framed size (`ZOOM_MIN`..
  `_zoom_ceiling`, stepped by a ratio so a notch means the same at both ends), the
  orbit is an offset on `CAMERA_YAW_DEGREES`, and the slide is a centre of its own
  (`_adrift_center`) — so all three survive the re-frame that arrives on every
  turn, every placement and every pick. Folding any of them into `_target_size`
  or `_target_center` directly would mean the next turn silently undid it. The
  pitch is fixed for the same reason the yaw is not — it is what makes this a
  board on a table rather than a map.

  The zoom's ceiling is **derived, not written down**: `ZOOM_MAX`, or however far
  out it takes to hold the whole dungeon, whichever is more. `_fit_size()` answers
  both — what is happening, and all of it — so the two can never disagree about
  what "all of it on screen" means. A fixed ceiling meant that past a dozen rooms,
  seeing the whole board was a thing the player could ask for and not get.

  **Sliding is the one verb that can lose the player**, so it is answered by one
  key: **Space** puts the board back on whatever is happening and undoes the zoom
  with it, because a board pulled right out is just as lost as one dragged aside.
  The orbit is deliberately left alone — an angle is a preference, not a place.
  `BoardView.recentre()` is public because the HUD offers the same verb to a hand
  already on the mouse: a button that is only on screen while `adrift_changed`
  says there is something to come back from. Every HUD button is `FOCUS_NONE` for
  this to work at all — a focused `Button` answers Space itself, and the last verb
  pressed would otherwise swallow the key and press itself again with it.

  While the board is held aside the **size still follows the turn** and only the
  centre is the player's. What is on screen stays sized for what is happening; it
  is simply not where the turn would have put it. And the centre is clamped to
  `PAN_OVERSHOOT` of the dungeon past its own edge, because a board dragged into
  the dark is a player with nothing left on screen to drag back.

  **Both buttons mean two things and neither press can tell them apart** — backing
  out of a pick is a right-click, and picking a target is a left-click. So a press
  only starts watching and the *release* decides: a mouse that stayed within
  `ORBIT_DEADZONE` was a click (cancel on the right, pick on the left), one that
  travelled was a drag whose orbit or slide has already happened on screen.
  Deciding at the press closed the menu under every orbit, and would now walk the
  piece out from under every slide.

  Picking needs nothing for any of this: the ray comes off the camera
  (`project_ray_origin`/`_normal`), so it already knows wherever the board has been
  turned to. `_camera_basis()` is the single place the yaw is known, and both the
  fit and the placement go through it.

Geometry is generated before the node enters the tree, so nothing here depends on
`_ready()` ordering.

### Clicking on the board

A turn action is **a verb, then a target**: pick Move or Open Door from the HUD
menu, then click the room or the door. The verb is the only state the HUD keeps;
`BoardView.begin_pick(kind, ids)` is handed the ids the *server* would accept, and
it lights them up and reports the click. It decides nothing — the pick is offered
by the HUD and validated by `MatchController`, exactly as a button press was.

Backing out costs nothing and is always offered three ways: the Cancel button,
right-clicking the board, and Escape. Right-**clicking**, and not right-dragging:
the same button orbits the camera, so it is the release that decides which of the
two it was. The target is taken on the **release** of the left button for the
same reason — that button slides the board as well as picking off it. See the
camera bullets in §8.

There are **no collision shapes and no physics bodies** in any of this. Every
floor is at `y == 0`, so a click is `BoardConfig.ray_floor_distance()` against
that plane, `world_to_cell()`, and `BoardGrid.room_id_at()`. Nothing a room's art
could ever accidentally block. Doors are a line on a wall rather than an area, so
they take the nearest offered one within `DOOR_PICK_RADIUS` of the click instead.

Two details that are load-bearing:

- **Every HUD container is `mouse_filter = IGNORE`.** The HUD covers the whole
  window; left as the default `STOP`, a full-screen `Control` swallows every board
  click. Only the buttons take the mouse.
- **Targets are cyan, not amber.** A linked door is already drawn in brass, and an
  amber highlight on a doorway is indistinguishable from the doorway. Sharing a
  palette with the placement ghost is fine — a pick and a draft can never be on
  screen at once.

`begin_pick()` ignores an offer identical to the one it is already showing, so the
HUD calls it on every render and the two never drift apart.

---

## 9. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Catalog + board invariants. No sockets, no scenes.
"$GODOT" --headless --path . -- --board

# Every dressed room measured against the tile it dresses. Loads scenes.
"$GODOT" --headless --path . -- --art

# Plays solo to a placement choice and writes user://board_shot.png.
"$GODOT" --path . -- --shot

# Every character's piece, half standing and half mid-stride → user://pawns.png.
"$GODOT" --path . -- --pawns

# Drives the real turn menu: writes user://ui_move.png and user://ui_door.png,
# then clicks a room on the board and checks the piece walked there.
"$GODOT" --path . -- --ui
```

`--ui` is the only check that covers picking end to end, and it exits non-zero on
failure like `--board` does. It presses the actual buttons and pushes real mouse
events through the viewport, aimed with the real camera — so it exercises the
ray, the cell lookup and `_unhandled_input`, and it fails loudly if a HUD
container ever goes back to swallowing clicks. Calling the intent directly would
test none of that. It also asserts the two rules a screenshot cannot show:

It also drives the player's own camera controls, because both of them are input
and neither can be checked by looking at a picture. It spins the wheel in and
straight back out (a zoom that reaches nothing frames the same number twice), and
then **orbits the board with the pick still open** — the one moment the two
meanings of the right button collide. That single drag asserts both: a drag
mistaken for a cancel loses the verb, and a pick that used a hard-coded angle
instead of the live camera lands on the wrong room. Either way the move assertion
below it fails. Then it **slides the board aside with the pick still open and
presses Space to get it back**, which is the same collision on the other button
and the one that matters more: a slide taken for a click walks the piece to
wherever the drag began, and a key that answered nothing would leave a player
looking at a corner of the dungeon while the match carried on somewhere else.

- clicking a door leaves the piece standing **in the room that just appeared**
- and the door plus the step through it cost **exactly one action** between them
  — unless that room turned a card over, and then it cost the rest of the turn.
  Which rule applies is read off the room's *authored* symbol, because a symbol
  room whose deck had nothing to give draws no card and legally does not halt

`--board` validates every authored room, then checks the fixed starting board and
explores whole dungeons the way the server would — once taking every first
option, once injecting re-drafts so the back-of-the-deck path runs too. It
asserts:

- **symbols** — every one is a real `RoomSymbol`, every symbol is carried by at
  least one draftable room, and some rooms are left quiet. `--events` checks the
  same things and reports the spread; this is here so a typo in a room's corner
  fails the board harness too
- **the starting board** — same tile, same origin, same doors, every match
- **replay** — the same seed and the same choices rebuild the same board, which
  is exactly what every peer does from the broadcast facts
- **no repeats** — no room id placed twice
- **no overlaps** — no cell claimed by two rooms, occupancy index agrees
- **doors** — every socket sits on its room's edge facing out; links are mutual
  and face each other across the same wall; no frontier door opens onto a placed
  room
- **routes** — every room reaches every other, and every step of every route is
  a pair of rooms with a door between them. This is what a piece walks, and a
  route that stepped between two rooms whose footprints merely touch would walk
  it through a wall
- **reachability** — every room connected back to the entrance
- **art transform** — every cell of every authored room, at every rotation, lands
  under `room_transform()` exactly where the sim's cell maths puts it. Art that
  drifts only at some rotations is the kind of bug that reaches a build.
- **the starting roster** — every seat's piece on the entrance, moving at its
  character's speed, every trait clip on the index it was authored to start on,
  with no budget before its turn
- **pieces** — a walk over a finished dungeon: every offered target is a door-graph
  neighbour, no seat takes more steps than its speed, an empty budget offers no
  moves at all, and a seat can open exactly the frontier doors of the room it is
  standing in and no others

`--art` is the only check that instantiates scenes, which is exactly why it is
its own mode: `--board` validates the catalog and has to stay runnable with no
meshes in the process. It asserts every art scene loads, draws something, and
keeps every mesh inside the inset tile and above the underside of the floor slab.
Lights are ignored on purpose — a brazier in a corner is *supposed* to spill light
over the edge. A failure prints the measured box as well as the overrun, because
the overrun tells you the room is wrong and only the box tells you which prop.

`--pawns` is the piece equivalent, and it exists because `--shot` cannot do this
job: at the zoom a dungeon is framed at, a piece is thirty pixels tall and a walk
cycle with the knee bending backwards looks exactly like one bending forwards.
The clips are authored in code against a rig nobody here modelled, so they have
to be looked at. It also asserts the three things a picture cannot show:

- every character resolves to a real model instead of silently falling back to
  the capsule
- each one carries an animator with both clips, and the clips have tracks — an
  animator whose paths resolve to nothing plays happily and moves no bones
- **the walking pieces are pointed the way they are walking.** In a still, a
  figure walking away and a figure walking towards you are the same silhouette,
  and art that faces the wrong way looks perfectly fine until it moonwalks.

Add to these before changing the draft or movement rules, not after.

The networked path is worth running whenever either changes: every peer prints
its `BOARD` *and* `PAWNS` fingerprints when a match ends, and all of them must
match. See `networking.md` §14.

---

## 10. Deliberately not here yet

Line of sight, doors that lock, the north-wall feature on the entrance, and
multi-level dungeons. The board is the surface those get built on; none of them
change the shape above.

What a room *contains* is no longer on that list — see [events.md](events.md) —
but what a room can DO is still narrow: a card shifts traits and hands out items,
and nothing on one moves a piece, seals a door or reaches another seat.

Pieces have no *state* worth showing beyond where they stand: no carried-item
model, no damage read on the model itself, no reaction to anything that happens
in the room. The rig can carry all of it — it has hands and a head — and none of
it exists.

Scoring is still the placeholder it always was: a turn is worth whatever the seat
rolls at the end of it, regardless of what was done with it. Movement and
exploration feed nothing yet. What is no longer a placeholder is the machinery —
see [dice.md](dice.md) §6.

Walls and floors are still generated boxes for every room, even the dressed ones —
if authored walls are ever wanted, that is the point at which an art scene has to
expose per-door nodes `RoomView` can hide, since a door can be sealed long after
the art is fixed. Room art is also static: nothing in a room scene animates,
reacts or is interactive, because a room's art is not allowed to know anything
about the match.
