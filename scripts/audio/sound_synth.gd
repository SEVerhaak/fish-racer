class_name SoundSynth
## Makes the game's sounds in code, so there are no audio files to ship:
## short bubbles, thuds, swishes and clicks, and a seamless water loop.
## Every sound is mono 16-bit at 22 050 Hz, which is plenty for these.

const RATE := 22050


## A rising "bloop": a sine that sweeps up as it fades, like an air bubble
## leaving the water. `pitch` 1 is a medium bubble; higher is smaller.
static func bubble(rng: RandomNumberGenerator, pitch := 1.0, length := 0.09) -> AudioStreamWAV:
	var n := int(RATE * length)
	var data := PackedFloat32Array()
	data.resize(n)
	var f0 := rng.randf_range(380.0, 520.0) * pitch
	var f1 := f0 * rng.randf_range(2.0, 2.8)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		var f := lerpf(f0, f1, t * t)
		phase += TAU * f / RATE
		var env := smoothstep(0.0, 0.06, t) * pow(1.0 - t, 1.6)
		data[i] = sin(phase) * env * 0.55
	return _wav(data)


## Several bubbles, close together: a fish dropping into the water.
static func splash(rng: RandomNumberGenerator) -> AudioStreamWAV:
	var length := 0.5
	var data := PackedFloat32Array()
	data.resize(int(RATE * length))
	# A soft wash of filtered noise under the bubbles.
	var low := 0.0
	for i in data.size():
		var t := float(i) / data.size()
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.12)
		data[i] = low * pow(1.0 - t, 3.0) * smoothstep(0.0, 0.02, t) * 0.5
	for b in 6:
		var blip := bubble(rng, rng.randf_range(0.9, 1.9), rng.randf_range(0.05, 0.1))
		_mix_into(data, _floats(blip), int(RATE * (0.02 + b * rng.randf_range(0.03, 0.07))), rng.randf_range(0.4, 0.8))
	return _wav(data)


## A muffled knock: a falling low sine with a touch of grit, for stone and wood
## settling onto sand. `pitch` lower is heavier.
static func thud(rng: RandomNumberGenerator, pitch := 1.0) -> AudioStreamWAV:
	var length := 0.32
	var n := int(RATE * length)
	var data := PackedFloat32Array()
	data.resize(n)
	var phase := 0.0
	var grit := 0.0
	for i in n:
		var t := float(i) / n
		var f := lerpf(150.0, 55.0, sqrt(t)) * pitch
		phase += TAU * f / RATE
		grit = lerpf(grit, rng.randf_range(-1.0, 1.0), 0.3)
		var env := smoothstep(0.0, 0.01, t) * exp(-t * 9.0)
		data[i] = (sin(phase) * 0.9 + grit * 0.35 * exp(-t * 30.0)) * env
	return _wav(data)


## A soft swish of noise that swells and fades: leaves pushed into the sand.
static func swish(rng: RandomNumberGenerator, length := 0.35, brightness := 0.25) -> AudioStreamWAV:
	var n := int(RATE * length)
	var data := PackedFloat32Array()
	data.resize(n)
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / n
		a = lerpf(a, rng.randf_range(-1.0, 1.0), brightness)
		b = lerpf(b, a, brightness)
		var env := sin(PI * pow(t, 0.6))
		data[i] = (a - b) * env * 2.2
	return _wav(data)


## A short wooden tick for buttons.
static func click(rng: RandomNumberGenerator, pitch := 1.0) -> AudioStreamWAV:
	var n := int(RATE * 0.04)
	var data := PackedFloat32Array()
	data.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * 1500.0 * pitch / RATE
		data[i] = (sin(phase) + rng.randf_range(-0.3, 0.3)) * exp(-t * 14.0) * 0.35
	return _wav(data)


## A low double buzz: "that doesn't fit".
static func blocked() -> AudioStreamWAV:
	var n := int(RATE * 0.22)
	var data := PackedFloat32Array()
	data.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / n
		phase += TAU * 140.0 / RATE
		var env := (1.0 - smoothstep(0.38, 0.45, t) + smoothstep(0.55, 0.62, t)) * (1.0 - t)
		data[i] = (sin(phase) + 0.4 * sin(phase * 3.0)) * env * 0.3
	return _wav(data)


## A rising whoosh into the water, used when diving into fish view.
static func whoosh(rng: RandomNumberGenerator, rising := true) -> AudioStreamWAV:
	var n := int(RATE * 0.6)
	var data := PackedFloat32Array()
	data.resize(n)
	var a := 0.0
	var b := 0.0
	for i in n:
		var t := float(i) / n
		var k := lerpf(0.04, 0.35, t if rising else 1.0 - t)
		a = lerpf(a, rng.randf_range(-1.0, 1.0), k)
		b = lerpf(b, a, k)
		data[i] = b * sin(PI * t) * 1.4
	return _wav(data)


## A seamless loop of deep, slowly breathing water noise for the room.
## `muffled` makes the darker one used underwater.
static func water_loop(rng: RandomNumberGenerator, seconds := 6.0, muffled := false) -> AudioStreamWAV:
	var n := int(RATE * seconds)
	var fade := int(RATE * 0.5)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var low := 0.0
	var lower := 0.0
	var k := 0.02 if muffled else 0.06
	for i in raw.size():
		low = lerpf(low, rng.randf_range(-1.0, 1.0), k)
		lower = lerpf(lower, low, k)
		var t := float(i) / RATE
		# A slow swell, so the loop doesn't sound like a flat hiss.
		var swell := 0.75 + 0.25 * sin(TAU * t / seconds * 2.0)
		raw[i] = lower * swell * (9.0 if muffled else 5.0)
	# Crossfade the tail into the head so the loop has no click.
	var data := raw.slice(0, n)
	for i in fade:
		var w := float(i) / fade
		data[i] = raw[i] * w + raw[n + i] * (1.0 - w)
	var wav := _wav(data)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


static func _mix_into(into: PackedFloat32Array, add: PackedFloat32Array, at: int, gain: float) -> void:
	for i in add.size():
		if at + i >= into.size():
			return
		into[at + i] += add[i] * gain


static func _floats(wav: AudioStreamWAV) -> PackedFloat32Array:
	var bytes := wav.data
	var out := PackedFloat32Array()
	out.resize(bytes.size() / 2)
	for i in out.size():
		out[i] = bytes.decode_s16(i * 2) / 32767.0
	return out


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
