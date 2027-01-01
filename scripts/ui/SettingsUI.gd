class_name SettingsUI
extends CanvasLayer

signal settings_changed(settings: Dictionary)
signal closed()

var _working: Dictionary = SaveManager.default_settings()
var _gpu_lbl: Label
var _preset_btns: Dictionary = {}
var _msaa_btns: Dictionary = {}
var _rscale_slider: HSlider
var _rscale_lbl: Label
var _vram_btns: Dictionary = {}
var _shadows_chk: CheckButton
var _ssao_chk: CheckButton
var _glow_chk: CheckButton
var _vram_hud_chk: CheckButton
var _vsync_btns: Dictionary = {}
var _fps_btns: Dictionary = {}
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
	panel.custom_minimum_size = Vector2(580, 620)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.96), Color(0.72, 0.52, 0.24), 2, 12))
	center.add_child(panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 18)
	m.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(m)

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 10)
	m.add_child(outer_vb)

	var title: Label = Label.new()
	title.text = "GAME & GPU SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	outer_vb.add_child(title)

	_gpu_lbl = Label.new()
	_gpu_lbl.text = "GPU: Detecting..."
	_gpu_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gpu_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gpu_lbl.add_theme_font_size_override("font_size", 12)
	_gpu_lbl.add_theme_color_override("font_color", Color(0.62, 0.88, 0.72))
	outer_vb.add_child(_gpu_lbl)

	outer_vb.add_child(HSeparator.new())

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_vb.add_child(scroll)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(vbox)

	# Graphics Quality Preset
	var p_row: HBoxContainer = HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 6)
	var p_lbl: Label = Label.new()
	p_lbl.text = "Graphics Preset"
	p_lbl.custom_minimum_size = Vector2(185, 0)
	p_lbl.add_theme_font_size_override("font_size", 14)
	p_row.add_child(p_lbl)
	for pi in range(GPUVRAMManager.PRESET_NAMES.size()):
		var pb: Button = _small_btn(GPUVRAMManager.PRESET_NAMES[pi], Vector2(72, 30))
		var cpi: int = pi
		pb.pressed.connect(func() -> void:
			var pdict: Dictionary = GPUVRAMManager.get_preset_settings(cpi)
			for pk in pdict.keys():
				_working[pk] = pdict[pk]
			_sync_controls()
		)
		p_row.add_child(pb)
		_preset_btns[pi] = pb
	vbox.add_child(p_row)

	# MSAA 3D
	var ms_row: HBoxContainer = HBoxContainer.new()
	ms_row.add_theme_constant_override("separation", 6)
	var ms_lbl: Label = Label.new()
	ms_lbl.text = "MSAA Anti-Aliasing"
	ms_lbl.custom_minimum_size = Vector2(185, 0)
	ms_lbl.add_theme_font_size_override("font_size", 14)
	ms_row.add_child(ms_lbl)
	for pair in [[Viewport.MSAA_DISABLED, "Off"], [Viewport.MSAA_2X, "2x"], [Viewport.MSAA_4X, "4x"]]:
		var mv: int = int(pair[0])
		var mb: Button = _small_btn(str(pair[1]), Vector2(68, 30))
		mb.pressed.connect(func() -> void:
			_working["msaa_3d"] = mv
			_refresh_labels()
		)
		ms_row.add_child(mb)
		_msaa_btns[mv] = mb
	vbox.add_child(ms_row)

	# Render Scale
	var rs_row: HBoxContainer = HBoxContainer.new()
	_rscale_lbl = Label.new()
	_rscale_lbl.custom_minimum_size = Vector2(185, 0)
	_rscale_lbl.add_theme_font_size_override("font_size", 14)
	rs_row.add_child(_rscale_lbl)
	_rscale_slider = HSlider.new()
	_rscale_slider.min_value = 0.50
	_rscale_slider.max_value = 1.00
	_rscale_slider.step = 0.05
	_rscale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rscale_slider.value_changed.connect(func(v: float) -> void:
		_working["render_scale"] = v
		_refresh_labels()
	)
	rs_row.add_child(_rscale_slider)
	vbox.add_child(rs_row)

	# VRAM Budget
	var vb_row: HBoxContainer = HBoxContainer.new()
	vb_row.add_theme_constant_override("separation", 6)
	var vb_lbl: Label = Label.new()
	vb_lbl.text = "VRAM Budget"
	vb_lbl.custom_minimum_size = Vector2(185, 0)
	vb_lbl.add_theme_font_size_override("font_size", 14)
	vb_row.add_child(vb_lbl)
	for bmb in [256, 512, 768, 1024, 1536]:
		var bv: int = int(bmb)
		var vbtn: Button = _small_btn("%dM" % bv, Vector2(56, 30))
		vbtn.pressed.connect(func() -> void:
			_working["vram_budget_mb"] = bv
			_refresh_labels()
		)
		vb_row.add_child(vbtn)
		_vram_btns[bv] = vbtn
	vbox.add_child(vb_row)

	# GPU feature toggles
	var gpu_togs: HBoxContainer = HBoxContainer.new()
	gpu_togs.add_theme_constant_override("separation", 10)
	_shadows_chk = CheckButton.new()
	_shadows_chk.text = "Shadows"
	_shadows_chk.toggled.connect(func(v: bool) -> void: _working["shadows_enabled"] = v)
	gpu_togs.add_child(_shadows_chk)
	_ssao_chk = CheckButton.new()
	_ssao_chk.text = "SSAO"
	_ssao_chk.toggled.connect(func(v: bool) -> void: _working["ssao_enabled"] = v)
	gpu_togs.add_child(_ssao_chk)
	_glow_chk = CheckButton.new()
	_glow_chk.text = "Glow"
	_glow_chk.toggled.connect(func(v: bool) -> void: _working["glow_enabled"] = v)
	gpu_togs.add_child(_glow_chk)
	_vram_hud_chk = CheckButton.new()
	_vram_hud_chk.text = "VRAM HUD"
	_vram_hud_chk.toggled.connect(func(v: bool) -> void: _working["show_vram_hud"] = v)
	gpu_togs.add_child(_vram_hud_chk)
	vbox.add_child(gpu_togs)

	# V-Sync Mode
	var vs_row: HBoxContainer = HBoxContainer.new()
	vs_row.add_theme_constant_override("separation", 6)
	var vs_lbl: Label = Label.new()
	vs_lbl.text = "V-Sync"
	vs_lbl.custom_minimum_size = Vector2(185, 0)
	vs_lbl.add_theme_font_size_override("font_size", 14)
	vs_row.add_child(vs_lbl)
	for pair_vs in [[0, "Off"], [1, "On"], [2, "Mailbox"]]:
		var vm_val: int = int(pair_vs[0])
		var vsb: Button = _small_btn(str(pair_vs[1]), Vector2(74, 30))
		vsb.pressed.connect(func() -> void:
			_working["vsync_mode"] = vm_val
			_refresh_labels()
		)
		vs_row.add_child(vsb)
		_vsync_btns[vm_val] = vsb
	vbox.add_child(vs_row)

	# Max FPS Cap
	var mf_row: HBoxContainer = HBoxContainer.new()
	mf_row.add_theme_constant_override("separation", 6)
	var mf_lbl: Label = Label.new()
	mf_lbl.text = "Max FPS"
	mf_lbl.custom_minimum_size = Vector2(185, 0)
	mf_lbl.add_theme_font_size_override("font_size", 14)
	mf_row.add_child(mf_lbl)
	for pair_mf in [[0, "Unlim"], [60, "60"], [144, "144"], [150, "150"], [240, "240"]]:
		var mf_val: int = int(pair_mf[0])
		var mfb: Button = _small_btn(str(pair_mf[1]), Vector2(56, 30))
		mfb.pressed.connect(func() -> void:
			_working["max_fps"] = mf_val
			_refresh_labels()
		)
		mf_row.add_child(mfb)
		_fps_btns[mf_val] = mfb
	vbox.add_child(mf_row)

	vbox.add_child(HSeparator.new())

	# Render Distance
	var rd_row: HBoxContainer = HBoxContainer.new()
	_rd_lbl = Label.new()
	_rd_lbl.custom_minimum_size = Vector2(185, 0)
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
	_br_lbl.custom_minimum_size = Vector2(185, 0)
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
	sp_lbl.custom_minimum_size = Vector2(185, 0)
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
	as_lbl.custom_minimum_size = Vector2(185, 0)
	as_lbl.add_theme_font_size_override("font_size", 14)
	as_row.add_child(as_lbl)
	for pair2 in [[0, "Off"], [2, "2m"], [3, "3m"], [5, "5m"]]:
		var mins: int = int(pair2[0])
		var ab: Button = _small_btn(str(pair2[1]), Vector2(58, 30))
		ab.pressed.connect(func() -> void:
			_working["autosave_minutes"] = mins
			_refresh_labels()
		)
		as_row.add_child(ab)
		_as_btns[mins] = ab
	vbox.add_child(as_row)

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

	outer_vb.add_child(HSeparator.new())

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
	outer_vb.add_child(foot)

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

