// The colours of a video, drawn by the player before it adds the subtitles, so
// that those keep their own. The table that belongs to it is written behind it
// by lib/services/player/colour_steps.dart: what becomes of each colour, a cube
// of shades cut into slices of blue beside each other, and in one more row how
// strong each effect is.
//
// Part of Starumi, under the GPL-3.0. shaders/colour.frag does the same for
// the small pictures in the app, so what changes here has to change there.

//!DESC Starumi colours
//!HOOK OUTPUT
//!BIND HOOKED
//!BIND STARUMI_COLOURS

const vec3 kLuma = vec3(0.2126, 0.7152, 0.0722);

float shades() { return float(textureSize(STARUMI_COLOURS, 0).y) - 1.0; }

vec3 slice(vec2 at, float blue) {
	float n = shades();
	return texture(STARUMI_COLOURS, vec2((at.x + blue * n + 0.5) / (n * n), (at.y + 0.5) / (n + 1.0))).rgb;
}

vec3 look_up(vec3 c) {
	float n = shades();
	vec3 at = clamp(c, 0.0, 1.0) * (n - 1.0);
	float blue = min(floor(at.b), n - 2.0);
	return mix(slice(at.rg, blue), slice(at.rg, blue + 1.0), at.b - blue);
}

vec3 strength(float place) {
	float n = shades();
	return texture(STARUMI_COLOURS, vec2((place + 0.5) / (n * n), (n + 0.5) / (n + 1.0))).rgb;
}

float noise(vec2 at) {
	return fract(52.9829189 * fract(dot(at, vec2(0.06711056, 0.00583715))));
}

float chance(vec2 at, float seed) {
	vec3 p = fract(vec3(at.xyx) * 0.1031 + seed);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 near(vec2 at) { return HOOKED_tex(clamp(at, 0.0, 1.0)).rgb; }

vec4 hook() {
	vec3 first = strength(0.0);
	float sharpness = first.r, glow = first.g, grain = first.b;
	float vignette = strength(1.0).r;
	vec2 uv = HOOKED_pos;
	vec2 frag = floor(uv * HOOKED_size);
	vec2 point = max(HOOKED_size.x, HOOKED_size.y) / 1600.0 / HOOKED_size;
	vec3 raw = HOOKED_tex(uv).rgb;
	vec3 c = raw;

	if (sharpness > 0.0) {
		vec3 a = near(uv + point * vec2(1.0, 0.0));
		vec3 b = near(uv - point * vec2(1.0, 0.0));
		vec3 d = near(uv + point * vec2(0.0, 1.0));
		vec3 e = near(uv - point * vec2(0.0, 1.0));
		// Only the light, or edges would get colours of their own.
		float more = dot(raw - (a + b + d + e) * 0.25, kLuma) * sharpness * 1.7;
		vec3 low = min(raw, min(min(a, b), min(d, e)));
		vec3 high = max(raw, max(max(a, b), max(d, e)));
		// Little further than what is there already, so that no line gets a halo.
		c = clamp(raw + more, low - 0.06, high + 0.06);
	}

	c = look_up(c);

	if (glow > 0.0) {
		// Light that spreads from what is bright, gathered along a spiral.
		vec3 light = vec3(0.0);
		float turn = noise(frag) * 6.2832;
		float all_of_it = 0.0;
		for (int i = 0; i < 14; i++) {
			float far = sqrt((float(i) + 0.5) / 14.0);
			float angle = turn + float(i) * 2.39996;
			vec3 found = near(uv + point * 46.0 * far * vec2(cos(angle), sin(angle)));
			float weight = 1.0 - 0.75 * far;
			light += found * found * weight;
			all_of_it += weight;
		}
		light = look_up(sqrt(light / all_of_it));
		light *= smoothstep(0.25, 0.95, dot(light, kLuma)) * glow * 0.55;
		c = 1.0 - (1.0 - c) * (1.0 - light);
	}

	if (vignette > 0.0) {
		vec2 away = (uv - 0.5) * vec2(1.0, 0.92);
		c *= 1.0 - vignette * 0.75 * smoothstep(0.32, 0.78, length(away));
	}

	float bright = dot(c, kLuma);
	if (grain > 0.0) {
		// Moves with the picture: a few of its points say where the grain starts.
		float seed = fract(dot(near(vec2(0.31, 0.42)) + near(vec2(0.62, 0.57)) + near(vec2(0.48, 0.23)),
			vec3(7.13, 3.71, 5.37)));
		vec2 at = floor(frag / max(HOOKED_size.y / 720.0, 1.0));
		float grains = chance(at, seed) + chance(at + 71.0, seed) - 1.0;
		c += grains * grain * 0.17 * (0.35 + 2.6 * bright * (1.0 - bright));
	}

	// A little noise hides the steps between neighbouring shades.
	c += step(0.002, bright) * (noise(frag) - 0.5) / 255.0;
	return vec4(clamp(c, 0.0, 1.0), 1.0);
}

