class_name Fish
extends Node3D
## One AI-driven fish. It swims between random goals in the water, steers
## away from the glass, the sand and the surface, and changes mood now and
## then: cruising, hovering in place, or darting off.
##
## Movement is a heading plus a speed, not a free velocity: the fish turns at
## a limited rate and never swims backwards or sideways, like a real one.
## Steering adds up several pulls each frame (see _desired_direction()):
## the goal, schooling with its own kind, fleeing the player and much bigger
## fish, feeling its way around solid decor, keeping off the glass, and its
## preferred depth. Shy fish sometimes hide in plants, wood or pots.
##
## While the player swims as this fish, the AI is off and FishView moves it
## through drive() instead.

enum Mood { CRUISE, HOVER, DART, HIDE }

const SWIM_SHADER := FishLook.SWIM_SHADER
const AVOID_WEIGHT := 2.5
const BANK_PER_TURN := 0.22      # roll in radians per rad/s of turning
const MAX_BANK := 0.6
const FLEE_WEIGHT := 3.0
const DECOR_AVOID_WEIGHT := 3.5
## How hard a fish eases away from decor right next to its body.
const BODY_PUSH := 2.0
## Seconds of being stuck behind decor before the fish gives up on its goal.
const GIVE_UP_TIME := 0.7
const SEPARATION_WEIGHT := 2.0
const ALIGN_WEIGHT := 1.0
const COHESION_WEIGHT := 0.8
## Visual layer for the body while the player swims as this fish, so the
## first-person camera can leave it out.
const OWN_BODY_LAYER := 1 << 1

@export var species: FishSpecies

## Set by whoever spawns the fish, before it enters the tree.
var tank: Tank
## Stays the same for the fish's whole life, also across undo and redo.
var uid := 0
## Swimming direction. Left at zero before spawning, a random one is picked.
var heading := Vector3.ZERO
var speed := 0.0
var mood := Mood.CRUISE
## True while the player swims as this fish.
var player_controlled := false
## Which of the species' color forms this fish has. -1 picks one at random.
var morph := -1
## Seeds this fish's own small differences in color and build. -1 picks one.
var look_seed := -1

var _target_speed := 0.0
var _goal := Vector3.ZERO
var _goal_timer := 0.0
var _mood_timer := 0.0
var _swim_phase := 0.0
var _bank := 0.0
var _yaw_rate := 0.0
var _body_scale := Vector3.ONE   # width, height, length
var _rng := RandomNumberGenerator.new()
var _body_probe := SphereShape3D.new()
var _material: ShaderMaterial
var _manager: FishManager
var _neighbors: Array[Fish] = []
var _school_count := 0
var _school_speed := 0.0
var _school_offset := Vector3.ZERO
var _flee_push := Vector3.ZERO
var _decor_push := Vector3.ZERO
var _blocked := 0.0
var _box_cache := AABB()
var _box_frame := -1
var _blocked_time := 0.0
var _solo_time := 0.0
var _hide_piece: DecorPiece
var _hide_entered := false
var _hide_arrived := false
var _hide_offset := Vector3.ZERO
var _last_free := Vector3.ZERO
var _stuck_checks := 0

@onready var _body: MeshInstance3D = $Body
@onready var _pick_shape: CollisionShape3D = $PickArea/Shape


func _ready() -> void:
	_rng = GameRandom.make()
	_manager = get_parent() as FishManager
	_last_free = global_position
	# Where this fish likes to be relative to its school's leader.
	_school_offset = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.4, 0.4), _rng.randf_range(-1, 1)) * species.length * 1.2
	if morph < 0:
		morph = species.pick_morph(_rng)
	if look_seed < 0:
		look_seed = _rng.randi() % 1000000
	_body_scale = FishLook.body_scale(species, look_seed)
	_swim_phase = _rng.randf() * TAU

	_body.mesh = FishMeshBuilder.get_mesh(species)
	_material = FishLook.make_material(species, morph, look_seed)
	_body.material_override = _material

	# A box around the body for clicking on the fish, a bit generous since fish are small.
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(species.body_width * 2.0, 0.25), maxf(species.body_height * 1.3, 0.2), species.length)
	_pick_shape.shape = box

	if heading.is_zero_approx():
		var yaw := _rng.randf() * TAU
		heading = Vector3(sin(yaw), 0.0, cos(yaw))
	heading = heading.normalized()
	speed = species.cruise_speed * 0.5
	_set_mood(Mood.CRUISE)
	_pick_goal()
	_update_transform(0.0)


