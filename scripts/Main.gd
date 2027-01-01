extends Node3D

var world: VoxelWorld
var pathfinder: PathFinder3D
var room_mgr: RoomManager
var ecosystem: SurfaceEcosystem
var rival_mgr: RivalColonyManager
var colony: ColonyManager
var camera_rig: CameraRig
var lighting_rig: LightingRig
var gpu_mgr: GPUVRAMManager
var cursor_vis: CursorVisualizer
var race_ui: RaceSelectUI
var hud: ColonyHUD
var skill_ui: SkillTreeUI
var diplo_ui: DiplomacyUI
var title_ui: TitleMenuUI
var settings_ui: SettingsUI
var save_ui: SaveLoadUI
var _in_game_menu: CanvasLayer
var auto_ai: AutonomousColonyAI

var settings: Dictionary = SaveManager.default_settings()
var game_mode: int = GameConstants.GameMode.STANDARD
var game_active: bool = false
var paused: bool = false
const SIM_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 3.0]
var _speed_idx: int = 1
var sim_speed: float = 1.0
var _autosave_timer: float = 0.0
var _follow_idx: int = 0
var _settings_return_to_title: bool = false

var active_tool: int = GameConstants.ToolMode.MINE
var active_build_type: int = GameConstants.VoxelType.BUILT_CLAY
var active_room_type: int = GameConstants.RoomType.FOOD_STORAGE
var active_mine_depth: int = 1
var active_mine_pattern: int = GameConstants.MinePattern.BOX

var _is_dragging: bool = false
var _has_drag_start: bool = false
var _drag_start_cell: Vector3i = Vector3i(-1, -1, -1)
var _hover_cell: Vector3i = Vector3i(-1, -1, -1)
var _last_drag_hover_cell: Vector3i = Vector3i(-999, -999, -999)
var _hover_valid: bool = false
var _slice_before_tab: int = 5
var _last_hover_mouse: Vector2 = Vector2(-9999.0, -9999.0)
var _last_hover_cam_pos: Vector3 = Vector3(-9999.0, -9999.0, -9999.0)
var _last_hover_slice: int = -1
var _fps_timer: float = 0.0

func _ready() -> void:
	settings = SaveManager.load_settings()
	_setup_world()
	_setup_ui()
	_apply_settings(settings, false)
	_show_title_menu()

func _setup_world() -> void:
	world = VoxelWorld.new()
	world.name = "VoxelWorld"
	add_child(world)
	world.generate_world(4219)

	pathfinder = PathFinder3D.new(world)

	room_mgr = RoomManager.new(world)
	room_mgr.name = "RoomManager"
	add_child(room_mgr)

	ecosystem = SurfaceEcosystem.new(world)
	ecosystem.name = "SurfaceEcosystem"
	add_child(ecosystem)
	ecosystem.populate(4219)

	colony = ColonyManager.new()
	colony.name = "ColonyManager"
	add_child(colony)
	colony.setup(world, pathfinder, room_mgr, ecosystem)

	rival_mgr = RivalColonyManager.new()
	rival_mgr.name = "RivalColonyManager"
	add_child(rival_mgr)
	rival_mgr.setup(world, colony, ecosystem)
	colony.rival_mgr = rival_mgr

	auto_ai = AutonomousColonyAI.new(colony, world, room_mgr, pathfinder)

	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)

	lighting_rig = LightingRig.new()
	lighting_rig.name = "LightingRig"
	add_child(lighting_rig)

	gpu_mgr = GPUVRAMManager.new()
	gpu_mgr.name = "GPUVRAMManager"
	add_child(gpu_mgr)
	gpu_mgr.detect_gpu_info()

	cursor_vis = CursorVisualizer.new()
	cursor_vis.name = "CursorVisualizer"
	add_child(cursor_vis)

	world.slice_changed.connect(_on_slice_changed)
	colony.orders_changed.connect(func() -> void:
		cursor_vis.rebuild_orders(colony, world.current_slice_y, world)
	)

