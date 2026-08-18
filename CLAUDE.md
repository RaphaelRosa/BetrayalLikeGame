# CLAUDE.md

Godot 4.7 multiplayer dungeon crawler with tabletop feel. 3–6 seats per match
(lobby owner picks); every seat without a human is played by an AI.

Deep dives: `docs/networking.md`, `docs/board.md`, `docs/items.md`,
`docs/dice.md`, `docs/events.md`, `docs/haunt.md`, `docs/ui.md`. This file is the
working minimum.

## Architecture

Authoritative listen-server. The host arbitrates *and* plays. Clients hold a
read-only mirror and send intents. AI runs only on the server.

Autoloads (declaration order = dependency order; **never** give an autoload
script a `class_name`):

| Name | Script | Role |
|---|---|---|
| `Catalog` | `scripts/data/character_catalog.gd` | Static character list |
| `Net` | `scripts/net/net_manager.gd` | Transport only — peer lifecycle, no game knowledge |
| `Session` | `scripts/net/session.gd` | **Authority**: seats, phase, seed |
| `Flow` | `scripts/app/game_flow.gd` | Scene routing + host/join/solo verbs |
| `SmokeTest` | `scripts/dev/smoke_test.gd` | Headless harness (inert without CLI args) |

Non-autoload types: `NetConfig`, `PlayerSlot`, `MatchController`, `AIDirector`,
`AIAgent`, `BoardConfig`, `RoomDef`, `RoomCatalog`, `RoomDeck`, `RoomPlacement`,
`DungeonRoom`, `DungeonDoor`, `BoardGrid`, `Pawn`, `PawnRoster`, `Traits`, `Dice`,
`TraitRoll`, `ItemDef`, `ItemCatalog`, `ItemDeck`, `ItemEffects`, `Item`,
`Inventory`, `RoomSymbol`, `EventDef`, `EventCatalog`, `CurseDef`,
`CurseCatalog`, `CardDeck`, `CurseTrack`, `HauntSide`, `HauntDef`,
`HauntCatalog`, `HauntGoal`, `HauntState`, `FoeDef`, `FoeCatalog`, `Foe`,
`FoeRoster`, `RoomView`, `BoardView`, `PawnView`,
`PawnAnimation`, `RoomArtScaffold` (`@tool`, editor-only), `Locale`, `UiSkin`, `UiMotion`,
`FramedPanel` (`@tool`), `HudStage`, `CardView`, `CardStage`, `DiceView`,
`TurnBanner`, `PhaseHerald`, `CurseRoll`, `MatchResult`, `CharacterSheet`,
`TraitTrack`, `CharacterPortrait`.

## Non-negotiable rules

1. **Clients never mutate state.** UI calls `Session.request_*` /
   `MatchController.request_*`. Server validates, mutates, broadcasts.
2. **RPC naming.** `_srv_*` = client→server intent,
   `@rpc("any_peer", "call_remote", "reliable")`, must re-check
   `Net.is_server()` and resolve the sender via
   `multiplayer.get_remote_sender_id()`. `_clt_*` = server→client fact,
   `@rpc("authority", "call_local", "reliable")`.
3. **Key gameplay off `slot_id`, never `peer_id`.** Seats outlive players; a
   drop turns a seat into AI, a join takes an AI seat over.
4. **AI submits through the same server-side funnel as humans.** Never give the
   AI its own mutation path. Nothing downstream may branch on human-vs-AI.
5. **Broadcasts must branch on `Net.is_online()`** — solo mode has no transport
   for `rpc()`:
   ```gdscript
   if Net.is_online(): _clt_thing.rpc(a, b)
   else:               _clt_thing(a, b)
   ```
   (`Callable.rpcv()` does not exist. Only the vararg `rpc()`.)
6. **Determinism:** seeded `RandomNumberGenerator` from `Session.match_seed`.
   Never global RNG. Never `Array.shuffle()` — use
   `NetConfig.deterministic_shuffle()`.
7. **Never cache `PlayerSlot` references.** Snapshots rebuild them. Use
   `Session.get_slot(id)`.
8. **Only `Flow` changes scenes**, driven by `Session.phase`, always deferred.
9. **Nothing scene-scoped may be sent before `Session.all_peers_in_scene`.**
   RPCs resolve by node path; a peer still loading has no node to receive them.

## Adding a networked action

