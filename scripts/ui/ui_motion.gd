## How the interface moves, and the four shaders it moves with.
##
## Plain [RefCounted] used as a namespace, exactly like [UiSkin] — which owns
## what things LOOK like, where this owns what they DO. The split is worth
## keeping: a skin is swapped by an artist and motion is tuned by whoever is
## playing it, and they are almost never the same change.
##
## [b]Every effect here is one-shot and cleans up after itself.[/b] A sweep frees
## its own overlay, a pop leaves the control at exactly the scale it started at,
## and nothing is left running when it is done. The one exception is
## [method breathe], which loops on purpose and says so in its name.
##
## [b]Nothing here is required for the game to work.[/b] Every function tolerates
## a control that is not in the tree and does nothing — the headless harness
## builds and inspects HUD nodes without ever adding them to a viewport, and it
## must not have to know which calls are safe.
class_name UiMotion
extends RefCounted

const SHADER_CARD_REVEAL := "res://shaders/ui/card_reveal.gdshader"
const SHADER_EMBER := "res://shaders/ui/ember.gdshader"
const SHADER_SHEEN := "res://shaders/ui/sheen.gdshader"
const SHADER_DREAD := "res://shaders/ui/dread.gdshader"

## The house tempo. Everything is a multiple of these two, so "the UI feels
## sluggish" is one number rather than a hunt through thirty tween calls.
##
## SNAP is for anything answering a click — a player who has just pressed a button
## is waiting, and waiting is the one thing an interface must never make somebody
## do. DWELL is for anything that happened TO them, which they need time to read.
const SNAP := 0.12
const DWELL := 0.45

## How long a card takes to come out from under its veil. Longer than DWELL
## because it is the single most important thing on screen when it plays, and
## because the sweep IS the reveal — hurried, it reads as a flicker.
const REVEAL := 0.7


#region Shaders

static var _shaders: Dictionary[String, Shader] = {}


## A fresh [ShaderMaterial] on one of the shaders above.
##
## Fresh every time, never shared: uniforms are per-material, and two cards
## sharing one material would sweep as one card. The [Shader] itself IS shared —
## that is the expensive half, and it is immutable.
static func material(shader_path: String) -> ShaderMaterial:
	if not _shaders.has(shader_path):
		var loaded: Shader = null
		if ResourceLoader.exists(shader_path):
			loaded = ResourceLoader.load(shader_path) as Shader
		_shaders[shader_path] = loaded
	var shader: Shader = _shaders[shader_path]
	if shader == null:
		return null
	var made := ShaderMaterial.new()
	made.shader = shader
	return made


## A full-rect [ColorRect] over [param parent], carrying one of the shaders.
##
## Always [constant Control.MOUSE_FILTER_IGNORE]: an overlay that ate the click
## it was drawn to celebrate would be a very funny bug to find later. Returns null
## when the shader is missing, and every caller treats that as "no effect" rather
## than as a failure — see [UiSkin]'s note on the same decision.
static func overlay(parent: Control, shader_path: String) -> ColorRect:
	var made := material(shader_path)
	if made == null:
		return null
	var rect := ColorRect.new()
	rect.name = "Fx"
	rect.color = Color(1, 1, 1, 1)
	rect.material = made
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(rect)
	return rect

#endregion


#region One-shots

## A card comes out from under its veil, in the symbol's own colour.
##
## The veil is added on top, swept away, and freed. Freed rather than hidden
## because there is one of these per card drawn and a match draws a lot of cards —
## and because a spent effect left in the tree is an effect somebody will
## eventually re-trigger by accident.
static func reveal_card(card: Control, tint: Color) -> void:
	if not card.is_inside_tree():
		return
	var veil := overlay(card, SHADER_CARD_REVEAL)
	if veil == null:
		return
	veil.material.set_shader_parameter(&"tint", tint)
	veil.material.set_shader_parameter(&"progress", 0.0)
	var tween := card.create_tween()
	tween.tween_method(
		func(value: float) -> void:
			# The veil can outlive the tween by a frame if the card is freed
			# mid-reveal — which happens every time a turn ends on a drawn card.
			if is_instance_valid(veil):
				veil.material.set_shader_parameter(&"progress", value),
		0.0, 1.0, REVEAL).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func() -> void:
		if is_instance_valid(veil):
			veil.queue_free())


## One glint across a plate. For a button coming alive, a banner announcing a
## turn, or an action that has just become affordable.
static func sweep(control: Control, tint: Color = UiSkin.GILT, duration: float = DWELL) -> void:
	if not control.is_inside_tree():
		return
	var glint := overlay(control, SHADER_SHEEN)
	if glint == null:
		return
	glint.material.set_shader_parameter(&"tint", tint)
	var tween := control.create_tween()
	tween.tween_method(
		func(value: float) -> void:
			if is_instance_valid(glint):
				glint.material.set_shader_parameter(&"progress", value),
		0.0, 1.0, duration).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func() -> void:
		if is_instance_valid(glint):
			glint.queue_free())


