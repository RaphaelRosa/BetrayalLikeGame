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

## 2. Two rules that are not style choices

**Only buttons take the mouse.** The HUD covers the whole window and the board
underneath has to stay clickable — a full-screen `Control` at the default `STOP`
swallows every board click. So every container, panel and label in the HUD is
`MOUSE_FILTER_IGNORE`, and anything that needs a *tooltip* but not a *click* is
`PASS`: `PASS` sees the pointer and still lets the event carry on down.

The trap is that `TextureRect` defaults to `STOP`. An icon dropped into a row and
left alone eats board clicks and hides its parent's tooltip behind its own empty
one. `--hud` catches the second; the first was found that way.

**One `Control` gets one `StyleBox`.** The vendored frames are ornament with a
hole in the middle, so a panel that is dark inside *and* edged outside needs two
or three boxes drawn over one rect. [`FramedPanel`](../scripts/ui/framed_panel.gd)
draws them; it does not add child nodes, because a `NinePatchRect` child of a
`PanelContainer` is not a background — the container lays every child into its
content rect and the panel grows every time it is measured.

---

## 3. The skin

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

## 4. Shaders and motion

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

## 5. Cards

A drawn card is put on [`CardStage`](../scripts/ui/card_stage.gd), which owns the
dimmer and exactly one [`CardView`](../scripts/ui/card_view.gd) at a time.

**The card does not take the board hostage.** Dimmer and card are both `IGNORE`,
and the card is anchored to the **right** rather than the middle — the camera
keeps the active piece in the centre of the screen, and a card parked on top of it
would make "read what happened" and "carry on playing" two things you cannot do at
once. Only the dismiss button takes the mouse.

**A turn beginning must not take a card down.** Drawing a card *halts* the pawn
that drew it, so the turn ends a moment later; a stage that dismissed on
`turn_changed` tore your own card off in the same breath it arrived, every time.
A card comes off when it is dismissed, when its timer fires (14 s for yours,
`MatchController.CARD_BEAT` for somebody else's), or when another card replaces
it — and nothing else.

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
server holds every peer for `MatchController.CARD_BEAT` before beginning the next
turn, and `CardStage.SPECTATE_SECONDS` *is* that number, so a card comes off the
stage in the same moment the clock starts again. Held server-side because a pause
each client took for itself is a pause each takes at a different moment — the
quickest machine would be moving while the others were still reading.

---

## 6. Dice

Every roll already crossed the wire as **faces** rather than as a total (see
[dice.md](dice.md)), precisely so the table sees the evidence and not just the
verdict. `DiceView` puts that evidence on the table: one textured cube per die in
a `SubViewport`, tumbling in and settling on what the server rolled.

Anchored **left**, the one part of the screen a roll can land on without covering
the piece the camera is centred on or the card explaining what the roll meant.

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

## 7. The character sheet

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

## 8. The lobby is a gallery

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

## 9. Verifying it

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

## 10. Adding to it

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
