@tool
class_name Tank
extends Node3D
## A procedurally built low-poly aquarium: sand, glass, frame, water and light.
##
## Units: 1 unit = 10 cm. The node's origin is the inner bottom centre of the
## glass box. +Z is the front glass, which the orbit camera faces by default.
## Everything is rebuilt whenever a setting changes, also in the editor.

signal rebuilt

enum Preset { SMALL, MEDIUM, LARGE, CUSTOM }

const PRESET_SIZES := {
	Preset.SMALL: Vector3(8.0, 5.0, 4.0),
	Preset.MEDIUM: Vector3(12.0, 6.0, 5.0),
	Preset.LARGE: Vector3(18.0, 7.0, 7.0),
}
const PRESET_NAMES := {
	Preset.SMALL: "Small",
	Preset.MEDIUM: "Medium",
	Preset.LARGE: "Large",
	Preset.CUSTOM: "Custom",
}

const UNDERWATER_STATIC_SHADER := preload("res://shaders/underwater_static.gdshader")
const WATER_SURFACE_SHADER := preload("res://shaders/water_surface.gdshader")
const LIGHT_SHAFT_SHADER := preload("res://shaders/light_shaft.gdshader")

## How bright the rippling caustic light is, and how big its pattern.
@export_range(0.0, 3.0) var caustic_strength := 0.9:
	set(value):
		caustic_strength = value
		_update_shader_globals()
@export_range(0.1, 3.0) var caustic_scale := 0.8:
	set(value):
		caustic_scale = value
		_update_shader_globals()

## How hard the water flows, as if from a filter: 0 still, 1 strong.
## Plants lean and wave with it, and specks and bubbles drift along.
@export_range(0.0, 1.0) var current_strength := 0.35:
	set(value):
		current_strength = value
		_update_current()
## Which way the water flows, in degrees around the vertical, 0 = along +X.
@export_range(-180.0, 180.0) var current_angle := 15.0:
	set(value):
		current_angle = value
		_update_current()

signal current_changed

const SAND_CELL := 0.5
const SAND_INSET := 0.02   # keeps the sand off the glass to avoid z-fighting
const WATER_INSET := 0.01
const RIM_HEIGHT := 0.3
const RIM_OVERHANG := 0.05

const SAND_COLOR := Color(0.8, 0.7, 0.5)
const SAND_DEEP_COLOR := Color(0.62, 0.52, 0.38)
const PEBBLE_COLOR := Color(0.6, 0.58, 0.55)
const FRAME_COLOR := Color(0.07, 0.07, 0.08)

@export var preset: Preset = Preset.MEDIUM:
	set(value):
		preset = value
		_queue_rebuild()

## Inner size, used when the preset is Custom.
@export var custom_size := Vector3(12.0, 6.0, 5.0):
	set(value):
		custom_size = value.max(Vector3(2.0, 2.0, 2.0))
		_queue_rebuild()

## How much of the tank's height is filled with water.
@export_range(0.5, 0.97) var water_fill := 0.92:
	set(value):
		water_fill = value
		_queue_rebuild()

@export_range(0.02, 0.3) var glass_thickness := 0.08:
	set(value):
		glass_thickness = value
		_queue_rebuild()

@export_group("Substrate")
## Average sand thickness at the front glass.
@export_range(0.2, 2.0) var substrate_depth := 0.5:
	set(value):
		substrate_depth = value
		_queue_rebuild()

## Extra sand towards the back glass, as aquascapers do.
@export_range(0.0, 1.5) var substrate_slope := 0.6:
	set(value):
		substrate_slope = value
		_queue_rebuild()

@export_range(0.0, 0.6) var substrate_bumpiness := 0.2:
	set(value):
		substrate_bumpiness = value
		_queue_rebuild()

@export var substrate_seed := 7:
	set(value):
		substrate_seed = value
		_queue_rebuild()

var _rebuild_queued := false
var _water_cache := AABB()
var _water_frame := -1
var _generated: Node3D
var _heights := PackedFloat32Array()
var _grid := Vector2i(1, 1)