## Half the fish's length and height after random scaling, for keeping clear of walls.
func get_half_length() -> float:
	return species.length * 0.5 * _body_scale.z


func get_half_height() -> float:
	return species.body_height * 0.5 * _body_scale.y


func get_hide_piece() -> DecorPiece:
	return _hide_piece if is_instance_valid(_hide_piece) else null


func get_bank() -> float:
	return _bank


## Hands the fish to the player, or back to its AI.
func set_player_controlled(on: bool) -> void:
	player_controlled = on
	_body.layers = OWN_BODY_LAYER if on else 1
	if not on:
		_set_mood(Mood.CRUISE)
		_pick_goal()


## Moves a player-controlled fish: FishView calls this every frame.
func drive(global_pos: Vector3, new_heading: Vector3, new_speed: float, delta: float) -> void:
	if delta <= 0.0 or new_heading.is_zero_approx():
		return
	var previous := heading
	heading = new_heading.normalized()
	speed = new_speed
	global_position = global_pos
	var turn := Vector2(previous.x, previous.z).angle_to(Vector2(heading.x, heading.z)) / delta
	_yaw_rate = lerpf(_yaw_rate, turn, 1.0 - exp(-8.0 * delta))
	_update_transform(delta)
	_animate(delta)


## Everything needed to put this fish back, for undo and saving.
func get_state() -> Dictionary:
	return {"uid": uid, "species": species, "position": global_position, "heading": heading, "morph": morph, "look_seed": look_seed}


func _process(delta: float) -> void:
	if tank == null or delta <= 0.0 or player_controlled:
		return
	_neighbors = _manager.get_neighbors(self, _view_radius()) if _manager else ([] as Array[Fish])
	_update_mood(delta)
	_update_blocked(delta)
	_update_goal(delta)
	_react_to_threats()

	var previous := heading
	var wall := _wall_closeness()
	_turn_toward(_desired_direction(), species.turn_rate * (1.0 + maxf(wall, _blocked) * 1.5), delta)
	# Match the school's pace, and slow down near glass or decor so there's room to turn.
	var target := _target_speed
	if _school_count > 0 and mood == Mood.CRUISE:
		target = lerpf(target, _school_speed, species.schooling * 0.5)
	speed = move_toward(speed, target * lerpf(1.0, 0.45, maxf(wall, _blocked)), species.acceleration * delta)
	global_position += heading * speed * delta
	_keep_inside()
	_keep_out_of_decor()

	var turn := Vector2(previous.x, previous.z).angle_to(Vector2(heading.x, heading.z)) / delta
	_yaw_rate = lerpf(_yaw_rate, turn, 1.0 - exp(-8.0 * delta))
	_update_transform(delta)
	_animate(delta)


# --- Decisions ---------------------------------------------------------------

func _update_mood(delta: float) -> void:
	_mood_timer -= delta
	if _mood_timer > 0.0:
		return
	if _rng.randf() < species.shyness * 0.3 and _start_hiding():
		return
	var roll := _rng.randf()
	if roll < (1.0 - species.activity) * 0.35:
		_set_mood(Mood.HOVER)
	elif roll < (1.0 - species.activity) * 0.35 + species.activity * 0.15:
		_set_mood(Mood.DART)
	else:
		_set_mood(Mood.CRUISE)


func _set_mood(new_mood: Mood) -> void:
	mood = new_mood
	_hide_piece = null
	match mood:
		Mood.HOVER:
			_target_speed = species.cruise_speed * 0.12
			_mood_timer = _rng.randf_range(1.5, 4.0)
		Mood.DART:
			_target_speed = species.max_speed
			_mood_timer = _rng.randf_range(0.5, 1.1)
			_pick_goal()
		_:
			_target_speed = species.cruise_speed * _rng.randf_range(0.8, 1.15)
			_mood_timer = _rng.randf_range(3.0, 8.0)


