# POLYGON Boss Zombies

Four rigged zombie bosses: Blobber, Brute, Slobber, Wretch. Foes, like
`fantasy_rivals` — a `FoeCatalog` entry reaches one through a scene under
`scenes/foes/`.

The rules that apply to every vendored pack are in [../README.md](../README.md).
Only what is specific to this one is below.

| | |
|---|---|
| Imported from | `PolygonBossZombies` source files (FBX) |
| Rig | **57 bones**, Unreal-style names, a superset of the other two packs' 55 |
| Height | ~1.85 m, feet on `y == 0`, at metre scale already |
| Material | one, `Materials/boss_zombies_01_a.tres`, assigned through each `.import` |

## Fifty-seven bones, and it does not matter

This rig has two more bones than `fantasy_characters` and `fantasy_rivals`, and
all four still answer `PawnAnimation.missing_bones()` with an empty list. That is
the whole reason that method asks *which bones are missing* rather than *how many
bones are there*: a rig with extras is a rig the clips can still drive, and a
count would have rejected these four for having too much.

## The material slot is named per file

`ZombieBoss_A` on the Blobber and the Wretch, `ZombieBoss_D` on the Brute,
`ZombieBoss_01` on the Slobber. Keyed per file in each `.import`, exactly as
`fantasy_rivals` is and for the same reason.

## What is not here

Only the four `SK_Chr_ZombieBoss_*` characters and the `PolygonZombieBoss_Texture_0*`
set. The pack's hair, tiara, bandana and facial-hair attachments are a
per-character dress-up system, and its props and vehicles are for a game with
streets in it. **None of them is vendored** — see rule 1 in
[../README.md](../README.md) about copying in minus anything for a different
game.

Nothing points at these four yet: they are here for the haunts still to be
written. `--deps` is what decides whether an unused pack costs anything in an
export, and today it says they are not reached.
