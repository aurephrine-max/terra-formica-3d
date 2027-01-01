class_name DiplomacyUI
extends CanvasLayer

signal closed()
signal locate_mound_requested(cell: Vector3i)
signal rally_mound_requested(cell: Vector3i)

var rival_mgr: RivalColonyManager = null
var colony: ColonyManager = null

var _header_stats: Label
var _add_friend_btn: Button
var _add_foe_btn: Button
var _cards_box: VBoxContainer
var _custom_give: Dictionary = {} # rid -> String
var _custom_get: Dictionary = {} # rid -> String
var _custom_qty: Dictionary = {} # rid -> int

func _ready() -> void:
	layer = 13
	_build_ui()

func _style(bg: Color, border: Color, bw: int = 1, rad: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(rad)
	return sb

func _make_btn(txt: String, min_w: float = 0.0, bg: Color = Color(0.20, 0.16, 0.12), border: Color = Color(0.54, 0.40, 0.24)) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(min_w, 28)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color(0.95, 0.92, 0.84))
	b.add_theme_stylebox_override("normal", _style(bg, border, 1, 6))
	b.add_theme_stylebox_override("hover", _style(bg.lightened(0.16), border.lightened(0.2), 1, 6))
	b.add_theme_stylebox_override("disabled", _style(Color(0.13, 0.12, 0.11), Color(0.28, 0.26, 0.24), 1, 6))
	b.add_theme_color_override("font_disabled_color", Color(0.46, 0.44, 0.40))
	return b

func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.02, 0.02, 0.68)
	add_child(backdrop)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(cc)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(920, 610)
	panel.add_theme_stylebox_override("panel", _style(Color(0.09, 0.07, 0.06, 0.97), Color(0.72, 0.52, 0.24), 2, 12))
	cc.add_child(panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 20)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(m)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	m.add_child(vb)

	# Header
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vb.add_child(header)

	var title: Label = Label.new()
	title.text = "DIPLOMACY & TRADE"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	header.add_child(title)

	_header_stats = Label.new()
	_header_stats.text = "0/5 Colonies"
	_header_stats.add_theme_font_size_override("font_size", 13)
	_header_stats.add_theme_color_override("font_color", Color(0.84, 0.78, 0.68))
	header.add_child(_header_stats)

	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)

	_add_friend_btn = _make_btn("+ Add Friend", 108.0, Color(0.14, 0.38, 0.22), Color(0.36, 0.84, 0.48))
	_add_friend_btn.pressed.connect(func() -> void:
		if rival_mgr != null:
			rival_mgr.add_rival_colony(GameConstants.DiplomaticStance.ALLY)
			refresh()
	)
	header.add_child(_add_friend_btn)

	_add_foe_btn = _make_btn("+ Add Foe", 96.0, Color(0.42, 0.14, 0.14), Color(0.90, 0.34, 0.32))
	_add_foe_btn.pressed.connect(func() -> void:
		if rival_mgr != null:
			rival_mgr.add_rival_colony(GameConstants.DiplomaticStance.WAR)
			refresh()
	)
	header.add_child(_add_foe_btn)

	var close_btn: Button = _make_btn("Close (G)", 86.0)
	close_btn.pressed.connect(func() -> void: closed.emit())
	header.add_child(close_btn)

	var sub: Label = Label.new()
	sub.text = "Infinite world neighbors (up to 5 Friends or Foes). Declare War, sign timed Truces, form Alliances (+25% trade payout), or trade resources via live caravans."
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.76, 0.70, 0.60))
	vb.add_child(sub)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_cards_box = VBoxContainer.new()
	_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_cards_box)

func setup(p_rival_mgr: RivalColonyManager, p_colony: ColonyManager) -> void:
	rival_mgr = p_rival_mgr
	colony = p_colony

func _cycle_key(cur: String) -> String:
	var idx: int = GameConstants.RES_KEYS.find(cur)
	if idx < 0:
		return GameConstants.RES_KEYS[0]
	return GameConstants.RES_KEYS[(idx + 1) % GameConstants.RES_KEYS.size()]

