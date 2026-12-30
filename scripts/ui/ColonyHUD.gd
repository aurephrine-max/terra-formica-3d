class_name ColonyHUD
extends CanvasLayer

signal tool_changed(mode: int)
signal build_type_changed(voxel_type: int)
signal room_type_changed(room_type: int)
signal slice_up_pressed()
signal slice_down_pressed()
signal slice_surface_pressed()
signal slice_nest_pressed()
signal hatch_requested(caste: int)
signal auto_hatch_toggled(enabled: bool)
signal pause_toggled()
signal speed_toggled()
signal new_colony_pressed()
signal render_dist_changed(delta: int)
signal chunk_borders_toggled()

var _race_badge: Label
var _res_labels: Dictionary = {}
var _res_bars: Dictionary = {}
var _pop_label: Label
var _clock_label: Label
var _fps_label: Label
var _last_clock_str: String = ""
var _slice_label: Label
var _slice_bar: ProgressBar
var _chunk_label: Label
var _grid_btn: Button
var _pause_btn: Button
var _speed_btn: Button
var _spec_btn: Button
var _soldier_btn: Button
var _auto_hatch_chk: CheckButton

var _tool_buttons: Dictionary = {}
var _sub_bar: HBoxContainer
var _build_sub_btns: Dictionary = {}
var _room_sub_btns: Dictionary = {}

var _milestones_box: VBoxContainer
var _log_box: VBoxContainer
var _log_entries: Array[String] = []
var _status_hint: Label