## A fish that keeps nosing into the same rock picks a new goal away from
## it, and stops following its school for a moment.
func _update_blocked(delta: float) -> void:
	_solo_time = maxf(0.0, _solo_time - delta)
	_blocked_time = _blocked_time + delta if _blocked > 0.45 else 0.0
	if _blocked_time > GIVE_UP_TIME and mood != Mood.HIDE:
		_blocked_time = 0.0
		_solo_time = 2.5
		_pick_goal(true)


## Heads for the nearest plant, wood or pot to lurk there for a while.
func _start_hiding() -> bool:
	var piece := _manager.find_hiding_place(global_position) if _manager else null
	if piece == null:
		return false
	mood = Mood.HIDE
	_hide_piece = piece
	_hide_entered = false
	_hide_arrived = false
	# Each fish takes its own spot, so several can share a hiding place.
	var spread := piece.item.hide_radius * piece.scale.x
	_hide_offset = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.4, 0.4), _rng.randf_range(-1, 1)).limit_length(1.0) * spread
	_goal = piece.get_hide_entry()
	_target_speed = species.cruise_speed * 1.1
	_mood_timer = 15.0   # time to get there; the lurking time starts on arrival
	return true


## How much to steer around decor: less while slipping into a hiding spot,
## and not at all once there.
func _decor_avoid_weight() -> float:
	if mood != Mood.HIDE:
		return DECOR_AVOID_WEIGHT
	var dist := global_position.distance_to(_goal)
	if not _hide_entered:
		return DECOR_AVOID_WEIGHT * (0.4 if dist < 1.5 else 1.0)
	if dist < get_half_length() * 2.0:
		return 0.0
	return DECOR_AVOID_WEIGHT * (0.1 if dist < 2.0 else 1.0)


func _update_goal(delta: float) -> void:
	if mood == Mood.HIDE:
		if not is_instance_valid(_hide_piece) or not _hide_piece.is_inside_tree():
			_set_mood(Mood.CRUISE)
			return
		# First line up at the way in (if there is one), then go inside.
		if not _hide_entered:
			_goal = _hide_piece.get_hide_entry().clamp(_swim_box().position, _swim_box().end)
			if global_position.distance_to(_goal) < get_half_length() + 0.6:
				_hide_entered = true
		if _hide_entered:
			_goal = _hide_piece.get_hide_spot() + _hide_offset
			_goal.y = maxf(_goal.y, _floor_limit(_goal))
			var dist := global_position.distance_to(_goal)
			if dist < get_half_length() + 0.1:
				_target_speed = species.cruise_speed * 0.1   # arrived: lurk
				if not _hide_arrived:
					_hide_arrived = true
					_mood_timer = _rng.randf_range(5.0, 12.0)
			elif dist < 1.2:
				_target_speed = species.cruise_speed * 0.4   # nearly there: ease in
		return
	# Schooling fish follow the school's leader instead of picking their own goals.
	var leader := _school_leader() if _solo_time <= 0.0 else null
	if leader:
		var lead_to := leader.global_position if leader.player_controlled else leader._goal
		_goal = lead_to + _school_offset
		_goal_timer = 1.0
		return
	_goal_timer -= delta
	if _goal_timer <= 0.0 or global_position.distance_to(_goal) < get_half_length() * 3.0:
		_pick_goal()


## The nearby fish of the same kind with the lowest id, which the school
## follows. That fish follows its own leader in turn, or picks goals itself.
## A player swimming as this species leads too.
func _school_leader() -> Fish:
	if species.schooling < 0.4:
		return null
	var best: Fish = null
	for other in _neighbors:
		if other.species != species:
			continue
		if other.player_controlled:
			return other
		if other.uid < uid and (best == null or other.uid < best.uid):
			best = other
	return best


