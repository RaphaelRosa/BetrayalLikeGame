# Dice and Traits

What a character *is*, what a roll *is*, and why the server is the only thing in
this project allowed to touch a die.

Read [networking.md](networking.md) first — a roll is an ordinary broadcast fact
and inherits every rule described there. [board.md](board.md) §6 is the turn it
happens inside, [items.md](items.md) and [events.md](events.md) are where the
bonuses come from, and [events.md](events.md) is what most rolls are now *for*.

---

## 1. The model in one paragraph

A character is **four traits** — Might, Speed, Wits, Nerve — and each one is a
**track** a clip slides along rather than a number. A **roll** is a trait and a
task: you roll the trait, the satchel adds dice for the task, and the dice are
`0 0 1 1 2 2`, so a roll of N dice averages exactly N. Damage moves a clip down
its track, healing moves it up, index 0 is the skull. Only the **server** rolls;
the faces are broadcast and every peer reads the same dice.

```
   Might  💀  2  3  4  5  5  6  7        Wits 4, +1 from a lantern
                    ▲                    ┌───┬───┬───┬───┬───┐
                    the clip             │ 2 │ 0 │ 1 │ 2 │ 1 │ = 6
                                         └───┴───┴───┴───┴───┘
   one point of damage moves it left     a lore check, on 5 dice
```

---

## 2. The die

`Dice.FACES` is `0 0 1 1 2 2`. It is a d3 in disguise and it averages **exactly
1**, which is the entire reason the tabletop uses it and the entire reason to
copy it:

- **A trait's number is the number it tends to roll.** Might 4 averages 4. A
  player reads their own character sheet without doing arithmetic.
- **A tier means the same thing at every scale.** "5+" is a stretch on four dice
  and comfortable on seven, and an author writing it never has to say which.
- **A third of all dice are blank**, so "reroll your blanks" is a real lever for
  an item to pull without needing a rule of its own.

`Dice.MAX_DICE` is 8. The tabletop's limit is that eight dice came in the box;
it is kept because a ceiling has to exist somewhere, and without one a roll's
maximum would be whatever the item pool happened to allow.

**Dice never travel as a total.** `_clt_roll` ships the individual faces, because
a total cannot be rerolled and rerolling is an entire category of item in the
original. `Dice.blanks()` is already there and already unused, waiting for the
first one.

---

## 3. A trait is a track

Every trait is an array of values with a clip on it (`Traits`, `Catalog`):

```gdscript
&"might": [0, 2, 3, 4, 5, 5, 6, 7],   # the track
"start":  {&"might": 4}                # where the clip begins → 5
```

- **Index 0 is death and holds 0.** A character rolling no dice cannot act, so
  the skull is not a special case bolted on next to the number — it *is* the
  number. `Traits.track_errors()` enforces it.
- **A track may be uneven.** `2 3 3 4 5` means the same point of damage costs more
  at the bottom than in the middle. That is the whole reason it is a track
  instead of an integer, and it is what lets a character be *fragile* in a trait
  without being *bad* at it.
- **Values never fall as the index rises**, or healing would be a punishment.
- **A clip never starts at the top**, or every heal that character ever finds is
  a dud.

A pawn stores the **index**, never the value. The track is content and identical
on every peer; the index is the only thing that changes, so it is the only thing
a fact has to carry — exactly the reason `room_id` and `item_uid` are never sent.

### The four

| Trait | What it is | Also |
|---|---|---|
| **Might** | force | |
| **Speed** | haste | **the turn budget** |
| **Wits** | learning | |
| **Nerve** | composure | |

`Traits.PHYSICAL` is Might and Speed, `Traits.MENTAL` is Wits and Nerve. Nothing
splits damage between them yet — the vocabulary is fixed now so that the first
thing that does needs no new concepts.

**The four starting values add up to the same total for every character.** A
character is a *shape*, not a tier: the Warden is worth exactly as much as the
Vagrant, and they are simply wrong for different rooms.

### Speed is the budget

`Pawn.action_budget()` is the pawn's **live** Speed, and `PawnRoster.begin_turn`
reads it. So a piece that has taken a beating gets less done — which is the one
consequence of damage a player can feel today, with no combat in the game yet.

