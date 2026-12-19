// Draws a slightly bigger, inside-out copy of a mesh in a flat color, which
// shows as an outline around it. Used as a material overlay on selected decor.
// Vertices are pushed away from `center` rather than along their normals,
// because flat-shaded meshes would otherwise crack apart at the edges.
shader_type spatial;
render_mode unshaded, cull_front;

uniform vec4 outline_color : source_color = vec4(1.0, 0.82, 0.25, 1.0);
uniform vec3 center = vec3(0.0);
uniform float width = 0.06;

void vertex() {
	vec3 dir = VERTEX - center;
	VERTEX += normalize(dir + vec3(0.0001)) * width;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