## Picks the best of a few random free points: far enough away to make a
## real swim, and preferably not straight behind, so the fish rarely U-turns.
## With `away_from_ahead`, it prefers the opposite: anywhere but straight on.
func _pick_goal(away_from_ahead := false) -> void:
	var size := tank.get_inner_size()
	var margin := get_half_length() + 0.3
	var best := global_position
	var best_score := -INF
	for i in 6:
		var p := tank.random_water_point(_rng, species.get_depth_range(), margin)
		if _manager and not _manager.is_point_free(p, get_half_height() + 0.1):
			continue
		var to_p := p - global_position
		var dist := to_p.length()
		var ahead := heading.dot(to_p / maxf(dist, 0.001))
		var score := minf(dist, size.x * 0.6) + ahead * size.x * (-0.4 if away_from_ahead else 0.25)
		if score > best_score:
			best_score = score
			best = p
	_goal = best
	_goal_timer = _rng.randf_range(4.0, 10.0)


## Darts away from danger, or for shy fish, often dives for cover instead.
func _react_to_threats() -> void:
	_flee_push = _flee()
	if _flee_push.length() > 0.5 and mood != Mood.DART and mood != Mood.HIDE:
		if species.shyness > 0.35 and _rng.randf() < species.shyness and _start_hiding():
			_target_speed = species.max_speed
		else:
			_set_mood(Mood.DART)


# --- Steering ----------------------------------------------------------------

func _desired_direction() -> Vector3:
	var school := _schooling()
	var to_goal := _goal - global_position
	var dir := to_goal.normalized() if to_goal.length_squared() > 0.0001 else heading
	if _school_count > 0:
		dir *= 1.0 - species.schooling * 0.5
	dir += school
	dir += _flee_push * FLEE_WEIGHT
	dir += _decor_avoidance() * _decor_avoid_weight()
	# Close to a hiding spot by the glass, trust the hard limits and let the fish in.
	var glass_weight := AVOID_WEIGHT * (0.3 if mood == Mood.HIDE and _goal.distance_to(global_position) < 1.5 else 1.0)
	dir += _avoidance() * glass_weight
	dir += _depth_pull()
	return dir.normalized() if dir.length_squared() > 0.0001 else heading


## Boids: keep a little personal space from every fish, and swim along with
## and towards fish of the same kind, as much as the species likes to school.
func _schooling() -> Vector3:
	var separation := Vector3.ZERO
	var align := Vector3.ZERO
	var center := Vector3.ZERO
	var pace := 0.0
	var count := 0
	for other in _neighbors:
		var offset := global_position - other.global_position
		var dist := offset.length()
		var personal := (get_half_length() + other.get_half_length()) * 1.1 + 0.08
		if dist < personal and dist > 0.0001:
			separation += offset / dist * (1.0 - dist / personal)
		if other.species == species:
			align += other.heading
			center += other.global_position
			pace += other.speed
			count += 1
	_school_count = count
	var force := separation * SEPARATION_WEIGHT
	# A hiding fish only keeps its personal space; the school mustn't pull it out.
	if count > 0 and species.schooling > 0.0 and mood != Mood.HIDE:
		_school_speed = pace / count
		if align.length_squared() > 0.0001:
			force += align.normalized() * species.schooling * ALIGN_WEIGHT
		force += (center / count - global_position).limit_length(1.0) * species.schooling * COHESION_WEIGHT
	return force


## The fish the player swims as, if it's big enough to be scary. Fish of the
## player's own kind school with it instead.
func _threat() -> Fish:
	if _manager == null:
		return null
	var player := _manager.player_fish
	if player == null or player == self or not is_instance_valid(player):
		return null
	if player.species == species or player.species.length < species.length * 0.7:
		return null
	return player


## Away from the player's fish, and a little away from much bigger fish.
func _flee() -> Vector3:
	var push := Vector3.ZERO
	var threat := _threat()
	if threat:
		push += _away_from(threat.global_position, threat.get_half_length() * 4.0 + 1.2)
	for other in _neighbors:
		if not other.player_controlled and other.species.length > species.length * 2.0:
			push += _away_from(other.global_position, other.get_half_length() * 2.0 + 0.4) * 0.5
	return push


## Points away from `point`, stronger the closer it is; zero beyond `radius`.
func _away_from(point: Vector3, radius: float) -> Vector3:
	var away := global_position - point
	var dist := away.length()
	if dist > radius or dist < 0.001:
		return Vector3.ZERO
	return away / dist * (1.0 - dist / radius)