func _ready() -> void:
	_rebuild()
	GameSettings.current().changed.connect(apply_quality)


## Low quality (Settings): no light shadow or light rays, fewer specks.
func apply_quality() -> void:
	if not _generated:
		return
	var low := GameSettings.current().is_low()
	for child in _generated.get_children():
		if child is SpotLight3D:
			child.shadow_enabled = not low
		elif child.name.begins_with("LightShaft"):
			child.visible = not low
		elif child is CPUParticles3D and child.name == "Specks":
			var full: int = child.get_meta("full_amount", child.amount)
			child.set_meta("full_amount", full)
			var want := maxi(full / 3, 30) if low else full
			if child.amount != want:
				child.amount = want


# --- Public API -------------------------------------------------------------

func get_inner_size() -> Vector3:
	if preset == Preset.CUSTOM:
		return custom_size
	return PRESET_SIZES[preset]


func get_size_label() -> String:
	var s := get_inner_size() * 10.0
	return "%s — %d × %d × %d cm" % [PRESET_NAMES[preset], roundi(s.x), roundi(s.y), roundi(s.z)]


## Height of the water surface above the tank's origin.
func get_water_level() -> float:
	return get_inner_size().y * water_fill


## The water volume in the tank's local space, sand included.
func get_water_aabb() -> AABB:
	var s := get_inner_size()
	return AABB(Vector3(-s.x * 0.5, 0.0, -s.z * 0.5), Vector3(s.x, get_water_level(), s.z))


## Cached per frame: every fish asks for this several times a frame.
func get_global_water_aabb() -> AABB:
	var frame := Engine.get_process_frames()
	if frame != _water_frame or Engine.is_editor_hint():
		_water_cache = global_transform * get_water_aabb()
		_water_frame = frame
	return _water_cache


func is_point_in_water(global_point: Vector3) -> bool:
	var local := to_local(global_point)
	return get_water_aabb().has_point(local) and local.y > get_substrate_height(local.x, local.z)


## Sand height at a point given in the tank's local space.
func get_substrate_height(local_x: float, local_z: float) -> float:
	if _heights.is_empty():
		return substrate_depth
	var s := get_inner_size()
	var fx := clampf((local_x + s.x * 0.5) / s.x * _grid.x, 0.0, _grid.x)
	var fz := clampf((local_z + s.z * 0.5) / s.z * _grid.y, 0.0, _grid.y)
	var i := mini(int(fx), _grid.x - 1)
	var j := mini(int(fz), _grid.y - 1)
	var tx := fx - i
	var tz := fz - j
	var top := lerpf(_height_at(i, j), _height_at(i + 1, j), tx)
	var bottom := lerpf(_height_at(i, j + 1), _height_at(i + 1, j + 1), tx)
	return lerpf(top, bottom, tz)


## The middle of the open water, in global space. Cameras aim here.
func get_view_center() -> Vector3:
	return to_global(Vector3(0.0, (substrate_depth + get_water_level()) * 0.5, 0.0))


## Global height of the sand directly below (or above) a global point.
func get_floor_y_global(global_point: Vector3) -> float:
	var local := to_local(global_point)
	return to_global(Vector3(local.x, get_substrate_height(local.x, local.z), local.z)).y


## A random global point in open water, at least `margin` from the glass,
## sand and surface. `depth_range` picks the band of the water column:
## 0 = just above the sand, 1 = just below the surface.
func random_water_point(rng: RandomNumberGenerator, depth_range := Vector2(0.0, 1.0), margin := 0.3) -> Vector3:
	var s := get_inner_size()
	var x := rng.randf_range(-s.x * 0.5 + margin, s.x * 0.5 - margin)
	var z := rng.randf_range(-s.z * 0.5 + margin, s.z * 0.5 - margin)
	var bottom := get_substrate_height(x, z) + margin
	var top := maxf(bottom, get_water_level() - margin)
	var y := lerpf(bottom, top, rng.randf_range(depth_range.x, depth_range.y))
	return to_global(Vector3(x, y, z))


