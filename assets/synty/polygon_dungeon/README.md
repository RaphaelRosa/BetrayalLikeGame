# POLYGON Dungeon

The default dungeon pack: stone rooms, props, items, weapons. Most of the rooms
in `RoomCatalog` are dressed out of it.

The rules that apply to every vendored pack — metre scale, no colliders, what
may and may not be `sed`ed — are in [../README.md](../README.md). Only what is
specific to this one is below.

| | |
|---|---|
| Imported from | `polygon_dungeon_01/Assets/PolygonDungeon` (a Godot 4.5 project) |
| Paths rewritten | `res://Assets/PolygonDungeon/` → `res://assets/synty/polygon_dungeon/` |
| Colliders | all stripped; `load_steps` recomputed to match |

## What was left out

**`Models/Characters/` and `Prefabs/Characters/`.** Those `.mesh` files embed an
absolute `res://Assets/PolygonDungeon/.../lambert1.material` path in a binary
format where the string cannot be swapped for a longer one, so they cannot be
moved without breaking. The pieces on the board come from `fantasy_characters`
instead, which ships as FBX and has no such problem.

Also dropped: the demo `Scenes/`, `Models/CollisionCustom/` (nothing refers to it
once the colliders are gone), and the stray `.depren` / `.bak` / `.failed_import`
files.

## Using it

Instance a prefab into a room art scene under `scenes/rooms/` and place it in
metres. `--art` measures every dressed room against its tile; run it after
touching one.
