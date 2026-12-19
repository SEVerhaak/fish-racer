extends SceneTree
## Builds the sample tanks in res://data/samples/. Run from the project folder:
##   godot --path . --fixed-fps 60 -s res://tools/make_samples.gd
## (Windowed, not --headless, so decorations get real collision checks.)
##
## Each sample is placed through the build tools, so every piece passes the
## same fit checks as one placed by hand, then the fish swim for a few
## seconds so they're spread out naturally before the tank is saved.

const OUT_DIR := "res://data/samples"

var main: Node
var tank: Tank
var bc: BuildController
var fm: FishManager
var dm: DecorManager
var sm: SaveManager
var cat: Catalog
var rng := RandomNumberGenerator.new()
var skipped := 0


func _initialize() -> void:
	# Before the scene exists, so every generator in it is seeded too.
	GameRandom.seed = 1234
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _decor(id: String) -> DecorItem:
	for d in cat.decor:
		if d.id == id:
			return d
	push_error("No decoration " + id)
	return null


func _species(id: String) -> FishSpecies:
	for s in cat.fish:
		if s.id == id:
			return s
	push_error("No species " + id)
	return null


## Places a decoration at tank position (x, z), turned by `yaw`. Tries a few
## nearby spots if it doesn't fit. `morph` -1 lets it pick a color form.
func put(id: String, x: float, z: float, yaw := 0.0, morph := -1) -> void:
	var item := _decor(id)
	for attempt in 8:
		bc.begin_placing(item)
		bc.active_morph = morph
		bc._ghost_yaw = yaw + attempt * 0.4
		var jitter := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.35 * attempt
		var p := tank.to_global(Vector3(x + jitter.x, 0, z + jitter.y))
		bc._update_decor_ghost(Vector3(p.x, tank.get_floor_y_global(p), p.z))
		if bc.ghost_valid:
			bc._commit()
			bc.cancel()
			for i in 3:
				await physics_frame
			return
	bc.cancel()
	skipped += 1
	print("  could not fit %s at %.1f, %.1f" % [id, x, z])


func fish(id: String, count: int, morph := -1) -> void:
	for i in count:
		fm.spawn(_species(id), null, Vector3.ZERO, 0, morph)


func _begin(preset: Tank.Preset, flow: float) -> void:
	sm.new_tank()
	tank.preset = preset
	await tank.rebuilt
	tank.current_strength = flow
	await _wait(3)


