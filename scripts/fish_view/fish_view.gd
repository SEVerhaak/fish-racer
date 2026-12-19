class_name FishView
extends Node3D
## Fish view: swim around the tank as one of its fish.
##
## The fish's AI is switched off and a CharacterBody3D "pilot" takes over, so
## the player bumps into glass, sand and solid decor but passes through
## plants. The camera glides from the build camera into the fish's head, and
## back again on exit. V switches between first and third person.
##
## Underwater fog comes from WaterAtmosphere, which kicks in as the camera
## passes through the glass.
##
## The mouse is captured for looking around. Esc (or the browser taking the
## mouse back) pauses; Esc again, or the button, returns to build mode.

signal exited(fish: Fish)

enum State { OFF, ENTERING, SWIMMING, EXITING }
enum ViewMode { FIRST_PERSON, THIRD_PERSON }

const TRANSITION_TIME := 0.9
const MOUSE_SENSITIVITY := 0.0025
const MAX_PITCH := 1.4                  # about 80 degrees
const ACCELERATION := 5.0               # how quickly the fish reaches its speed
const WATER_DRAG := 2.2                 # how quickly it coasts to a stop
const FIRST_PERSON_FOV := 75.0
const THIRD_PERSON_FOV := 65.0
const COLLISION_MASK := Layers.GLASS | Layers.SUBSTRATE | Layers.DECOR

@export var tank: Tank
@export var fish_manager: FishManager

## Off in automated tests, where there is no real mouse to capture.
var require_mouse_capture := true
var state := State.OFF
var view_mode := ViewMode.FIRST_PERSON
var paused := false
var fish: Fish

var _camera: Camera3D
var _pilot: CharacterBody3D
var _yaw := 0.0
var _pitch := 0.0
var _velocity := Vector3.ZERO
var _blend := 0.0
var _blend_from := Transform3D.IDENTITY
var _blend_from_fov := 55.0
var _return_camera: Camera3D
var _third_distance := 2.5
var _time := 0.0
var _capture_time := 0.0

var _ui: CanvasLayer
var _title: Label
var _hint: Label
var _pause_layer: Control


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.name = "FishCamera"
	add_child(_camera)
	_build_ui()


# --- Entering and leaving --------------------------------------------------------

## Starts swimming as `target`, gliding in from `from_camera`, which becomes
## current again on exit.
func enter(target: Fish, from_camera: Camera3D) -> void:
	if state != State.OFF:
		return
	fish = target
	_return_camera = from_camera
	view_mode = ViewMode.FIRST_PERSON
	paused = false
	_velocity = Vector3.ZERO
	_time = 0.0
	_third_distance = fish.get_half_length() * 4.0 + 0.6

	var h := fish.heading
	_yaw = atan2(-h.x, -h.z)
	_pitch = clampf(asin(clampf(h.y, -1.0, 1.0)), -MAX_PITCH, MAX_PITCH)

	fish.set_player_controlled(true)
	fish_manager.player_fish = fish
	_make_pilot()

	_blend_from = from_camera.global_transform
	_blend_from_fov = from_camera.fov
	_camera.global_transform = _blend_from
	_camera.fov = _blend_from_fov
	_camera.current = true
	_apply_view_mode()
	_blend = 0.0
	state = State.ENTERING

	_title.text = "Swimming as a %s" % fish.species.display_name
	_ui.visible = true
	_pause_layer.visible = false
	_capture_mouse(true)


## Hands the fish back to its AI and glides back to the build camera.
func exit() -> void:
	if state == State.OFF or state == State.EXITING:
		return
	_capture_mouse(false)
	paused = false
	_ui.visible = false
	if is_instance_valid(fish):
		fish.set_player_controlled(false)
	fish_manager.player_fish = null
	if _pilot:
		_pilot.queue_free()
		_pilot = null
	_blend_from = _camera.global_transform
	_blend_from_fov = _camera.fov
	_camera.cull_mask = 0xFFFFF
	_blend = 0.0
	state = State.EXITING


func is_active() -> bool:
	return state != State.OFF


func set_paused(on: bool) -> void:
	paused = on
	_pause_layer.visible = on
	_capture_mouse(not on)


