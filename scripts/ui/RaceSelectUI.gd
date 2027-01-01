class_name RaceSelectUI
extends CanvasLayer

signal race_selected(race_id: int)
signal back_pressed()

var selected_race: int = GameConstants.AntRace.MUSHROOM
var selected_mode: int = GameConstants.GameMode.STANDARD
var selected_rival_count: int = GameConstants.DEFAULT_RIVAL_COUNT
var selected_rival_mix: int = GameConstants.RivalMix.MIXED
var _mode_std_btn: Button
var _mode_auto_btn: Button
var _rival_cnt_lbl: Label
var _rival_mix_btn: Button
var _card_buttons: Dictionary = {}
var _detail_title: Label
var _detail_sub: Label
var _detail_diet: Label
var _detail_desc: Label
var _pros_box: VBoxContainer
var _cons_box: VBoxContainer
var _stat_bars: Dictionary = {}
var _preview_holder: Node3D
var _preview_vp: SubViewport
var _preview_angle: float = 0.0
var _start_btn: Button

func _ready() -> void:
	layer = 10
	_build_ui()
	_select_race(GameConstants.AntRace.MUSHROOM)
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()

func _on_visibility_changed() -> void:
	if is_instance_valid(_preview_vp):
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED

func _process(delta: float) -> void:
	if not visible:
		return
	if is_instance_valid(_preview_holder):
		_preview_angle += delta * 0.9
		_preview_holder.rotation.y = _preview_angle

