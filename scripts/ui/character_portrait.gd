## A character's own model, looking at you from inside a frame.
##
## The lobby used to pick characters off a list of names. A name is not a
## character: eight of them read as eight rows, and the thing that makes somebody
## want The Bone Oracle rather than The Warden is what The Bone Oracle looks like.
## This is the same model that will be standing on the board, lit and idling.
##
## [b]It faces you, and it keeps facing you.[/b] See [constant FRONT] and
## [constant SWAY_DEGREES]: the model looks at the lens and sways about that
## rather than turning on a spit. Half of a full turntable is the back of
## somebody's head, and nobody picks a character by the back of their head.
##
## [b]Live, not a rendered picture.[/b] A [SubViewport] with the character's own
## art scene in it, running [PawnAnimation]'s idle — so a character added to the
## catalog turns up here with no extra art step, exactly as it turns up on the
## board. Pre-rendered portraits would be a second set of assets to keep in step
## with the first, and they would go stale the first time a model changed.
##
## Purely presentational, and safe with no art at all: a character whose scene is
## missing gets its initial on a plate, which is the same fallback [PawnView] makes
## on the board for the same reason.
class_name CharacterPortrait
extends SubViewportContainer

## Which way round the pivot has to be for the model to look at the camera.
##
## Nought, and it stays a named constant rather than being deleted, because it is
## the one line that would have to change if a pack were ever vendored that is not
## authored facing +Z. The camera below stands on +Z looking back down it, so a
## model that faces +Z — which is [PawnView]'s contract and what the pawn scenes
## deliver — is already looking at the lens.
const FRONT := 0.0

## The portrait does not turn all the way round.
##
## A full turntable spends half its time showing the back of somebody's head,
## which is exactly what a player is not choosing a character by. So it sways
## about [constant FRONT] instead — enough to read as alive and as a
## three-quarter view rather than a mugshot, never enough to turn away.
const SWAY_DEGREES := 26.0
const SWAY_SECONDS := 7.5

## Where the camera stands, framing a whole person from boots to crown.
##
## Godot's [member Camera3D.fov] is VERTICAL, so the visible height is
## [code]2 * distance * tan(fov / 2)[/code] — about 2.0 m here, centred at chest
## height. The margin over a 1.8 m character is deliberate: the packs are not all
## the same height and a portrait that crops the tallest one's head is a portrait
## that has to be re-tuned every time a model is added.
const EYE := Vector3(0.0, 1.05, 2.6)
const LOOK_AT := Vector3(0.0, 1.0, 0.0)
const FOV := 42.0

var character_id: StringName = &""

var _viewport: SubViewport = null
var _pivot: Node3D = null
var _art: Node3D = null
var _fallback: Label = null
## Seconds into the sway. Its own accumulator rather than engine time, so every
## character starts its sway from the same place — swapping characters must not
## drop the new one in halfway through a turn away from the camera.
var _swayed := 0.0


static func build(size: Vector2i = Vector2i(220, 300)) -> CharacterPortrait:
	var made := CharacterPortrait.new()
	made.name = "Portrait"
	made.custom_minimum_size = size
	made.stretch = true
	# The gallery's own button underneath takes the click; a viewport that grabbed
	# it would make the picture the one part of a character card you cannot click.
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made._build(size)
	return made


func _build(size: Vector2i) -> void:
	_viewport = SubViewport.new()
	_viewport.name = "Viewport"
	_viewport.size = size
	# Transparent, so the portrait sits IN its frame rather than in a grey box
	# inside its frame.
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.own_world_3d = true
	add_child(_viewport)

	var world := Node3D.new()
	world.name = "World"
	_viewport.add_child(world)

	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.fov = FOV
	camera.position = EYE
	camera.look_at_from_position(EYE, LOOK_AT, Vector3.UP)
	world.add_child(camera)

	# Two lights and no environment: a key from the front-left to give the model a
	# form, and a cold fill from behind to lift it off a transparent background.
	# An environment would need an ambient colour, and an ambient colour on a
	# transparent viewport washes the alpha out.
	var key := DirectionalLight3D.new()
	key.name = "Key"
	key.light_energy = 1.5
	key.light_color = Color(1.0, 0.95, 0.86)
	key.rotation = Vector3(deg_to_rad(-28.0), deg_to_rad(35.0), 0.0)
	world.add_child(key)

	var rim := DirectionalLight3D.new()
	rim.name = "Rim"
	rim.light_energy = 0.9
	rim.light_color = Color(0.55, 0.62, 0.92)
	rim.rotation = Vector3(deg_to_rad(-10.0), deg_to_rad(-150.0), 0.0)
	world.add_child(rim)

	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	world.add_child(_pivot)

	_fallback = Label.new()
	_fallback.name = "Fallback"
	_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fallback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fallback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fallback.add_theme_font_size_override(&"font_size", 96)
	_fallback.add_theme_color_override(&"font_color", UiSkin.INK_FAINT)
	_fallback.visible = false
	add_child(_fallback)


## Swaps in a character. Cheap to call repeatedly — the gallery calls it on every
## arrow press — because everything but the model itself is kept.
func show_character(p_character_id: StringName) -> void:
	if character_id == p_character_id and _art != null:
		return
	character_id = p_character_id
	_clear_art()

	var path := Catalog.art_path(character_id)
	var packed := ResourceLoader.load(path) as PackedScene if not path.is_empty() \
		and ResourceLoader.exists(path) else null
	if packed == null:
		_show_fallback()
		return
	var art := packed.instantiate()
	if not art is Node3D:
		art.free()
		_show_fallback()
		return

	_art = art as Node3D
	_art.name = "Art"
	_pivot.add_child(_art)
	# Attached to the ART rather than to the pivot: the pivot is what spins, and a
	# clip whose bone paths hang off a spinning node spins its own keyframes.
	PawnAnimation.attach(_art, _art)
	_fallback.visible = false
	# Reset, so a character swapped in arrives facing the lens rather than wherever
	# the previous one's sway had got to.
	_swayed = 0.0
	_pivot.rotation.y = FRONT


func _show_fallback() -> void:
	var shown := Catalog.display_name(character_id)
	# "The Bone Oracle" -> "B". The article is every character's first word and
	# would make all eight initials the same letter.
	var words := shown.split(" ", false)
	_fallback.text = (words[-1] as String).left(1) if not words.is_empty() else "?"
	_fallback.visible = true


func _clear_art() -> void:
	if _art != null:
		_art.queue_free()
		_art = null


func _process(delta: float) -> void:
	if _pivot == null or _art == null:
		return
	_swayed += delta
	# sin, so it starts at zero — dead centre, facing the lens — and eases at both
	# ends of the sway rather than reversing with a jolt.
	_pivot.rotation.y = FRONT + sin(TAU * _swayed / SWAY_SECONDS) * deg_to_rad(SWAY_DEGREES)
