class_name WaterAtmosphere
extends Node
## Blue-green underwater fog and light whenever the camera in use is inside
## the water: in fish view, or with the build camera zoomed into the tank.
## Fades in and out over a moment as the camera crosses the glass.

const FOG_COLOR := Color(0.2, 0.48, 0.55)
const FOG_DENSITY := 0.07
const UNDERWATER_AMBIENT := Color(0.62, 0.8, 0.85)
const FADE_SPEED := 4.0

@export var tank: Tank
@export var world_environment: WorldEnvironment

var underwater := 0.0   # 0 = in the room, 1 = fully underwater

var _env: Environment
var _room_ambient := Color.WHITE


func _ready() -> void:
	_env = world_environment.environment
	_room_ambient = _env.ambient_light_color
	_env.fog_light_color = FOG_COLOR
	_env.fog_light_energy = 1.0
	_env.fog_sky_affect = 1.0
	_apply()


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var inside := camera != null and tank.get_global_water_aabb().has_point(camera.global_position)
	var target := 1.0 if inside else 0.0
	if underwater != target:
		underwater = move_toward(underwater, target, FADE_SPEED * delta)
		_apply()


func _apply() -> void:
	_env.fog_enabled = underwater > 0.001
	_env.fog_density = FOG_DENSITY * underwater
	_env.ambient_light_color = _room_ambient.lerp(UNDERWATER_AMBIENT, underwater)
	RenderingServer.global_shader_parameter_set(&"camera_underwater", underwater)
