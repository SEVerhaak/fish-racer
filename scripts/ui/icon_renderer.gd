class_name IconRenderer
extends SubViewport
## Renders small thumbnails of meshes for the catalog, one at a time. It has
## a world of its own, so the tank's lights don't affect the icons.

const ICON_SIZE := 128

var _camera: Camera3D
var _mesh: MeshInstance3D
var _queue: Array = []
var _busy := false


func _ready() -> void:
	size = Vector2i(ICON_SIZE, ICON_SIZE)
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	light.light_energy = 1.1
	add_child(light)

	_camera = Camera3D.new()
	_camera.fov = 30.0
	add_child(_camera)
	_camera.current = true

	_mesh = MeshInstance3D.new()
	add_child(_mesh)


## Queues a thumbnail. `on_done` is called with an ImageTexture once it's
## rendered, or never when nothing can be rendered (as in headless runs).
func request(mesh: Mesh, material: Material, view_dir: Vector3, on_done: Callable) -> void:
	_queue.append([mesh, material, view_dir, on_done])
	if not _busy:
		_run()


func _run() -> void:
	_busy = true
	while not _queue.is_empty():
		var job: Array = _queue.pop_front()
		var mesh: Mesh = job[0]
		_mesh.mesh = mesh
		_mesh.material_override = job[1]
		_frame(mesh.get_aabb(), job[2])
		render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var image := get_texture().get_image()
		var on_done: Callable = job[3]
		if image != null and not image.is_empty() and on_done.is_valid():
			on_done.call(ImageTexture.create_from_image(image))
	_busy = false


func _frame(box: AABB, view_dir: Vector3) -> void:
	var center := box.get_center()
	var radius := box.size.length() * 0.5
	var distance := radius / sin(deg_to_rad(_camera.fov * 0.5)) * 0.95
	_camera.near = maxf(0.01, distance - radius * 2.0)
	_camera.far = distance + radius * 2.0
	_camera.look_at_from_position(center + view_dir.normalized() * distance, center, Vector3.UP)
