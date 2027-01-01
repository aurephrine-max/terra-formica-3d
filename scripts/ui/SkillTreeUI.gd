class_name SkillTreeUI
extends CanvasLayer

signal skill_unlock_requested(skill_id: String)
signal room_skill_unlock_requested(skill_id: String)
signal closed()

var _active_tab: int = 0
var _tab_colony_btn: Button
var _tab_rooms_btn: Button
var _colony_cols: HBoxContainer
var _room_cols: HBoxContainer

var _count_label: Label
var _room_count_label: Label
var _skill_btns: Dictionary = {} # skill_id -> Button
var _skill_title_lbls: Dictionary = {} # skill_id -> Label
var _skill_desc_lbls: Dictionary = {} # skill_id -> Label
var _skill_cost_lbls: Dictionary = {} # skill_id -> Label
var _connectors: Dictionary = {} # skill_id -> Label

var _room_skill_btns: Dictionary = {} # skill_id -> Button
var _room_skill_title_lbls: Dictionary = {}
var _room_skill_desc_lbls: Dictionary = {}
var _room_skill_cost_lbls: Dictionary = {}
var _room_connectors: Dictionary = {}
var _room_branch_banners: Dictionary = {} # branch_id -> Label

func _ready() -> void:
	layer = 12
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
	backdrop.color = Color(0.04, 0.03, 0.03, 0.72)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(980, 660)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.96), Color(0.72, 0.52, 0.24), 2, 12))
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(root_vbox)

	# Header
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root_vbox.add_child(header)

	var title: Label = Label.new()
	title.text = "SKILL TREES"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	header.add_child(title)

	_count_label = Label.new()
	_count_label.text = "Unlocked 0/12"
	_count_label.add_theme_font_size_override("font_size", 13)
	_count_label.add_theme_color_override("font_color", Color(0.78, 0.86, 0.72))
	header.add_child(_count_label)

	_room_count_label = Label.new()
	_room_count_label.text = "Room Skills 0/12"
	_room_count_label.add_theme_font_size_override("font_size", 13)
	_room_count_label.add_theme_color_override("font_color", Color(0.94, 0.76, 0.56))
	header.add_child(_room_count_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var close_btn: Button = Button.new()
	close_btn.text = "Close (T / Esc)"
	close_btn.custom_minimum_size = Vector2(128, 34)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.add_theme_font_size_override("font_size", 13)
	close_btn.add_theme_color_override("font_color", Color(0.96, 0.90, 0.82))
	close_btn.add_theme_stylebox_override("normal", _style(Color(0.24, 0.16, 0.12), Color(0.68, 0.46, 0.24), 1, 6))
	close_btn.add_theme_stylebox_override("hover", _style(Color(0.36, 0.24, 0.16), Color(0.95, 0.72, 0.36), 1, 6))
	close_btn.pressed.connect(func() -> void: closed.emit())
	header.add_child(close_btn)

	# Tab Selector Row
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(tab_row)

	_tab_colony_btn = Button.new()
	_tab_colony_btn.text = "Colony Skills (12)"
	_tab_colony_btn.custom_minimum_size = Vector2(220, 34)
	_tab_colony_btn.focus_mode = Control.FOCUS_NONE
	_tab_colony_btn.add_theme_font_size_override("font_size", 13)
	_tab_colony_btn.pressed.connect(func() -> void: set_tab(0))
	tab_row.add_child(_tab_colony_btn)

	_tab_rooms_btn = Button.new()
	_tab_rooms_btn.text = "Room Skill Trees: Feeding • Nursery • Storage (12)"
	_tab_rooms_btn.custom_minimum_size = Vector2(390, 34)
	_tab_rooms_btn.focus_mode = Control.FOCUS_NONE
	_tab_rooms_btn.add_theme_font_size_override("font_size", 13)
	_tab_rooms_btn.pressed.connect(func() -> void: set_tab(1))
	tab_row.add_child(_tab_rooms_btn)

	# Colony Skills Container
	_colony_cols = _build_branch_columns(
		SkillTreeData.BRANCHES,
		false,
		_skill_btns,
		_skill_title_lbls,
		_skill_desc_lbls,
		_skill_cost_lbls,
		_connectors
	)
	root_vbox.add_child(_colony_cols)

	# Per-Room Skills Container
	_room_cols = _build_branch_columns(
		SkillTreeData.ROOM_BRANCHES,
		true,
		_room_skill_btns,
		_room_skill_title_lbls,
		_room_skill_desc_lbls,
		_room_skill_cost_lbls,
		_room_connectors
	)
	root_vbox.add_child(_room_cols)

	set_tab(0)

func _build_branch_columns(branches: Array[Dictionary], is_room: bool, btns: Dictionary, titles: Dictionary, descs: Dictionary, costs: Dictionary, conns: Dictionary) -> HBoxContainer:
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 18)

	for branch in branches:
		var bid: String = str(branch["id"])
		var bname: String = str(branch["name"])
		var bcol: Color = branch["color"] as Color

		var col_vbox: VBoxContainer = VBoxContainer.new()
		col_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_vbox.add_theme_constant_override("separation", 4)
		cols.add_child(col_vbox)

		var banner: PanelContainer = PanelContainer.new()
		banner.custom_minimum_size = Vector2(0, 34)
		banner.add_theme_stylebox_override("panel", _style(bcol.darkened(0.62), bcol, 2, 7))
		var blbl: Label = Label.new()
		blbl.text = bname
		blbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		blbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		blbl.add_theme_font_size_override("font_size", 14)
		blbl.add_theme_color_override("font_color", bcol.lightened(0.32))
		banner.add_child(blbl)
		col_vbox.add_child(banner)
		if is_room:
			_room_branch_banners[bid] = blbl

		var b_skills: Array[Dictionary] = SkillTreeData.get_room_branch_skills(bid) if is_room else SkillTreeData.get_branch_skills(bid)
		for i in range(b_skills.size()):
			var sd: Dictionary = b_skills[i]
			var sid: String = str(sd["id"])
			if i > 0:
				var arrow: Label = Label.new()
				arrow.text = "▼"
				arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				arrow.add_theme_font_size_override("font_size", 13)
				arrow.add_theme_color_override("font_color", Color(0.42, 0.40, 0.38))
				col_vbox.add_child(arrow)
				conns[sid] = arrow

			var btn: Button = Button.new()
			btn.custom_minimum_size = Vector2(0, 100)
			btn.focus_mode = Control.FOCUS_NONE
			var cap_sid: String = sid
			if is_room:
				btn.pressed.connect(func() -> void: room_skill_unlock_requested.emit(cap_sid))
			else:
				btn.pressed.connect(func() -> void: skill_unlock_requested.emit(cap_sid))
			col_vbox.add_child(btn)

			var inner: VBoxContainer = VBoxContainer.new()
			inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.set_anchors_preset(Control.PRESET_FULL_RECT)
			inner.offset_left = 12
			inner.offset_right = -12
			inner.offset_top = 8
			inner.offset_bottom = -8
			inner.add_theme_constant_override("separation", 3)
			btn.add_child(inner)

			var t_lbl: Label = Label.new()
			t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			t_lbl.add_theme_font_size_override("font_size", 14)
			t_lbl.text = "T%d • %s" % [int(sd["tier"]), str(sd["name"])]
			inner.add_child(t_lbl)

			var d_lbl: Label = Label.new()
			d_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
			d_lbl.add_theme_font_size_override("font_size", 11)
			d_lbl.text = str(sd["desc"])
			inner.add_child(d_lbl)

			var c_lbl: Label = Label.new()
			c_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			c_lbl.add_theme_font_size_override("font_size", 11)
			inner.add_child(c_lbl)

			btns[sid] = btn
			titles[sid] = t_lbl
			descs[sid] = d_lbl
			costs[sid] = c_lbl

	return cols

