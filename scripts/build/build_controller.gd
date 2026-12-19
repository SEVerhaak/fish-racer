class_name BuildController
extends Node3D
## Build mode: placing decor and fish from the catalog, selecting, moving,
## rotating and removing them, with undo and redo.
##
## Left-click places or selects. The camera keeps right/middle-drag and
## Alt + drag, so the two never clash. Every change to the tank goes through
## _execute() as a command, which is what makes it undoable.

signal state_changed
signal history_changed
## The player asked to swim as this fish (Enter, double-click or the button).
signal swim_requested(fish: Fish)
## Something the player did, for sounds: add_decor, add_fish, remove_decor,
## remove_fish, move_decor, undo, redo, blocked (a click where it can't go)
## or select. `item` is the DecorItem or FishSpecies involved, if any.
signal acted(kind: StringName, item: Resource)

enum Mode { IDLE, PLACING, MOVING }

const GRID_STEP := 0.5
const ROTATE_STEP := PI / 4.0
const MAX_HISTORY := 200
const GHOST_OK := Color(0.4, 1.0, 0.6, 0.45)
const GHOST_BAD := Color(1.0, 0.3, 0.3, 0.45)
## Overlap tests use a slightly shrunk shape, so pieces may touch.
const OVERLAP_SHRINK := 0.85

@export var tank: Tank
@export var camera: Camera3D
@export var decor_manager: DecorManager
@export var fish_manager: FishManager

var mode := Mode.IDLE
## The DecorItem or FishSpecies being placed, or the item of the piece being moved.
var active_item: Resource
## The color form new fish and decorations get, or -1 for a random one each time.
var active_morph := -1
## The selected DecorPiece or Fish, or null.
var selected: Node3D
var snap_to_grid := false
## Whether the preview is on screen, and whether it could be placed there.
var ghost_visible := false
var ghost_valid := false

var _rng := RandomNumberGenerator.new()
var _ghost: MeshInstance3D
var _ghost_material: StandardMaterial3D
var _drop_line: MeshInstance3D
var _marker: MeshInstance3D
var _marker_time := 0.0
var _ghost_yaw := 0.0
var _ghost_variant := 0
var _ghost_scale := 1.0
var _ghost_shape: ConvexPolygonShape3D
var _ghost_transform := Transform3D.IDENTITY
var _ghost_heading := Vector3.RIGHT
var _ghost_floor := 0.0
var _moving: DecorPiece
var _move_from := Transform3D.IDENTITY
var _move_from_floor := 0.0
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []


func _ready() -> void:
	_rng = GameRandom.make()
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.albedo_color = GHOST_OK
	_ghost = MeshInstance3D.new()
	_ghost.name = "Ghost"
	_ghost.material_override = _ghost_material
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)

	var line_mesh := CylinderMesh.new()
	line_mesh.top_radius = 0.012
	line_mesh.bottom_radius = 0.012
	line_mesh.height = 1.0
	line_mesh.radial_segments = 4
	line_mesh.rings = 0
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.albedo_color = Color(1, 1, 1, 0.5)
	line_mesh.material = line_mat
	_drop_line = MeshInstance3D.new()
	_drop_line.name = "DropLine"
	_drop_line.mesh = line_mesh
	_drop_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drop_line.visible = false
	add_child(_drop_line)

	# A bobbing arrow above whatever is selected, visible through everything.
	var cone := CylinderMesh.new()
	cone.top_radius = 0.2
	cone.bottom_radius = 0.0
	cone.height = 0.35
	cone.radial_segments = 4
	cone.rings = 0
	var marker_mat := StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.albedo_color = Color(1.0, 0.82, 0.25)
	marker_mat.no_depth_test = true
	marker_mat.render_priority = 10
	cone.material = marker_mat
	_marker = MeshInstance3D.new()
	_marker.name = "SelectionMarker"
	_marker.mesh = cone
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	add_child(_marker)

	tank.rebuilt.connect(_on_tank_rebuilt)


# --- Public API ----------------------------------------------------------------

## Starts placing copies of a DecorItem or FishSpecies. Picking the same
## item again stops.
func toggle_placing(item: Resource) -> void:
	if mode == Mode.PLACING and active_item == item:
		cancel()
	else:
		begin_placing(item)