## Steers around solid decor with three feelers: ahead, ahead-left and
## ahead-right. They're cast every other frame, staggered between fish.
func _decor_avoidance() -> Vector3:
	if (Engine.get_process_frames() + uid) % 2 == 0:
		_decor_push = _cast_feelers()
	return _decor_push


func _cast_feelers() -> Vector3:
	var space := get_world_3d().direct_space_state
	var look := get_half_length() * 2.5 + speed * 0.8 + 0.3
	var side := heading.cross(Vector3.UP)
	side = side.normalized() if side.length_squared() > 1e-6 else Vector3.RIGHT
	var origin := global_position
	var dirs := [heading, (heading - side * 0.6).normalized(), (heading + side * 0.6).normalized()]
	var clear := [look, look, look]
	var push := Vector3.ZERO
	for i in 3:
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dirs[i] * look, Layers.DECOR)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var dist := origin.distance_to(hit.position)
		clear[i] = dist
		push += hit.normal * (1.0 - dist / look) * (1.5 if i == 0 else 0.8)
	# The feelers only look ahead, so a fish gliding along a rock's flank never
	# sees it. Check for anything just past the body itself, too, and ease
	# away from that surface. Strongest when actually touching.
	_body_probe.radius = get_half_height() + 0.08
	var body_query := PhysicsShapeQueryParameters3D.new()
	body_query.shape = _body_probe
	body_query.transform = Transform3D(Basis.IDENTITY, origin)
	body_query.collision_mask = Layers.DECOR
	# Not while hiding: hiding spots are snug on purpose (the pot's mouth).
	var rest := {} if mood == Mood.HIDE else space.get_rest_info(body_query)
	if not rest.is_empty():
		var away: Vector3 = origin - rest.point
		var gap := away.length()
		var normal: Vector3 = away / gap if gap > 1e-4 else rest.normal
		push += normal * BODY_PUSH * (1.0 - clampf(gap / _body_probe.radius, 0.0, 1.0) + 0.3)

	_blocked = 1.0 - clear[0] / look
	if _blocked > 0.0:
		# Something straight ahead: turn to whichever side has more room, and rise a little.
		var turn_to := -side if clear[1] > clear[2] else side
		push += (turn_to + Vector3.UP * 0.3) * _blocked * 1.5
	return push


## Gently back into the species' depth band when it has drifted out of it.
func _depth_pull() -> Vector3:
	if mood == Mood.HIDE:
		return Vector3.ZERO
	var bottom := _floor_limit(global_position)
	var top := _swim_box().end.y
	if top <= bottom:
		return Vector3.ZERO
	var height := (global_position.y - bottom) / (top - bottom)
	var band := species.get_depth_range()
	if height < band.x:
		return Vector3.UP * (band.x - height) * 2.0
	if height > band.y:
		return Vector3.DOWN * (height - band.y) * 2.0
	return Vector3.ZERO


func _view_radius() -> float:
	return clampf(species.length * 3.0 + 0.5, 1.0, FishManager.MAX_NEIGHBOR_RADIUS)


## The box the fish's centre has to stay in, in global space.
## Worked out once per frame, since steering asks for it several times.
func _swim_box() -> AABB:
	var frame := Engine.get_process_frames()
	if frame == _box_frame:
		return _box_cache
	var box := tank.get_global_water_aabb()
	var side := get_half_length() + 0.1
	var top := get_half_height() + 0.1
	box.position += Vector3(side, 0.0, side)
	box.size -= Vector3(side * 2.0, top, side * 2.0)
	_box_cache = box
	_box_frame = frame
	return box


func _floor_limit(point: Vector3) -> float:
	return tank.get_floor_y_global(point) + get_half_height() + 0.08


## Looks ahead along the heading and pushes away from whatever is coming up.
func _avoidance() -> Vector3:
	var look := get_half_length() * 2.0 + speed * 0.6 + 0.4
	var ahead := global_position + heading * look
	var box := _swim_box()
	var margin := maxf(look, 1.0)
	var push := Vector3.ZERO
	push.x += _push(ahead.x - box.position.x, margin) - _push(box.end.x - ahead.x, margin)
	push.z += _push(ahead.z - box.position.z, margin) - _push(box.end.z - ahead.z, margin)
	push.y -= _push(box.end.y - ahead.y, margin * 0.6)
	push.y += _push(ahead.y - _floor_limit(ahead), margin * 0.6)
	return push