func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.06, 0.05, 0.04, 0.72)
	add_child(backdrop)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	backdrop.add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 18)
	margin.add_child(root_vbox)

	# Title Header
	var header: VBoxContainer = VBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	root_vbox.add_child(header)

	var title: Label = Label.new()
	title.text = "TERRA FORMICA 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(0.98, 0.78, 0.36))
	header.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Choose Your Ant Race  •  Polygon-Voxel Nest Building & Mining  •  Living Room Economy"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 16)
	subtitle.add_theme_color_override("font_color", Color(0.86, 0.80, 0.70))
	header.add_child(subtitle)

	# Main Split: Left 5 Race Cards, Right Detail + 3D Specimen Preview
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 22)
	root_vbox.add_child(split)

	var left_col: VBoxContainer = VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(410, 0)
	left_col.add_theme_constant_override("separation", 10)
	split.add_child(left_col)

	for rid in AntRaceData.RACE_ORDER:
		var rdata: Dictionary = AntRaceData.get_race(rid)
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(0, 86)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		var accent: Color = rdata.get("secondary_color", Color.WHITE) as Color
		btn.add_theme_stylebox_override("normal", _card_style(Color(0.14, 0.11, 0.09, 0.94), accent.darkened(0.35), 2))
		btn.add_theme_stylebox_override("hover", _card_style(Color(0.20, 0.16, 0.12, 0.98), accent, 2))
		btn.add_theme_stylebox_override("pressed", _card_style(Color(0.24, 0.18, 0.12, 1.0), accent, 3))

		var inner: VBoxContainer = VBoxContainer.new()
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 18
		inner.offset_right = -14
		inner.offset_top = 10
		inner.offset_bottom = -10
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		btn.add_child(inner)

		var row_top: HBoxContainer = HBoxContainer.new()
		row_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_top.add_theme_constant_override("separation", 10)
		inner.add_child(row_top)

		var swatch: ColorRect = ColorRect.new()
		swatch.custom_minimum_size = Vector2(14, 14)
		swatch.color = accent
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_top.add_child(swatch)

		var nm: Label = Label.new()
		nm.text = str(rdata["name"])
		nm.add_theme_font_size_override("font_size", 18)
		nm.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_top.add_child(nm)

		var sub: Label = Label.new()
		sub.text = "%s  •  Diet: %s" % [str(rdata["subtitle"]), str(rdata["diet"])]
		sub.add_theme_font_size_override("font_size", 13)
		sub.add_theme_color_override("font_color", Color(0.80, 0.74, 0.64))
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(sub)

		var captured_id: int = rid
		btn.pressed.connect(func() -> void: _select_race(captured_id))
		left_col.add_child(btn)
		_card_buttons[rid] = btn

	# Right Detail Panel
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _card_style(Color(0.11, 0.09, 0.07, 0.95), Color(0.68, 0.48, 0.22), 2))
	split.add_child(panel)

	var detail_vbox: VBoxContainer = VBoxContainer.new()
	detail_vbox.add_theme_constant_override("separation", 12)
	var d_pad: MarginContainer = MarginContainer.new()
	d_pad.add_theme_constant_override("margin_left", 24)
	d_pad.add_theme_constant_override("margin_right", 24)
	d_pad.add_theme_constant_override("margin_top", 20)
	d_pad.add_theme_constant_override("margin_bottom", 20)
	d_pad.add_child(detail_vbox)
	panel.add_child(d_pad)

	var top_info: HBoxContainer = HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 18)
	detail_vbox.add_child(top_info)

	var title_stack: VBoxContainer = VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 4)
	top_info.add_child(title_stack)

	_detail_title = Label.new()
	_detail_title.add_theme_font_size_override("font_size", 28)
	_detail_title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.42))
	title_stack.add_child(_detail_title)

	_detail_sub = Label.new()
	_detail_sub.add_theme_font_size_override("font_size", 15)
	_detail_sub.add_theme_color_override("font_color", Color(0.86, 0.78, 0.66))
	title_stack.add_child(_detail_sub)

	_detail_diet = Label.new()
	_detail_diet.add_theme_font_size_override("font_size", 14)
	_detail_diet.add_theme_color_override("font_color", Color(0.55, 0.90, 0.60))
	title_stack.add_child(_detail_diet)

	_detail_desc = Label.new()
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc.add_theme_font_size_override("font_size", 14)
	_detail_desc.add_theme_color_override("font_color", Color(0.92, 0.88, 0.80))
	title_stack.add_child(_detail_desc)

	# Live 3D Specimen SubViewport (skipped cleanly in headless mode)
	if DisplayServer.get_name() != "headless":
		var vp_frame: PanelContainer = PanelContainer.new()
		vp_frame.custom_minimum_size = Vector2(230, 175)
		vp_frame.add_theme_stylebox_override("panel", _card_style(Color(0.08, 0.06, 0.05, 1.0), Color(0.52, 0.38, 0.20), 1))
		top_info.add_child(vp_frame)

		var svc: SubViewportContainer = SubViewportContainer.new()
		svc.stretch = true
		svc.custom_minimum_size = Vector2(226, 171)
		vp_frame.add_child(svc)

		var vp: SubViewport = SubViewport.new()
		vp.size = Vector2i(226, 171)
		vp.own_world_3d = true
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
		svc.add_child(vp)
		_preview_vp = vp

		var pcam: Camera3D = Camera3D.new()
		pcam.look_at_from_position(Vector3(0.0, 0.72, 1.55), Vector3(0.0, 0.24, 0.0), Vector3.UP)
		pcam.fov = 38.0
		vp.add_child(pcam)

		var plight: DirectionalLight3D = DirectionalLight3D.new()
		plight.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
		plight.light_energy = 1.6
		vp.add_child(plight)

		var pfill: OmniLight3D = OmniLight3D.new()
		pfill.position = Vector3(-1.4, 0.9, 1.2)
		pfill.light_energy = 1.4
		pfill.light_color = Color(1.0, 0.85, 0.65)
		vp.add_child(pfill)

		_preview_holder = Node3D.new()
		_preview_holder.scale = Vector3(1.55, 1.55, 1.55)
		vp.add_child(_preview_holder)

	# Stat Bars
	var stats_grid: GridContainer = GridContainer.new()
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", 22)
	stats_grid.add_theme_constant_override("v_separation", 8)
	detail_vbox.add_child(stats_grid)

	for sname in ["Economy", "Mining", "Combat", "Speed", "Storage"]:
		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 10)
		var lbl: Label = Label.new()
		lbl.text = sname
		lbl.custom_minimum_size = Vector2(72, 0)
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", Color(0.84, 0.78, 0.68))
		row.add_child(lbl)

		var bar: ProgressBar = ProgressBar.new()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.custom_minimum_size = Vector2(120, 14)
		bar.max_value = 100
		bar.show_percentage = false
		row.add_child(bar)
		stats_grid.add_child(row)
		_stat_bars[sname] = bar

	# Pros & Cons
	var pc_split: HBoxContainer = HBoxContainer.new()
	pc_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pc_split.add_theme_constant_override("separation", 20)
	detail_vbox.add_child(pc_split)

	_pros_box = VBoxContainer.new()
	_pros_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc_split.add_child(_pros_box)

	_cons_box = VBoxContainer.new()
	_cons_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc_split.add_child(_cons_box)

	# Bottom Game Mode Selector + Navigation Buttons
	var mode_row: HBoxContainer = HBoxContainer.new()
	mode_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mode_row.add_theme_constant_override("separation", 12)
	root_vbox.add_child(mode_row)

	_mode_std_btn = Button.new()
	_mode_std_btn.text = "Standard Mode (Build & Command)"
	_mode_std_btn.custom_minimum_size = Vector2(280, 40)
	_mode_std_btn.focus_mode = Control.FOCUS_NONE
	_mode_std_btn.add_theme_font_size_override("font_size", 14)
	_mode_std_btn.pressed.connect(func() -> void: _set_mode(GameConstants.GameMode.STANDARD))
	mode_row.add_child(_mode_std_btn)

	_mode_auto_btn = Button.new()
	_mode_auto_btn.text = "Autonomous Spectator (Just Watch)"
	_mode_auto_btn.custom_minimum_size = Vector2(290, 40)
	_mode_auto_btn.focus_mode = Control.FOCUS_NONE
	_mode_auto_btn.add_theme_font_size_override("font_size", 14)
	_mode_auto_btn.pressed.connect(func() -> void: _set_mode(GameConstants.GameMode.AUTONOMOUS))
	mode_row.add_child(_mode_auto_btn)
	_set_mode(selected_mode)

	var rival_row: HBoxContainer = HBoxContainer.new()
	rival_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rival_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(rival_row)

	var r_lbl: Label = Label.new()
	r_lbl.text = "Neighbors (0–5):"
	r_lbl.add_theme_font_size_override("font_size", 14)
	r_lbl.add_theme_color_override("font_color", Color(0.88, 0.82, 0.72))
	rival_row.add_child(r_lbl)

	var minus_b: Button = Button.new()
	minus_b.text = "−"
	minus_b.custom_minimum_size = Vector2(36, 32)
	minus_b.focus_mode = Control.FOCUS_NONE
	minus_b.add_theme_stylebox_override("normal", _card_style(Color(0.18, 0.14, 0.11), Color(0.56, 0.42, 0.24), 1))
	minus_b.pressed.connect(func() -> void:
		selected_rival_count = clampi(selected_rival_count - 1, 0, GameConstants.MAX_RIVAL_COLONIES)
		_refresh_rival_controls()
	)
	rival_row.add_child(minus_b)

	_rival_cnt_lbl = Label.new()
	_rival_cnt_lbl.text = str(selected_rival_count)
	_rival_cnt_lbl.custom_minimum_size = Vector2(28, 0)
	_rival_cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rival_cnt_lbl.add_theme_font_size_override("font_size", 16)
	_rival_cnt_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.36))
	rival_row.add_child(_rival_cnt_lbl)

	var plus_b: Button = Button.new()
	plus_b.text = "+"
	plus_b.custom_minimum_size = Vector2(36, 32)
	plus_b.focus_mode = Control.FOCUS_NONE
	plus_b.add_theme_stylebox_override("normal", _card_style(Color(0.18, 0.14, 0.11), Color(0.56, 0.42, 0.24), 1))
	plus_b.pressed.connect(func() -> void:
		selected_rival_count = clampi(selected_rival_count + 1, 0, GameConstants.MAX_RIVAL_COLONIES)
		_refresh_rival_controls()
	)
	rival_row.add_child(plus_b)

	_rival_mix_btn = Button.new()
	_rival_mix_btn.custom_minimum_size = Vector2(230, 32)
	_rival_mix_btn.focus_mode = Control.FOCUS_NONE
	_rival_mix_btn.add_theme_font_size_override("font_size", 13)
	_rival_mix_btn.add_theme_stylebox_override("normal", _card_style(Color(0.18, 0.14, 0.11), Color(0.62, 0.46, 0.26), 1))
	_rival_mix_btn.pressed.connect(func() -> void:
		selected_rival_mix = (selected_rival_mix + 1) % 3
		_refresh_rival_controls()
	)
	rival_row.add_child(_rival_mix_btn)
	_refresh_rival_controls()

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	root_vbox.add_child(footer)

	var back_btn: Button = Button.new()
	back_btn.text = "← Title Menu"
	back_btn.custom_minimum_size = Vector2(180, 56)
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.add_theme_font_size_override("font_size", 16)
	back_btn.add_theme_color_override("font_color", Color(0.95, 0.90, 0.80))
	back_btn.add_theme_stylebox_override("normal", _card_style(Color(0.18, 0.14, 0.11, 0.95), Color(0.58, 0.44, 0.24), 2))
	back_btn.add_theme_stylebox_override("hover", _card_style(Color(0.28, 0.21, 0.15, 1.0), Color(0.88, 0.66, 0.34), 2))
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	footer.add_child(back_btn)

	_start_btn = Button.new()
	_start_btn.text = "FOUND COLONY"
	_start_btn.custom_minimum_size = Vector2(280, 56)
	_start_btn.add_theme_font_size_override("font_size", 22)
	_start_btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.04))
	_start_btn.add_theme_stylebox_override("normal", _card_style(Color(0.95, 0.70, 0.22), Color(1.0, 0.88, 0.56), 2))
	_start_btn.add_theme_stylebox_override("hover", _card_style(Color(1.0, 0.80, 0.34), Color(1.0, 0.94, 0.70), 2))
	_start_btn.pressed.connect(func() -> void: race_selected.emit(selected_race))
	footer.add_child(_start_btn)

