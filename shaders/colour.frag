#version 460 core
#include <flutter/runtime_effect.glsl>

// The colours of a video. What becomes of each colour was worked out before, by
// ColourMaths, and lies in a table: a cube of shades of red, green and blue,
// cut into slices of blue beside each other. What depends on the place
// in the picture is done here.
precision highp float;

uniform vec2 uSize;       // set by the engine: size of the picture
uniform float uSharpness; // from 0 to 1, as the others are
uniform float uGlow;
uniform float uGrain;
uniform float uVignette;
uniform float uShades;    // how many of each colour the table has
uniform sampler2D uPicture;
uniform sampler2D uTable;

out vec4 fragColor;

const vec3 kLuma = vec3(0.2126, 0.7152, 0.0722);

float greatest(vec3 c) { return max(c.r, max(c.g, c.b)); }

vec3 slice(vec2 at, float blue) {
  return texture(uTable, vec2((at.x + blue * uShades + 0.5) / (uShades * uShades),
                              (at.y + 0.5) / uShades)).rgb;
}

vec3 lookUp(vec3 c) {
  vec3 at = clamp(c, 0.0, 1.0) * (uShades - 1.0);
  float blue = min(floor(at.b), uShades - 2.0);
  return mix(slice(at.rg, blue), slice(at.rg, blue + 1.0), at.b - blue);
}

// Nothing is beside a video that doesn't fill the screen, so there the colour
// in the middle has to do.
vec3 near(vec2 uv, vec3 middle) {
  vec4 found = texture(uPicture, clamp(uv, 0.0, 1.0));
  return found.a > 0.0 || greatest(found.rgb) > 0.0 ? found.rgb : middle;
}

float noise(vec2 at) {
  return fract(52.9829189 * fract(dot(at, vec2(0.06711056, 0.00583715))));
}

float chance(vec2 at, float seed) {
  vec3 p = fract(vec3(at.xyx) * 0.1031 + seed);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / uSize;
  vec4 source = texture(uPicture, uv);
  // Windows can't do with more than one way out of here.
  if (source.a <= 0.0 && greatest(source.rgb) <= 0.0) {
    fragColor = vec4(0.0);
  } else {
    // The player doesn't always say that its subtitles are solid. The picture
    // has nothing see-through in it, so what is there counts as it is.
    vec3 raw = source.rgb;
    vec3 c = raw;
    vec2 point = max(uSize.x, uSize.y) / 1600.0 / uSize;

    if (uSharpness > 0.0) {
      vec3 a = near(uv + point * vec2(1.0, 0.0), raw);
      vec3 b = near(uv - point * vec2(1.0, 0.0), raw);
      vec3 d = near(uv + point * vec2(0.0, 1.0), raw);
      vec3 e = near(uv - point * vec2(0.0, 1.0), raw);
      // Only the light, or edges would get colours of their own.
      float more = dot(raw - (a + b + d + e) * 0.25, kLuma) * uSharpness * 1.7;
      vec3 low = min(raw, min(min(a, b), min(d, e)));
      vec3 high = max(raw, max(max(a, b), max(d, e)));
      // Little further than what is there already, so that no line gets a halo.
      c = clamp(raw + more, low - 0.06, high + 0.06);
    }

    c = lookUp(c);

    if (uGlow > 0.0) {
      // Light that spreads from what is bright, gathered along a spiral.
      vec3 light = vec3(0.0);
      float turn = noise(floor(frag)) * 6.2832;
      float all = 0.0;
      for (int i = 0; i < 14; i++) {
        float far = sqrt((float(i) + 0.5) / 14.0);
        float angle = turn + float(i) * 2.39996;
        vec3 found = near(uv + point * 46.0 * far * vec2(cos(angle), sin(angle)), raw);
        float weight = 1.0 - 0.75 * far;
        light += found * found * weight;
        all += weight;
      }
      light = lookUp(sqrt(light / all));
      light *= smoothstep(0.25, 0.95, dot(light, kLuma)) * uGlow * 0.55;
      c = 1.0 - (1.0 - c) * (1.0 - light);
    }

    if (uVignette > 0.0) {
      vec2 away = (uv - 0.5) * vec2(1.0, 0.92);
      c *= 1.0 - uVignette * 0.75 * smoothstep(0.32, 0.78, length(away));
    }

    float bright = dot(c, kLuma);
    if (uGrain > 0.0) {
      // Moves with the picture: a few of its points say where the grain starts.
      float seed = fract(dot(texture(uPicture, vec2(0.31, 0.42)).rgb +
                             texture(uPicture, vec2(0.62, 0.57)).rgb +
                             texture(uPicture, vec2(0.48, 0.23)).rgb, vec3(7.13, 3.71, 5.37)));
      vec2 at = floor(frag / max(uSize.y / 720.0, 1.0));
      float grain = chance(at, seed) + chance(at + 71.0, seed) - 1.0;
      c += grain * uGrain * 0.17 * (0.35 + 2.6 * bright * (1.0 - bright));
    }

    // A little noise hides the steps between neighbouring shades.
    c += step(0.002, bright) * (noise(floor(frag)) - 0.5) / 255.0;
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0);
  }
}
