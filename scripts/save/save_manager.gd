class_name SaveManager
extends Node
## Saves and loads whole aquariums: the tank size and sand, every decoration
## and every fish. Each save is a small JSON file in user://aquariums/.
## In the browser, user:// lives in the browser's own storage (IndexedDB),
## so saves stay put between visits on the same browser.
##
## The tank is also saved automatically a moment after every change, and
## that autosave is loaded on the next launch.
##
## Fish and decor are saved by their catalog ids, never by file path, so
## saves keep working when resources move around. Anything a save mentions
## that the catalog no longer has is skipped.

signal saves_changed
signal loaded(name: String)

const SAVE_DIR := "user://aquariums"
## Ready-made aquariums that come with the game, in the same format as saves.
## Made by res://tools/make_samples.gd.
const SAMPLE_DIR := "res://data/samples"
## Opened on the very first launch, when there's no autosave yet.
const FIRST_SAMPLE := "community_tank"
const AUTOSAVE_FILE := "autosave"
const FORMAT := 1
## How long after the last change the autosave is written.
const AUTOSAVE_DELAY := 2.0

@export var tank: Tank
@export var decor_manager: DecorManager
@export var fish_manager: FishManager
@export var build_controller: BuildController
@export var catalog: Catalog

## The name of the aquarium on screen, as last saved or loaded.
var current_name := ""
## Off when the game is run by a test script, so tests never touch saves.
var autosave_enabled := true
## Where saves go. Tests point this somewhere else.
var save_dir := SAVE_DIR

## True on the very first launch, when a sample tank was opened.
var first_launch := false

var _dirty := false
var _dirty_time := 0.0
var _loading := false


func _ready() -> void:
	var args := OS.get_cmdline_args()
	if "-s" in args or "--script" in args or "--no-autosave" in OS.get_cmdline_user_args():
		autosave_enabled = false
	DirAccess.make_dir_recursive_absolute(save_dir)
	decor_manager.changed.connect(_mark_dirty)
	fish_manager.population_changed.connect(_mark_dirty)
	tank.rebuilt.connect(_mark_dirty)
	tank.current_changed.connect(_mark_dirty)
	build_controller.history_changed.connect(_mark_dirty)
	if autosave_enabled:
		if FileAccess.file_exists(_path(AUTOSAVE_FILE)):
			load_file.call_deferred(AUTOSAVE_FILE)
		else:
			first_launch = true
			load_sample.call_deferred(FIRST_SAMPLE)


func _process(delta: float) -> void:
	if _dirty:
		_dirty_time += delta
		if _dirty_time >= AUTOSAVE_DELAY:
			_autosave()


func _notification(what: int) -> void:
	# Leaving the page or closing the window: write any change that's pending.
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _dirty:
			_autosave()


## True where saves outlive the session. Private browsing windows, for
## example, may throw their storage away when closed.
func is_storage_persistent() -> bool:
	return OS.is_userfs_persistent()


# --- Saves on disk ----------------------------------------------------------------

