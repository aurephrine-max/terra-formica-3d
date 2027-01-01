class_name ColonyHUD
extends CanvasLayer

signal tool_changed(mode: int)
signal build_type_changed(voxel_type: int)
signal room_type_changed(room_type: int)
signal mine_depth_changed(depth: int)
signal mine_pattern_changed(pattern: int)
signal slice_up_pressed()
signal slice_down_pressed()
signal slice_surface_pressed()
signal slice_nest_pressed()
signal hatch_requested(caste: int)
signal tier_upgrade_requested(caste: int)
signal queen_upgrade_requested()
signal auto_hatch_toggled(enabled: bool)
signal pause_toggled()
signal speed_toggled()
signal skill_tree_toggled()
signal diplomacy_toggled()
signal menu_pressed()
signal follow_ant_pressed()
signal spectator_orbit_toggled(enabled: bool)
signal autonomous_toggled(enabled: bool)
signal new_colony_pressed()
signal render_dist_changed(delta: int)
signal chunk_borders_toggled()

var _race_badge: Label
var _res_labels: Dictionary = {}
var _res_bars: Dictionary = {}
var _pop_label: Label
var _clock_label: Label
var _fps_label: Label
var _vram_label: Label
var _last_clock_str: String = ""
var _slice_label: Label
var _slice_bar: ProgressBar
var _chunk_label: Label
var _grid_btn: Button
var _pause_btn: Button
var _speed_btn: Button
var _skills_btn: Button
var _diplo_btn: Button
var _unlocked_skills: Dictionary = {}
var _unlocked_room_skills: Dictionary = {}
var _queen_lbl: Label
var _queen_up_btn: Button
var _queen_cost_lbl: Label
var _queen_level: int = 1
var _rooms_used: int = 2
var _rooms_max: int = 3
var _max_room_size: int = 6
var _worker_btn: Button
var _spec_btn: Button
var _soldier_btn: Button
var _unit_a_btn: Button
var _unit_b_btn: Button
var _unit_a_cnt: int = 0
var _unit_a_cap: int = 0
var _unit_b_cnt: int = 0
var _unit_b_cap: int = 0
var _tier_btns: Dictionary = {}
var _tier_cost_lbl: Label
var _current_tiers: Dictionary = {
	GameConstants.AntCaste.WORKER: 1,
	GameConstants.AntCaste.SPECIALIST: 1,
	GameConstants.AntCaste.SOLDIER: 1,
	GameConstants.AntCaste.UTILITY: 1,
	GameConstants.AntCaste.APEX: 1,
}
var _current_resources: Dictionary = {}
var _auto_hatch_chk: CheckButton

var _tool_buttons: Dictionary = {}
var _sub_bar: HFlowContainer
var _build_sub_btns: Dictionary = {}
var _room_sub_btns: Dictionary = {}

var _milestones_box: VBoxContainer
var _log_box: VBoxContainer
var _log_entries: Array[String] = []
var _status_hint: Label
var _top_panel: PanelContainer
var _bottom_wrap: VBoxContainer
var _dock_row: HBoxContainer
var _spectator_row: HBoxContainer
var _ai_status_lbl: Label
var _orbit_btn: Button
var _spectator_orbit_on: bool = true
var active_game_mode: int = GameConstants.GameMode.STANDARD

var active_tool: int = GameConstants.ToolMode.MINE
var active_build_type: int = GameConstants.VoxelType.BUILT_CLAY
var active_room_type: int = GameConstants.RoomType.FOOD_STORAGE
var active_mine_depth: int = 1
var active_mine_pattern: int = GameConstants.MinePattern.BOX
var current_race_id: int = GameConstants.AntRace.BLACK

func _ready() -> void:
	layer = 5
	_build_hud()