func set_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, 1)
	if _colony_cols != null:
		_colony_cols.visible = (_active_tab == 0)
	if _room_cols != null:
		_room_cols.visible = (_active_tab == 1)
	if _tab_colony_btn != null:
		var act_c: bool = (_active_tab == 0)
		_tab_colony_btn.add_theme_stylebox_override("normal", _style(Color(0.56, 0.36, 0.14) if act_c else Color(0.16, 0.13, 0.10), Color(0.98, 0.80, 0.36) if act_c else Color(0.42, 0.34, 0.24), 2 if act_c else 1, 7))
		_tab_colony_btn.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78) if act_c else Color(0.76, 0.70, 0.62))
	if _tab_rooms_btn != null:
		var act_r: bool = (_active_tab == 1)
		_tab_rooms_btn.add_theme_stylebox_override("normal", _style(Color(0.22, 0.44, 0.30) if act_r else Color(0.16, 0.13, 0.10), Color(0.46, 0.92, 0.58) if act_r else Color(0.42, 0.34, 0.24), 2 if act_r else 1, 7))
		_tab_rooms_btn.add_theme_color_override("font_color", Color(0.92, 1.0, 0.92) if act_r else Color(0.76, 0.70, 0.62))

func _short_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k in cost.keys():
		var ks: String = str(k)
		var tag: String = "F" if ks == "food" else ("So" if ks == "soil" else ("St" if ks == "stone" else ("L" if ks == "leaves" else ("M" if ks == "meat" else "R"))))
		parts.append("%d%s" % [int(cost[k]), tag])
	return ", ".join(parts)