# --- Input -------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if state != State.ENTERING and state != State.SWIMMING:
		return
	if event is InputEventMouseMotion and not paused:
		_yaw -= event.relative.x * MOUSE_SENSITIVITY
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENSITIVITY, -MAX_PITCH, MAX_PITCH)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_third_distance = maxf(fish.get_half_length() * 3.0, _third_distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_third_distance = minf(fish.get_half_length() * 16.0 + 2.0, _third_distance * 1.1)
	elif event.is_action_pressed("cancel"):
		if paused:
			exit()
		else:
			set_paused(true)
	elif event.is_action_pressed("toggle_camera_view"):
		view_mode = ViewMode.THIRD_PERSON if view_mode == ViewMode.FIRST_PERSON else ViewMode.FIRST_PERSON
		_apply_view_mode()
	else:
		return
	get_viewport().set_input_as_handled()


# --- Per frame ---------------------------------------------------------------------

func _process(delta: float) -> void:
	match state:
		State.OFF:
			return
		State.EXITING:
			_blend = minf(1.0, _blend + delta / TRANSITION_TIME)
			var e := smoothstep(0.0, 1.0, _blend)
			_camera.global_transform = _blend_from.interpolate_with(_return_camera.global_transform, e)
			_camera.fov = lerpf(_blend_from_fov, _return_camera.fov, e)
			if _blend >= 1.0:
				_finish_exit()
			return

	if not is_instance_valid(fish) or not fish.is_inside_tree():
		exit()
		return
	# The browser can take the mouse back (Esc in a web build): pause when it does.
	if require_mouse_capture and not paused and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and _time - _capture_time > 0.3:
		set_paused(true)

	_time += delta
	_move_pilot(delta)
	var view := _view_transform()
	var fov := FIRST_PERSON_FOV if view_mode == ViewMode.FIRST_PERSON else THIRD_PERSON_FOV
	if state == State.ENTERING:
		_blend = minf(1.0, _blend + delta / TRANSITION_TIME)
		var e := smoothstep(0.0, 1.0, _blend)
		_camera.global_transform = _blend_from.interpolate_with(view, e)
		_camera.fov = lerpf(_blend_from_fov, fov, e)
		if _blend >= 1.0:
			state = State.SWIMMING
	else:
		_camera.global_transform = view
		_camera.fov = fov


func _aim_basis() -> Basis:
	return Basis.from_euler(Vector3(_pitch, _yaw, 0.0))


func _move_pilot(delta: float) -> void:
	var aim := _aim_basis()
	var wish := Vector3.ZERO
	if not paused:
		var flat := Vector3(Input.get_axis("swim_left", "swim_right"), 0.0, Input.get_axis("swim_forward", "swim_back"))
		wish = aim * flat + Vector3.UP * Input.get_axis("swim_down", "swim_up")
		if wish.length() > 1.0:
			wish = wish.normalized()
	var species := fish.species
	var cruise := maxf(species.cruise_speed * 2.0, 1.5)
	var fast := maxf(species.max_speed * 1.3, cruise * 1.8)
	var top_speed := fast if Input.is_action_pressed("swim_boost") and not paused else cruise
	var rate := ACCELERATION if wish.length_squared() > 0.0 else WATER_DRAG
	_velocity = _velocity.lerp(wish * top_speed, 1.0 - exp(-rate * delta))

	_pilot.global_basis = aim
	_pilot.velocity = _velocity
	_pilot.move_and_slide()
	_velocity = _pilot.velocity

	# Glass, sand and decor are solid; the water surface isn't, so cap it here.
	var water := tank.get_global_water_aabb()
	var p := _pilot.global_position
	var top := water.end.y - fish.get_half_height() - 0.05
	if p.y > top:
		p.y = top
		_velocity.y = minf(_velocity.y, 0.0)
	p.x = clampf(p.x, water.position.x + 0.05, water.end.x - 0.05)
	p.z = clampf(p.z, water.position.z + 0.05, water.end.z - 0.05)
	p.y = maxf(p.y, tank.get_floor_y_global(p) + fish.get_half_height() * 0.5)
	_pilot.global_position = p
	fish.drive(p, -aim.z, _velocity.length(), delta)


func _view_transform() -> Transform3D:
	var aim := _aim_basis()
	var pos := _pilot.global_position
	var speed_ratio := clampf(_velocity.length() / maxf(fish.species.cruise_speed * 2.0, 0.1), 0.0, 1.5)
	if view_mode == ViewMode.FIRST_PERSON:
		# Just in front of the eyes, bobbing gently with each tail beat, leaning into turns.
		var bob := sin(_time * 7.0) * 0.012 * speed_ratio
		var eye := pos + aim * Vector3(0.0, fish.get_half_height() * 0.25 + bob, -fish.get_half_length() * 0.9)
		return Transform3D(aim * Basis(Vector3.BACK, fish.get_bank() * 0.4), eye)

	# Behind and a little above, pulled in when glass or decor is in the way.
	var back := (aim * Vector3(0.0, 0.55, 1.0)).normalized()
	var dist := _third_distance
	var query := PhysicsRayQueryParameters3D.create(pos, pos + back * (dist + 0.2), COLLISION_MASK)
	query.exclude = [_pilot.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		dist = maxf(0.2, pos.distance_to(hit.position) - 0.2)
	var cam_pos := pos + back * dist
	cam_pos.y = minf(cam_pos.y, tank.get_global_water_aabb().end.y - 0.05)
	var look_at_point := pos + (-aim.z) * fish.get_half_length()
	return Transform3D(Basis.looking_at(look_at_point - cam_pos, Vector3.UP), cam_pos)


func _apply_view_mode() -> void:
	# In first person the fish's own body would block the view.
	var all_layers := 0xFFFFF
	_camera.cull_mask = all_layers & ~Fish.OWN_BODY_LAYER if view_mode == ViewMode.FIRST_PERSON else all_layers
	_camera.near = 0.02 if view_mode == ViewMode.FIRST_PERSON else 0.05


func _finish_exit() -> void:
	state = State.OFF
	_camera.current = false
	_return_camera.current = true
	var left := fish
	fish = null
	exited.emit(left)


# --- Setup helpers -----------------------------------------------------------------

## A capsule along the fish's body that slides along whatever it bumps into.
func _make_pilot() -> void:
	_pilot = CharacterBody3D.new()
	_pilot.name = "Pilot"
	_pilot.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_pilot.collision_layer = 0
	_pilot.collision_mask = COLLISION_MASK
	var radius := maxf(fish.get_half_height(), fish.species.body_width * 0.5) * 0.9
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(fish.get_half_length() * 1.6, radius * 2.0 + 0.01)
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.rotation.x = PI * 0.5   # capsules stand along Y; lay it along the body
	_pilot.add_child(shape)
	add_child(_pilot)
	_pilot.global_position = fish.global_position
	_pilot.global_basis = _aim_basis()


func _capture_mouse(on: bool) -> void:
	if not require_mouse_capture:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE
	_capture_time = _time


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "FishViewUI"
	_ui.visible = false
	add_child(_ui)

	_title = _label("", 20)
	_title.position = Vector2(18, 14)
	_ui.add_child(_title)

	_hint = _label("Mouse: look  ·  WASD: swim  ·  Space / E: up  ·  C / Q: down  ·  Shift: fast  ·  V: first / third person  ·  Esc: pause", 14)
	_hint.modulate = Color(1, 1, 1, 0.8)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -14
	_ui.add_child(_hint)

	# Pause screen: a dimmed backdrop that resumes when clicked, and a panel.
	_pause_layer = ColorRect.new()
	_pause_layer.color = Color(0.02, 0.06, 0.08, 0.45)
	_pause_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.visible = false
	_pause_layer.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			set_paused(false))
	_ui.add_child(_pause_layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_layer.add_child(center)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.11, 0.92)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(22)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	var heading := _label("Paused", 26)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	var info := _label("Click anywhere to keep swimming", 15)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(info)
	var back := Button.new()
	back.text = "Back to build mode  (Esc)"
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(exit)
	column.add_child(back)


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