func _style(bg: Color, border: Color, bw: int = 1, rad: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(rad)
	return sb

func _build_hud() -> void:
	var hud_root: Control = Control.new()
	hud_root.name = "HUDRoot"
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud_root)

	# 1. Top Resource & Control Bar (clean 2-row layout fits 1280px+ with zero overflow!)
	_top_panel = PanelContainer.new()
	_top_panel.name = "TopBar"
	_top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_panel.offset_left = 12
	_top_panel.offset_right = -12
	_top_panel.offset_top = 8
	_top_panel.custom_minimum_size = Vector2(0, 74)
	_top_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.90), Color(0.56, 0.40, 0.20), 1, 10))
	hud_root.add_child(_top_panel)

	var top_m: MarginContainer = MarginContainer.new()
	top_m.add_theme_constant_override("margin_left", 12)
	top_m.add_theme_constant_override("margin_right", 12)
	top_m.add_theme_constant_override("margin_top", 6)
	top_m.add_theme_constant_override("margin_bottom", 6)
	_top_panel.add_child(top_m)

	var top_vbox: VBoxContainer = VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 4)
	top_m.add_child(top_vbox)

	var row_res: HBoxContainer = HBoxContainer.new()
	row_res.add_theme_constant_override("separation", 10)
	top_vbox.add_child(row_res)

	_race_badge = Label.new()
	_race_badge.text = "Ant Colony"
	_race_badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_race_badge.add_theme_font_size_override("font_size", 14)
	_race_badge.add_theme_color_override("font_color", Color(0.98, 0.78, 0.36))
	row_res.add_child(_race_badge)

	for rk in GameConstants.RES_KEYS:
		var box: VBoxContainer = VBoxContainer.new()
		box.custom_minimum_size = Vector2(76, 0)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 2)
		var lbl: Label = Label.new()
		lbl.text = "%s: 0/0" % str(GameConstants.RES_LABELS[rk])
		lbl.clip_text = true
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.95, 0.90, 0.82))
		box.add_child(lbl)

		var bar: ProgressBar = ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 7)
		bar.max_value = 100
		bar.show_percentage = false
		var f_sb: StyleBoxFlat = StyleBoxFlat.new()
		f_sb.bg_color = GameConstants.RES_COLORS[rk] as Color
		f_sb.set_corner_radius_all(3)
		bar.add_theme_stylebox_override("fill", f_sb)
		bar.add_theme_stylebox_override("background", _style(Color(0.18, 0.14, 0.12), Color(0, 0, 0, 0), 0, 3))
		box.add_child(bar)

		row_res.add_child(box)
		_res_labels[rk] = lbl
		_res_bars[rk] = bar

	var pop_sep: VSeparator = VSeparator.new()
	row_res.add_child(pop_sep)

	_pop_label = Label.new()
	_pop_label.text = "Ants 7/8"
	_pop_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_pop_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pop_label.add_theme_font_size_override("font_size", 13)
	_pop_label.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	row_res.add_child(_pop_label)

	var row_ctrl: HBoxContainer = HBoxContainer.new()
	row_ctrl.add_theme_constant_override("separation", 8)
	top_vbox.add_child(row_ctrl)

	_clock_label = Label.new()
	_clock_label.text = "Day 1 • Day"
	_clock_label.add_theme_font_size_override("font_size", 12)
	_clock_label.add_theme_color_override("font_color", Color(0.88, 0.84, 0.72))
	row_ctrl.add_child(_clock_label)

	_fps_label = Label.new()
	_fps_label.text = "60 FPS"
	_fps_label.custom_minimum_size = Vector2(52, 0)
	_fps_label.add_theme_font_size_override("font_size", 12)
	_fps_label.add_theme_color_override("font_color", Color(0.62, 0.90, 0.64))
	row_ctrl.add_child(_fps_label)

	_vram_label = Label.new()
	_vram_label.text = "VRAM 0/768M"
	_vram_label.custom_minimum_size = Vector2(110, 0)
	_vram_label.add_theme_font_size_override("font_size", 11)
	_vram_label.add_theme_color_override("font_color", Color(0.62, 0.90, 0.64))
	row_ctrl.add_child(_vram_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_ctrl.add_child(spacer)

	_skills_btn = _make_btn("Skills 0/12", Vector2(90, 26))
	_skills_btn.tooltip_text = "Open Colony Skill Tree (T)"
	_skills_btn.pressed.connect(func() -> void: skill_tree_toggled.emit())
	row_ctrl.add_child(_skills_btn)

	_diplo_btn = _make_btn("Diplo [G]", Vector2(84, 26))
	_diplo_btn.tooltip_text = "Open Diplomacy & Trade (G)"
	_diplo_btn.pressed.connect(func() -> void: diplomacy_toggled.emit())
	row_ctrl.add_child(_diplo_btn)

	_pause_btn = _make_btn("Pause", Vector2(60, 26))
	_pause_btn.pressed.connect(func() -> void: pause_toggled.emit())
	row_ctrl.add_child(_pause_btn)

	_speed_btn = _make_btn("1x", Vector2(44, 26))
	_speed_btn.pressed.connect(func() -> void: speed_toggled.emit())
	row_ctrl.add_child(_speed_btn)

	var new_btn: Button = _make_btn("Menu", Vector2(58, 26))
	new_btn.tooltip_text = "Open Game Menu (Esc)"
	new_btn.pressed.connect(func() -> void: menu_pressed.emit())
	row_ctrl.add_child(new_btn)

	# 2. Right Sidebar (Depth Slice + Hatching + Milestones + Feed)
	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_left = -268
	right_panel.offset_right = -12
	right_panel.offset_top = 94
	right_panel.offset_bottom = -98
	right_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.88), Color(0.52, 0.36, 0.18), 1, 10))
	hud_root.add_child(right_panel)

	var r_margin: MarginContainer = MarginContainer.new()
	r_margin.add_theme_constant_override("margin_left", 10)
	r_margin.add_theme_constant_override("margin_right", 8)
	r_margin.add_theme_constant_override("margin_top", 8)
	r_margin.add_theme_constant_override("margin_bottom", 8)
	right_panel.add_child(r_margin)

	var r_scroll: ScrollContainer = ScrollContainer.new()
	r_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_margin.add_child(r_scroll)

	var r_vbox: VBoxContainer = VBoxContainer.new()
	r_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_vbox.add_theme_constant_override("separation", 7)
	r_scroll.add_child(r_vbox)

	# Depth Slice Section
	r_vbox.add_child(_sec_header("DEPTH SLICE (Tab / R / F)"))
	_slice_label = Label.new()
	_slice_label.text = "Layer Y=11 (Surface)"
	_slice_label.add_theme_font_size_override("font_size", 12)
	_slice_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.72))
	r_vbox.add_child(_slice_label)

	_slice_bar = ProgressBar.new()
	_slice_bar.min_value = 1
	_slice_bar.max_value = GameConstants.WORLD_Y - 1
	_slice_bar.value = GameConstants.WORLD_Y - 1
	_slice_bar.custom_minimum_size = Vector2(0, 8)
	_slice_bar.show_percentage = false
	r_vbox.add_child(_slice_bar)

	var s_row1: HBoxContainer = HBoxContainer.new()
	s_row1.add_theme_constant_override("separation", 6)
	var b_up: Button = _make_btn("▲ Up", Vector2(0, 28))
	b_up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_up.pressed.connect(func() -> void: slice_up_pressed.emit())
	var b_dn: Button = _make_btn("▼ Down", Vector2(0, 28))
	b_dn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_dn.pressed.connect(func() -> void: slice_down_pressed.emit())
	s_row1.add_child(b_up)
	s_row1.add_child(b_dn)
	r_vbox.add_child(s_row1)

	var s_row2: HBoxContainer = HBoxContainer.new()
	s_row2.add_theme_constant_override("separation", 6)
	var b_surf: Button = _make_btn("Surface", Vector2(0, 28))
	b_surf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_surf.pressed.connect(func() -> void: slice_surface_pressed.emit())
	var b_nest: Button = _make_btn("Nest Y=5", Vector2(0, 28))
	b_nest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_nest.pressed.connect(func() -> void: slice_nest_pressed.emit())
	s_row2.add_child(b_surf)
	s_row2.add_child(b_nest)
	r_vbox.add_child(s_row2)

	# Compact Chunk Render Controls
	var c_row: HBoxContainer = HBoxContainer.new()
	c_row.add_theme_constant_override("separation", 4)
	_chunk_label = Label.new()
	_chunk_label.text = "Chunks 49/64 (R=3)"
	_chunk_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chunk_label.clip_text = true
	_chunk_label.add_theme_font_size_override("font_size", 11)
	_chunk_label.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
	c_row.add_child(_chunk_label)
	var bm_btn: Button = _make_btn("-", Vector2(26, 24))
	bm_btn.pressed.connect(func() -> void: render_dist_changed.emit(-1))
	var bp_btn: Button = _make_btn("+", Vector2(26, 24))
	bp_btn.pressed.connect(func() -> void: render_dist_changed.emit(1))
	_grid_btn = _make_btn("F3", Vector2(32, 24))
	_grid_btn.pressed.connect(func() -> void: chunk_borders_toggled.emit())
	c_row.add_child(bm_btn)
	c_row.add_child(bp_btn)
	c_row.add_child(_grid_btn)
	r_vbox.add_child(c_row)

	r_vbox.add_child(HSeparator.new())

	# Hatching & Tier Upgrade Section (Queen Level + Worker / Farmer / Warrior)
	r_vbox.add_child(_sec_header("QUEEN & HATCHERY"))

	var q_row: HBoxContainer = HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 4)
	_queen_lbl = Label.new()
	_queen_lbl.text = "Queen Lv 1 • 2/3 (6t)"
	_queen_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_queen_lbl.add_theme_font_size_override("font_size", 11)
	_queen_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.42))
	_queen_up_btn = _make_btn("↑Lv2", Vector2(52, 26))
	_queen_up_btn.pressed.connect(func() -> void: queen_upgrade_requested.emit())
	q_row.add_child(_queen_lbl)
	q_row.add_child(_queen_up_btn)
	r_vbox.add_child(q_row)

	_queen_cost_lbl = Label.new()
	_queen_cost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_queen_cost_lbl.add_theme_font_size_override("font_size", 10)
	_queen_cost_lbl.add_theme_color_override("font_color", Color(0.94, 0.80, 0.48))
	r_vbox.add_child(_queen_cost_lbl)

	var w_row: HBoxContainer = HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 4)
	_worker_btn = _make_btn("Worker T1 (10F)", Vector2(0, 24))
	_worker_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_worker_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.WORKER))
	var w_up: Button = _make_btn("↑T2", Vector2(48, 24))
	w_up.pressed.connect(func() -> void: tier_upgrade_requested.emit(GameConstants.AntCaste.WORKER))
	w_row.add_child(_worker_btn)
	w_row.add_child(w_up)
	r_vbox.add_child(w_row)
	_tier_btns[GameConstants.AntCaste.WORKER] = w_up

	var f_row: HBoxContainer = HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 4)
	_spec_btn = _make_btn("Farmer T1 (16F,2R)", Vector2(0, 24))
	_spec_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spec_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.SPECIALIST))
	var f_up: Button = _make_btn("↑T2", Vector2(48, 24))
	f_up.pressed.connect(func() -> void: tier_upgrade_requested.emit(GameConstants.AntCaste.SPECIALIST))
	f_row.add_child(_spec_btn)
	f_row.add_child(f_up)
	r_vbox.add_child(f_row)
	_tier_btns[GameConstants.AntCaste.SPECIALIST] = f_up

	var s_row: HBoxContainer = HBoxContainer.new()
	s_row.add_theme_constant_override("separation", 4)
	_soldier_btn = _make_btn("Warrior T1 (18F)", Vector2(0, 24))
	_soldier_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_soldier_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.SOLDIER))
	var s_up: Button = _make_btn("↑T2", Vector2(48, 24))
	s_up.pressed.connect(func() -> void: tier_upgrade_requested.emit(GameConstants.AntCaste.SOLDIER))
	s_row.add_child(_soldier_btn)
	s_row.add_child(s_up)
	r_vbox.add_child(s_row)
	_tier_btns[GameConstants.AntCaste.SOLDIER] = s_up

	var ua_row: HBoxContainer = HBoxContainer.new()
	ua_row.add_theme_constant_override("separation", 4)
	_unit_a_btn = _make_btn("Special A T1 [0/0]", Vector2(0, 24))
	_unit_a_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unit_a_btn.add_theme_font_size_override("font_size", 11)
	_unit_a_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.UTILITY))
	var ua_up: Button = _make_btn("↑T2", Vector2(48, 24))
	ua_up.pressed.connect(func() -> void: tier_upgrade_requested.emit(GameConstants.AntCaste.UTILITY))
	ua_row.add_child(_unit_a_btn)
	ua_row.add_child(ua_up)
	r_vbox.add_child(ua_row)
	_tier_btns[GameConstants.AntCaste.UTILITY] = ua_up

	var ub_row: HBoxContainer = HBoxContainer.new()
	ub_row.add_theme_constant_override("separation", 4)
	_unit_b_btn = _make_btn("Apex B T1 [0/0]", Vector2(0, 24))
	_unit_b_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_unit_b_btn.add_theme_font_size_override("font_size", 11)
	_unit_b_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.APEX))
	var ub_up: Button = _make_btn("↑T2", Vector2(48, 24))
	ub_up.pressed.connect(func() -> void: tier_upgrade_requested.emit(GameConstants.AntCaste.APEX))
	ub_row.add_child(_unit_b_btn)
	ub_row.add_child(ub_up)
	r_vbox.add_child(ub_row)
	_tier_btns[GameConstants.AntCaste.APEX] = ub_up

	_tier_cost_lbl = Label.new()
	_tier_cost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tier_cost_lbl.add_theme_font_size_override("font_size", 10)
	_tier_cost_lbl.add_theme_color_override("font_color", Color(0.84, 0.78, 0.64))
	r_vbox.add_child(_tier_cost_lbl)

	_auto_hatch_chk = CheckButton.new()
	_auto_hatch_chk.text = "Queen Auto-Hatch"
	_auto_hatch_chk.button_pressed = true
	_auto_hatch_chk.add_theme_font_size_override("font_size", 12)
	_auto_hatch_chk.toggled.connect(func(v: bool) -> void: auto_hatch_toggled.emit(v))
	r_vbox.add_child(_auto_hatch_chk)

	r_vbox.add_child(HSeparator.new())

	# Milestones
	r_vbox.add_child(_sec_header("COLONY MILESTONES"))
	_milestones_box = VBoxContainer.new()
	_milestones_box.add_theme_constant_override("separation", 3)
	r_vbox.add_child(_milestones_box)

	r_vbox.add_child(HSeparator.new())

	# Event Log
	r_vbox.add_child(_sec_header("ACTIVITY FEED"))
	_log_box = VBoxContainer.new()
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.add_theme_constant_override("separation", 2)
	r_vbox.add_child(_log_box)

	# 3. Bottom Tool Dock + Context Sub-bar
	_bottom_wrap = VBoxContainer.new()
	_bottom_wrap.name = "BottomDock"
	_bottom_wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bottom_wrap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bottom_wrap.offset_left = 12
	_bottom_wrap.offset_right = -12
	_bottom_wrap.offset_top = -90
	_bottom_wrap.offset_bottom = -8
	_bottom_wrap.add_theme_constant_override("separation", 6)
	hud_root.add_child(_bottom_wrap)

	_sub_bar = HFlowContainer.new()
	_sub_bar.alignment = FlowContainer.ALIGNMENT_CENTER
	_sub_bar.add_theme_constant_override("h_separation", 6)
	_sub_bar.add_theme_constant_override("v_separation", 4)
	_bottom_wrap.add_child(_sub_bar)

	var dock_panel: PanelContainer = PanelContainer.new()
	dock_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.92), Color(0.56, 0.40, 0.20), 1, 10))
	_bottom_wrap.add_child(dock_panel)

	var dock_m: MarginContainer = MarginContainer.new()
	dock_m.add_theme_constant_override("margin_left", 14)
	dock_m.add_theme_constant_override("margin_right", 14)
	dock_m.add_theme_constant_override("margin_top", 6)
	dock_m.add_theme_constant_override("margin_bottom", 6)
	dock_panel.add_child(dock_m)

	_dock_row = HBoxContainer.new()
	_dock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_row.add_theme_constant_override("separation", 8)
	dock_m.add_child(_dock_row)

	var tool_defs: Array = [
		[GameConstants.ToolMode.MINE, "1 • Mine"],
		[GameConstants.ToolMode.BUILD, "2 • Build"],
		[GameConstants.ToolMode.ROOM, "3 • Rooms"],
		[GameConstants.ToolMode.CLEAR, "4 • Clear"],
		[GameConstants.ToolMode.RALLY, "5 • Rally"],
	]
	for td in tool_defs:
		var t_id: int = int(td[0])
		var btn: Button = _make_btn(str(td[1]), Vector2(102, 34))
		btn.pressed.connect(func() -> void: set_tool(t_id))
		_dock_row.add_child(btn)
		_tool_buttons[t_id] = btn

	var auto_btn: Button = _make_btn("Auto-AI", Vector2(74, 34))
	auto_btn.tooltip_text = "Hand control over to Full Autonomous Spectator AI"
	auto_btn.add_theme_stylebox_override("normal", _style(Color(0.14, 0.34, 0.22), Color(0.42, 0.88, 0.56), 1, 6))
	auto_btn.pressed.connect(func() -> void: autonomous_toggled.emit(true))
	_dock_row.add_child(auto_btn)

	_status_hint = Label.new()
	_status_hint.text = "WASD Pan • R-Drag Orbit • Scroll • Z/X Depth • T Skills • G Diplo"
	_status_hint.clip_text = true
	_status_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_hint.custom_minimum_size = Vector2(120, 0)
	_status_hint.add_theme_font_size_override("font_size", 11)
	_status_hint.add_theme_color_override("font_color", Color(0.78, 0.72, 0.62))
	_dock_row.add_child(_status_hint)

	_spectator_row = HBoxContainer.new()
	_spectator_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_spectator_row.add_theme_constant_override("separation", 12)
	_spectator_row.visible = false
	dock_m.add_child(_spectator_row)

	var spec_badge: Label = Label.new()
	spec_badge.text = "◉ AUTONOMOUS SPECTATOR"
	spec_badge.add_theme_font_size_override("font_size", 13)
	spec_badge.add_theme_color_override("font_color", Color(0.46, 0.96, 0.58))
	_spectator_row.add_child(spec_badge)

	_ai_status_lbl = Label.new()
	_ai_status_lbl.text = "AI: Observing..."
	_ai_status_lbl.custom_minimum_size = Vector2(220, 0)
	_ai_status_lbl.add_theme_font_size_override("font_size", 12)
	_ai_status_lbl.add_theme_color_override("font_color", Color(0.96, 0.88, 0.64))
	_spectator_row.add_child(_ai_status_lbl)

	var follow_btn: Button = _make_btn("Follow Ant", Vector2(106, 36))
	follow_btn.tooltip_text = "Cycle camera follow target across ants"
	follow_btn.pressed.connect(func() -> void: follow_ant_pressed.emit())
	_spectator_row.add_child(follow_btn)

	_orbit_btn = _make_btn("Auto-Orbit: ON", Vector2(126, 36))
	_orbit_btn.pressed.connect(func() -> void:
		_spectator_orbit_on = not _spectator_orbit_on
		set_spectator_orbit(_spectator_orbit_on)
		spectator_orbit_toggled.emit(_spectator_orbit_on)
	)
	_spectator_row.add_child(_orbit_btn)

	var take_btn: Button = _make_btn("Take Control", Vector2(118, 36))
	take_btn.tooltip_text = "Switch back to manual Standard Mode"
	take_btn.add_theme_stylebox_override("normal", _style(Color(0.56, 0.34, 0.14), Color(1.0, 0.78, 0.38), 1, 6))
	take_btn.pressed.connect(func() -> void: autonomous_toggled.emit(false))
	_spectator_row.add_child(take_btn)

	_rebuild_sub_bar()
	_refresh_tool_highlights()

