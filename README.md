# Procedural Dungeon Crawler

A multiplayer dungeon crawler that plays like a tabletop board game. A match
seats **3 to 6 players**, chosen by the lobby owner. At least one is human;
every seat nobody takes is played by an AI, so the table is always full.

Built with **Godot 4.7**.

> **Status:** networking foundation plus the board. The full session loop
> (menu → lobby → match → lobby) runs end to end, and the dungeon is real: every
> match opens on the same hand-made entrance tile and grows in 3D as players open
> doors, drafting a room per door and letting the active seat rotate it into
> place. Scoring is still a placeholder, and nothing moves around the dungeon
> yet — there are no pawns.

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
- **[docs/board.md](docs/board.md)** — the dungeon: the cell grid, authoring a
  hand-made room, the draft/rotate/place flow when a door is opened, and why the
  board is replayed from placement facts rather than snapshotted.
- **[CLAUDE.md](CLAUDE.md)** — condensed working reference.

## Layout

```
scenes/          main_menu · lobby · game
scripts/
  net/           NetConfig · PlayerSlot · Net · Session      ← the authority
  app/           Flow (scene routing)
  match/         MatchController (turn loop)
  board/         BoardConfig · RoomDef · RoomCatalog · RoomDeck
                 RoomPlacement · DungeonRoom · DungeonDoor · BoardGrid
                 RoomView · BoardView                        ← the dungeon
  ai/            AIAgent · AIDirector                        ← server-side only
  data/          Catalog (characters)
  ui/            main_menu · lobby · game_hud
  dev/           smoke_test (headless harness)
docs/networking.md · docs/board.md
```

## Verifying the net layer

No GUI needed:

```bash
godot --headless --path . -- --solo     # whole loop in one process
godot --headless --path . -- --board    # authored rooms + board invariants
```

See [docs/networking.md §14](docs/networking.md#14-testing) for the multi-process
host/client/drop/rejection tests, and
[docs/board.md §7](docs/board.md#7-testing) for what the board checks assert.
