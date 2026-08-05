// The dark closing in at the edges of the screen.
//
// Goes on a full-screen ColorRect UNDER whatever is being shown over the board —
// a card, the character sheet, the character gallery. It does two jobs at once:
// it pushes the board back so the thing in front of it reads as in front, and it
// is the one place in the interface that says how far the dungeon has got.
//
// `dread` is CurseTrack.drawn / CurseCatalog.size(), 0 -> 1 across a whole match.
// At 0 this is a plain grey vignette. By 1 it has crept inwards, gone the colour
// of the curses that did it, and it breathes. Nothing about the rules reads this;
// it is the same number the header counts, said in a way you cannot count.
shader_type canvas_item;
render_mode blend_mix;

uniform float dread : hint_range(0.0, 1.0) = 0.0;
// How dark the middle gets. The card on top has to win, but the board underneath
// has to stay legible — a seat watching somebody else's turn is still watching.
uniform float centre_dim : hint_range(0.0, 1.0) = 0.45;
uniform vec4 shade : source_color = vec4(0.02, 0.02, 0.03, 1.0);
uniform vec4 dread_tint : source_color = vec4(0.62, 0.44, 0.82, 1.0);

void fragment() {
	// Distance from the middle, in units where the corner is about 1. Squared
	// distance rather than length(): the falloff wants to be gentle in the middle
	// and steep at the edge, and that IS the squared curve.
	vec2 from_centre = (UV - 0.5) * 2.0;
	float radius = dot(from_centre, from_centre) * 0.5;

	// Breathing, slower and deeper as the dread rises. Multiplied by `dread` so a
	// match nobody has cursed yet holds perfectly still — a vignette that pulses
	// from the first turn has nothing left to do on the twelfth curse.
	float breath = sin(TIME * (0.7 + dread * 0.8)) * 0.5 + 0.5;
	float reach = mix(1.15, 0.42, dread) - breath * 0.06 * dread;

	float vignette = smoothstep(reach * 0.25, reach, radius);
	float alpha = clamp(centre_dim + vignette * (1.0 - centre_dim), 0.0, 1.0);

	// The colour creeps in at the edge first, which is where the vignette is, so
	// the dungeon's colour arrives from outside rather than washing over the
	// middle of the screen.
	vec3 rgb = mix(shade.rgb, dread_tint.rgb * 0.35, dread * vignette);
	COLOR = vec4(rgb, alpha);
}
