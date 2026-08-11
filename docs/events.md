# Rooms That Do Something

What is printed in the corner of a room tile, what happens the first time
somebody walks into it, and the clock that every curse winds one notch tighter.

Read [networking.md](networking.md) first — a card is drawn by an ordinary
server-validated action and inherits every rule described there.
[board.md](board.md) §5–6 is the exploration this happens inside, and
[dice.md](dice.md) is the die everything here rolls.

This is [Betrayal at House on the Hill](https://en.wikipedia.org/wiki/Betrayal_at_House_on_the_Hill)'s
discovery loop. The tabletop's **omen** is called a **curse** here and behaves
the same; its **haunt roll** is the **curse roll**. The haunt itself, and the
betrayal on the other side of it, are deliberately not here yet — see §8.

---

## 1. The model in one paragraph

Every room carries a **symbol** — event, curse, item, boon, or nothing at all.
The
first person to walk into that room **discovers** it, and the room deals
`MatchController.CARDS_OFFERED` cards **face down**. The seat turns one over: an
**event** happens to them, an **item** is theirs, a **curse** sticks to them for
good. The two not taken go back under the deck. Drawing anything **stops that
piece where it stands** for the rest of the turn. Curses also raise the **dread**:
at the end of any turn one came up in, the server throws six dice against the
number of curses on the table, and if it comes up short the dungeon has noticed.

The pick is blind and it is meant to be. It cannot be an informed choice — that is
what face down *means* — but it is a choice, and picking the middle one and
watching it be the worst of three is a story where being dealt the worst of one is
only an outcome.

```
   open a door ──> a room appears ──> you step through ──> you DISCOVER it
                                                                │
                          ┌─────────────────┬───────────────────┴──┬──────────┐
                          §  event          ¤  item                †  curse   (nothing)
                          roll, read the    take it, free          keep it,   walk on
                          rung it lands on                         it marks
                          │                 │                      you        │
                          └────────── your turn stops here ────────┘          │
                                                                   │          │
                                                        end of turn: 6 dice   │
                                                        vs curses drawn ──────┘
```

A room is discovered **once**, ever. Walking back into it later does nothing,
which is what makes exploring the risk and moving the safe thing to do.

---

## 2. The types

| Type | Script | Role |
|---|---|---|
| `RoomSymbol` | `room_symbol.gd` | The vocabulary: `EVENT`, `CURSE`, `ITEM`, `BOON`, `NONE`. |
| `EventDef` | `event_def.gd` | One event card: a roll and a ladder of outcomes. |
| `EventCatalog` | `event_catalog.gd` | Every authored event. |
| `CurseDef` | `curse_def.gd` | One curse: a bite now, a standing modifier after. |
| `CurseCatalog` | `curse_catalog.gd` | Every authored curse. Thirteen, and that matters. |
| `CardDeck` | `card_deck.gd` | A shuffled stack of ids. **Server only.** |
| `CurseTrack` | `curse_track.gd` | Who carries what, how many are out, and the clock. |

Everything here is `RefCounted` — no nodes, no scenes, no rendering — for the
same reason the board and item layers are: the server, the AI and the headless
harness all reason about a card with no renderer in the process.

The symbol itself lives on `RoomDef` and is therefore **content**: identical on
every peer, never sent, fixed for the whole life of a match. Only *which card
came off the deck* has to be broadcast.

---

## 3. Drawing a card stops you

> Whenever a game effect makes you draw a card, you stop moving for the rest of
> your turn.

That is the tabletop's rule verbatim, and it is the single most load-bearing
line in this whole document. Here a turn is not a movement allowance but a budget
of **actions**, and everything costs one — so "stop moving" is simply
`PawnRoster.halt()`: the rest of the budget is gone.

Without it the loop has no brake. A Vagrant with five actions opens five doors in
a turn, the deck is stripped inside three rounds, and nothing that happens in any
of those rooms has time to matter. With it, exploring is **one door and then you
live with what is behind it**, which is the pace the whole game is written at.

It is a stop, not the end of the turn. The free satchel verbs (use, give, drop)
survive it — that is what lets a seat spend a `+1 action` item on the far side of
a nasty room — and the turn ends itself a moment later when
`MatchController.has_action_left()` finally comes back false. See
[items.md](items.md) §3 for why those three are free and Take is not.

**A room that turns up empty-handed does not stop you.** A full satchel in an
item room, an exhausted pool, a curse deck that has run out: nothing was drawn,
so nothing halts. The brake is on the *card*, not on the symbol.

### 3a. The boon: a discovery with no deck behind it

`BOON` is the 3rd edition's trait-gain tiles (its Gymnasium, its Library, its
Chapel): the first piece in **gains one step of the trait named on the
`RoomDef`**, and walks on. No card, no halt, no choice — a small guaranteed kindness
in a deck otherwise made of gambles.

