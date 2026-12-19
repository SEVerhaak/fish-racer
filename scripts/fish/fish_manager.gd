class_name FishManager
extends Node3D
## Owns every fish in the tank: spawning, removing and finding them.
## A starter school is added at launch; the build tools add the rest.
##
## Also answers the questions fish ask while swimming: who is nearby (from
## a grid rebuilt each frame, so a fish only checks the cells around it),
## whether a spot is free of solid decor, and where to hide.

signal population_changed

const FISH_SCENE := preload("res://scenes/fish/fish.tscn")
## Grid cell size. A neighbour search checks the cell around the fish and
## the 26 next to it, which covers anything up to one cell away.
const CELL := 2.0
const MAX_NEIGHBOR_RADIUS := CELL
## Like real schools, a fish only pays attention to a handful of others.
const MAX_NEIGHBORS := 10

@export var tank: Tank
@export var decor_manager: DecorManager
@export var starter_species: FishSpecies
@export_range(0, 100) var starter_count := 10

## The fish the player is swimming as, if any. Other fish flee from it.
var player_fish: Fish

var _rng := RandomNumberGenerator.new()
var _next_uid := 1
var _grid := {}
var _probe := SphereShape3D.new()
## The 27 cells around a fish, its own cell first, then sides, edges and corners.
var _CELL_ORDER: Array[Vector3i] = _make_cell_order()


static func _make_cell_order() -> Array[Vector3i]:
	var cells: Array[Vector3i] = []
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				cells.append(Vector3i(x, y, z))
	cells.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.length_squared() < b.length_squared())
	return cells


func _ready() -> void:
	_rng = GameRandom.make()
	if tank == null:
		push_warning("FishManager has no tank assigned.")
		return
	if starter_species:
		for i in starter_count:
			spawn(starter_species)


## Runs before the fish themselves, since they are this node's children.
func _process(_delta: float) -> void:
	_grid.clear()
	for child in get_children():
		var fish := child as Fish
		if fish:
			var key := Vector3i((fish.global_position / CELL).floor())
			if _grid.has(key):
				_grid[key].append(fish)
			else:
				_grid[key] = [fish]


func next_uid() -> int:
	return _next_uid


## Adds a fish. With no position given, it appears at a random free spot in
## the species' preferred depth band; with no heading, it faces a random way.
## `morph` and `look_seed` set the fish's color form and its own small
## differences; -1 picks them at random.
func spawn(species: FishSpecies, global_pos: Variant = null, heading := Vector3.ZERO, uid := 0, morph := -1, look_seed := -1) -> Fish:
	var fish: Fish = FISH_SCENE.instantiate()
	fish.species = species
	fish.morph = morph
	fish.look_seed = look_seed
	fish.tank = tank
	fish.heading = heading
	fish.uid = uid if uid > 0 else _next_uid
	_next_uid = maxi(_next_uid, fish.uid + 1)
	if global_pos == null:
		global_pos = random_free_point(species, _rng)
	fish.position = to_local(global_pos)
	add_child(fish)
	population_changed.emit()
	return fish


## Recreates a fish from Fish.get_state().
func spawn_from_state(state: Dictionary) -> Fish:
	return spawn(state.species, state.position, state.heading, state.uid, state.get("morph", -1), state.get("look_seed", -1))


func remove(fish: Fish) -> void:
	if fish and fish.get_parent() == self:
		remove_child(fish)
		fish.queue_free()
		population_changed.emit()


func find(uid: int) -> Fish:
	for fish in get_all():
		if fish.uid == uid:
			return fish
	return null


func get_all() -> Array[Fish]:
	var result: Array[Fish] = []
	for child in get_children():
		if child is Fish:
			result.append(child)
	return result


func get_count() -> int:
	return get_all().size()


## Up to MAX_NEIGHBORS other fish within `radius` (at most
## MAX_NEIGHBOR_RADIUS) of `fish`, nearest cells first.
func get_neighbors(fish: Fish, radius: float) -> Array[Fish]:
	var result: Array[Fish] = []
	var pos := fish.global_position
	var base := Vector3i((pos / CELL).floor())
	var r2 := radius * radius
	for offset in _CELL_ORDER:
		var cell: Variant = _grid.get(base + offset)
		if cell == null:
			continue
		for other: Fish in cell:
			if other != fish and other.global_position.distance_squared_to(pos) < r2:
				result.append(other)
				if result.size() >= MAX_NEIGHBORS:
					return result
	return result


## True when a ball of `radius` at `point` doesn't touch any solid decor.
func is_point_free(point: Vector3, radius := 0.0) -> bool:
	var space := get_world_3d().direct_space_state
	if radius <= 0.0:
		var query := PhysicsPointQueryParameters3D.new()
		query.position = point
		query.collision_mask = Layers.DECOR
		return space.intersect_point(query, 1).is_empty()
	_probe.radius = radius
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _probe
	params.transform = Transform3D(Basis.IDENTITY, point)
	params.collision_mask = Layers.DECOR
	return space.intersect_shape(params, 1).is_empty()


## A random spot in the species' depth band that's clear of solid decor.
func random_free_point(species: FishSpecies, rng: RandomNumberGenerator) -> Vector3:
	var margin := species.length * 0.6 + 0.3
	var point := tank.random_water_point(rng, species.get_depth_range(), margin)
	for i in 12:
		if is_point_free(point, species.body_height * 0.6):
			return point
		point = tank.random_water_point(rng, Vector2(0.0, 1.0), margin)
	return point


## A nearby decor piece to hide in or by, or null. Crowded places count
## as further away, so hiders spread over the tank's hiding places.
func find_hiding_place(near: Vector3, max_distance := 8.0) -> DecorPiece:
	if decor_manager == null:
		return null
	var hiders := {}
	for fish in get_all():
		if fish.mood == Fish.Mood.HIDE and fish.get_hide_piece():
			hiders[fish.get_hide_piece()] = hiders.get(fish.get_hide_piece(), 0) + 1
	var best: DecorPiece = null
	var best_score := max_distance
	for piece in decor_manager.get_all():
		if piece.item.hideable:
			var crowd: int = hiders.get(piece, 0)
			var score: float = near.distance_to(piece.get_hide_spot()) + crowd * 2.5
			if score < best_score:
				best_score = score
				best = piece
	return best
