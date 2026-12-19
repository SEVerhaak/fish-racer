@tool
class_name FishMeshBuilder
## Builds a low-poly, flat-shaded fish mesh from a FishSpecies.
##
## The fish points down -Z (Godot's forward): the nose is at z = -length / 2
## and the tail tip at z = +length / 2. The swim shader relies on that.
## Meshes are cached per species, so every fish of a kind shares one mesh.
##
## There are no colors in the mesh. Each vertex records where it is on the
## fish (see fish_swim.gdshader), and the shader paints the markings.

const SIDES := 6   # hexagonal cross-section: a ridge on the back and the belly
## Rings along the body (0 = nose, 1 = where the tail fin starts): position, radius, vertical offset.
const RINGS := [
	[0.0, 0.0, -0.08],
	[0.12, 0.62, -0.02],
	[0.38, 1.0, 0.04],
	[0.7, 0.72, 0.02],
	[1.0, 0.2, 0.0],
]
enum Part { BODY, TAIL, DORSAL, ANAL, PAIRED, EYE, SWORD }

static var _cache := {}
static var _species: FishSpecies


static func get_mesh(species: FishSpecies) -> ArrayMesh:
	var key := species.get_instance_id()
	if not _cache.has(key):
		_cache[key] = build(species)
	return _cache[key]


## Drops the cached mesh, for when a species was edited.
static func clear_cache() -> void:
	_cache.clear()


static func build(species: FishSpecies) -> ArrayMesh:
	_species = species
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_body(st, _ring_points())
	if species.tail_shape == FishSpecies.TailShape.FAN:
		_add_fan_tail(st)
	else:
		_add_forked_tail(st)
	_add_sword(st)
	_add_eyes(st)
	_add_fins(st)
	return st.commit()


# --- Building blocks ------------------------------------------------------------

## One flat triangle, wound to face `facing`, with the marking coordinates.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, facing: Vector3, part: int, ea := 0.0, eb := 0.0, ec := 0.0) -> void:
	var n := (b - a).cross(c - a)
	if n.dot(facing) < 0.0:
		var tmp := b
		b = c
		c = tmp
		var te := eb
		eb = ec
		ec = te
		n = -n
	st.set_normal(n.normalized())
	for vert: Array in [[a, ea], [c, ec], [b, eb]]:
		var p: Vector3 = vert[0]
		st.set_uv(Vector2(p.z / _species.length + 0.5, p.y / (_species.body_height * 0.5)))
		st.set_uv2(Vector2(part, vert[1]))
		st.add_vertex(p)


## Fins are single sheets, so each triangle is added once per side. `ea`..`ec`
## say how far out towards the fin's edge each corner is.
static func _fin_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, part: int, ea: float, eb: float, ec: float) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	_tri(st, a, b, c, n, part, ea, eb, ec)
	_tri(st, a, b, c, -n, part, ea, eb, ec)


static func _body_length() -> float:
	return _species.length * (1.0 - _species.tail_size)


static func _ring_z(u: float) -> float:
	return -_species.length * 0.5 + u * _body_length()


## Body radius (0..1) and vertical offset at a point along the body, between rings.
static func _profile_at(u: float) -> Vector2:
	for i in RINGS.size() - 1:
		var a: Array = RINGS[i]
		var b: Array = RINGS[i + 1]
		if u <= b[0]:
			var t := inverse_lerp(a[0], b[0], u)
			return Vector2(lerpf(a[1], b[1], t), lerpf(a[2], b[2], t))
	var last: Array = RINGS[RINGS.size() - 1]
	return Vector2(last[1], last[2])


## Top and bottom of the body at `u`.
static func _back_y(u: float) -> float:
	var p := _profile_at(u)
	return _species.body_height * (0.5 * p.x + p.y)


static func _belly_y(u: float) -> float:
	var p := _profile_at(u)
	return _species.body_height * (-0.5 * p.x + p.y)


static func _ring_points() -> Array:
	var rings := []
	for ring: Array in RINGS:
		var r: float = ring[1]
		var y_off: float = ring[2] * _species.body_height
		var z := _ring_z(ring[0])
		var points := PackedVector3Array()
		for k in SIDES:
			var a := PI * 0.5 - TAU * k / SIDES
			points.append(Vector3(cos(a) * _species.body_width * 0.5 * r, sin(a) * _species.body_height * 0.5 * r + y_off, z))
		rings.append(points)
	return rings


# --- Body -------------------------------------------------------------------------