```gdscript
# 1. intent (UI calls only this)
func request_x(arg) -> void:
    if Net.is_server(): _server_x(Net.local_peer_id(), arg)
    else: _srv_x.rpc_id(NetConfig.HOST_PEER_ID, arg)

# 2. wire entry — untrusted
@rpc("any_peer", "call_remote", "reliable")
func _srv_x(arg) -> void:
    if not Net.is_server(): return
    _server_x(multiplayer.get_remote_sender_id(), arg)

# 3. validate + mutate + broadcast (single funnel; AI enters here too)
func _server_x(peer_id: int, arg) -> void:
    var slot := Session.get_slot(current_slot_id)
    if slot == null or slot.peer_id != peer_id: return   # ownership
    if not _is_legal(arg): return                        # legality
    if Net.is_online(): _clt_x.rpc(slot.slot_id, arg)
    else: _clt_x(slot.slot_id, arg)

# 4. fact — identical on every peer, host included
@rpc("authority", "call_local", "reliable")
func _clt_x(slot_id: int, arg) -> void: ...
```

## Game rules — not in this file

The board, pawns and turn order, dice and traits, items, room effects, the haunt,
and the interface are **not** duplicated here. They live in `docs/`, which is the
authority:

| Topic | Read |
|---|---|
| Board, tiles, movement | `docs/board.md` |
| Dice and traits | `docs/dice.md` |
| Items | `docs/items.md` |
| Rooms and events | `docs/events.md` |
| The haunt | `docs/haunt.md` |
| Interface | `docs/ui.md` |
| Networking | `docs/networking.md` |
| Condensed digest of all of the above | `docs/quick-reference.md` |

Read the one you need when you need it. Loading all of them into every session
costs ~12k tokens before a single question is asked, and most tasks touch one.

## Languages

Two locales, `pt_BR` (the default — a fresh install speaks Portuguese, never the
OS locale) and `en`. `Locale` (`scripts/app/locale.gd`) is the only script that
talks to `TranslationServer`; the choice persists in `user://settings.cfg` and
the main menu's flag row (code-drawn flags, `UiSkin.flag_icon()`) switches it
live.

- **English text is the key.** `i18n/strings.csv` maps the English source string
  to pt-BR; there is no `en` column because the fallback IS the code's own
  string, and a missing row degrades to English rather than to a `KEY_NAME`.
- **Literal `text`/`tooltip_text` assignments are never wrapped** — Controls
  auto-translate them. Everything else — format templates, strings that are
  concatenated, upper-cased, or emitted through `log_line` — is
  `tr("template") % args`: translate the TEMPLATE, then format. In static funcs
  (no `tr()`), `String(TranslationServer.translate(&"..."))`.
- **Vocabulary helpers hand out translated words** — `Traits.display_name()`,
  `ItemCatalog.roll_display_name()`, `RoomSymbol`/`HauntSide`/catalog
  `display_name()`s, `ItemEffects.describe()`. An argument that arrives through
  one of these is already localized; never translate it again, and never print a
  raw tag/id.
- **No English plural hacks.** `"%d curse%s"` cannot survive translation — pick
  one of two whole templates by `count == 1`.
- **Log lines are built in `_clt_*` handlers**, so each peer reads its own
  language. The one exception: lobby rejection reasons cross the wire as text
  and arrive in the host's language. Accepted.
- Fixed-width surfaces (cards, plaques, the 64-char event rung, the trait-track
  name column) size against pt-BR now — the default locale is the one `--hud`
  measures.

## Session API

Queries (any peer): `get_slot(id)`, `local_slot()`, `local_slot_id()`,
`is_local_slot(id)`, `human_slots()`, `taken_characters(except)`,
`can_start_match()`, `slots`, `phase`, `seat_count`, `match_seed`.

Intents (any peer): `request_set_character(id)`, `request_set_ready(bool)`,
`request_set_seat_count(3..6)`, `request_start_match()`, `notify_scene_ready()`,
`leave()`.

Signals: `state_changed`, `phase_changed(int)`, `join_rejected(String)`,
`all_peers_in_scene`.

Server-only: `server_open_lobby(name, seats)`, `server_end_match()`,
`server_return_to_lobby()`.

Phases: `MENU=0 → LOBBY=1 → IN_GAME=2 → POST_GAME=3 → LOBBY`.

## Gotchas already solved — do not reintroduce

- Autoload `class_name` collides with the singleton name → parse error. Also why
  `Session.Phase` is a valid *value* but not a valid *type hint*; annotate `int`.
- The server writes `phase` directly then broadcasts, so diffing the snapshot
  against `phase` finds no change on the host and it never swaps scenes.
  `Session` diffs against `_notified_phase` instead.
- Children `_ready()` before parents, and the host is often the last peer to
  report scene-ready — so the barrier release is **deferred one frame**.
  `game_hud.gd` connects in `_enter_tree` and guards renders with
  `is_node_ready()` for the same reason.
- `Net.kick()` checks the peer is still connected; ENet errors otherwise, and a
  rejected client closes its own socket first.