func _setup_ui() -> void:
	race_ui = RaceSelectUI.new()
	race_ui.name = "RaceSelectUI"
	add_child(race_ui)
	race_ui.visible = false
	race_ui.race_selected.connect(_on_race_chosen)
	race_ui.back_pressed.connect(_show_title_menu)

	title_ui = TitleMenuUI.new()
	title_ui.name = "TitleMenuUI"
	add_child(title_ui)
	title_ui.new_game_pressed.connect(func() -> void:
		title_ui.visible = false
		race_ui.visible = true
	)
	title_ui.continue_pressed.connect(func(slot_id: String) -> void:
		_load_game_slot(slot_id)
	)
	title_ui.load_game_pressed.connect(func() -> void:
		save_ui.open_menu(false, SaveManager.list_saves())
	)
	title_ui.settings_pressed.connect(func() -> void:
		_settings_return_to_title = true
		settings_ui.open_with(settings, _format_gpu_info(), gpu_mgr.dlss_available if gpu_mgr != null else false, gpu_mgr.dlss_status_reason if gpu_mgr != null else "")
	)
	title_ui.quit_pressed.connect(func() -> void:
		get_tree().quit()
	)

	settings_ui = SettingsUI.new()
	settings_ui.name = "SettingsUI"
	add_child(settings_ui)
	settings_ui.settings_changed.connect(func(new_s: Dictionary) -> void:
		_apply_settings(new_s, true)
	)

	save_ui = SaveLoadUI.new()
	save_ui.name = "SaveLoadUI"
	add_child(save_ui)
	save_ui.save_requested.connect(func(slot_id: String) -> void:
		if SaveManager.save_game(slot_id, colony, world, room_mgr, game_mode, world.current_slice_y, rival_mgr):
			hud.add_log("Saved colony to %s." % slot_id.replace("_", " ").capitalize())
			save_ui.refresh(SaveManager.list_saves())
			title_ui.refresh_continue_button(SaveManager.list_saves())
	)
	save_ui.load_requested.connect(func(slot_id: String) -> void:
		save_ui.visible = false
		_load_game_slot(slot_id)
	)
	save_ui.delete_requested.connect(func(slot_id: String) -> void:
		SaveManager.delete_save(slot_id)
		save_ui.refresh(SaveManager.list_saves())
		title_ui.refresh_continue_button(SaveManager.list_saves())
	)

	_build_in_game_menu()

	hud = ColonyHUD.new()
	hud.name = "ColonyHUD"
	add_child(hud)
	hud.visible = false

	skill_ui = SkillTreeUI.new()
	skill_ui.name = "SkillTreeUI"
	add_child(skill_ui)
	skill_ui.visible = false
	skill_ui.skill_unlock_requested.connect(func(sid: String) -> void:
		colony.unlock_skill(sid)
	)
	skill_ui.room_skill_unlock_requested.connect(func(sid: String) -> void:
		colony.unlock_room_skill(sid)
	)
	skill_ui.closed.connect(func() -> void:
		skill_ui.visible = false
	)

	diplo_ui = DiplomacyUI.new()
	diplo_ui.name = "DiplomacyUI"
	add_child(diplo_ui)
	diplo_ui.visible = false
	diplo_ui.setup(rival_mgr, colony)
	diplo_ui.closed.connect(func() -> void:
		diplo_ui.visible = false
	)
	diplo_ui.locate_mound_requested.connect(func(cell: Vector3i) -> void:
		diplo_ui.visible = false
		set_slice_y(GameConstants.WORLD_Y - 1)
		camera_rig.set_follow_target(null)
		camera_rig.focus_on(Vector3(float(cell.x) + 0.5, float(GameConstants.SURFACE_Y) + 1.0, float(cell.z) + 0.5), 22.0)
	)
	diplo_ui.rally_mound_requested.connect(func(cell: Vector3i) -> void:
		diplo_ui.visible = false
		colony.set_rally(cell)
		set_slice_y(GameConstants.WORLD_Y - 1)
		camera_rig.set_follow_target(null)
		camera_rig.focus_on(Vector3(float(cell.x) + 0.5, float(GameConstants.SURFACE_Y) + 1.0, float(cell.z) + 0.5), 22.0)
	)
	rival_mgr.diplomacy_changed.connect(_refresh_diplomacy_hud)
	rival_mgr.event_logged.connect(func(msg: String) -> void:
		hud.add_log(msg)
	)

	hud.tool_changed.connect(func(m: int) -> void: active_tool = m)
	hud.build_type_changed.connect(func(vt: int) -> void: active_build_type = vt)
	hud.room_type_changed.connect(func(rt: int) -> void: active_room_type = rt)
	hud.mine_depth_changed.connect(func(d: int) -> void:
		active_mine_depth = clampi(d, 1, GameConstants.MAX_MINE_DEPTH)
		_refresh_drag_preview()
	)
	hud.mine_pattern_changed.connect(func(p: int) -> void:
		active_mine_pattern = p
		_refresh_drag_preview()
	)
	hud.slice_up_pressed.connect(func() -> void: set_slice_y(world.current_slice_y + 1))
	hud.slice_down_pressed.connect(func() -> void: set_slice_y(world.current_slice_y - 1))
	hud.slice_surface_pressed.connect(func() -> void: set_slice_y(GameConstants.WORLD_Y - 1))
	hud.slice_nest_pressed.connect(func() -> void: set_slice_y(GameConstants.NEST_Y))
	hud.hatch_requested.connect(func(caste: int) -> void: colony.hatch_ant(caste, true))
	hud.tier_upgrade_requested.connect(func(caste: int) -> void: colony.upgrade_caste_tier(caste))
	hud.queen_upgrade_requested.connect(func() -> void: colony.upgrade_queen_level())
	hud.auto_hatch_toggled.connect(func(en: bool) -> void: colony.auto_hatch = en)
	hud.pause_toggled.connect(_toggle_pause)
	hud.speed_toggled.connect(_toggle_speed)
	hud.skill_tree_toggled.connect(_toggle_skill_tree)
	hud.diplomacy_toggled.connect(_toggle_diplomacy)
	hud.menu_pressed.connect(_toggle_in_game_menu)
	hud.follow_ant_pressed.connect(_cycle_follow_ant)
	hud.spectator_orbit_toggled.connect(func(en: bool) -> void:
		settings["spectator_orbit"] = en
		SaveManager.save_settings(settings)
		if game_mode == GameConstants.GameMode.AUTONOMOUS:
			camera_rig.auto_orbit = en
	)
	hud.autonomous_toggled.connect(func(en: bool) -> void:
		_set_game_mode(GameConstants.GameMode.AUTONOMOUS if en else GameConstants.GameMode.STANDARD)
	)
	hud.new_colony_pressed.connect(_return_to_race_select)
	hud.render_dist_changed.connect(func(d: int) -> void:
		world.set_render_distance(world.render_distance + d)
		_sync_chunk_streaming(8)
	)
	hud.chunk_borders_toggled.connect(func() -> void:
		world.set_show_chunk_borders(not world.show_chunk_borders)
		_refresh_chunk_hud()
	)
	world.chunk_stats_changed.connect(func(_a: int, _b: int, _t: int) -> void:
		_refresh_chunk_hud()
	)

	colony.resources_changed.connect(func(res: Dictionary, caps: Dictionary) -> void:
		hud.update_resources(res, caps)
		if skill_ui != null and skill_ui.visible:
			skill_ui.refresh(colony.race_id, colony.unlocked_skills, res, colony.unlocked_room_skills)
	)
	colony.skills_changed.connect(func(unlocked: Dictionary) -> void:
		hud.update_skills(unlocked)
		if skill_ui != null and skill_ui.visible:
			skill_ui.refresh(colony.race_id, unlocked, colony.resources, colony.unlocked_room_skills)
	)
	colony.room_skills_changed.connect(func(unlocked_room: Dictionary) -> void:
		hud.update_room_skills(unlocked_room)
		if skill_ui != null and skill_ui.visible:
			skill_ui.refresh(colony.race_id, colony.unlocked_skills, colony.resources, unlocked_room)
	)
	colony.population_changed.connect(func(pop: int, pcap: int, s: int, scap: int) -> void:
		var counts: Dictionary = colony.get_pop_counts()
		hud.update_population(pop, pcap, s, scap, int(counts.get("workers", 0)), int(counts.get("farmers", 0)), int(counts.get("brood", 0)), int(counts.get("hungry", 0)), int(counts.get("unit_a", 0)), int(counts.get("unit_a_cap", 0)), int(counts.get("unit_b", 0)), int(counts.get("unit_b_cap", 0)))
	)
	colony.caste_tiers_changed.connect(func(tiers: Dictionary) -> void:
		hud.update_caste_tiers(tiers)
	)
	colony.queen_level_changed.connect(func(lvl: int, used: int, r_max: int, sz_max: int) -> void:
		hud.update_queen_level(lvl, used, r_max, sz_max)
	)
	colony.event_logged.connect(func(msg: String) -> void:
		hud.add_log(msg)
	)
	colony.milestone_updated.connect(func(ms: Array[Dictionary]) -> void:
		hud.update_milestones(ms)
	)

