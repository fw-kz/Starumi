// Part of Starumi, under the same licence as the app. The Anime4K files next to
// it have their own, in LICENSE.
//
// The last step of the level Ultra. As Starumi_Finish.glsl, but for a model that
// has drawn details of its own, such as the grain of wood and single hairs. It
// leaves them in, and only takes for a line what is clearly one.

//!DESC Starumi size of the screen
//!HOOK MAIN
//!BIND HOOKED
//!WIDTH OUTPUT.w
//!HEIGHT OUTPUT.h
//!WHEN HOOKED.w OUTPUT.w = ! HOOKED.h OUTPUT.h = ! +
// A sharp resize that adds no halos.
float weight(float x) {
	const float a = -0.65;
	x = abs(x);
	if (x < 1.0) return ((a + 2.0) * x - (a + 3.0)) * x * x + 1.0;
	if (x < 2.0) return ((a * x - 5.0 * a) * x + 8.0 * a) * x - 4.0 * a;
	return 0.0;
}
vec4 hook() {
	vec2 p = HOOKED_pos * HOOKED_size - 0.5;
	vec2 f = fract(p);
	vec2 base = (floor(p) + 0.5) * HOOKED_pt;
	vec3 sum = vec3(0.0), lo = vec3(1e3), hi = vec3(-1e3);
	float all = 0.0;
	for (int y = -1; y <= 2; y++) {
		float wy = weight(float(y) - f.y);
		for (int x = -1; x <= 2; x++) {
			vec3 c = HOOKED_tex(base + vec2(float(x), float(y)) * HOOKED_pt).rgb;
			float w = wy * weight(float(x) - f.x);
			sum += c * w;
			all += w;
			if (x >= 0 && x <= 1 && y >= 0 && y <= 1) {
				lo = min(lo, c);
				hi = max(hi, c);
			}
		}
	}
	return vec4(clamp(sum / all, lo, hi), 1.0);
}

//!DESC Starumi specks 1
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
// The model also draws the noise of strong compression finely: as specks beside
// the lines. A speck stands alone, while a line goes on at least to two sides.
// What is far brighter or darker stays, since that may be a star.
vec4 hook() {
	float s = clamp(HOOKED_size.y / NATIVE_size.y, 1.0, 3.0);
	vec3 here = HOOKED_tex(HOOKED_pos).rgb;
	vec3 lo = vec3(1e3), hi = vec3(-1e3);
	for (int i = 0; i < 12; i++) {
		float angle = float(i) * 0.523599;
		vec3 c = HOOKED_tex(HOOKED_pos + vec2(cos(angle), sin(angle)) * s * 1.3 * HOOKED_pt).rgb;
		lo = min(lo, c);
		hi = max(hi, c);
	}
	vec3 to = clamp(here, lo, hi);
	float far = distance(to, here);
	return vec4(mix(to, here, smoothstep(0.3, 0.6, far)), 1.0);
}

//!DESC Starumi specks 2
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
// The model also draws the noise of strong compression finely: as specks beside
// the lines. A speck stands alone, while a line goes on at least to two sides.
// What is far brighter or darker stays, since that may be a star.
vec4 hook() {
	float s = clamp(HOOKED_size.y / NATIVE_size.y, 1.0, 3.0);
	vec3 here = HOOKED_tex(HOOKED_pos).rgb;
	vec3 lo = vec3(1e3), hi = vec3(-1e3);
	for (int i = 0; i < 12; i++) {
		float angle = float(i) * 0.523599;
		vec3 c = HOOKED_tex(HOOKED_pos + vec2(cos(angle), sin(angle)) * s * 0.7 * HOOKED_pt).rgb;
		lo = min(lo, c);
		hi = max(hi, c);
	}
	vec3 to = clamp(here, lo, hi);
	float far = distance(to, here);
	return vec4(mix(to, here, smoothstep(0.3, 0.6, far)), 1.0);
}

