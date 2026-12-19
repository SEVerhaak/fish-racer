class_name BuildUI
extends Control
## The build-mode interface, built in code: a catalog of fish and decor along
## the bottom, a top bar with New / Save / Open, the tank size, counts and
## undo / redo, and a hint line saying what the mouse and keys do right now.
##
## Save, Open and New open a small dialog. While one is open the build tools
## and camera keys are off (see modal_changed), so typing a name is safe.

signal modal_changed(open: bool)
## Any button was pressed, for the click sound.
signal clicked

## Catalog tabs: [title, true for fish or false for decor, group or category].
const TABS := [
	["Schooling Fish", true, FishSpecies.Group.SCHOOLING],
	["Livebearers", true, FishSpecies.Group.LIVEBEARER],
	["Bottom Dwellers", true, FishSpecies.Group.BOTTOM],
	["Centerpiece Fish", true, FishSpecies.Group.CENTERPIECE],
	["Rocks & Wood", false, DecorItem.Category.ROCK],
	["Plants", false, DecorItem.Category.PLANT],
	["Ornaments", false, DecorItem.Category.ORNAMENT],
]
## Water flow choices: name and Tank.current_strength.
const FLOW_LEVELS := [["Still", 0.0], ["Gentle", 0.35], ["Strong", 0.8]]
## Widest the item row gets before it scrolls sideways.
const MAX_ROW_WIDTH := 1180.0
const ITEM_WIDTH := 100.0
const PANEL_COLOR := Color(0.07, 0.09, 0.11, 0.86)
const HINT_COLOR := Color(1, 1, 1, 0.95)
const HINT_BLOCKED_COLOR := Color(1.0, 0.55, 0.5)
const FISH_ICON_VIEW := Vector3(1.0, 0.3, 0.25)
const DECOR_ICON_VIEW := Vector3(0.6, 0.5, 1.0)

@export var controller: BuildController
@export var tank: Tank
@export var fish_manager: FishManager
@export var decor_manager: DecorManager
@export var catalog: Catalog
@export var icon_renderer: IconRenderer
@export var save_manager: SaveManager

var _icons := {}          # item -> Texture2D
var _item_buttons := {}   # item -> Button, for the tab on screen
var _tab_buttons: Array[Button] = []
var _item_row: HBoxContainer
var _item_scroll: ScrollContainer
var _morph_row: HBoxContainer
var _morph_buttons: Array[Button] = []
var _morph_item: Resource
var _flow_picker: OptionButton
var _hint: Label
var _size_picker: OptionButton
var _fish_count: Label
var _decor_count: Label
var _undo_button: Button
var _redo_button: Button
var _swim_button: Button
var _name_label: Label
var _toast: Label
var _toast_tween: Tween
var _modal: Control


func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_build_top_bar()
	_build_camera_help()
	_build_catalog()

	controller.state_changed.connect(_refresh_state)
	controller.history_changed.connect(_refresh_history)
	fish_manager.population_changed.connect(_refresh_counts)
	decor_manager.changed.connect(_refresh_counts)
	tank.rebuilt.connect(_refresh_counts)
	tank.current_changed.connect(_refresh_counts)
	save_manager.loaded.connect(func(save_name: String) -> void:
		_refresh_name()
		if not save_name.is_empty():
			_show_toast("Opened “%s”" % save_name))
	_build_toast()
	_refresh_name()

	# The controls, once, on the very first launch.
	if GameSettings.current().persist and not GameSettings.current().help_seen:
		open_help.call_deferred()

	_render_icons()
	_show_tab(0)
	_refresh_history()
	_refresh_counts()


# --- Layout --------------------------------------------------------------------

