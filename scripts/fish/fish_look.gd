class_name FishLook
## Makes the material for one fish: its species' swim settings, the color
## form it has, and its own small differences from the rest of its kind.
##
## Every difference comes from the fish's `look_seed`, so a fish looks the
## same after undo, redo, saving and loading.

const SWIM_SHADER := preload("res://shaders/fish_swim.gdshader")


static func make_material(species: FishSpecies, morph: int, look_seed: int, vary := true) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = SWIM_SHADER
	for key: String in species.get_pattern(morph).get_uniforms():
		mat.set_shader_parameter(key, species.get_pattern(morph).get(key))
	mat.set_shader_parameter("body_length", species.length)
	mat.set_shader_parameter("wave_count", species.wave_count)
	mat.set_shader_parameter("body_fraction", 1.0 - species.tail_size)
	mat.set_shader_parameter("body_height", species.body_height)
	var rng := _rng_for(look_seed)
	mat.set_shader_parameter("seed", float(look_seed % 1000) if vary else 0.0)
	var cv := species.color_variation if vary else 0.0
	mat.set_shader_parameter("hue_shift", rng.randf_range(-0.025, 0.025) * cv)
	mat.set_shader_parameter("value_scale", 1.0 + rng.randf_range(-0.12, 0.12) * cv)
	return mat


## Overall size, then width, height and length on top of that.
static func body_scale(species: FishSpecies, look_seed: int) -> Vector3:
	var rng := _rng_for(look_seed)
	rng.randf()
	rng.randf()   # skip the color values, so changing those leaves sizes alone
	var size := 1.0 + rng.randf_range(-species.size_variation, species.size_variation)
	var sv := species.shape_variation
	return Vector3(
		size * (1.0 + rng.randf_range(-sv, sv)),
		size * (1.0 + rng.randf_range(-sv, sv)),
		size * (1.0 + rng.randf_range(-sv, sv) * 0.5))


static func _rng_for(look_seed: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(look_seed) ^ 0x5f3759df
	return rng