func set_game_mode(mode: int) -> void:
	active_game_mode = mode
	var is_auto: bool = (mode == GameConstants.GameMode.AUTONOMOUS)
	if _dock_row != null:
		_dock_row.visible = not is_auto
	if _spectator_row != null:
		_spectator_row.visible = is_auto
	if _sub_bar != null:
		_sub_bar.visible = not is_auto

func update_ai_status(txt: String) -> void:
	if _ai_status_lbl != null:
		_ai_status_lbl.text = "AI: " + txt

func set_spectator_orbit(enabled: bool) -> void:
	_spectator_orbit_on = enabled
	if _orbit_btn != null:
		_orbit_btn.text = "Auto-Orbit: ON" if enabled else "Auto-Orbit: OFF"
		_orbit_btn.add_theme_stylebox_override("normal", _style(Color(0.14, 0.38, 0.24) if enabled else Color(0.20, 0.16, 0.12), Color(0.46, 0.96, 0.58) if enabled else Color(0.48, 0.36, 0.22), 1, 6))

func _sec_header(txt: String) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.95, 0.74, 0.36))
	return l

func _make_btn(txt: String, min_sz: Vector2) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
	b.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.48, 0.36, 0.22), 1, 6))
	b.add_theme_stylebox_override("hover", _style(Color(0.30, 0.23, 0.16), Color(0.88, 0.66, 0.32), 1, 6))
	return b

