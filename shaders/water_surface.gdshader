// The water surface: gentle low-poly waves, see-through from above.
//
// Seen from below it behaves like real water: looking straight up you see
// out through a bright window, while at shallow angles it turns into a
// silvery mirror (total internal reflection).
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec4 top_color : source_color = vec4(0.6, 0.86, 0.95, 0.28);
uniform vec4 under_color : source_color = vec4(0.78, 0.93, 0.98, 1.0);
uniform float wave_height = 0.05;
uniform float wave_scale = 0.9;
uniform float wave_speed = 1.0;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	float h = sin(w.x * wave_scale + t * 1.1)
		+ sin(w.z * wave_scale * 1.3 - t * 0.9)
		+ sin((w.x + w.z) * wave_scale * 0.7 + t * 1.7);
	VERTEX.y += h * wave_height / 3.0;
}

void fragment() {
	// One normal per triangle, for the faceted low-poly look.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	float facing = clamp(dot(n, VIEW), 0.0, 1.0);
	if (FRONT_FACING) {
		ALBEDO = top_color.rgb;
		ALPHA = mix(top_color.a, 0.65, pow(1.0 - facing, 3.0));
		ROUGHNESS = 0.05;
		SPECULAR = 0.9;
	} else {
		// The window follows how steeply you look up, not the facets, so its
		// edge stays smooth; the facets only add a faint shimmer on top.
		vec3 view_up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		float up = clamp(dot(VIEW, view_up) * -1.0, 0.0, 1.0);
		float window = smoothstep(0.55, 0.85, up);
		float shimmer = 0.85 + 0.15 * facing;
		ALBEDO = mix(under_color.rgb, top_color.rgb, window) * shimmer;
		ALPHA = mix(0.8, 0.25, window);
		EMISSION = under_color.rgb * (1.0 - window) * 0.25 * shimmer;
		ROUGHNESS = 0.3;
		SPECULAR = 0.3;
	}
}