func _finish(id: String, name: String, description: String, order: int) -> void:
	bc.set_process(true)
	await _wait(360)
	bc.set_process(false)
	var data := sm.to_dict(name)
	data["description"] = description
	data["order"] = order
	data["saved_at"] = 0
	var f := FileAccess.open("%s/%s.json" % [OUT_DIR, id], FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	print("%s: %d decorations, %d fish" % [name, dm.get_count(), fm.get_count()])


func _run() -> void:
	rng.seed = 1234
	await _wait(10)
	tank = main.get_node("Tank")
	bc = main.get_node("BuildController")
	fm = main.get_node("FishManager")
	dm = main.get_node("DecorManager")
	sm = main.get_node("SaveManager")
	cat = load("res://data/catalog.tres")
	bc.set_process(false)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	# 1. A friendly mixed community, the one that opens on first launch.
	await _begin(Tank.Preset.MEDIUM, 0.35)
	await put("driftwood", 0.4, -1.3, 0.15, 0)
	await put("sword_plant", -4.2, -1.3, 0.0, 0)
	await put("vallisneria", 5.0, -1.6, 0.0, 0)
	await put("vallisneria", 3.9, -1.9, 0.0, 0)
	await put("java_fern", -2.0, -1.6, 0.0, 0)
	await put("cryptocoryne", -3.6, 1.1, 0.0, 0)
	await put("cryptocoryne", -2.6, 1.6, 0.0, 1)
	await put("anubias", 2.6, 0.6, 0.0, 0)
	await put("round_rock", 4.4, 1.3, 0.0, 0)
	await put("round_rock", -0.8, 1.5, 0.0, 0)
	await put("grass_tuft", 1.0, 1.7, 0.0, 0)
	await put("hairgrass", -1.2, 0.6)
	await put("moss_ball", 3.4, 1.8)
	await put("clay_pot", -4.6, 0.2, 1.3)
	fish("neon_tetra", 12)
	fish("harlequin_rasbora", 8)
	fish("corydoras", 3, 0)
	fish("corydoras", 3, 1)
	fish("honey_gourami", 2)
	fish("otocinclus", 3)
	await _finish("community_tank", "Community Tank", "Neons, rasboras and a pair of honey gouramis over driftwood and swords. A peaceful mix to start from.", 1)

	# 2. Nature-style stone garden.
	await _begin(Tank.Preset.LARGE, 0.35)
	await put("seiryu_stone", -2.2, -0.9, 0.4, 0)
	await put("seiryu_stone", -3.6, -1.6, 1.7, 0)
	await put("seiryu_stone", -0.8, -1.9, 2.6, 1)
	await put("seiryu_stone", 3.8, -0.6, 0.9, 0)
	await put("seiryu_stone", 5.0, -1.5, 2.2, 1)
	await put("pebble_pile", 0.8, 1.9, 0.0, 0)
	for p in [[-6.5, 2.2], [-4.2, 2.5], [-1.5, 2.6], [1.5, 0.6], [3.0, 2.4], [5.8, 2.0], [7.0, 0.2], [-6.8, -0.4], [0.6, -1.0], [-4.6, 0.6]]:
		await put("hairgrass", p[0], p[1])
	await put("cryptocoryne", -5.2, -2.4, 0.0, 0)
	await put("cryptocoryne", 6.8, -2.4, 0.0, 0)
	await put("vallisneria", -7.6, -2.8, 0.0, 0)
	await put("vallisneria", 7.6, -2.8, 0.0, 0)
	fish("rummy_nose_tetra", 16)
	fish("celestial_pearl_danio", 10, 0)
	fish("otocinclus", 4)
	await _finish("stone_garden", "Stone Garden", "Seiryu stones on a hairgrass lawn, in the Japanese iwagumi style, with a tight school of rummy-noses.", 2)

	# 3. Amazon blackwater.
	await _begin(Tank.Preset.LARGE, 0.0)
	await put("driftwood", -3.0, -1.4, 0.3, 2)
	await put("driftwood", 2.8, -2.0, -0.4, 0)
	await put("sword_plant", -6.6, -2.2, 0.0, 0)
	await put("sword_plant", 6.6, -2.2, 0.0, 1)
	await put("tiger_lotus", 0.2, -0.6, 0.0, 0)
	await put("java_fern", 5.0, 0.4, 0.0, 1)
	await put("cryptocoryne", -5.0, 1.4, 0.0, 1)
	await put("cryptocoryne", -3.8, 2.2, 0.0, 1)
	await put("anubias", 3.0, 1.8, 0.0, 0)
	await put("clay_pot", 6.8, 2.0, 2.2)
	await put("round_rock", -1.4, 2.2, 0.0, 1)
	fish("angelfish", 3, 0)
	fish("neon_tetra", 18)
	fish("glowlight_tetra", 10)
	fish("corydoras", 5, 3)
	fish("bristlenose_pleco", 1, 0)
	await _finish("amazon_blackwater", "Amazon Blackwater", "Still, tea-colored water in spirit: angelfish over tangled roots, tetras below, and a pleco in the pot.", 3)

	# 4. Livebearers.
	await _begin(Tank.Preset.MEDIUM, 0.35)
	await put("sandstone_ledge", -3.2, -0.6, 0.3, 0)
	await put("stem_plant", -5.0, -1.8, 0.0, 0)
	await put("stem_plant", -4.0, -2.0, 0.0, 2)
	await put("cabomba", 4.6, -1.8, 0.0, 0)
	await put("cabomba", 3.6, -2.0, 0.0, 0)
	await put("vallisneria", 4.4, -0.4, 0.0, 1)
	await put("java_fern", 0.6, -1.5, 0.0, 0)
	await put("moss_ball", 1.8, 1.6)
	await put("moss_ball", 2.3, 1.9)
	await put("grass_tuft", -0.8, 1.6, 0.0, 1)
	await put("anubias", 2.6, -0.2, 0.0, 2)
	fish("guppy", 8)
	fish("platy", 5)
	fish("endler", 6)
	fish("swordtail", 2)
	fish("molly", 2)
	await _finish("livebearer_garden", "Livebearer Garden", "Guppies, platies, endlers, swordtails and mollies among red stem plants and cabomba. Lots of color.", 4)

	# 5. Fast fish in strong flow.
	await _begin(Tank.Preset.MEDIUM, 0.8)
	await put("rock_arch", -2.8, -1.0, 0.1, 0)
	await put("slate_stack", 3.2, -1.2, -0.3, 0)
	await put("lava_rock", 0.4, 0.4, 0.6, 0)
	await put("lava_rock", 4.6, 1.0, 1.4, 1)
	await put("round_rock", -5.0, 1.2, 0.0, 2)
	await put("cabomba", -4.8, -1.5, 0.0, 0)
	await put("cabomba", 5.3, -2.0, 0.0, 0)
	await put("cabomba", 4.6, -1.6, 0.0, 1)
	await put("anubias", 1.4, 1.2, 0.0, 0)
	await put("pebble_pile", -1.0, 1.7, 0.0, 2)
	await put("air_stone", 2.0, -2.0)
	fish("tiger_barb", 10)
	fish("zebra_danio", 8)
	fish("white_cloud_minnow", 8)
	fish("kuhli_loach", 4)
	await _finish("river_rapids", "River Rapids", "Strong flow over rocks and an arch: tiger barbs, danios and white clouds racing, kuhli loaches below.", 5)

	# 6. Treasure lagoon, just for fun.
	await _begin(Tank.Preset.SMALL, 0.35)
	await put("castle", -1.6, -0.6, 0.3)
	await put("treasure_chest", 2.0, 0.4, -0.5)
	await put("quartz_cluster", 2.8, -1.1, 0.0, 2)
	await put("quartz_cluster", -3.2, 1.0, 0.0, 1)
	await put("pebble_pile", 0.2, 1.2, 0.0, 1)
	await put("grass_tuft", -2.4, 1.5, 0.0, 0)
	await put("stem_plant", 3.4, 1.4, 0.0, 2)
	await put("air_stone", -0.2, -1.4)
	fish("platy", 4, 2)
	fish("cherry_barb", 6)
	fish("ember_tetra", 8)
	await _finish("treasure_lagoon", "Treasure Lagoon", "A small tank with a castle, a bubbling treasure chest and crystals. Mickey Mouse platies guard the gold.", 6)

	print("done, %d piece(s) didn't fit" % skipped)
	quit()
