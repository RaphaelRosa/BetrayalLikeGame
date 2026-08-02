# The Board

The dungeon the match is played on: how a room is authored, how the board grows
as it is explored, and how the 3D view relates to it.

Read [networking.md](networking.md) first — the board is grown by ordinary
server-validated actions and inherits every rule described there.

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
| `RoomView` | `room_view.gd` | 3D floor + walls for one room (or a ghost preview). |
| `BoardView` | `board_view.gd` | Draws rooms as they land, doors, the ghost, the camera. |

Everything above `RoomView` has no engine dependency beyond `RefCounted` — no
nodes, no scenes, no rendering. That is what lets the server, the AI and the
headless harness all reason about the board with no renderer in the process.

`room_id` is to the board what `slot_id` is to the seat model: the stable
identity everything else keys off. It is also the room's index in
`BoardGrid.rooms`, and the entrance is always room 0.

---

## 4. Authoring a room

Rooms are content. They live in `RoomCatalog.ROOMS` and are written **unrotated**,
footprint starting at `(0,0)`:

```gdscript
{
    "id": &"long_hall", "name": "Long Hall", "size": Vector2i(3, 1),
    "doors": [Vector3i(0, 0, _W), Vector3i(2, 0, _E), Vector3i(1, 0, _S)],
},
```

- `size` is `Vector2i(columns, rows)` — so `Vector2i(1, 3)` is a tall corridor
  one cell wide.
- A door is `Vector3i(cell_x, cell_y, direction)`. Its cell must be inside the
  footprint and it must face **off the edge** of it.
- `wall_features` decorate a wall that stays solid. They are fiction and
  rendering, never a way through.

Run `--board` after editing: it validates every entry — footprints, doors facing
inwards, two features on one wall, duplicate ids — before it checks anything else.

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

Opening a frontier door **is** a seat's turn. What happens next is entirely
server-side, and the player is only ever asked about the one case that is a real
decision:

1. The server draws from the deck and asks `BoardGrid.legal_placements()` where
   that room could go against this door. A legal placement means one of the
   room's own doors meets the opened door **and** nothing overlaps.
2. **No legal placement** → the room goes to the bottom of the deck and the next
   is drawn. The player never sees it. A draft that cannot be placed is not a
   decision, it is noise.
3. **Exactly one legal placement** → it is placed. There is nothing to choose.
4. **Several** → the options are offered. The active seat cycles through them
   (each shown as a translucent ghost), then places or re-drafts.
5. **Nothing in the whole deck fits** → the door is sealed. It is a dead end for
   the rest of the match.

Re-drafting sends the room to the **bottom** of the deck, not out of the game:
the board keeps changing shape, so a room that fits nowhere right now may fit
later. `RoomDeck.next_offer()` bounds its search by the deck size, so a board
where nothing fits terminates instead of cycling forever.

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

## 6. Replication: facts, not snapshots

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
HUD ──request_open_door()──┐
HUD ──request_redraft()────┼──> _srv_submit_action ──> _server_submit_action
HUD ──request_confirm()────┘         (untrusted)       (resolves ownership)
                                                              │
AI ──action dictionary───────────────────────────────> _server_perform
                                                              │
                                              validate, mutate, broadcast _clt_*
```

An AI's action and a human's action are the same dictionary and take the same
path. Nothing downstream branches on which it was.

---

## 7. The 3D view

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
- The pending placement is drawn as a translucent ghost, and the camera frames
  the ghost too — otherwise the player is asked to judge a placement they cannot
  see.
- Each room is drawn slightly smaller than its footprint (`TILE_INSET`), so
  neighbouring rooms read as separate tiles on a table rather than one welded
  mesh.
- The camera is orthogonal and angled — a board seen from a chair. It is fitted
  by projecting the board's corners into camera space, eases rather than snaps as
  the dungeon spreads, and re-fits on window resize (an ortho camera keeps its
  *vertical* extent, so a narrower window would otherwise clip the sides).

Geometry is generated before the node enters the tree, so nothing here depends on
`_ready()` ordering.

---

## 8. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Catalog + board invariants. No sockets, no scenes.
"$GODOT" --headless --path . -- --board

# Plays solo to a placement choice and writes user://board_shot.png.
"$GODOT" --path . -- --shot
```

`--board` validates every authored room, then checks the fixed starting board and
explores whole dungeons the way the server would — once taking every first
option, once injecting re-drafts so the back-of-the-deck path runs too. It
asserts:

- **the starting board** — same tile, same origin, same doors, every match
- **replay** — the same seed and the same choices rebuild the same board, which
  is exactly what every peer does from the broadcast facts
- **no repeats** — no room id placed twice
- **no overlaps** — no cell claimed by two rooms, occupancy index agrees
- **doors** — every socket sits on its room's edge facing out; links are mutual
  and face each other across the same wall; no frontier door opens onto a placed
  room
- **reachability** — every room connected back to the entrance

Add to these before changing the draft rules, not after.

---

## 9. Deliberately not here yet

Pawns and occupancy, choosing *which* door to open (the HUD currently offers the
oldest frontier door, because picking one is a pawn's job), movement, line of
sight, room contents, doors that lock, the north-wall feature on the entrance,
multi-level dungeons, and any art beyond untextured boxes. The board is the
surface those get built on; none of them change the shape above.
