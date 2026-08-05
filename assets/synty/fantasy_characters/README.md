# POLYGON Fantasy Characters

Twelve rigged characters. Eight of them are the pieces on the board — every
entry in `Catalog` maps to one through a scene under `scenes/pawns/`.

The rules that apply to every vendored pack are in [../README.md](../README.md).
Only what is specific to this one is below.

| | |
|---|---|
| Imported from | `POLYGON_Fantasy_Characters_SourceFiles_v3/Source_Files` (FBX) |
| Rig | 55 bones, Unreal-style names, **identical across all twelve** |
| Height | 1.80 m – 2.07 m, feet on `y == 0` |
| Material | one, `Materials/fantasy_characters_01_a.tres`, assigned through each `.import` |

## Three things that will bite you

**They face `+Z`, and that is already `PawnView`'s contract**, so the scenes
under `scenes/pawns/` apply no correction. They carried a half-turn for a while
on the assumption the pack faced `-Z`, and the result was eight pieces that
walked backwards and turned their backs on the character select. If a future pack
does need turning, the correction belongs in its scene wrapper — with the pack —
rather than inside a view that has to work for the next one too.

**The bind pose is a T.** Arms straight out is a modelling pose, not a pose
anybody stands in. `PawnAnimation` brings them down as the base both clips are
built on, and it works out which way to turn each arm *from the rest pose* rather
than from a hard-coded sign. Skip that and every piece is a scarecrow.

**There are no animations.** Not in this pack and not in any of the others: every
character arrives rigged with a bind-pose `Take 001` and nothing else, which is
why `animation/import=false` in the `.import` files and why the clips are built
in code. `--pawns` renders them; it is the only view at which a walk cycle can be
told from a broken one.

## The rig

One library drives all twelve because the bone names match exactly. They are
case-inconsistent — `UpperArm_L` next to `lowerarm_l`, `Thigh_R` next to
`calf_r` — so `PawnAnimation.REQUIRED` lists them verbatim and `missing_bones()`
is checked before anything plays. A rig that does not match is left standing
still rather than folded inside out.

`Props/` holds fifteen character-scale extras (spellbooks, a lute, staves) on the
same atlas, for dressing a room that wants them.