It is the one symbol the server does not resolve. Everything about it is content
plus the placement fact every peer already has — who discovered is derived the
same way stepping-through is, the trait is on the def, the step is always one —
so it is applied inside `_clt_place_room` on every peer and **not one byte of it
crosses the wire**. `RoomSymbol.draws_card()` is the line between the two worlds:
the deck symbols go through `_server_offer_cards`, the boon never reaches it.

A boon on a trait already at its top is legal and does nothing but say so in the
log — same shape as an item room in front of a full satchel. The gain lands on
the **live track** (`Pawn.shift_trait`), so a wounded piece reads it as healing
and an unhurt one as growth, which is exactly the tabletop's "gain 1 Might".

---

## 4. Events: a roll and a ladder

An event card is a trait, a task, and a ladder of outcomes:

```gdscript
{
    "id": &"cold_draught", "name": "A Cold Draught",
    "blurb": "Something on the other side of the wall exhales.",
    "trait": Traits.NERVE, "situation": &"luck",
    "outcomes": [
        {"at": 0, "text": "It gets into your bones and stays there.",
            "shift": {Traits.NERVE: -1}},
        {"at": 3, "text": "You stand very still until it passes."},
        {"at": 6, "text": "You find the crack it comes through, and what is written beside it.",
            "shift": {Traits.WITS: 1}},
    ],
}
```

Roll the trait for the task, then read off the **highest rung the total reached**.
`trait` is what the character brings; `situation` is what it is doing, and is the
half a satchel and a curse get to modify — see [dice.md](dice.md) §4.

The rungs are written against the die. A roll of N dice averages N, so a seat
with a trait of 4 and an empty satchel lands on a rung at 3 about as often as
not, a rung at 6 is a good roll, and one at 8 is a very good one. That
scale-independence is the entire reason for the `0 0 1 1 2 2` die.

- `shift` moves trait clips; negative hurts, positive mends. It is applied in
  `Traits.ALL` order, never the dictionary's.
- `item: true` turns something up out of the item pool, on the same fact a room's
  own item symbol uses.
- An event with **no** `trait` does not roll and has exactly one outcome. Those
  are the cards that are not a test of anything.

**The bottom rung is always `at: 0`.** A roll of nothing has to land somewhere,
and it is precisely the roll the card exists to punish. `--events` walks every
total from 0 to the eight-die maximum through every ladder and checks that each
one lands on exactly one rung, that the rung never goes *down* as the total goes
up, and that the top rung is reachable at all.

### Events come back; curses do not

A resolved event goes to the **bottom** of its deck, so the deck never runs dry
and a long match will see the same shock twice. That is right: rooms are geometry
and may exist once, but a draught under a door is a draught under a door.

The curse deck is the opposite and deliberately so — see §5.

### Adding an event

Add a row to `EventCatalog.EVENTS` and run `--events`. That is the whole
procedure. It refuses an unknown trait, an unknown situation, a roll for nothing
in particular, a ladder that does not start at 0, rungs that do not climb, a rung
nobody can ever reach, an outcome with no text, a shift of zero, and a best
outcome that pays nothing.

