// A band of light swept across a plate.
//
// Goes on a ColorRect laid over a button or a banner. Driven by `progress`, which
// something else tweens 0 -> 1: a hover, a turn beginning, an action becoming
// affordable. Nothing here animates on its own, on purpose — a HUD where several
// things shine on their own timers is a HUD where none of them mean anything.
//
// `angle` is why it is not a wipe. A highlight travelling straight across a plate
// reads as a loading bar; one raked over reads as light moving across metal,
// which is what the plate is.
shader_type canvas_item;
render_mode blend_add;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 0.94, 0.80, 1.0);
uniform float angle : hint_range(-1.5, 1.5) = 0.55;
uniform float width : hint_range(0.02, 0.6) = 0.22;
uniform float strength : hint_range(0.0, 2.0) = 0.7;

void fragment() {
	// Rake the coordinate the band is measured along. UV.y is scaled down first
	// because a control is usually far wider than it is tall, and an unscaled
	// diagonal on a 6:1 button is indistinguishable from a vertical one.
	float along = UV.x + (UV.y - 0.5) * angle * 0.35;

	// Travel from fully off one end to fully off the other, so the band is never
	// parked half-on at either end of the tween.
	float centre = mix(-width, 1.0 + width, progress);
	float band = 1.0 - clamp(abs(along - centre) / width, 0.0, 1.0);
	// Cubed: a linear band is a stripe, a cubed one is a glint.
	band = band * band * band;

	COLOR = vec4(tint.rgb, 1.0) * band * strength * tint.a;
}
