// Shared by everything that sits in the water: rippling caustic light from
// the tank light above, as an added glow on surfaces that face upwards.
//
// The pattern is two drifting layers of Voronoi cell edges: where the edges
// of both layers line up, the light gathers into bright, wobbly lines, much
// like sunlight focused by ripples. The tank sets the globals below.

global uniform vec3 water_box_min;
global uniform vec3 water_box_max;
global uniform float caustic_strength;
global uniform float caustic_scale;

vec2 uw_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// 1 on the edges between cells, fading to 0 inside them. The cell centres
// wander in small circles, which makes the edges ripple.
float uw_cell_edges(vec2 uv, float t, float width) {
	vec2 cell = floor(uv);
	vec2 f = fract(uv);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = uw_hash2(cell + g);
			o = 0.5 + 0.38 * sin(t + 6.2831 * o);
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return 1.0 - smoothstep(0.0, width, d2 - d1);
}

float uw_caustic_pattern(vec2 p, float t) {
	float a = uw_cell_edges(p, t * 0.9, 0.22);
	float b = uw_cell_edges(p * 1.6 + vec2(3.1, 7.7), -t * 1.2, 0.3);
	return a * a * 0.75 + a * b * 0.9;
}

// Caustic light for a fragment, from its view-space position and normal.
vec3 water_caustics(mat4 inv_view, vec3 view_pos, vec3 view_normal) {
	vec3 world = (inv_view * vec4(view_pos, 1.0)).xyz;
	if (world.x < water_box_min.x || world.x > water_box_max.x
			|| world.z < water_box_min.z || world.z > water_box_max.z
			|| world.y > water_box_max.y || world.y < water_box_min.y - 0.5) {
		return vec3(0.0);
	}
	vec3 n = normalize((inv_view * vec4(view_normal, 0.0)).xyz);
	float facing = clamp(n.y, 0.0, 1.0);
	// Fades in just below the surface, where the ripples haven't focused yet.
	float depth = clamp((water_box_max.y - world.y) * 1.5, 0.0, 1.0);
	float c = uw_caustic_pattern(world.xz * caustic_scale, TIME);
	return vec3(0.8, 0.95, 1.0) * c * facing * depth * caustic_strength;
}

vec3 uw_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
