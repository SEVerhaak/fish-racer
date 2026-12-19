class_name DecorManager
extends Node3D
## Owns every decoration in the tank: adding, removing and finding them.
## When the tank is rebuilt at another size, pieces are moved back inside
## the glass and re-seated on the new sand.

signal changed

@export var tank: Tank

var _next_uid := 1


func _ready() -> void:
	if tank:
		tank.rebuilt.connect(_on_tank_rebuilt)


func next_uid() -> int:
	return _next_uid


## Creates a piece from a state made by DecorPiece.get_state() or by the build tools.
func add_from_state(state: Dictionary) -> DecorPiece:
	var piece := DecorPiece.new()
	piece.item = state.item
	piece.variant = state.variant
	piece.uid = state.uid if state.uid > 0 else _next_uid
	piece.base_floor = state.get("base_floor", 0.0)
	piece.morph = state.get("morph", -1)
	piece.look_seed = state.get("look_seed", -1)
	piece.name = "%s_%d" % [piece.item.id, piece.uid]
	_next_uid = maxi(_next_uid, piece.uid + 1)
	add_child(piece)
	piece.global_transform = state.transform
	changed.emit()
	return piece


func remove(piece: DecorPiece) -> void:
	if piece and piece.get_parent() == self:
		remove_child(piece)
		piece.queue_free()
		changed.emit()


func find(uid: int) -> DecorPiece:
	for piece in get_all():
		if piece.uid == uid:
			return piece
	return null


func get_all() -> Array[DecorPiece]:
	var result: Array[DecorPiece] = []
	for child in get_children():
		if child is DecorPiece:
			result.append(child)
	return result


func get_count() -> int:
	return get_all().size()


func _on_tank_rebuilt() -> void:
	var water := tank.get_global_water_aabb()
	for piece in get_all():
		var box := piece.get_global_aabb()
		var p := piece.global_position
		# Push the piece back inside the glass if the tank got smaller.
		p.x += maxf(0.0, water.position.x - box.position.x) - maxf(0.0, box.end.x - water.end.x)
		p.z += maxf(0.0, water.position.z - box.position.z) - maxf(0.0, box.end.z - water.end.z)
		# Follow the sand up or down by however much it changed under the piece.
		var local := tank.to_local(p)
		var new_floor := tank.get_substrate_height(local.x, local.z)
		p.y += new_floor - piece.base_floor
		piece.base_floor = new_floor
		piece.global_position = p
	changed.emit()
