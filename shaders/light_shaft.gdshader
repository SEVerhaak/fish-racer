// A soft ray of light falling from the tank light into the water. Drawn as
// a quad that always turns to face the camera around the vertical axis,
// added on top of what's behind it, fading towards the bottom and edges.
shader_type spatial;
// No fog: fog on an added-on layer brightens the whole quad into a pale panel.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// 0 out in the room, 1 with the camera underwater. Set by WaterAtmosphere.
global uniform float camera_underwater;

uniform vec4 color : source_color = vec4(0.75, 0.92, 1.0, 1.0);
uniform float intensity = 0.1;
uniform float seed = 0.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
		vec4(0.0, 1.0, 0.0, 0.0),
		vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float across = sin(3.14159 * UV.x);
	float down = pow(1.0 - UV.y, 1.6);
	float shimmer = 0.6 + 0.4 * sin(TIME * 0.7 + seed * 6.2831 + UV.y * 3.0);
	// Fade out close to the camera, where the quad's flat edges would show,
	// and keep the rays faint from inside the water.
	float near = smoothstep(1.0, 4.0, length(VERTEX));
	float inside = mix(1.0, 0.35, camera_underwater);
	ALBEDO = color.rgb * intensity * across * across * down * shimmer * near * inside;
}
