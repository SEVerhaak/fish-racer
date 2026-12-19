// Vertex-colored, flat-shaded surfaces in the water (sand, rocks, wood,
// ornaments), with caustic light rippling over them.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/underwater.gdshaderinc"

// The sand's colors are picked as sRGB; decor colors are used as they are.
uniform bool srgb_vertex_colors = false;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

void fragment() {
	vec3 albedo = srgb_vertex_colors ? uw_srgb_to_linear(COLOR.rgb) : COLOR.rgb;
	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
	EMISSION = albedo * water_caustics(INV_VIEW_MATRIX, VERTEX, NORMAL);
}
