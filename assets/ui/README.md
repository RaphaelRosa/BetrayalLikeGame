# Vendored interface art

Third-party art, not project code, exactly like `assets/synty/`. All of it is
Synty INTERFACE content under the Synty Store EULA: usable in a built game,
**not** redistributable as source assets.

| Pack | What was taken |
|---|---|
| `INTERFACE_Dark_Fantasy_HUD_SourceSprites_v3` | Frames, plates, slot borders, parchment, and the stat / status / map / inventory icons |
| `INTERFACE_Dark_Fantasy_Menus_SourceFiles_v1` | The large panel and card frames, the banner, the bar, the vignette, and the menu icons |

Both packs are ~3,500 sprites and ~1 GB. **`assets/ui/dark_fantasy/` is a
curated 27 of them**, renamed by ROLE rather than by pack. The whole set is
under 600 KB, which is a set you can read the file listing of — and a listing you
can read is the difference between reusing the frame that already exists and
vendoring a fourth one that looks nearly the same.

Everything here is in git-lfs by extension, via the existing `*.png` rule in
`.gitattributes`. Nothing about that is specific to this directory.

## The rules, and why

**1. Named for what it does, not for what it was.** `frames/button.png`, not
`SPR_DarkFantasy_Box_Hotbar_01.png`. The source name is in the table at the
bottom of this file, which is the only place it is needed; every call site names
the role, so swapping the sprite behind a role is a `cp` and nothing else.

**2. One place knows these paths: [`UiSkin`](../../scripts/ui/ui_skin.gd).**
Nothing else may `load()` out of this directory. `--hud` walks `UiSkin` and
loads every path it names, so a sprite renamed or deleted is a line of harness
output rather than a pink rectangle somebody notices in a screenshot three weeks
later.

**3. The white ones are masks, and are meant to be tinted.** `parchment`,
`torn`, `slot`, `panel_fill`, `button` and every icon are drawn white on purpose. They carry their colour from `UiSkin`'s palette through
`modulate` / `StyleBoxTexture.modulate_color`, which is what lets one frame be a
gold event card and a red curse card without a second copy of the frame. Never
vendor a pre-tinted variant of one of these.

**4. Frames are 9-slice sources, and their margins live in `UiSkin`.** These
sprites have ornament — spikes, skulls, bone — sitting in the corners. A margin
that cuts through the ornament stretches it; the margins in `UiSkin.SLICE` were
measured against each sprite and are part of the asset, not a tuning knob. If
you swap the sprite behind a role, re-measure.

**5. Resized to UI scale on the way in, and that is why a margin is a number.**
The packs ship at 512–1024 px, which is source art, not interface art: a
`StyleBoxTexture` draws its corner regions at the *texture's* pixel size, so a
1024 px frame with an honest 1/8 corner puts a 128 px ornament on a 1152 px
screen. Every frame here was resampled (lanczos) to the size it is actually
drawn at — 256 px for a panel, 320 for a card, 128 for a slot and every icon —
and the `UiSkin.SLICE` margins are in those pixels. Resizing a *pack* is
forbidden in `assets/synty/` for a reason that does not apply here: 3D props
share a world and a metre, sprites share nothing but a screen.

**6. Lossless, mipmapped, and never promoted to a 3D format.** The `.import`
files were written before the first scan (`compress/mode=0`,
`mipmaps/generate=true`, `detect_3d/compress_to=0`). Mipmaps because a UI that
scales with the window is drawing these below their native size half the time;
lossless because VRAM compression breaks crisp ornament into blocks; and
`detect_3d/compress_to=0` because otherwise Godot re-imports a sprite as a 3D
texture the first time a 3D material touches it — which the character-select
portrait viewport counts as.

## What is here, and where it came from

`frames/` — 9-slice sources unless the last column says otherwise.