func set_gpu_info_text(txt: String) -> void:
	if _gpu_lbl != null:
		_gpu_lbl.text = txt

func open_with(current_settings: Dictionary, gpu_text: String = "") -> void:
	_working = current_settings.duplicate()
	if gpu_text != "":
		set_gpu_info_text(gpu_text)
	_sync_controls()
	visible = true

func _sync_controls() -> void:
	if _rscale_slider != null:
		_rscale_slider.value = float(_working.get("render_scale", 1.0))
	if _rd_slider != null:
		_rd_slider.value = float(_working.get("render_distance", 3))
	if _br_slider != null:
		_br_slider.value = float(_working.get("brightness", 1.0))
	if _shadows_chk != null:
		_shadows_chk.button_pressed = bool(_working.get("shadows_enabled", true))
	if _ssao_chk != null:
		_ssao_chk.button_pressed = bool(_working.get("ssao_enabled", true))
	if _glow_chk != null:
		_glow_chk.button_pressed = bool(_working.get("glow_enabled", true))
	if _vram_hud_chk != null:
		_vram_hud_chk.button_pressed = bool(_working.get("show_vram_hud", true))
	if _border_chk != null:
		_border_chk.button_pressed = bool(_working.get("show_chunk_borders", false))
	if _orbit_chk != null:
		_orbit_chk.button_pressed = bool(_working.get("spectator_orbit", true))
	_refresh_labels()