func _build_in_game_menu() -> void:
	_in_game_menu = CanvasLayer.new()
	_in_game_menu.name = "InGameMenu"
	_in_game_menu.layer = 16
	_in_game_menu.visible = false
	add_child(_in_game_menu)

	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.03, 0.02, 0.02, 0.65)
	_in_game_menu.add_child(bg)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(cc)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.07, 0.06, 0.96)
	sb.border_color = Color(0.72, 0.52, 0.24)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	cc.add_child(panel)

	var m: MarginContainer = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 26)
	m.add_theme_constant_override("margin_right", 26)
	m.add_theme_constant_override("margin_top", 22)
	m.add_theme_constant_override("margin_bottom", 22)
	panel.add_child(m)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	m.add_child(vb)

	var lbl: Label = Label.new()
	lbl.text = "GAME MENU"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", Color(0.98, 0.80, 0.36))
	vb.add_child(lbl)

	var cb_resume: Callable = func() -> void: _in_game_menu.visible = false
	var cb_saveload: Callable = func() -> void:
		_in_game_menu.visible = false
		save_ui.open_menu(true, SaveManager.list_saves())
	var cb_settings: Callable = func() -> void:
		_in_game_menu.visible = false
		_settings_return_to_title = false
		settings_ui.open_with(settings, _format_gpu_info(), gpu_mgr.dlss_available if gpu_mgr != null else false, gpu_mgr.dlss_status_reason if gpu_mgr != null else "")
	var cb_new: Callable = func() -> void:
		_in_game_menu.visible = false
		_return_to_race_select()
	var cb_title: Callable = func() -> void:
		_in_game_menu.visible = false
		_show_title_menu()

	var defs: Array = [
		["Resume", cb_resume],
		["Save / Load Game", cb_saveload],
		["Settings", cb_settings],
		["New Colony (Race)", cb_new],
		["Title Menu", cb_title],
	]
	for d in defs:
		var b: Button = Button.new()
		b.text = str(d[0])
		b.custom_minimum_size = Vector2(0, 42)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
		var bsb: StyleBoxFlat = StyleBoxFlat.new()
		bsb.bg_color = Color(0.20, 0.15, 0.11)
		bsb.border_color = Color(0.60, 0.44, 0.24)
		bsb.set_border_width_all(1)
		bsb.set_corner_radius_all(8)
		b.add_theme_stylebox_override("normal", bsb)
		b.pressed.connect(d[1] as Callable)
		vb.add_child(b)

