// Slow motes drifting up behind a card's text, in the card's own colour.
//
// Goes on a ColorRect BEHIND the card body. Purely atmospheric and deliberately
// almost invisible: the job is to stop a large dark rectangle reading as a large
// dark rectangle, not to be looked at. Anything here bright enough to notice is
// competing with the words, which are the point of the card.
//
// No texture and no noise image — the motes are a hashed lattice, so this file
// is the whole asset. Three layers at different speeds and sizes, because one
// layer of anything reads as a pattern the moment you look twice.
shader_type canvas_item;
render_mode blend_add;

uniform vec4 tint : source_color = vec4(0.86, 0.72, 0.38, 1.0);
// Scales everything. A curse card wants these barely there; an item card can
// afford to sparkle a little.
uniform float strength : hint_range(0.0, 1.0) = 0.35;
uniform float rise_speed = 0.04;

float hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

// One lattice of motes. `cells` is how many across the rect, `speed` how fast
// they drift up, `seed` keeps two layers from landing on the same lattice.
float layer(vec2 uv, float cells, float speed, float seed) {
	// Scroll the whole field upwards, then cut it into cells. Doing it in this
	// order means a mote leaves the top and re-enters the bottom for free.
	vec2 scrolled = vec2(uv.x, uv.y + TIME * speed + seed);
	vec2 grid = scrolled * cells;
	vec2 cell = floor(grid);
	vec2 within = fract(grid) - 0.5;

	// Where in its cell this mote sits, and how bright it is. Both hashed off the
	// cell so a mote is in the same place every time the field wraps past it.
	vec2 offset = vec2(hash(cell) - 0.5, hash(cell + 17.3) - 0.5) * 0.6;
	float bright = hash(cell + 91.7);
	// Two thirds of the cells hold nothing. A mote in every cell is a texture.
	bright = max(bright - 0.66, 0.0) * 3.0;

	float distance_to = length(within - offset);
	float mote = 1.0 - smoothstep(0.0, 0.16, distance_to);
	// Breathe, out of phase per cell, so the field never pulses as one thing.
	float pulse = 0.55 + 0.45 * sin(TIME * 1.3 + hash(cell + 5.1) * 6.28318);
	return mote * bright * pulse;
}

void fragment() {
	float motes =
		layer(UV, 9.0, rise_speed, 0.0) * 0.6 +
		layer(UV, 15.0, rise_speed * 1.7, 3.7) * 0.35 +
		layer(UV, 24.0, rise_speed * 2.6, 8.2) * 0.2;

	// Dimmed towards the top, where the title is. A mote behind a letterform is
	// the one place this effect can actually cost something.
	motes *= smoothstep(0.0, 0.55, UV.y);

	COLOR = vec4(tint.rgb, 1.0) * motes * strength;
}
