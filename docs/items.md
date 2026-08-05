# Items

What a seat can carry, how it gets it, and how a new kind of item is added
without touching anything that already works.

Read [networking.md](networking.md) first — satchels are changed by ordinary
server-validated actions and inherit every rule described there.
[board.md](board.md) §6 is the turn this all happens inside.

---

## 1. The model in one paragraph

Every seat has a **satchel** holding at most `Inventory.CAPACITY` items. Items
come from one shuffled **pool** shared by the table, and there is exactly one way
into it: **discovering** a room with the item symbol printed in its corner (see
[events.md](events.md)). There is no Search action — the reference has none, and
a verb that bought a draw for one action undercut the whole point of the symbol,
which is that finding something *costs you the rest of your turn*. An item is an
instance (`Item`) of a hand-made definition (`ItemDef`): it may be passive, a
one-shot, or a tool with a few charges, and it may be more than one of those at
once. What an item *does* is a tag resolved by `ItemEffects` — never a script on
the item.

An item is always in **exactly one place**: a satchel, or a room's floor.

```
   pool (server only)                        satchel (everyone)
   ┌───────────────┐  a room's item symbol   ┌───┬───┬───┐
   │ ▓ ▓ ▓ ▓ ▓ ▓ ▓ │ ──────────────────────> │ ▓ │ ▓ │   │ ──give──> another
   └───────────────┘   free, but it halts    └───┴───┴───┘             satchel
											   │       ^
										  drop │       │ take: 1 action
											   v       │
										the floor of the room you are in
										(stays there until somebody takes it)
```

Nothing ever goes back into the pool. A dropped item is not destroyed and not
returned — it lies where it was left, for whoever passes through next.

---

## 2. The types

| Type | Script | Role |
|---|---|---|
| `ItemDef` | `item_def.gd` | A hand-made item: charges, effect, modifiers. |
| `ItemCatalog` | `item_catalog.gd` | Every authored item, and the roll vocabulary. |
| `ItemDeck` | `item_deck.gd` | The pool a room's item symbol draws from. **Server only.** |
| `ItemEffects` | `item_effects.gd` | Everything an item can DO. **The extension point.** |
| `Item` | `item.gd` | One item, wherever it is: which def, how much is left. |
| `Inventory` | `inventory.gd` | Where every item is — satchels *and* floors — and the rules about what moves. |

Everything here is `RefCounted` — no nodes, no scenes, no rendering — for the
same reason the board layer is: the server, the AI and the headless harness all
reason about satchels with no renderer in the process.

`item_uid` is to an item what `room_id` is to a room: the stable identity every
intent names. It has to exist because the same def can be held twice — two seats
each carrying a rope — and "give away the rope" must mean exactly one of them.

---

## 3. The four verbs

| Verb | Cost | Rule |
|---|---|---|
| **Take** | 1 action | Something on this floor, and space for it |
| **Use** | free, spends a charge | The effect must actually do something |
| **Give** | free | Both pieces in the same room, receiver has space |
| **Drop** | free | Onto the floor of the room you are standing in |

The free ones are free because each *strictly reduces* something the seat is
holding — charges, or items — so no seat can take unboundedly many of them in one
turn. That bound is not a nicety: the server re-asks an AI after **every** action
it takes, so an unbounded free verb would be a turn that never ends.

**Take is the exception, and that is exactly why it costs an action.** Picking
something up *adds* to what a seat holds, so a free drop and a free take would be
a loop with nothing to stop it — one turn, forever. Charging for it bounds the
loop against the budget, and it earns its keep as a rule too: floor loot is a
step and a spend, which is what stops a table from simply passing one good item
round the room for nothing.

A turn ends the moment there is nothing left to *do*, and a carried item counts
as something to do even though using it is free. It has to: the budget hitting
zero is what ends a turn, so without that a `+1 action` item could never be spent
at nought actions — precisely when it is worth anything. Still bounded, because
a use always burns a charge and charges are finite.

**A full satchel finds nothing.** Walk into an item room with three things
already on you and the room has nothing for you — the card comes up empty and is
logged as such. The alternative, drawing anyway and demanding a discard, is a
forced prompt in the middle of somebody else's reading of the card.

### What is dropped stays dropped

A dropped item goes onto the floor of the room the piece is standing in, and
stays there. Nothing puts it back in the pool, so `pool_left()` only ever goes
down: a table that has found everything has to trade and scavenge rather than go
looking for more.

Which room it landed in never crosses the wire. Every peer holds the same roster,
so every peer works out the same destination from the fact alone — the same trick
the forced step through an opened door uses (see [board.md](board.md) §6).