func _apply_settings(new_s: Dictionary, save_to_disk: bool) -> void:
	settings = new_s.duplicate()
	if save_to_disk:
		SaveManager.save_settings(settings)
	world.set_render_distance(int(settings.get("render_distance", GameConstants.DEFAULT_RENDER_DISTANCE)))
	world.set_show_chunk_borders(bool(settings.get("show_chunk_borders", false)))
	lighting_rig.set_exposure_mult(float(settings.get("brightness", 1.0)))
	if gpu_mgr != null:
		gpu_mgr.apply_settings(settings, get_viewport(), lighting_rig, world)
		if hud != null:
			hud.update_vram_telemetry(gpu_mgr.get_telemetry(world, ecosystem), bool(settings.get("show_vram_hud", true)))
	var sp_idx: int = clampi(int(settings.get("default_speed_idx", 1)), 0, SIM_SPEEDS.size() - 1)
	if not game_active:
		_speed_idx = sp_idx
		sim_speed = SIM_SPEEDS[_speed_idx]
	if hud != null:
		hud.set_spectator_orbit(bool(settings.get("spectator_orbit", true)))
	if game_mode == GameConstants.GameMode.AUTONOMOUS and game_active:
		camera_rig.auto_orbit = bool(settings.get("spectator_orbit", true))
	_sync_chunk_streaming(8)
	_refresh_chunk_hud()

func _show_title_menu() -> void:
	game_active = false
	if auto_ai != null:
		auto_ai.reset(false)
	if hud != null:
		hud.visible = false
	if race_ui != null:
		race_ui.visible = false
	if skill_ui != null:
		skill_ui.visible = false
	if diplo_ui != null:
		diplo_ui.visible = false
	if _in_game_menu != null:
		_in_game_menu.visible = false
	if save_ui != null:
		save_ui.visible = false
	if title_ui != null:
		title_ui.refresh_continue_button(SaveManager.list_saves())
		title_ui.visible = true
	camera_rig.set_follow_target(null)
	camera_rig.title_orbit = true
	camera_rig.auto_orbit = true
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 8.2, float(q.z) - 2.0), 27.0)
	set_slice_y(GameConstants.WORLD_Y - 1)
	cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)

func _set_game_mode(mode: int) -> void:
	game_mode = mode
	var is_auto: bool = (mode == GameConstants.GameMode.AUTONOMOUS)
	if auto_ai != null:
		auto_ai.reset(is_auto)
	if hud != null:
		hud.set_game_mode(mode)
		hud.set_spectator_orbit(bool(settings.get("spectator_orbit", true)))
	camera_rig.auto_orbit = is_auto and bool(settings.get("spectator_orbit", true))
	if not is_auto:
		camera_rig.set_follow_target(null)
	else:
		cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)
		cursor_vis.set_drag_box([])