func _build_top_bar() -> void:
	var panel := _panel()
	panel.position = Vector2(12, 12)
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	_name_label = _label("")
	row.add_child(_name_label)
	var new_button := _button("New", "Start with an empty tank")
	new_button.pressed.connect(_open_new_dialog)
	row.add_child(new_button)
	var save_button := _button("Save", "Save this aquarium")
	save_button.pressed.connect(_open_save_dialog)
	row.add_child(save_button)
	var open_button := _button("Open", "Open a saved aquarium")
	open_button.pressed.connect(_open_load_dialog)
	row.add_child(open_button)
	row.add_child(VSeparator.new())

	row.add_child(_label("Tank"))
	_size_picker = OptionButton.new()
	_size_picker.focus_mode = FOCUS_NONE
	for preset: Tank.Preset in [Tank.Preset.SMALL, Tank.Preset.MEDIUM, Tank.Preset.LARGE]:
		var s: Vector3 = Tank.PRESET_SIZES[preset] * 10.0
		_size_picker.add_item("%s  %d × %d × %d cm" % [Tank.PRESET_NAMES[preset], s.x, s.y, s.z], preset)
	_size_picker.item_selected.connect(func(index: int) -> void:
		tank.preset = _size_picker.get_item_id(index) as Tank.Preset)
	row.add_child(_size_picker)

	row.add_child(_label("Flow"))
	_flow_picker = OptionButton.new()
	_flow_picker.focus_mode = FOCUS_NONE
	_flow_picker.tooltip_text = "How hard the water flows: plants lean and wave with it"
	for entry in FLOW_LEVELS:
		_flow_picker.add_item(entry[0])
	_flow_picker.item_selected.connect(func(index: int) -> void:
		tank.current_strength = FLOW_LEVELS[index][1])
	row.add_child(_flow_picker)

	row.add_child(VSeparator.new())
	_fish_count = _label("")
	row.add_child(_fish_count)
	_decor_count = _label("")
	row.add_child(_decor_count)
	row.add_child(VSeparator.new())

	_undo_button = _button("Undo", "Ctrl / Cmd + Z")
	_undo_button.pressed.connect(controller.undo)
	row.add_child(_undo_button)
	_redo_button = _button("Redo", "Ctrl / Cmd + Shift + Z")
	_redo_button.pressed.connect(controller.redo)
	row.add_child(_redo_button)
	row.add_child(VSeparator.new())

	var settings_button := _button("Settings", "Graphics quality and sound")
	settings_button.pressed.connect(_open_settings_dialog)
	row.add_child(settings_button)
	var help_button := _button("Help", "Controls (H)")
	help_button.pressed.connect(open_help)
	row.add_child(help_button)


func _build_camera_help() -> void:
	var help := _label("Orbit: right-drag or Alt + drag  ·  Pan: middle-drag or Shift + right-drag\nZoom: scroll or Q / E  ·  Orbit with keys: WASD  ·  Reset view: F", 13)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	help.modulate = Color(1, 1, 1, 0.75)
	help.set_anchors_preset(PRESET_TOP_RIGHT)
	help.grow_horizontal = GROW_DIRECTION_BEGIN
	help.offset_right = -14
	help.offset_top = 72   # below the top bar, which can get wide
	add_child(help)


func _build_catalog() -> void:
	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	column.set_anchors_preset(PRESET_CENTER_BOTTOM)
	column.grow_horizontal = GROW_DIRECTION_BOTH
	column.grow_vertical = GROW_DIRECTION_BEGIN
	column.offset_bottom = -12
	column.offset_top = -12
	add_child(column)

	_swim_button = _button("Swim as this fish  (Enter)")
	_swim_button.size_flags_horizontal = SIZE_SHRINK_CENTER
	_swim_button.add_theme_font_size_override("font_size", 16)
	_swim_button.pressed.connect(controller.request_swim)
	column.add_child(_swim_button)

	_hint = _label("", 15)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_hint)

	# Color forms of the fish being placed, for species that have several.
	var morph_panel := _panel()
	morph_panel.size_flags_horizontal = SIZE_SHRINK_CENTER
	column.add_child(morph_panel)
	_morph_row = HBoxContainer.new()
	_morph_row.add_theme_constant_override("separation", 4)
	morph_panel.add_child(_morph_row)
	morph_panel.visible = false

	var panel := _panel()
	panel.size_flags_horizontal = SIZE_SHRINK_CENTER
	column.add_child(panel)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	panel.add_child(inner)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	inner.add_child(tabs)
	var group := ButtonGroup.new()
	for i in TABS.size():
		var tab := _button(TABS[i][0])
		tab.toggle_mode = true
		tab.button_group = group
		tab.pressed.connect(_show_tab.bind(i))
		tabs.add_child(tab)
		_tab_buttons.append(tab)

	# Scrolls sideways (mouse wheel or drag) when a tab has more than fits.
	_item_scroll = ScrollContainer.new()
	_item_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_item_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	inner.add_child(_item_scroll)
	_item_row = HBoxContainer.new()
	_item_row.add_theme_constant_override("separation", 8)
	_item_scroll.add_child(_item_row)


