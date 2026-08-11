# The Interface

What the game looks like, what draws it, and the two mistakes that are checked
for automatically because a screenshot never catches either of them.

Read [board.md](board.md) §7 for the picking model the HUD sits on top of —
every click on the board goes through it, and half the rules below exist to keep
that path clear. [events.md](events.md) is what a card is; this is how one is
put in front of the table.

---

## 1. The model in one paragraph

One [`UiSkin`](../scripts/ui/ui_skin.gd) knows every vendored sprite, the whole
palette and the 9-slice margins, and builds one `Theme` that every screen wears.
[`UiMotion`](../scripts/ui/ui_motion.gd) owns the four shaders and every tween.
Everything else — the HUD, the cards, the character sheet, the lobby gallery — is
a view built on those two and holds no state the simulation can see. Three
screens (menu, lobby, match) and five widgets ([`CardView`](../scripts/ui/card_view.gd),
[`DiceView`](../scripts/ui/dice_view.gd),
[`CharacterSheet`](../scripts/ui/character_sheet.gd),
[`TraitTrack`](../scripts/ui/trait_track.gd),
[`CharacterPortrait`](../scripts/ui/character_portrait.gd)) and that is the whole
of it.

```
  assets/ui/dark_fantasy/         27 sprites, roles not pack names
            │
            ▼
  UiSkin  ──── palette, SLICE margins, Theme ────┐
            │                                    │
  UiMotion ─── 4 shaders, every tween ───────────┤
                                                 ▼
     FramedPanel  CardView  DiceView  CharacterSheet  TraitTrack  CharacterPortrait
          └──────────┴─────────┴──────────┴──────────────┴──────────┘
                                      │
                       main_menu.tscn   lobby.tscn   game.tscn
```

---

## 2. Who is on screen

[`HudStage`](../scripts/ui/hud_stage.gd) owns visibility for the whole match
screen, and no overlay sets its own. Each one answers a question —
`wants_screen()` — and the stage settles who actually gets the middle of the
window.

Before it existed, every overlay showed itself the moment it had something to
say, and nothing knew what else was already up. That is fine until two of them
want the same part of the screen, and they all do, because the middle of the
screen is where anything worth looking at goes. A turn banner would wipe across a
card somebody was still reading with the last turn's dice settling underneath it.

**Layers that can never coexist share a *stack*, and a stack shows exactly one
thing.** That is the safety here and it is structural rather than declared:

```
  chrome_stack   chrome
  left           dice
  right          card
  centre         banner  pick  curse  herald  sheet  menu  result      low → high
```

The middle of the screen is one slot. A turn banner, a curse roll and the end of
the match cannot all be on it — not because a table says they must not, but
because there is one slot and the highest of them is in it. The first version of
this file was a list of who-covers-whom, which is a rule you can forget to write
down; forgetting produced exactly the bug it existed to prevent, twice.

**Within the centre stack the order is the argument.** The banner is lowest,
because it is the only one of these that is merely news. The **pick** is above it,
and that is a rule: a card is being *shown* to a seat and can wait, three backs are
being *asked* of it and the match has stopped until one is turned over. A seat that
opens a door in the first second of its own turn deals itself three cards while the
banner announcing that turn is still wiping — those went underneath it, with
nothing anywhere to say why nothing was happening. Nothing outranks `result`.

**Across stacks there is one knob**, `Takes`:

```
  NOTHING   coexists with everything outside its own stack
  TABLE     takes the side stacks — dice and card, which belong to a turn
  SCREEN    takes everything, chrome included
```

Covering is not the same as being drawn on top: the banner is drawn over the
header and does not take it away, because a header that blinked out five times a
round would be worse than the thing this was written to fix.

**What being covered MEANS is per layer**, and `game_hud.gd` is the one place that
knows both halves: it holds the stage and it holds the widgets. Dice belong to the
turn that has just finished and are withdrawn for good; a card is something you
have not finished reading and slides back on when the banner is done.

---

## 3. Two rules that are not style choices

**Only buttons take the mouse.** The HUD covers the whole window and the board
underneath has to stay clickable — a full-screen `Control` at the default `STOP`
swallows every board click. So every container, panel and label in the HUD is
`MOUSE_FILTER_IGNORE`, and anything that needs a *tooltip* but not a *click* is
`PASS`: `PASS` sees the pointer and still lets the event carry on down.

