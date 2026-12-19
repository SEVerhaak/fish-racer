@tool
class_name Room
extends Node3D
## A low-poly living room around the tank: plank floor, walls with a window,
## a ceiling, a cabinet the tank stands on, and a house plant.
##
## The room follows the tank: it rebuilds whenever the tank does, so the
## cabinet always fits. Room and tank are expected to be siblings.

const FLOOR_COLOR := Color(0.55, 0.38, 0.24)
const WALL_COLOR := Color(0.62, 0.67, 0.62)
const TRIM_COLOR := Color(0.93, 0.92, 0.89)
const CABINET_COLOR := Color(0.24, 0.17, 0.12)
const DOOR_COLOR := Color(0.3, 0.22, 0.15)

@export var tank: Tank:
	set(value):
		if tank and tank.rebuilt.is_connected(_build):
			tank.rebuilt.disconnect(_build)
		tank = value
		if tank and is_inside_tree():
			_connect_tank()

@export var room_size := Vector3(50.0, 30.0, 46.0)
## Space between the tank's back glass and the back wall.
@export var wall_gap := 8.0
@export var plank_width := 1.6

var _generated: Node3D


func _ready() -> void:
	_connect_tank()


func _connect_tank() -> void:
	if tank == null:
		return
	if not tank.rebuilt.is_connected(_build):
		tank.rebuilt.connect(_build)
	if tank.is_node_ready():
		_build()


func _build() -> void:
	var old := get_node_or_null("Generated")
	if old:
		remove_child(old)
		old.free()
	_generated = Node3D.new()
	_generated.name = "Generated"
	add_child(_generated)

	var s := tank.get_inner_size()
	var t := tank.glass_thickness
	var tank_pos := tank.position
	var back_z := tank_pos.z - s.z * 0.5 - t - wall_gap
	var center := Vector3(tank_pos.x, 0.0, back_z + room_size.z * 0.5)

	var body := MeshUtil.static_body(Layers.ROOM, "RoomBody")
	_generated.add_child(body)
	_build_floor(center, body)
	_build_walls(center, body)
	_build_cabinet(tank_pos, Vector3(s.x + 2.0 * t, tank_pos.y - t, s.z + 2.0 * t), body)
	_build_plant(Vector3(tank_pos.x + s.x * 0.5 + 4.0, 0.0, tank_pos.z - 0.5))


