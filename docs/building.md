# Building and Handing It Over

How to turn the project into one file somebody else can double-click, and what to
tell them once you have.

```bash
tools/build.sh            # verify, then export Windows  -> Out/windows/TheDungeon.exe
tools/build.sh linux      # ...or Linux                  -> Out/linux/TheDungeon.x86_64
```

That is the whole of it once §1 is done once.

---

## 1. The one thing that has to be installed

**Export templates.** Godot ships the editor; the *runtime* your game is stapled
to is a separate ~1 GB download, and it has to match the editor version exactly
(4.7.1 here — a 4.7.0 template against a 4.7.1 editor is refused).

In the editor: **Editor → Manage Export Templates → Download and Install**.

There is no CLI for this and no way around it. `tools/build.sh` cannot do it for
you, and Godot's failure when they are missing is quiet — it exits *successfully*
and simply writes no file — which is why the script checks the artefact exists
rather than trusting the exit code.

**git-lfs**, if you are building from a fresh clone. All the vendored art is in
LFS (see `.gitattributes`), and a clone without it gets 130-byte pointer files
where the meshes should be. The build will "succeed" and the game will come up
with no art at all.

```bash
git lfs install && git lfs pull
```

---

## 2. What the presets say, and why

`export_presets.cfg` holds two, Windows and Linux, and both are release-shaped.
Three settings there are decisions rather than defaults:

| | |
|---|---|
| `binary_format/embed_pck=true` | One file. A `.exe` beside a `.pck` is two things to send and one thing to lose, and somebody who unzips only the executable gets a game that starts and then cannot find itself. |
| `debug/export_console_wrapper=0` | No console window behind the game. The wrapper is for reading `print()` on somebody else's machine, which is a debugging tool and not a shipping one. |
| `exclude_filter` | See §3. It is the difference between a 724 MB build and a 524 MB one. |

The script always uses `--export-release`, never `--export-debug`. A debug export
carries the remote debugger and spends its first seconds trying to reach an editor
that is not running.

**Godot rewrites this file** whenever the export dialog is opened, comments and
all. Check it after a round trip through the editor.

---

## 3. Why the build is big, and how to make it smaller

`assets/synty/` is five vendored packs and about 372 MB of source art. The game
**reaches 180 files of 4,549** — the rest is everything else in five commercial
packs, none of which the exporter can work out on its own.

It cannot work it out because almost no art in this game is a dependency of a
scene. Room art, character art and every interface sprite are *paths in a
catalog*, loaded by string at runtime (`RoomDef.art_path`, `Catalog.art_path`,
`UiSkin.every_path`). That is deliberate — it is what keeps the catalogs loadable
in a headless process with no renderer — and the price is that "export only what
is used" has nothing to follow.

So the exclusions are measured instead:

```bash
godot --headless --path . -- --deps
```

`--deps` walks out from every runtime-loaded root through
`ResourceLoader.get_dependencies()` and prints the directories in which **nothing
at all** is reached, largest first. Everything it lists is safe to paste into
`exclude_filter`; the current filter is exactly its top entries.

What is left is directories that hold both used and unused art — mostly
`polygon_dark_fantasy/Models` and `Textures`, where a handful of dressed props sit
among hundreds that are not. Trimming those means excluding individual files, and
a hand-written list of a few hundred filenames goes stale the first time a room is
redressed. If it matters, the honest fix is upstream: vendor less of each pack.

**Whatever you change here, verify it.** An over-eager filter produces a build
that starts fine and has holes in it:

```bash
godot --headless --path . --export-pack "Windows Desktop" Out/probe.pck
godot --headless --main-pack Out/probe.pck -- --art
```

`--art` loads every room's art scene and measures it against its tile, so a mesh
or texture the filter ate is a failure rather than a surprise.

---

## 4. What to tell whoever you send it to

Send the folder. One executable, no installer, no runtime to install.

- **Play Solo** — one human, every other seat an AI. Nothing touches the network.
- **Host a Table** — opens **port 7777**. Windows will ask about the firewall the
  first time; on the same LAN, allow it on private networks. Over the internet it
  needs a forwarded port, which is a router conversation and not a game one.
- **Join** — the host's address. `127.0.0.1` for a second copy on the same
  machine, which is also the easiest way to see multiplayer work at all.

The host arbitrates *and* plays — there is no separate server to run. Everyone
needs the same build: the simulation is replayed from broadcast facts rather than
snapshotted, so two different builds of the content will diverge rather than
disagree politely.

A seat that drops is taken over by an AI mid-match and the piece keeps its
character, its wounds and its satchel; rejoining takes an AI seat over. Nothing
has to be restarted.

---

## 5. Versioning

`application/file_version` and `product_version` in `export_presets.cfg`, both
`0.1.0.0`. They are what Windows shows in the file properties, and they are the
only place a build says which one it is — worth bumping when you hand over
something you might get a bug report about.
