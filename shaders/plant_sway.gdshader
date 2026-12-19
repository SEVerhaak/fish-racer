// Low-poly plants moving in the water. The base stays put and the top
// moves the most. Three motions add up:
//
//  - the current: a steady lean downstream, plus gusts that roll through
//    the tank in the current's direction, so neighbouring plants bend one
//    after another rather than all at once;
//  - each plant's own slow sway, with its own rhythm from where it stands;
//  - a quick flutter of the leaf tips, stronger when the current is.
//
// The tank sets the current (Tank.current_strength and current_angle).
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/underwater.gdshaderinc"
#include "res://shaders/decor_pattern.gdshaderinc"

// Which way the water flows, in world X / Z, and how hard: 0 still, 1 strong.
global uniform vec2 current_dir;
global uniform float current_strength;

// How far the top moves, in units.
uniform float sway = 0.25;
uniform float plant_height = 3.0;
uniform float sway_speed = 1.1;

void vertex() {
	decor_obj_pos = VERTEX;
	decor_obj_normal = NORMAL;

	vec3 origin = NODE_POSITION_WORLD;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / plant_height, 0.0, 1.0);
	float weight = h * h;
	vec2 dir = length(current_dir) > 0.001 ? normalize(current_dir) : vec2(1.0, 0.0);
	vec2 across = vec2(-dir.y, dir.x);

	// Own sway: as before, a little calmer when the current takes over.
	float phase = TIME * sway_speed + origin.x * 0.8 + origin.z * 0.6;
	vec2 idle = vec2(sin(phase + VERTEX.y * 0.6), cos(phase * 0.8 + VERTEX.y * 0.5) * 0.6) * (1.0 - current_strength * 0.5);

	// The current. `along` grows downstream, so a gust reaches upstream plants first.
	float along = dot(world.xz, dir);
	float gust = 0.5 + 0.5 * sin(along * 0.9 - TIME * (0.9 + current_strength * 1.2));
	gust *= 0.6 + 0.4 * sin(along * 0.37 - TIME * 0.55 + 1.3);
	float push = current_strength * (0.9 + 1.3 * gust);

	// Leaf tips flutter, each at its own pace.
	float flutter = sin(TIME * 3.7 + world.x * 6.1 + world.z * 5.3 + VERTEX.y * 2.0) * (0.15 + 0.35 * current_strength);

	vec2 offset = (dir * push + across * flutter * 0.4 + idle) * sway * weight;
	// Bending over brings the top down a little, so leaves don't stretch.
	float drop = dot(offset, offset) / max(2.0 * max(VERTEX.y, 0.05) + 0.2, 0.2);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(offset.x, -drop, offset.y);
}

void fragment() {
	// Vertex colors reach the shader already in linear space.
	vec3 albedo = decor_shift(decor_pattern(COLOR.rgb, UV));
	ALBEDO = albedo;
	ROUGHNESS = 0.75;
	SPECULAR = sheen;
	EMISSION = albedo * water_caustics(INV_VIEW_MATRIX, VERTEX, NORMAL) * 0.7;
}
