class_name OrbitCamera
extends Camera3D
## Build-mode camera that orbits, pans and zooms around the tank.
##
## Mouse: right-drag (or Alt + left-drag) orbits, middle-drag (or Shift +
## right-drag) pans, the wheel or a trackpad pinch zooms.
## Keys: WASD / arrows orbit, Q / E zoom, F resets the view.
## The camera is pulled in when the room's walls, floor or cabinet are in the way.

enum Drag { NONE, ORBIT, PAN }

@export var tank: Tank

@export_group("Feel")
@export var orbit_speed := 0.006          ## Radians per pixel dragged.
@export var key_orbit_speed := 1.5        ## Radians per second with the keys.
@export var pan_speed := 0.0012           ## Units per pixel, per unit of distance.
@export var zoom_step := 1.12             ## Distance factor per wheel notch.
@export var key_zoom_speed := 1.8         ## Distance factor per second with the keys.
@export var smoothing := 12.0

@export_group("Limits")
@export_range(-89.0, 89.0) var min_pitch_deg := -15.0
@export_range(-89.0, 89.0) var max_pitch_deg := 80.0
@export var min_distance := 2.5
@export var max_distance_factor := 2.6    ## Max distance = longest tank side * this.
@export var pan_margin := 3.0             ## How far past the tank the focus may move.
@export var collision_margin := 0.4

## Off while another camera (such as fish view) has control.
var input_enabled := true

var _yaw := 0.0
var _pitch := 0.0
var _distance := 20.0
var _target := Vector3.ZERO
var _cur_yaw := 0.0
var _cur_pitch := 0.0
var _cur_distance := 20.0
var _cur_target := Vector3.ZERO
var _drag := Drag.NONE
var _drag_button := MOUSE_BUTTON_NONE


func _ready() -> void:
	if tank == null:
		push_warning("OrbitCamera has no tank assigned.")
		return
	tank.rebuilt.connect(reset_view)
	reset_view(true)


## Frames the whole tank from a slight three-quarter angle. The aim point is
## a bit below the middle, which lifts the tank clear of the catalog panel.
func reset_view(snap := false) -> void:
	if tank == null:
		return
	_target = tank.get_view_center() - Vector3(0.0, tank.get_inner_size().y * 0.22, 0.0)
	_yaw = deg_to_rad(18.0)
	_pitch = deg_to_rad(14.0)
	_distance = _fit_distance()
	if snap:
		_cur_yaw = _yaw
		_cur_pitch = _pitch
		_cur_distance = _distance
		_cur_target = _target
		_apply_transform()


func focus_on(point: Vector3) -> void:
	_target = point


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion and _drag != Drag.NONE:
		_handle_drag(event.relative)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(event.factor, 0.01))
	elif event is InputEventPanGesture:
		_zoom(pow(zoom_step, event.delta.y))
	elif event.is_action_pressed("camera_reset"):
		reset_view()


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var notch := event.factor if event.factor > 0.0 else 1.0
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				_zoom(pow(zoom_step, -notch))
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_zoom(pow(zoom_step, notch))
		_:
			if event.pressed and _drag == Drag.NONE:
				var mode := _drag_mode_for(event)
				if mode != Drag.NONE:
					_drag = mode
					_drag_button = event.button_index
			elif not event.pressed and event.button_index == _drag_button:
				_drag = Drag.NONE
				_drag_button = MOUSE_BUTTON_NONE


func _drag_mode_for(event: InputEventMouseButton) -> Drag:
	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			return Drag.PAN if event.shift_pressed else Drag.ORBIT
		MOUSE_BUTTON_MIDDLE:
			return Drag.PAN
		MOUSE_BUTTON_LEFT:
			if event.alt_pressed:
				return Drag.PAN if event.shift_pressed else Drag.ORBIT
	return Drag.NONE


func _handle_drag(rel: Vector2) -> void:
	if _drag == Drag.ORBIT:
		_yaw -= rel.x * orbit_speed
		_pitch += rel.y * orbit_speed
	else:
		var k := pan_speed * _distance
		var b := global_transform.basis
		_target += (-b.x * rel.x + b.y * rel.y) * k


func _zoom(factor: float) -> void:
	_distance *= factor


func _process(delta: float) -> void:
	if tank == null:
		return
	if input_enabled:
		_yaw += Input.get_axis("orbit_left", "orbit_right") * key_orbit_speed * delta
		_pitch += Input.get_axis("orbit_down", "orbit_up") * key_orbit_speed * delta
		var zoom_axis := Input.get_axis("zoom_in", "zoom_out")
		if zoom_axis != 0.0:
			_zoom(pow(key_zoom_speed, zoom_axis * delta))
	_clamp_goals()

	var w := 1.0 - exp(-smoothing * delta)
	_cur_yaw = lerpf(_cur_yaw, _yaw, w)
	_cur_pitch = lerpf(_cur_pitch, _pitch, w)
	_cur_distance = lerpf(_cur_distance, _distance, w)
	_cur_target = _cur_target.lerp(_target, w)
	_apply_transform()


func _clamp_goals() -> void:
	_pitch = clampf(_pitch, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
	_distance = clampf(_distance, min_distance, _max_distance())
	var bounds := tank.get_global_water_aabb().grow(pan_margin)
	_target = _target.clamp(bounds.position, bounds.end)


func _apply_transform() -> void:
	var dir := Vector3(
		sin(_cur_yaw) * cos(_cur_pitch),
		sin(_cur_pitch),
		cos(_cur_yaw) * cos(_cur_pitch))
	var dist := _cur_distance

	# Keep the camera inside the room.
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(_cur_target, _cur_target + dir * (dist + collision_margin), Layers.ROOM)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		dist = minf(dist, maxf(0.5, _cur_target.distance_to(hit.position) - collision_margin))

	global_position = _cur_target + dir * dist
	look_at(_cur_target, Vector3.UP)


func _max_distance() -> float:
	var s := tank.get_inner_size()
	return maxf(s.x, maxf(s.y, s.z)) * max_distance_factor + 6.0


## Distance at which the whole front of the tank fits on screen.
func _fit_distance() -> float:
	var s := tank.get_inner_size()
	var viewport_size := get_viewport().get_visible_rect().size
	var aspect := viewport_size.x / maxf(viewport_size.y, 1.0)
	var half_v := tan(deg_to_rad(fov) * 0.5)
	var fit_w := (s.x * 0.5 + 1.5) / (half_v * aspect)
	var fit_h := (s.y * 0.5 + 1.5) / half_v
	return clampf(maxf(fit_w, fit_h) * 1.15 + s.z * 0.5, min_distance, _max_distance())