func begin_placing(item: Resource) -> void:
	cancel()
	deselect()
	mode = Mode.PLACING
	if item != active_item:
		active_morph = -1
	active_item = item
	_reroll_ghost()
	state_changed.emit()


## Picks up a placed piece so it can be dropped somewhere else.
func begin_moving(piece: DecorPiece) -> void:
	cancel()
	deselect()
	mode = Mode.MOVING
	active_item = piece.item
	_moving = piece
	_move_from = piece.global_transform
	_move_from_floor = piece.base_floor
	_ghost_variant = piece.variant
	_ghost_scale = piece.scale.x
	_ghost_yaw = piece.rotation.y
	piece.visible = false
	piece.set_collision_enabled(false)
	_set_ghost_mesh(DecorMeshBuilder.get_mesh(piece.item, piece.variant))
	state_changed.emit()


## Stops placing, or puts a piece being moved back where it was.
func cancel() -> void:
	var piece: DecorPiece = null
	if mode == Mode.MOVING and is_instance_valid(_moving):
		piece = _moving
		piece.visible = true
		piece.set_collision_enabled(true)
	_moving = null
	mode = Mode.IDLE
	active_item = null
	_hide_ghost()
	if piece:
		select(piece)
	state_changed.emit()


func select(node: Node3D) -> void:
	if node == selected:
		return
	if _selected_valid() and selected is DecorPiece:
		selected.set_highlighted(false)
	selected = node
	if selected is DecorPiece:
		selected.set_highlighted(true)
	state_changed.emit()


func deselect() -> void:
	select(null)


func delete_selected() -> void:
	if not _selected_valid():
		return
	if selected is DecorPiece:
		_execute({"type": "remove_decor", "state": selected.get_state()})
	elif selected is Fish:
		_execute({"type": "remove_fish", "state": selected.get_state()})


## Asks to swim as the selected fish.
func request_swim() -> void:
	if mode == Mode.IDLE and _selected_valid() and selected is Fish:
		swim_requested.emit(selected)


## Switches the build tools off while in fish view, and back on afterwards.
func set_enabled(on: bool) -> void:
	if not on:
		cancel()
		deselect()
		_marker.visible = false
	set_process(on)
	set_process_unhandled_input(on)


## Forgets all undo and redo steps, for when a different tank is loaded.
func clear_history() -> void:
	_undo.clear()
	_redo.clear()
	history_changed.emit()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if mode != Mode.IDLE:
		cancel()
	if _undo.is_empty():
		return
	var cmd: Dictionary = _undo.pop_back()
	_apply(cmd, true)
	_redo.append(cmd)
	history_changed.emit()
	acted.emit(&"undo", null)


func redo() -> void:
	if mode != Mode.IDLE:
		cancel()
	if _redo.is_empty():
		return
	var cmd: Dictionary = _redo.pop_back()
	_apply(cmd, false)
	_undo.append(cmd)
	history_changed.emit()
	acted.emit(&"redo", null)


## One line telling the player what they can do right now.
func get_hint() -> String:
	var snap := "on" if snap_to_grid else "off"
	var blocked := "Doesn't fit here  ·  " if ghost_visible and not ghost_valid else ""
	match mode:
		Mode.PLACING:
			if active_item is FishSpecies:
				return blocked + "Adding %s: click in the tank to add one  ·  Esc to stop" % active_item.display_name
			return blocked + "Placing %s: click to place  ·  R rotate  ·  G grid snap (%s)  ·  Esc to stop" % [active_item.display_name, snap]
		Mode.MOVING:
			return blocked + "Moving %s: click to drop it  ·  R rotate  ·  G grid snap (%s)  ·  Esc to cancel" % [active_item.display_name, snap]
	if _selected_valid():
		if selected is DecorPiece:
			return "%s selected  ·  M move  ·  R rotate  ·  Delete remove  ·  Esc deselect" % selected.item.display_name
		if selected is Fish:
			return "%s selected  ·  Enter swim as this fish  ·  Delete remove  ·  Esc deselect" % selected.species.display_name
	return "Pick something from the catalog to place it  ·  Click a fish or decoration to select it  ·  Double-click a fish to swim as it"


