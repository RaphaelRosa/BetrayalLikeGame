# POLYGON Fantasy Rivals

Twenty-one rigged monsters. This is the pack the haunt draws its foes from —
every `FoeCatalog` entry that has art maps to one through a scene under
`scenes/foes/`.

The rules that apply to every vendored pack are in [../README.md](../README.md).
Only what is specific to this one is below.

| | |
|---|---|
| Imported from | `PolygonFantasyRivals_Source_Files/Source_Files` (FBX) |
| Rig | 55 bones, Unreal-style names, **the same rig `fantasy_characters` uses** |
| Height | 1.8 m – 1.9 m, feet on `y == 0`, at metre scale already |
| Material | one, `Materials/fantasy_rivals_01_a.tres`, assigned through each `.import` |

## The three things that are different from `fantasy_characters`

**The rig is identical, so `PawnAnimation` drives them unchanged.** All
twenty-one answer `missing_bones()` with an empty list. That is why a monster is
a `PawnView` rather than a class of its own: it is a model on a base that walks
and faces where it walks, and none of that knows what a seat is.

**They are already in metres.** The character pack's FBX are in centimetres with
a `0.01` scale on the imported `Root`; these are authored at 1:1 and their `Root`
is identity. Both come out ~1.8 m tall, which is what rule 1 asks for — *nothing
is rescaled to fit* and neither of these needed to be.

**The material slot is named per file.** `fantasy_characters` dedups every
surface to `Alt1`; these carry the modeller's Maya names — `lambert14` on the
Troll, `lambert22` on the Dwarf, `_Ghost` *and* `lambert12` on the Spirit Demon.
So the `_subresources` block in each `.import` is keyed on that file's own slot
name rather than on a shared one, plus `.001`–`.008` for the dedup numbering the
importer assigns across a batch and does not keep stable.

## They face +Z

Same as `fantasy_characters`, and the same as `PawnView`'s contract, so
`scenes/foes/*.tscn` applies no correction. `--pawns` renders the monsters in a
row behind the seats; a model authored facing `-Z` looks fine standing still and
moonwalks the moment it is asked to cross a room, so that render is the check.

## What is here and what is not

`Characters/` holds all twenty-one plus three attachments — `SK_Arms_Upper_01`,
`SK_Arms_Lower_01` and `SK_MedusaSnakes_01` — which are partial rigs on purpose
and answer `missing_bones()` with a long list. They are attachments, not pieces;
nothing stands one on a base.

**The weapons are not vendored.** The pack ships an `SM_Wep_*` per character as a
separate mesh, and hanging one off a hand bone is an attachment system this game
does not have. Every monster is currently empty-handed. `SM_Base_Dungeon_01` and
the other display bases are not here either — `PawnView` builds its own, and its
base carries a meaning (whose piece this is) that a modelled plinth would fight.
