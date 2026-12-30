// Part of Starumi, under the same licence as the app. The Anime4K files next to
// it have their own, in LICENSE.
//
// Finds out where there is something to draw. The large models of the level
// Quality change next to nothing in flat colour, which is most of an anime, so
// they leave it out. In the result, x is 1 for a square with an edge in it, and
// each quarter less is one square further away from one.
//
// y is how blurred the edges around there are. The Restore models make blurred
// lines firm, but draw rings around lines that are firm already. So they only
// work where there is something to restore, which is also less to do.

//!DESC Starumi edges
//!HOOK MAIN
//!BIND HOOKED
//!SAVE STARUMI_EDGES
//!WIDTH HOOKED.w 4 /
//!HEIGHT HOOKED.h 4 /
//!COMPONENTS 4
vec4 hook() {
	ivec2 last = ivec2(HOOKED_size) - 1;
	ivec2 from = ivec2(floor(HOOKED_pos * HOOKED_size / 4.0)) * 4;
	vec3 lo = vec3(1e3), hi = vec3(-1e3);
	float light[36];
	// One pixel into the next squares, so that no edge hides between two.
	for (int y = -1; y <= 4; y++) {
		for (int x = -1; x <= 4; x++) {
			vec3 c = texelFetch(HOOKED_raw, clamp(from + ivec2(x, y), ivec2(0), last), 0).rgb;
			lo = min(lo, c);
			hi = max(hi, c);
			light[(y + 1) * 6 + x + 1] = dot(c, vec3(0.299, 0.587, 0.114));
		}
	}
	vec3 d = (hi - lo) * HOOKED_mul;
	// The largest step between two neighbours. A firm edge takes one or two
	// steps from one side to the other, and a blurred one takes many.
	float step1 = 0.0, least = 1e3, most = -1e3;
	for (int i = 0; i < 36; i++) {
		least = min(least, light[i]);
		most = max(most, light[i]);
		if (i - (i / 6) * 6 < 5) step1 = max(step1, abs(light[i + 1] - light[i]));
		if (i < 30) step1 = max(step1, abs(light[i + 6] - light[i]));
	}
	float all = (most - least) * HOOKED_mul;
	float blur = 1.0 - smoothstep(0.46, 0.62, step1 * HOOKED_mul / max(all, 0.001));
	// Stands for itself only as much as there is of an edge.
	float weight = smoothstep(0.06, 0.25, all);
	return vec4(max(d.r, max(d.g, d.b)) > 0.04 ? 1.0 : 0.0, blur, weight, 1.0);
}

//!DESC Starumi edges, around them
//!HOOK MAIN
//!BIND STARUMI_EDGES
//!SAVE STARUMI_EDGES
//!WIDTH STARUMI_EDGES.w
//!HEIGHT STARUMI_EDGES.h
//!COMPONENTS 2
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
	// Lines are blurred together, so the squares around have a say as well.
	float sum = 0.0, all = 0.001;
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			vec2 at = texelFetch(STARUMI_EDGES_raw, clamp(here + ivec2(x, y), ivec2(0), last), 0).yz;
			sum += at.x * at.y;
			all += at.y;
		}
	}
	return vec4(found, sum / all, 0.0, 1.0);
}