# --- Input ---------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.alt_pressed:
			if mode == Mode.IDLE:
				var picked := _pick(event.position)
				select(picked)
				if picked:
					acted.emit(&"select", picked.get("item") if picked is DecorPiece else picked.get("species"))
				if event.double_click:
					request_swim()
			else:
				_update_ghost()
				if ghost_valid:
					_commit()
				elif ghost_visible:
					acted.emit(&"blocked", active_item)
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed:
		return

	if event.is_action_pressed("redo", false, true):
		redo()
	elif event.is_action_pressed("undo", false, true):
		undo()
	elif event.is_action_pressed("cancel"):
		if mode != Mode.IDLE:
			cancel()
		else:
			deselect()
	elif event.is_action_pressed("rotate_piece", true):
		_rotate(-1.0 if event.shift_pressed else 1.0)
	elif event.is_action_pressed("toggle_snap"):
		snap_to_grid = not snap_to_grid
		state_changed.emit()
	elif event.is_action_pressed("move_selected"):
		if _selected_valid() and selected is DecorPiece:
			begin_moving(selected)
	elif event.is_action_pressed("delete_selected"):
		delete_selected()
	elif event.is_action_pressed("swim_as_fish"):
		request_swim()
	else:
		return
	get_viewport().set_input_as_handled()


func _rotate(direction: float) -> void:
	if mode != Mode.IDLE:
		_ghost_yaw = wrapf(_ghost_yaw + direction * ROTATE_STEP, -PI, PI)
		return
	if _selected_valid() and selected is DecorPiece:
		var piece: DecorPiece = selected
		var to := piece.global_transform
		to.basis = Basis(Vector3.UP, direction * ROTATE_STEP) * to.basis
		_execute({"type": "move_decor", "uid": piece.uid, "from": piece.global_transform, "to": to,
			"from_floor": piece.base_floor, "to_floor": piece.base_floor})


# --- Per frame -----------------------------------------------------------------

func _process(delta: float) -> void:
	if selected != null and not _selected_valid():
		selected = null
		state_changed.emit()
	if mode != Mode.IDLE:
		_update_ghost()
	_update_marker(delta)


func _update_marker(delta: float) -> void:
	if not _selected_valid():
		_marker.visible = false
		return
	_marker_time += delta
	var top: float
	var at := selected.global_position
	if selected is DecorPiece:
		var box: AABB = selected.get_global_aabb()
		top = box.end.y
		at = box.get_center()
	else:
		top = selected.global_position.y + selected.get_half_height()
	_marker.global_position = Vector3(at.x, top + 0.45 + sin(_marker_time * 4.0) * 0.08, at.z)
	_marker.visible = true


func _update_ghost() -> void:
	var was_visible := ghost_visible
	var was_valid := ghost_valid
	ghost_visible = false
	ghost_valid = false
	_ghost.visible = false
	_drop_line.visible = false
	if get_viewport().gui_get_hovered_control() == null:
		var hit := _space().intersect_ray(_ray_from_screen(get_viewport().get_mouse_position(), Layers.SUBSTRATE | Layers.DECOR))
		if not hit.is_empty():
			if active_item is FishSpecies:
				_update_fish_ghost(hit.position)
			else:
				_update_decor_ghost(hit.position)
	_show_ghost_feedback(was_visible != ghost_visible or was_valid != ghost_valid)


## Colors the preview green or red, and tells the UI when that changed.
func _show_ghost_feedback(changed := true) -> void:
	_ghost_material.albedo_color = GHOST_OK if ghost_valid else GHOST_BAD
	if changed:
		state_changed.emit()


