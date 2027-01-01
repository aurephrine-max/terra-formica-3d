class_name SettingsUI
extends CanvasLayer

signal settings_changed(settings: Dictionary)
signal closed()

var _working: Dictionary = SaveManager.default_settings()
var _rd_slider: HSlider
var _rd_lbl: Label
var _br_slider: HSlider
var _br_lbl: Label
var _speed_btns: Dictionary = {}
var _as_btns: Dictionary = {}
var _border_chk: CheckButton
var _orbit_chk: CheckButton

func _ready() -> void:
	layer = 18
	visible = false
	_build_ui()

func _style(bg: Color, border: Color, bw: int = 1, rad: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(rad)
	return sb

func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.02, 0.02, 0.72)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 0)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.96), Color(0.72, 0.52, 0.24), 2, 12))
	center.add_child(panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 28)
	m.add_theme_constant_override("margin_right", 28)
	m.add_theme_constant_override("margin_top", 22)
	m.add_theme_constant_override("margin_bottom", 22)
	panel.add_child(m)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	m.add_child(vbox)

	var title: Label = Label.new()
	title.text = "GAME SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	vbox.add_child(title)

	vbox.add_child(HSeparator.new())

	# Render Distance
	var rd_row: HBoxContainer = HBoxContainer.new()
	_rd_lbl = Label.new()
	_rd_lbl.custom_minimum_size = Vector2(210, 0)
	_rd_lbl.add_theme_font_size_override("font_size", 14)
	rd_row.add_child(_rd_lbl)
	_rd_slider = HSlider.new()
	_rd_slider.min_value = GameConstants.MIN_RENDER_DISTANCE
	_rd_slider.max_value = GameConstants.MAX_RENDER_DISTANCE
	_rd_slider.step = 1
	_rd_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rd_slider.value_changed.connect(func(v: float) -> void:
		_working["render_distance"] = int(v)
		_refresh_labels()
	)
	rd_row.add_child(_rd_slider)
	vbox.add_child(rd_row)

	# Day Brightness
	var br_row: HBoxContainer = HBoxContainer.new()
	_br_lbl = Label.new()
	_br_lbl.custom_minimum_size = Vector2(210, 0)
	_br_lbl.add_theme_font_size_override("font_size", 14)
	br_row.add_child(_br_lbl)
	_br_slider = HSlider.new()
	_br_slider.min_value = 0.65
	_br_slider.max_value = 1.25
	_br_slider.step = 0.05
	_br_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_br_slider.value_changed.connect(func(v: float) -> void:
		_working["brightness"] = v
		_refresh_labels()
	)
	br_row.add_child(_br_slider)
	vbox.add_child(br_row)

	# Default Speed
	var sp_row: HBoxContainer = HBoxContainer.new()
	sp_row.add_theme_constant_override("separation", 6)
	var sp_lbl: Label = Label.new()
	sp_lbl.text = "Default Game Speed"
	sp_lbl.custom_minimum_size = Vector2(210, 0)
	sp_lbl.add_theme_font_size_override("font_size", 14)
	sp_row.add_child(sp_lbl)
	var sp_names: Array[String] = ["0.5x", "1x", "2x", "3x"]
	for i in range(4):
		var b: Button = _small_btn(sp_names[i], Vector2(58, 30))
		var ci: int = i
		b.pressed.connect(func() -> void:
			_working["default_speed_idx"] = ci
			_refresh_labels()
		)
		sp_row.add_child(b)
		_speed_btns[i] = b
	vbox.add_child(sp_row)

	# Auto-Save Interval
	var as_row: HBoxContainer = HBoxContainer.new()
	as_row.add_theme_constant_override("separation", 6)
	var as_lbl: Label = Label.new()
	as_lbl.text = "Auto-Save Interval"
	as_lbl.custom_minimum_size = Vector2(210, 0)
	as_lbl.add_theme_font_size_override("font_size", 14)
	as_row.add_child(as_lbl)
	for pair in [[0, "Off"], [2, "2m"], [3, "3m"], [5, "5m"]]:
		var mins: int = int(pair[0])
		var ab: Button = _small_btn(str(pair[1]), Vector2(58, 30))
		ab.pressed.connect(func() -> void:
			_working["autosave_minutes"] = mins
			_refresh_labels()
		)
		as_row.add_child(ab)
		_as_btns[mins] = ab
	vbox.add_child(as_row)

	# Toggles
	_border_chk = CheckButton.new()
	_border_chk.text = "Show Chunk Borders (F3)"
	_border_chk.add_theme_font_size_override("font_size", 14)
	_border_chk.toggled.connect(func(v: bool) -> void: _working["show_chunk_borders"] = v)
	vbox.add_child(_border_chk)

	_orbit_chk = CheckButton.new()
	_orbit_chk.text = "Spectator Auto-Orbit Camera"
	_orbit_chk.add_theme_font_size_override("font_size", 14)
	_orbit_chk.toggled.connect(func(v: bool) -> void: _working["spectator_orbit"] = v)
	vbox.add_child(_orbit_chk)

	vbox.add_child(HSeparator.new())

	# Footer
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	var reset_btn: Button = _small_btn("Reset Defaults", Vector2(130, 36))
	reset_btn.pressed.connect(func() -> void:
		_working = SaveManager.default_settings()
		_sync_controls()
	)
	foot.add_child(reset_btn)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var cancel_btn: Button = _small_btn("Cancel", Vector2(96, 36))
	cancel_btn.pressed.connect(func() -> void:
		visible = false
		closed.emit()
	)
	foot.add_child(cancel_btn)

	var save_btn: Button = _small_btn("Save & Close", Vector2(130, 36))
	save_btn.add_theme_stylebox_override("normal", _style(Color(0.16, 0.48, 0.22), Color(0.42, 0.96, 0.48), 2, 6))
	save_btn.pressed.connect(func() -> void:
		settings_changed.emit(_working.duplicate())
		visible = false
		closed.emit()
	)
	foot.add_child(save_btn)
	vbox.add_child(foot)

