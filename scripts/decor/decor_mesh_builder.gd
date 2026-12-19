@tool
class_name DecorMeshBuilder
## Builds low-poly, flat-shaded decor meshes from a DecorItem.
##
## Every mesh stands on y = 0 and is roughly centred on x = z = 0.
## Meshes are cached per item, variant and color form, so identical pieces
## share one. Leaves carry UV for the leaf markings (see
## decor_pattern.gdshaderinc); everything else has UV.x = NO_UV.x.

const PLANT_SHADER := preload("res://shaders/plant_sway.gdshader")
const STATIC_SHADER := preload("res://shaders/underwater_static.gdshader")

## UV for everything that isn't a leaf.
const NO_UV := Vector2(-10.0, 0.0)
enum LeafShape { BLADE, OVAL, RIBBON }

static var _meshes := {}
static var _parts := {}
static var _materials := {}


static func get_mesh(item: DecorItem, variant: int, morph := 0) -> ArrayMesh:
	var key := "%d:%d:%d" % [item.get_instance_id(), variant, morph]
	if not _meshes.has(key):
		var parts := []
		_meshes[key] = build(item, variant, parts, morph)
		_parts[key] = parts
	return _meshes[key]


## The separate solid parts of a piece, as point clouds for convex shapes.
## Empty for pieces that are a single part.
static func get_parts(item: DecorItem, variant: int) -> Array:
	get_mesh(item, variant)
	return _parts["%d:%d:0" % [item.get_instance_id(), variant]]


## The material for a catalog icon: the first color form, no variation.
static func get_material(item: DecorItem) -> Material:
	var key := item.get_instance_id()
	if not _materials.has(key):
		_materials[key] = make_material(item, 0, 0, false)
	return _materials[key]


## The material for one placed piece: swaying plants get the sway shader.
## Its color form's markings, and its own small differences from `look_seed`.
static func make_material(item: DecorItem, morph: int, look_seed: int, vary := true) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if item.sway > 0.0:
		mat.shader = PLANT_SHADER
		mat.set_shader_parameter("sway", item.sway)
		mat.set_shader_parameter("plant_height", maxf(item.size.y, 0.1))
	else:
		mat.shader = STATIC_SHADER
	var pattern := item.get_pattern(morph)
	for key: String in pattern.get_uniforms():
		mat.set_shader_parameter(key, pattern.get(key))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(look_seed) ^ 0x2545f491
	var cv := item.color_variation if vary else 0.0
	mat.set_shader_parameter("seed", float(look_seed % 1000) if vary else 0.0)
	mat.set_shader_parameter("hue_shift", rng.randf_range(-0.02, 0.02) * cv)
	mat.set_shader_parameter("value_scale", 1.0 + rng.randf_range(-0.12, 0.12) * cv)
	return mat


static func clear_cache() -> void:
	_meshes.clear()
	_parts.clear()
	_materials.clear()