func refresh() -> void:
	if _cards_box == null or rival_mgr == null:
		return
	for ch in _cards_box.get_children():
		ch.queue_free()

	var sum: Dictionary = rival_mgr.get_diplomacy_summary()
	_header_stats.text = "%d/%d Colonies  •  %d Friend  •  %d Truce  •  %d Foe" % [
		int(sum["total"]),
		GameConstants.MAX_RIVAL_COLONIES,
		int(sum["allies"]),
		int(sum["truces"]),
		int(sum["wars"]),
	]
	var can_add: bool = int(sum["total"]) < GameConstants.MAX_RIVAL_COLONIES
	_add_friend_btn.disabled = not can_add
	_add_foe_btn.disabled = not can_add

	if rival_mgr.rivals.is_empty():
		var empty_lbl: Label = Label.new()
		empty_lbl.text = "No neighboring colonies yet. Click '+ Add Friend' or '+ Add Foe' above to discover colonies across the infinite world!"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_color_override("font_color", Color(0.75, 0.70, 0.62))
		_cards_box.add_child(empty_lbl)
		return

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var any_war: bool = int(sum["wars"]) > 0

	for r in rival_mgr.rivals:
		var rid: int = int(r["id"])
		var race_id: int = int(r["race_id"])
		var st: int = int(r["stance"])
		var rel: int = int(round(float(r["relation"])))
		var mc: Vector3i = r["mound_cell"] as Vector3i
		var dist_m: int = int(round(Vector2(float(mc.x - ent.x), float(mc.z - ent.z)).length()))
		var st_col: Color = GameConstants.STANCE_COLORS.get(st, Color.WHITE) as Color
		var race_info: Dictionary = AntRaceData.get_race(race_id)

		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", _style(Color(0.13, 0.11, 0.09, 0.96), st_col.darkened(0.25), 2, 10))
		_cards_box.add_child(card)

		var cm: MarginContainer = MarginContainer.new()
		cm.add_theme_constant_override("margin_left", 14)
		cm.add_theme_constant_override("margin_right", 14)
		cm.add_theme_constant_override("margin_top", 10)
		cm.add_theme_constant_override("margin_bottom", 10)
		card.add_child(cm)

		var cvb: VBoxContainer = VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 7)
		cm.add_child(cvb)

		# Top info row
		var top_r: HBoxContainer = HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 10)
		cvb.add_child(top_r)

		var sw: ColorRect = ColorRect.new()
		sw.custom_minimum_size = Vector2(14, 14)
		sw.color = race_info.get("secondary_color", Color.WHITE) as Color
		top_r.add_child(sw)

		var nm_lbl: Label = Label.new()
		nm_lbl.text = "%s (%s)" % [str(r["name"]), str(race_info.get("short_name", "Ants"))]
		nm_lbl.add_theme_font_size_override("font_size", 15)
		nm_lbl.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
		top_r.add_child(nm_lbl)

		var st_txt: String = str(GameConstants.STANCE_NAMES.get(st, "Neutral"))
		if st == GameConstants.DiplomaticStance.TRUCE:
			st_txt += " (%ds)" % int(ceilf(float(r["truce_timer"])))
		var st_lbl: Label = Label.new()
		st_lbl.text = "[%s]" % st_txt
		st_lbl.add_theme_font_size_override("font_size", 13)
		st_lbl.add_theme_color_override("font_color", st_col)
		top_r.add_child(st_lbl)

		var sp2: Control = Control.new()
		sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_r.add_child(sp2)

		var meta_lbl: Label = Label.new()
		meta_lbl.text = "Rel %+d  •  HP %d/%d  •  %dm (%d,%d)" % [rel, int(r["mound_hp"]), int(r["max_mound_hp"]), dist_m, mc.x, mc.z]
		meta_lbl.add_theme_font_size_override("font_size", 12)
		meta_lbl.add_theme_color_override("font_color", Color(0.80, 0.75, 0.66))
		top_r.add_child(meta_lbl)

		var cap_mc: Vector3i = mc
		var loc_btn: Button = _make_btn("Locate", 64.0)
		loc_btn.pressed.connect(func() -> void: locate_mound_requested.emit(cap_mc))
		top_r.add_child(loc_btn)

		# Diplomacy actions row
		var act_r: HBoxContainer = HBoxContainer.new()
		act_r.add_theme_constant_override("separation", 6)
		cvb.add_child(act_r)

		if st == GameConstants.DiplomaticStance.WAR:
			var t_cost: Dictionary = rival_mgr.get_truce_cost(rid)
			var t_lbl: String = "Offer Truce (Free)" if t_cost.is_empty() else "Offer Truce (%dF,%dR)" % [int(t_cost.get("food", 0)), int(t_cost.get("resin", 0))]
			var t_ok: bool = t_cost.is_empty() or (colony != null and colony.can_afford(t_cost))
			var tb: Button = _make_btn(t_lbl, 140.0, Color(0.14, 0.36, 0.44), Color(0.36, 0.82, 0.94))
			tb.disabled = not t_ok
			tb.pressed.connect(func() -> void:
				rival_mgr.offer_truce(rid)
				refresh()
			)
			act_r.add_child(tb)

			var rb: Button = _make_btn("Rally Attack", 104.0, Color(0.46, 0.14, 0.14), Color(0.94, 0.34, 0.30))
			rb.pressed.connect(func() -> void:
				rally_mound_requested.emit(cap_mc)
			)
			act_r.add_child(rb)
		else:
			var wb: Button = _make_btn("Declare War", 98.0, Color(0.42, 0.14, 0.14), Color(0.88, 0.30, 0.28))
			wb.pressed.connect(func() -> void:
				rival_mgr.declare_war(rid)
				refresh()
			)
			act_r.add_child(wb)

			if st == GameConstants.DiplomaticStance.ALLY:
				var ab_cd: float = float(r.get("aid_cooldown", 0.0))
				var aid_txt: String = "Request Aid" if ab_cd <= 0.0 else "Aid (%ds)" % int(ceilf(ab_cd))
				var aid_b: Button = _make_btn(aid_txt, 102.0, Color(0.14, 0.40, 0.22), Color(0.38, 0.88, 0.48))
				aid_b.disabled = (ab_cd > 0.0 or not any_war)
				aid_b.pressed.connect(func() -> void:
					rival_mgr.request_ally_aid(rid)
					refresh()
				)
				act_r.add_child(aid_b)

				var brk_b: Button = _make_btn("End Ally", 78.0)
				brk_b.pressed.connect(func() -> void:
					rival_mgr.break_alliance(rid)
					refresh()
				)
				act_r.add_child(brk_b)
			else:
				var al_b: Button = _make_btn("Form Alliance (45+ rel)", 148.0, Color(0.14, 0.38, 0.22), Color(0.38, 0.88, 0.48))
				al_b.disabled = (float(r["relation"]) < 45.0)
				al_b.pressed.connect(func() -> void:
					rival_mgr.form_alliance(rid)
					refresh()
				)
				act_r.add_child(al_b)

		var g_ok: bool = (colony != null and colony.can_afford({"food": 15}))
		var gb: Button = _make_btn("Gift 15 Food (+22)", 128.0, Color(0.28, 0.24, 0.12), Color(0.84, 0.68, 0.28))
		gb.disabled = not g_ok
		gb.pressed.connect(func() -> void:
			rival_mgr.send_gift(rid, "food", 15)
			refresh()
		)
		act_r.add_child(gb)

		# Trade section
		if st == GameConstants.DiplomaticStance.WAR:
			var lock_lbl: Label = Label.new()
			lock_lbl.text = "⚔ At War — sign a Truce or send a Gift to unlock trading."
			lock_lbl.add_theme_font_size_override("font_size", 12)
			lock_lbl.add_theme_color_override("font_color", Color(0.92, 0.50, 0.44))
			cvb.add_child(lock_lbl)
		else:
			var tr_r: HBoxContainer = HBoxContainer.new()
			tr_r.add_theme_constant_override("separation", 6)
			cvb.add_child(tr_r)

			var deals: Array = r.get("quick_deals", []) as Array
			for dv in deals:
				var dd: Dictionary = dv as Dictionary
				var gk: String = str(dd["give_key"])
				var ga: int = int(dd["give_amt"])
				var rk: String = str(dd["get_key"])
				var ret: int = rival_mgr.compute_trade_return(rid, gk, ga, rk)
				var aff: bool = (colony != null and colony.can_afford({gk: ga}))
				var db: Button = _make_btn(
					"%d %s → %d %s" % [ga, str(GameConstants.RES_LABELS.get(gk, gk)), ret, str(GameConstants.RES_LABELS.get(rk, rk))],
					162.0,
					Color(0.14, 0.36, 0.20) if aff else Color(0.18, 0.15, 0.13),
					Color(0.36, 0.88, 0.48) if aff else Color(0.36, 0.30, 0.26)
				)
				db.disabled = not aff
				db.pressed.connect(func() -> void:
					rival_mgr.execute_trade(rid, gk, ga, rk)
					refresh()
				)
				tr_r.add_child(db)

			# Custom trade row
			if not _custom_give.has(rid):
				_custom_give[rid] = "soil"
			if not _custom_get.has(rid):
				_custom_get[rid] = "food"
			if not _custom_qty.has(rid):
				_custom_qty[rid] = 10
			var cg: String = str(_custom_give[rid])
			var cr: String = str(_custom_get[rid])
			var cq: int = int(_custom_qty[rid])
			if cg == cr:
				cr = _cycle_key(cr)
				_custom_get[rid] = cr
			var c_ret: int = rival_mgr.compute_trade_return(rid, cg, cq, cr)
			var c_aff: bool = (colony != null and colony.can_afford({cg: cq}))

			var g_btn: Button = _make_btn("Give: %s" % str(GameConstants.RES_LABELS.get(cg, cg)), 108.0)
			g_btn.pressed.connect(func() -> void:
				_custom_give[rid] = _cycle_key(str(_custom_give[rid]))
				refresh()
			)
			tr_r.add_child(g_btn)

			var q_btn: Button = _make_btn("x%d" % cq, 44.0)
			q_btn.pressed.connect(func() -> void:
				_custom_qty[rid] = 25 if int(_custom_qty[rid]) == 10 else 10
				refresh()
			)
			tr_r.add_child(q_btn)

			var r_btn: Button = _make_btn("Get: %s" % str(GameConstants.RES_LABELS.get(cr, cr)), 104.0)
			r_btn.pressed.connect(func() -> void:
				_custom_get[rid] = _cycle_key(str(_custom_get[rid]))
				refresh()
			)
			tr_r.add_child(r_btn)

			var ex_btn: Button = _make_btn("Trade (→ %d)" % c_ret, 96.0, Color(0.24, 0.34, 0.14), Color(0.76, 0.88, 0.34))
			ex_btn.disabled = not c_aff
			ex_btn.pressed.connect(func() -> void:
				rival_mgr.execute_trade(rid, cg, cq, cr)
				refresh()
			)
			tr_r.add_child(ex_btn)