func _show_tab(index: int) -> void:
	for i in _tab_buttons.size():
		_tab_buttons[i].set_pressed_no_signal(i == index)
	for child in _item_row.get_children():
		child.queue_free()
	_item_buttons.clear()
	var items := _items_for_tab(index)
	for item in items:
		var button := _item_button(item)
		_item_row.add_child(button)
		_item_buttons[item] = button
	var width := items.size() * (ITEM_WIDTH + 8.0) - 8.0
	var scrolls := width > MAX_ROW_WIDTH
	_item_scroll.custom_minimum_size = Vector2(minf(width, MAX_ROW_WIDTH), 112.0 + (14.0 if scrolls else 0.0))
	_item_scroll.scroll_horizontal = 0
	_refresh_state()


func _items_for_tab(index: int) -> Array:
	var tab: Array = TABS[index]
	if tab[1]:
		return catalog.fish.filter(func(s: FishSpecies) -> bool: return s.group == tab[2])
	return catalog.get_decor(tab[2])


func _item_button(item: Resource) -> Button:
	var button := Button.new()
	button.toggle_mode = true
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = Vector2(ITEM_WIDTH, 112)
	button.text = item.display_name
	button.icon = _icons.get(item)
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_font_size_override("font_size", 13)
	button.tooltip_text = "Click to place, click again to stop"
	button.pressed.connect(controller.toggle_placing.bind(item))
	return button


func _render_icons() -> void:
	for species in catalog.fish:
		var mat := FishLook.make_material(species, 0, 0, false)
		mat.set_shader_parameter("swim_amplitude", 0.0)
		icon_renderer.request(FishMeshBuilder.get_mesh(species), mat, FISH_ICON_VIEW, _set_icon.bind(species))
	for item in catalog.decor:
		icon_renderer.request(DecorMeshBuilder.get_mesh(item, 0), DecorMeshBuilder.get_material(item), DECOR_ICON_VIEW, _set_icon.bind(item))


func _set_icon(texture: Texture2D, item: Resource) -> void:
	_icons[item] = texture
	if _item_buttons.has(item):
		_item_buttons[item].icon = texture


# --- Refreshing ------------------------------------------------------------------

func _refresh_state() -> void:
	_hint.text = controller.get_hint()
	var blocked := controller.ghost_visible and not controller.ghost_valid
	_hint.add_theme_color_override("font_color", HINT_BLOCKED_COLOR if blocked else HINT_COLOR)
	var placing := controller.mode == BuildController.Mode.PLACING
	_swim_button.visible = controller.mode == BuildController.Mode.IDLE and controller.selected is Fish and is_instance_valid(controller.selected)
	for item: Resource in _item_buttons:
		_item_buttons[item].set_pressed_no_signal(placing and controller.active_item == item)
	_refresh_morphs()