## `parts`, if given, collects the points of each solid part separately.
## `morph` picks the color form, which may replace the item's two colors.
static func build(item: DecorItem, variant: int, parts := [], morph := 0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(item.id) + variant * 7919
	var pattern := item.get_pattern(morph)
	if pattern.primary_color.a > 0.0 or pattern.secondary_color.a > 0.0:
		item = item.duplicate()
		if pattern.primary_color.a > 0.0:
			item.primary_color = pattern.primary_color
		if pattern.secondary_color.a > 0.0:
			item.secondary_color = pattern.secondary_color
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(NO_UV)
	match item.shape:
		DecorItem.Shape.ROCK:
			_add_rock(st, item.size, Transform3D.IDENTITY, item, rng)
		DecorItem.Shape.SLATE_STACK:
			_add_slate_stack(st, item, rng)
		DecorItem.Shape.DRIFTWOOD:
			_add_driftwood(st, item, rng)
		DecorItem.Shape.SWORD_PLANT:
			_add_sword_plant(st, item, rng)
		DecorItem.Shape.GRASS_TUFT:
			_add_grass_tuft(st, item, rng)
		DecorItem.Shape.CASTLE:
			_add_castle(st, item, rng)
		DecorItem.Shape.CLAY_POT:
			_add_clay_pot(st, item, rng)
		DecorItem.Shape.AIR_STONE:
			_add_air_stone(st, item, rng)
		DecorItem.Shape.ROCK_ARCH:
			_add_rock_arch(st, item, rng, parts)
		DecorItem.Shape.MOSS_BALL:
			_add_moss_ball(st, item, rng)
		DecorItem.Shape.JAVA_FERN:
			_add_java_fern(st, item, rng)
		DecorItem.Shape.STEM_PLANT:
			_add_stem_plant(st, item, rng)
		DecorItem.Shape.TREASURE_CHEST:
			_add_treasure_chest(st, item, rng)
		DecorItem.Shape.QUARTZ:
			_add_quartz(st, item, rng)
		DecorItem.Shape.PEBBLES:
			_add_pebbles(st, item, rng)
		DecorItem.Shape.ANUBIAS:
			_add_anubias(st, item, rng)
		DecorItem.Shape.VALLISNERIA:
			_add_vallisneria(st, item, rng)
		DecorItem.Shape.TIGER_LOTUS:
			_add_tiger_lotus(st, item, rng)
		DecorItem.Shape.CRYPTOCORYNE:
			_add_cryptocoryne(st, item, rng)
		DecorItem.Shape.CABOMBA:
			_add_stem_plant(st, item, rng, 6, 0.36, 0.06, 0.11, 1.15, 0.25, Vector2i(6, 8))
		DecorItem.Shape.HAIRGRASS:
			_add_grass_tuft(st, item, rng, Vector2i(70, 95), 0.46, Vector2(0.012, 0.02), 2)
	return st.commit()


# --- Rocks -------------------------------------------------------------------

## A lumpy icosphere, flattened underneath so it sits on the sand.
## `bumpiness` is how far the surface wanders in and out, as a fraction;
## below 0 it's the item's own. `base_color` replaces the primary color.
static func _add_rock(st: SurfaceTool, size: Vector3, xform: Transform3D, item: DecorItem, rng: RandomNumberGenerator, moss := true, bumpiness := -1.0, base_color := Color(0, 0, 0, 0)) -> void:
	if bumpiness < 0.0:
		bumpiness = item.bumpiness
	var primary := base_color if base_color.a > 0.0 else item.primary_color
	var sphere := _icosphere()
	var verts: PackedVector3Array = sphere[0]
	var faces: PackedInt32Array = sphere[1]
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.9
	var half := size * 0.5
	var floor_y := -0.55
	var min_y := INF
	for i in verts.size():
		var v := verts[i]
		v *= 1.0 + noise.get_noise_3dv(v * 1.7) * bumpiness
		v.y = maxf(v.y, floor_y)
		verts[i] = v
		min_y = minf(min_y, v.y)
	# Scale so the rock's height really is size.y, then stand it on y = 0.
	var max_y := -INF
	for v in verts:
		max_y = maxf(max_y, v.y)
	var y_scale := size.y / maxf(max_y - min_y, 0.01)
	for i in verts.size():
		var v := verts[i]
		verts[i] = xform * Vector3(v.x * half.x, (v.y - min_y) * y_scale, v.z * half.z)
	var center := xform * Vector3(0.0, size.y * 0.5, 0.0)
	for f in range(0, faces.size(), 3):
		var a := verts[faces[f]]
		var b := verts[faces[f + 1]]
		var c := verts[faces[f + 2]]
		var mid := (a + b + c) / 3.0
		var n := (b - a).cross(c - a)
		if n.dot(mid - center) < 0.0:
			n = -n
		n = n.normalized()
		var color := MeshUtil.jitter(primary, rng, 0.06)
		if moss and item.face_moss and n.y > 0.55 and rng.randf() < 0.55:
			color = MeshUtil.jitter(item.secondary_color, rng, 0.05)
		MeshUtil.add_flat_tri(st, a, b, c, mid - center, color)


## Two rock pillars with a third rock lying across them. Fish can swim
## through the gap underneath. Each rock is recorded as its own part.
static func _add_rock_arch(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator, parts: Array) -> void:
	var s := item.size
	var pillar := Vector3(s.x * 0.27, s.y * 0.78, s.z * 0.8)
	var top := Vector3(s.x * 0.98, s.y * 0.34, s.z * 0.9)
	var rocks := [
		[pillar, Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(-s.x * 0.36, 0.0, 0.0)), false],
		[pillar * Vector3(1.0, rng.randf_range(0.92, 1.0), 1.0), Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), Vector3(s.x * 0.36, 0.0, 0.0)), false],
		[top, Transform3D(Basis(Vector3.FORWARD, rng.randf_range(-0.06, 0.06)), Vector3(0.0, s.y - top.y, 0.0)), true],
	]
	for rock: Array in rocks:
		var part := SurfaceTool.new()
		part.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_rock(part, rock[0], rock[1], item, rng, rock[2], 0.25)
		var arrays := part.commit_to_arrays()
		parts.append(arrays[Mesh.ARRAY_VERTEX])
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in verts.size():
			st.set_color(colors[i])
			st.set_normal(normals[i])
			st.add_vertex(verts[i])