| Role | Source sprite | |
|---|---|---|
| `panel` / `panel_fill` | `Menus/DarkFantasyMenus/SPR_DarkFantasyMenus_Frame_Box_Large_01[_Background]` | |
| `card_curse` | `HUD/DarkFantasy/SPR_DarkFantasy_Frame_Box_Medium_11` (the skulled one) | scaled |
| `slot` / `slot_fill` | `HUD/DarkFantasy/SPR_DarkFantasy_Frame_Box_Small_01[_Background]` | |
| `button` | `Menus/DarkFantasyMenus/SPR_DarkFantasyMenus_Frame_Bar_Medium_01_Background` | |
| `banner` | `Menus/DarkFantasyMenus/SPR_DarkFantasyMenus_Frame_Bar_Large_01` | scaled |
| `parchment` | `HUD/HUD/SPR_HUD_DarkFantasy_Box_Medium_Parchment_01` | |
| `torn` | `HUD/HUD/SPR_HUD_DarkFantasy_Frame_Box_01` | |
| `vignette` | `Menus/General/SPR_DarkFantasyMenus_Background_Vignette_01` | scaled |

Two sprites were vendored and then dropped, and it is worth knowing why. The
pack's *matching* button frame (`Frame_Bar_Medium_01`, the ornamented twin of the
plate above) put its spikes exactly where a two-word label goes — a button is
mostly text, and ornament that competes with text loses. And a card-shaped frame
(`Frame_Box_Large_03`) had an opening a sixth of the card wide on every side,
which is a border thicker than the thing it borders; the card now wears `panel`,
9-sliced.

`icons/` — all white silhouettes, all tinted at the call site.

| Role | Source sprite |
|---|---|
| `trait_might` | `Icons_Stats/ICON_DarkFantasy_Stat_Strength_02_Clean` (a fist) |
| `trait_speed` | `Icons_Stats/ICON_DarkFantasy_Stat_Speed_01_Clean` |
| `trait_wits` | `Icons_Stats/ICON_DarkFantasy_Stat_Wisdom_01_Clean` (an open book) |
| `trait_nerve` | `Icons_Status/ICON_DarkFantasy_Status_Defense_01_Clean` (a shield) |
| `symbol_event` | `Icons_Inventory/ICON_DarkFantasy_Inventory_Notes_01_Clean` (a scroll) |
| `symbol_curse` | `Icons_Status/ICON_DarkFantasy_Status_Cursed_01_Clean` (a spiral) |
| `symbol_item` | `Icons_Map/ICON_DarkFantasy_Map_Treasure_01_Clean` (a gem) |
| `symbol_boon` | hand-drawn white sparkle mask (not Synty) — replace with a pack icon when the source packs are to hand |
| `verb_move` | `Icons_Inventory/ICON_DarkFantasy_Inventory_Boot_01_Clean` (a boot) |
| `verb_door` | `Icons_Map/ICON_DarkFantasy_Map_Key_01_Clean` (a key) |
| `verb_end_turn` | `Icons_Status/ICON_DarkFantasy_Status_Time_01_Clean` (an hourglass) |
| `satchel` | `Icons_Inventory/ICON_DarkFantasy_Inventory_Backpack_01_Clean` |
| `skull` | `Icons_Map/ICON_DarkFantasy_Map_Skull_01_Clean` |
| `cancel` | `Menus/Icons_Menu/ICON_DarkFantasyMenus_Menu_Cancel_01_Clean` |
| `sheet` | `Menus/Icons_DarkFantasyMenus/SPR_DarkFantasyMenus_Icon_Book_01` |
| `log` | `Menus/Icons_DarkFantasyMenus/SPR_DarkFantasyMenus_Icon_Scroll_01` |
| `rotate` | `Menus/Icons_DarkFantasyMenus/SPR_DarkFantasyMenus_Icon_Arrow_02` |
| `exit` | `Menus/Icons_DarkFantasyMenus/SPR_DarkFantasyMenus_Icon_Exit_01` |

## Adding another sprite

1. Copy it in under a ROLE name, into `frames/` or `icons/`.
2. Copy a neighbouring `.png.import` beside it and fix `source_file`.
3. Give it a constant in `UiSkin`, and a `SLICE` entry if it is a frame.
4. `--hud`, which will tell you if the path is wrong before anything renders.