func _on_race_chosen(race_id: int) -> void:
	race_ui.visible = false
	if title_ui != null:
		title_ui.visible = false
	hud.visible = true
	if skill_ui != null:
		skill_ui.visible = false
	if _in_game_menu != null:
		_in_game_menu.visible = false
	hud.set_race(race_id)
	hud.set_tool(GameConstants.ToolMode.MINE)

	game_active = true
	paused = false
	_autosave_timer = 0.0
	_speed_idx = clampi(int(settings.get("default_speed_idx", 1)), 0, SIM_SPEEDS.size() - 1)
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(false, sim_speed)

	camera_rig.title_orbit = false
	camera_rig.set_follow_target(null)
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 5.5, float(q.z) + 0.5), 19.5)

	_is_dragging = false
	cursor_vis.set_drag_box([])
	var new_seed: int = randi_range(1000, 999999)
	world.generate_world(new_seed)
	pathfinder.clear_cache()
	ecosystem.populate(new_seed)

	colony.start_colony(race_id)
	rival_mgr.reset_and_spawn(race_id, race_ui.selected_rival_count, race_ui.selected_rival_mix, new_seed, race_ui.selected_mode == GameConstants.GameMode.AUTONOMOUS)
	_refresh_diplomacy_hud()
	_set_game_mode(race_ui.selected_mode)
	# Immediately show Nest cutaway Y=5 so the player sees Queen, rooms & active ants right away
	set_slice_y(GameConstants.NEST_Y)
	_sync_chunk_streaming(16)
	cursor_vis.rebuild_orders(colony, world.current_slice_y, world)

func _load_game_slot(slot_id: String) -> void:
	var data: Dictionary = SaveManager.load_game_data(slot_id)
	if data.is_empty():
		return
	var w_data: Dictionary = data.get("world", {}) as Dictionary
	var saved_slice: int = int(w_data.get("slice_y", GameConstants.NEST_Y))
	var saved_seed: int = int(w_data.get("seed", 4219))
	if bool(w_data.get("infinite", false)):
		world.load_modified_chunks_rle(saved_seed, w_data.get("modified_chunks", {}) as Dictionary, saved_slice)
	else:
		var rle: Array = w_data.get("voxels_rle", []) as Array
		var raw_vox: PackedByteArray = SaveManager.decode_voxels_rle(rle, GameConstants.WORLD_X * GameConstants.WORLD_Y * GameConstants.WORLD_Z)
		world.load_voxel_data(saved_seed, raw_vox, saved_slice)
	pathfinder.clear_cache()
	ecosystem.populate(saved_seed)

	if title_ui != null:
		title_ui.visible = false
	if race_ui != null:
		race_ui.visible = false
	if skill_ui != null:
		skill_ui.visible = false
	if diplo_ui != null:
		diplo_ui.visible = false
	if _in_game_menu != null:
		_in_game_menu.visible = false
	hud.visible = true

	colony.load_colony_state(data)
	rival_mgr.load_state(data.get("rivals", []) as Array)
	_refresh_diplomacy_hud()
	hud.set_race(colony.race_id)
	hud.set_tool(GameConstants.ToolMode.MINE)
	var meta: Dictionary = data.get("meta", {}) as Dictionary
	_set_game_mode(int(meta.get("game_mode", GameConstants.GameMode.STANDARD)))

	game_active = true
	paused = false
	_autosave_timer = 0.0
	_speed_idx = clampi(int(settings.get("default_speed_idx", 1)), 0, SIM_SPEEDS.size() - 1)
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(false, sim_speed)

	camera_rig.title_orbit = false
	camera_rig.set_follow_target(null)
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 5.5, float(q.z) + 0.5), 19.5)
	set_slice_y(saved_slice)
	_sync_chunk_streaming(16)
	cursor_vis.rebuild_orders(colony, world.current_slice_y, world)

func _return_to_race_select() -> void:
	game_active = false
	if auto_ai != null:
		auto_ai.reset(false)
	hud.visible = false
	if title_ui != null:
		title_ui.visible = false
	if skill_ui != null:
		skill_ui.visible = false
	if diplo_ui != null:
		diplo_ui.visible = false
	if _in_game_menu != null:
		_in_game_menu.visible = false
	race_ui.visible = true
	camera_rig.set_follow_target(null)
	camera_rig.title_orbit = true
	camera_rig.auto_orbit = true
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 8.2, float(q.z) - 2.0), 27.0)
	set_slice_y(GameConstants.WORLD_Y - 1)
	cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)

func _toggle_in_game_menu() -> void:
	if _in_game_menu == null:
		return
	_in_game_menu.visible = not _in_game_menu.visible

func _cycle_follow_ant() -> void:
	if colony.ants.is_empty():
		return
	_follow_idx = (_follow_idx + 1) % colony.ants.size()
	var ant: AntUnit = colony.ants[_follow_idx]
	if is_instance_valid(ant):
		camera_rig.set_follow_target(ant)
		var ant_y: int = int(floorf(ant.position.y + 0.2))
		set_slice_y(GameConstants.WORLD_Y - 1 if ant_y >= GameConstants.SURFACE_Y else maxi(GameConstants.NEST_Y, ant_y))
		hud.add_log("Following %s #%d" % [GameConstants.get_caste_role_name(ant.caste), ant.ant_id])

