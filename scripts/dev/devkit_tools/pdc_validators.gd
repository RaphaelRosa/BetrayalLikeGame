extends RefCounted
## PDC validators: thin adapters over the check surfaces the game already
## authors — the catalogs' validation_errors() and the UI classes'
## authoring_errors(). smoke_test keeps calling the originals directly; these
## are a SECOND consumer of the same functions, zero refactor. Registered
## through devkit/registration_scripts like every other project-specific piece.

const DevkitValidator := preload("res://addons/godot_devkit/validator/devkit_validator.gd")

## name -> [script path (for the report), callable returning Array[String]]
## Catalog is the autoload instance; the rest are static.
static func _surfaces() -> Array:
	return [
		["characters", "res://scripts/data/character_catalog.gd", func() -> Array: return Catalog.validation_errors()],
		["rooms", "res://scripts/board/room_catalog.gd", func() -> Array: return RoomCatalog.validation_errors()],
		["items", "res://scripts/items/item_catalog.gd", func() -> Array: return ItemCatalog.validation_errors()],
		["events", "res://scripts/events/event_catalog.gd", func() -> Array: return EventCatalog.validation_errors()],
		["curses", "res://scripts/events/curse_catalog.gd", func() -> Array: return CurseCatalog.validation_errors()],
		["haunts", "res://scripts/haunt/haunt_catalog.gd", func() -> Array: return HauntCatalog.validation_errors()],
		["foes", "res://scripts/haunt/foe_catalog.gd", func() -> Array: return FoeCatalog.validation_errors()],
		["ui_skin", "res://scripts/ui/ui_skin.gd", func() -> Array: return UiSkin.authoring_errors()],
		["ui_motion", "res://scripts/ui/ui_motion.gd", func() -> Array: return UiMotion.authoring_errors()],
		["card_view", "res://scripts/ui/card_view.gd", func() -> Array: return CardView.authoring_errors()],
		["turn_banner", "res://scripts/ui/turn_banner.gd", func() -> Array: return TurnBanner.authoring_errors()],
		["phase_herald", "res://scripts/ui/phase_herald.gd", func() -> Array: return PhaseHerald.authoring_errors()],
		["curse_roll", "res://scripts/ui/curse_roll.gd", func() -> Array: return CurseRoll.authoring_errors()],
		["hud_stage", "res://scripts/ui/hud_stage.gd", func() -> Array: return HudStage.authoring_errors()],
	]


static func register(_registry: RefCounted, runtime: Node) -> void:
	for surface in _surfaces():
		runtime.validators.register(_make_validator(String(surface[0]), String(surface[1]), surface[2]))


static func _make_validator(name: String, script_path: String, check: Callable) -> RefCounted:
	var validator: RefCounted = DevkitValidator.new()
	# Per-instance overrides via script-less composition would need a subclass
	# per surface; a tiny generated script keeps them data-driven instead.
	validator.set_script(load("res://scripts/dev/devkit_tools/pdc_validator_adapter.gd"))
	validator.setup(name, script_path, check)
	return validator
