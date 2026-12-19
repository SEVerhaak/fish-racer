// Low-poly fish: swimming motion and procedural markings.
//
// MOTION. A sine wave travels from nose to tail and pushes vertices
// sideways. The head barely moves and the tail swings the most. Fish meshes
// point down -Z, with the nose at z = -body_length / 2 (see FishMeshBuilder).
// The script advances swim_phase itself, so changing the beat speed never
// makes the animation jump.
//
// MARKINGS. FishMeshBuilder stores where each vertex is on the fish:
//   UV.x  0 at the nose, 1 at the tail tip
//   UV.y  -1 at the belly, +1 at the back (beyond that on fins)
//   UV2.x which part: 0 body, 1 tail, 2 dorsal, 3 anal, 4 paired fins, 5 eye, 6 sword
//   UV2.y on fins, 0 at the root and 1 at the edge
// From that the fragment shader paints the layers of a FishPattern: base
// colors, stripes, bands, patches, spots and mottling, and fin colors. The
// uniforms below are named exactly like FishPattern's properties.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/underwater.gdshaderinc"

// --- Motion ---
uniform float body_length = 1.0;
uniform float swim_phase = 0.0;
uniform float swim_amplitude = 0.08;
uniform float wave_count = 0.9;
// Curves the whole body while turning: positive bends the tail to the left (-X).
uniform float turn_bend = 0.0;

// --- Shape, for the marking coordinates ---
// Share of the length that is body rather than tail fin.
uniform float body_fraction = 0.72;
uniform float body_height = 0.3;

// --- This fish ---
uniform float seed = 0.0;
uniform float hue_shift = 0.0;
uniform float value_scale = 1.0;

// --- Pattern (see FishPattern) ---
uniform vec4 back_color : source_color = vec4(0.35, 0.4, 0.45, 1.0);
uniform vec4 side_color : source_color = vec4(0.7, 0.72, 0.74, 1.0);
uniform vec4 belly_color : source_color = vec4(0.9, 0.9, 0.88, 1.0);
uniform float back_line = 0.35;
uniform float belly_line = -0.3;
uniform float softness = 0.25;
uniform vec4 head_color : source_color = vec4(0.0);
uniform float head_end = 0.22;
uniform vec4 rear_color : source_color = vec4(0.0);
uniform float rear_start = 0.6;

uniform vec4 stripe_color : source_color = vec4(0.0);
uniform float stripe_v = 0.0;
uniform float stripe_width = 0.12;
uniform float stripe_start = 0.1;
uniform float stripe_end = 0.95;
uniform float stripe_glow = 0.0;
uniform float stripe_wobble = 0.0;
uniform vec4 stripe2_color : source_color = vec4(0.0);
uniform float stripe2_v = -0.3;
uniform float stripe2_width = 0.12;
uniform float stripe2_start = 0.4;
uniform float stripe2_end = 0.95;
uniform float stripe2_glow = 0.0;
uniform float stripe2_wobble = 0.0;

uniform vec4 band_color : source_color = vec4(0.0);
uniform int band_count = 4;
uniform float band_width = 0.4;
uniform float band_start = 0.15;
uniform float band_end = 0.95;
uniform bool band_horizontal = false;
uniform float band_wobble = 0.0;
uniform bool band_on_tail = false;

uniform vec4 patch_color : source_color = vec4(0.0);
uniform vec2 patch_center = vec2(0.5, 0.0);
uniform vec2 patch_size = vec2(0.15, 0.3);
uniform float patch_taper = 0.0;
uniform vec4 patch2_color : source_color = vec4(0.0);
uniform vec2 patch2_center = vec2(0.2, 0.0);
uniform vec2 patch2_size = vec2(0.1, 0.3);
uniform float patch2_taper = 0.0;

uniform vec4 spot_color : source_color = vec4(0.0);
uniform float spot_density = 12.0;
uniform float spot_size = 0.3;
uniform float spot_v_min = -0.7;
uniform float spot_v_max = 1.2;
uniform float spot_start = 0.0;
uniform float spot_end = 1.0;
uniform bool spots_on_body = true;
uniform float spots_on_fins = 0.0;

uniform vec4 mottle_color : source_color = vec4(0.0);
uniform float mottle_scale = 8.0;
uniform float mottle_amount = 0.4;

uniform vec4 fin_color : source_color = vec4(0.85, 0.85, 0.82, 1.0);
uniform vec4 fin_edge_color : source_color = vec4(0.0);
uniform float fin_edge_start = 0.6;
uniform vec4 tail_color : source_color = vec4(0.0);
uniform vec4 fin_band_color : source_color = vec4(0.0);
uniform int fin_band_count = 3;
uniform bool fin_band_tail_only = false;
uniform vec4 sword_color : source_color = vec4(0.0);
uniform vec4 eye_color : source_color = vec4(0.04, 0.04, 0.05, 1.0);

