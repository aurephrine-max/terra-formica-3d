class_name SaveLoadUI
extends CanvasLayer

signal save_requested(slot_id: String)
signal load_requested(slot_id: String)
signal delete_requested(slot_id: String)
signal closed()

var _title_lbl: Label
var _slots_box: VBoxContainer
var _allow_save: bool = false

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
	panel.custom_minimum_size = Vector2(680, 460)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.96), Color(0.72, 0.52, 0.24), 2, 12))
	center.add_child(panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(m)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	m.add_child(vbox)

	var head: HBoxContainer = HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.text = "GAME SAVES"
	_title_lbl.add_theme_font_size_override("font_size", 22)
	_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	head.add_child(_title_lbl)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)

	var close_btn: Button = _btn("Close", Vector2(96, 32), Color(0.56, 0.40, 0.22))
	close_btn.pressed.connect(func() -> void:
		visible = false
		closed.emit()
	)
	head.add_child(close_btn)
	vbox.add_child(head)

	vbox.add_child(HSeparator.new())

	_slots_box = VBoxContainer.new()
	_slots_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_slots_box.add_theme_constant_override("separation", 10)
	vbox.add_child(_slots_box)

func _btn(txt: String, sz: Vector2, border: Color) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.custom_minimum_size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
	b.add_theme_stylebox_override("normal", _style(Color(0.20, 0.16, 0.12), border, 1, 6))
	b.add_theme_stylebox_override("hover", _style(Color(0.30, 0.23, 0.16), border.lightened(0.25), 2, 6))
	b.add_theme_stylebox_override("disabled", _style(Color(0.14, 0.14, 0.16), Color(0.28, 0.28, 0.30), 1, 6))
	b.add_theme_color_override("font_disabled_color", Color(0.48, 0.48, 0.52))
	return b

func open_menu(allow_save: bool, saves: Array[Dictionary]) -> void:
	_allow_save = allow_save
	if _title_lbl != null:
		_title_lbl.text = "SAVE / LOAD GAME" if allow_save else "LOAD SAVED COLONY"
	refresh(saves)
	visible = true

func refresh(saves: Array[Dictionary]) -> void:
	if _slots_box == null:
		return
	for ch in _slots_box.get_children():
		ch.queue_free()

	for s in saves:
		var sid: String = str(s.get("slot_id", ""))
		var exists: bool = bool(s.get("exists", false))
		var label_title: String = "Auto-Save" if sid == "autosave" else sid.replace("_", " ").capitalize()

		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", _style(Color(0.14, 0.11, 0.09, 0.95) if exists else Color(0.11, 0.10, 0.09, 0.72), Color(0.62, 0.46, 0.24) if exists else Color(0.30, 0.26, 0.22), 1, 8))
		var cm: MarginContainer = MarginContainer.new()
		cm.add_theme_constant_override("margin_left", 16)
		cm.add_theme_constant_override("margin_right", 16)
		cm.add_theme_constant_override("margin_top", 10)
		cm.add_theme_constant_override("margin_bottom", 10)
		card.add_child(cm)

		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		cm.add_child(row)

		var info_v: VBoxContainer = VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_l: Label = Label.new()
		name_l.text = label_title
		name_l.add_theme_font_size_override("font_size", 15)
		name_l.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44) if exists else Color(0.64, 0.60, 0.56))
		info_v.add_child(name_l)

		var detail_l: Label = Label.new()
		if exists:
			var rname: String = str(s.get("race_name", "Ants"))
			var m_str: String = "Autonomous" if int(s.get("game_mode", 0)) == GameConstants.GameMode.AUTONOMOUS else "Play"
			detail_l.text = "%s • %s • Day %d • %d Ants • QLv %d • %s" % [rname, m_str, int(s.get("day_count", 1)), int(s.get("pop", 0)), int(s.get("queen_level", 1)), str(s.get("saved_at", ""))]
			detail_l.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
		else:
			detail_l.text = "Empty Slot"
			detail_l.add_theme_color_override("font_color", Color(0.50, 0.48, 0.46))
		detail_l.add_theme_font_size_override("font_size", 12)
		info_v.add_child(detail_l)
		row.add_child(info_v)

		if _allow_save and sid != "autosave":
			var sb: Button = _btn("Save", Vector2(72, 34), Color(0.42, 0.86, 0.48))
			var cap_s: String = sid
			sb.pressed.connect(func() -> void: save_requested.emit(cap_s))
			row.add_child(sb)

		var lb: Button = _btn("Load", Vector2(72, 34), Color(0.46, 0.74, 0.96))
		lb.disabled = not exists
		var cap_l: String = sid
		lb.pressed.connect(func() -> void: load_requested.emit(cap_l))
		row.add_child(lb)

		var db: Button = _btn("Delete", Vector2(72, 34), Color(0.82, 0.32, 0.28))
		db.disabled = not exists
		var cap_d: String = sid
		db.pressed.connect(func() -> void: delete_requested.emit(cap_d))
		row.add_child(db)

		_slots_box.add_child(card)
