---
name: run-smoke
description: Run this game's CLI verification harness (smoke_test modes) and read the verdicts. Use when asked to verify the game, run the checks, or prove a subsystem still works — board, art, items, dice, events, flow, haunt, deps, or the windowed visual modes.
---

# Running the PDC smoke harness

One binary, one autoload, seventeen modes. The contract is: exit code 0/1,
stdout lines `ALL ... CHECKS PASSED` / `N FAILURES`, artifacts announced as
`saved <absolute path>`.

```bash
GODOT="${GODOT:-E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe}"
```

## Which mode proves what

| Mode | Proves | Headless? | Cost |
|---|---|---|---|
| `--board` | grid, placement, routing, invariants | yes | seconds |
| `--art` | every room's art fits its tile | yes | seconds |
| `--nav` | per-room nav (add `--room=<id>`) | yes | seconds |
| `--items` | item catalog, satchels, effects | yes | seconds |
| `--dice` | the die, trait tracks, bonuses | yes | seconds |
| `--events` | room symbols, events, curse clock | yes | seconds |
| `--haunt` | reveal, fights, the doom | yes | seconds |
| `--flow` | a discovery's whole ritual, in order | yes | ~7 min |
| `--solo` | one full match, lobby to lobby | yes | ~7 min |
| `--deps` | which vendored art the game reaches | yes | seconds |
| `--shot` `--pawns` `--ui` `--hud` | pixels: board, pieces, clicks, skin | **no** | minutes each |

Run one:

```bash
"$GODOT" --headless --path . -- --board
```

Pass/fail: exit code, plus grep the output for `FAILURES` (build.sh greps
BOTH — trust the pair, not either alone). Individual failures are `  FAIL: ...`
lines above the verdict.

## Gotchas

- New `class_name` scripts make the parse check report bogus "Could not find
  type" until a rescan: `"$GODOT" --headless --editor --quit --path .` once.
- Windowed modes silently skip screenshots when run `--headless`; artifacts
  land in `%APPDATA%\Godot\app_userdata\ProceduralDungeonCrawler\`.
- `--quit-after=<s>` is honoured only by `--host`/`--client`. Every other mode
  owns its own exit — timeout from outside if you must bound it.
- `--devkit` as the mode arms the MCP server INSTEAD of the harness; beside a
  real mode (`-- --solo --devkit`) both run — harness drives, devkit observes.

## From inside a devkit session

If the godot-devkit MCP is up, prefer `run_smoke_mode {mode}` +
`smoke_status {job_id}` — same processes, verdict already parsed to JSON.

## The full gate

`tools/build.sh` = the five cheap headless modes + devkit-glob guard + export
+ artifact-exists check. It is the pre-handover gate, not the dev loop.