func set_race(race_id: int) -> void:
	current_race_id = race_id
	var r: Dictionary = AntRaceData.get_race(race_id)
	_race_badge.text = str(r["short_name"])
	_race_badge.add_theme_color_override("font_color", (r["secondary_color"] as Color).lightened(0.25))
	update_caste_tiers(_current_tiers)
	update_queen_level(_queen_level, _rooms_used, _rooms_max, _max_room_size)
	_refresh_skill_btn()
	_rebuild_sub_bar()

func update_queen_level(level: int, rooms_used: int, rooms_max: int, max_room_size: int) -> void:
	_queen_level = level
	_rooms_used = rooms_used
	_rooms_max = rooms_max
	_max_room_size = max_room_size
	if _queen_lbl != null:
		var at_cap: bool = (rooms_used >= rooms_max)
		_queen_lbl.text = "Queen Lv %d • %d/%d (%dt)" % [level, rooms_used, rooms_max, max_room_size]
		_queen_lbl.tooltip_text = "%d/%d built rooms • Max %d connected tiles per room" % [rooms_used, rooms_max, max_room_size]
		_queen_lbl.add_theme_color_override("font_color", Color(1.0, 0.46, 0.34) if at_cap else Color(0.98, 0.84, 0.42))
	_refresh_upgrade_indicators()

func _can_afford(cost: Dictionary) -> bool:
	for k in cost.keys():
		if float(_current_resources.get(k, 0.0)) < float(cost[k]):
			return false
	return true