That double duty comes straight from the tabletop and it is the reason Speed is a
trait rather than a constant on the character. It is also why `Catalog.speed_of()`
now means only *"the Speed this character starts with"* and nothing reads it
during a turn.

### Death, and the switch that turns it on

`MatchController.is_lethal()` returns **false**, always, today. While it does,
`Traits.clamp_index()` stops damage one step above the skull and nobody can die.

That is the tabletop's rule and it exists for a good reason: a player knocked out
during exploration has no game left to play. It is written as a *question* rather
than a constant because the dungeon will eventually have something in it worth
dying of, and this is the single line that flips when it does. Everything
downstream already respects it — a dead pawn gets no budget, offers no moves and
cannot act — so turning it on adds no cases anywhere in the turn loop.

---

## 4. A roll is a trait and a task

```gdscript
MatchController.server_roll(slot_id, Traits.WITS, &"lore")
```

- The **trait** is what the character brings. No item touches it.
- The **task** is a tag from `ItemCatalog.ROLLS` — `combat`, `lock`, `climb`,
  `luck`… — and it is what the satchel gets to modify.

Keeping the two vocabularies apart is what lets Bent Lockpicks help with a lock
and with *nothing else*. `--dice` asserts no roll tag is ever also a trait name,
because a tag that was both would make `+2 might` mean two different things
depending on who read it.

**A modifier is worth an extra die, not an extra point.** With the die averaging
exactly 1 the two read almost identically at the table, but extra dice keep every
roll's scale tied to the number of dice in front of it — so a tier written as
"5+" survives an item being added to the pool.

`MatchController.dice_for_roll()` is the sum of **three** things — the trait, the
satchel, and the seat's curses, which give and take on exactly the same terms —
and **any peer can ask it**: the trait index, every item held and every curse
taken are all public facts. That matters, because the HUD has to be able to tell
a player what they are about to throw and it must agree with what the server
actually throws. It is also why `_clt_roll` builds its `TraitRoll` from the same
three: a bonus counted into the dice and left out of the label is a roll that
does not add up on screen.

---

## 5. Replication: the server rolls, the faces are the fact

```
_clt_roll(slot_id, trait_id, situation, faces)   dice hit the table
_clt_shift_trait(slot_id, trait_id, delta)       somebody was hurt, or patched up
_clt_curse_roll(faces)                           the dungeon was counted
```

`MatchController._roll_rng` is **server-only**, seeded from `Session.match_seed`,
and is its own stream — deliberately separate from the room deck, the item pool
and the seat order, so that *adding a roll somewhere new cannot change any of
them.*

**Who asks for a roll is a separate question from who makes one.** An event's
dice are thrown by the seat it happened to, by pressing a button under the card —
an AI presses its own after a think delay. The server still rolls; it simply does
not roll until it is asked. Between the faces going out and the rung being
broadcast there is a deliberate `MatchController.ROLL_BEAT`, so the dice land, sit
there long enough to be added up, and only then mean something. See
[ui.md](ui.md) §6 for the three states a card passes through and what tells them
apart.

Three things are deliberately **not** on the wire:

- **The number of dice.** Every peer computes it from the trait index and the
  satchel, both of which it already has.
- **The total.** It is the sum of the faces, and there is exactly one place a
  bonus is added, so there is no second number to forget.
- **The resulting trait value.** `delta` crosses; the track is content and
  identical everywhere. Sending the value would be a second copy of the truth,
  free to disagree with the first.

**No effect may ever roll.** `ItemEffects` runs inside a `_clt_*` handler on every
peer, so an arm that rolled its own die would diverge on the first use. If
something needs a die, the server rolls it and the result arrives as an argument.
This is not new — it is the rule that was written down before any die existed.

`PawnRoster.fingerprint()` hashes the trait **indices**, in `Traits.ALL` order
rather than the dictionary's, for the same reason `Inventory.fingerprint()` sorts
its floors: a `Dictionary`'s iteration order is not part of its contract and two
peers must hash the same traits in the same order.

---

## 6. Adding a roll

