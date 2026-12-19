class_name SoundManager
extends Node
## Plays the game's sounds: the water hum, bubbles from air stones and the
## treasure chest, and a sound for each build action. All sounds come from
## SoundSynth. Underwater (fish view, or the camera dipped into the tank)
## everything is muffled by a low-pass filter on the Master bus.

@export var build_controller: BuildController
@export var build_ui: BuildUI
@export var fish_view: FishView
@export var decor_manager: DecorManager
@export var water_atmosphere: WaterAtmosphere

const SFX_BUS := &"Sfx"
const AMBIENCE_BUS := &"Ambience"
## Master low-pass cutoff in the room and fully underwater, in Hz.
const OPEN_CUTOFF := 18000.0
const UNDERWATER_CUTOFF := 700.0
## Quietest and loudest the water hum gets, in dB.
const ROOM_HUM_DB := -24.0
const UNDERWATER_HUM_DB := -13.0
## Bubbles per second from each bubbling decoration, at most this many sources.
const BUBBLES_PER_SOURCE := 2.5
const MAX_BUBBLE_SOURCES := 4

var _rng := GameRandom.make()
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
var _bubble_players: Array[AudioStreamPlayer3D] = []
var _room_hum: AudioStreamPlayer
var _underwater_hum: AudioStreamPlayer
var _lowpass: AudioEffectLowPassFilter
var _bubble_sources: Array[DecorPiece] = []
var _bubble_timer := 0.0


func _ready() -> void:
	_setup_buses()
	_make_sounds()
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = SFX_BUS
		add_child(p)
		_players.append(p)
	for i in 4:
		var p3 := AudioStreamPlayer3D.new()
		p3.bus = SFX_BUS
		p3.unit_size = 6.0
		p3.max_db = -6.0
		add_child(p3)
		_bubble_players.append(p3)
	_room_hum = _loop_player(_sounds.room_loop, ROOM_HUM_DB)
	_underwater_hum = _loop_player(_sounds.underwater_loop, -60.0)

	GameSettings.current().changed.connect(_apply_settings)
	_apply_settings()
	if build_controller:
		build_controller.acted.connect(_on_acted)
		build_controller.swim_requested.connect(func(_f: Fish) -> void: play(&"dive", -8.0))
	if fish_view:
		fish_view.exited.connect(func(_f: Fish) -> void: play(&"surface", -10.0))
	if build_ui:
		build_ui.clicked.connect(func() -> void: play(&"click", -16.0, _rng.randf_range(0.95, 1.05)))
	if decor_manager:
		decor_manager.changed.connect(_refresh_bubble_sources)
		_refresh_bubble_sources()


func _process(delta: float) -> void:
	var under := water_atmosphere.underwater if water_atmosphere else 0.0
	_lowpass.cutoff_hz = exp(lerpf(log(OPEN_CUTOFF), log(UNDERWATER_CUTOFF), under))
	_room_hum.volume_db = lerpf(ROOM_HUM_DB, -50.0, under)
	_underwater_hum.volume_db = lerpf(-50.0, UNDERWATER_HUM_DB, under)

	if _bubble_sources.is_empty():
		return
	_bubble_timer -= delta
	if _bubble_timer > 0.0:
		return
	var sources := mini(_bubble_sources.size(), MAX_BUBBLE_SOURCES)
	_bubble_timer = _rng.randf_range(0.4, 1.6) / (BUBBLES_PER_SOURCE * sources)
	var piece := _bubble_sources[_rng.randi() % _bubble_sources.size()]
	if not is_instance_valid(piece):
		return
	var p3 := _bubble_players[_rng.randi() % _bubble_players.size()]
	var pool: Array = _sounds.bubbles
	p3.stream = pool[_rng.randi() % pool.size()]
	p3.global_position = piece.global_position + Vector3(0, piece.item.size.y, 0)
	p3.volume_db = _rng.randf_range(-20.0, -12.0)
	p3.pitch_scale = _rng.randf_range(0.85, 1.3)
	p3.play()


## Plays one of the named sounds (a random take if it has several).
func play(sound: StringName, volume_db := -6.0, pitch := 1.0) -> void:
	var entry: Variant = _sounds.get(sound)
	if entry == null:
		return
	var stream: AudioStream = entry[_rng.randi() % entry.size()] if entry is Array else entry
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func _on_acted(kind: StringName, item: Resource) -> void:
	match kind:
		&"add_decor":
			var decor := item as DecorItem
			if decor.category == DecorItem.Category.PLANT and decor.shape != DecorItem.Shape.MOSS_BALL:
				play(&"swish", -10.0, _rng.randf_range(0.9, 1.15))
			else:
				# Bigger pieces sound heavier.
				var heft := clampf(decor.size.length() / 3.0, 0.5, 1.6)
				play(&"thud", -4.0 + heft * 2.0, _rng.randf_range(1.15, 1.3) / heft)
		&"add_fish":
			play(&"splash", -9.0, _rng.randf_range(0.9, 1.15))
		&"remove_decor", &"remove_fish":
			play(&"pop", -10.0, _rng.randf_range(0.7, 0.85))
		&"move_decor":
			play(&"thud", -9.0, 1.4)
		&"undo", &"redo":
			play(&"click", -12.0, 0.8 if kind == &"undo" else 1.2)
		&"blocked":
			play(&"blocked", -12.0)
		&"select":
			play(&"click", -18.0, 1.4)


func _apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(GameSettings.current().volume, 0.0001)))
	AudioServer.set_bus_mute(0, GameSettings.current().muted or GameSettings.current().volume <= 0.0)


func _refresh_bubble_sources() -> void:
	_bubble_sources.clear()
	for piece in decor_manager.get_all():
		if piece.item.bubbles:
			_bubble_sources.append(piece)


func _setup_buses() -> void:
	for bus in [SFX_BUS, AMBIENCE_BUS]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus)
			AudioServer.set_bus_send(index, &"Master")
	_lowpass = AudioEffectLowPassFilter.new()
	_lowpass.cutoff_hz = OPEN_CUTOFF
	AudioServer.add_bus_effect(0, _lowpass)


func _make_sounds() -> void:
	var bubbles := []
	for i in 8:
		bubbles.append(SoundSynth.bubble(_rng, _rng.randf_range(0.8, 1.6)))
	_sounds.bubbles = bubbles
	_sounds[&"pop"] = [SoundSynth.bubble(_rng, 0.7, 0.12), SoundSynth.bubble(_rng, 0.8, 0.12)]
	_sounds[&"splash"] = [SoundSynth.splash(_rng), SoundSynth.splash(_rng), SoundSynth.splash(_rng)]
	_sounds[&"thud"] = [SoundSynth.thud(_rng), SoundSynth.thud(_rng, 0.9), SoundSynth.thud(_rng, 1.1)]
	_sounds[&"swish"] = [SoundSynth.swish(_rng), SoundSynth.swish(_rng, 0.3, 0.3), SoundSynth.swish(_rng, 0.4, 0.2)]
	_sounds[&"click"] = [SoundSynth.click(_rng)]
	_sounds[&"blocked"] = [SoundSynth.blocked()]
	_sounds[&"dive"] = [SoundSynth.whoosh(_rng, false)]
	_sounds[&"surface"] = [SoundSynth.whoosh(_rng, true)]
	_sounds.room_loop = SoundSynth.water_loop(_rng, 5.0)
	_sounds.underwater_loop = SoundSynth.water_loop(_rng, 5.0, true)


func _loop_player(stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = AMBIENCE_BUS
	p.volume_db = volume_db
	p.autoplay = true
	add_child(p)
	return p