A **used-up** item is different: it leaves the game entirely rather than falling
on the floor, because an empty chalk stick lying about would be a thing to pick
up that could never do anything.

### Trading is one-way, for now

Give hands an item to a seat sharing your room. Two gives make a trade. What is
missing is **consent**: a real swap needs the receiver to accept, which means an
out-of-turn prompt on a peer whose turn it is not. That is a feature of its own,
not a line of code, and the primitive underneath it is this one.

Dropping is the asynchronous version of the same thing, and needs no consent at
all: leave it on the floor and whoever wants it can spend an action on it.

---

## 4. Replication: facts, not snapshots

Satchels replicate exactly like the board and the roster, and for the same
reason: they are **never snapshotted**. Every peer builds the identical empty
inventory and replays one ordered stream of facts.

```
_clt_draw_card(slot_id, "item", def_id)       a room's corner had something in it
_clt_use_item(slot_id, item_uid)              a charge was spent
_clt_give_item(from_slot, to_slot, item_uid)  handed over
_clt_drop_item(slot_id, item_uid)             put down where the piece stands
_clt_take_item(slot_id, item_uid)             picked up off this floor
```

Four things are deliberately **not** on the wire:

- **`item_uid`** comes out of grant order, which every peer follows identically —
  exactly as `room_id` comes out of placement order.
- **The result of an effect.** `ItemEffects.apply()` runs inside the `_clt_*`
  handler on every peer, against state they all already share.
- **Which room an item was dropped in or taken from.** Every peer holds the same
  roster and knows which seat is on the clock, so every peer computes it.
- **How much is left in the pool.** The pool starts as the whole catalog and only
  grants take from it — so `Inventory.pool_left()` is arithmetic over facts
  already broadcast, and every peer knows the deck is dry without ever having
  seen it.

`Inventory.fingerprint()` sorts the floor rooms before hashing them. A
`Dictionary`'s iteration order is not part of its contract, and two peers must
hash the same floors in the same order or the fingerprint would report a
divergence that is not there.

Only the **item symbol** has an outcome the server has to decide, because it is
the only thing that touches `ItemDeck` — server-only for the same reason
`RoomDeck` is: the undrawn order should stay secret. Everything else on that list
is derived by every peer from the fact alone.

`Inventory.fingerprint()` is printed by every peer alongside the board's and the
roster's when a match ends. Three numbers, and any one of them differing means
replay has diverged.

---

## 5. Adding an item

Add a row to `ItemCatalog.ITEMS` and run `--items`. That is the whole procedure.

```gdscript
{
	"id": &"chalk", "name": "Stick of Chalk",
	"blurb": "Mark the walls and the walls will mark you back.",
	"uses": 3, "effect": ItemEffects.RECALL,
},
{
	"id": &"rope", "name": "Coil of Rope",
	"uses": ItemDef.UNLIMITED, "modifiers": {&"climb": 2},
},
```

- `uses` is a count, or `ItemDef.UNLIMITED` for something passive that is never
  consumed.
- `effect` is a tag from `ItemEffects`. Omit it and the item is carried for its
  modifiers alone.
- `args` parameterises the effect, and its shape is that effect's business —
  `HEAL` takes a `trait` and a number of `steps`.
- `modifiers` are keyed by a roll from `ItemCatalog.ROLLS`, and are worth that
  many extra **dice** on it.

`--items` refuses several mistakes that would otherwise reach a match as an item
that quietly does nothing: an unknown effect, an unknown roll, a bonus of zero,
an item with neither an effect nor a modifier, and charges on an item with no
effect to spend them on.

### Modifiers are extra dice, on a task

`ItemCatalog.ROLLS` names the **task**, never the trait. A roll is a trait and a
task — you roll Wits for a `lore` check and Might for a `combat` one — and an item
bonuses the task. That separation is what lets Bent Lockpicks help with a lock and
with nothing else, and `--dice` asserts no roll tag is ever also a trait name.

A modifier is worth that many extra **dice**, not that many extra points. With the
die averaging exactly 1 the two read almost the same at the table, but extra dice
keep every roll's scale tied to the number of dice in front of it, so a tier
written as "5+" survives another item being added to the pool.

`Inventory.roll_bonus()` is the one question to ask, and every item authored
before there was a die to roll answers it correctly without being touched — which
was the entire point of fixing and validating the vocabulary while it was still
inert. See [dice.md](dice.md) §4.

---

## 6. Adding an effect

`ItemEffects` is the extension point, and the steps are mechanical:

