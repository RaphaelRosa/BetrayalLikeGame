# Procedural Dungeon Crawler

A multiplayer dungeon crawler that plays like a tabletop board game. A match
seats **3 to 6 players**, chosen by the lobby owner. At least one is human;
every seat nobody takes is played by an AI, so the table is always full.

Built with **Godot 4.7**.

> **Status:** networking foundation, the board, pieces, satchels, dice, and the
> discovery loop. The full session loop (menu → lobby → match → lobby) runs end to
> end, and a turn is real: each seat gets its Speed as a budget of actions and
> spends it walking the dungeon and opening doors — which drafts a room, and walks
> the piece through into it. What is printed in that room's corner is what happens
> next: an event, a curse, or something to carry, use, hand over or throw away.
> Characters are four traits on tracks that damage slides down, the die is the
> tabletop's `0 0 1 1 2 2`, and the bonuses items carry are live.
>
> Every room says in its corner what happens the first time somebody walks in: an
> **event** rolls a trait and reads off what it cost you, an **item** is yours for
> free, a **curse** sticks to you for good — and drawing anything stops your piece
> where it stands. Every curse taken raises the number six dice have to beat at
> the end of that turn. The haunt on the other side of that roll, and the betrayal
> after it, are the next thing rather than this one. Scoring is still a
> placeholder — a turn is worth what the seat rolls at the end of it — but the
> machinery under it is the real thing.

## Running it

Open the project in Godot 4.7 and press play.

- **Play Solo** — you plus AI, no sockets involved
- **Host Game** — opens port 7777; set the table size in the lobby
- **Join** — enter the host's address

To test multiplayer locally, use `Debug → Run Multiple Instances` (preconfigured
for 2 windows): host in one, join `127.0.0.1` in the other.

## Documentation

- **[docs/networking.md](docs/networking.md)** — the networking layer in detail:
  authority model, seat lifecycle, RPC conventions, the scene-load barrier,
  AI takeover on disconnect, determinism, and the recipe for adding a new
  networked action. Start here before touching anything multiplayer.
- **[docs/board.md](docs/board.md)** — the dungeon and the turn: the cell grid,
  authoring a hand-made room, the draft/rotate/place flow when a door is opened,
  pieces and the action budget, and why the board is replayed from placement
  facts rather than snapshotted.
- **[docs/items.md](docs/items.md)** — satchels: the four verbs, authoring an
  item, and `ItemEffects` — the one file a new behaviour is added to.
- **[docs/dice.md](docs/dice.md)** — dice and traits: why the die is
  `0 0 1 1 2 2`, a trait as a track rather than a number, why only the server
  rolls, and how to add a roll.
- **[docs/events.md](docs/events.md)** — rooms that do something: the symbol in a
  room's corner, why drawing a card stops your turn, authoring an event card and
  a curse, and the curse-roll clock ticking towards a haunt that is not written
  yet.
- **[docs/ui.md](docs/ui.md)** — the interface: one skin and one theme over the
  vendored sprite set, the card a room turns over, the character sheet the lobby
  and the match share, the four shaders, and the two mistakes `--hud` checks for
  because a screenshot catches neither.
- **[docs/building.md](docs/building.md)** — turning it into one file somebody
  else can double-click: export templates, git-lfs, why the build is big and how
  `--deps` measures what to cut, and what to tell whoever you send it to.
- **[CLAUDE.md](CLAUDE.md)** — condensed working reference.

## Layout

```
scenes/          main_menu · lobby · game · rooms/
scripts/
  net/           NetConfig · PlayerSlot · Net · Session      ← the authority
  app/           Flow (scene routing)
  match/         MatchController (turn loop) · Pawn · PawnRoster
                 Dice · TraitRoll                             ← the die
  board/         BoardConfig · RoomDef · RoomCatalog · RoomDeck
                 RoomPlacement · DungeonRoom · DungeonDoor · BoardGrid
                 RoomView · BoardView · PawnView              ← the dungeon
  items/         ItemDef · ItemCatalog · ItemDeck · ItemEffects
                 Item · Inventory                             ← satchels
  events/        RoomSymbol · EventDef · EventCatalog · CardDeck
                 CurseDef · CurseCatalog · CurseTrack          ← what a room does
  ai/            AIAgent · AIDirector                        ← server-side only
  data/          Catalog (characters) · Traits                ← trait tracks
  ui/            UiSkin · UiMotion · FramedPanel                ← the look
                 CardView · CardStage · CharacterSheet
                 TraitTrack · CharacterPortrait
                 main_menu · lobby · game_hud
  dev/           smoke_test (headless harness)
tools/           build.sh — verify, then export a release build
shaders/ui/      card_reveal · ember · sheen · dread
assets/synty/    vendored 3D packs (git-lfs)
assets/ui/       vendored interface sprites (git-lfs)
docs/networking.md · docs/board.md · docs/items.md · docs/dice.md · docs/events.md
docs/ui.md · docs/building.md
```

## Verifying

No GUI needed for the first five:

```bash
godot --headless --path . -- --solo     # whole loop in one process
godot --headless --path . -- --board    # authored rooms + board invariants
godot --headless --path . -- --items    # authored items + satchel rules
godot --headless --path . -- --dice     # the die, trait tracks, roll bonuses
godot --headless --path . -- --events   # room symbols, event ladders, the curse clock
godot --path . -- --ui                  # drives the real HUD and clicks the board
godot --path . -- --hud                 # the skin, every card, and nothing clipped
godot --headless --path . -- --deps     # which vendored art the game reaches
```

## Building it

```bash
tools/build.sh          # verify, then export  ->  Out/windows/TheDungeon.exe
```

One self-contained executable, no installer. Export templates have to be
installed once from the editor first, and a fresh clone needs `git lfs pull` or
the game comes up with no art — see [docs/building.md](docs/building.md).

See [docs/networking.md §14](docs/networking.md#14-testing) for the multi-process
host/client/drop/rejection tests, [docs/board.md §9](docs/board.md) for what the
board checks assert, [docs/items.md §8](docs/items.md) for the item checks,
[docs/dice.md §7](docs/dice.md) for the dice checks,
[docs/events.md §7](docs/events.md) for the event and curse checks, and
[docs/ui.md §9](docs/ui.md) for what `--hud` measures.