static func _add_slate_stack(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var y := 0.0
	var count := item.layers
	for i in count:
		var shrink := 1.0 - i * (0.54 / count)
		var slab := Vector3(item.size.x * shrink * rng.randf_range(0.85, 1.0), item.size.y / count * rng.randf_range(0.8, 1.05), item.size.z * shrink * rng.randf_range(0.85, 1.0))
		var basis := Basis(Vector3.UP, rng.randf_range(-0.5, 0.5))
		var offset := Vector3(rng.randf_range(-0.12, 0.12) * item.size.x, y, rng.randf_range(-0.12, 0.12) * item.size.z)
		_add_rock(st, slab, Transform3D(basis, offset), item, rng, i == count - 1)
		y += slab.y * 0.82


## Subdivided icosahedron on the unit sphere: [vertices, triangle indices].
static func _icosphere() -> Array:
	var t := (1.0 + sqrt(5.0)) * 0.5
	var verts := PackedVector3Array([
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	])
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var faces := PackedInt32Array([
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
		1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
		4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
	])
	var midpoints := {}
	var result := PackedInt32Array()
	for f in range(0, faces.size(), 3):
		var a := faces[f]
		var b := faces[f + 1]
		var c := faces[f + 2]
		var ab := _midpoint(verts, midpoints, a, b)
		var bc := _midpoint(verts, midpoints, b, c)
		var ca := _midpoint(verts, midpoints, c, a)
		result.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
	return [verts, result]


static func _midpoint(verts: PackedVector3Array, cache: Dictionary, a: int, b: int) -> int:
	var key := Vector2i(mini(a, b), maxi(a, b))
	if cache.has(key):
		return cache[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	cache[key] = verts.size() - 1
	return verts.size() - 1


# --- Wood and ornaments --------------------------------------------------------

## A gnarled log lying on the sand with a few branches reaching up.
static func _add_driftwood(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	var r := s.y * 0.13
	var start := Vector3(-s.x * 0.48, r, rng.randf_range(-0.15, 0.15) * s.z)
	var end := Vector3(s.x * 0.48, r + s.y * 0.25, rng.randf_range(-0.15, 0.15) * s.z)
	var bend := (start + end) * 0.5 + Vector3(0.0, s.y * 0.08, rng.randf_range(-0.2, 0.2) * s.z)
	_add_tube(st, start, bend, r, r * 0.85, 5, item.primary_color, rng)
	_add_tube(st, bend, end, r * 0.85, r * 0.45, 5, item.primary_color, rng)
	for i in 3:
		var t := rng.randf_range(0.25, 0.75)
		var root := start.lerp(end, t) + Vector3(0.0, r * 0.3, 0.0)
		var lean := Vector3(rng.randf_range(-0.35, 0.35) * s.x, 0.0, rng.randf_range(-0.4, 0.4) * s.z)
		var tip := Vector3(root.x, s.y * rng.randf_range(0.65, 1.0), root.z) + lean
		var knee := root.lerp(tip, 0.5) + Vector3(rng.randf_range(-0.1, 0.1) * s.x, 0.0, rng.randf_range(-0.1, 0.1) * s.z)
		_add_tube(st, root, knee, r * 0.6, r * 0.42, 5, item.primary_color, rng)
		_add_tube(st, knee, tip, r * 0.42, r * 0.08, 4, item.secondary_color.lerp(item.primary_color, 0.5), rng)


## A little two-tower castle with battlements, a door and pointy roofs.
static func _add_castle(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	var stone := item.primary_color
	var roof := item.secondary_color
	var dark := Color(0.08, 0.07, 0.07)
	var towers := [
		[Vector3(-s.x * 0.18, 0.0, 0.0), s.x * 0.28, s.y * 0.62, s.y],
		[Vector3(s.x * 0.3, 0.0, s.z * 0.08), s.x * 0.18, s.y * 0.42, s.y * 0.66],
	]
	for tower: Array in towers:
		var base: Vector3 = tower[0]
		var radius: float = tower[1]
		var height: float = tower[2]
		var tip: float = tower[3]
		_add_tube(st, base, base + Vector3(0, height, 0), radius, radius * 0.92, 6, stone, rng, true, true, PI / 6.0)
		# Battlement ring with merlons, then a roof cone.
		var ring_y := height
		_add_tube(st, base + Vector3(0, ring_y - 0.05, 0), base + Vector3(0, ring_y + 0.12, 0), radius * 1.1, radius * 1.1, 6, stone.darkened(0.08), rng, true, true, PI / 6.0)
		for k in 6:
			var a := PI / 6.0 + TAU * k / 6.0
			var p := base + Vector3(cos(a) * radius * 1.0, ring_y + 0.2, sin(a) * radius * 1.0)
			_add_box(st, p, Vector3(radius * 0.35, 0.16, radius * 0.35), stone, rng, Basis(Vector3.UP, -a))
		_add_tube(st, base + Vector3(0, ring_y + 0.12, 0), base + Vector3(0, tip, 0), radius * 0.95, 0.0, 6, roof, rng, true, false, PI / 6.0)
		# A dark window facing the front.
		_add_box(st, base + Vector3(0, height * 0.7, radius * 0.86), Vector3(radius * 0.25, height * 0.14, 0.04), dark, rng)

	# Wall between the towers.
	var a0: Vector3 = towers[0][0]
	var a1: Vector3 = towers[1][0]
	var wall_h := s.y * 0.3
	var wall_center := (a0 + a1) * 0.5 + Vector3(0, wall_h * 0.5, 0)
	_add_box(st, wall_center, Vector3(a1.x - a0.x, wall_h, s.z * 0.22), stone, rng)
	for k in 3:
		var x := lerpf(a0.x, a1.x, (k + 1) / 4.0)
		_add_box(st, Vector3(x, wall_h + 0.08, wall_center.z), Vector3(0.14, 0.16, s.z * 0.22), stone, rng)
	# Door in the big tower.
	var main_r: float = towers[0][1]
	_add_box(st, a0 + Vector3(0, s.y * 0.11, main_r * 0.88), Vector3(main_r * 0.55, s.y * 0.22, 0.05), dark, rng)


## A clay pot lying on its side, opening to +Z. Fish can swim inside it.
static func _add_clay_pot(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	var r := s.y * 0.5
	var back_r := r * 0.82
	var wall := r * 0.16
	var z0 := -s.z * 0.5
	var z1 := s.z * 0.5
	var y := r * 0.92   # sits slightly flattened on the sand
	var color := item.primary_color
	var inside := item.primary_color.darkened(0.35)
	var sides := 9
	var outer_back := _ring(Vector3(0, y, z0), Basis.IDENTITY, back_r, sides, 0.0)
	var outer_mouth := _ring(Vector3(0, y, z1), Basis.IDENTITY, r, sides, 0.0)
	var inner_back := _ring(Vector3(0, y, z0 + wall), Basis.IDENTITY, back_r - wall, sides, 0.0)
	var inner_mouth := _ring(Vector3(0, y, z1), Basis.IDENTITY, r - wall, sides, 0.0)
	var axis_back := Vector3(0, y, z0)
	for k in sides:
		var k2 := (k + 1) % sides
		var mid := (outer_back[k] + outer_mouth[k2]) * 0.5
		var out := mid - Vector3(0, y, mid.z)
		MeshUtil.add_flat_quad(st, outer_back[k], outer_back[k2], outer_mouth[k2], outer_mouth[k], out, MeshUtil.jitter(color, rng, 0.05))
		MeshUtil.add_flat_quad(st, inner_back[k], inner_back[k2], inner_mouth[k2], inner_mouth[k], -out, MeshUtil.jitter(inside, rng, 0.04))
		MeshUtil.add_flat_quad(st, outer_mouth[k], outer_mouth[k2], inner_mouth[k2], inner_mouth[k], Vector3.BACK, MeshUtil.jitter(color.lightened(0.08), rng, 0.04))
		MeshUtil.add_flat_tri(st, axis_back, outer_back[k], outer_back[k2], Vector3.FORWARD, MeshUtil.jitter(color, rng, 0.05))
		MeshUtil.add_flat_tri(st, Vector3(0, y, z0 + wall), inner_back[k], inner_back[k2], Vector3.BACK, inside)


## A small, round air stone: a squat cylinder with a rounded top.
static func _add_air_stone(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var r := item.size.x * 0.5
	var h := item.size.y
	_add_tube(st, Vector3.ZERO, Vector3(0, h * 0.7, 0), r, r * 0.95, 8, item.primary_color, rng, true, false)
	_add_tube(st, Vector3(0, h * 0.7, 0), Vector3(0, h, 0), r * 0.95, r * 0.55, 8, item.primary_color.lightened(0.08), rng, false, true)


## A treasure chest with its lid propped open and a heap of gold inside.
static func _add_treasure_chest(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	var wood := item.primary_color
	var gold := item.secondary_color
	var body_h := s.y * 0.55
	var body := Vector3(s.x, body_h, s.z * 0.8)
	var z_front := body.z * 0.5
	_add_box(st, Vector3(0, body_h * 0.5, 0), body, wood, rng)
	# Gold bands round the chest, and a lock on the front.
	for x in [-0.32, 0.32]:
		_add_box(st, Vector3(s.x * x, body_h * 0.5, 0), Vector3(s.x * 0.07, body_h * 1.02, body.z * 1.02), gold, rng)
	_add_box(st, Vector3(0, body_h * 0.78, z_front), Vector3(s.x * 0.12, body_h * 0.22, 0.06), gold, rng)
	# Coins heaped up inside.
	_add_tube(st, Vector3(0, body_h * 0.82, 0), Vector3(0, body_h * 1.08, 0), body.z * 0.42, body.z * 0.12, 7, gold.lightened(0.1), rng)
	# The lid, hinged at the back edge and tipped open.
	var lid_h := s.y * 0.22
	var hinge := Vector3(0, body_h, -body.z * 0.5)
	var lid_basis := Basis(Vector3.RIGHT, -1.05)
	var lid_center := hinge + lid_basis * Vector3(0, lid_h * 0.5, body.z * 0.5)
	_add_box(st, lid_center, Vector3(s.x * 1.02, lid_h, body.z), wood.lightened(0.05), rng, lid_basis)
	for x in [-0.32, 0.32]:
		_add_box(st, lid_center + Vector3(s.x * x, 0, 0), Vector3(s.x * 0.07, lid_h * 1.04, body.z * 1.02), gold, rng, lid_basis)


# --- Plants --------------------------------------------------------------------

## A fuzzy ball of moss: a small, gently lumpy sphere in mottled greens.
static func _add_moss_ball(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var sphere := _icosphere()
	var verts: PackedVector3Array = sphere[0]
	var faces: PackedInt32Array = sphere[1]
	var half := item.size * 0.5
	for i in verts.size():
		var v := verts[i] * (1.0 + rng.randf_range(-0.07, 0.07))
		verts[i] = Vector3(v.x * half.x, maxf(v.y + 0.85, 0.0) * half.y, v.z * half.z)
	var center := Vector3(0, half.y * 0.85, 0)
	for f in range(0, faces.size(), 3):
		var a := verts[faces[f]]
		var b := verts[faces[f + 1]]
		var c := verts[faces[f + 2]]
		var mid := (a + b + c) / 3.0
		var color := item.primary_color.lerp(item.secondary_color, rng.randf())
		MeshUtil.add_flat_tri(st, a, b, c, mid - center, MeshUtil.jitter(color, rng, 0.05))


## A few broad, dark leaves rising from a short brown root.
static func _add_java_fern(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var root_color := Color(0.32, 0.24, 0.16)
	var root_len := item.size.x * 0.35
	_add_tube(st, Vector3(-root_len, 0.04, 0), Vector3(root_len, 0.06, 0), 0.06, 0.05, 5, root_color, rng)
	var count := rng.randi_range(6, 8)
	for i in count:
		var angle := TAU * i / count + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var base := Vector3(rng.randf_range(-root_len, root_len), 0.08, 0.0)
		var length := item.size.y * rng.randf_range(0.65, 1.0)
		var width := item.size.x * rng.randf_range(0.24, 0.32)
		_add_leaf(st, base, out, rng.randf_range(0.2, 0.45), 0.55, length, width, 4, item, rng)


## Upright stems with pairs of small leaves, green at the bottom and red
## towards the top, like a stem plant growing towards the light.
## Upright stems with leaves in whorls of `per_node` at every node. Two big
## leaves per node is a Ludwigia; six fine needles a Cabomba.
static func _add_stem_plant(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator, per_node := 2, leaf_len := 0.42, leaf_w := 0.2, spacing := 0.17, leaf_lean := 0.95, leaf_droop := 0.35, stem_range := Vector2i(5, 7)) -> void:
	var stems := rng.randi_range(stem_range.x, stem_range.y)
	for i in stems:
		var angle := rng.randf() * TAU
		var base := Vector3(cos(angle), 0.0, sin(angle)) * sqrt(rng.randf()) * item.size.x * 0.3
		var height := item.size.y * rng.randf_range(0.7, 1.0)
		var lean := Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12)) * height
		var top := base + Vector3(0, height, 0) + lean
		_add_tube(st, base, top, 0.025, 0.015, 3, item.secondary_color.darkened(0.2), rng, false, false)
		var nodes := int(height / spacing)
		var turn := rng.randf() * TAU
		for j in range(1, nodes + 1):
			var t := float(j) / (nodes + 1)
			var at := base.lerp(top, t)
			var color0 := item.secondary_color.lerp(item.primary_color, t)
			var color1 := item.secondary_color.lerp(item.primary_color, minf(t + 0.25, 1.0))
			turn += PI / per_node
			for k in per_node:
				var a := turn + TAU * k / per_node
				var out := Vector3(cos(a), 0.0, sin(a))
				var size := lerpf(1.0, 0.7, t)
				_add_leaf_colored(st, at, out, leaf_lean, leaf_droop, leaf_len * size, leaf_w * size, 2, color0, color1, rng)



## A rosette of long, folded leaves arching outwards.
static func _add_sword_plant(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(9, 12)
	for i in count:
		var angle := TAU * i / count + rng.randf_range(-0.25, 0.25)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var lean := rng.randf_range(0.08, 0.28)
		var length := item.size.y * rng.randf_range(0.75, 1.05)
		var width := item.size.x * rng.randf_range(0.09, 0.13)
		_add_leaf(st, out * 0.08, out, lean, 0.45, length, width, 5, item, rng)


## A clump of short, thin blades. Many fine, widely spread blades make a
## carpet of hairgrass.
static func _add_grass_tuft(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator, count_range := Vector2i(18, 26), spread := 0.32, width_range := Vector2(0.04, 0.07), segments := 3) -> void:
	var count := rng.randi_range(count_range.x, count_range.y)
	for i in count:
		var angle := rng.randf() * TAU
		var dist := sqrt(rng.randf()) * item.size.x * spread
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var base := out * dist
		var length := item.size.y * rng.randf_range(0.5, 1.0)
		var width := item.size.x * rng.randf_range(width_range.x, width_range.y)
		_add_leaf(st, base, out.rotated(Vector3.UP, rng.randf_range(-0.6, 0.6)), rng.randf_range(0.05, 0.3), 0.5, length, width, segments, item, rng)


## A tapering leaf blade with a crease down the middle. It starts `lean`
## radians off vertical and bends `droop` radians further by the tip.
## Darker at the base, lighter at the tip.
static func _add_leaf(st: SurfaceTool, base: Vector3, out: Vector3, lean: float, droop: float, length: float, width: float, segments: int, item: DecorItem, rng: RandomNumberGenerator, shape := LeafShape.BLADE) -> void:
	_add_leaf_colored(st, base, out, lean, droop, length, width, segments, item.secondary_color, item.primary_color, rng, shape)


## The same leaf, going from `base_color` to `tip_color`. `shape` is its
## outline: a BLADE tapers from the base, an OVAL is widest in the middle,
## a RIBBON keeps its width up to a rounded tip.
static func _add_leaf_colored(st: SurfaceTool, base: Vector3, out: Vector3, lean: float, droop: float, length: float, width: float, segments: int, base_color: Color, tip_color: Color, rng: RandomNumberGenerator, shape := LeafShape.BLADE) -> void:
	var side := Vector3.UP.cross(out).normalized()
	var points := []
	var c := base
	for j in segments + 1:
		var t := float(j) / segments
		var tilt := lean + t * t * droop
		var along := Vector3.UP * cos(tilt) + out * sin(tilt)
		if j > 0:
			c += along * (length / segments)
		var w: float
		match shape:
			LeafShape.OVAL:
				w = width * pow(maxf(sin(PI * (0.06 + 0.94 * t)), 0.0), 0.7)
			LeafShape.RIBBON:
				w = width * (1.0 if t < 0.85 else lerpf(1.0, 0.25, (t - 0.85) / 0.15))
			_:
				w = width * (1.0 - t) * (0.6 + 0.4 * sin(PI * minf(t * 1.6 + 0.2, 1.0)))
		var normal := along.cross(side).normalized()
		points.append([c, c - side * w * 0.5, c + side * w * 0.5, c + normal * w * 0.18, t])
	for j in segments:
		var a: Array = points[j]
		var b: Array = points[j + 1]
		var t := (j + 0.5) / segments
		var ta: float = a[4]
		var tb: float = b[4]
		var color := MeshUtil.jitter(base_color.lerp(tip_color, t), rng, 0.04)
		_leaf_quad(st, a[1], a[3], b[3], b[1], Vector2(ta, -1), Vector2(ta, 0), Vector2(tb, 0), Vector2(tb, -1), color, color.darkened(0.15))
		_leaf_quad(st, a[3], a[2], b[2], b[3], Vector2(ta, 0), Vector2(ta, 1), Vector2(tb, 1), Vector2(tb, 0), color.lightened(0.05), color.darkened(0.1))
	st.set_uv(NO_UV)


## A leaf quad, seen from both sides, with leaf UV on its corners.
static func _leaf_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color, back_color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		n = (c - a).cross(d - a)
	_uv_tri(st, a, b, c, ua, ub, uc, n, color)
	_uv_tri(st, a, c, d, ua, uc, ud, n, color)
	_uv_tri(st, a, b, c, ua, ub, uc, -n, back_color)
	_uv_tri(st, a, c, d, ua, uc, ud, -n, back_color)


static func _uv_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, facing: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		return
	if n.dot(facing) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var tu := ub
		ub = uc
		uc = tu
		n = -n
	st.set_color(color)
	st.set_normal(n.normalized())
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_uv(uc)
	st.add_vertex(c)
	st.set_uv(ub)
	st.add_vertex(b)


# --- New plants ------------------------------------------------------------------

## Anubias: tough, broad oval leaves on short stalks, from a creeping root.
static func _add_anubias(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var root_len := item.size.x * 0.3
	_add_tube(st, Vector3(-root_len, 0.05, 0), Vector3(root_len, 0.07, rng.randf_range(-0.1, 0.1)), 0.07, 0.06, 5, item.secondary_color.lerp(Color(0.3, 0.25, 0.15), 0.6), rng)
	st.set_uv(NO_UV)
	var count := rng.randi_range(6, 9)
	for i in count:
		var angle := TAU * i / count + rng.randf_range(-0.35, 0.35)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var base := Vector3(rng.randf_range(-root_len, root_len), 0.08, 0.0)
		var stalk := item.size.y * rng.randf_range(0.3, 0.55)
		var tilt := rng.randf_range(0.35, 0.8)
		var tip := base + (Vector3.UP * cos(tilt) + out * sin(tilt)) * stalk
		_add_tube(st, base, tip, 0.025, 0.018, 3, item.secondary_color, rng, false, false)
		var length := item.size.x * rng.randf_range(0.3, 0.42)
		_add_leaf(st, tip, out, rng.randf_range(0.9, 1.3), 0.25, length, length * 0.62, 5, item, rng, LeafShape.OVAL)


## Vallisneria: tall, narrow ribbons that bend over near the top.
static func _add_vallisneria(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(11, 16)
	for i in count:
		var angle := rng.randf() * TAU
		var base := Vector3(cos(angle), 0.0, sin(angle)) * sqrt(rng.randf()) * item.size.x * 0.22
		var out := Vector3(cos(angle + rng.randf_range(-0.8, 0.8)), 0.0, sin(angle + rng.randf_range(-0.8, 0.8)))
		var length := item.size.y * rng.randf_range(0.6, 1.0)
		_add_leaf(st, base, out, rng.randf_range(0.02, 0.1), rng.randf_range(0.15, 0.45), length, item.size.x * rng.randf_range(0.06, 0.085), 9, item, rng, LeafShape.RIBBON)


## Tiger lotus: big, round leaves held out flat on long, thin stalks.
static func _add_tiger_lotus(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(5, 7)
	for i in count:
		var angle := TAU * i / count + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var low := i < 2
		var height := item.size.y * (rng.randf_range(0.1, 0.22) if low else rng.randf_range(0.35, 0.8))
		var tip := out * item.size.x * rng.randf_range(0.08, 0.2) + Vector3(0, height, 0)
		_add_tube(st, Vector3.ZERO, tip, 0.025, 0.018, 3, item.secondary_color.darkened(0.15), rng, false, false)
		var length := item.size.x * rng.randf_range(0.38, 0.5)
		_add_leaf(st, tip, out, rng.randf_range(1.25, 1.45), 0.12, length, length * 0.85, 5, item, rng, LeafShape.OVAL)


## Cryptocoryne: a low rosette of wavy, pointed oval leaves.
static func _add_cryptocoryne(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(8, 12)
	for i in count:
		var angle := TAU * i / count + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var length := item.size.y * rng.randf_range(0.65, 1.0)
		_add_leaf(st, out * 0.04, out, rng.randf_range(0.2, 0.6), 0.5, length, length * rng.randf_range(0.28, 0.36), 5, item, rng, LeafShape.OVAL)


# --- New rocks -------------------------------------------------------------------

## A cluster of six-sided crystals with pointed tips, on a lumpy base.
static func _add_quartz(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	_add_rock(st, Vector3(s.x * 0.75, s.y * 0.2, s.z * 0.75), Transform3D.IDENTITY, item, rng, false, 0.3, item.secondary_color.darkened(0.25))
	var count := rng.randi_range(5, 8)
	for i in count:
		var angle := rng.randf() * TAU
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var base := out * rng.randf_range(0.0, 0.22) * s.x + Vector3(0, s.y * 0.06, 0)
		var tilt := 0.05 if i == 0 else rng.randf_range(0.2, 0.65)
		var dir := Vector3.UP * cos(tilt) + out * sin(tilt)
		var height := s.y * (0.95 if i == 0 else rng.randf_range(0.35, 0.8))
		var r := s.x * (0.12 if i == 0 else rng.randf_range(0.06, 0.1))
		var color := MeshUtil.jitter(item.primary_color.lerp(item.secondary_color, rng.randf() * 0.6), rng, 0.04)
		var shoulder := base + dir * height * 0.78
		_add_tube(st, base, shoulder, r, r, 6, color, rng, true, false, rng.randf() * TAU)
		_add_tube(st, shoulder, base + dir * height, r, 0.0, 6, color.lightened(0.08), rng, false, false, 0.0)


## A loose heap of small, smooth pebbles in mixed colors.
static func _add_pebbles(st: SurfaceTool, item: DecorItem, rng: RandomNumberGenerator) -> void:
	var s := item.size
	var count := rng.randi_range(10, 15)
	for i in count:
		var angle := rng.randf() * TAU
		var dist := sqrt(rng.randf()) * 0.4
		var pos := Vector3(cos(angle) * dist * s.x, 0.0, sin(angle) * dist * s.z)
		var size := Vector3(rng.randf_range(0.18, 0.32) * s.x, rng.randf_range(0.5, 1.0) * s.y, rng.randf_range(0.15, 0.28) * s.z)
		var color := item.primary_color.lerp(item.secondary_color, rng.randf())
		_add_rock(st, size, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), pos), item, rng, false, 0.12, color)


# --- Shared shapes -------------------------------------------------------------

static func _axis_basis(a: Vector3, b: Vector3) -> Basis:
	var axis := (b - a).normalized()
	var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(axis).normalized()
	var y := axis.cross(x).normalized()
	return Basis(x, y, axis)


## Points on a circle around `center`, in the plane of the basis' X and Y.
static func _ring(center: Vector3, basis: Basis, radius: float, sides: int, offset: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for k in sides:
		var a := offset + TAU * k / sides
		points.append(center + basis.x * cos(a) * radius + basis.y * sin(a) * radius)
	return points


## A prism from a to b whose radius goes from r0 to r1. With r1 = 0 it's a cone.
static func _add_tube(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, sides: int, color: Color, rng: RandomNumberGenerator, cap_a := true, cap_b := true, offset := 0.0) -> void:
	var basis := _axis_basis(a, b)
	var ring_a := _ring(a, basis, r0, sides, offset)
	var ring_b := _ring(b, basis, r1, sides, offset)
	for k in sides:
		var k2 := (k + 1) % sides
		var mid := (ring_a[k] + ring_a[k2] + ring_b[k] + ring_b[k2]) * 0.25
		var axis_point := a + basis.z * basis.z.dot(mid - a)
		var c := MeshUtil.jitter(color, rng, 0.05)
		if r1 < 0.001:
			MeshUtil.add_flat_tri(st, ring_a[k], ring_a[k2], b, mid - axis_point, c)
		else:
			MeshUtil.add_flat_quad(st, ring_a[k], ring_a[k2], ring_b[k2], ring_b[k], mid - axis_point, c)
		if cap_a and r0 > 0.001:
			MeshUtil.add_flat_tri(st, a, ring_a[k], ring_a[k2], -basis.z, color.darkened(0.05))
		if cap_b and r1 > 0.001:
			MeshUtil.add_flat_tri(st, b, ring_b[k], ring_b[k2], basis.z, color.lightened(0.03))


static func _add_box(st: SurfaceTool, center: Vector3, size: Vector3, color: Color, rng: RandomNumberGenerator, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var c := []
	for i in 8:
		var corner := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		c.append(center + basis * corner)
	var faces := [
		[0, 2, 6, 4, Vector3.LEFT], [1, 5, 7, 3, Vector3.RIGHT],
		[0, 4, 5, 1, Vector3.DOWN], [2, 3, 7, 6, Vector3.UP],
		[0, 1, 3, 2, Vector3.FORWARD], [4, 6, 7, 5, Vector3.BACK],
	]
	for f: Array in faces:
		var facing: Vector3 = basis * f[4]
		MeshUtil.add_flat_quad(st, c[f[0]], c[f[1]], c[f[2]], c[f[3]], facing, MeshUtil.jitter(color, rng, 0.04))