## Shows a row of color forms while placing a fish or decoration that has several.
func _refresh_morphs() -> void:
	var item: Resource = controller.active_item if controller.mode == BuildController.Mode.PLACING else null
	var patterns: Array = item.patterns if item is FishSpecies or item is DecorItem else []
	if patterns.size() < 2:
		_morph_row.get_parent().visible = false
		_morph_item = null
		return
	if item != _morph_item:
		_morph_item = item
		for child in _morph_row.get_children():
			child.queue_free()
		_morph_buttons.clear()
		_morph_row.add_child(_label("Color:", 14))
		var names := ["Mixed"]
		for p in patterns:
			names.append(p.morph_name)
		for i in names.size():
			var button := _button(names[i], "Each one picks its own color form" if i == 0 else "")
			button.toggle_mode = true
			button.add_theme_font_size_override("font_size", 14)
			button.pressed.connect(func() -> void:
				controller.active_morph = i - 1
				_refresh_morphs())
			_morph_row.add_child(button)
			_morph_buttons.append(button)
	_morph_row.get_parent().visible = true
	for i in _morph_buttons.size():
		_morph_buttons[i].set_pressed_no_signal(controller.active_morph == i - 1)


func _refresh_history() -> void:
	_undo_button.disabled = not controller.can_undo()
	_redo_button.disabled = not controller.can_redo()


func _refresh_counts() -> void:
	_fish_count.text = "Fish: %d" % fish_manager.get_count()
	_decor_count.text = "Decor: %d" % decor_manager.get_count()
	_size_picker.select(_size_picker.get_item_index(tank.preset))
	var nearest := 0
	for i in FLOW_LEVELS.size():
		if absf(FLOW_LEVELS[i][1] - tank.current_strength) < absf(FLOW_LEVELS[nearest][1] - tank.current_strength):
			nearest = i
	_flow_picker.select(nearest)


func _refresh_name() -> void:
	_name_label.text = save_manager.current_name
	_name_label.visible = not save_manager.current_name.is_empty()


# --- Save, open and new ------------------------------------------------------------

func _open_save_dialog() -> void:
	var box := _dialog("Save aquarium")
	var field := LineEdit.new()
	field.text = save_manager.current_name if save_manager.current_name else "My aquarium"
	field.placeholder_text = "Name"
	field.max_length = 40
	field.custom_minimum_size = Vector2(320, 0)
	field.select_all_on_focus = true
	box.add_child(field)
	var note := _label("", 13)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(320, 0)
	box.add_child(note)
	var buttons := _dialog_buttons(box)
	var save_button := _button("Save")
	buttons.add_child(save_button)
	var update_note := func(text: String) -> void:
		var lines: PackedStringArray = []
		if save_manager.save_exists(text):
			lines.append("Replaces the saved aquarium with this name.")
		if not save_manager.is_storage_persistent():
			lines.append("This browser may not keep saves after you close it (private window?).")
		note.text = "\n".join(lines)
		note.visible = not lines.is_empty()
		save_button.disabled = text.strip_edges().is_empty()
		save_button.text = "Replace" if save_manager.save_exists(text) else "Save"
	var do_save := func(_text := "") -> void:
		if field.text.strip_edges().is_empty():
			return
		if save_manager.save(field.text):
			_close_dialog()
			_refresh_name()
			_show_toast("Saved “%s”" % save_manager.current_name)
		else:
			note.text = "Couldn't save. The browser's storage may be full or turned off."
			note.visible = true
	field.text_changed.connect(update_note)
	field.text_submitted.connect(do_save)
	save_button.pressed.connect(do_save)
	update_note.call(field.text)
	field.grab_focus.call_deferred()


func _open_load_dialog() -> void:
	var box := _dialog("Open aquarium")
	var saves := save_manager.list_saves()
	var samples := save_manager.list_samples()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(520, clampi(saves.size() * 58 + samples.size() * 78 + 90, 160, 470))
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	list.add_child(_section_label("Your aquariums"))
	if saves.is_empty():
		var empty := _label("No saved aquariums yet. Use Save to keep this one.", 13)
		empty.modulate = Color(1, 1, 1, 0.7)
		list.add_child(empty)
	for entry in saves:
		list.add_child(_save_row(entry))
	if not samples.is_empty():
		list.add_child(_section_label("Sample tanks"))
		for entry in samples:
			list.add_child(_sample_row(entry))
	_dialog_buttons(box)


func _section_label(text: String) -> Label:
	var label := _label(text, 13)
	label.modulate = Color(0.75, 0.9, 1.0, 0.9)
	label.uppercase = true
	return label