# --- Building ---------------------------------------------------------------

func _queue_rebuild() -> void:
	if not is_inside_tree() or _rebuild_queued:
		return
	_rebuild_queued = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	_water_frame = -1
	var old := get_node_or_null("Generated")
	if old:
		remove_child(old)
		old.free()
	_generated = Node3D.new()
	_generated.name = "Generated"
	add_child(_generated)

	var s := get_inner_size()
	_build_substrate(s)
	_build_glass(s)
	_build_frame(s)
	_build_water(s)
	_build_light(s)
	_build_particles(s)
	_update_shader_globals()
	apply_quality()
	rebuilt.emit()


## Tiny specks drifting through the water, catching the light.
func _build_particles(s: Vector3) -> void:
	var speck_mat := StandardMaterial3D.new()
	speck_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	speck_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	speck_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	speck_mat.albedo_color = Color(0.92, 0.96, 0.88, 0.4)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.018)
	quad.material = speck_mat
	var water := get_water_aabb()
	var specks := CPUParticles3D.new()
	specks.name = "Specks"
	specks.mesh = quad
	specks.amount = clampi(roundi(s.x * s.z * 2.0), 60, 260)
	specks.lifetime = 14.0
	specks.preprocess = 14.0
	specks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	specks.emission_box_extents = water.size * 0.5 - Vector3(0.1, 0.1, 0.1)
	specks.position = water.get_center()
	specks.direction = Vector3.UP
	specks.spread = 180.0
	specks.gravity = Vector3(0.0, -0.01, 0.0) + global_basis.inverse() * get_current_drift() * 0.15
	specks.initial_velocity_min = 0.01
	specks.initial_velocity_max = 0.05
	specks.scale_amount_min = 0.6
	specks.scale_amount_max = 1.4
	specks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(specks)


## Tells every underwater shader where the water is.
func _update_shader_globals() -> void:
	if not is_inside_tree():
		return
	var box := global_transform * get_water_aabb()
	RenderingServer.global_shader_parameter_set(&"water_box_min", box.position)
	RenderingServer.global_shader_parameter_set(&"water_box_max", box.end)
	RenderingServer.global_shader_parameter_set(&"caustic_strength", caustic_strength)
	RenderingServer.global_shader_parameter_set(&"caustic_scale", caustic_scale)
	_update_current()


## Which way the water flows, in global X / Z.
func get_current_direction() -> Vector2:
	var local := Vector3(cos(deg_to_rad(current_angle)), 0.0, -sin(deg_to_rad(current_angle)))
	var g := global_basis * local
	return Vector2(g.x, g.z).normalized() if Vector2(g.x, g.z).length() > 0.001 else Vector2.RIGHT


## A drift velocity for things floating in the water, in units per second.
func get_current_drift() -> Vector3:
	var d := get_current_direction()
	return Vector3(d.x, 0.0, d.y) * current_strength * 0.25


func _update_current() -> void:
	if not is_inside_tree():
		return
	RenderingServer.global_shader_parameter_set(&"current_dir", get_current_direction())
	RenderingServer.global_shader_parameter_set(&"current_strength", current_strength)
	var specks := _generated.get_node_or_null("Specks") as CPUParticles3D if _generated else null
	if specks:
		specks.gravity = Vector3(0.0, -0.01, 0.0) + global_basis.inverse() * get_current_drift() * 0.15
	current_changed.emit()


func _height_at(i: int, j: int) -> float:
	return _heights[j * (_grid.x + 1) + i]


func _grid_point(i: int, j: int, s: Vector3) -> Vector3:
	var w := s.x - SAND_INSET * 2.0
	var d := s.z - SAND_INSET * 2.0
	return Vector3(-w * 0.5 + w * i / _grid.x, _height_at(i, j), -d * 0.5 + d * j / _grid.y)