- `Net.shutdown()` restores an `OfflineMultiplayerPeer`, never null — a null
  peer makes every later `rpc()` error.
- **GDScript type inference fails on Variant-returning calls** — `var x :=
  dict.value`, `:= image.duplicate()`, `:= untyped_node.method()` are parse
  errors. Annotate the type. And `match` cannot live inside a lambda body —
  hoist it into a named function. Both have broken devkit scripts.

## The devkit (MCP harness)

`addons/godot_devkit/` is an in-process MCP server (stateless HTTP, revision
2026-07-28, dual-era) armed ONLY when a debug build launches with `--devkit`
(port 3981; `.mcp.json` server name `godot-devkit`, stdio bridges under
`addons/godot_devkit/bridge/`). It is the interactive path beside the smoke
harness: drive a match through the `request_*` funnel (`start_solo_match`,
`submit_action`, `wait_for`), see it (`capture_viewport`, `diff_images`,
real board clicks via `click_room`), record it (flight recorder: per-frame
JPEGs + series + statistical findings correlated with game signals), and
lint it (`lint_project` over the catalogs' `validation_errors()` and the UI
`authoring_errors()` — the same checks smoke runs, second consumer).

Rules: the addon never names a game type — PDC vocabulary lives in
`scripts/dev/devkit_tools/*`, wired by the `devkit/registration_scripts`
setting. Mutations ride the funnel, never internals; `execute_gdscript` and
`set_node_property` are escape hatches that log to
`user://devkit/tool-gaps.jsonl` (review it: it is the tool roadmap). The
addon and `scripts/dev/devkit_tools/` are excluded from exports and build.sh
refuses to export without those globs. `--devkit` as the smoke MODE keeps
smoke inert; beside a real mode (`-- --solo --devkit`) both run. Agent-facing
manual: `addons/godot_devkit/AGENT_GUIDE.md` + `docs/DEVKIT_GUIDE_PDC.md`
(served by `get_usage_guide`). Subagents: `.claude/agents/godot-editor.md`
(operates the live session), `.claude/agents/godot-gdscript-reviewer.md`.

## Verify

```bash
GODOT="E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe"
"$GODOT" --headless --quit-after 3 --path .     # parse check
"$GODOT" --headless --path . -- --solo          # full loop, one process
"$GODOT" --headless --path . -- --board         # board invariants, no sockets
"$GODOT" --headless --path . -- --art           # every room's art fits its tile
"$GODOT" --headless --path . -- --items         # item catalog, satchels, effects
"$GODOT" --headless --path . -- --dice          # the die, trait tracks, bonuses
"$GODOT" --headless --path . -- --events        # room symbols, events, the curse clock
"$GODOT" --headless --path . -- --flow          # a discovery's whole ritual, in order
"$GODOT" --headless --path . -- --haunt         # the reveal, the fight, the doom
"$GODOT" --path . -- --shot                     # renders → user://board_shot.png
"$GODOT" --path . -- --pawns                    # every piece, idle and walking
"$GODOT" --path . -- --ui                       # turn menu + a real board click
"$GODOT" --path . -- --hud                      # the skin, every card, nothing clipped
"$GODOT" --headless --path . -- --deps          # which vendored art the game reaches
```

## Building it for somebody else

```bash
tools/build.sh          # verify, then export  ->  Out/windows/TheDungeon.exe
```

Deep dive: `docs/building.md`.

- **Export templates are a separate ~1 GB install** and version-exact. Godot fails
  QUIETLY without them — exits 0 and writes no file — which is why the script
  checks the artefact exists rather than the exit code.
- **A fresh clone needs `git lfs pull`** or every mesh is a 130-byte pointer and
  the game comes up with no art.
- **One file**: `embed_pck=true`. An `.exe` beside a `.pck` is two things to send
  and one thing to lose.
- **`exclude_filter` is measured, not guessed.** The game reaches 180 of 4,549
  vendored files, and the exporter cannot work that out on its own because almost
  all art is a PATH in a catalog loaded at runtime rather than a scene dependency.
  `--deps` walks the real closure and prints the directories nothing reaches;
  those are what is in the filter. Change it and verify with
  `--export-pack` + `--main-pack ... -- --art`, which loads every room's art.

`--hud` is the one that catches what a screenshot cannot: a label smaller than
what is written in it, and an icon with nothing to say what it means. It also
prints every card in every deck and checks each fits, and plays on until a room
turns one over to prove it reached the stage.

New `class_name` scripts are invisible to a plain headless run until the project
is rescanned — the parse check reports bogus "Could not find type" errors.
Rescan once with `"$GODOT" --headless --editor --quit --path .`.

Networked (host + clients + drop + rejection): see `docs/networking.md` §14.
In-editor: `Debug → Run Multiple Instances` (preset to 2).