func _build_floor(center: Vector3, body: StaticBody3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := center.x - room_size.x * 0.5
	var z0 := center.z - room_size.z * 0.5
	var z1 := center.z + room_size.z * 0.5
	var count := ceili(room_size.x / plank_width)
	for i in count:
		var xa := x0 + i * plank_width
		var xb := minf(xa + plank_width, x0 + room_size.x)
		var color := MeshUtil.jitter(FLOOR_COLOR, rng, 0.05)
		MeshUtil.add_flat_quad(st, Vector3(xa, 0.0, z0), Vector3(xb, 0.0, z0), Vector3(xb, 0.0, z1), Vector3(xa, 0.0, z1), Vector3.UP, color)
	var mesh := st.commit()
	mesh.surface_set_material(0, MeshUtil.vertex_colored(0.75))
	var mi := MeshInstance3D.new()
	mi.name = "Floor"
	mi.mesh = mesh
	_generated.add_child(mi)
	MeshUtil.add_box_collider(body, Vector3(room_size.x, 1.0, room_size.z), center + Vector3(0.0, -0.5, 0.0))


func _build_walls(center: Vector3, body: StaticBody3D) -> void:
	var wall_mat := MeshUtil.solid(WALL_COLOR, 0.95)
	var trim_mat := MeshUtil.solid(TRIM_COLOR, 0.6)
	var hx := room_size.x * 0.5
	var hz := room_size.z * 0.5
	var h := room_size.y
	var th := 0.5
	var walls := [
		["BackWall", Vector3(room_size.x + th * 2.0, h, th), Vector3(0.0, h * 0.5, -hz - th * 0.5)],
		["FrontWall", Vector3(room_size.x + th * 2.0, h, th), Vector3(0.0, h * 0.5, hz + th * 0.5)],
		["LeftWall", Vector3(th, h, room_size.z), Vector3(-hx - th * 0.5, h * 0.5, 0.0)],
		["RightWall", Vector3(th, h, room_size.z), Vector3(hx + th * 0.5, h * 0.5, 0.0)],
		["Ceiling", Vector3(room_size.x + th * 2.0, th, room_size.z + th * 2.0), Vector3(0.0, h + th * 0.5, 0.0)],
	]
	for wall: Array in walls:
		var size: Vector3 = wall[1]
		var pos: Vector3 = center + wall[2]
		_add_no_shadow(MeshUtil.box(size, pos, wall_mat, str(wall[0])))
		MeshUtil.add_box_collider(body, size, pos)

	# Skirting boards.
	var bh := 0.8
	var bt := 0.15
	_add_no_shadow(MeshUtil.box(Vector3(room_size.x, bh, bt), center + Vector3(0.0, bh * 0.5, -hz + bt * 0.5), trim_mat, "BoardBack"))
	_add_no_shadow(MeshUtil.box(Vector3(room_size.x, bh, bt), center + Vector3(0.0, bh * 0.5, hz - bt * 0.5), trim_mat, "BoardFront"))
	_add_no_shadow(MeshUtil.box(Vector3(bt, bh, room_size.z), center + Vector3(-hx + bt * 0.5, bh * 0.5, 0.0), trim_mat, "BoardLeft"))
	_add_no_shadow(MeshUtil.box(Vector3(bt, bh, room_size.z), center + Vector3(hx - bt * 0.5, bh * 0.5, 0.0), trim_mat, "BoardRight"))

	# A glowing window on the left wall, roughly where the sun comes from.
	var glass_mat := StandardMaterial3D.new()
	glass_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass_mat.albedo_color = Color(0.75, 0.88, 1.0)
	glass_mat.emission_enabled = true
	glass_mat.emission = Color(0.7, 0.85, 1.0)
	glass_mat.emission_energy_multiplier = 0.6
	var win_center := center + Vector3(-hx + 0.06, 14.0, -2.0)
	var win_size := Vector2(10.0, 14.0)   # height, width
	_add_no_shadow(MeshUtil.box(Vector3(0.05, win_size.x, win_size.y), win_center, glass_mat, "Window"))
	var frame := 0.35
	for z_side in [-1.0, 0.0, 1.0]:
		var z: float = z_side * win_size.y * 0.5
		_add_no_shadow(MeshUtil.box(Vector3(0.2, win_size.x + frame, frame), win_center + Vector3(0.05, 0.0, z), trim_mat, "WindowFrame"))
	for y_side in [-1.0, 0.0, 1.0]:
		var y: float = y_side * win_size.x * 0.5
		_add_no_shadow(MeshUtil.box(Vector3(0.2, frame, win_size.y + frame), win_center + Vector3(0.05, y, 0.0), trim_mat, "WindowFrame"))


## A cabinet whose top sits right under the tank's bottom glass.
func _build_cabinet(tank_pos: Vector3, footprint: Vector3, body: StaticBody3D) -> void:
	var height := footprint.y
	var width := footprint.x + 0.8
	var depth := footprint.z + 0.8
	var base := Vector3(tank_pos.x, 0.0, tank_pos.z)
	var wood := MeshUtil.solid(CABINET_COLOR, 0.7)
	var door := MeshUtil.solid(DOOR_COLOR, 0.65)
	var metal := MeshUtil.solid(Color(0.7, 0.68, 0.62), 0.3)
	metal.metallic = 0.8

	var top_h := 0.3
	var plinth_h := 0.5
	_generated.add_child(MeshUtil.box(Vector3(width + 0.3, top_h, depth + 0.3), base + Vector3(0.0, height - top_h * 0.5, 0.0), wood, "CabinetTop"))
	_generated.add_child(MeshUtil.box(Vector3(width, height - top_h - plinth_h, depth), base + Vector3(0.0, plinth_h + (height - top_h - plinth_h) * 0.5, 0.0), wood, "CabinetBody"))
	_generated.add_child(MeshUtil.box(Vector3(width - 0.4, plinth_h, depth - 0.4), base + Vector3(0.0, plinth_h * 0.5, 0.0), MeshUtil.solid(Color(0.1, 0.08, 0.07)), "CabinetPlinth"))
	MeshUtil.add_box_collider(body, Vector3(width + 0.3, height, depth + 0.3), base + Vector3(0.0, height * 0.5, 0.0))

	# Two doors on the front, each with a handle near the middle seam.
	var door_h := height - top_h - plinth_h - 0.6
	var door_w := width * 0.5 - 0.35
	var door_y := plinth_h + 0.3 + door_h * 0.5
	var front_z := depth * 0.5 + 0.05
	for side in [-1.0, 1.0]:
		var x: float = side * (door_w * 0.5 + 0.1)
		_generated.add_child(MeshUtil.box(Vector3(door_w, door_h, 0.12), base + Vector3(x, door_y, front_z), door, "CabinetDoor"))
		_generated.add_child(MeshUtil.box(Vector3(0.12, 1.2, 0.15), base + Vector3(side * 0.6, door_y, front_z + 0.12), metal, "CabinetHandle"))


func _build_plant(pos: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var plant := Node3D.new()
	plant.name = "HousePlant"
	plant.position = pos
	_generated.add_child(plant)

	var pot := CylinderMesh.new()
	pot.top_radius = 1.2
	pot.bottom_radius = 0.9
	pot.height = 2.2
	pot.radial_segments = 7
	pot.rings = 0
	pot.material = MeshUtil.solid(Color(0.72, 0.4, 0.28), 0.9)
	var pot_mi := MeshInstance3D.new()
	pot_mi.mesh = pot
	pot_mi.position.y = pot.height * 0.5
	plant.add_child(pot_mi)

	var leaf_mat := MeshUtil.solid(Color(0.25, 0.5, 0.26), 0.8)
	for i in 9:
		var leaf := CylinderMesh.new()
		leaf.top_radius = 0.0
		leaf.bottom_radius = rng.randf_range(0.35, 0.5)
		leaf.height = rng.randf_range(3.0, 5.0)
		leaf.radial_segments = 4
		leaf.rings = 0
		leaf.material = leaf_mat
		var pivot := Node3D.new()
		pivot.position.y = pot.height - 0.2
		pivot.rotation = Vector3(rng.randf_range(0.15, 0.6), TAU * i / 9.0 + rng.randf_range(-0.2, 0.2), 0.0)
		plant.add_child(pivot)
		var leaf_mi := MeshInstance3D.new()
		leaf_mi.mesh = leaf
		leaf_mi.position.y = leaf.height * 0.5
		pivot.add_child(leaf_mi)


func _add_no_shadow(mi: MeshInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(mi)
