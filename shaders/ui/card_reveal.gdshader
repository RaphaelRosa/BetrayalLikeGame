// The veil a card comes out from under.
//
// Goes on a ColorRect covering the whole card, ON TOP of it, and is wiped away
// downwards by `progress` 0 -> 1. At 0 the card is completely hidden; at 1 this
// shader is drawing nothing at all and the node can be freed.
//
// WHY a shader and not just a fade: a card that fades in is a card that was
// always there and got brighter. A card that is UNCOVERED, with a hot edge
// running down it, is a card that has just been turned over — which is the thing
// that actually happened. The edge is the whole effect; the veil is only there
// to give it something to be an edge of.
//
// `tint` is the symbol's colour (see UiSkin.symbol_colour), so the edge that
// runs down a curse is red and the one down an item is green, and the table
// knows which of the three it is before the title is legible.
shader_type canvas_item;
render_mode blend_mix;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.86, 0.72, 0.38, 1.0);
uniform vec4 veil : source_color = vec4(0.04, 0.04, 0.05, 1.0);

// How much of the card's height the hot edge is spread over. Thin enough to read
// as an edge, wide enough not to alias into a flickering line on a small card.
const float EDGE = 0.09;

void fragment() {
	// The wipe runs from just above the top to just below the bottom, so the edge
	// is fully off the card at both ends rather than half-drawn on the first and
	// last frame of the tween.
	float front = mix(-EDGE, 1.0 + EDGE, progress);
	float below = UV.y - front;

	// Everything under the front is still covered. smoothstep rather than step:
	// a hard boundary crawls up the card one pixel row at a time and reads as
	// tearing.
	float covered = smoothstep(-0.004, 0.004, below);

	// The edge itself: brightest exactly at the front, gone within EDGE either
	// side. Squared so the falloff is a glow rather than a ramp.
	float glow = 1.0 - clamp(abs(below) / EDGE, 0.0, 1.0);
	glow *= glow;

	vec3 rgb = mix(tint.rgb * 1.6, veil.rgb, covered * (1.0 - glow));
	float alpha = clamp(covered + glow, 0.0, 1.0);

	// Fully transparent once the wipe is past the bottom, whatever the arithmetic
	// above rounded to — a veil that lingers at alpha 0.01 still eats clicks.
	alpha *= step(progress, 0.999);
	COLOR = vec4(rgb, alpha);
}