## A ready-made tank. Opening it replaces this one; save it to keep changes.
func _sample_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 0)
	text.add_child(_label(entry.name, 16))
	var about := _label(entry.description, 12)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size.x = 380
	about.modulate = Color(1, 1, 1, 0.75)
	text.add_child(about)
	var details := _label("%d fish  ·  %d decorations" % [entry.fish, entry.decor], 12)
	details.modulate = Color(1, 1, 1, 0.55)
	text.add_child(details)
	row.add_child(text)
	var open := _button("Open", "Replaces the tank you have now. Save first to keep it.")
	open.size_flags_vertical = SIZE_SHRINK_CENTER
	open.pressed.connect(func() -> void:
		_close_dialog()
		save_manager.load_sample(entry.id))
	row.add_child(open)
	return row


func _save_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 0)
	text.add_child(_label(entry.name, 16))
	var details := _label("%d fish  ·  %d decorations  ·  %s" % [entry.fish, entry.decor, _format_time(entry.saved_at)], 12)
	details.modulate = Color(1, 1, 1, 0.7)
	text.add_child(details)
	row.add_child(text)
	var open := _button("Open")
	open.pressed.connect(func() -> void:
		_close_dialog()
		save_manager.load_file(entry.file))
	row.add_child(open)
	var delete := _button("Delete")
	delete.pressed.connect(func() -> void:
		# Two clicks, so a save isn't lost to one slip.
		if delete.text == "Delete":
			delete.text = "Really delete?"
			delete.add_theme_color_override("font_color", HINT_BLOCKED_COLOR)
		else:
			save_manager.delete(entry.file)
			_close_dialog()
			_open_load_dialog())
	row.add_child(delete)
	return row


func _open_new_dialog() -> void:
	var box := _dialog("Start with an empty tank?")
	var text := _label("All fish and decorations are taken out. The tank size stays the same.\nSave first if you want to keep this aquarium.", 14)
	box.add_child(text)
	var buttons := _dialog_buttons(box)
	var confirm := _button("Empty the tank")
	confirm.pressed.connect(func() -> void:
		_close_dialog()
		save_manager.new_tank()
		_refresh_name())
	buttons.add_child(confirm)


## A dimmed backdrop with a centred panel. Returns the panel's content box.
func _dialog(title: String) -> VBoxContainer:
	_close_dialog()
	_modal = ColorRect.new()
	(_modal as ColorRect).color = Color(0, 0, 0, 0.45)
	_modal.set_anchors_preset(PRESET_FULL_RECT)
	_modal.mouse_filter = MOUSE_FILTER_STOP
	add_child(_modal)
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	_modal.add_child(center)
	var panel := _panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(_label(title, 20))
	modal_changed.emit(true)
	return box