var active_tool: int = GameConstants.ToolMode.MINE
var active_build_type: int = GameConstants.VoxelType.BUILT_CLAY
var active_room_type: int = GameConstants.RoomType.FOOD_STORAGE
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
	# 1. Top Resource Bar
	var top_panel: PanelContainer = PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_left = 12
	top_panel.offset_right = -12
	top_panel.offset_top = 10
	top_panel.custom_minimum_size = Vector2(0, 56)
	top_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.90), Color(0.56, 0.40, 0.20), 1, 10))
	add_child(top_panel)

	var top_hbox: HBoxContainer = HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 12)
	var top_m: MarginContainer = MarginContainer.new()
	top_m.add_theme_constant_override("margin_left", 14)
	top_m.add_theme_constant_override("margin_right", 14)
	top_m.add_theme_constant_override("margin_top", 6)
	top_m.add_theme_constant_override("margin_bottom", 6)
	top_m.add_child(top_hbox)
	top_panel.add_child(top_m)

	_race_badge = Label.new()
	_race_badge.text = "Ant Colony"
	_race_badge.custom_minimum_size = Vector2(142, 0)
	_race_badge.add_theme_font_size_override("font_size", 15)
	_race_badge.add_theme_color_override("font_color", Color(0.98, 0.78, 0.36))
	top_hbox.add_child(_race_badge)

	for rk in GameConstants.RES_KEYS:
		var box: VBoxContainer = VBoxContainer.new()
		box.custom_minimum_size = Vector2(108, 0)
		box.add_theme_constant_override("separation", 2)
		var lbl: Label = Label.new()
		lbl.text = "%s: 0/0" % str(GameConstants.RES_LABELS[rk])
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

		top_hbox.add_child(box)
		_res_labels[rk] = lbl
		_res_bars[rk] = bar

	_pop_label = Label.new()
	_pop_label.text = "Ants 7/8"
	_pop_label.custom_minimum_size = Vector2(126, 0)
	_pop_label.add_theme_font_size_override("font_size", 13)
	_pop_label.add_theme_color_override("font_color", Color(0.96, 0.86, 0.64))
	top_hbox.add_child(_pop_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	_clock_label = Label.new()
	_clock_label.text = "Day 1 • Day"
	_clock_label.add_theme_font_size_override("font_size", 13)
	_clock_label.add_theme_color_override("font_color", Color(0.88, 0.84, 0.72))
	top_hbox.add_child(_clock_label)

	_fps_label = Label.new()
	_fps_label.text = "60 FPS"
	_fps_label.custom_minimum_size = Vector2(56, 0)
	_fps_label.add_theme_font_size_override("font_size", 12)
	_fps_label.add_theme_color_override("font_color", Color(0.62, 0.90, 0.64))
	top_hbox.add_child(_fps_label)

	_pause_btn = _make_btn("Pause", Vector2(68, 32))
	_pause_btn.pressed.connect(func() -> void: pause_toggled.emit())
	top_hbox.add_child(_pause_btn)

	_speed_btn = _make_btn("1x", Vector2(46, 32))
	_speed_btn.pressed.connect(func() -> void: speed_toggled.emit())
	top_hbox.add_child(_speed_btn)

	var new_btn: Button = _make_btn("Race", Vector2(64, 32))
	new_btn.pressed.connect(func() -> void: new_colony_pressed.emit())
	top_hbox.add_child(new_btn)

	# 2. Right Sidebar (Depth Slice + Hatching + Milestones + Feed)
	var right_panel: PanelContainer = PanelContainer.new()
	right_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right_panel.offset_left = -268
	right_panel.offset_right = -12
	right_panel.offset_top = 76
	right_panel.offset_bottom = -92
	right_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.88), Color(0.52, 0.36, 0.18), 1, 10))
	add_child(right_panel)

	var r_margin: MarginContainer = MarginContainer.new()
	r_margin.add_theme_constant_override("margin_left", 12)
	r_margin.add_theme_constant_override("margin_right", 12)
	r_margin.add_theme_constant_override("margin_top", 10)
	r_margin.add_theme_constant_override("margin_bottom", 10)
	right_panel.add_child(r_margin)

	var r_vbox: VBoxContainer = VBoxContainer.new()
	r_vbox.add_theme_constant_override("separation", 10)
	r_margin.add_child(r_vbox)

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

	# Hatching Section
	r_vbox.add_child(_sec_header("COLONY HATCHERY"))
	var w_btn: Button = _make_btn("Hatch Worker (10 Food)", Vector2(0, 30))
	w_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.WORKER))
	r_vbox.add_child(w_btn)

	_spec_btn = _make_btn("Hatch Specialist (16F, 2R)", Vector2(0, 30))
	_spec_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.SPECIALIST))
	r_vbox.add_child(_spec_btn)

	_soldier_btn = _make_btn("Hatch Soldier (18 Food)", Vector2(0, 30))
	_soldier_btn.pressed.connect(func() -> void: hatch_requested.emit(GameConstants.AntCaste.SOLDIER))
	r_vbox.add_child(_soldier_btn)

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
	var bottom_wrap: VBoxContainer = VBoxContainer.new()
	bottom_wrap.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_wrap.offset_left = 12
	bottom_wrap.offset_right = -12
	bottom_wrap.offset_top = -84
	bottom_wrap.offset_bottom = -8
	bottom_wrap.add_theme_constant_override("separation", 6)
	add_child(bottom_wrap)

	_sub_bar = HBoxContainer.new()
	_sub_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_sub_bar.add_theme_constant_override("separation", 6)
	bottom_wrap.add_child(_sub_bar)

	var dock_panel: PanelContainer = PanelContainer.new()
	dock_panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.92), Color(0.56, 0.40, 0.20), 1, 10))
	bottom_wrap.add_child(dock_panel)

	var dock_m: MarginContainer = MarginContainer.new()
	dock_m.add_theme_constant_override("margin_left", 14)
	dock_m.add_theme_constant_override("margin_right", 14)
	dock_m.add_theme_constant_override("margin_top", 6)
	dock_m.add_theme_constant_override("margin_bottom", 6)
	dock_panel.add_child(dock_m)

	var dock_row: HBoxContainer = HBoxContainer.new()
	dock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dock_row.add_theme_constant_override("separation", 10)
	dock_m.add_child(dock_row)

	var tool_defs: Array = [
		[GameConstants.ToolMode.MINE, "1 • Mine"],
		[GameConstants.ToolMode.BUILD, "2 • Build"],
		[GameConstants.ToolMode.ROOM, "3 • Rooms"],
		[GameConstants.ToolMode.CLEAR, "4 • Clear"],
		[GameConstants.ToolMode.RALLY, "5 • Rally"],
	]
	for td in tool_defs:
		var t_id: int = int(td[0])
		var btn: Button = _make_btn(str(td[1]), Vector2(118, 36))
		btn.pressed.connect(func() -> void: set_tool(t_id))
		dock_row.add_child(btn)
		_tool_buttons[t_id] = btn

	_status_hint = Label.new()
	_status_hint.text = "WASD Pan • R-Drag Orbit • Scroll Zoom • L-Drag Designate"
	_status_hint.add_theme_font_size_override("font_size", 12)
	_status_hint.add_theme_color_override("font_color", Color(0.78, 0.72, 0.62))
	dock_row.add_child(_status_hint)

	_rebuild_sub_bar()
	_refresh_tool_highlights()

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
	_spec_btn.text = "Hatch %s (16F, 2R)" % str(r["specialist_name"])
	var sc_cost: int = maxi(8, int(round(18.0 * float(r.get("soldier_cost_mult", 1.0)))))
	_soldier_btn.text = "Hatch Soldier (%d Food)" % sc_cost
	_rebuild_sub_bar()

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

