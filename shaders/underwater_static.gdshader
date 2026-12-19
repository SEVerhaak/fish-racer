// Vertex-colored, flat-shaded surfaces in the water (sand, rocks, wood,
// ornaments), with caustic light rippling over them, and a decor pattern
// (speckles, layers, veins, moss) painted on top where one is set.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

#include "res://shaders/underwater.gdshaderinc"
#include "res://shaders/decor_pattern.gdshaderinc"

// The sand's colors are picked as sRGB; decor colors are used as they are.
uniform bool srgb_vertex_colors = false;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

void vertex() {
	decor_obj_pos = VERTEX;
	decor_obj_normal = NORMAL;
}

void fragment() {
	vec3 albedo = srgb_vertex_colors ? uw_srgb_to_linear(COLOR.rgb) : COLOR.rgb;
	albedo = decor_shift(decor_pattern(albedo, UV));
	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
	SPECULAR = sheen;
	EMISSION = albedo * water_caustics(INV_VIEW_MATRIX, VERTEX, NORMAL);
}