---

## 5. Curses: a bargain and a clock

A curse is the tabletop's omen. It is **kept**, face up, for the rest of the
match, and there is no way to be rid of one:

```gdscript
{
    "id": &"cracked_bell", "name": "The Cracked Bell",
    "blurb": "It rings once when you lift it, and once more when you set it down.",
    "bite": {"trait": Traits.WITS, "steps": 1},
    "modifiers": {&"lore": 2, &"luck": -1},
},
```

- The **bite** costs the seat that took it something, once, immediately.
- The **modifiers** change what that seat is worth from then on, in exactly the
  units an item's do: extra **dice** on a named task, summed alongside the
  satchel's by `MatchController.dice_for_roll()`.
- And it moves the **clock** for everybody.

**Modifiers may be negative**, and some of them only take. That is the whole
difference between a curse and a trinket, and it is why curses can exist as a
real decision before the haunt does: without a bite and without a cost, an omen
that only grants a bonus is pure upside and drawing one would never be anything
to fear.

**A curse is not an item.** It cannot be dropped, handed over or used up, it does
not take a satchel slot, and `CurseTrack.take()` has no counterpart. That is why
it lives beside `Inventory` rather than inside it.

### The curse roll

At the end of **any turn a curse came up in** — once, however many came up:

```
throw CurseTrack.ROLL_DICE (6) dice
total < the number of curses the whole table has drawn  ->  it breaks
```

Nothing a player carries helps. It is not a trait roll: nobody's character is
being tested, the dungeon is being counted, so it carries no seat, no trait and
no situation, and it is its own broadcast fact rather than a `TraitRoll`.

Equalling the count is a **hold**, not a break, which is why the first curse is
never dangerous and the eighth usually is. Six dice average 6.

**Thirteen curses is not a round number, it is the design.** Six dice can never
total more than twelve, so the thirteenth curse drawn is a certainty rather than
a gamble — the clock is guaranteed to run out. `CurseCatalog.validation_errors()`
holds those two numbers together, so shrinking the deck or the roll is a line of
`--events` output rather than a match that quietly never breaks.

With eight curse rooms in a 27-room deck the board runs out before the deck does,
so today the break is likely rather than certain. Adding curse rooms is what
closes that gap; adding curses is what widens it.

---

## 6. Replication: facts, not snapshots

The curse track replicates exactly like the board, the roster and the satchels,
and for the same reason: it is **never snapshotted**. Every peer builds the
identical empty track and replays one ordered stream:

```
_clt_draw_card(slot_id, symbol, card_id)          a room's symbol turned over
_clt_event_outcome(slot_id, event_id, index)      which rung the roll landed on
_clt_curse_roll(faces)                            the dungeon was counted
```

**One fact for all three symbols**, because all three do the same thing to the
turn: whoever drew stops where they stand. What the card *is* differs, and every
bit of that difference is content already on every peer.

Five things are deliberately **not** on the wire:

- **The symbol.** It is on the `RoomDef`, and the placement fact already said
  which room appeared.
- **Which room was discovered.** Derived inside `_clt_place_room` from the
  placement, exactly like the forced step through the door.
- **A curse's bite.** The curse id already says what taking it costs.
- **An event outcome's trait shifts.** Same reason, and they run inside the
  `_clt_*` handler on every peer — precisely like an `ItemEffects` arm inside
  `_clt_use_item`, and safe for precisely the same reason: deterministic, and
  forbidden a die of its own.
- **Whether the curse roll broke.** Every peer compares the same faces against
  the same count, so only the dice cross.

The **outcome index** does cross, even though a peer holding the dice could work
it out. That is the same call `server_shift_trait()` makes when it sends a delta
rather than a value: a roll and what the roll *meant* are two facts, and the
second is the server's verdict rather than an inference every peer is trusted to
repeat identically.

