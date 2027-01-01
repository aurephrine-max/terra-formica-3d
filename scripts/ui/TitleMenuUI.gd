class_name TitleMenuUI
extends CanvasLayer

signal new_game_pressed()
signal continue_pressed(slot_id: String)
signal load_game_pressed()
signal settings_pressed()
signal quit_pressed()

var _continue_btn: Button
var _latest_slot: String = ""

func _ready() -> void:
	layer = 15
	_build_ui()

func _style(bg: Color, border: Color, bw: int = 2, rad: int = 10) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(rad)
	return sb

func _make_btn(txt: String, accent: Color, min_sz: Vector2 = Vector2(300, 48)) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
	b.add_theme_stylebox_override("normal", _style(Color(0.16, 0.12, 0.09, 0.95), accent.darkened(0.25), 2, 10))
	b.add_theme_stylebox_override("hover", _style(Color(0.26, 0.19, 0.13, 1.0), accent, 2, 10))
	b.add_theme_stylebox_override("pressed", _style(Color(0.32, 0.22, 0.14, 1.0), accent.lightened(0.2), 2, 10))
	b.add_theme_stylebox_override("disabled", _style(Color(0.12, 0.11, 0.11, 0.80), Color(0.28, 0.26, 0.24), 1, 10))
	b.add_theme_color_override("font_disabled_color", Color(0.52, 0.50, 0.48))
	return b

func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.02, 0.48)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 0)
	card.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.92), Color(0.76, 0.56, 0.26), 2, 16))
	center.add_child(card)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 34)
	card.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title: Label = Label.new()
	title.text = "TERRA FORMICA 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.34))
	vbox.add_child(title)

	var sub: Label = Label.new()
	sub.text = "3D Polygon-Voxel Ant Colony Simulation"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.add_theme_color_override("font_color", Color(0.84, 0.78, 0.68))
	vbox.add_child(sub)

	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	vbox.add_child(gap)

	_continue_btn = _make_btn("Continue", Color(0.42, 0.92, 0.52), Vector2(0, 50))
	_continue_btn.disabled = true
	_continue_btn.visible = false
	_continue_btn.pressed.connect(func() -> void:
		if _latest_slot != "":
			continue_pressed.emit(_latest_slot)
	)
	vbox.add_child(_continue_btn)

	var new_btn: Button = _make_btn("New Game", Color(0.98, 0.74, 0.24), Vector2(0, 52))
	new_btn.add_theme_stylebox_override("normal", _style(Color(0.56, 0.38, 0.12, 0.98), Color(1.0, 0.84, 0.44), 2, 10))
	new_btn.add_theme_stylebox_override("hover", _style(Color(0.72, 0.48, 0.16, 1.0), Color(1.0, 0.92, 0.62), 2, 10))
	new_btn.pressed.connect(func() -> void: new_game_pressed.emit())
	vbox.add_child(new_btn)

	var load_btn: Button = _make_btn("Game Saves", Color(0.46, 0.74, 0.96), Vector2(0, 48))
	load_btn.pressed.connect(func() -> void: load_game_pressed.emit())
	vbox.add_child(load_btn)

	var settings_btn: Button = _make_btn("Settings", Color(0.82, 0.68, 0.48), Vector2(0, 48))
	settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	vbox.add_child(settings_btn)

	var quit_btn: Button = _make_btn("Quit", Color(0.76, 0.36, 0.32), Vector2(0, 44))
	quit_btn.pressed.connect(func() -> void: quit_pressed.emit())
	vbox.add_child(quit_btn)

func refresh_continue_button(saves: Array[Dictionary]) -> void:
	_latest_slot = ""
	var best_time: String = ""
	var best_meta: Dictionary = {}
	for s in saves:
		if not bool(s.get("exists", false)):
			continue
		var ts: String = str(s.get("saved_at", ""))
		if _latest_slot == "" or ts >= best_time:
			best_time = ts
			_latest_slot = str(s.get("slot_id", ""))
			best_meta = s
	if _continue_btn == null:
		return
	if _latest_slot != "":
		var rname: String = str(best_meta.get("race_name", "Colony"))
		var day_n: int = int(best_meta.get("day_count", 1))
		var m_tag: String = " • Auto" if int(best_meta.get("game_mode", 0)) == GameConstants.GameMode.AUTONOMOUS else ""
		_continue_btn.text = "Continue (%s • Day %d%s)" % [rname, day_n, m_tag]
		_continue_btn.disabled = false
		_continue_btn.visible = true
	else:
		_continue_btn.disabled = true
		_continue_btn.visible = false