func _style_sel(b: Button, active: bool) -> void:
	b.add_theme_stylebox_override("normal", _style(Color(0.72, 0.46, 0.16) if active else Color(0.20, 0.16, 0.12), Color(1.0, 0.84, 0.42) if active else Color(0.48, 0.36, 0.22), 2 if active else 1, 6))

func _refresh_labels() -> void:
	if _rscale_lbl != null:
		_rscale_lbl.text = "Render Scale: %d%%" % int(round(float(_working.get("render_scale", 1.0)) * 100.0))
	if _rd_lbl != null:
		_rd_lbl.text = "Render Distance: %d" % int(_working.get("render_distance", 3))
	if _br_lbl != null:
		_br_lbl.text = "Day Brightness: %d%%" % int(round(float(_working.get("brightness", 1.0)) * 100.0))
	var gp: int = int(_working.get("graphics_preset", 2))
	for k in _preset_btns.keys():
		_style_sel(_preset_btns[k] as Button, int(k) == gp)
	var mv: int = int(_working.get("msaa_3d", Viewport.MSAA_2X))
	for km in _msaa_btns.keys():
		_style_sel(_msaa_btns[km] as Button, int(km) == mv)
	var vb: int = int(_working.get("vram_budget_mb", 768))
	for kv in _vram_btns.keys():
		_style_sel(_vram_btns[kv] as Button, int(kv) == vb)
	var vs_v: int = int(_working.get("vsync_mode", 0))
	for kvs in _vsync_btns.keys():
		_style_sel(_vsync_btns[kvs] as Button, int(kvs) == vs_v)
	var mf_v: int = int(_working.get("max_fps", 0))
	for kmf in _fps_btns.keys():
		_style_sel(_fps_btns[kmf] as Button, int(kmf) == mf_v)
	var sp_idx: int = int(_working.get("default_speed_idx", 1))
	for ks in _speed_btns.keys():
		_style_sel(_speed_btns[ks] as Button, int(ks) == sp_idx)
	var as_m: int = int(_working.get("autosave_minutes", 3))
	for ka in _as_btns.keys():
		_style_sel(_as_btns[ka] as Button, int(ka) == as_m)