func _build_substrate(s: Vector3) -> void:
	_grid = Vector2i(maxi(2, ceili(s.x / SAND_CELL)), maxi(2, ceili(s.z / SAND_CELL)))
	var noise := FastNoiseLite.new()
	noise.seed = substrate_seed
	noise.frequency = 0.22
	_heights.resize((_grid.x + 1) * (_grid.y + 1))
	for j in _grid.y + 1:
		var toward_back := 1.0 - float(j) / _grid.y
		for i in _grid.x + 1:
			var x := s.x * float(i) / _grid.x
			var z := s.z * float(j) / _grid.y
			var h := substrate_depth + toward_back * toward_back * substrate_slope
			h += noise.get_noise_2d(x, z) * substrate_bumpiness
			_heights[j * (_grid.x + 1) + i] = maxf(h, 0.1)

	var rng := RandomNumberGenerator.new()
	rng.seed = substrate_seed
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Top surface, with the diagonal flipped every other cell so it looks less grid-like.
	for j in _grid.y:
		for i in _grid.x:
			var p00 := _grid_point(i, j, s)
			var p10 := _grid_point(i + 1, j, s)
			var p01 := _grid_point(i, j + 1, s)
			var p11 := _grid_point(i + 1, j + 1, s)
			if (i + j) % 2 == 0:
				MeshUtil.add_flat_tri(st, p00, p10, p11, Vector3.UP, _sand_face_color(rng))
				MeshUtil.add_flat_tri(st, p00, p11, p01, Vector3.UP, _sand_face_color(rng))
			else:
				MeshUtil.add_flat_tri(st, p00, p10, p01, Vector3.UP, _sand_face_color(rng))
				MeshUtil.add_flat_tri(st, p10, p11, p01, Vector3.UP, _sand_face_color(rng))

	# Side skirts: the sand's cross-section, seen through the glass.
	for i in _grid.x:
		_add_skirt(st, _grid_point(i, _grid.y, s), _grid_point(i + 1, _grid.y, s), Vector3.BACK, rng)
		_add_skirt(st, _grid_point(i, 0, s), _grid_point(i + 1, 0, s), Vector3.FORWARD, rng)
	for j in _grid.y:
		_add_skirt(st, _grid_point(0, j, s), _grid_point(0, j + 1, s), Vector3.LEFT, rng)
		_add_skirt(st, _grid_point(_grid.x, j, s), _grid_point(_grid.x, j + 1, s), Vector3.RIGHT, rng)

	var mesh := st.commit()
	var sand_mat := ShaderMaterial.new()
	sand_mat.shader = UNDERWATER_STATIC_SHADER
	sand_mat.set_shader_parameter("srgb_vertex_colors", true)
	sand_mat.set_shader_parameter("roughness_value", 1.0)
	mesh.surface_set_material(0, sand_mat)
	var mi := MeshInstance3D.new()
	mi.name = "Substrate"
	mi.mesh = mesh
	_generated.add_child(mi)

	var body := MeshUtil.static_body(Layers.SUBSTRATE, "SubstrateBody")
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	_generated.add_child(body)


## Two bands per skirt segment: a light top layer and darker sand underneath.
func _add_skirt(st: SurfaceTool, a: Vector3, b: Vector3, facing: Vector3, rng: RandomNumberGenerator) -> void:
	var band := 0.18
	var a_mid := Vector3(a.x, maxf(a.y - band, 0.0), a.z)
	var b_mid := Vector3(b.x, maxf(b.y - band, 0.0), b.z)
	var a_bot := Vector3(a.x, 0.0, a.z)
	var b_bot := Vector3(b.x, 0.0, b.z)
	MeshUtil.add_flat_quad(st, a, b, b_mid, a_mid, facing, MeshUtil.jitter(SAND_COLOR, rng, 0.03))
	MeshUtil.add_flat_quad(st, a_mid, b_mid, b_bot, a_bot, facing, MeshUtil.jitter(SAND_DEEP_COLOR, rng, 0.04))