The trap is that `TextureRect` defaults to `STOP`. An icon dropped into a row and
left alone eats board clicks and hides its parent's tooltip behind its own empty
one. `--hud` catches the second; the first was found that way.

**The HUD re-renders on every signal that can change what a seat MAY DO.** The
list in `game_hud.gd` is not a list of interesting events — it is the answer to
"when could the turn menu have gone out of date". `cards_offered` and
`curse_roll_owed` were both missing from it, and both had the same symptom: three
backs went down in the middle of the screen, or the dungeon's dice did, and the
menu stayed live underneath offering End Turn. `--hud` now asserts the menu is
down while a pick is pending.

**A slot is not a button.** The satchel and the floor wear the `slot` frame, not
the button plate: on a table a satchel is a row of *places a card goes*, and three
empty plates read as three things to press that do nothing. The turn budget is a
row of round tokens rather than dots, for the same reason — it is counted at a
glance, and a spent one is the same token turned face down.

**One `Control` gets one `StyleBox`.** The vendored frames are ornament with a
hole in the middle, so a panel that is dark inside *and* edged outside needs two
or three boxes drawn over one rect. [`FramedPanel`](../scripts/ui/framed_panel.gd)
draws them; it does not add child nodes, because a `NinePatchRect` child of a
`PanelContainer` is not a background — the container lays every child into its
content rect and the panel grows every time it is measured.

---

## 4. The skin

`UiSkin` is the only script that names a file under `assets/ui/`. Everything else
asks for a **role** — a panel, the Might icon, the plate a button is — and gets
whatever sprite is currently behind it. That is what makes swapping art a one-line
change, and it is what lets `--hud` check the whole set in one pass.

**Frames come in two kinds and they are not interchangeable.**

| | | |
|---|---|---|
| **sliced** | `panel`, `panel_fill`, `slot`, `button`, `torn`, `parchment` | any size; margins in `UiSkin.SLICE` |
| **scaled** | `card_curse`, `banner`, `vignette` | one fixed shape, drawn whole |

A 9-slice keeps its corners at their authored size and stretches the thin bar
between them. It is the wrong tool for anything whose ornament sits in the
*middle* of an edge or in only *two* corners — the banner's wings would smear
into ribbons and the curse frame's two skulls would become four.

**A slice margin is also a minimum size.** A frame with 56 px corners cannot go
round anything shorter than 112 px, which is why `FramedPanel` has two weights:
`LIGHT` (a torn rim, min 48 px) for every HUD row, `HEAVY` (the full ornament,
min 112 px) for sheets and menus. Putting `HEAVY` on a 60 px header does not make
a heavier header, it makes a 112 px one.

**Tint is how one sprite becomes several.** The frames and every icon are
near-white masks (see [`assets/ui/README.md`](../assets/ui/README.md) rule 3), so
one card frame is a gold event card and a red curse card with no second copy of
it. The one place this needs care is the button plate: `modulate_color`
*multiplies*, so a tint is read straight off the palette for a near-white sprite
and has to brighten for a dark one.

**The palette is small on purpose** — four inks and four accents, each named for
what it *means*:

| | |
|---|---|
| `GILT` | yours, live, chosen |
| `BLOOD` | costs you something; curses |
| `VERDIGRIS` | pays you something; items, healing |
| `DREAD` | the dungeon's own colour |

---

## 5. Shaders and motion

Four shaders, all in `shaders/ui/`, all text files with no texture behind them.

| | |
|---|---|
| `card_reveal` | the veil a card comes out from under, wiped off by a hot edge |
| `ember` | motes drifting up behind a card's text, in the card's own colour |
| `sheen` | one glint raked across a plate — a hover, a turn beginning |
| `dread` | the dark closing in, and the one place the curse count is *felt* |

`dread` is the interesting one. It is used as the backdrop of the menu and lobby
and as the dimmer under every overlay, and its `dread` uniform is
`CurseTrack.drawn / CurseCatalog.size()`. At nought it is a still grey vignette;
by the last curse it has crept inwards, gone the dungeon's colour and started
breathing. Nothing about the rules reads it — it is the number the header counts,
said in a way that cannot be counted.

`UiMotion` holds every tween, and two decisions in it are load-bearing:

- **Every effect is one-shot and cleans up after itself.** The single exception is
  `breathe()`, which loops on purpose and marks exactly one thing: the seat on the
  clock.
- **`shake()` rotates, it does not move.** A container owns its children's
  positions and re-sorts them whenever the layout changes; a tween that captured
  `position` and wrote it back afterwards would snap a row back to where it used
  to be and land it on top of its neighbour. Rotation is a property no container
  ever touches.

---

## 6. Cards

A drawn card is put on [`CardStage`](../scripts/ui/card_stage.gd), which owns the
dimmer and exactly one [`CardView`](../scripts/ui/card_view.gd) at a time.

**The card does not take the board hostage.** Dimmer and card are both `IGNORE`,
and the card is anchored to the **right** rather than the middle — the camera
keeps the active piece in the centre of the screen, and a card parked on top of it
would make "read what happened" and "carry on playing" two things you cannot do at
once. Only the dismiss button takes the mouse.

**The flow putting the card away is a step of the ritual**: card → its dice →
its outcome → the card put away → the curse roll → the turn transition. The two
facts that mean "the flow has moved past this card" — the curse roll being owed
and the turn resolving — both clear the stage, and both arrive a whole
`MatchController.card_beat` after the card did, because the server holds that
beat before either. `--flow` asserts the ordering end to end.

