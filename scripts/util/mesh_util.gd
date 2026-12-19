@tool
class_name MeshUtil
## Helpers for building low-poly, flat-shaded geometry in code.


## A plain opaque material. Colors are given in sRGB, like the color picker.
static func solid(color: Color, roughness := 0.85) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	return mat


## A material that takes its color from the mesh's vertex colors. With
## `srgb` off the colors come out brighter, matching the fish and plant shaders.
static func vertex_colored(roughness := 1.0, srgb := true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = srgb
	mat.roughness = roughness
	return mat


static func box(size: Vector3, pos: Vector3, material: Material, node_name := "Box") -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	return mi


static func add_box_collider(body: CollisionObject3D, size: Vector3, pos: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)


static func static_body(layer: int, node_name := "Body") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer
	body.collision_mask = 0
	return body


## Adds one flat-shaded triangle facing roughly towards `facing`, whatever
## order the corners are given in. Godot treats clockwise triangles as front faces.
static func add_flat_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, facing: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.dot(facing) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	st.set_color(color)
	st.set_normal(n.normalized())
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(b)


static func add_flat_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, facing: Vector3, color: Color) -> void:
	add_flat_tri(st, a, b, c, facing, color)
	add_flat_tri(st, a, c, d, facing, color)


## Returns `color` made a bit lighter or darker at random, for low-poly face variation.
static func jitter(color: Color, rng: RandomNumberGenerator, amount := 0.05) -> Color:
	var k := rng.randf_range(-amount, amount)
	return Color(clampf(color.r + k, 0.0, 1.0), clampf(color.g + k, 0.0, 1.0), clampf(color.b + k, 0.0, 1.0), color.a)


## A single sheet visible from both sides, such as a leaf or a fin.
static func add_double_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, back_color := Color(0, 0, 0, 0)) -> void:
	var n := (b - a).cross(c - a)
	add_flat_tri(st, a, b, c, n, color)
	add_flat_tri(st, a, b, c, -n, color if back_color.a == 0.0 else back_color)


static func add_double_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, back_color := Color(0, 0, 0, 0)) -> void:
	add_double_tri(st, a, b, c, color, back_color)
	add_double_tri(st, a, c, d, color, back_color)