func _sand_face_color(rng: RandomNumberGenerator) -> Color:
	if rng.randf() < 0.07:
		return MeshUtil.jitter(PEBBLE_COLOR, rng, 0.08)
	return MeshUtil.jitter(SAND_COLOR, rng, 0.045)


func _build_glass(s: Vector3) -> void:
	var t := glass_thickness
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.82, 0.95, 1.0, 0.06)
	mat.roughness = 0.04
	mat.metallic_specular = 0.5

	var body := MeshUtil.static_body(Layers.GLASS, "GlassBody")
	_generated.add_child(body)
	var panels := [
		["Front", Vector3(s.x + 2.0 * t, s.y, t), Vector3(0.0, s.y * 0.5, s.z * 0.5 + t * 0.5)],
		["Back", Vector3(s.x + 2.0 * t, s.y, t), Vector3(0.0, s.y * 0.5, -s.z * 0.5 - t * 0.5)],
		["Left", Vector3(t, s.y, s.z), Vector3(-s.x * 0.5 - t * 0.5, s.y * 0.5, 0.0)],
		["Right", Vector3(t, s.y, s.z), Vector3(s.x * 0.5 + t * 0.5, s.y * 0.5, 0.0)],
		["Bottom", Vector3(s.x + 2.0 * t, t, s.z + 2.0 * t), Vector3(0.0, -t * 0.5, 0.0)],
	]
	for panel: Array in panels:
		var size: Vector3 = panel[1]
		var pos: Vector3 = panel[2]
		var mi := MeshUtil.box(size, pos, mat, str(panel[0]) + "Glass")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_generated.add_child(mi)
		MeshUtil.add_box_collider(body, size, pos)


## Black trim around the top and bottom edges, like a rimmed tank.
func _build_frame(s: Vector3) -> void:
	var t := glass_thickness
	var mat := MeshUtil.solid(FRAME_COLOR, 0.5)
	var w := t + RIM_OVERHANG * 2.0
	var outer_x := s.x + 2.0 * t + RIM_OVERHANG * 2.0
	var outer_z := s.z + 2.0 * t + RIM_OVERHANG * 2.0
	var bottom_h := RIM_HEIGHT + t
	for rim: Array in [[s.y - RIM_HEIGHT * 0.5, RIM_HEIGHT, "Top"], [bottom_h * 0.5 - t, bottom_h, "Bottom"]]:
		var y: float = rim[0]
		var h: float = rim[1]
		var prefix: String = rim[2]
		var parts := [
			MeshUtil.box(Vector3(outer_x, h, w), Vector3(0.0, y, s.z * 0.5 + t * 0.5), mat, prefix + "RimFront"),
			MeshUtil.box(Vector3(outer_x, h, w), Vector3(0.0, y, -s.z * 0.5 - t * 0.5), mat, prefix + "RimBack"),
			MeshUtil.box(Vector3(w, h, outer_z), Vector3(-s.x * 0.5 - t * 0.5, y, 0.0), mat, prefix + "RimLeft"),
			MeshUtil.box(Vector3(w, h, outer_z), Vector3(s.x * 0.5 + t * 0.5, y, 0.0), mat, prefix + "RimRight"),
		]
		for part: MeshInstance3D in parts:
			# No shadows: the top rim would draw a dark outline on the sand.
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_generated.add_child(part)


func _build_water(s: Vector3) -> void:
	var level := get_water_level()

	var surface_mat := ShaderMaterial.new()
	surface_mat.shader = WATER_SURFACE_SHADER
	var plane := PlaneMesh.new()
	plane.size = Vector2(s.x - WATER_INSET * 2.0, s.z - WATER_INSET * 2.0)
	# Enough triangles for the waves to show as facets.
	plane.subdivide_width = ceili(s.x / 0.6)
	plane.subdivide_depth = ceili(s.z / 0.6)
	plane.material = surface_mat
	var surface := MeshInstance3D.new()
	surface.name = "WaterSurface"
	surface.mesh = plane
	surface.position.y = level
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(surface)

	# A tinted box that colors everything behind the glass. Its faces point
	# outwards, so it disappears on its own once a camera is inside the water.
	var volume_mat := StandardMaterial3D.new()
	volume_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	volume_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	volume_mat.albedo_color = Color(0.12, 0.5, 0.6, 0.22)
	var volume_h := level - 0.02
	var volume := MeshUtil.box(
		Vector3(s.x - WATER_INSET * 2.0, volume_h, s.z - WATER_INSET * 2.0),
		Vector3(0.0, volume_h * 0.5, 0.0), volume_mat, "WaterVolume")
	volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(volume)