//!DESC Starumi detailed outlines, flat colour
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
// Evens out what is nearly the same colour, so that skin, hair and sky are as
// smooth as if they had just been painted. What differs more is a line or a
// shape, and stays.
vec4 hook() {
	float s = max(1.0, HOOKED_size.y / NATIVE_size.y);
	vec3 here = HOOKED_tex(HOOKED_pos).rgb;
	vec3 sum = here;
	float all = 1.0;
	for (int i = 0; i < 14; i++) {
		float reach = 1.0 + float(i) * 0.36;
		float angle = float(i) * 2.39996;
		vec2 o = vec2(cos(angle), sin(angle)) * reach * s * HOOKED_pt;
		// Opposite ones together, or soft shading would turn into steps.
		vec3 mid = 0.5 * (HOOKED_tex(HOOKED_pos + o).rgb + HOOKED_tex(HOOKED_pos - o).rgb);
		vec3 d = mid - here;
		float w = 2.0 * exp(-dot(d, d) / 0.0011);
		sum += mid * w;
		all += w;
	}
	return vec4(sum / all, 1.0);
}

//!DESC Starumi detailed outlines, brightness
//!HOOK MAIN
//!BIND HOOKED
//!SAVE STARUMI_LIGHT
//!COMPONENTS 1
vec4 hook() {
	return vec4(dot(HOOKED_tex(HOOKED_pos).rgb, vec3(0.299, 0.587, 0.114)), 0.0, 0.0, 1.0);
}

//!DESC Starumi detailed outlines, blur across
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
//!BIND STARUMI_LIGHT
//!SAVE STARUMI_BLUR
//!COMPONENTS 2
// x takes the finest grain away, y is wide enough to compare an edge with.
vec4 hook() {
	float s = max(1.0, HOOKED_size.y / NATIVE_size.y);
	if (NATIVE_size.x * NATIVE_size.y > 1100000.0 && s > 1.5) s *= 1.3; // Videos in 1080p are rarely as sharp as that.
	vec2 sum = vec2(STARUMI_LIGHT_tex(HOOKED_pos).x);
	vec2 all = vec2(1.0);
	for (int i = 1; i <= 6; i++) {
		float d = float(i);
		vec2 o = vec2(d * HOOKED_pt.x, 0.0);
		vec2 w = exp(-d * d / (2.0 * s * s * vec2(0.09, 0.55)));
		sum += (vec2(STARUMI_LIGHT_tex(HOOKED_pos + o).x) + vec2(STARUMI_LIGHT_tex(HOOKED_pos - o).x)) * w;
		all += 2.0 * w;
	}
	return vec4(sum / all, 0.0, 1.0);
}

//!DESC Starumi detailed outlines, blur down
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
//!BIND STARUMI_BLUR
//!SAVE STARUMI_BLUR
//!COMPONENTS 2
// x takes the finest grain away, y is wide enough to compare an edge with.
vec4 hook() {
	float s = max(1.0, HOOKED_size.y / NATIVE_size.y);
	if (NATIVE_size.x * NATIVE_size.y > 1100000.0 && s > 1.5) s *= 1.3; // Videos in 1080p are rarely as sharp as that.
	vec2 sum = STARUMI_BLUR_tex(HOOKED_pos).xy;
	vec2 all = vec2(1.0);
	for (int i = 1; i <= 6; i++) {
		float d = float(i);
		vec2 o = vec2(0.0, d * HOOKED_pt.y);
		vec2 w = exp(-d * d / (2.0 * s * s * vec2(0.09, 0.55)));
		sum += (STARUMI_BLUR_tex(HOOKED_pos + o).xy + STARUMI_BLUR_tex(HOOKED_pos - o).xy) * w;
		all += 2.0 * w;
	}
	return vec4(sum / all, 0.0, 1.0);
}