func _apply_upgrade_btn_style(btn: Button, is_max: bool, available: bool) -> void:
	if is_max:
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _style(Color(0.32, 0.24, 0.10), Color(0.95, 0.76, 0.28), 1, 6))
		btn.add_theme_stylebox_override("disabled", _style(Color(0.32, 0.24, 0.10), Color(0.95, 0.76, 0.28), 1, 6))
		btn.add_theme_color_override("font_color", Color(0.98, 0.84, 0.40))
		btn.add_theme_color_override("font_disabled_color", Color(0.98, 0.84, 0.40))
	elif available:
		btn.disabled = false
		btn.add_theme_stylebox_override("normal", _style(Color(0.14, 0.48, 0.20), Color(0.42, 0.96, 0.48), 2, 6))
		btn.add_theme_stylebox_override("hover", _style(Color(0.20, 0.62, 0.28), Color(0.62, 1.0, 0.66), 2, 6))
		btn.add_theme_stylebox_override("pressed", _style(Color(0.10, 0.38, 0.16), Color(0.42, 0.96, 0.48), 2, 6))
		btn.add_theme_color_override("font_color", Color(0.96, 1.0, 0.94))
	else:
		btn.disabled = true
		btn.add_theme_stylebox_override("normal", _style(Color(0.18, 0.18, 0.20), Color(0.34, 0.34, 0.37), 1, 6))
		btn.add_theme_stylebox_override("disabled", _style(Color(0.18, 0.18, 0.20), Color(0.34, 0.34, 0.37), 1, 6))
		btn.add_theme_color_override("font_color", Color(0.54, 0.54, 0.58))
		btn.add_theme_color_override("font_disabled_color", Color(0.54, 0.54, 0.58))

func _refresh_upgrade_indicators() -> void:
	if _queen_up_btn != null:
		if _queen_level >= GameConstants.MAX_QUEEN_LEVEL:
			_queen_up_btn.text = "MAX"
			_queen_up_btn.tooltip_text = "Queen at max level"
			_apply_upgrade_btn_style(_queen_up_btn, true, false)
			if _queen_cost_lbl != null:
				_queen_cost_lbl.text = "Ancient Overqueen • %d rooms, %dt/room" % [_rooms_max, _max_room_size]
				_queen_cost_lbl.add_theme_color_override("font_color", Color(0.96, 0.80, 0.42))
		else:
			var raw_q: Dictionary = GameConstants.get_queen_upgrade_cost(_queen_level + 1)
			var adj_q: Dictionary = AntRaceData.get_adjusted_cost(raw_q, current_race_id)
			var q_str: String = _short_res_cost(adj_q)
			var next_rooms: int = GameConstants.get_max_rooms_for_queen(_queen_level + 1)
			var next_size: int = GameConstants.get_max_room_size_for_queen(_queen_level + 1)
			var q_ready: bool = _can_afford(adj_q)
			_queen_up_btn.text = "↑Lv%d" % (_queen_level + 1)
			_queen_up_btn.tooltip_text = "%s — Queen Lv %d (%d rooms, %dt/room): %s" % ["READY" if q_ready else "Need", _queen_level + 1, next_rooms, next_size, q_str]
			_apply_upgrade_btn_style(_queen_up_btn, false, q_ready)
			if _queen_cost_lbl != null:
				_queen_cost_lbl.text = "%sQ↑Lv%d (%dr, %dt/r): %s" % ["✓ " if q_ready else "", _queen_level + 1, next_rooms, next_size, q_str]
				_queen_cost_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.58) if q_ready else Color(0.72, 0.68, 0.62))

	var wt: int = int(_current_tiers.get(GameConstants.AntCaste.WORKER, 1))
	var ft: int = int(_current_tiers.get(GameConstants.AntCaste.SPECIALIST, 1))
	var st: int = int(_current_tiers.get(GameConstants.AntCaste.SOLDIER, 1))
	var uat: int = int(_current_tiers.get(GameConstants.AntCaste.UTILITY, 1))
	var ubt: int = int(_current_tiers.get(GameConstants.AntCaste.APEX, 1))
	var summary_parts: Array[String] = []
	var any_tier_ready: bool = false
	for pair in [
		[GameConstants.AntCaste.WORKER, "W", wt],
		[GameConstants.AntCaste.SPECIALIST, "F", ft],
		[GameConstants.AntCaste.SOLDIER, "G", st],
		[GameConstants.AntCaste.UTILITY, "A", uat],
		[GameConstants.AntCaste.APEX, "B", ubt],
	]:
		var cid: int = int(pair[0])
		var tag: String = str(pair[1])
		var ct: int = int(pair[2])
		var btn: Button = _tier_btns.get(cid) as Button
		if btn == null:
			continue
		if ct >= GameConstants.MAX_CASTE_TIER:
			btn.text = "MAX"
			btn.tooltip_text = "Max tier reached"
			_apply_upgrade_btn_style(btn, true, false)
		else:
			var raw_c: Dictionary = GameConstants.get_tier_upgrade_cost(cid, ct + 1)
			var adj_c: Dictionary = AntRaceData.get_adjusted_cost(raw_c, current_race_id)
			var c_str: String = _short_res_cost(adj_c)
			var ready: bool = _can_afford(adj_c)
			if ready:
				any_tier_ready = true
			btn.text = "↑T%d" % (ct + 1)
			btn.tooltip_text = "%s — Upgrade %s to Tier %d: %s" % ["READY" if ready else "Need", GameConstants.get_caste_role_name(cid, current_race_id), ct + 1, c_str]
			_apply_upgrade_btn_style(btn, false, ready)
			summary_parts.append("%s%s↑T%d:%s" % ["✓" if ready else "", tag, ct + 1, c_str])

	if _tier_cost_lbl != null:
		_tier_cost_lbl.text = "All roles MAX tier!" if summary_parts.is_empty() else " | ".join(summary_parts)
		_tier_cost_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.58) if any_tier_ready else Color(0.72, 0.68, 0.62))

func _short_res_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k in cost.keys():
		var ks: String = str(k)
		var tag: String = "F" if ks == "food" else ("So" if ks == "soil" else ("St" if ks == "stone" else ("L" if ks == "leaves" else ("M" if ks == "meat" else "R"))))
		parts.append("%d%s" % [int(cost[k]), tag])
	return ",".join(parts)

func update_caste_tiers(tiers: Dictionary) -> void:
	_current_tiers = tiers.duplicate()
	var r: Dictionary = AntRaceData.get_race(current_race_id)
	var sc_mult: float = float(r.get("soldier_cost_mult", 1.0))

	var wt: int = int(_current_tiers.get(GameConstants.AntCaste.WORKER, 1))
	var ft: int = int(_current_tiers.get(GameConstants.AntCaste.SPECIALIST, 1))
	var st: int = int(_current_tiers.get(GameConstants.AntCaste.SOLDIER, 1))

	var w_hm: float = float(GameConstants.get_caste_tier_info(GameConstants.AntCaste.WORKER, wt).get("hatch_mult", 1.0))
	var f_hm: float = float(GameConstants.get_caste_tier_info(GameConstants.AntCaste.SPECIALIST, ft).get("hatch_mult", 1.0))
	var s_hm: float = float(GameConstants.get_caste_tier_info(GameConstants.AntCaste.SOLDIER, st).get("hatch_mult", 1.0))

	var w_dur: int = int(round(GameConstants.get_brood_duration(GameConstants.AntCaste.WORKER, wt)))
	var f_dur: int = int(round(GameConstants.get_brood_duration(GameConstants.AntCaste.SPECIALIST, ft)))
	var s_dur: int = int(round(GameConstants.get_brood_duration(GameConstants.AntCaste.SOLDIER, st)))
	var spec_name: String = str(r.get("specialist_name", "Farmer"))
	var farm_info: Dictionary = GameConstants.get_room_info_for_race(GameConstants.RoomType.FUNGUS_GARDEN, current_race_id)

	if _worker_btn != null:
		_worker_btn.text = "Worker T%d (%dF,%ds)" % [wt, maxi(10, int(round(14.0 * w_hm))), w_dur]
		_worker_btn.tooltip_text = "Queue Worker T%d brood • Matures in ~%ds (faster with Nurseries)" % [wt, w_dur]
	if _spec_btn != null:
		_spec_btn.text = "Farmer T%d (%dF,%dR,%ds)" % [ft, maxi(16, int(round(22.0 * f_hm))), maxi(2, int(round(3.0 * f_hm))), f_dur]
		_spec_btn.tooltip_text = "Queue %s T%d brood (%s) • Matures in ~%ds" % [spec_name, ft, str(farm_info.get("name", "Farm")), f_dur]
	if _soldier_btn != null:
		_soldier_btn.text = "Warrior T%d (%dF,%ds)" % [st, maxi(12, int(round(24.0 * sc_mult * s_hm))), s_dur]
		_soldier_btn.tooltip_text = "Queue Warrior T%d brood • Matures in ~%ds (faster with Nurseries)" % [st, s_dur]
	_refresh_extra_unit_btns()

	_refresh_upgrade_indicators()