uniform float sheen = 0.4;
uniform float roughness = 0.5;

void vertex() {
	// 0 at the nose, 1 at the tail tip.
	float t = clamp(VERTEX.z / body_length + 0.5, 0.0, 1.0);
	float weight = 0.06 + 0.94 * t * t;
	float angle = swim_phase - t * wave_count * TAU;
	float amp = swim_amplitude * body_length;

	VERTEX.x += sin(angle) * weight * amp;
	VERTEX.x -= turn_bend * t * t * body_length * 0.15;

	// Tilt the normal with the bend, so lighting follows the curve.
	float dweight = 1.88 * t;
	float slope = amp * (cos(angle) * -wave_count * TAU * weight + sin(angle) * dweight) / body_length;
	slope -= turn_bend * 2.0 * t * 0.15;
	NORMAL = normalize(vec3(NORMAL.x, NORMAL.y, NORMAL.z - NORMAL.x * slope));
}

// --- Noise ---

float hash1(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec2 hash2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash1(i), hash1(i + vec2(1.0, 0.0)), f.x),
		mix(hash1(i + vec2(0.0, 1.0)), hash1(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return value_noise(p) * 0.6 + value_noise(p * 2.1 + 17.3) * 0.3 + value_noise(p * 4.3 + 5.1) * 0.1;
}

// 1 inside a round spot, 0 between spots. Spots sit at jittered points in
// a grid, and vary a little in size.
float spots(vec2 p, float size) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float best = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 h = hash2(cell + g);
			float r = size * (0.7 + 0.6 * hash1(cell + g + 3.7));
			float d = length(g + 0.15 + h * 0.7 - f);
			float aa = fwidth(d) + 0.01;
			best = max(best, 1.0 - smoothstep(r - aa, r + aa, d));
		}
	}
	return best;
}

// 1 between a and b, with soft ends.
float range(float x, float a, float b, float soft) {
	return smoothstep(a - soft, a + soft, x) * (1.0 - smoothstep(b - soft, b + soft, x));
}

float stripe(float u, float v, float center, float width, float a, float b, float wobble) {
	float zig = abs(fract(u * 9.0 + seed * 0.37) - 0.5) * 2.0 - 0.5;
	float d = abs(v - center - zig * wobble * 0.35);
	float aa = fwidth(v) + 0.02;
	return (1.0 - smoothstep(width - aa, width + aa, d)) * range(u, a, b, 0.04);
}

float blob(vec2 at, vec2 center, vec2 size, float taper) {
	vec2 d = (at - center) / max(size, vec2(0.001));
	// Taper: narrower towards the front, a point at the front edge.
	float front = clamp((d.x + 1.0) * 0.5, 0.0, 1.0);
	d.y /= mix(1.0, max(front, 0.02), taper);
	float r = length(d);
	float aa = fwidth(r) + 0.04;
	return 1.0 - smoothstep(1.0 - aa, 1.0 + aa, r);
}

vec3 shift_color(vec3 c) {
	// Turn the hue a little in YIQ space, then scale the brightness.
	const mat3 to_yiq = mat3(vec3(0.299, 0.596, 0.211), vec3(0.587, -0.274, -0.523), vec3(0.114, -0.322, 0.312));
	const mat3 to_rgb = mat3(vec3(1.0, 1.0, 1.0), vec3(0.956, -0.272, -1.106), vec3(0.621, -0.647, 1.703));
	vec3 yiq = to_yiq * c;
	float a = hue_shift * TAU;
	yiq.yz = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * yiq.yz;
	return max(to_rgb * yiq, vec3(0.0)) * value_scale;
}

