// Markings for rocks, wood and plants, shared by underwater_static and
// plant_sway. The uniforms are named exactly like DecorPattern's properties.
//
// Rock layers use the piece's own 3D position (decor_obj_pos), so they wrap
// round it. Leaves come with UV: x from the leaf's base (0) to its tip (1),
// y across it from one edge (-1) through the midrib (0) to the other (+1).
// Everything else has UV.x below -1.

varying vec3 decor_obj_pos;
varying vec3 decor_obj_normal;

// This piece's own differences.
uniform float seed = 0.0;
uniform float hue_shift = 0.0;
uniform float value_scale = 1.0;

uniform vec4 dot_color = vec4(0.0);
uniform float dot_density = 6.0;
uniform float dot_size = 0.25;
uniform vec4 dot2_color = vec4(0.0);
uniform float dot2_density = 14.0;
uniform float dot2_size = 0.2;

uniform vec4 strata_color = vec4(0.0);
uniform float strata_spacing = 0.3;
uniform float strata_width = 0.35;
uniform float strata_warp = 0.4;
uniform vec4 vein_color = vec4(0.0);
uniform float vein_scale = 1.5;
uniform float vein_width = 0.04;
uniform vec4 mottle_color = vec4(0.0);
uniform float mottle_scale = 2.5;
uniform float mottle_amount = 0.4;
uniform vec4 moss_color = vec4(0.0);
uniform float moss_amount = 0.5;
uniform float moss_scale = 3.0;

uniform vec4 midrib_color = vec4(0.0);
uniform float midrib_width = 0.1;
uniform vec4 leaf_vein_color = vec4(0.0);
uniform int leaf_vein_count = 6;
uniform float leaf_vein_width = 0.15;
uniform vec4 leaf_spot_color = vec4(0.0);
uniform float leaf_spot_density = 7.0;
uniform float leaf_spot_size = 0.3;
uniform vec4 leaf_edge_color = vec4(0.0);
uniform float leaf_edge_width = 0.2;
uniform vec4 leaf_tip_color = vec4(0.0);
uniform float leaf_tip_start = 0.6;

uniform float sheen = 0.3;