static func _add_body(st: SurfaceTool, rings: Array) -> void:
	for i in rings.size() - 1:
		var a: PackedVector3Array = rings[i]
		var b: PackedVector3Array = rings[i + 1]
		var axis := Vector3(0.0, (a[0].y + a[3].y + b[0].y + b[3].y) * 0.25, (a[0].z + b[0].z) * 0.5)
		for k in SIDES:
			var k2 := (k + 1) % SIDES
			if i == 0:
				# The nose: all points of the first ring meet at the tip.
				var tip := a[0]
				var outward := (b[k] + b[k2]) * 0.5 - Vector3(0.0, tip.y, tip.z)
				_tri(st, tip, b[k], b[k2], outward + Vector3(0, 0, -0.3), Part.BODY)
			else:
				var center := (a[k] + a[k2] + b[k] + b[k2]) * 0.25
				_tri(st, a[k], a[k2], b[k2], center - axis, Part.BODY)
				_tri(st, a[k], b[k2], b[k], center - axis, Part.BODY)
	# Close the back of the body where the tail fin attaches.
	var last: PackedVector3Array = rings[rings.size() - 1]
	var cap := Vector3(0.0, 0.0, last[0].z)
	for k in SIDES:
		_tri(st, cap, last[k], last[(k + 1) % SIDES], Vector3.BACK, Part.BODY)


## A tiny pyramid on each side of the head.
static func _add_eyes(st: SurfaceTool) -> void:
	var u := 0.17
	var profile := _profile_at(u)
	var h := _species.body_height
	var size := h * 0.11
	var y := profile.y * h + h * 0.12 * profile.x
	var z := _ring_z(u)
	var surface_x := _species.body_width * 0.5 * profile.x * 0.9
	for side in [-1.0, 1.0]:
		var c := Vector3(side * surface_x, y, z)
		var apex := c + Vector3(side * size * 0.8, 0.0, 0.0)
		var ring := [c + Vector3(0, size, 0), c + Vector3(0, 0, size), c + Vector3(0, -size, 0), c + Vector3(0, 0, -size)]
		for k in 4:
			var p: Vector3 = ring[k]
			var q: Vector3 = ring[(k + 1) % 4]
			_tri(st, apex, p, q, Vector3(side, 0, 0) + ((p + q) * 0.5 - c), Part.EYE)


# --- Tails ------------------------------------------------------------------------

static func _tail_root() -> float:
	return _ring_z(1.0) - 0.02 * _species.length


static func _tail_tip_h() -> float:
	return _species.body_height * 0.5 * _species.tail_spread * 1.1


static func _add_forked_tail(st: SurfaceTool) -> void:
	var z0 := _tail_root()
	var z_tip := _species.length * 0.5
	var base_h := _species.body_height * 0.5 * 0.24
	var tip_h := _tail_tip_h()
	var base_top := Vector3(0.0, base_h, z0)
	var base_bottom := Vector3(0.0, -base_h, z0)
	var tip_top := Vector3(0.0, tip_h, z_tip)
	var tip_bottom := Vector3(0.0, -tip_h, z_tip)
	var notch := Vector3(0.0, 0.0, z0 + (z_tip - z0) * 0.55)
	_fin_tri(st, base_top, tip_top, notch, Part.TAIL, 0.0, 1.0, 0.6)
	_fin_tri(st, base_top, notch, base_bottom, Part.TAIL, 0.0, 0.6, 0.0)
	_fin_tri(st, base_bottom, notch, tip_bottom, Part.TAIL, 0.0, 0.6, 1.0)


## A rounded fan: triangles from the tail root out to a curved edge.
static func _add_fan_tail(st: SurfaceTool) -> void:
	var z0 := _tail_root()
	var tail_len := _species.length * 0.5 - z0
	var base_h := _species.body_height * 0.5 * 0.24
	var tip_h := _tail_tip_h()
	var base_top := Vector3(0.0, base_h, z0)
	var base_bottom := Vector3(0.0, -base_h, z0)
	var steps := 8
	var edge := []
	for i in steps + 1:
		var t := float(i) / steps
		edge.append(Vector3(0.0, lerpf(tip_h, -tip_h, t), z0 + tail_len * (0.72 + 0.28 * sin(PI * t))))
	for i in steps:
		var root := base_top if i < steps / 2 else base_bottom
		_fin_tri(st, root, edge[i], edge[i + 1], Part.TAIL, 0.0, 1.0, 1.0)
	_fin_tri(st, base_top, edge[steps / 2], base_bottom, Part.TAIL, 0.0, 1.0, 0.0)