func _refresh_extra_unit_btns() -> void:
	for pair in [
		[GameConstants.AntCaste.UTILITY, _unit_a_btn, _unit_a_cnt, _unit_a_cap, GameConstants.RoomType.HALL_A],
		[GameConstants.AntCaste.APEX, _unit_b_btn, _unit_b_cnt, _unit_b_cap, GameConstants.RoomType.HALL_B],
	]:
		var cid: int = int(pair[0])
		var btn: Button = pair[1] as Button
		if btn == null:
			continue
		var cnt: int = int(pair[2])
		var cap: int = int(pair[3])
		var rtype: int = int(pair[4])
		var ct: int = int(_current_tiers.get(cid, 1))
		var ci: Dictionary = GameConstants.get_race_caste_info(current_race_id, cid)
		var short_nm: String = str(ci.get("short", "Unit"))
		var full_nm: String = str(ci.get("name", short_nm))
		var desc: String = str(ci.get("desc", ""))
		var hm: float = float(GameConstants.get_caste_tier_info(cid, ct).get("hatch_mult", 1.0))
		var raw_c: Dictionary = ci.get("cost", {"food": 24}) as Dictionary
		var scaled: Dictionary = {}
		for rk in raw_c.keys():
			scaled[str(rk)] = maxi(1, int(round(float(raw_c[rk]) * hm)))
		var adj_c: Dictionary = AntRaceData.get_adjusted_cost(scaled, current_race_id, true)
		var c_str: String = _short_res_cost(adj_c)
		var b_name: String = GameConstants.get_room_name(rtype, current_race_id)
		btn.text = "%s T%d [%d/%d]" % [short_nm, ct, cnt, cap]
		btn.tooltip_text = "%s (%s) • Requires %s\n%s" % [full_nm, c_str, b_name, desc]

func set_tool(mode: int) -> void:
	active_tool = mode
	_refresh_tool_highlights()
	_rebuild_sub_bar()
	tool_changed.emit(mode)

func _refresh_tool_highlights() -> void:
	for k in _tool_buttons.keys():
		var b: Button = _tool_buttons[k] as Button
		if int(k) == active_tool:
			b.add_theme_stylebox_override("normal", _style(Color(0.76, 0.50, 0.18), Color(1.0, 0.84, 0.44), 2, 6))
		else:
			b.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.48, 0.36, 0.22), 1, 6))

func set_mine_depth(d: int) -> void:
	active_mine_depth = clampi(d, 1, GameConstants.MAX_MINE_DEPTH)
	if active_tool == GameConstants.ToolMode.MINE:
		_rebuild_sub_bar()

func _rebuild_sub_bar() -> void:
	for ch in _sub_bar.get_children():
		_sub_bar.remove_child(ch)
		ch.queue_free()
	_build_sub_btns.clear()
	_room_sub_btns.clear()

	if active_tool == GameConstants.ToolMode.MINE:
		var pat_defs: Array = [
			[GameConstants.MinePattern.BOX, "Box", "Excavate a straight rectangular volume downward"],
			[GameConstants.MinePattern.QUARRY, "Quarry", "Stepped terrace pit — shrinks inward each layer so ants can walk down"],
			[GameConstants.MinePattern.STAIRS, "Stairs", "Descending walkable staircase tunnel with 2-block headroom"],
		]
		for pd in pat_defs:
			var p_id: int = int(pd[0])
			var pb: Button = _make_btn(str(pd[1]), Vector2(78, 28))
			pb.tooltip_text = str(pd[2])
			if p_id == active_mine_pattern:
				pb.add_theme_stylebox_override("normal", _style(Color(0.76, 0.42, 0.14), Color(1.0, 0.78, 0.34), 2, 6))
			var cap_pid: int = p_id
			pb.pressed.connect(func() -> void:
				active_mine_pattern = cap_pid
				mine_pattern_changed.emit(cap_pid)
				_rebuild_sub_bar()
			)
			_sub_bar.add_child(pb)

		var sep: VSeparator = VSeparator.new()
		_sub_bar.add_child(sep)

		var depth_defs: Array = [
			[1, "1L"],
			[2, "2L"],
			[3, "3L"],
			[4, "4L"],
			[GameConstants.MAX_MINE_DEPTH, "Deep"],
		]
		for dd in depth_defs:
			var d_val: int = int(dd[0])
			var db: Button = _make_btn(str(dd[1]), Vector2(56, 28))
			db.tooltip_text = "Mine Depth: %d layer(s) down (Z / X keys)" % d_val
			if active_mine_depth == d_val:
				db.add_theme_stylebox_override("normal", _style(Color(0.68, 0.34, 0.12), Color(1.0, 0.84, 0.42), 2, 6))
			var cap_dv: int = d_val
			db.pressed.connect(func() -> void:
				active_mine_depth = cap_dv
				mine_depth_changed.emit(cap_dv)
				_rebuild_sub_bar()
			)
			_sub_bar.add_child(db)
		if active_mine_depth > 4 and active_mine_depth < GameConstants.MAX_MINE_DEPTH:
			var cur_lbl: Label = Label.new()
			cur_lbl.text = "(%dL)" % active_mine_depth
			cur_lbl.add_theme_font_size_override("font_size", 12)
			cur_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.42))
			_sub_bar.add_child(cur_lbl)
	elif active_tool == GameConstants.ToolMode.BUILD:
		for vt in GameConstants.BUILDABLE_TYPES:
			var info: Dictionary = GameConstants.VOXEL_INFO[vt]
			var adj: Dictionary = AntRaceData.get_adjusted_cost(info["cost"], current_race_id, false)
			var c_str: String = _cost_to_str(adj)
			var b: Button = _make_btn("%s (%s)" % [str(info["name"]), c_str], Vector2(132, 26))
			b.tooltip_text = "%s (%s)" % [str(info["name"]), _short_res_cost(adj)]
			if vt == active_build_type:
				b.add_theme_stylebox_override("normal", _style(Color(0.22, 0.56, 0.72), Color(0.55, 0.90, 1.0), 2, 6))
			var cap_vt: int = vt
			b.pressed.connect(func() -> void:
				active_build_type = cap_vt
				build_type_changed.emit(cap_vt)
				_rebuild_sub_bar()
			)
			_sub_bar.add_child(b)
			_build_sub_btns[vt] = b
	elif active_tool == GameConstants.ToolMode.ROOM:
		for rt in GameConstants.BUILDABLE_ROOMS:
			var rinfo: Dictionary = GameConstants.get_room_info_for_race(rt, current_race_id)
			var adj_r: Dictionary = AntRaceData.get_adjusted_cost(rinfo["cost"], current_race_id, true)
			var c_str_r: String = _cost_to_str(adj_r)
			var b2: Button = _make_btn("%s (%s)" % [str(rinfo["short"]), c_str_r], Vector2(104, 26))
			b2.tooltip_text = "%s (%s) — %s" % [str(rinfo.get("name", "Room")), _short_res_cost(adj_r), str(rinfo.get("desc", ""))]
			if rt == active_room_type:
				var col: Color = rinfo["color"] as Color
				b2.add_theme_stylebox_override("normal", _style(col.darkened(0.3), col.lightened(0.2), 2, 6))
			var cap_rt: int = rt
			b2.pressed.connect(func() -> void:
				active_room_type = cap_rt
				room_type_changed.emit(cap_rt)
				_rebuild_sub_bar()
			)
			_sub_bar.add_child(b2)
			_room_sub_btns[rt] = b2

