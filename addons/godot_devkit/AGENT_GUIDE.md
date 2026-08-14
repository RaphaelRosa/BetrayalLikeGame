# godot_devkit — agent guide

An MCP server running INSIDE a Godot game process. You are talking to a live
(or headless) run of the game, not to the editor and not to static files.

## The loop

1. The game must be running with the devkit armed. From a shell:
   `$GODOT --path . -- --devkit` (windowed) or add `--headless` for a run with
   no framebuffer (visual tools then return a structured error).
2. `doctor` — is anything listening, which scene, how many tools, paused?
3. `list_toolsets` → `describe_toolset {toolset}` — the full catalogs.
   `tools/list` advertises only this Core set on purpose (context economy);
   `tools/call` accepts every registered tool by name regardless.
4. Work. Check `isError` on every result before building on it.

If the bridge answers "-32001 not reachable": the game is not up (or died).
Launch it; the next call goes through — the transport is stateless, nothing
needs restarting on your side.

## Ground rules

- **Read state through the query tools; mutate through the game's own intent
  tools** (this project's `submit_action`-style wrappers). Never assume a
  submitted intent succeeded — the server validates; read the state back.
- **One instance per port**, 3981 by default, +1..+3 when several run
  (multirun). `doctor.instances` lists every live devkit process.
- Artifacts (captures, recordings) land under `user://devkit/` and tools
  return ABSOLUTE paths — read files from disk instead of asking for pixels
  inline.
- Timeouts: a tool has ~30s. Long operations are kick+poll pairs by design.

## Toolsets shipped by the addon

- `core` — doctor, get_usage_guide, list/describe_toolset, get_scene_tree,
  get_node_properties.
- `visual` — capture_viewport (settle_frames, PNG on disk, absolute path).

Everything else is registered by the host project — its section follows below
when the project ships one (project guides are concatenated after this file).