func _update_decor_ghost(point: Vector3) -> void:
	var item: DecorItem = active_item
	var p := point
	if snap_to_grid:
		var local := tank.to_local(p)
		local.x = snappedf(local.x, GRID_STEP)
		local.z = snappedf(local.z, GRID_STEP)
		p = tank.to_global(local)
	# Drop straight down onto whatever is at that spot: the sand or a solid piece.
	var top := tank.get_global_water_aabb().end.y + 1.0
	var down := PhysicsRayQueryParameters3D.create(Vector3(p.x, top, p.z), Vector3(p.x, p.y - 50.0, p.z), Layers.SUBSTRATE | Layers.DECOR)
	var hit := _space().intersect_ray(down)
	if hit.is_empty():
		return
	var support: Vector3 = hit.position
	var height := _ghost.mesh.get_aabb().size.y * _ghost_scale
	var basis := Basis(Vector3.UP, _ghost_yaw).scaled(Vector3.ONE * _ghost_scale)
	_ghost_transform = Transform3D(basis, support - Vector3(0.0, item.sink * height, 0.0))
	var local_support := tank.to_local(support)
	_ghost_floor = tank.get_substrate_height(local_support.x, local_support.z)
	_ghost.global_transform = _ghost_transform
	_ghost.visible = true
	ghost_visible = true
	ghost_valid = _decor_fits(item, hit.rid)


## Inside the glass, under the surface, and not inside another solid piece.
func _decor_fits(item: DecorItem, support: RID) -> bool:
	var box := _ghost_transform * _ghost.mesh.get_aabb()
	var water := tank.get_global_water_aabb()
	var tol := 0.02
	if box.position.x < water.position.x - tol or box.end.x > water.end.x + tol:
		return false
	if box.position.z < water.position.z - tol or box.end.z > water.end.z + tol:
		return false
	if box.end.y > water.end.y - 0.05:
		return false
	if not item.solid:
		return true
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _ghost_shape
	params.transform = Transform3D(Basis(Vector3.UP, _ghost_yaw), _ghost_transform.origin)
	params.collision_mask = Layers.DECOR
	params.exclude = [support]
	return _space().intersect_shape(params, 1).is_empty()


## Fish hover above the spot under the mouse, at the height the species likes.
func _update_fish_ghost(point: Vector3) -> void:
	var species: FishSpecies = active_item
	var water := tank.get_global_water_aabb()
	var half_h := species.body_height * 0.5
	var half_len := species.length * 0.5
	var bottom := point.y + half_h + 0.25
	var top := water.end.y - half_h - 0.2
	var depth := species.get_depth_range()
	var y := lerpf(bottom, top, (depth.x + depth.y) * 0.5) if top > bottom else bottom
	var pos := Vector3(point.x, y, point.z)
	# Side-on to the camera, so the preview shows the fish's profile.
	var right := camera.global_basis.x
	right.y = 0.0
	_ghost_heading = right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT
	_ghost_transform = Transform3D(Basis.looking_at(_ghost_heading, Vector3.UP), pos)
	_ghost.global_transform = _ghost_transform
	_ghost.visible = true
	ghost_visible = true

	var drop := pos.y - half_h - point.y
	if drop > 0.05:
		_drop_line.global_transform = Transform3D(Basis.from_scale(Vector3(1.0, drop, 1.0)), Vector3(point.x, point.y + drop * 0.5, point.z))
		_drop_line.visible = true

	var margin := half_len + 0.1
	ghost_valid = top >= bottom \
		and pos.x > water.position.x + margin and pos.x < water.end.x - margin \
		and pos.z > water.position.z + margin and pos.z < water.end.z - margin


func _commit() -> void:
	if mode == Mode.PLACING:
		if active_item is DecorItem:
			_execute({"type": "add_decor", "state": {
				"uid": decor_manager.next_uid(), "item": active_item, "variant": _ghost_variant,
				"transform": _ghost_transform, "base_floor": _ghost_floor,
				"morph": active_morph if active_morph >= 0 else (active_item as DecorItem).pick_morph(_rng),
				"look_seed": _rng.randi() % 1000000}})
			_reroll_ghost()   # the next one gets its own shape and size
		elif active_item is FishSpecies:
			_execute({"type": "add_fish", "state": {
				"uid": fish_manager.next_uid(), "species": active_item,
				"position": _ghost_transform.origin, "heading": _ghost_heading,
				# Picked now, so undo and redo bring back the same-looking fish.
				"morph": active_morph if active_morph >= 0 else (active_item as FishSpecies).pick_morph(_rng),
				"look_seed": _rng.randi() % 1000000}})
	elif mode == Mode.MOVING and is_instance_valid(_moving):
		var piece := _moving
		_moving = null
		piece.visible = true
		piece.set_collision_enabled(true)
		_execute({"type": "move_decor", "uid": piece.uid, "from": _move_from, "to": _ghost_transform,
			"from_floor": _move_from_floor, "to_floor": _ghost_floor})
		mode = Mode.IDLE
		active_item = null
		_hide_ghost()
		select(piece)
		state_changed.emit()