func _refresh_group(race_id: int, unlocked: Dictionary, resources: Dictionary, is_room: bool, btns: Dictionary, titles: Dictionary, descs: Dictionary, costs: Dictionary, conns: Dictionary) -> int:
	var unlocked_cnt: int = 0
	for sid_k in btns.keys():
		var sid: String = str(sid_k)
		var btn: Button = btns[sid] as Button
		var t_lbl: Label = titles[sid] as Label
		var d_lbl: Label = descs[sid] as Label
		var c_lbl: Label = costs[sid] as Label
		var cost: Dictionary = SkillTreeData.get_room_skill_cost(sid, race_id) if is_room else SkillTreeData.get_skill_cost(sid, race_id)
		var c_str: String = _short_cost(cost)
		var is_unlocked: bool = bool(unlocked.get(sid, false))
		var prereq_ok: bool = SkillTreeData.is_room_prereq_met(sid, unlocked) if is_room else SkillTreeData.is_prereq_met(sid, unlocked)
		var affordable: bool = true
		for rk in cost.keys():
			if float(resources.get(rk, 0.0)) < float(cost[rk]):
				affordable = false
				break

		if conns.has(sid):
			var conn: Label = conns[sid] as Label
			conn.add_theme_color_override("font_color", Color(0.98, 0.80, 0.30) if prereq_ok else Color(0.38, 0.36, 0.34))

		if is_unlocked:
			unlocked_cnt += 1
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _style(Color(0.32, 0.24, 0.09), Color(0.96, 0.78, 0.28), 2, 8))
			btn.add_theme_stylebox_override("disabled", _style(Color(0.32, 0.24, 0.09), Color(0.96, 0.78, 0.28), 2, 8))
			t_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.40))
			d_lbl.add_theme_color_override("font_color", Color(0.95, 0.90, 0.76))
			c_lbl.text = "✓ UNLOCKED"
			c_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.36))
		elif prereq_ok and affordable:
			btn.disabled = false
			btn.add_theme_stylebox_override("normal", _style(Color(0.13, 0.42, 0.19), Color(0.42, 0.96, 0.48), 2, 8))
			btn.add_theme_stylebox_override("hover", _style(Color(0.19, 0.56, 0.26), Color(0.64, 1.0, 0.68), 2, 8))
			btn.add_theme_stylebox_override("pressed", _style(Color(0.10, 0.34, 0.16), Color(0.42, 0.96, 0.48), 2, 8))
			t_lbl.add_theme_color_override("font_color", Color(0.95, 1.0, 0.94))
			d_lbl.add_theme_color_override("font_color", Color(0.88, 0.96, 0.88))
			c_lbl.text = "✓ READY • %s" % c_str
			c_lbl.add_theme_color_override("font_color", Color(0.56, 1.0, 0.62))
		elif prereq_ok:
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _style(Color(0.17, 0.17, 0.20), Color(0.42, 0.40, 0.44), 1, 8))
			btn.add_theme_stylebox_override("disabled", _style(Color(0.17, 0.17, 0.20), Color(0.42, 0.40, 0.44), 1, 8))
			t_lbl.add_theme_color_override("font_color", Color(0.76, 0.74, 0.78))
			d_lbl.add_theme_color_override("font_color", Color(0.62, 0.60, 0.64))
			c_lbl.text = "Cost: %s" % c_str
			c_lbl.add_theme_color_override("font_color", Color(0.72, 0.68, 0.62))
		else:
			btn.disabled = true
			btn.add_theme_stylebox_override("normal", _style(Color(0.11, 0.11, 0.13), Color(0.26, 0.26, 0.28), 1, 8))
			btn.add_theme_stylebox_override("disabled", _style(Color(0.11, 0.11, 0.13), Color(0.26, 0.26, 0.28), 1, 8))
			t_lbl.add_theme_color_override("font_color", Color(0.48, 0.48, 0.52))
			d_lbl.add_theme_color_override("font_color", Color(0.40, 0.40, 0.44))
			c_lbl.text = "LOCKED • %s" % c_str
			c_lbl.add_theme_color_override("font_color", Color(0.46, 0.44, 0.46))
	return unlocked_cnt

func refresh(race_id: int, unlocked: Dictionary, resources: Dictionary, unlocked_room: Dictionary = {}) -> void:
	var feed_lbl: Label = _room_branch_banners.get("room_feed") as Label
	if feed_lbl != null:
		feed_lbl.text = "Feeding Room • %s" % GameConstants.get_room_name(GameConstants.RoomType.FUNGUS_GARDEN, race_id)

	var c_cnt: int = _refresh_group(race_id, unlocked, resources, false, _skill_btns, _skill_title_lbls, _skill_desc_lbls, _skill_cost_lbls, _connectors)
	var r_cnt: int = _refresh_group(race_id, unlocked_room, resources, true, _room_skill_btns, _room_skill_title_lbls, _room_skill_desc_lbls, _room_skill_cost_lbls, _room_connectors)

	if _count_label != null:
		_count_label.text = "Unlocked %d/%d" % [c_cnt, SkillTreeData.SKILLS.size()]
	if _room_count_label != null:
		_room_count_label.text = "Room Skills %d/%d" % [r_cnt, SkillTreeData.ROOM_SKILLS.size()]
