class_name SkillTreeUI
extends CanvasLayer

signal skill_unlock_requested(skill_id: String)
signal closed()

var _count_label: Label
var _skill_btns: Dictionary = {} # skill_id -> Button
var _skill_title_lbls: Dictionary = {} # skill_id -> Label
var _skill_desc_lbls: Dictionary = {} # skill_id -> Label
var _skill_cost_lbls: Dictionary = {} # skill_id -> Label
var _connectors: Dictionary = {} # skill_id -> Label (arrow leading into skill_id)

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
	panel.custom_minimum_size = Vector2(960, 620)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.96), Color(0.72, 0.52, 0.24), 2, 12))
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 14)
	margin.add_child(root_vbox)

	# Header
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root_vbox.add_child(header)

	var title: Label = Label.new()
	title.text = "COLONY SKILL TREE"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	header.add_child(title)

	_count_label = Label.new()
	_count_label.text = "Unlocked 0/12"
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.78, 0.86, 0.72))
	header.add_child(_count_label)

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

	# 3 Branch Columns
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 18)
	root_vbox.add_child(cols)

	for branch in SkillTreeData.BRANCHES:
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

		var b_skills: Array[Dictionary] = SkillTreeData.get_branch_skills(bid)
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
				_connectors[sid] = arrow

			var btn: Button = Button.new()
			btn.custom_minimum_size = Vector2(0, 102)
			btn.focus_mode = Control.FOCUS_NONE
			var cap_sid: String = sid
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

			_skill_btns[sid] = btn
			_skill_title_lbls[sid] = t_lbl
			_skill_desc_lbls[sid] = d_lbl
			_skill_cost_lbls[sid] = c_lbl

func _short_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k in cost.keys():
		var ks: String = str(k)
		var tag: String = "F" if ks == "food" else ("So" if ks == "soil" else ("St" if ks == "stone" else ("L" if ks == "leaves" else ("M" if ks == "meat" else "R"))))
		parts.append("%d%s" % [int(cost[k]), tag])
	return ", ".join(parts)

func refresh(race_id: int, unlocked: Dictionary, resources: Dictionary) -> void:
	var total: int = SkillTreeData.SKILLS.size()
	var unlocked_cnt: int = 0
	for sid_k in _skill_btns.keys():
		var sid: String = str(sid_k)
		var btn: Button = _skill_btns[sid] as Button
		var t_lbl: Label = _skill_title_lbls[sid] as Label
		var d_lbl: Label = _skill_desc_lbls[sid] as Label
		var c_lbl: Label = _skill_cost_lbls[sid] as Label
		var cost: Dictionary = SkillTreeData.get_skill_cost(sid, race_id)
		var c_str: String = _short_cost(cost)
		var is_unlocked: bool = bool(unlocked.get(sid, false))
		var prereq_ok: bool = SkillTreeData.is_prereq_met(sid, unlocked)
		var affordable: bool = true
		for rk in cost.keys():
			if float(resources.get(rk, 0.0)) < float(cost[rk]):
				affordable = false
				break

		if _connectors.has(sid):
			var conn: Label = _connectors[sid] as Label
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

	if _count_label != null:
		_count_label.text = "Unlocked %d/%d" % [unlocked_cnt, total]