func _set_mode(mode: int) -> void:
	selected_mode = mode
	if _mode_std_btn != null:
		var is_std: bool = (mode == GameConstants.GameMode.STANDARD)
		_mode_std_btn.add_theme_stylebox_override("normal", _card_style(Color(0.42, 0.28, 0.12) if is_std else Color(0.14, 0.12, 0.10), Color(1.0, 0.82, 0.38) if is_std else Color(0.38, 0.32, 0.26), 2))
		_mode_std_btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86) if is_std else Color(0.68, 0.64, 0.58))
	if _mode_auto_btn != null:
		var is_auto: bool = (mode == GameConstants.GameMode.AUTONOMOUS)
		_mode_auto_btn.add_theme_stylebox_override("normal", _card_style(Color(0.14, 0.38, 0.24) if is_auto else Color(0.14, 0.12, 0.10), Color(0.46, 0.96, 0.58) if is_auto else Color(0.38, 0.32, 0.26), 2))
		_mode_auto_btn.add_theme_color_override("font_color", Color(0.92, 1.0, 0.94) if is_auto else Color(0.68, 0.64, 0.58))

func _refresh_rival_controls() -> void:
	if _rival_cnt_lbl != null:
		_rival_cnt_lbl.text = str(selected_rival_count)
	if _rival_mix_btn != null:
		match selected_rival_mix:
			GameConstants.RivalMix.ALL_FOES:
				_rival_mix_btn.text = "Mix: All Foes (War)"
				_rival_mix_btn.add_theme_color_override("font_color", Color(0.98, 0.52, 0.48))
			GameConstants.RivalMix.ALL_FRIENDS:
				_rival_mix_btn.text = "Mix: All Friends (Allies)"
				_rival_mix_btn.add_theme_color_override("font_color", Color(0.48, 0.94, 0.58))
			_:
				_rival_mix_btn.text = "Mix: Balanced (Friends & Foes)"
				_rival_mix_btn.add_theme_color_override("font_color", Color(0.96, 0.88, 0.66))