func _sync_chunk_streaming(budget: int = 4, async_mode: bool = false) -> void:
	if world == null or camera_rig == null:
		return
	var changed: bool = world.update_chunk_streaming(camera_rig.target, budget, camera_rig.camera, async_mode)
	if changed:
		room_mgr.update_chunk_visibility(world)
		ecosystem.update_chunk_visibility(world)
		if rival_mgr != null:
			rival_mgr.update_chunk_visibility(world)
		colony.update_chunk_visibility()
		if not colony.dig_orders.is_empty() or not colony.build_orders.is_empty():
			cursor_vis.rebuild_orders(colony, world.current_slice_y, world)
		_refresh_chunk_hud()

func _refresh_diplomacy_hud() -> void:
	if hud == null or rival_mgr == null:
		return
	var sum: Dictionary = rival_mgr.get_diplomacy_summary()
	hud.update_diplomacy_summary(int(sum["total"]), int(sum["allies"]), int(sum["wars"]), int(sum["truces"]))
	if diplo_ui != null and diplo_ui.visible:
		diplo_ui.refresh()

func _format_gpu_info() -> String:
	if gpu_mgr == null:
		return "GPU: Unknown"
	var tel: Dictionary = gpu_mgr.get_telemetry(world, ecosystem)
	return "GPU: %s  •  API: %s  •  VRAM: %.1f / %d MB (Chunks: %.2f MB)  •  Upscaler: %s" % [
		str(tel["adapter"]),
		str(tel["api"]),
		float(tel["vram_used_mb"]),
		int(tel["vram_budget_mb"]),
		float(tel["chunk_vram_bytes"]) / (1024.0 * 1024.0),
		str(tel.get("upscaler", "Off")),
	]

func _toggle_diplomacy() -> void:
	if diplo_ui == null:
		return
	diplo_ui.visible = not diplo_ui.visible
	if diplo_ui.visible:
		if skill_ui != null:
			skill_ui.visible = false
		diplo_ui.refresh()

func _refresh_chunk_hud() -> void:
	if hud == null or world == null:
		return
	var st: Dictionary = world.get_chunk_stats()
	hud.update_chunks(int(st["active"]), int(st["built"]), int(st["total"]), int(st["render_distance"]), world.show_chunk_borders)

func set_slice_y(y: int) -> void:
	var c: int = clampi(y, 1, GameConstants.WORLD_Y - 1)
	world.set_slice_y(c)

func _on_slice_changed(sy: int) -> void:
	room_mgr.set_slice_y(sy)
	ecosystem.set_slice_y(sy)
	colony.set_slice_y(sy)
	cursor_vis.rebuild_orders(colony, sy, world)
	if hud != null:
		hud.update_slice(sy)

func _toggle_pause() -> void:
	paused = not paused
	hud.update_pause_speed(paused, sim_speed)

func _toggle_skill_tree() -> void:
	if skill_ui == null:
		return
	skill_ui.visible = not skill_ui.visible
	if skill_ui.visible:
		skill_ui.refresh(colony.race_id, colony.unlocked_skills, colony.resources, colony.unlocked_room_skills)

func _toggle_speed() -> void:
	_speed_idx = (_speed_idx + 1) % SIM_SPEEDS.size()
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(paused, sim_speed)

func _step_speed(delta_idx: int) -> void:
	_speed_idx = clampi(_speed_idx + delta_idx, 0, SIM_SPEEDS.size() - 1)
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(paused, sim_speed)

func _exit_tree() -> void:
	if pathfinder != null:
		pathfinder.wait_all_async_paths()
	if world != null:
		world.flush_async_mesh_jobs(false)

func _process(delta: float) -> void:
	camera_rig.tick(delta)
	_sync_chunk_streaming(2, true)
	lighting_rig.update_lighting(colony.day_time, world.current_slice_y, camera_rig.target)
	cursor_vis.tick(delta)

	if not game_active:
		return

	if not paused:
		var dt_sim: float = delta * sim_speed
		colony.tick(dt_sim, camera_rig.target)
		if auto_ai != null and auto_ai.enabled:
			auto_ai.tick(dt_sim)
			hud.update_ai_status(auto_ai.status_text)
		var as_mins: int = int(settings.get("autosave_minutes", 3))
		if as_mins > 0:
			_autosave_timer += delta
			if _autosave_timer >= float(as_mins) * 60.0:
				_autosave_timer = 0.0
				if SaveManager.save_game(SaveManager.AUTOSAVE_SLOT, colony, world, room_mgr, game_mode, world.current_slice_y, rival_mgr):
					hud.add_log("Auto-saved colony.")
	hud.update_clock(colony.day_count, colony.day_time)
	_fps_timer += delta
	if _fps_timer >= 0.5:
		_fps_timer = 0.0
		hud.update_fps(int(Engine.get_frames_per_second()))
		if gpu_mgr != null:
			gpu_mgr.enforce_vram_budget(world, camera_rig.target)
			hud.update_vram_telemetry(gpu_mgr.get_telemetry(world, ecosystem), bool(settings.get("show_vram_hud", true)))
	if game_mode == GameConstants.GameMode.STANDARD:
		_update_hover_raycast()
	else:
		cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)

