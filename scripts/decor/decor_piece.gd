class_name DecorPiece
extends Node3D
## One placed decoration in the tank. Its look comes from its DecorItem and
## variant. It has a collision body, so it can be clicked, stacked on and,
## when solid, bumped into.

const OUTLINE_SHADER := preload("res://shaders/selection_outline.gdshader")

var item: DecorItem
var variant := 0
## Stays the same for the piece's whole life, also across undo and redo.
var uid := 0
## Sand height under the piece when it was placed, in tank space. Used to
## re-seat it when the tank is rebuilt.
var base_floor := 0.0
## Which of the item's color forms this piece has. -1 picks one at random.
var morph := -1
## Seeds this piece's own small differences in color and markings. -1 picks one.
var look_seed := -1

var mesh_instance: MeshInstance3D
var body: StaticBody3D

const BUBBLE_SPEED := 1.3
const BUBBLE_LIFT := 0.5   # bubbles speed up as they rise
var _bubbles: CPUParticles3D
var _bubble_check := 0.0


func _ready() -> void:
	var rng := GameRandom.make()
	if morph < 0:
		morph = item.pick_morph(rng)
	if look_seed < 0:
		look_seed = rng.randi() % 1000000
	var mesh := DecorMeshBuilder.get_mesh(item, variant, morph)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	mesh_instance.mesh = mesh
	mesh_instance.material_override = DecorMeshBuilder.make_material(item, morph, look_seed)
	add_child(mesh_instance)

	body = MeshUtil.static_body(get_collision_layer(), "Body")
	# Plants get their outline as a hull, which is much easier to click than
	# thin leaves. Solid pieces use whichever shape their item asks for.
	var parts := DecorMeshBuilder.get_parts(item, variant)
	if item.solid and item.collision == DecorItem.CollisionKind.PARTS and not parts.is_empty():
		for points: PackedVector3Array in parts:
			var part := CollisionShape3D.new()
			var hull := ConvexPolygonShape3D.new()
			hull.points = points
			part.shape = hull
			body.add_child(part)
	else:
		var cs := CollisionShape3D.new()
		if item.solid and item.collision == DecorItem.CollisionKind.MESH:
			cs.shape = mesh.create_trimesh_shape()
		else:
			cs.shape = mesh.create_convex_shape(true, false)
		body.add_child(cs)
	add_child(body)
	if item.bubbles:
		_make_bubbles(mesh.get_aabb().end.y)
	set_process(item.bubbles)


## Keeps the bubbles' lifetime matched to the distance up to the surface,
## also after the piece is moved or the tank is resized.
func _process(delta: float) -> void:
	_bubble_check -= delta
	if _bubble_check > 0.0 or _bubbles == null:
		return
	_bubble_check = 0.5
	var manager := get_parent() as DecorManager
	if manager == null or manager.tank == null:
		return
	var rise := maxf(0.2, manager.tank.get_global_water_aabb().end.y - _bubbles.global_position.y)
	var lifetime := (-BUBBLE_SPEED + sqrt(BUBBLE_SPEED * BUBBLE_SPEED + 2.0 * BUBBLE_LIFT * rise)) / BUBBLE_LIFT
	# Bubbles drift downstream a little on their way up.
	_bubbles.gravity = Vector3(0.0, BUBBLE_LIFT, 0.0) + manager.tank.get_current_drift() * 0.6
	if absf(_bubbles.lifetime - lifetime) > 0.05:
		_bubbles.lifetime = lifetime
		_bubbles.amount = clampi(roundi(lifetime * 14.0), 8, 80)


func _make_bubbles(top: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.85, 0.95, 1.0, 0.45)
	mat.roughness = 0.05
	mat.metallic_specular = 1.0
	mat.rim_enabled = true
	mat.rim = 0.8
	var sphere := SphereMesh.new()
	sphere.radius = 0.05
	sphere.height = 0.1
	sphere.radial_segments = 6
	sphere.rings = 3
	sphere.material = mat
	_bubbles = CPUParticles3D.new()
	_bubbles.name = "Bubbles"
	_bubbles.mesh = sphere
	_bubbles.local_coords = false
	_bubbles.amount = 30
	_bubbles.lifetime = 2.0
	_bubbles.position = Vector3(0.0, top, 0.0)
	_bubbles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_bubbles.emission_sphere_radius = 0.12
	_bubbles.direction = Vector3.UP
	_bubbles.spread = 7.0
	_bubbles.initial_velocity_min = BUBBLE_SPEED * 0.95
	_bubbles.initial_velocity_max = BUBBLE_SPEED * 1.05
	_bubbles.gravity = Vector3(0.0, BUBBLE_LIFT, 0.0)
	_bubbles.scale_amount_min = 0.4
	_bubbles.scale_amount_max = 1.3
	_bubbles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_bubbles)


func get_collision_layer() -> int:
	return Layers.DECOR if item.solid else Layers.PLANTS


## Turns collisions off while the piece is being moved, so it can't get in its own way.
func set_collision_enabled(enabled: bool) -> void:
	if body:
		body.collision_layer = get_collision_layer() if enabled else 0


func get_global_aabb() -> AABB:
	return global_transform * mesh_instance.mesh.get_aabb()


func set_highlighted(on: bool) -> void:
	if not on or item.sway > 0.0:
		# Swaying plants move away from a still outline, so they only get the marker.
		mesh_instance.material_overlay = null
		return
	var mat := ShaderMaterial.new()
	mat.shader = OUTLINE_SHADER
	mat.set_shader_parameter("center", mesh_instance.mesh.get_aabb().get_center())
	mat.set_shader_parameter("width", 0.05 / maxf(scale.x, 0.01))
	mesh_instance.material_overlay = mat


## Where a shy fish hides in or by this piece, in global space.
func get_hide_spot() -> Vector3:
	return global_transform * item.hide_spot


## Where a fish lines up before swimming into the hiding spot, in global
## space. The hiding spot itself when there's no particular way in.
func get_hide_entry() -> Vector3:
	if item.hide_entry == Vector3.ZERO:
		return get_hide_spot()
	return global_transform * item.hide_entry


## Everything needed to recreate this piece, for undo and saving.
func get_state() -> Dictionary:
	return {"uid": uid, "item": item, "variant": variant, "transform": global_transform, "base_floor": base_floor, "morph": morph, "look_seed": look_seed}