func _cost_to_str(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k in cost.keys():
		var short_k: String = str(k).substr(0, 1).to_upper()
		parts.append("%d%s" % [int(cost[k]), short_k])
	return ",".join(parts)

func update_skills(unlocked: Dictionary) -> void:
	_unlocked_skills = unlocked.duplicate()
	_refresh_skill_btn()

func update_room_skills(unlocked_room: Dictionary) -> void:
	_unlocked_room_skills = unlocked_room.duplicate()
	_refresh_skill_btn()

func _refresh_skill_btn() -> void:
	if _skills_btn == null:
		return
	var total: int = SkillTreeData.SKILLS.size() + SkillTreeData.ROOM_SKILLS.size()
	var unlocked_cnt: int = 0
	var ready_cnt: int = 0
	for sid_k in SkillTreeData.SKILLS.keys():
		var sid: String = str(sid_k)
		if bool(_unlocked_skills.get(sid, false)):
			unlocked_cnt += 1
		elif SkillTreeData.is_prereq_met(sid, _unlocked_skills):
			var c: Dictionary = SkillTreeData.get_skill_cost(sid, current_race_id)
			if not c.is_empty() and _can_afford(c):
				ready_cnt += 1
	for rsid_k in SkillTreeData.ROOM_SKILLS.keys():
		var rsid: String = str(rsid_k)
		if bool(_unlocked_room_skills.get(rsid, false)):
			unlocked_cnt += 1
		elif SkillTreeData.is_room_prereq_met(rsid, _unlocked_room_skills):
			var rc: Dictionary = SkillTreeData.get_room_skill_cost(rsid, current_race_id)
			if not rc.is_empty() and _can_afford(rc):
				ready_cnt += 1
	if unlocked_cnt >= total:
		_skills_btn.text = "Skills MAX"
		_skills_btn.tooltip_text = "All %d colony & room skills unlocked! (T)" % total
		_skills_btn.add_theme_stylebox_override("normal", _style(Color(0.32, 0.24, 0.10), Color(0.95, 0.76, 0.28), 1, 6))
		_skills_btn.add_theme_color_override("font_color", Color(0.98, 0.84, 0.40))
	elif ready_cnt > 0:
		_skills_btn.text = "★ Skills %d/%d" % [unlocked_cnt, total]
		_skills_btn.tooltip_text = "%d colony/room skill(s) ready! Press T" % ready_cnt
		_skills_btn.add_theme_stylebox_override("normal", _style(Color(0.14, 0.48, 0.20), Color(0.42, 0.96, 0.48), 2, 6))
		_skills_btn.add_theme_stylebox_override("hover", _style(Color(0.20, 0.62, 0.28), Color(0.62, 1.0, 0.66), 2, 6))
		_skills_btn.add_theme_color_override("font_color", Color(0.96, 1.0, 0.94))
	else:
		_skills_btn.text = "Skills %d/%d" % [unlocked_cnt, total]
		_skills_btn.tooltip_text = "Open Colony & Room Skill Trees (T)"
		_skills_btn.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.48, 0.36, 0.22), 1, 6))
		_skills_btn.add_theme_stylebox_override("hover", _style(Color(0.30, 0.23, 0.16), Color(0.88, 0.66, 0.32), 1, 6))
		_skills_btn.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))

func update_resources(resources: Dictionary, caps: Dictionary) -> void:
	_current_resources = resources.duplicate()
	for rk in GameConstants.RES_KEYS:
		var val: int = int(floorf(float(resources.get(rk, 0.0))))
		var cap: int = maxi(1, int(caps.get(rk, 50)))
		var lbl: Label = _res_labels[rk] as Label
		var bar: ProgressBar = _res_bars[rk] as ProgressBar
		var full: bool = (val >= cap)
		lbl.text = "%s: %d/%d%s" % [str(GameConstants.RES_LABELS[rk]), val, cap, " !" if full else ""]
		lbl.add_theme_color_override("font_color", Color(1.0, 0.42, 0.34) if full else Color(0.95, 0.90, 0.82))
		bar.max_value = float(cap)
		bar.value = float(val)
	_refresh_upgrade_indicators()
	_refresh_skill_btn()

func update_population(pop: int, pop_cap: int, soldiers: int, soldier_cap: int, workers: int = -1, farmers: int = -1, brood: int = 0, hungry: int = 0, unit_a: int = 0, unit_a_cap: int = 0, unit_b: int = 0, unit_b_cap: int = 0) -> void:
	_unit_a_cnt = unit_a
	_unit_a_cap = unit_a_cap
	_unit_b_cnt = unit_b
	_unit_b_cap = unit_b_cap
	_refresh_extra_unit_btns()
	var brood_tag: String = " +%dB" % brood if brood > 0 else ""
	var starving_warn: bool = (hungry >= 3 and float(_current_resources.get("food", 0.0)) < 4.0)
	var warn_tag: String = " !" if starving_warn else ""
	if workers >= 0 and farmers >= 0:
		_pop_label.text = "Ants %d/%d%s (W%d F%d G%d/%d)%s" % [pop, pop_cap, brood_tag, workers, farmers, soldiers, soldier_cap, warn_tag]
	else:
		_pop_label.text = "Ants %d/%d%s • Guard %d/%d%s" % [pop, pop_cap, brood_tag, soldiers, soldier_cap, warn_tag]
	var h_str: String = " • %d hungry" % hungry if hungry > 0 else ""
	_pop_label.tooltip_text = "%d living ants + %d incubating brood / %d pop cap (%d/%d Guards)%s" % [pop, brood, pop_cap, soldiers, soldier_cap, h_str]
	_pop_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.34) if starving_warn else Color(0.96, 0.86, 0.64))