func _rebuild_sub_bar() -> void:
	for ch in _sub_bar.get_children():
		ch.queue_free()
	_build_sub_btns.clear()
	_room_sub_btns.clear()

	if active_tool == GameConstants.ToolMode.BUILD:
		for vt in GameConstants.BUILDABLE_TYPES:
			var info: Dictionary = GameConstants.VOXEL_INFO[vt]
			var adj: Dictionary = AntRaceData.get_adjusted_cost(info["cost"], current_race_id)
			var c_str: String = _cost_to_str(adj)
			var b: Button = _make_btn("%s (%s)" % [str(info["name"]), c_str], Vector2(150, 28))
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
			var rinfo: Dictionary = GameConstants.ROOM_INFO[rt]
			var adj_r: Dictionary = AntRaceData.get_adjusted_cost(rinfo["cost"], current_race_id)
			var c_str_r: String = _cost_to_str(adj_r)
			var b2: Button = _make_btn("%s (%s)" % [str(rinfo["short"]), c_str_r], Vector2(142, 28))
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

func update_resources(resources: Dictionary, caps: Dictionary) -> void:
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

func update_population(pop: int, pop_cap: int, soldiers: int, soldier_cap: int) -> void:
	_pop_label.text = "Ants %d/%d • Guard %d/%d" % [pop, pop_cap, soldiers, soldier_cap]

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

func update_slice(slice_y: int) -> void:
	var tag: String = "Surface" if slice_y >= GameConstants.SURFACE_Y + 2 else ("Nest" if slice_y == 5 else "Strata")
	_slice_label.text = "Layer Y=%d (%s)" % [slice_y, tag]
	_slice_bar.value = float(slice_y)

func update_chunks(active_count: int, built_count: int, total_count: int, render_dist: int, borders_on: bool) -> void:
	if _chunk_label != null:
		_chunk_label.text = "Chunks %d/%d (Built %d • R=%d)" % [active_count, total_count, built_count, render_dist]
	if _grid_btn != null:
		_grid_btn.add_theme_stylebox_override("normal", _style(Color(0.76, 0.50, 0.18) if borders_on else Color(0.20, 0.16, 0.12), Color(1.0, 0.84, 0.44) if borders_on else Color(0.48, 0.36, 0.22), 1, 6))

func update_pause_speed(paused: bool, speed: float) -> void:
	_pause_btn.text = "Play" if paused else "Pause"
	_speed_btn.text = "2x" if speed > 1.5 else "1x"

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