```
1. const MY_EFFECT := &"my_effect"          the tag
2. add it to EFFECTS                        so authoring can validate it
3. one arm in can_apply(), one in apply()    what it needs, and what it does
4. one arm in describe()                    what the player is told
5. an authoring rule in authoring_errors()  if it has one
```

Three rules effects must keep, all of them consequences of where they run:

- **No randomness, ever.** An effect runs inside a `_clt_*` handler on every peer.
  One that rolled its own die would diverge on the first use. If an effect needs
  a die, the *server* rolls it and the result travels as an argument.
- **Sim objects only** — board, roster, inventory. No nodes, no network, no
  scene tree. That is what makes an effect testable headlessly and safe to replay.
- **`can_apply()` must be honest.** The server checks it before broadcasting and
  the HUD greys the Use button with it, so an effect that reports it can fire and
  then does nothing burns a charge for free.

The `context` dictionary is one bag rather than a fixed argument list on purpose:
an effect that needs something new adds a key instead of changing every call site
in the project.

### The economy invariant

An item may **never grant more actions than the halt that delivered it took.**

An item arrives out of a room's symbol, and drawing anything stops the piece
where it stands for the rest of the turn (see [events.md](events.md)). So the
thing an extra action is measured against is that halt: one action hands back a
fraction of a turn that was stopped, which is a consolation. Two would hand back
more than the room took, and then walking into item rooms would be the *fastest*
way to have a long turn — the exact opposite of what the brake is for.

`ItemEffects.authoring_errors()` enforces it for `EXTRA_ACTION`: single use, one
action, no exceptions. Single use for its own reason as well — a repeatable
action-granter is a turn that never ends, and the AI is re-asked after every free
verb. Any future effect that touches the budget needs the same treatment.

---

## 7. The UI

The satchel is three fixed slots, filled or empty, that never move — a row of
buttons that rearranged itself as items came and went would be unclickable.
Clicking an item opens a row of what can be done with it; Use and Drop resolve on
the spot, and **Give is a board pick like any other**: click the piece you are
handing it to (`BoardView.PICK_PAWNS`).

A **floor row** appears whenever there is something lying in the room the piece
is standing in, and clicking one picks it up — no confirmation step, because the
item is right there and the button already names it. Unlike a satchel a floor has
no capacity (six seats could empty theirs into one room), so the row shows the
oldest four and counts the rest: `+3 more`. They are still static buttons for the
same reason the satchel's are.

Rooms holding something show a small crate in the corner, away from the middle
where the pieces stand. Shaded and pale, deliberately unlike the cyan of a click
target: a pile on the floor is scenery until you are standing on it.

Options are greyed out rather than hidden. An item that cannot be used *right
now* is still worth knowing you are carrying, and a button that appears and
disappears is harder to learn than one that is visibly unavailable.

---

## 8. Testing

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"

# Catalog, pool, satchels and every effect. No sockets, no scenes.
"$GODOT" --headless --path . -- --items
```

`--items` validates every authored item, then asserts:

- **the pool** — holds each item exactly once, and deals identically from the
  same seed and differently from a different one
- **capacity** — a full satchel refuses a grant and is left completely unchanged
  by the refusal
- **identity** — uids are unique and resolve to exactly one holder
- **hand-overs** — move the item and nothing else, are refused into a full
  satchel without destroying it, and are refused to yourself
- **floors** — a drop lands in the room it was dropped in and nowhere else, does
  not touch the pool, can only be picked up *from that room*, is refused into a
  full satchel without being lost, and leaves no empty floor behind once taken
- **spent items** — leave the game rather than ending up on a floor
- **every effect** — fires, is refused when it would do nothing, spends exactly
  one charge, and leaves a one-shot gone and a tool one charge lighter
- **passives** — never claim to be usable, and their modifiers add up

The networked run (`docs/networking.md` §14) is what proves the four item facts
replicate: every peer prints `ITEMS` alongside `BOARD` and `PAWNS` when a match
ends, and all three must match.

---

## 9. Deliberately not here yet

Rerolls — the original is full of items that reroll one die, or all the blank
ones, at a price, and the faces are already a broadcast fact precisely so one can
be written. Two-way trade with consent. Items that start on a floor rather than
being dropped on one — a room's item symbol hands its find straight to whoever
walked in, and a room that was *already* holding something before anybody arrived
is a different feature. Any effect that touches the board or the deck: the three
that exist
(`EXTRA_ACTION`, `RECALL`, `HEAL`) are the three this game currently has anything
to act on, and each is one match arm.

The AI never drops anything, so floors only fill from human play. It will happily
pick up what it walks over — greedily, and before exploring, since a known item
in hand beats another door.