func _small_btn(txt: String, sz: Vector2) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.custom_minimum_size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
	b.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.50, 0.38, 0.22), 1, 6))
	b.add_theme_stylebox_override("hover", _style(Color(0.30, 0.23, 0.16), Color(0.88, 0.66, 0.32), 1, 6))
	return b

func open_with(current_settings: Dictionary) -> void:
	_working = current_settings.duplicate()
	_sync_controls()
	visible = true

func _sync_controls() -> void:
	if _rd_slider != null:
		_rd_slider.value = float(_working.get("render_distance", 3))
	if _br_slider != null:
		_br_slider.value = float(_working.get("brightness", 1.0))
	if _border_chk != null:
		_border_chk.button_pressed = bool(_working.get("show_chunk_borders", false))
	if _orbit_chk != null:
		_orbit_chk.button_pressed = bool(_working.get("spectator_orbit", true))
	_refresh_labels()

func _refresh_labels() -> void:
	if _rd_lbl != null:
		_rd_lbl.text = "Render Distance: %d" % int(_working.get("render_distance", 3))
	if _br_lbl != null:
		_br_lbl.text = "Day Brightness: %d%%" % int(round(float(_working.get("brightness", 1.0)) * 100.0))
	var sp_idx: int = int(_working.get("default_speed_idx", 1))
	for k in _speed_btns.keys():
		var b: Button = _speed_btns[k] as Button
		b.add_theme_stylebox_override("normal", _style(Color(0.72, 0.46, 0.16) if int(k) == sp_idx else Color(0.20, 0.16, 0.12), Color(1.0, 0.84, 0.42) if int(k) == sp_idx else Color(0.48, 0.36, 0.22), 2 if int(k) == sp_idx else 1, 6))
	var as_m: int = int(_working.get("autosave_minutes", 3))
	for k2 in _as_btns.keys():
		var b2: Button = _as_btns[k2] as Button
		b2.add_theme_stylebox_override("normal", _style(Color(0.72, 0.46, 0.16) if int(k2) == as_m else Color(0.20, 0.16, 0.12), Color(1.0, 0.84, 0.42) if int(k2) == as_m else Color(0.48, 0.36, 0.22), 2 if int(k2) == as_m else 1, 6))
