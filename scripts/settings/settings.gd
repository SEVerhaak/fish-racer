class_name GameSettings
extends Node
## Player settings that aren't part of an aquarium: graphics quality, sound,
## and whether the controls help was already shown. Autoloaded as `Settings`
## and kept in user://settings.cfg.

signal changed

enum Quality { HIGH, LOW }

const PATH := "user://settings.cfg"

var quality := Quality.HIGH:
	set(value):
		quality = value
		_changed()
## 0..1, applied to the Master bus.
var volume := 0.8:
	set(value):
		volume = clampf(value, 0.0, 1.0)
		_changed()
var muted := false:
	set(value):
		muted = value
		_changed()
var help_seen := false:
	set(value):
		help_seen = value
		_changed()

## The running settings (the `Settings` autoload). Made on the spot if the
## autoload isn't there, so scripts never have to check.
static func current() -> GameSettings:
	var tree := Engine.get_main_loop() as SceneTree
	var node := tree.root.get_node_or_null("Settings") as GameSettings
	if node == null:
		node = GameSettings.new()
		node.name = "Settings"
		tree.root.add_child.call_deferred(node)
		node.persist = false
	return node


## Off under test scripts, so runs neither read nor overwrite the player's file.
var persist := true

var _loading := false


func _ready() -> void:
	var args := OS.get_cmdline_args()
	if "-s" in args or "--script" in args:
		persist = false
	# Phones and tablets start on Low; everything else on High.
	if OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.has_feature("mobile"):
		quality = Quality.LOW
	_load()


func is_low() -> bool:
	return quality == Quality.LOW


func _load() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	_loading = true
	quality = clampi(int(cfg.get_value("graphics", "quality", quality)), 0, Quality.size() - 1) as Quality
	volume = float(cfg.get_value("sound", "volume", volume))
	muted = bool(cfg.get_value("sound", "muted", muted))
	help_seen = bool(cfg.get_value("help", "seen", help_seen))
	_loading = false
	changed.emit()


func _changed() -> void:
	if _loading or not is_inside_tree():
		return
	changed.emit()
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "quality", quality)
	cfg.set_value("sound", "volume", volume)
	cfg.set_value("sound", "muted", muted)
	cfg.set_value("help", "seen", help_seen)
	cfg.save(PATH)