float dp_hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float dp_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(dp_hash3(i), dp_hash3(i + vec3(1, 0, 0)), f.x), mix(dp_hash3(i + vec3(0, 1, 0)), dp_hash3(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(dp_hash3(i + vec3(0, 0, 1)), dp_hash3(i + vec3(1, 0, 1)), f.x), mix(dp_hash3(i + vec3(0, 1, 1)), dp_hash3(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

float dp_fbm3(vec3 p) {
	return dp_noise3(p) * 0.55 + dp_noise3(p * 2.03 + 11.7) * 0.3 + dp_noise3(p * 4.1 + 3.3) * 0.15;
}

// Round dots in 3D: one per grid cell, kept well inside its cell so it
// never gets cut off at a cell border. `size` is roughly the dot radius as a
// share of the cell (up to about 0.3); some cells get no dot at all.
float dp_dots3(vec3 p, float size) {
	vec3 cell = floor(p);
	vec3 h = vec3(dp_hash3(cell), dp_hash3(cell + 17.1), dp_hash3(cell + 31.7));
	float r = min(size, 0.3) * (0.55 + 0.9 * dp_hash3(cell + 5.3));
	r = min(r, 0.32) * step(0.25, dp_hash3(cell + 8.9));
	vec3 center = cell + 0.5 + (h - 0.5) * (0.96 - 2.0 * r);
	float d = length(center - p);
	float aa = fwidth(d) + 0.005;
	return 1.0 - smoothstep(r - aa, r + aa, d);
}

// Round spots on a leaf, in its own 2D space.
float dp_dots2(vec2 p, float size) {
	vec2 cell = floor(p);
	float best = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = cell + vec2(float(x), float(y));
			vec2 h = vec2(dp_hash3(vec3(c, 1.7)), dp_hash3(vec3(c, 9.1)));
			float r = size * (0.6 + 0.8 * dp_hash3(vec3(c, 4.4)));
			float d = length(c + 0.15 + h * 0.7 - p);
			float aa = fwidth(d) + 0.02;
			best = max(best, 1.0 - smoothstep(r - aa, r + aa, d));
		}
	}
	return best;
}

float dp_line(float d, float width) {
	float aa = fwidth(d) + 0.01;
	return 1.0 - smoothstep(width - aa, width + aa, d);
}

vec3 decor_pattern(vec3 c, vec2 uv) {
	vec3 p = decor_obj_pos + vec3(seed * 1.731, seed * 0.613, seed * 2.117);
	if (uv.x < -1.0) {
		vec3 n = normalize(decor_obj_normal);
		if (mottle_color.a > 0.0) {
			float m = dp_fbm3(p * mottle_scale);
			c = mix(c, mottle_color.rgb, mottle_color.a * smoothstep(0.98 - mottle_amount, 1.04 - mottle_amount, m + 0.25));
		}
		if (strata_color.a > 0.0) {
			float y = decor_obj_pos.y + strata_warp * strata_spacing * (dp_noise3(p * 1.1) - 0.5) * 2.0;
			float d = abs(fract(y / strata_spacing) - 0.5) * 2.0;
			c = mix(c, strata_color.rgb, strata_color.a * dp_line(d, strata_width));
		}
		if (vein_color.a > 0.0) {
			float v = abs(dp_fbm3(p * vein_scale) - 0.5);
			c = mix(c, vein_color.rgb, vein_color.a * dp_line(v, vein_width));
		}
		if (dot_color.a > 0.0) {
			c = mix(c, dot_color.rgb, dot_color.a * dp_dots3(p * dot_density, dot_size));
		}
		if (dot2_color.a > 0.0) {
			c = mix(c, dot2_color.rgb, dot2_color.a * dp_dots3(p * dot2_density + 7.7, dot2_size));
		}
		if (moss_color.a > 0.0) {
			float up = smoothstep(0.2, 0.85, n.y);
			float m = dp_fbm3(p * moss_scale + 5.0) * 0.7 + up * 0.5;
			float cover = up * smoothstep(1.03 - moss_amount, 1.06 - moss_amount, m);
			// Tufty: lighter and darker flecks through the moss.
			float tuft = dp_noise3(p * moss_scale * 9.0);
			c = mix(c, moss_color.rgb * (0.75 + 0.5 * tuft), moss_color.a * cover);
		}
	} else {
		float t = uv.x;
		float s = abs(uv.y);
		c = mix(c, leaf_tip_color.rgb, leaf_tip_color.a * smoothstep(leaf_tip_start, 1.0, t));
		if (leaf_spot_color.a > 0.0) {
			vec2 q = vec2(t * leaf_spot_density, uv.y * leaf_spot_density * 0.3) + seed * 0.37;
			c = mix(c, leaf_spot_color.rgb, leaf_spot_color.a * dp_dots2(q, leaf_spot_size) * step(0.06, t));
		}
		c = mix(c, leaf_edge_color.rgb, leaf_edge_color.a * smoothstep(1.0 - leaf_edge_width - 0.06, 1.0 - leaf_edge_width + 0.06, s));
		if (leaf_vein_color.a > 0.0) {
			// Chevrons: side veins angle forward from the midrib.
			float coord = t * float(leaf_vein_count) - s * 0.8;
			float d = abs(fract(coord) - 0.5) * 2.0;
			c = mix(c, leaf_vein_color.rgb, leaf_vein_color.a * dp_line(d, leaf_vein_width) * smoothstep(0.05, 0.2, s) * (1.0 - smoothstep(0.75, 0.95, s)));
		}
		c = mix(c, midrib_color.rgb, midrib_color.a * dp_line(s, midrib_width) * (1.0 - smoothstep(0.85, 1.0, t)));
	}
	return c;
}

vec3 decor_shift(vec3 c) {
	const mat3 to_yiq = mat3(vec3(0.299, 0.596, 0.211), vec3(0.587, -0.274, -0.523), vec3(0.114, -0.322, 0.312));
	const mat3 to_rgb = mat3(vec3(1.0, 1.0, 1.0), vec3(0.956, -0.272, -1.106), vec3(0.621, -0.647, 1.703));
	vec3 yiq = to_yiq * c;
	float a = hue_shift * 6.2831853;
	yiq.yz = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * yiq.yz;
	return max(to_rgb * yiq, vec3(0.0)) * value_scale;
}
