# Vendored art

Third-party art, not project code. Nothing under `assets/` is authored by this
repo. All of it is Synty POLYGON content under the Synty Store EULA: usable in a
built game, **not** redistributable as source assets.

All of it lives in **git-lfs** — see `.gitattributes`, which tracks by extension
so the rule cannot be sidestepped by putting a mesh somewhere else. Godot's own
`.tscn` / `.tres` / `.import` deliberately stay out: they diff, and a scene you
cannot open without a second server is a bad trade.

| Pack | What it is | How it arrived |
|---|---|---|
| `polygon_dungeon` | Stone dungeon: props, environment, items, weapons. The default. | Godot project |
| `polygon_dark_fantasy` | Gothic: tombs, pews, gibbets, gargoyles, pyres. | Godot project |
| `dungeons_realms` | Dungeon expansion: environment, props, runes. | FBX source |
| `elven_realms` | Props, items and environment only. | FBX source |
| `fantasy_characters` | Twelve rigged characters. Every piece on the board. | FBX source |
| `fantasy_rivals` | Twenty-one rigged monsters. The haunt's foes. | FBX source |
| `boss_zombies` | Four rigged zombie bosses. Foes, none wired yet. | FBX source |

## The rules, and why

**1. Metre scale, pivot on the floor, and nothing is rescaled to fit.** Every
pack is authored in metres and so is the board: a cell is
`BoardConfig.CELL_SIZE` = 4 m and a character is a person's height. A fudge
factor per pack is a fudge factor to re-derive every time a pack is added, and
it makes a barrel from one pack the wrong size next to a barrel from another.
Scale an *individual* prop when it is genuinely wrong for a tabletop (the Dark
Fantasy bookshelves are 2.9 m against 0.9 m walls); never scale a pack.

**2. No colliders. Anywhere.** Every `StaticBody3D` / `CollisionShape3D` was
stripped from the Godot-project packs on the way in, physics-body roots were
retyped to `Node3D`, and the FBX packs never generate any. This is not tidying,
it is the board's rule: a click is a ray against the `y == 0` plane
(`BoardConfig.ray_floor_distance`), never a physics query, which is exactly what
lets a room be dressed as heavily as you like without any of it becoming
something a player cannot click through. A prefab that ships a collider is a trap
for whoever drags it into a room scene next.

**3. One external material per pack.** The FBX packs assign theirs through
`_subresources/materials` in each `.import`, so every instance is correct without
per-scene overrides. The key is claimed under every name Godot's importer might
dedup the slot to (`Alt1`, `Alt1.001`, …) because that numbering is assigned
across an import batch and is not stable.

## Godot import notes, the hard way

**Never `sed` a `.res` or `.mesh`.** They are binary. Path rewriting on the way
in is text formats only (`.tscn`, `.tres`, `.import`); a rewrite through a binary
corrupts it, and a longer replacement path cannot fit a length-prefixed string
even in principle. This is why `polygon_dungeon` has no characters: those `.mesh`
files embed an absolute `res://Assets/PolygonDungeon/...` material path that
cannot survive being moved.

**`valid=false` in a `.import` is sticky.** Kill Godot mid-import and it marks
the import failed and stops retrying — deleting `.godot/imported/*` does not
help, because the stale `.md5` marker says everything is up to date. Delete the
`.import` file and let it regenerate.

**Import once, with the settings already in place.** `.import` files can be
written before the first scan; Godot fills in `uid` and `path` itself. For the
1236 FBX here that is one import pass instead of two.

## Adding another pack

1. Copy in, minus demo scenes, collision meshes and anything for a game with an
   outdoors. Keep the whole texture set — trimming it leaves materials pointing
   at nothing.
2. Rewrite `res://` paths in text formats only. Check for binaries that embed
   them: `grep -rl --binary-files=text "<old prefix>" .`
3. Strip colliders (Godot packs) or pre-write `.import` files (FBX packs).
4. Import, then confirm nothing is still on an inline material and no `.import`
   came out `valid=false`.
5. `--art` for anything you dress with it, `--pawns` for anything you stand on
   the board.