## A right-aligned button row with Cancel. Returns it, to add more buttons.
func _dialog_buttons(box: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	var cancel := _button("Cancel")
	cancel.pressed.connect(_close_dialog)
	row.add_child(cancel)
	box.add_child(row)
	return row


func _close_dialog() -> void:
	if _modal:
		_modal.queue_free()
		_modal = null
		modal_changed.emit(false)


func is_dialog_open() -> bool:
	return _modal != null


func _input(event: InputEvent) -> void:
	if _modal and event.is_action_pressed("cancel"):
		_close_dialog()
		get_viewport().set_input_as_handled()
	elif visible and not _modal and event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_H and not event.ctrl_pressed and not event.meta_pressed:
		open_help()
		get_viewport().set_input_as_handled()


## Every control in the game, in one panel.
func open_help() -> void:
	GameSettings.current().help_seen = true
	var box := _dialog("How to play")
	var intro := _label("Build an aquarium: pick fish, rocks and plants from the bar at the bottom and click in the tank to place them.\nThen pick any fish and press Enter to swim as it.", 14)
	intro.modulate = Color(1, 1, 1, 0.85)
	box.add_child(intro)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	box.add_child(columns)
	columns.add_child(_help_table("Camera", [
		["Right-drag  or  Alt + drag", "Orbit"],
		["Middle-drag  or  Shift + right-drag", "Pan"],
		["Scroll  or  Q / E", "Zoom"],
		["W A S D", "Orbit with keys"],
		["F", "Reset the view"],
	]))
	columns.add_child(_help_table("Building", [
		["Click", "Place, or pick something"],
		["R  /  Shift + R", "Turn the piece"],
		["G", "Snap to a grid"],
		["M", "Move the picked decoration"],
		["Delete  or  Backspace", "Remove what's picked"],
		["Ctrl / Cmd + Z,  + Shift", "Undo, redo"],
		["Esc", "Stop placing"],
	]))
	columns.add_child(_help_table("Swimming as a fish", [
		["Enter  or  double-click a fish", "Swim as it"],
		["Mouse", "Look around"],
		["W A S D", "Swim"],
		["Space / E,  C / Q", "Up, down"],
		["Shift", "Swim fast"],
		["V", "First or third person"],
		["Esc", "Pause, or back to building"],
	]))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(buttons)
	var done := _button("Got it")
	done.pressed.connect(_close_dialog)
	buttons.add_child(done)


func _help_table(title: String, rows: Array) -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.add_child(_section_label(title))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 3)
	for r in rows:
		var key := _label(r[0], 13)
		key.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
		grid.add_child(key)
		grid.add_child(_label(r[1], 13))
	column.add_child(grid)
	return column


func _open_settings_dialog() -> void:
	var settings := GameSettings.current()
	var box := _dialog("Settings")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)

	grid.add_child(_label("Graphics"))
	var quality := OptionButton.new()
	quality.focus_mode = FOCUS_NONE
	quality.add_item("High", GameSettings.Quality.HIGH)
	quality.add_item("Low: faster on slow computers and phones", GameSettings.Quality.LOW)
	quality.select(quality.get_item_index(settings.quality))
	quality.item_selected.connect(func(index: int) -> void:
		settings.quality = quality.get_item_id(index) as GameSettings.Quality)
	grid.add_child(quality)

	grid.add_child(_label("Sound"))
	var sound_row := HBoxContainer.new()
	sound_row.add_theme_constant_override("separation", 10)
	var on := CheckButton.new()
	on.focus_mode = FOCUS_NONE
	on.text = "On"
	on.button_pressed = not settings.muted
	on.toggled.connect(func(pressed: bool) -> void: settings.muted = not pressed)
	sound_row.add_child(on)
	var slider := HSlider.new()
	slider.focus_mode = FOCUS_NONE
	slider.custom_minimum_size.x = 180
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = settings.volume
	slider.value_changed.connect(func(v: float) -> void: settings.volume = v)
	sound_row.add_child(slider)
	grid.add_child(sound_row)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(buttons)
	var done := _button("Done")
	done.pressed.connect(_close_dialog)
	buttons.add_child(done)


func _build_toast() -> void:
	_toast = _label("", 17)
	_toast.set_anchors_preset(PRESET_CENTER_TOP)
	_toast.grow_horizontal = GROW_DIRECTION_BOTH
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.offset_top = 76
	_toast.modulate.a = 0.0
	add_child(_toast)


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


func _format_time(unix: int) -> String:
	if unix <= 0:
		return "unknown date"
	var bias: int = Time.get_time_zone_from_system().get("bias", 0)
	var local: int = unix + bias * 60
	var d := Time.get_datetime_dict_from_unix_time(local)
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %d, %02d:%02d" % [d.day, MONTHS[d.month - 1], d.year, d.hour, d.minute]


# --- Widgets ---------------------------------------------------------------------

func _panel() -> PanelContainer:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_corner_radius_all(10)
	style.set_content_margin_all(10)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _label(text: String, font_size := 15) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override("outline_size", 5)
	return label


## Buttons never take keyboard focus, so the camera and build keys keep working.
func _button(text: String, tooltip := "") -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = FOCUS_NONE
	button.pressed.connect(clicked.emit)
	return button
