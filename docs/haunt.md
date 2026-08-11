# The Haunt

What happens when the curse roll finally comes up short: the night gets a name,
something comes up the stair, and the match acquires an ending.

Read [events.md](events.md) first — the curse track is the clock this is the
alarm on, and everything here inherits the replication contract described in
[networking.md](networking.md). [board.md](board.md) §6 is the turn a fight is
spent out of, and [dice.md](dice.md) is the die it is fought with.

This is [Betrayal at House on the Hill](https://en.wikipedia.org/wiki/Betrayal_at_House_on_the_Hill)'s
haunt. The tabletop's omen is a **curse** here and its haunt roll is the **curse
roll**; the haunt itself keeps its name. The **traitor** is deliberately not here
yet — see §9, and note that the hole left for one is a value rather than a gap.

---

## 1. The model in one paragraph

There is **no round cap on the exploration**. It ends when the curse track
breaks, and nothing else. When it does, the **curse that broke it names a
haunt**: a story, some monsters, a goal for each side, and a doom. Damage stops
being clamped above the skull. Every round after the last seat's turn, the
**dungeon takes one of its own** and walks its monsters at whoever is nearest.
Both sides are asked after every action whether they have finished, and the first
one that has, wins.

```
   curses accumulate ──> the roll comes up short ──> THE REVEAL
                                                          │
                        ┌─────────────────────────────────┴────────────────┐
                        the curse names a haunt                 monsters go down
                        (HauntCatalog.REVEAL)                   in the omen room
                        │                                                  │
                        └──> heroes' goal   vs   dungeon's goal   <────────┘
                                     │                  │
                             first one met wins, and the doom is the deadline
```

A haunt is **one broadcast fact turning into a second half of a match on every
peer independently**. Nothing about the reveal crosses the wire. See §6.

---

## 2. The types

| Type | Script | Role |
|---|---|---|
| `HauntSide` | `haunt_side.gd` | The vocabulary: `HEROES`, `DUNGEON`. |
| `HauntDef` | `haunt_def.gd` | One night: tome, spawns, a goal per side, the doom. |
| `HauntCatalog` | `haunt_catalog.gd` | Every authored haunt, **and the reveal table**. |
| `HauntGoal` | `haunt_goal.gd` | Every win condition. **The extension point.** |
| `HauntState` | `haunt_state.gd` | Which night, whose side, how it ended. |
| `FoeDef` | `foe_def.gd` | One monster's numbers. |
| `FoeCatalog` | `foe_catalog.gd` | Every authored monster. |
| `Foe` | `foe.gd` | One monster on the board. |
| `FoeRoster` | `foe_roster.gd` | All of them, and where they may go. |

Everything is `RefCounted` — no nodes, no scenes, no rendering — for the reason
the board, item and event layers are: the server, the AI and the headless harness
all reason about a monster with no renderer in the process.

`HauntSide` is its own file and names nothing, exactly like `RoomSymbol`. Every
other type here names a side, and a vocabulary that named them back would be a
cycle. `HauntGoal` is handed `round` and `doom_round` rather than the
`HauntState` that holds them, for the same reason.

---

## 3. The reveal

> The player who broke the track cross-references the omen and the room it was
> found in, and that names both the haunt and the traitor.

That is the tabletop's rule. Here the key is the **curse alone**:

```gdscript
const REVEAL: Dictionary[StringName, StringName] = {
    &"black_dog": &"hungry_dark",
    &"cracked_bell": &"bell_woke",
    ...
}
```

One axis rather than two, and written out in full — thirteen lines is honest
about how much content there is, where a default would hide it and would let a
curse added later silently inherit somebody else's night. The room axis is a
**wider key, not a different mechanism**: when there are enough haunts to want
it, this becomes a dictionary of dictionaries and nothing that reads it changes.

Thirteen lines point at **two** nights, and which curse points where is the whole
of what makes the omens feel like they meant something. The five that are about
being followed, bitten or dug a hole for — `black_dog`, `the_bite`,
`long_shadow`, `second_shadow`, `open_grave` — wake **The Hungry Dark**; the rest
still wake **What the Bell Woke**. The two are inversions of each other: one asks
the living to destroy a thing, and the other asks them only to still be there,
which is the same doom clock read from the other end.

The **omen and the omen room** are remembered on `CurseTrack` (`last_curse`,
`last_slot`, `last_room`), set inside `take()` on every peer. Not read off
`MatchController.last_card_id`: that field belongs to the card currently on the
table, and by the end of the turn it may have moved on.

### The break with no curse behind it

`CurseTrack.force_break()`. See §8 — it is reachable, so `HauntCatalog.reveal()`
answers `DEFAULT_HAUNT` for an empty id and `HauntDef.WHERE_BREAKING` falls back
to the entrance. Rare, and still a match rather than an error.

---

## 4. Monsters

A `FoeDef` is **flat numbers and a wound count**, not tracks:

```gdscript
{
    "id": &"bell_warden", "name": "The Bell-Warden",
    "blurb": "It has been standing in the dark with its hands over its ears…",
    "traits": {Traits.MIGHT: 5, Traits.SPEED: 3},
    "stamina": 4,
},
```

A `Pawn` has four tracks because a character is a thing that gets worn down in
four different ways and heals back. A monster hits, takes so much, and stops —
authoring four tracks per monster would express something no rule ever reads.
Might and Speed are required; nothing asks a monster to know or to flinch.

- `foe_id` is **spawn order**, exactly as `room_id` is placement order and
  `item_uid` is grant order. Every peer walks the same `HauntDef.spawns` once and
  arrives at the same ids, so it never crosses the wire.
- A foe **stands in a room**, never on a cell, and walks the **door graph** —
  `BoardGrid.route()`, the same BFS a piece's walk animation follows.
- It gets `Speed` actions on the dungeon's turn, in the same currency a seat
  spends: a step is one, a swing is one.
- It **cannot explore, cannot carry items and is never dealt a card.** The
  discovery loop belongs to the living.

### Its model

`FoeDef.art` is a scene path and behaves exactly like a character's `Catalog`
entry: optional, kept a path rather than a `PackedScene` so the catalog stays
loadable headless, and instantiated by `PawnView.build_foe()` — the *same* view a
seat's piece uses. A monster is a model on a base that walks the door graph and
faces where it walks, and none of that knows what a seat is. What differs is one
colour: every monster wears `PawnView.FOE_COLOUR`, so the board never has to be
read to work out which pieces are yours, and it gets no turn highlight because
the highlight means "this seat is on the clock".

Monsters come from `assets/synty/fantasy_rivals/`, and from nowhere else. Its rig
is the same one `fantasy_characters` uses — so `PawnAnimation` drives them
unchanged. The scene wrappers live under `scenes/foes/`, and `--pawns` renders
them in a row behind the seats: it is the only view at which a walk cycle can be
told from a broken one, and the only check on which way a model is authored to
face. `--haunt` asserts the narrower half of that headlessly — every wrapper's
rig carries all of `PawnAnimation.REQUIRED`, because "this pack needs no
correction" is a claim about a skeleton, and a rig one bone short animates
nothing and reports nothing.

**`boss_zombies` is vendored but it is not a source.** It is in
`export_presets.cfg`'s `exclude_filter`, so a `FoeDef.art` pointed at it would
give a working monster in the editor, a green `--haunt`, a green `--pawns`, and a
bare coloured base in `Out/windows/TheDungeon.exe` — the one place nothing checks.
Wiring a monster from that pack means taking it out of the filter and re-measuring
with `--deps` first, not after.

**A foe's art is a `--deps` root.** Its model is a PATH in a catalog loaded at
runtime, so nothing in the scene tree depends on it and the exporter cannot work
it out. Leave it out of that walk and `--deps` reports a whole pack unreachable,
`exclude_filter` excludes it, and the monsters come up as bare bases in the build
and nowhere else.

### Down is not dead

Wounds accumulate to `stamina` and then it goes over. What that means was decided
when the haunt spawned it:

```
mortal: true   ->  destroyed, for good
otherwise      ->  STUNNED: it misses its next dungeon turn, wounds wiped
```

That is the tabletop's rule, and it is the difference between a haunt you survive
and a haunt you win. A stunned monster is **flipped over, not gone** — it is
still on the tile, it can still be hit, and it is still in the way.
`HauntGoal.authoring_errors()` refuses a `SLAY` goal aimed at something the haunt
did not mark mortal, because that is a goal you can work towards forever and it
looks exactly like a hard haunt until somebody reads the table.

---

## 5. Fighting

The tabletop's opposed roll and nothing more:

```
both sides throw Might
higher total hurts the lower by the DIFFERENCE
a tie hurts nobody
```

- The seat's half goes through `MatchController.dice_for_roll()`, so a satchel
  and a curse count towards a swing on exactly the terms they count towards
  anything else — `combat` finally pays off. The monster's does not: it carries
  nothing and is cursed by nothing.
- **Who attacked decides only who paid an action.** Winning a fight you did not
  start is entirely possible and is one of the better things that can happen to a
  cornered piece. The Bell-Warden losing two lunges in a row is a normal reading
  of that rule.
- Attack is a turn verb like any other: `{"kind": "attack", "foe": id}` through
  the one `_srv_submit_action` wire entry. **No second entry point, ever.**
- `has_action_left()` counts a swing, so a piece with nowhere to go and nothing
  to open does not have its turn ended out from under it while something is
  standing in the room.

### Which fights an AI seat picks

Every seat without a human is played by an agent, so "should I swing at this?" is
a question the game answers far more often than a player does.

`MatchController._swings_worth_taking()` hands the agent `swings_worth_it`: the
subset of `attack_targets` this seat is **not outmatched at** (its `combat` dice
against the monster's Might), plus **anything its side's goal named**. A `SLAY`
haunt still sends the living at the thing they were sent for, however badly that
goes; an `OUTLAST` haunt lets them walk away from a Might 5 monster they cannot
remove.

It is built on the server for the reason every other shortlist is — the goal, the
satchel and the monster's Might are questions only the server can ask, and the
agent is handed what is already true. It is **not a legality**: it is a subset of
a legal list, the same shape `targets_with_doors` is, and a seat that ignores it
is playing badly rather than illegally. Cornered — nowhere to step and nothing to
open — the agent swings at whatever is there regardless.

### Where the damage lands

`Traits.split_damage()`. The tabletop asks the loser to split it between Might
and Speed however they like; here it is a rule instead — each point lands on
whichever eligible trait is currently **worth the most**, ties to `Traits.ALL`
order.

That is what a player would choose anyway (give up what you can best afford) and
it has two properties a prompt would not. It is **deterministic**, so it runs
inside a `_clt_*` handler on every peer with nothing sent. And it **spreads**, so
three points never dig one trait to the skull while the rest of the sheet is
untouched — a piece dies because it lost several fights, not because it lost one
badly.

### Death

`MatchController.is_lethal()` now answers `HauntState.running()`. This was
written as a question against exactly this day: every clamp in `Traits` already
read it, so a whole half of the match became deadly by one line learning an
answer.

A dead piece still comes round on the clock and its turn is that **it does not
get up** — handled as an ordinary turn that ends immediately rather than by
skipping the seat, so the round still advances, the dungeon still gets its turn
at the wrap, and the doom still runs. A table cannot win by having nobody left to
take a turn.

### Who is asked first

`HauntGoal.winner()` asks the **living first**, and that ordering is a rule: a
blow that destroys the last monster and kills the last hero in the same exchange
is a win, because somebody got there and it cost everything. Asking the dungeon
first would make the same exchange a loss, which is a different game.

It lives beside the goals rather than on the controller, and that is not
housekeeping. Its behaviour is a **four-way matrix** — heroes standing or not,
against whichever kind each side holds — and the two bends below are the only
things in this layer that no other check can see: `is_met` on a bare roster and
the doom arithmetic on a bare dictionary each exercise one half of an answer this
function then ORDERS. As a pure function of the two goals and the bag it is
something `--haunt` can drive through every cell of that matrix, on the goal pairs
the authored nights actually hold. `MatchController._haunt_winner()` is now the
impure half: which round it is, and whose monsters are on the board.

That argument is about a goal somebody **did** something to meet, so it bends in
two places, both around the same word:

- A dead table is not asked whether it **outlasted**. `OUTLAST` is met by a
  number and asks nothing about who is alive to see it, which was harmless while
  only the dungeon ever held it. `hungry_dark` hands it to the living.
- The annihilation shortcut — nobody standing loses the night — **stands down for
  a dungeon whose own goal is `SLAUGHTER`**, because that goal says the same thing
  more carefully: it refuses a table with nobody in it, and the shortcut would
  hand that table over. A goal answered one line above it decides nothing.

---

## 6. The dungeon's turn

One per round, after the last seat, and it is a **state of the loop rather than
an entry in `turn_order`**. The seat order stays seats-only and stays derived
from the match seed, so adding the dungeon changed nothing about how a match is
set up.

Each monster, in `foe_id` order:

1. `begin_dungeon_turn()` — budget in hand, or one turn spent getting back up.
2. While it can act: **hit whoever is in this room**, or **step towards the
   nearest living hero** along `BoardGrid.route()`.
3. `FOE_BEAT` between actions, held server-side. A pause each peer took for
   itself is a pause each takes at a different moment.

Quarry is the reachable living hero in the fewest rooms, ties to the lowest
`slot_id`. Deterministic — the fingerprints would notice a monster changing its
mind even if nobody watching did.

---

## 7. Replication: one fact, two halves of a match

Only **five** things here are broadcast, and each is a decision rather than a
consequence:

```
_clt_force_break()                                  the deck is server-private
_clt_dungeon_turn(round_no)                         the dungeon is on the clock
_clt_move_foe(foe_id, room_id)                      which hero it chose to chase
_clt_attack(slot, foe, by_foe, hero_faces, foe_faces)   the dice
_clt_haunt_over(winner)                             the server's verdict
```

The list is exhaustive and the count is part of it: this section's whole job is to
say what is sent so the next author knows the rest is derived, and an enumeration
that is a member short is worse than none. `_clt_dungeon_turn` is the one that
reads as though it could be derived and cannot — the seat loop knows when the last
seat has finished, but the dungeon's turn is where every monster's budget is
handed back (`FoeRoster.begin_dungeon_turn()`), and a budget each peer reset for
itself is the stun rule counted twice on one machine and not at all on another.

Everything else is **derived on every peer**:

- **Which haunt.** The curse is on the track and the table is content.
- **The spawns, and where they stand.** `HauntDef.spawns` walked in order against
  `HauntState.spawn_room()`.
- **The damage an exchange did.** Both sets of faces crossed; the difference is
  arithmetic every peer can do on dice it can all see. Same call
  `_clt_curse_roll` makes when it sends faces and lets each peer decide whether
  they broke.
- **Which traits it came off.** `Traits.split_damage()` is deterministic.
- **Every budget**, seats' and monsters' alike, charged in the handler.

The **winner** does cross, and it is the one thing here that must. It is the
server's reading of the goals at one particular moment, and a peer re-deriving it
afterwards would be scoring the match a second time off state that has moved on.
Same call `server_shift_trait()` makes when it sends a delta.

`HauntState.fingerprint()` and `FoeRoster.fingerprint()` are printed by every
peer alongside the board's, the roster's, the satchels' and the track's when a
match ends. Six numbers, and any one differing means replay has diverged.

---

## 8. Why the exploration cannot hang

**The round cap is gone.** The tabletop has none, and a match that stopped after
three rounds was ending on a number rather than on anything that had happened.

That leaves exactly one way for a match to hang. Exploration is the only thing
that draws curses; curses are the only thing that breaks the track; the track
breaking is the only thing that starts the half of the match that can end. A
dungeon that runs out of doors before the roll ever came up short would be a
table walking in circles forever.

So there are two brakes and one of them always bites:

1. **The certainty.** Six dice cannot pass twelve, so the thirteenth curse breaks
   the track outright. `CurseCatalog.validation_errors()` holds those two numbers
   together. *Today the room deck carries only 11 curse rooms, so this is likely
   rather than certain — see below.*
2. **The backstop.** `CurseTrack.force_break()`, called when the room deck is
   empty or the board has no frontier doors left. It is a **rule, not a timeout**:
   when there is nothing left behind any door, the waiting is over.

`--haunt` asserts the backstop works and prints how far the first brake is from
being a guarantee.

### The tuning lever

How long the exploration lasts is **how many rooms carry a curse symbol**, and
nothing else. More curse rooms means curses accumulate faster, the threshold
climbs faster, and the haunt arrives earlier. `RoomCatalog` currently carries 11
of 47; a typical match breaks somewhere around the sixth to eighth curse, which is
most of the board. Raising it to 13 would make the honest break a certainty and
retire the backstop to a genuine edge case.

---

## 9. Adding a haunt

Two rows and a line:

```gdscript
# 1. FoeCatalog.FOES — if it needs a monster nobody has authored yet
{"id": &"…", "name": "…", "blurb": "…",
    "traits": {Traits.MIGHT: 5, Traits.SPEED: 3}, "stamina": 4},

# 2. HauntCatalog.HAUNTS
{
    "id": &"…", "name": "…", "tome": "…",
    "spawns": [{"foe": &"…", "where": HauntDef.WHERE_BREAKING, "mortal": true}],
    "goals": {
        HauntSide.HEROES:  {"kind": HauntGoal.SLAY, "foe": &"…"},
        HauntSide.DUNGEON: {"kind": HauntGoal.OUTLAST},
    },
    "doom_rounds": 4,
},

# 3. HauntCatalog.REVEAL — point some curses at it
```

Then run `--haunt`. It refuses a haunt with no tome, a side with nothing to do, an
unknown goal, a monster nobody authored, a slay goal aimed at something
unslayable or never spawned, a spawn place that does not exist, a doom of nought
or of more than `MAX_DOOM_ROUNDS`, and a haunt no curse reveals.

**A new win condition** is an arm in `HauntGoal`, and the file's header lists the
five places to touch. `describe()` takes the **side being told** as well as the
goal, because the same goal is not the same sentence to both of them: `OUTLAST`
is the dungeon's patience in one haunt and the living's endurance in the next.
Goals **read** the simulation and never write to it —
stricter than `ItemEffects`, which mutates — because a verdict is a question, and
asking a question twice must give the same answer. No RNG, ever, for the reason
`ItemEffects` has none.

---

## 10. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Catalogs, the reveal, the fight, the stun rule, the doom, and termination.
"$GODOT" --headless --path . -- --haunt

# The whole thing, one process, exploration through to a verdict.
"$GODOT" --headless --path . -- --solo
```

`--haunt` validates every foe and haunt, then asserts:

- **the reveal** — every curse names a real night, every night is reachable, a
  break with no curse still names one, and every haunt can put its monsters
  somewhere
- **the rigs** — every monster's wrapper brings a skeleton carrying all of
  `PawnAnimation.REQUIRED`, because a rig one bone short animates nothing and
  says nothing about it
- **the damage split** — deterministic, physical stays out of the mind, three
  points spread rather than pile, a point goes where there is most to give
- **the fight** — higher total hurts lower by the difference, a tie hurts nobody,
  a monster throws its Might and nothing else
- **the stun rule** — down is not dead unless the haunt said so, a stun costs
  exactly one turn and wipes the wounds, a stunned monster is still in the room,
  slay means every one of them, and slaying something never spawned is not
  already done
- **slaughter** — the dungeon's own verb: not met with one piece still on its
  feet, met with the whole table down, counted for the ending screen, and a table
  with nobody in it is not a finished one either
- **who is asked first** — the whole four-way matrix of §5, on both authored
  nights' goal pairs: the last blow paid for with everybody is still a win, a dead
  table is never asked whether it outlasted, an empty one is not slaughtered, and
  no night is already over the round it begins in
- **the state** — the haunt begins once and never restarts, everybody starts on
  the heroes' side, the doom is counted from the round it arrived in, the dungeon
  wins one round PAST the doom rather than on it, and both sides can say what
  they want
- **termination** — the backstop breaks an unbroken track and only once, the omen
  room is remembered and fingerprinted, and a fully explored board really does run
  out of both deck and frontier

`--solo` is what proves the loop: it drives a whole match from the entrance to a
verdict, swinging at anything in the room, and prints `FOES`, `HAUNT` and
`VERDICT` alongside the other four fingerprints.

---

## 11. Deliberately not here yet

**The traitor**, and it is the big one. `HauntState.sides` exists, every entry is
`HEROES`, and `side_of()` is asked rather than assumed everywhere it matters. The
day a reveal names a traitor, that array is what changes — no goal, no RPC, no
rule and no HUD learns a new case. What is genuinely missing is **hidden
information**: this architecture broadcasts everything to everybody, and a Tome
one seat can read and the others cannot is a subsystem of its own.

**Goals beyond destroy, outlast and slaughter.** `HauntGoal` has three arms, and
the third is only the first one pointed the other way. Retrieval
(`deliver` items to a place), ritual (`rite`), trials (`trials` — per-seat
progress rather than world state) and escape (`gather`) are each one arm plus the
haunt that uses them, and between them they cover most of the tabletop's fifty.

**Monsters that do anything but chase and hit.** No foe steals an item on 2+
damage, seals a door, or has a special rule of its own. `HauntDef.spawns` is
where a per-haunt override would go.

**Room kinds.** `RoomCatalog` has a `kind` field and almost nothing uses it. A
`deliver` goal wants "any room of kind `ritual`", and that is the axis the reveal
table wants too.

**A haunt card.** The reveal is a log line and a round counter. It should be the
biggest card `CardStage` ever shows, and the objective should live in a banner
rather than scrolling away.

**Twenty monsters nobody has written a haunt for.** `fantasy_rivals` is vendored
and imported and four of its characters are wired to a `FoeCatalog` entry. See §4
— adding another from that pack is a row and a scene wrapper. Adding one from
`boss_zombies` is a row, a wrapper, and an `exclude_filter` that has to be
re-measured, which is the whole of why the two are not interchangeable.

**Weapons.** Both packs ship an `SM_Wep_*` per character as a separate mesh, and
hanging one off a hand bone is an attachment system this game does not have. Every
monster is empty-handed.