**A turn beginning still must not take a card down.** Drawing a card *halts* the
pawn that drew it, so the turn ends a moment later; a stage that dismissed on
`turn_changed` tore your own card off in the same breath it arrived, every time.
It is the turn *resolving*, on the far side of the server's beat, that ends the
card. The withdrawal timers (14 s for yours,
`MatchController.card_beat(slot_id)` for somebody else's) are only the ceiling
for a card whose own turn is still going on around it. A turn banner *covers* a
card (§2) and that is not the same thing: it comes back.

**Somebody else's card is timed off by who drew it**, not by one number.
`card_beat` is `CARD_BEAT` for a seat with a person in it and the much longer
`AI_CARD_BEAT` for one without, and the stage asks the same question the server
asks so the two agree. The reasoning is in `MatchController`: a human's ritual is
pressing a back, throwing dice and watching a rung light — a stretch of real time,
most of it spent looking at the card — where an AI's is three think delays, so a
curse that cost the whole table something arrived and left before anyone read it.
**Everybody gets a dismiss button now**, not only the seat it happened to: it never
advances the match, so it is only ever a way to stop looking at something.

**An event is shown twice and rebuilt never.** It arrives as a test with its whole
ladder unlit, and the *same* card is updated in place once the dice land
(`CardView.mark_outcome`). Rebuilding would blink the card at the exact moment it
is being read. The rung reached comes off `MatchController.last_card_outcome`, a
mirrored value alongside `last_card_text` — nothing new crosses the wire.

**A card arrives face down, three at a time.** A room deals
`MatchController.CARDS_OFFERED` backs into a `CenterContainer` in the middle of
the screen — in the way, deliberately, because it is the one thing play is
waiting for — and the seat it was dealt to turns one over. Backs dealt to somebody
else are `MOUSE_FILTER_IGNORE`, not merely `disabled`: a disabled `Button` still
eats the click, and these sit exactly where the camera keeps the active piece.

The kind of deck is shown on the back and the card is not, which is not a
compromise — every seat already knew what the room's corner said before the backs
went down. Hiding it would hide something nobody was in doubt about, and it is
what makes three backs a decision with stakes rather than three grey rectangles.

**And the dice between those two showings are thrown by hand.** A Roll button
appears under the card *once the reveal has finished* — offering it over the top
of the veil would let a player skip the one moment the card exists for — and the
match waits on that press. An AI seat presses its own after a think delay. A card
owing a throw has **no withdrawal timer at all**: it must not take the button with
it while everyone is waiting on that button.

Three states, and the ladder alone cannot tell two of them apart, which is why
`MatchController.last_card_thrown` exists:

| | ladder | roll line | button |
|---|---|---|---|
| owed | unlit | blank | up |
| settling | unlit | the faces | gone |
| resolved | the rung | the faces | gone |

**The whole ladder is printed, not just the rung reached.** That is the tabletop's
own behaviour and the reason events are interesting: knowing what you missed by
two is what makes the next roll of that trait mean anything.

The three kinds are one layout — kind, title, flavour, then what it *does*. Only
the last part differs:

```
  event   the test, then the whole ladder, with the rung it came to lit
  curse   the bite, then what carrying it is worth for the rest of the match
  item    the charges, what spending one does, and what it is worth held
```

**A card is a fixed shape** (`UiSkin.CARD_SIZE`), because on a table a card does
not grow to fit what is printed on it. Every wrapping label on one is given
`UiSkin.CARD_TEXT_WIDTH` as a minimum width, and that is not cosmetic: a `Label`
set to wrap reports a one-line minimum height until it knows how wide it will be,
so without it the fit check below would pass every card and every long one would
still overflow.

Only the curse card wears an extra frame — the skulled one, hung *outside* the
card by `UiSkin.CURSE_OVERHANG`. A curse is the one draw that costs the whole
table something, and being the only card that looks different is how it says so
from across a room.

**The table waits.** A turn that drew a card does not roll into the next one: the
server holds every peer for `MatchController.card_beat(slot_id)` before beginning
the next turn, and the stage arms its withdrawal off the same call, so a card comes
off in the same moment the clock starts again. Held server-side because a pause
each client took for itself is a pause each takes at a different moment — the
quickest machine would be moving while the others were still reading.

---

## 7. Dice

Every roll already crossed the wire as **faces** rather than as a total (see
[dice.md](dice.md)), precisely so the table sees the evidence and not just the
verdict. `DiceView` puts that evidence on the table: one textured cube per die in
a `SubViewport`, tumbling in and settling on what the server rolled.

Anchored **left**, the one part of the screen a roll can land on without covering
the piece the camera is centred on or the card explaining what the roll meant.

**An event's dice are the card's dice.** `CardStage` docks a `DiceView` of its
own flush against the card's left edge and claims those rolls
(`DiceView.claim` → `CardStage.claims_roll`, wired by the composition root); the
left panel stands aside for exactly those. Before this, an event's dice landed
across the screen and DIMMED under the card stage's veil — a roll severed from
the card that owns it.

**Few dice, big dice.** The camera stands where `Dice.MAX_DICE` fit, which left
the common two-to-four-die throw a row of pebbles — so `_throw` scales the table
to fill the well with *this* throw, capped (`SCALE_CAP`) so a die at the top of
its hop stays inside the well. The panel is the HEAVY frame now, and the well
takes a wash of the throw's colour.

**It says what it is for.** The panel round the dice carries the seat, the trait
and the task — "CPU 2 rolls Nerve for luck" — above them, and the total below,
held back until the cubes actually stop. Dice landing with no caption are dice you
have to work backwards from. The rim takes the throw's colour, so a curse roll is
recognisable as one before a word of it has been read.

**Each die carries all six of `Dice.FACES`,** with the rolled value turned to the
lens and the other five distributed over the remaining faces. That is not
decoration: a player who can see the other faces can see that half of them are
blank, which is the single most important thing about this die and the hardest
thing to explain in a tooltip.

**No pip texture is vendored.** A face is three filled circles on a square —
cheaper to draw than to find — so `_face_texture()` builds one `Image` per
distinct value and every die in the match shares those three.

The settle pose is tilted back by about half the camera's own elevation. The full
amount squares the rolled face to the lens and hides the top, so a die reads as a
square with a dot on it; none at all leaves the answer foreshortened. Half shows
the answer straight on with a sliver of top catching the light, which is what
says *cube*.

---

## 8. The character sheet

The same widget in both places it is wanted, which is why it is a class rather
than two layouts:

```
  lobby   a character_id, no pawn   the tracks as authored, clips where they start
  match   a live Pawn               the same tracks, clips where they now are,
                                    plus the satchel, the curses and the dice
```

Anything shown in one and not the other would be a thing a player has to learn
twice. Everything below the tracks is skipped when it was not handed anything to
show, so the lobby gets a sheet with no holes in it rather than an empty satchel.

[`TraitTrack`](../scripts/ui/trait_track.gd) is the heart of it: a trait is not a
number, it is an array of values with a clip sliding along it (see
[dice.md](dice.md)). The HUD has always shown the value under the clip; the track
is the only way a player can see that the next point of damage costs two and the
one after it costs nothing. Index 0 is drawn as a skull rather than as "0" —
a track ending in a zero reads as a weak end, and this one ends in a dead
character.

---

## 9. The lobby is a gallery

A dropdown of eight names asks a player to pick between eight strings. A character
in this game is four tracks, a paragraph and a model, none of which fit in a
dropdown row — so the list picks and the sheet beside it shows the whole of
whoever the list is pointing at.

**Highlighting and choosing are two different things.** The sheet follows the
*pointer*, because reading about somebody must not cost you the character you had
already settled on. Only a click sends `Session.request_set_character`.

The portrait is the character's own art scene in a `SubViewport`, running
`PawnAnimation`'s idle — the same model that will be standing on the board, so a
character added to the catalog turns up here with no extra art step. Pre-rendered
portraits would be a second set of assets to keep in step with the first.

`Catalog` carries **two** prose fields and they are read in different places:
`blurb` is one line and has to fit on a row; `flavour` is the paragraph beside the
model, read once while choosing. Both are required — a character with neither is a
name and four numbers, and four numbers do not make anybody want to be anybody.

---

## 10. The dungeon's dice

Every other throw in the game is somebody's character being tested. This one tests
nobody — the dungeon is being counted — the whole table is on the wrong side of it,
and nothing anybody carries helps. It had a different rim colour on the dice panel
and nothing else, which meant the most dangerous roll in a match arrived looking
like the Nerve check at the end of every turn.

[`CurseRoll`](../scripts/ui/curse_roll.gd) takes the middle of the screen, brings
its own dimmer and its own dice, and says three things in order:

```
  owed      one skull per curse on the table, the number to beat, and a button
  thrown    the button gone, the cubes tumbling, the total held back
  held      RELIEF   verdigris, a glint, and gone in a moment
  broken    DREAD    blood, a shudder, and the night takes the screen
```

**Its own dice, and the same die.** Bone-black with blood in the pips, half again
the size, in a well of its own — but built by `DiceView.build_die`, so there is
still exactly one object in this game with `Dice.FACES` on it. A second
implementation would eventually be a second answer to what this die is. `DiceView`
no longer shows the curse throw at all: two boxes, one holding the faces in the
corner and one beside it explaining what they meant, were two halves of a moment
and neither of them was the moment.

**It is thrown by hand.** The seat on the clock holds the dice and the match waits
on the press; an AI seat presses its own after the longest pause any agent takes.
It used to fire the instant a turn was handed in, which put the dice, the verdict
and the next seat's turn into one frame.

**The throw and the verdict are two facts,** `ROLL_BEAT` apart — the same split an
event's dice have and it matters more here. `_clt_curse_roll` carries the faces and
decides nothing; `_clt_settle_curse` carries nothing at all, because every peer
compares the same mirrored faces against the same count.

**Relief and dread are the same fact with opposite signs,** and drawing them the
same way would be the interface saying the roll did not matter. A hold gets
`CURSE_BEAT` and goes; a break gets the whole of §11.

---

## 11. A half of the match beginning

[`PhaseHerald`](../scripts/ui/phase_herald.gd) announces the two moments that
happen to the *table* rather than to a seat: the dungeon opening, and the night the
curse track breaks into.

**It is not a bigger turn banner.** A turn changing hands wipes a band across the
middle horizontally; this darkens the whole screen and opens outwards from nothing.
They have to be told apart at a glance, so they move along different axes.

**It has no duration, and that is the point.** A turn banner is a fixed beat
because a turn changing hands has nothing on it to read. This has the name of the
night, its `HauntDef.tome`, and what *this* seat now has to do — and there is no
right number of seconds for that. So it stays up and **every human peer presses
Continue for itself**; the server holds the table until the last of them has.

That is the same barrier `Session.all_peers_in_scene` is reached by, with two
things keeping it from hanging: `HERALD_LIMIT` is the cap, and the set of peers
being waited on is re-read every frame rather than snapshotted — so a peer that
drops mid-announcement stops being waited for. `HERALD_BEAT` is only the floor,
long enough that the announcement has arrived before the fastest hand in the room
can wave it away for everybody else.

**The button is in the fiction too.** It said "I have read it" first, which is a
form acknowledging input, sitting directly under a paragraph that has been trying
to frighten somebody. `READY_LINES` holds several per phase and one is picked at
random — a local, unseeded `RandomNumberGenerator`, which is allowed here and
nowhere else in the project: what a button on one machine says is not a fact about
the match, nothing hashes it, and two players reading different words is the point.

---

## 12. The turn changing hands, and the night ending

Two moments the interface used to have no words for at all.

**[`TurnBanner`](../scripts/ui/turn_banner.gd) is the turn transition.** A band
wipes open across the middle of the screen, a plaque lands on it in the seat's own
colour saying whose turn it is and which round, and both go away again. It exists
because a turn used to change by one word in the header going from one name to
another — and against AI seats that was told four or five times a round to a
player who was not looking at the header.

It is **exactly `MatchController.TURN_BEAT` long**, and `TurnBanner.DURATION` *is*
that constant rather than a number that happens to match it. That beat is the
pause the server already held before an AI seat's first action; this is what goes
in it. Shorter, and there is a gap of nothing before the piece moves. Longer, and
a piece is moving underneath the announcement of its own turn. `--hud` fails the
build if the wipes are retuned past the beat and leave nothing to read it in.

Nothing is cleared away by hand for it. It says it is playing and `HudStage` takes
the screen off the card and the dice — see §2.

**The turn menu waits the banner out, and stays down while a card is up.**
`_render_pawn` refuses to show the verbs while `TurnBanner.wants_screen()` or
`CardStage.is_showing()`, and either layer dropping triggers a re-render. A row
of greyed-out verbs behind a card owing its dice was a menu answering a question
nobody asked — the card IS the turn until it is put away.

**Back to the Action** is the one button that is not always there. The player may
slide the board aside with a left-drag and pull it right out with the wheel — see
`docs/board.md` §8 — and while they have, this sits at the far end of the bottom
row and puts it back. Its visibility is `BoardView.adrift_changed` and nothing
else: a button offering the way back while nothing has moved teaches the player it
means nothing. **Space** does the same thing, which is why every HUD button is
`FOCUS_NONE` — a focused `Button` answers Space itself, so the last verb pressed
would swallow the key and press itself again with it. Nothing in a match is
reached by tabbing; every control here is a thing pointed at.

**The Esc menu** (`HudStage.MENU`) is where Leave Match lives now, with room for
Settings beside it. A place you have *gone*, like the sheet: its own dim, STOP to
the board, the bar's Menu toggle is its whole state. Escape backs out of things
innermost-first — menu, sheet, card, half-made action — and with nothing left to
back out of, it opens the menu. It sits above the sheet in the centre stack and
below the result, because nothing outranks the end.

**[`MatchResult`](../scripts/ui/match_result.gd) is how a match ends**, and it is
written from the local seat's point of view rather than the table's. The same
verdict is a victory on one side of the room and a defeat on the other, so the
headline is yours and the standings are everybody's, in that order. A win you did
not live to see says so.

**Three endings, not two.** A match can also stop without a verdict — a host that
went away, a session ended from outside — and calling that a defeat would be the
interface lying about the only thing it was built to say.

It counts itself down out loud. The server pulls everybody back to the lobby after
`MatchController.POST_GAME_SECONDS` whatever this screen does, and a screen that
vanished mid-sentence is one a player assumes they missed something on. That
number went from 5 s to 14 s when there was finally something on it to read.

---

## 13. Verifying it

```bash
"$GODOT" --path . -- --hud
```

Not headless: this one needs a rendering server, because half of what it checks is
what a layout actually resolved to.

It does five things:

1. **The set loads.** Every path `UiSkin` and `UiMotion` name, plus the tables
   keyed off `Traits.ALL` and `RoomSymbol.ALL`, so a rename over there cannot
   silently leave an icon behind.
2. **Every card in every deck prints.** All 41 are built for real, laid out for
   real, and measured against `UiSkin.CARD_SIZE`. The catalogs are data and nothing
   about the rules cares how long a rung's text is.
3. **Every character fits a sheet.**
4. **Nothing on any screen is smaller than what is written in it.** The one
   mistake a screenshot never catches, because a clipped label looks like a short
   label. Only controls whose text *cannot* reflow are measured — a wrapping label
   is allowed to be narrow, and a button set to trim to an ellipsis is trimming on
   purpose and carries the whole name in a tooltip.
5. **Every icon says what it means.** An icon is faster than a word for somebody
   who already knows it and useless to everybody else, so the tooltip is the whole
   of how the first one is learned. The tooltip does not have to be *on* the icon:
   Godot hands a hover to the first control under the pointer that is not `IGNORE`,
   so the check walks up to whichever control will actually receive it. Frames are
   exempt — a frame is the shape a thing is drawn in, an icon *is* a thing, and
   demanding a tooltip on a banner leads to tooltips that say "a banner".

Then it plays a real match until a room turns a card over and checks the card
reached the stage — the one part of the interface with no button anywhere near it.
That check is what found the `turn_changed` bug in §5.

Screenshots land in `user://`: `hud_menu`, `hud_lobby`, `hud_cards`,
`hud_characters`, `hud_card`, `hud_sheet`.

`--ui` is the neighbouring mode and covers a different thing: it presses the real
turn menu and clicks the real board, so it is what proves a HUD container has not
started swallowing clicks.

---

## 14. Adding to it

- **A sprite** — copy it into `assets/ui/dark_fantasy/` under a *role* name, give
  it a constant in `UiSkin`, add a `SLICE` entry if it is a frame, run `--hud`.
- **A colour** — only if it can be named after what it means. A colour named after
  what it looks like gets used for two different things and then changed for one.
- **An effect** — a `.gdshader` in `shaders/ui/`, a path constant and an entry in
  `UiMotion.every_path()`. Tolerate a missing shader by doing nothing:
  `UiMotion.overlay` returns null and every caller treats that as "no effect",
  because the headless harness builds HUD nodes without a viewport.
- **A widget** — build it in code if its *shape* depends on content (a ladder of
  however many rungs, a track of however many cells) and in a scene if it does not.
  That is the same line [`RoomView`](../scripts/board/room_view.gd) and the room
  scenes are drawn along.

---

## 15. Two languages

The game speaks pt-BR and en-US, pt-BR by default — a fresh install speaks
Portuguese whatever the OS says, because the game ships to a Brazilian table
first. `Locale` (`scripts/app/locale.gd`) is the only script that talks to
`TranslationServer`; the choice lives in `user://settings.cfg`, is applied by
`Flow` before the first scene, and is switched by the flag row on the main menu —
two code-drawn flags (`UiSkin.flag_icon()`, the same drawn-in-code line the dice
pips sit on), the chosen one full-colour in a gilt rim, the other waiting in the
dark. Each flag's tooltip is in its *own* language, because the player who needs
the button is the one who cannot read everything else.

**English text is the key.** `i18n/strings.csv` has two columns, the English
source string and its pt-BR translation. No `en` column and no `KEY_NAME`
symbols: the fallback is the code's own string, so a missing row degrades to
English instead of to shouting snake case, and the CSV never has to be consulted
to read a call site.

The rules, in the order they catch people:

- **A literal assigned whole to a `Control`'s `text` or `tooltip_text` is never
  wrapped** — Controls auto-translate their own text, and re-translate it in
  place when the locale changes (which is what makes the flag switch instant).
- **Everything else translates the TEMPLATE, then formats**:
  `tr("%s moves into %s.") % [a, b]`. A formatted sentence matches no key, so a
  `tr()` around the result is a no-op that looks like coverage.
- **Static funcs have no `tr()`** — use
  `String(TranslationServer.translate(&"..."))`.
- **Vocabulary goes through helpers that translate on the way out**:
  `Traits.display_name()`, `ItemCatalog.roll_display_name()`, `RoomSymbol` /
  `HauntSide` / every catalog's `display_name()`, `ItemEffects.describe()`,
  `CurseDef.describe_standing()`. An argument that arrives through one is already
  localized; translating it again would look up a Portuguese string as an English
  key and quietly return it unchanged — a bug with no symptom in en.
- **No `"%d curse%s"` plural hacks.** Portuguese pluralises the noun, the
  article and the adjective; the suffix trick cannot survive. Two whole
  templates, chosen by `count == 1`.
- **The log translates per peer** because its lines are built inside `_clt_*`
  handlers, which was true before i18n and is the reason it costs nothing. The
  one string that crosses the wire as text is a lobby rejection reason — it
  arrives in the host's language, and that is accepted rather than plumbed.
- **pt-BR is what `--hud` measures.** The default locale is the one the fit
  checks run in, so the 64-char event rung budget, the turn plaque and the
  trait-track name column are all sized against the longer language. Keep pt-BR
  translations terse; Portuguese runs 15–25% longer than English by habit, and
  every fixed-width surface in §2 was measured before it did.