## A swordtail's sword: a narrow blade along the lower edge of the tail.
static func _add_sword(st: SurfaceTool) -> void:
	if _species.sword_length <= 0.0:
		return
	var z0 := _tail_root()
	var z_tip := _species.length * 0.5
	var tip_h := _tail_tip_h()
	var a := Vector3(0.0, -tip_h * 0.55, lerpf(z0, z_tip, 0.45))
	var b := Vector3(0.0, -tip_h * 0.95, z_tip)
	var c := Vector3(0.0, -tip_h * 0.6, z_tip)
	var point := Vector3(0.0, -tip_h * 0.82, z_tip + _species.sword_length * _species.length)
	_fin_tri(st, a, b, c, Part.SWORD, 0.5, 1.0, 1.0)
	_fin_tri(st, c, b, point, Part.SWORD, 1.0, 1.0, 1.0)


# --- Fins -------------------------------------------------------------------------

## A fin along the back or belly between `u0` and `u1`: a swept triangle,
## or with `sail` a four-sided fin whose front is nearly as tall as its back.
static func _add_long_fin(st: SurfaceTool, part: int, u0: float, u1: float, size: float, sail: float, up: bool) -> void:
	var h := _species.body_height
	var dir := 1.0 if up else -1.0
	var y_at := func(u: float) -> float: return _back_y(u) - 0.01 if up else _belly_y(u) + 0.01
	var a := Vector3(0.0, y_at.call(u0), _ring_z(u0))
	var b := Vector3(0.0, y_at.call(u1), _ring_z(u1))
	var tip_u := minf(u1 + 0.06, 1.0)
	var reach := h * size
	var back_tip := Vector3(0.0, (maxf(a.y, b.y) if up else minf(a.y, b.y)) + dir * reach, _ring_z(tip_u))
	if sail <= 0.01:
		_fin_tri(st, a, back_tip, b, part, 0.0, 1.0, 0.0)
		return
	var front_tip := Vector3(0.0, a.y + dir * reach * sail, _ring_z(lerpf(u0, u1, 0.15)))
	_fin_tri(st, a, front_tip, back_tip, part, 0.0, 1.0, 1.0)
	_fin_tri(st, a, back_tip, b, part, 0.0, 1.0, 0.0)


static func _add_fins(st: SurfaceTool) -> void:
	var s := _species
	var h := s.body_height
	if s.dorsal_size > 0.0:
		_add_long_fin(st, Part.DORSAL, s.dorsal_start, s.dorsal_end, s.dorsal_size, s.dorsal_sail, true)
	if s.anal_size > 0.0:
		_add_long_fin(st, Part.ANAL, s.anal_start, s.anal_end, s.anal_size, s.anal_sail, false)

	# Pectoral fins just behind the head, angled out and back.
	var up := 0.26
	var prof := _profile_at(up)
	var z := _ring_z(up)
	var y := prof.y * h - h * 0.12 * prof.x
	var x := s.body_width * 0.5 * prof.x * 0.85
	var fin_len := s.length * 0.14
	for side in [-1.0, 1.0]:
		var root_a := Vector3(side * x, y, z)
		var root_b := Vector3(side * x, y - h * 0.06, z + fin_len * 0.5)
		var tip := Vector3(side * (x + fin_len * 0.55), y - h * 0.18, z + fin_len)
		_fin_tri(st, root_a, tip, root_b, Part.PAIRED, 0.0, 1.0, 0.0)

	# Gourami feelers: long, thin threads from under the chest, trailing back.
	if s.feeler_length > 0.0:
		var fu := 0.3
		var fz := _ring_z(fu)
		var fy := _belly_y(fu) + h * 0.05
		var length := s.feeler_length * s.length
		for side in [-1.0, 1.0]:
			var root := Vector3(side * s.body_width * 0.15, fy, fz)
			var mid := root + Vector3(side * s.body_width * 0.35, -length * 0.3, length * 0.45)
			var tip := root + Vector3(side * s.body_width * 0.5, -length * 0.45, length * 0.95)
			var w := Vector3(0.0, 0.0, maxf(s.length * 0.025, 0.008))
			_fin_tri(st, root, root + w, mid, Part.PAIRED, 0.0, 0.0, 0.5)
			_fin_tri(st, mid, root + w, mid + w * 0.6, Part.PAIRED, 0.5, 0.0, 0.5)
			_fin_tri(st, mid, mid + w * 0.6, tip, Part.PAIRED, 0.5, 0.5, 1.0)
