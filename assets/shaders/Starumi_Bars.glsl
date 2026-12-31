// The black bars of the cinema on a video that is less wide. They cover the
// picture, which keeps its size, and the player adds the subtitles after them.
//
// Part of Starumi, under the GPL-3.0. The shape is CinemaBars.shape in
// lib/services/player/cinema_bars.dart.

//!DESC Starumi cinema bars
//!HOOK OUTPUT
//!BIND HOOKED
vec4 hook() {
	float bar = 0.5 - 0.5 * HOOKED_size.x / HOOKED_size.y / 2.39;
	vec4 c = HOOKED_tex(HOOKED_pos);
	return HOOKED_pos.y < bar || HOOKED_pos.y > 1.0 - bar ? vec4(0.0, 0.0, 0.0, 1.0) : c;
}