func update_clock(day_count: int, day_time: float) -> void:
	var phase: String = GameConstants.get_day_phase(day_time)
	var text_str: String = "Day %d • %s" % [day_count, phase]
	if text_str != _last_clock_str:
		_last_clock_str = text_str
		_clock_label.text = text_str

func update_fps(fps: int) -> void:
	if _fps_label != null:
		_fps_label.text = "%d FPS" % fps
		_fps_label.add_theme_color_override("font_color", Color(0.62, 0.90, 0.64) if fps >= 50 else (Color(0.98, 0.78, 0.34) if fps >= 30 else Color(0.98, 0.42, 0.34)))

func update_vram_telemetry(tel: Dictionary, show_hud: bool = true) -> void:
	if _vram_label == null:
		return
	_vram_label.visible = show_hud
	if not show_hud:
		return
	var used_mb: float = float(tel.get("vram_used_mb", 0.0))
	var budget_mb: int = int(tel.get("vram_budget_mb", 768))
	var dc: int = int(tel.get("draw_calls", 0))
	var pressure: float = float(tel.get("pressure", 0.0))
	var up_lbl: String = str(tel.get("upscaler", "Off"))
	var up_tag: String = " • %s" % up_lbl if up_lbl != "Off" else ""
	_vram_label.text = ("VRAM %.1f/%dM • %dDC%s" % [used_mb, budget_mb, dc, up_tag]) if dc > 0 else ("VRAM %.1f/%dM%s" % [used_mb, budget_mb, up_tag])
	var col: Color = Color(0.62, 0.90, 0.64) if pressure < 0.70 else (Color(0.98, 0.78, 0.34) if pressure < 0.92 else Color(0.98, 0.42, 0.34))
	_vram_label.add_theme_color_override("font_color", col)
	_vram_label.tooltip_text = "%s (%s)\nUpscaler: %s  •  Chunk VRAM: %.2f MB  •  Draws: %d  •  Decor Batches: %d  •  Evictions: %d" % [
		str(tel.get("adapter", "GPU")),
		str(tel.get("api", "Dummy")),
		up_lbl,
		float(tel.get("chunk_vram_bytes", 0)) / (1024.0 * 1024.0),
		dc,
		int(tel.get("decor_batches", 0)),
		int(tel.get("evictions", 0)),
	]

func update_slice(slice_y: int) -> void:
	var tag: String = "Surface" if slice_y >= GameConstants.SURFACE_Y + 2 else ("Nest" if slice_y == 5 else "Strata")
	_slice_label.text = "Layer Y=%d (%s)" % [slice_y, tag]
	_slice_bar.value = float(slice_y)

func update_chunks(active_count: int, built_count: int, total_count: int, render_dist: int, borders_on: bool) -> void:
	if _chunk_label != null:
		_chunk_label.text = "Chunks %d seen (R=%d ∞)" % [active_count, render_dist]
		_chunk_label.tooltip_text = "%d active • %d built / %d loaded chunks (R=%d)" % [active_count, built_count, total_count, render_dist]
	if _grid_btn != null:
		_grid_btn.add_theme_stylebox_override("normal", _style(Color(0.76, 0.50, 0.18) if borders_on else Color(0.20, 0.16, 0.12), Color(1.0, 0.84, 0.44) if borders_on else Color(0.48, 0.36, 0.22), 1, 6))

func update_diplomacy_summary(total: int, allies: int, wars: int, _truces: int) -> void:
	if _diplo_btn == null:
		return
	if wars > 0:
		_diplo_btn.text = "⚔ War (%d)" % wars
		_diplo_btn.tooltip_text = "%d hostile colony(ies) at war! Press G" % wars
		_diplo_btn.add_theme_stylebox_override("normal", _style(Color(0.48, 0.14, 0.14), Color(0.96, 0.36, 0.34), 2, 6))
		_diplo_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.88))
	elif allies > 0:
		_diplo_btn.text = "Diplo %d/%d" % [allies, total]
		_diplo_btn.tooltip_text = "%d ally(ies) among %d neighbors. Press G" % [allies, total]
		_diplo_btn.add_theme_stylebox_override("normal", _style(Color(0.14, 0.36, 0.22), Color(0.38, 0.88, 0.48), 1, 6))
		_diplo_btn.add_theme_color_override("font_color", Color(0.92, 1.0, 0.94))
	else:
		_diplo_btn.text = "Diplo (%d)" % total
		_diplo_btn.tooltip_text = "Open Diplomacy & Trade (G)"
		_diplo_btn.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.48, 0.36, 0.22), 1, 6))
		_diplo_btn.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))

func update_pause_speed(paused: bool, speed: float) -> void:
	_pause_btn.text = "Play" if paused else "Pause"
	if speed < 0.75:
		_speed_btn.text = "0.5x"
		_speed_btn.add_theme_stylebox_override("normal", _style(Color(0.16, 0.24, 0.34), Color(0.42, 0.68, 0.92), 1, 6))
	elif speed < 1.5:
		_speed_btn.text = "1x"
		_speed_btn.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), Color(0.48, 0.36, 0.22), 1, 6))
	elif speed < 2.5:
		_speed_btn.text = "2x"
		_speed_btn.add_theme_stylebox_override("normal", _style(Color(0.36, 0.26, 0.12), Color(0.92, 0.70, 0.30), 1, 6))
	else:
		_speed_btn.text = "3x"
		_speed_btn.add_theme_stylebox_override("normal", _style(Color(0.44, 0.20, 0.10), Color(0.98, 0.50, 0.22), 1, 6))

func update_milestones(milestones: Array[Dictionary]) -> void:
	for ch in _milestones_box.get_children():
		ch.queue_free()
	for m in milestones:
		var done: bool = bool(m.get("done", false))
		var l: Label = Label.new()
		l.text = ("%s %s" % ["✓" if done else "○", str(m["label"])])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 11)
		l.add_theme_color_override("font_color", Color(0.45, 0.92, 0.56) if done else Color(0.84, 0.78, 0.68))
		_milestones_box.add_child(l)

func add_log(msg: String) -> void:
	_log_entries.push_front(msg)
	while _log_entries.size() > 6:
		_log_entries.pop_back()
	for ch in _log_box.get_children():
		ch.queue_free()
	for entry in _log_entries:
		var l: Label = Label.new()
		l.text = "• " + entry
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 11)
		l.add_theme_color_override("font_color", Color(0.82, 0.76, 0.66))
		_log_box.add_child(l)