func _select_race(rid: int) -> void:
	selected_race = rid
	var data: Dictionary = AntRaceData.get_race(rid)
	var accent: Color = data.get("secondary_color", Color.WHITE) as Color

	for k in _card_buttons.keys():
		var btn: Button = _card_buttons[k] as Button
		var rinfo: Dictionary = AntRaceData.get_race(int(k))
		var col: Color = rinfo.get("secondary_color", Color.WHITE) as Color
		if int(k) == rid:
			btn.add_theme_stylebox_override("normal", _card_style(Color(0.24, 0.18, 0.12, 1.0), col, 3))
		else:
			btn.add_theme_stylebox_override("normal", _card_style(Color(0.14, 0.11, 0.09, 0.92), col.darkened(0.55), 1))

	_detail_title.text = str(data["name"])
	_detail_title.add_theme_color_override("font_color", accent.lightened(0.2))
	var ua_nm: String = str(GameConstants.get_race_caste_info(rid, GameConstants.AntCaste.UTILITY).get("name", ""))
	var ub_nm: String = str(GameConstants.get_race_caste_info(rid, GameConstants.AntCaste.APEX).get("name", ""))
	var ha_nm: String = GameConstants.get_room_name(GameConstants.RoomType.HALL_A, rid)
	var hb_nm: String = GameConstants.get_room_name(GameConstants.RoomType.HALL_B, rid)
	_detail_sub.text = "%s  •  Specialist: %s" % [str(data["subtitle"]), str(data["specialist_name"])]
	_detail_diet.text = "Diet: %s  •  Special: %s (%s), %s (%s)" % [str(data["diet"]), ua_nm, ha_nm, ub_nm, hb_nm]
	_detail_desc.text = str(data["trait_summary"])

	var stats: Dictionary = data.get("stats", {})
	for sname in _stat_bars.keys():
		var bar: ProgressBar = _stat_bars[sname] as ProgressBar
		bar.value = float(stats.get(sname, 50))
		var fill_sb: StyleBoxFlat = StyleBoxFlat.new()
		fill_sb.bg_color = accent
		fill_sb.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fill_sb)
		var bg_sb: StyleBoxFlat = StyleBoxFlat.new()
		bg_sb.bg_color = Color(0.08, 0.07, 0.06)
		bg_sb.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("background", bg_sb)

	for ch in _pros_box.get_children():
		ch.queue_free()
	var ph: Label = Label.new()
	ph.text = "Strengths"
	ph.add_theme_font_size_override("font_size", 14)
	ph.add_theme_color_override("font_color", Color(0.45, 0.90, 0.56))
	_pros_box.add_child(ph)
	for p in (data.get("pros", []) as Array):
		var l: Label = Label.new()
		l.text = "• " + str(p)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(0.88, 0.92, 0.88))
		_pros_box.add_child(l)

	for ch2 in _cons_box.get_children():
		ch2.queue_free()
	var ch_lbl: Label = Label.new()
	ch_lbl.text = "Trade-offs"
	ch_lbl.add_theme_font_size_override("font_size", 14)
	ch_lbl.add_theme_color_override("font_color", Color(0.96, 0.56, 0.44))
	_cons_box.add_child(ch_lbl)
	for c in (data.get("cons", []) as Array):
		var l2: Label = Label.new()
		l2.text = "• " + str(c)
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l2.add_theme_font_size_override("font_size", 13)
		l2.add_theme_color_override("font_color", Color(0.92, 0.84, 0.80))
		_cons_box.add_child(l2)

	if is_instance_valid(_preview_holder):
		for child in _preview_holder.get_children():
			child.queue_free()
		var rig: Dictionary = AntMeshBuilder.build_ant_visual(rid, GameConstants.AntCaste.SPECIALIST)
		var vroot: Node3D = rig["root"] as Node3D
		_preview_holder.add_child(vroot)

func _card_style(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(10)
	return sb