## An LED bar resting on the side rims, with a spot light shining into the water.
func _build_light(s: Vector3) -> void:
	var t := glass_thickness
	var bar_z := -s.z * 0.12
	var bar_y := s.y + 0.3
	var bar_len := s.x + 2.0 * t + RIM_OVERHANG * 2.0
	var housing := MeshUtil.solid(Color(0.12, 0.12, 0.13), 0.35)
	var bracket_w := t + RIM_OVERHANG * 2.0
	# The bar casts no shadow: the room's sun would otherwise draw a stripe across the sand.
	var bar := MeshUtil.box(Vector3(bar_len, 0.12, 0.7), Vector3(0.0, bar_y, bar_z), housing, "LightBar")
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(bar)
	for side in [-1.0, 1.0]:
		var x: float = side * (s.x * 0.5 + t * 0.5)
		_generated.add_child(MeshUtil.box(Vector3(bracket_w, 0.26, 0.7), Vector3(x, s.y + 0.11, bar_z), housing, "LightBracket"))

	var led_mat := StandardMaterial3D.new()
	led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	led_mat.albedo_color = Color(0.9, 0.97, 1.0)
	led_mat.emission_enabled = true
	led_mat.emission = Color(0.8, 0.92, 1.0)
	led_mat.emission_energy_multiplier = 2.5
	var strip := MeshUtil.box(Vector3(s.x * 0.92, 0.03, 0.4), Vector3(0.0, bar_y - 0.07, bar_z), led_mat, "LedStrip")
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(strip)

	var spot := SpotLight3D.new()
	spot.name = "TankLight"
	spot.position = Vector3(0.0, bar_y - 0.12, bar_z)
	spot.rotation_degrees.x = -90.0
	var drop := spot.position.y - substrate_depth
	var reach := Vector2(s.x * 0.5, s.z * 0.5 + absf(bar_z)).length()
	spot.spot_angle = clampf(rad_to_deg(atan2(reach, drop)) + 6.0, 30.0, 80.0)
	spot.spot_angle_attenuation = 0.6
	spot.spot_range = drop * 2.2
	spot.light_color = Color(0.9, 0.96, 1.0)
	spot.light_energy = 1.1
	spot.shadow_enabled = true
	spot.shadow_bias = 0.1
	spot.shadow_normal_bias = 2.0
	_generated.add_child(spot)

	# Soft rays of light falling from the bar into the water.
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var level := get_water_level()
	var count := maxi(3, roundi(s.x / 2.2))
	for i in count:
		var shaft_mat := ShaderMaterial.new()
		shaft_mat.shader = LIGHT_SHAFT_SHADER
		shaft_mat.set_shader_parameter("seed", rng.randf())
		shaft_mat.set_shader_parameter("intensity", rng.randf_range(0.06, 0.11))
		var quad := QuadMesh.new()
		quad.size = Vector2(rng.randf_range(0.7, 1.4), level - substrate_depth)
		quad.material = shaft_mat
		var shaft := MeshInstance3D.new()
		shaft.name = "LightShaft"
		shaft.mesh = quad
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var x := lerpf(-s.x * 0.42, s.x * 0.42, (i + rng.randf_range(0.2, 0.8)) / count)
		shaft.position = Vector3(x, substrate_depth + quad.size.y * 0.5, bar_z + rng.randf_range(-0.5, 0.8))
		_generated.add_child(shaft)