```gdscript
var total := server_roll(slot_id, Traits.NERVE, &"luck")
if total >= 5:
    server_shift_trait(slot_id, Traits.NERVE, 1)
```

That is the whole procedure. `server_roll` broadcasts and returns; act on the
number on the server, and broadcast whatever it *meant* as its own fact.

Rolling and its consequence are two facts on purpose. They can be read separately
in the log, and neither has to be trusted to imply the other — which is what will
let a reroll item sit between them later without anything being rewritten.

### The one that is not a trait roll

`server_curse_roll()` throws `CurseTrack.ROLL_DICE` dice against the number of
curses the table has drawn. It carries **no seat, no trait and no situation**,
because nobody's character is being tested — the dungeon is being counted — and
nothing anybody is carrying can help. That is why it is its own fact rather than
a `TraitRoll`, and why it never touches `last_roll`. See
[events.md](events.md) §5.

### The callers

`_server_end_turn` rolls Nerve for `luck`, and that is the turn's score. Event
cards roll whatever they name, for whatever they name it for, and act on the rung
the total reached — [events.md](events.md) §4 is the shape.

**Scoring is still the placeholder it always was** — a turn is worth what the seat
rolls at the end of it — **except a turn that drew a card, which throws no score
dice at all and is worth the card**. The discovery ritual ends card → curse roll
→ transition, and a trait roll thrown after the curse roll read as the card's
dice landing out of order. `_card_turn` mirrors the decision on every peer
(cleared by `_clt_begin_turn`, set by `_clt_draw_card`), and `--flow` asserts
nothing rolls once a turn's card is done. The machinery still gets exercised on
every cardless turn, and the event deck is a second, much more varied caller of
the same two doors.

The points do not cross the wire. They are `last_roll.total()`, and the roll was
already broadcast.

---

## 7. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# The die, the tracks, the budget and the bonuses. No sockets, no scenes.
"$GODOT" --headless --path . -- --dice
```

`--dice` validates every authored character, then asserts:

- **the die** — every face is one of the six, 20 000 rolls of four dice average
  4.0 within a tenth, a third of all dice come up blank, a dead trait rolls
  nothing, nothing rolls past the ceiling, the same seed rolls the same dice and
  a different seed does not
- **the tracks** — one point of damage is one step and the value follows the
  track; damage clamps one step above the skull while the match is not lethal and
  reaches it when it is; a dead piece cannot act; healing caps at the top of the
  track; a shift that cannot move reports that it moved nothing; an unknown trait
  is refused
- **the fingerprint** — two identical rosters agree, and a single point of damage
  makes them disagree
- **the budget** — a fresh turn is the piece's Speed, losing Speed costs it an
  action a turn, and the roster reports the same number the piece does
- **the bonuses** — an empty satchel adds nothing, Bent Lockpicks are worth two
  dice on a lock and none on combat, bonuses stack across a satchel, and every
  authored modifier names a real task that is *not* also a trait

`--items` covers `HEAL` alongside the other effects: that it moves the clip
exactly as far as it promises, and that it is refused on a trait already at the
top of its track rather than burning a charge on nothing.

The networked run (`docs/networking.md` §14) is what proves the two new facts
replicate — every peer prints `PAWNS` when a match ends and the trait indices are
in that hash.

---

## 8. Deliberately not here yet

**Rerolls.** `Dice.blanks()` exists and nothing calls it. The original is full of
items that reroll one die, or all the blank ones, at a price — and the faces are
already a broadcast fact precisely so that one of them can be written without any
of this changing.

**Splitting damage.** `Traits.PHYSICAL` and `Traits.MENTAL` are defined and
nothing groups by them. The tabletop lets the victim choose how to split a hit
between the two traits of its kind, which is a *prompt on a peer whose turn it is
not* — a feature of its own, not a line of code.

**Combat.** Events, room symbols and the curse counter have all landed on this
layer without it changing — see [events.md](events.md) — and `server_roll` and
`server_shift_trait` are still the only two doors in. Combat needs a *contested*
roll, which is below.

**Contested rolls.** Every roll here is one seat against a number. Two seats
rolling against each other needs no new machinery — two `server_roll` calls and a
comparison — but nothing does it yet, so nothing is written for it.
