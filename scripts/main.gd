extends Node3D
## Entry scene: the room, the tank with its decor and fish, the build-mode
## camera and tools, and fish view. Switches between build mode and fish view.

@onready var orbit_camera: OrbitCamera = $OrbitCamera
@onready var build_controller: BuildController = $BuildController
@onready var build_ui: BuildUI = $UI/BuildUI
@onready var fish_view: FishView = $FishView


func _ready() -> void:
	build_controller.swim_requested.connect(enter_fish_view)
	fish_view.exited.connect(_on_fish_view_exited)
	build_ui.modal_changed.connect(_on_modal_changed)
	GameSettings.current().changed.connect(_apply_quality)
	_apply_quality()


## Low quality: no sun shadows or anti-aliasing, and the 3D view drawn at
## three quarters of the screen's resolution, then scaled up.
func _apply_quality() -> void:
	var low := GameSettings.current().is_low()
	var viewport := get_viewport()
	viewport.msaa_3d = Viewport.MSAA_DISABLED if low else Viewport.MSAA_2X
	viewport.scaling_3d_scale = 0.75 if low else 1.0
	($Sun as DirectionalLight3D).shadow_enabled = not low


## Build tools and camera keys are off while a Save / Open / New dialog is up.
func _on_modal_changed(open: bool) -> void:
	build_controller.set_enabled(not open)
	orbit_camera.input_enabled = not open


func enter_fish_view(fish: Fish) -> void:
	build_controller.set_enabled(false)
	orbit_camera.input_enabled = false
	build_ui.visible = false
	fish_view.enter(fish, orbit_camera)


func _on_fish_view_exited(fish: Fish) -> void:
	orbit_camera.input_enabled = true
	build_controller.set_enabled(true)
	build_ui.visible = true
	# Keep the fish selected, so Enter jumps straight back in.
	if is_instance_valid(fish) and fish.is_inside_tree():
		build_controller.select(fish)