Both decks stay **server-only**, like `RoomDeck` and `ItemDeck`, and are salted
into their own shuffle streams so that events and curses do not come off the top
in lockstep on the same seed.

`CurseTrack.fingerprint()` is printed by every peer alongside the board's, the
roster's and the satchels' when a match ends. Four numbers, and any one of them
differing means replay has diverged.

---

## 7. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Symbols, event ladders, curses, the clock and the brake. No sockets, no scenes.
"$GODOT" --headless --path . -- --events
```

`--events` validates every authored room symbol, event card and curse, then
asserts:

- **the spread** — every symbol is carried by at least one draftable room, and
  some rooms are left quiet. A symbol nothing carries is a whole deck that never
  gets drawn from, and it looks exactly like a deck that was merely unlucky
- **the decks** — each holds its cards exactly once, deals identically from the
  same seed and differently from another, refuses to deal when empty, does not
  shuffle in lockstep with the other stream, and an event deck recycled through
  `bottom()` never runs dry or changes size
- **the ladders** — every total from 0 to the eight-die maximum lands on exactly
  one rung, the rung never falls as the total rises, the bottom rung catches a
  roll of nothing, the top rung is reachable, and a card that does not roll has
  exactly one outcome
- **the clock** — a curse marks one seat and not the others, raises the count and
  owes a roll; equalling the count holds and undercutting it breaks; a broken
  track breaks only once and owes nothing afterwards; modifiers stack, at least
  one authored curse costs something standing, and one seat's curses never help
  another's; every authored bite is damage a real piece can take; the deck is
  deeper than the roll's maximum; and the fingerprint notices a curse
- **the sum** — a satchel and a curse on the same task add up to one number, and
  a roll describes itself with the same dice it threw
- **the brake** — a draw zeroes the budget, a halted piece is offered no move and
  no door and claims it cannot act, the halt does not carry into the next turn,
  and a free verb still works after it

`--ui` covers the brake end to end, through a real click on a real door: it
asserts that a quiet room costs exactly one action and that a room which turned a
card over left the piece with none. It reads the room's **authored symbol** to
decide which rule applies, because a symbol room whose deck had nothing to give
draws no card and so legally does not halt.

The networked run (`docs/networking.md` §14) is what proves the three new facts
replicate: every peer prints `CURSES` alongside `BOARD`, `PAWNS` and `ITEMS` when
a match ends, and all four must match.

---

## 8. Deliberately not here yet

**The betrayal.** The haunt itself is here now — see [haunt.md](haunt.md). The
break names a night, monsters go on the board, and the match acquires an ending.
What is still missing is the traitor: every seat is on `HauntSide.HEROES` and
`HauntState.side_of()` is asked rather than assumed, so the day a reveal names
one, that array is the only thing that changes. The real obstacle is hidden
information, which this architecture has none of.

Note that §3's brake is now the *only* thing pacing the first half of a match:
there is no round cap, so the exploration ends when this track breaks and nowhere
else. How long that takes is how many rooms carry a curse symbol.

**Events that ask a question.** Every card here resolves itself: roll, read the
rung, done. The tabletop has plenty that offer a choice, and a choice is a prompt
on the clock, which is a feature of its own rather than a row in a table.

**Events that touch anything but traits and the item pool.** No card moves a
piece, seals a door, or reaches another seat. `EventDef`'s outcome shape is where
that would go, and it is deliberately the narrowest thing that covers the cards
written so far.

**Curses that do anything but modify a roll.** The tabletop's omens include
companions that move, weapons that attack, and objects that must be carried by
somebody. All of those need something in the dungeon to use them on.

**Room symbols you can see on the board.** A symbol is consumed the instant the
room is placed, so there is nothing left to draw on the tile — the mark appears
on the draft row while the room is still a ghost, and nowhere else. When rooms
can be entered without discovering them, that changes.