# --- Commands ------------------------------------------------------------------

func _execute(cmd: Dictionary) -> void:
	_apply(cmd, false)
	_undo.append(cmd)
	if _undo.size() > MAX_HISTORY:
		_undo.pop_front()
	_redo.clear()
	history_changed.emit()
	var item: Resource = null
	if cmd.has("state"):
		item = cmd.state.get("item", cmd.state.get("species"))
	elif cmd.has("uid"):
		var piece := decor_manager.find(cmd.uid)
		item = piece.item if piece else null
	acted.emit(StringName(cmd.type), item)


func _apply(cmd: Dictionary, reverse: bool) -> void:
	match cmd.type:
		"add_decor", "remove_decor":
			if (cmd.type == "add_decor") != reverse:
				decor_manager.add_from_state(cmd.state)
			else:
				var piece := decor_manager.find(cmd.state.uid)
				if piece == selected:
					deselect()
				decor_manager.remove(piece)
		"add_fish", "remove_fish":
			if (cmd.type == "add_fish") != reverse:
				fish_manager.spawn_from_state(cmd.state)
			else:
				var fish := fish_manager.find(cmd.state.uid)
				if fish == selected:
					deselect()
				fish_manager.remove(fish)
		"move_decor":
			var piece := decor_manager.find(cmd.uid)
			if piece:
				piece.global_transform = cmd.from if reverse else cmd.to
				piece.base_floor = cmd.from_floor if reverse else cmd.to_floor
				decor_manager.changed.emit()
	state_changed.emit()


func _on_tank_rebuilt() -> void:
	# Pieces were moved to fit the new tank, so old positions no longer apply.
	cancel()
	_undo.clear()
	_redo.clear()
	history_changed.emit()


# --- Helpers -------------------------------------------------------------------

func _reroll_ghost() -> void:
	if active_item is DecorItem:
		var item: DecorItem = active_item
		_ghost_variant = _rng.randi_range(0, item.variants - 1)
		_ghost_scale = 1.0 + _rng.randf_range(-item.scale_variation, item.scale_variation)
		_set_ghost_mesh(DecorMeshBuilder.get_mesh(item, _ghost_variant))
	elif active_item is FishSpecies:
		_ghost_scale = 1.0
		_set_ghost_mesh(FishMeshBuilder.get_mesh(active_item))


func _set_ghost_mesh(mesh: Mesh) -> void:
	_ghost.mesh = mesh
	var hull: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
	var center := mesh.get_aabb().get_center()
	var points := PackedVector3Array()
	for p in hull.points:
		points.append((center + (p - center) * OVERLAP_SHRINK) * _ghost_scale)
	_ghost_shape = ConvexPolygonShape3D.new()
	_ghost_shape.points = points


func _hide_ghost() -> void:
	_ghost.visible = false
	_drop_line.visible = false
	ghost_visible = false
	ghost_valid = false


func _selected_valid() -> bool:
	return selected != null and is_instance_valid(selected) and selected.is_inside_tree()


func _pick(screen_pos: Vector2) -> Node3D:
	var query := _ray_from_screen(screen_pos, Layers.DECOR | Layers.PLANTS | Layers.FISH)
	query.collide_with_areas = true
	var hit := _space().intersect_ray(query)
	if hit.is_empty():
		return null
	var node: Node = hit.collider
	while node and not (node is DecorPiece or node is Fish):
		node = node.get_parent()
	return node as Node3D


func _ray_from_screen(screen_pos: Vector2, mask: int) -> PhysicsRayQueryParameters3D:
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * 300.0
	return PhysicsRayQueryParameters3D.create(from, to, mask)


func _space() -> PhysicsDirectSpaceState3D:
	return get_world_3d().direct_space_state