## Every named save, newest first: {file, name, saved_at, fish, decor}.
func list_saves() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	DirAccess.make_dir_recursive_absolute(save_dir)
	for file_name in DirAccess.get_files_at(save_dir):
		if not file_name.ends_with(".json"):
			continue
		var file := file_name.get_basename()
		if file == AUTOSAVE_FILE:
			continue
		var data := _read(file)
		if data.is_empty():
			continue
		result.append({
			"file": file,
			"name": str(data.get("name", file)),
			"saved_at": int(data.get("saved_at", 0)),
			"fish": (data.get("fish", []) as Array).size(),
			"decor": (data.get("decor", []) as Array).size(),
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.saved_at > b.saved_at)
	return result


## True if saving under this name would replace an existing save.
func save_exists(save_name: String) -> bool:
	return FileAccess.file_exists(_path(file_for_name(save_name)))


## Saves the tank as it is now. Returns false if it couldn't be written.
func save(save_name: String) -> bool:
	save_name = save_name.strip_edges()
	if save_name.is_empty():
		return false
	if not _write(file_for_name(save_name), to_dict(save_name)):
		return false
	current_name = save_name
	_autosave()
	saves_changed.emit()
	return true


## The sample tanks, in name order: {id, name, description, fish, decor}.
func list_samples() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for file_name in DirAccess.get_files_at(SAMPLE_DIR):
		# Exported games may list files with an extra suffix; take the .json only.
		if not file_name.ends_with(".json"):
			continue
		var data := _read_path("%s/%s" % [SAMPLE_DIR, file_name])
		if data.is_empty():
			continue
		result.append({
			"id": file_name.get_basename(),
			"name": str(data.get("name", file_name.get_basename())),
			"description": str(data.get("description", "")),
			"fish": (data.get("fish", []) as Array).size(),
			"decor": (data.get("decor", []) as Array).size(),
			"order": int(data.get("order", 99)),
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.name < b.name if a.order == b.order else a.order < b.order)
	return result


## Replaces the tank with a sample. It's then the player's to change and
## save under a name of their own; the sample itself never changes.
func load_sample(id: String) -> bool:
	var data := _read_path("%s/%s.json" % [SAMPLE_DIR, id])
	if data.is_empty():
		return false
	await apply_dict(data)
	loaded.emit(current_name)
	_mark_dirty()
	return true


func delete(file: String) -> void:
	DirAccess.remove_absolute(_path(file))
	saves_changed.emit()


## Replaces the tank with a saved one. Returns false if the save couldn't be read.
func load_file(file: String) -> bool:
	var data := _read(file)
	if data.is_empty():
		return false
	await apply_dict(data)
	loaded.emit(current_name)
	return true


## Empties the tank, keeping its size and sand.
func new_tank() -> void:
	_loading = true
	_clear()
	current_name = ""
	build_controller.clear_history()
	_loading = false
	_mark_dirty()


## The file name a save of this name goes to: lower case, dashes for spaces.
static func file_for_name(save_name: String) -> String:
	var slug := ""
	for c in save_name.strip_edges().to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			slug += c
		elif not slug.ends_with("-"):
			slug += "-"
	slug = slug.trim_prefix("-").trim_suffix("-")
	if slug.is_empty() or slug == AUTOSAVE_FILE:
		slug = "aquarium-" + slug if slug else "aquarium"
	return slug


# --- Converting ---------------------------------------------------------------------

## The whole aquarium as plain data. Positions are relative to the tank.
func to_dict(save_name := current_name) -> Dictionary:
	var to_tank := tank.global_transform.affine_inverse()
	var decor := []
	for piece in decor_manager.get_all():
		decor.append({
			"id": piece.item.id,
			"variant": piece.variant,
			"transform": _from_transform(to_tank * piece.global_transform),
			"base_floor": piece.base_floor,
			"morph": piece.morph,
			"look_seed": piece.look_seed,
		})
	var fish := []
	for f in fish_manager.get_all():
		fish.append({
			"species": f.species.id,
			"morph": f.morph,
			"look_seed": f.look_seed,
			"position": _from_vector(to_tank * f.global_position),
			"heading": _from_vector(to_tank.basis * f.heading),
		})
	return {
		"format": FORMAT,
		"name": save_name,
		"saved_at": int(Time.get_unix_time_from_system()),
		"tank": {
			"preset": Tank.Preset.keys()[tank.preset],
			"custom_size": _from_vector(tank.custom_size),
			"substrate_seed": tank.substrate_seed,
			"current": tank.current_strength,
		},
		"decor": decor,
		"fish": fish,
	}


## Rebuilds the aquarium from data made by to_dict(). Waits for the tank
## to be rebuilt if its size changed.
func apply_dict(data: Dictionary) -> void:
	_loading = true
	build_controller.cancel()
	build_controller.deselect()
	_clear()

	var tank_data: Dictionary = data.get("tank", {})
	var preset_name := str(tank_data.get("preset", "MEDIUM"))
	var preset: int = Tank.Preset.keys().find(preset_name)
	var custom := _to_vector(tank_data.get("custom_size", null), tank.custom_size)
	var sand_seed := int(tank_data.get("substrate_seed", tank.substrate_seed))
	tank.current_strength = clampf(float(tank_data.get("current", 0.35)), 0.0, 1.0)
	if preset >= 0 and (preset != tank.preset or custom != tank.custom_size or sand_seed != tank.substrate_seed):
		tank.custom_size = custom
		tank.substrate_seed = sand_seed
		tank.preset = preset as Tank.Preset
		await tank.rebuilt

	var items := {}
	for item in catalog.decor:
		items[item.id] = item
	var species := {}
	for s in catalog.fish:
		species[s.id] = s
	var skipped := 0
	for entry: Dictionary in data.get("decor", []):
		var item: DecorItem = items.get(str(entry.get("id", "")))
		if item == null:
			skipped += 1
			continue
		decor_manager.add_from_state({
			"uid": 0,
			"item": item,
			"variant": clampi(int(entry.get("variant", 0)), 0, item.variants - 1),
			"transform": tank.global_transform * _to_transform(entry.get("transform", null)),
			"base_floor": float(entry.get("base_floor", 0.0)),
			"morph": int(entry.get("morph", -1)) if int(entry.get("morph", -1)) < item.patterns.size() else -1,
			"look_seed": int(entry.get("look_seed", -1)),
		})
	for entry: Dictionary in data.get("fish", []):
		var s: FishSpecies = species.get(str(entry.get("species", "")))
		if s == null:
			skipped += 1
			continue
		var pos := tank.global_transform * _to_vector(entry.get("position", null), Vector3.ZERO)
		var heading := tank.global_transform.basis * _to_vector(entry.get("heading", null), Vector3.ZERO)
		if not tank.is_point_in_water(pos):
			pos = fish_manager.random_free_point(s, GameRandom.make())
		var morph := int(entry.get("morph", -1))
		fish_manager.spawn(s, pos, heading.normalized(), 0, morph if morph < s.patterns.size() else -1, int(entry.get("look_seed", -1)))
	if skipped > 0:
		push_warning("Skipped %d things this game no longer has." % skipped)

	current_name = str(data.get("name", ""))
	build_controller.clear_history()
	_loading = false
	_dirty = false


func _clear() -> void:
	for f in fish_manager.get_all():
		fish_manager.remove(f)
	for piece in decor_manager.get_all():
		decor_manager.remove(piece)


# --- Files ----------------------------------------------------------------------------

func _mark_dirty() -> void:
	if _loading or not autosave_enabled:
		return
	_dirty = true
	_dirty_time = 0.0


func _autosave() -> void:
	_dirty = false
	if autosave_enabled:
		_write(AUTOSAVE_FILE, to_dict())


func _path(file: String) -> String:
	return "%s/%s.json" % [save_dir, file]


func _write(file: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(save_dir)
	var f := FileAccess.open(_path(file), FileAccess.WRITE)
	if f == null:
		push_error("Couldn't save %s: %s" % [file, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


func _read(file: String) -> Dictionary:
	return _read_path(_path(file))


func _read_path(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not parsed is Dictionary or int(parsed.get("format", 0)) > FORMAT:
		push_warning("Couldn't read save %s." % path.get_file())
		return {}
	return parsed


static func _from_vector(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


static func _to_vector(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and value.size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


## Basis columns, then origin: 12 numbers.
static func _from_transform(t: Transform3D) -> Array:
	return _from_vector(t.basis.x) + _from_vector(t.basis.y) + _from_vector(t.basis.z) + _from_vector(t.origin)


static func _to_transform(value: Variant) -> Transform3D:
	if not value is Array or value.size() != 12:
		return Transform3D.IDENTITY
	var n: Array = value
	var v := func(i: int) -> Vector3: return Vector3(float(n[i]), float(n[i + 1]), float(n[i + 2]))
	return Transform3D(Basis(v.call(0), v.call(3), v.call(6)), v.call(9))
