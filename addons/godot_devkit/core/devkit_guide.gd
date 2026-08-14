extends RefCounted
## get_usage_guide's backing store: the addon's generic AGENT_GUIDE.md plus
## whatever the project lists in the `devkit/guide_paths` setting, concatenated
## and read off disk on every call — the guide is editable without a restart,
## and one document serves both the tool and the humans (Raptor parity).

const ADDON_GUIDE := "res://addons/godot_devkit/AGENT_GUIDE.md"
const GUIDE_PATHS_SETTING := "devkit/guide_paths"


static func read_guide() -> String:
	var parts: Array[String] = []
	var paths: Array = [ADDON_GUIDE]
	var extra: Variant = ProjectSettings.get_setting(GUIDE_PATHS_SETTING, PackedStringArray())
	for p in extra:
		paths.append(String(p))
	for path in paths:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			parts.append("(guide file missing: %s)" % path)
			continue
		parts.append(file.get_as_text())
	return "\n\n---\n\n".join(parts)