//!DESC Starumi detailed outlines
//!HOOK MAIN
//!BIND HOOKED
//!BIND NATIVE
//!BIND STARUMI_LIGHT
//!BIND STARUMI_BLUR
vec4 hook() {
	float s = max(1.0, HOOKED_size.y / NATIVE_size.y);
	if (NATIVE_size.x * NATIVE_size.y > 1100000.0 && s > 1.5) s *= 1.3; // Videos in 1080p are rarely as sharp as that.
	vec3 c = HOOKED_tex(HOOKED_pos).rgb;
	float light = STARUMI_LIGHT_tex(HOOKED_pos).x;
	vec2 blur = STARUMI_BLUR_tex(HOOKED_pos).xy;
	float lo = light, hi = light, line = 0.0, crest = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 dir = i == 0 ? vec2(1.0, 0.0) : i == 1 ? vec2(0.0, 1.0) : i == 2 ? vec2(0.7071, 0.7071) : vec2(0.7071, -0.7071);
		vec2 o = dir * s * HOOKED_pt;
		float p1 = STARUMI_BLUR_tex(HOOKED_pos + o * 0.75).x;
		float q1 = STARUMI_BLUR_tex(HOOKED_pos - o * 0.75).x;
		float p2 = STARUMI_BLUR_tex(HOOKED_pos + o * 1.6).x;
		float q2 = STARUMI_BLUR_tex(HOOKED_pos - o * 1.6).x;
		lo = min(lo, min(p1, q1));
		hi = max(hi, max(p1, q1));
		// An outline is darker than both of its sides. When one side is far
		// brighter than the other, it is the rim of a bright shape such as a
		// flame, which must not get a dark line around it.
		float p = max(p1, p2), q = max(q1, q2);
		float depth = min(p, q) - blur.x;
		line = max(line, depth * smoothstep(0.12, 0.35, depth / (abs(p - q) + 0.03)));
		crest = max(crest, blur.x - max(min(p1, p2), min(q1, q2)));
	}

	// Steeper edges, but never past what lies on either side of them.
	float fine = light - blur.y;
	fine *= smoothstep(0.003, 0.02, abs(fine));
	float to = clamp(light + fine * 4.6, lo - 0.03, hi + 0.035);
	line *= smoothstep(0.014, 0.06, line);
	crest *= smoothstep(0.02, 0.08, crest);
	to = clamp(max(to - line * 1.7, light * 0.28) + crest * 0.6, 0.0, 1.0);

	// Shapes stand out from what is around them, near and further away. Flat
	// colour stays flat, since there is nothing to stand out from.
	// No single point counts for much, or each line would have an echo.
	float shape = 0.0;
	for (int i = 0; i < 16; i++) {
		float reach = 2.5 + float(i) * 0.95;
		float angle = float(i) * 2.39996;
		// Not wider for a small video, or things would get a dark glow around them.
		vec2 o = vec2(cos(angle), sin(angle)) * reach * min(s, 1.4) * HOOKED_pt;
		shape += clamp(blur.y - STARUMI_BLUR_tex(HOOKED_pos + o).y, -0.11, 0.11);
	}
	shape *= 1.15 / 16.0;
	// Dark places show it most, and need it least.
	if (shape < 0.0) shape *= smoothstep(0.05, 0.6, blur.y);
	// Bright things may only get a little brighter, or white would run out.
	to = clamp(to + shape * (shape > 0.0 ? 1.0 - 0.6 * to : 1.0), 0.0, 1.0);

	// Halfway between adding light and multiplying it, so that coloured lines
	// turn neither grey nor garish.
	c = light > 0.004 ? mix(c + to - light, c * (to / light), 0.5) : c;

	// Lines and shapes that were pressed together have lost some of their colour.
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = max(grey + (c - grey) * 1.1, 0.0);

	// A little noise hides the steps between neighbouring shades.
	vec2 pixel = floor(HOOKED_pos * HOOKED_size);
	float grain = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5;
	return vec4(clamp(c + grain / 255.0, 0.0, 1.0), 1.0);
}
