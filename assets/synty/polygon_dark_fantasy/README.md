# POLYGON Dark Fantasy

Gothic horror: tombs, crypts, pews, gibbets, pyres, gargoyles, ritual circles.
The nine rooms added after the first eighteen are dressed out of it.

The rules that apply to every vendored pack are in [../README.md](../README.md).
Only what is specific to this one is below.

| | |
|---|---|
| Imported from | `polygon-dark-fantasy-01/Assets/Synty/PolygonDarkFantasy` (a Godot 4.6 project) |
| Paths rewritten | `res://Assets/Synty/PolygonDarkFantasy/` → `res://assets/synty/polygon_dark_fantasy/` |
| Colliders | all stripped; 20 physics-body ROOTS retyped to `Node3D` |

Those twenty roots are the difference from the dungeon pack. Its `SM_Chr_*`
prefabs are rooted on a `CharacterBody3D`, which cannot simply be deleted — a
`.tscn` with no root will not load. They carry no properties of their own, so
retyping is lossless, and it is what leaves the pack with no physics in it at all.

## What was left out

`Models/Collision/` (nothing refers to it once the colliders are gone),
`Prefabs/Vehicles/`, the demo `Scenes/`, and `SM_Prop_Candelabra_01` — the one
file in the pack that embeds an absolute path to a material, in a binary that
cannot be rewritten.

`Textures/Windows/` and `Textures/Wallpaper/` were trimmed and then **put back**:
dropping them left 103 materials pointing at nothing. Keep the whole texture set.

## Watch the height

This pack is built for buildings, not for a tabletop tray. Bookshelves are 2.9 m
and the organ is 10 m, against 0.9 m room walls. Scale the individual prop where
it matters — `sanctum.tscn` and `larder.tscn` are the worked examples — and check
with `--art`.
