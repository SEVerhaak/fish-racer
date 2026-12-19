// Gentle swaying for low-poly plants. The base stays put and the top moves
// the most. Each plant gets its own rhythm from where it stands.
shader_type spatial;
render_mode cull_back, diffuse_lambert;

#include "res://shaders/underwater.gdshaderinc"

// How far the top sways, in units.
uniform float sway = 0.25;
uniform float plant_height = 3.0;
uniform float sway_speed = 1.1;

void vertex() {
	vec3 origin = NODE_POSITION_WORLD;
	float h = clamp(VERTEX.y / plant_height, 0.0, 1.0);
	float weight = h * h;
	float phase = TIME * sway_speed + origin.x * 0.8 + origin.z * 0.6;
	VERTEX.x += sin(phase + VERTEX.y * 0.6) * sway * weight;
	VERTEX.z += cos(phase * 0.8 + VERTEX.y * 0.5) * sway * 0.6 * weight;
}

void fragment() {
	// Vertex colors reach the shader already in linear space.
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.8;
	EMISSION = COLOR.rgb * water_caustics(INV_VIEW_MATRIX, VERTEX, NORMAL) * 0.7;
}