func _is_pointer_over_ui() -> bool:
	if game_mode == GameConstants.GameMode.AUTONOMOUS:
		return true
	if skill_ui != null and skill_ui.visible:
		return true
	if diplo_ui != null and diplo_ui.visible:
		return true
	if title_ui != null and title_ui.visible:
		return true
	if settings_ui != null and settings_ui.visible:
		return true
	if save_ui != null and save_ui.visible:
		return true
	if _in_game_menu != null and _in_game_menu.visible:
		return true
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	return vp.gui_get_hovered_control() != null

func _get_tool_target_cell(screen_pos: Vector2) -> Dictionary:
	var ray: Dictionary = camera_rig.get_mouse_ray(screen_pos)
	var hit: Dictionary = world.raycast_voxels(ray["origin"] as Vector3, ray["dir"] as Vector3, 180.0, world.current_slice_y)
	if not bool(hit.get("hit", false)):
		return {"valid": false}
	var cell: Vector3i = hit["cell"] as Vector3i
	var norm: Vector3i = hit["normal"] as Vector3i
	var place_cell: Vector3i = cell + norm

	match active_tool:
		GameConstants.ToolMode.MINE:
			return {"valid": true, "cell": cell}
		GameConstants.ToolMode.BUILD:
			return {"valid": GameConstants.in_bounds(place_cell), "cell": place_cell}
		GameConstants.ToolMode.ROOM:
			var rc: Vector3i = place_cell
			# Clicking floor at top face places room directly on that open air cell
			if norm == Vector3i(0, 1, 0) and GameConstants.in_bounds(rc):
				return {"valid": true, "cell": rc}
			return {"valid": GameConstants.in_bounds(cell), "cell": Vector3i(cell.x, cell.y + 1, cell.z)}
		GameConstants.ToolMode.CLEAR:
			var clear_c: Vector3i = place_cell if (colony.build_orders.has(place_cell) or room_mgr.get_room_type_at(place_cell) != GameConstants.RoomType.NONE) else cell
			return {"valid": true, "cell": clear_c}
		_:
			return {"valid": GameConstants.in_bounds(place_cell), "cell": place_cell}

func _camera_cardinal_dir() -> Vector2i:
	var fwd: Vector3 = Vector3(-sin(camera_rig.yaw), 0.0, -cos(camera_rig.yaw))
	if absf(fwd.x) > absf(fwd.z):
		return Vector2i(1 if fwd.x >= 0.0 else -1, 0)
	return Vector2i(0, 1 if fwd.z >= 0.0 else -1)

func _compute_tool_cells(a: Vector3i, b: Vector3i) -> Array[Vector3i]:
	if active_tool == GameConstants.ToolMode.MINE:
		return GameConstants.compute_mine_cells(a, b, active_mine_depth, active_mine_pattern, _camera_cardinal_dir())
	if active_tool == GameConstants.ToolMode.CLEAR and active_mine_depth > 1:
		return GameConstants.compute_mine_cells(a, b, active_mine_depth, GameConstants.MinePattern.BOX, _camera_cardinal_dir())
	return _cells_in_box(a, b)

func _refresh_drag_preview() -> void:
	if _is_dragging and _has_drag_start:
		var end_c: Vector3i = _hover_cell if _hover_valid else _drag_start_cell
		cursor_vis.set_drag_box(_compute_tool_cells(_drag_start_cell, end_c), _drag_start_cell.y)

func _update_hover_raycast() -> void:
	if _is_pointer_over_ui():
		cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)
		_last_hover_mouse = Vector2(-9999.0, -9999.0)
		return
	var mp: Vector2 = get_viewport().get_mouse_position()
	var cam_pos: Vector3 = camera_rig.camera.global_position if camera_rig.camera != null else camera_rig.target
	if not _is_dragging and mp.distance_squared_to(_last_hover_mouse) < 1.0 and cam_pos.distance_squared_to(_last_hover_cam_pos) < 0.01 and world.current_slice_y == _last_hover_slice:
		return
	_last_hover_mouse = mp
	_last_hover_cam_pos = cam_pos
	_last_hover_slice = world.current_slice_y

	var res: Dictionary = _get_tool_target_cell(mp)
	_hover_valid = bool(res.get("valid", false))
	if _hover_valid:
		_hover_cell = res["cell"] as Vector3i
		cursor_vis.set_hover(_hover_cell, true, active_tool)
		if _is_dragging and _has_drag_start and _hover_cell != _last_drag_hover_cell:
			_last_drag_hover_cell = _hover_cell
			cursor_vis.set_drag_box(_compute_tool_cells(_drag_start_cell, _hover_cell), _drag_start_cell.y)
	else:
		cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)

