#!/usr/bin/env bash
#
# Builds something you can hand to somebody. See docs/building.md.
#
#   tools/build.sh                 # verify, then export Windows
#   tools/build.sh linux           # ...or Linux
#   tools/build.sh windows --fast  # skip the checks (know why you are doing this)
#
# THE CHECKS RUN FIRST AND A FAILURE STOPS THE BUILD. That is the whole point of
# this script existing rather than a line in a README: an export is the one moment
# a mistake stops being yours and becomes somebody else's, and the harness already
# knows how to find most of them. `--fast` is there for the third rebuild in a row
# while chasing a packaging problem, and for nothing else.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Godot itself. An env var first, because where this lives is a property of the
# machine and not of the project.
GODOT="${GODOT:-E:/sw/Godot/Godot_v4.7.1-stable_win64_console.exe}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ ! -x "$GODOT" ]; then
	echo "error: no Godot at '$GODOT'." >&2
	echo "       Set GODOT to your 4.7 binary, e.g. GODOT=/path/to/godot tools/build.sh" >&2
	exit 1
fi

TARGET="${1:-windows}"
shift || true
FAST=""
for arg in "$@"; do
	[ "$arg" = "--fast" ] && FAST=1
done

case "$TARGET" in
	windows) PRESET="Windows Desktop"; ARTEFACT="Out/windows/TheDungeon.exe" ;;
	linux)   PRESET="Linux";           ARTEFACT="Out/linux/TheDungeon.x86_64" ;;
	*) echo "error: unknown target '$TARGET'. Use 'windows' or 'linux'." >&2; exit 1 ;;
esac

say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
# 1. Verify.
#
# Only the headless modes. The windowed ones (--ui, --hud, --pawns) need a real
# rendering device and play out most of a match apiece, which is minutes rather
# than seconds — run those yourself before a build that matters. See CLAUDE.md.
# ---------------------------------------------------------------------------
if [ -z "$FAST" ]; then
	say "Verifying"
	for mode in --board --art --items --dice --events; do
		printf '   %-10s ' "$mode"
		if out=$("$GODOT" --headless --path . -- "$mode" 2>&1); then
			if echo "$out" | grep -qiE '[0-9]+ FAILURES'; then
				echo "FAILED"
				echo "$out" | grep -iE 'FAIL' >&2
				exit 1
			fi
			echo "ok"
		else
			echo "FAILED to run"
			echo "$out" | tail -20 >&2
			exit 1
		fi
	done
else
	say "Verifying — SKIPPED (--fast)"
fi

# ---------------------------------------------------------------------------
# 2. Export.
#
# `--export-release`, never `--export-debug`: a debug export carries the remote
# debugger and will sit there at startup trying to phone home to an editor that
# is not running on somebody else's machine.
# ---------------------------------------------------------------------------
say "Exporting $PRESET"
# The editor rewrites export_presets.cfg on every dialog round-trip, and the
# devkit exclusion globs are hand-written — losing them ships the MCP server
# to players. Refuse to export without them.
if ! grep -q 'addons/godot_devkit' export_presets.cfg; then
	echo "error: export_presets.cfg lost the devkit exclude globs" >&2
	echo "       (addons/godot_devkit/*, scripts/dev/devkit_tools/*)." >&2
	echo "       The editor rewrote the file; add them back to exclude_filter." >&2
	exit 1
fi
mkdir -p "$(dirname "$ARTEFACT")"
rm -f "$ARTEFACT"
if ! out=$("$GODOT" --headless --path . --export-release "$PRESET" "$PWD/$ARTEFACT" 2>&1); then
	echo "$out" | tail -30 >&2
	echo >&2
	echo "error: the export failed. If it says 'no export template found', that is" >&2
	echo "       the one thing this script cannot do for you — see docs/building.md." >&2
	exit 1
fi
# Godot exits 0 on a missing template and simply writes nothing, so the artefact
# existing is the only honest test that this worked.
if [ ! -f "$ARTEFACT" ]; then
	echo "$out" | grep -iE 'template|error' >&2 || true
	echo >&2
	echo "error: the export produced no file. Almost always a missing export" >&2
	echo "       template — see docs/building.md §1." >&2
	exit 1
fi

say "Built"
ls -lh "$ARTEFACT" | awk '{ printf "   %s  %s\n", $5, $9 }'
echo
echo "   Hand over the whole of $(dirname "$ARTEFACT")/ — one file, no install."
echo "   docs/building.md §4 is what to tell whoever you send it to."
