# POLYGON Dungeons Realms

Dungeon expansion: environment pieces, props and runes, including a dwarven set.
Vendored as FBX and imported here.

The rules that apply to every vendored pack are in [../README.md](../README.md).

| | |
|---|---|
| Imported from | `POLYGON_Dungeons_Realms_SourceFiles_v5/FBX` |
| Taken | `SM_Env_*`, `SM_Prop_*`, `SM_Rune_*`, `SM_Generic_*` — 919 meshes |
| Left | buildings, weapons, vehicles, FX, the skydome and the characters |
| Material | `Materials/dungeons_realms_01_a.tres`, assigned through each `.import` |

The `.import` files were written before the first scan, with LOD and shadow-mesh
generation off and the material already assigned, so the whole pack imported in
one pass. Godot still logs a failure per mesh for the texture path the FBX itself
embeds (a `.psd` on somebody's Dropbox); that reference is dead in the source
file and the external material overrides it regardless.