void fragment() {
	float part = UV2.x;
	float edge = UV2.y;
	float u = UV.x / body_fraction;     // 0 nose, 1 tail root, beyond on the tail
	float v = UV.y;
	// Object-space position for spots and noise, so they're round.
	vec2 p = vec2(UV.x * body_length, v * body_height * 0.5);
	vec2 sp = p * spot_density + vec2(seed * 7.13, seed * 3.71);

	vec3 c;
	vec3 glow = vec3(0.0);
	if (part < 0.5) {
		// Body.
		c = side_color.rgb;
		c = mix(c, back_color.rgb, smoothstep(back_line - softness, back_line + softness, v));
		c = mix(c, belly_color.rgb, 1.0 - smoothstep(belly_line - softness, belly_line + softness, v));
		c = mix(c, head_color.rgb, head_color.a * (1.0 - smoothstep(head_end - 0.06, head_end + 0.06, u)));
		c = mix(c, rear_color.rgb, rear_color.a * smoothstep(rear_start - 0.08, rear_start + 0.08, u));

		float m = fbm(p * mottle_scale + seed * 1.37);
		c = mix(c, mottle_color.rgb, mottle_color.a * smoothstep(0.98 - mottle_amount, 1.04 - mottle_amount, m));

		if (band_color.a > 0.0) {
			float coord;
			float inside;
			if (band_horizontal) {
				coord = (v * 0.5 + 0.5) * float(band_count) + band_wobble * sin(u * 11.0 + seed) * 0.4;
				inside = range(u, band_start, band_end, 0.04);
			} else {
				float x = (u - band_start) / max(band_end - band_start, 0.01);
				coord = x * float(band_count) + band_wobble * (value_noise(vec2(v * 2.5, u * 4.0 + seed)) - 0.5) * 1.2;
				inside = range(x, 0.0, 1.0, 0.02) * smoothstep(belly_line - 0.2, belly_line + 0.1, v);
			}
			float d = abs(fract(coord) - 0.5) * 2.0;
			float aa = fwidth(coord) * 2.0 + 0.03;
			c = mix(c, band_color.rgb, band_color.a * inside * (1.0 - smoothstep(band_width - aa, band_width + aa, d)));
		}

		c = mix(c, patch_color.rgb, patch_color.a * blob(vec2(u, v), patch_center, patch_size, patch_taper));
		c = mix(c, patch2_color.rgb, patch2_color.a * blob(vec2(u, v), patch2_center, patch2_size, patch2_taper));

		float s1 = stripe(u, v, stripe_v, stripe_width, stripe_start, stripe_end, stripe_wobble);
		c = mix(c, stripe_color.rgb, stripe_color.a * s1);
		glow += stripe_color.rgb * stripe_glow * stripe_color.a * s1;
		float s2 = stripe(u, v, stripe2_v, stripe2_width, stripe2_start, stripe2_end, stripe2_wobble);
		c = mix(c, stripe2_color.rgb, stripe2_color.a * s2);
		glow += stripe2_color.rgb * stripe2_glow * stripe2_color.a * s2;

		if (spots_on_body && spot_color.a > 0.0) {
			float mask = range(v, spot_v_min, spot_v_max, 0.08) * range(u, spot_start, spot_end, 0.04);
			c = mix(c, spot_color.rgb, spot_color.a * mask * spots(sp, spot_size));
		}
	} else if (part > 4.5 && part < 5.5) {
		c = eye_color.rgb;
	} else {
		// Fins.
		bool tail = part < 1.5 || part > 5.5;
		c = fin_color.rgb;
		if (tail) {
			c = mix(c, tail_color.rgb, tail_color.a);
		}
		c = mix(c, fin_edge_color.rgb, fin_edge_color.a * smoothstep(fin_edge_start - 0.1, fin_edge_start + 0.1, edge));
		if (fin_band_color.a > 0.0 && (tail || !fin_band_tail_only)) {
			float coord = fin_band_tail_only ? (v * 0.5 + 0.5) * float(fin_band_count) : edge * float(fin_band_count);
			float d = abs(fract(coord) - 0.5) * 2.0;
			float aa = fwidth(coord) * 2.0 + 0.03;
			c = mix(c, fin_band_color.rgb, fin_band_color.a * (1.0 - smoothstep(0.45 - aa, 0.45 + aa, d)) * step(0.08, edge));
		}
		if (tail && band_on_tail && band_horizontal && band_color.a > 0.0) {
			float coord = (v * 0.5 + 0.5) * float(band_count);
			float d = abs(fract(coord) - 0.5) * 2.0;
			c = mix(c, band_color.rgb, band_color.a * (1.0 - smoothstep(band_width - 0.08, band_width + 0.08, d)) * (1.0 - edge * 0.5));
		}
		if (spots_on_fins > 0.0 && spot_color.a > 0.0) {
			c = mix(c, spot_color.rgb, spot_color.a * spots_on_fins * spots(sp, spot_size) * step(0.12, edge));
		}
		if (part > 5.5 && sword_color.a > 0.0) {
			c = mix(c, sword_color.rgb, sword_color.a);
		}
	}

	c = shift_color(c);
	ALBEDO = c;
	ROUGHNESS = roughness;
	SPECULAR = sheen;
	EMISSION = glow * 0.5 + c * water_caustics(INV_VIEW_MATRIX, VERTEX, NORMAL) * 0.6;
}
