# PDC section — the `match` toolset

This game is an authoritative listen-server tabletop crawler (see CLAUDE.md).
The devkit is a CLIENT of that authority: every mutation below rides the same
`request_*` funnel the HUD and the AI use, and the server may quietly refuse
an illegal intent — `submit_action` returning `submitted` only means "sent".
Always read `get_match_state` afterwards to see what actually happened.

## Driving a match

1. `start_solo_match {seats}` — from the main menu (phase MENU) only. Blocks
   until the match scene is running; AI plays every other seat.
2. `get_match_state` — phases, seats, board rooms + door graph, pawn
   positions/actions, and — when it is your turn — `legal.move_targets` and
   `legal.doors_here` (the same lists the AI is handed).
3. `submit_action {kind, args}`:
   - `move {room}` / `explore {door}` — one action each; explore steps you
     through the new door.
   - `pick_card {index}` — when `pending_pick_count > 0`; drawing HALTS the
     piece (that is the game's brake, not a bug).
   - `roll` / `curse_roll` — when `owed_roll_slot` / `owed_curse_slot` name
     your seat; the turn cannot end while dice are owed.
   - `use/give/drop/take {item...}` — satchel verbs; take costs an action.
   - `attack {foe}` — haunt-half only.
   - `choose {choice}` + `place` — room draft placement.
   - `ack_herald` — REQUIRED at each half's announcement or the table waits
     on you (up to HERALD_LIMIT).
   - `end_turn`.
4. `capture_viewport` after moves to see the board (windowed runs only).

## Pacing — why "nothing happened yet"

The server holds the whole table on purpose: TURN_BEAT before a turn's first
action, CARD_BEAT/AI_CARD_BEAT while a card is read, ROLL_BEAT between dice
and outcome. If state looks frozen, it is usually a beat, not a hang — poll
`get_match_state` again before assuming failure.

## What this toolset will not do

No direct state pokes: there is no "teleport pawn", no "set trait" — those
would bypass the one funnel and desync clients. If a check needs something
the funnel cannot express, that is a tool gap worth reporting, not a reason
to reach into internals.

## The CLI harness (separate from the devkit)

`smoke_test.gd` modes (`--solo --board --flow ...`, see CLAUDE.md §Verify)
remain the batch/CI path — exit code + `N FAILURES` lines. The devkit is the
interactive path beside it; in Phase 3 it grows `run_smoke_mode` to kick and
parse those from inside a session.
