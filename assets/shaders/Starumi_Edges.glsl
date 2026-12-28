// Part of Starumi, under the same licence as the app. The Anime4K files next to
// it have their own, in LICENSE.
//
// Finds out where there is something to draw. The large models of the level
// Quality change next to nothing in flat colour, which is most of an anime, so
// they leave it out. In the result, 1 is a square with an edge in it, and each
// quarter less is one square further away from one.

//!DESC Starumi edges
//!HOOK MAIN
//!BIND HOOKED
//!SAVE STARUMI_EDGES
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 1
vec4 hook() {
	ivec2 last = ivec2(HOOKED_size) - 1;
	ivec2 from = ivec2(floor(HOOKED_pos * HOOKED_size / 4.0)) * 4;
	vec3 lo = vec3(1e3), hi = vec3(-1e3);
	// One pixel into the next squares, so that no edge hides between two.
	for (int y = -1; y <= 4; y++) {
		for (int x = -1; x <= 4; x++) {
			vec3 c = texelFetch(HOOKED_raw, clamp(from + ivec2(x, y), ivec2(0), last), 0).rgb;
			lo = min(lo, c);
			hi = max(hi, c);
		}
	}
	vec3 d = (hi - lo) * HOOKED_mul;
	return vec4(max(d.r, max(d.g, d.b)) > 0.04 ? 1.0 : 0.0, 0.0, 0.0, 1.0);
}

//!DESC Starumi edges, around them
//!HOOK MAIN
//!BIND STARUMI_EDGES
//!SAVE STARUMI_EDGES
//!WIDTH STARUMI_EDGES.w
//!HEIGHT STARUMI_EDGES.h
//!COMPONENTS 1
vec4 hook() {
	ivec2 last = ivec2(STARUMI_EDGES_size) - 1;
	ivec2 here = ivec2(STARUMI_EDGES_pos * STARUMI_EDGES_size);
	float found = texelFetch(STARUMI_EDGES_raw, here, 0).x;
	for (int far = 1; far <= 3 && found < 0.1; far++) {
		for (int i = -far; i <= far; i++) {
			float a = texelFetch(STARUMI_EDGES_raw, clamp(here + ivec2(i, far), ivec2(0), last), 0).x;
			float b = texelFetch(STARUMI_EDGES_raw, clamp(here + ivec2(i, -far), ivec2(0), last), 0).x;
			float c = texelFetch(STARUMI_EDGES_raw, clamp(here + ivec2(far, i), ivec2(0), last), 0).x;
			float d = texelFetch(STARUMI_EDGES_raw, clamp(here + ivec2(-far, i), ivec2(0), last), 0).x;
			if (max(max(a, b), max(c, d)) > 0.5) found = 1.0 - 0.25 * float(far);
		}
	}
	return vec4(found, 0.0, 0.0, 1.0);
}