func _cells_in_box(a: Vector3i, b: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var x0: int = mini(a.x, b.x)
	var x1: int = maxi(a.x, b.x)
	var z0: int = mini(a.z, b.z)
	var z1: int = maxi(a.z, b.z)
	var y: int = a.y
	for x in range(x0, x1 + 1):
		for z in range(z0, z1 + 1):
			var c: Vector3i = Vector3i(x, y, z)
			if GameConstants.in_bounds(c):
				out.append(c)
	return out

func _apply_tool_cells(cells: Array[Vector3i]) -> void:
	if cells.is_empty():
		return
	match active_tool:
		GameConstants.ToolMode.MINE:
			colony.add_dig_orders_batch(cells)
		GameConstants.ToolMode.BUILD:
			colony.place_build_orders_batch(cells, active_build_type)
		GameConstants.ToolMode.ROOM:
			colony.place_room_orders_batch(cells, active_room_type)
		GameConstants.ToolMode.CLEAR:
			colony.clear_orders_batch(cells)
		GameConstants.ToolMode.RALLY:
			colony.set_rally(cells[0])

func _unhandled_input(event: InputEvent) -> void:
	if not game_active:
		return

	if camera_rig.handle_input(event):
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var ke: InputEventKey = event as InputEventKey
		match ke.keycode:
			KEY_1: hud.set_tool(GameConstants.ToolMode.MINE)
			KEY_2: hud.set_tool(GameConstants.ToolMode.BUILD)
			KEY_3: hud.set_tool(GameConstants.ToolMode.ROOM)
			KEY_4: hud.set_tool(GameConstants.ToolMode.CLEAR)
			KEY_5: hud.set_tool(GameConstants.ToolMode.RALLY)
			KEY_R, KEY_PAGEUP:
				set_slice_y(world.current_slice_y + 1)
			KEY_F, KEY_PAGEDOWN:
				set_slice_y(world.current_slice_y - 1)
			KEY_TAB:
				if world.current_slice_y >= GameConstants.SURFACE_Y + 2:
					set_slice_y(_slice_before_tab)
				else:
					_slice_before_tab = world.current_slice_y
					set_slice_y(GameConstants.WORLD_Y - 1)
			KEY_F3:
				world.set_show_chunk_borders(not world.show_chunk_borders)
				_refresh_chunk_hud()
			KEY_SPACE:
				_toggle_pause()
			KEY_BRACKETLEFT:
				_step_speed(-1)
			KEY_BRACKETRIGHT:
				_step_speed(1)
			KEY_Z:
				if active_tool == GameConstants.ToolMode.MINE:
					active_mine_depth = clampi(active_mine_depth - 1, 1, GameConstants.MAX_MINE_DEPTH)
					hud.set_mine_depth(active_mine_depth)
					_refresh_drag_preview()
			KEY_X:
				if active_tool == GameConstants.ToolMode.MINE:
					active_mine_depth = clampi(active_mine_depth + 1, 1, GameConstants.MAX_MINE_DEPTH)
					hud.set_mine_depth(active_mine_depth)
					_refresh_drag_preview()
			KEY_T:
				_toggle_skill_tree()
			KEY_G:
				_toggle_diplomacy()
			KEY_ESCAPE:
				if settings_ui != null and settings_ui.visible:
					settings_ui.visible = false
				elif save_ui != null and save_ui.visible:
					save_ui.visible = false
				elif diplo_ui != null and diplo_ui.visible:
					diplo_ui.visible = false
				elif skill_ui != null and skill_ui.visible:
					skill_ui.visible = false
				else:
					_toggle_in_game_menu()

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _is_pointer_over_ui():
					return
				var hit: Dictionary = _get_tool_target_cell(mb.position)
				if bool(hit.get("valid", false)):
					_is_dragging = true
					_has_drag_start = true
					_drag_start_cell = hit["cell"] as Vector3i
					_hover_cell = _drag_start_cell
					_last_drag_hover_cell = _drag_start_cell
					cursor_vis.set_drag_box(_compute_tool_cells(_drag_start_cell, _drag_start_cell), _drag_start_cell.y)
			else:
				if _is_dragging:
					_is_dragging = false
					if _has_drag_start:
						var end_c: Vector3i = _hover_cell if _hover_valid else _drag_start_cell
						_apply_tool_cells(_compute_tool_cells(_drag_start_cell, end_c))
					_has_drag_start = false
					_drag_start_cell = Vector3i(-1, -1, -1)
					_last_drag_hover_cell = Vector3i(-999, -999, -999)
					cursor_vis.set_drag_box([])