## Grows into place from slightly small and transparent.
##
## The overshoot is the whole point: [constant Tween.TRANS_BACK] settles by coming
## back DOWN onto the final size, which is what makes a panel read as having been
## put there rather than having faded up. Pivot is set to the middle first, or it
## grows out of its top-left corner and reads as sliding.
static func pop_in(control: Control, from: float = 0.92, duration: float = DWELL * 0.6) -> void:
	if not control.is_inside_tree():
		return
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2(from, from)
	control.modulate.a = 0.0
	var tween := control.create_tween().set_parallel(true)
	tween.tween_property(control, "scale", Vector2.ONE, duration) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "modulate:a", 1.0, duration * 0.7)


## Slides in from one side, fading. [param from] is in pixels and signed: negative
## comes from the left or the top.
static func slide_in(control: Control, from: Vector2, duration: float = DWELL * 0.5) -> void:
	if not control.is_inside_tree():
		return
	var home := control.position
	control.position = home + from
	control.modulate.a = 0.0
	var tween := control.create_tween().set_parallel(true)
	tween.tween_property(control, "position", home, duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "modulate:a", 1.0, duration * 0.8)


## A colour punch that decays back to normal. For a number that just changed and
## has no room to move — a trait shifting, a satchel slot filling, the curse count
## going up.
static func flash(control: Control, tint: Color, duration: float = DWELL) -> void:
	if not control.is_inside_tree():
		return
	control.modulate = tint
	control.create_tween().tween_property(control, "modulate", Color.WHITE, duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)


## A short shudder. Reserved for damage and for the curse roll coming up short —
## if everything shakes, nothing is worth flinching at.
##
## [b]Rotation, not position, and that is not a style choice.[/b] A container
## OWNS its children's positions and re-sorts them whenever anything about the
## layout changes. A tween writing [member Control.position] captures a home
## coordinate at the moment it starts and writes it back afterwards — so a row
## that the container has legitimately moved in between snaps back to where it
## used to be and lands on top of its neighbour. Rotation is a property no
## container ever touches, so this is safe on a row inside a [VBoxContainer] and
## on a floating panel alike, which is the whole point of it living here.
static func shake(control: Control, degrees: float = 1.6, duration: float = 0.28) -> void:
	if not control.is_inside_tree():
		return
	control.pivot_offset = control.size * 0.5
	var tween := control.create_tween()
	# Decaying, and it finishes by returning to zero rather than to a remembered
	# angle — nothing else rotates a control, so zero is always where it belongs.
	var legs := 5
	for i in legs:
		var swing := deg_to_rad(degrees) * (1.0 - float(i) / float(legs)) \
			* (1.0 if i % 2 == 0 else -1.0)
		tween.tween_property(control, "rotation", swing, duration / float(legs)) \
			.set_trans(Tween.TRANS_SINE)
	tween.tween_property(control, "rotation", 0.0, duration / float(legs))


## Rolls a number up or down instead of cutting to it. [param format] gets the
## running value; scores and curse counts both go through this, because a number
## that changes without being seen to change is a number nobody notices changed.
static func count_to(label: Label, from: int, to: int, format: String = "%d",
		duration: float = DWELL) -> void:
	if not label.is_inside_tree() or from == to:
		label.text = format % to
		return
	label.create_tween().tween_method(
		func(value: float) -> void:
			if is_instance_valid(label):
				label.text = format % int(round(value)),
		float(from), float(to), duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

#endregion


#region Loops

## A slow pulse that does not stop. The ONE looping effect in the game, and it
## marks exactly one thing: that the seat being pulsed is the seat on the clock.
## Returns the tween so the caller can kill it — a turn ending has to be able to
## stop this, and nothing else should ever start it.
static func breathe(control: Control, low: float = 0.72, period: float = 1.6) -> Tween:
	if not control.is_inside_tree():
		return null
	var tween := control.create_tween().set_loops()
	tween.tween_property(control, "modulate:a", low, period * 0.5) \
		.set_trans(Tween.TRANS_SINE)
	tween.tween_property(control, "modulate:a", 1.0, period * 0.5) \
		.set_trans(Tween.TRANS_SINE)
	return tween

#endregion


#region Wiring

## Gives a button a glint when the pointer arrives on it.
##
## Connected once, at build time, and deliberately not through the theme: a theme
## can say what a hovered button LOOKS like but not that something should happen
## when it becomes one. Skipped for a disabled button, because lighting up
## something that cannot be pressed is a lie.
static func wire_hover(button: BaseButton, tint: Color = UiSkin.GILT) -> void:
	if button.mouse_entered.is_connected(_on_hover):
		return
	button.mouse_entered.connect(_on_hover.bind(button, tint))


static func _on_hover(button: BaseButton, tint: Color) -> void:
	if button.disabled:
		return
	sweep(button, tint, SNAP * 2.2)


## Every path this file names, for [code]--hud[/code] to walk. Same contract as
## [method UiSkin.every_path] and checked in the same pass.
static func every_path() -> PackedStringArray:
	return PackedStringArray([
		SHADER_CARD_REVEAL, SHADER_EMBER, SHADER_SHEEN, SHADER_DREAD,
	])


static func authoring_errors() -> Array[String]:
	var errors: Array[String] = []
	for path in every_path():
		if not ResourceLoader.exists(path):
			errors.append("no shader at %s" % path)
	return errors

#endregion