## 0 when `distance` is beyond `margin`, rising past 1 as it goes negative.
func _push(distance: float, margin: float) -> float:
	return clampf((margin - distance) / margin, 0.0, 2.0)


## 0 in open water, 1 when touching the glass, sand or surface.
func _wall_closeness() -> float:
	var box := _swim_box()
	var p := global_position
	var nearest := minf(
		minf(p.x - box.position.x, box.end.x - p.x),
		minf(p.z - box.position.z, box.end.z - p.z))
	nearest = minf(nearest, minf(box.end.y - p.y, p.y - _floor_limit(p)))
	return clampf(1.0 - nearest / 1.0, 0.0, 1.0)


func _turn_toward(dir: Vector3, rate: float, delta: float) -> void:
	dir = _limit_pitch(dir)
	var angle := heading.angle_to(dir)
	if angle > 0.0001:
		var axis := heading.cross(dir)
		if axis.length_squared() < 1e-8:
			axis = Vector3.UP
		heading = heading.rotated(axis.normalized(), minf(angle, rate * delta))
	heading = _limit_pitch(heading)


## Clamps a direction to the species' steepest climb or dive.
func _limit_pitch(v: Vector3) -> Vector3:
	var flat := Vector2(v.x, v.z)
	if flat.length_squared() < 1e-6:
		flat = Vector2(heading.x, heading.z)
		if flat.length_squared() < 1e-6:
			flat = Vector2(0.0, -1.0)
	flat = flat.normalized()
	var max_pitch := deg_to_rad(species.max_pitch_deg)
	var pitch := clampf(atan2(v.y, Vector2(v.x, v.z).length()), -max_pitch, max_pitch)
	return Vector3(flat.x * cos(pitch), sin(pitch), flat.y * cos(pitch))


## A last safety net: steering should keep the fish in, this makes sure of it.
func _keep_inside() -> void:
	var box := _swim_box()
	var p := global_position.clamp(box.position, box.end)
	p.y = maxf(p.y, _floor_limit(p))
	global_position = p


## Another safety net, for rocks and other closed decor: if the fish ended up
## inside one (say a rock was dropped on it), step back out, or after a few
## tries move it to open water.
func _keep_out_of_decor() -> void:
	if _manager == null:
		return
	if _manager.is_point_free(global_position):
		_last_free = global_position
		_stuck_checks = 0
		return
	_stuck_checks += 1
	if _stuck_checks > 20 or not _manager.is_point_free(_last_free):
		global_position = _manager.random_free_point(species, _rng)
		_last_free = global_position
		_stuck_checks = 0
	else:
		global_position = _last_free
		if _stuck_checks == 1:
			heading = -heading


# --- Looks -------------------------------------------------------------------

func _update_transform(delta: float) -> void:
	# A positive Vector2 angle in the XZ plane is a right turn, and fish lean into turns.
	var target_bank := clampf(-_yaw_rate * BANK_PER_TURN, -MAX_BANK, MAX_BANK)
	_bank = target_bank if delta == 0.0 else lerpf(_bank, target_bank, 1.0 - exp(-6.0 * delta))
	var b := Basis.looking_at(heading, Vector3.UP) * Basis(Vector3.BACK, _bank)
	global_basis = b.scaled(_body_scale)


func _animate(delta: float) -> void:
	var speed_ratio := speed / maxf(species.cruise_speed, 0.01)
	var beats := species.tail_beat_rate * (0.35 + 0.65 * speed_ratio) + absf(_yaw_rate) * 0.3
	_swim_phase = wrapf(_swim_phase + beats * TAU * delta, 0.0, TAU)
	var amplitude := species.swim_amplitude * clampf(0.35 + 0.55 * speed_ratio, 0.3, 1.3)
	_material.set_shader_parameter(&"swim_phase", _swim_phase)
	_material.set_shader_parameter(&"swim_amplitude", amplitude)
	_material.set_shader_parameter(&"turn_bend", _bank / MAX_BANK * 0.6)
