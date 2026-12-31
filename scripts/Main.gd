extends Node3D

var world: VoxelWorld
var pathfinder: PathFinder3D
var room_mgr: RoomManager
var ecosystem: SurfaceEcosystem
var colony: ColonyManager
var camera_rig: CameraRig
var lighting_rig: LightingRig
var cursor_vis: CursorVisualizer
var race_ui: RaceSelectUI
var hud: ColonyHUD
var skill_ui: SkillTreeUI

var game_active: bool = false
var paused: bool = false
const SIM_SPEEDS: Array[float] = [0.5, 1.0, 2.0, 3.0]
var _speed_idx: int = 1
var sim_speed: float = 1.0

var active_tool: int = GameConstants.ToolMode.MINE
var active_build_type: int = GameConstants.VoxelType.BUILT_CLAY
var active_room_type: int = GameConstants.RoomType.FOOD_STORAGE
var active_mine_depth: int = 1
var active_mine_pattern: int = GameConstants.MinePattern.BOX

var _is_dragging: bool = false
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
	_setup_world()
	_setup_ui()

	# Start on Race Selection screen over the live orbiting 3D world
	game_active = false
	camera_rig.auto_orbit = true
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 8.2, float(q.z) - 2.0), 27.0)
	world.set_slice_y(GameConstants.WORLD_Y - 1)
	if hud != null:
		hud.visible = false
	if race_ui != null:
		race_ui.visible = true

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

	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)

	lighting_rig = LightingRig.new()
	lighting_rig.name = "LightingRig"
	add_child(lighting_rig)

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
	race_ui.race_selected.connect(_on_race_chosen)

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
	skill_ui.closed.connect(func() -> void:
		skill_ui.visible = false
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
			skill_ui.refresh(colony.race_id, colony.unlocked_skills, res)
	)
	colony.skills_changed.connect(func(unlocked: Dictionary) -> void:
		hud.update_skills(unlocked)
		if skill_ui != null and skill_ui.visible:
			skill_ui.refresh(colony.race_id, unlocked, colony.resources)
	)
	colony.population_changed.connect(func(pop: int, pcap: int, s: int, scap: int) -> void:
		var counts: Dictionary = colony.get_pop_counts()
		hud.update_population(pop, pcap, s, scap, int(counts.get("workers", 0)), int(counts.get("farmers", 0)), int(counts.get("brood", 0)), int(counts.get("hungry", 0)))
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

func _on_race_chosen(race_id: int) -> void:
	race_ui.visible = false
	hud.visible = true
	if skill_ui != null:
		skill_ui.visible = false
	hud.set_race(race_id)
	hud.set_tool(GameConstants.ToolMode.MINE)
	hud.update_pause_speed(false, 1.0)

	game_active = true
	paused = false
	_speed_idx = 1
	sim_speed = 1.0
	camera_rig.auto_orbit = false
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 5.5, float(q.z) + 0.5), 19.5)

	colony.start_colony(race_id)
	# Immediately show Nest cutaway Y=5 so the player sees Queen, rooms & active ants right away
	set_slice_y(GameConstants.NEST_Y)
	_sync_chunk_streaming(16)
	cursor_vis.rebuild_orders(colony, world.current_slice_y, world)

func _return_to_race_select() -> void:
	game_active = false
	hud.visible = false
	if skill_ui != null:
		skill_ui.visible = false
	race_ui.visible = true
	camera_rig.auto_orbit = true
	var q: Vector3i = GameConstants.QUEEN_POS
	camera_rig.focus_on(Vector3(float(q.x) + 0.5, 8.2, float(q.z) - 2.0), 27.0)
	set_slice_y(GameConstants.WORLD_Y - 1)
	cursor_vis.set_hover(Vector3i.ZERO, false, active_tool)

func _sync_chunk_streaming(budget: int = 4) -> void:
	if world == null or camera_rig == null:
		return
	var changed: bool = world.update_chunk_streaming(camera_rig.target, budget)
	if changed:
		room_mgr.update_chunk_visibility(world)
		ecosystem.update_chunk_visibility(world)
		colony.update_chunk_visibility()
		if not colony.dig_orders.is_empty() or not colony.build_orders.is_empty():
			cursor_vis.rebuild_orders(colony, world.current_slice_y, world)
		_refresh_chunk_hud()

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
		skill_ui.refresh(colony.race_id, colony.unlocked_skills, colony.resources)

func _toggle_speed() -> void:
	_speed_idx = (_speed_idx + 1) % SIM_SPEEDS.size()
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(paused, sim_speed)

func _step_speed(delta_idx: int) -> void:
	_speed_idx = clampi(_speed_idx + delta_idx, 0, SIM_SPEEDS.size() - 1)
	sim_speed = SIM_SPEEDS[_speed_idx]
	hud.update_pause_speed(paused, sim_speed)

func _process(delta: float) -> void:
	camera_rig.tick(delta)
	_sync_chunk_streaming(4)
	lighting_rig.update_lighting(colony.day_time, world.current_slice_y, camera_rig.target)
	cursor_vis.tick(delta)

	if not game_active:
		return

	if not paused:
		colony.tick(delta * sim_speed, camera_rig.target)
	hud.update_clock(colony.day_count, colony.day_time)
	_fps_timer += delta
	if _fps_timer >= 0.5:
		_fps_timer = 0.0
		hud.update_fps(int(Engine.get_frames_per_second()))
	_update_hover_raycast()

func _is_pointer_over_ui() -> bool:
	if skill_ui != null and skill_ui.visible:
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
	if _is_dragging and _drag_start_cell.x >= 0:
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
		if _is_dragging and _drag_start_cell.x >= 0 and _hover_cell != _last_drag_hover_cell:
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
			KEY_ESCAPE:
				if skill_ui != null and skill_ui.visible:
					skill_ui.visible = false

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _is_pointer_over_ui():
					return
				var hit: Dictionary = _get_tool_target_cell(mb.position)
				if bool(hit.get("valid", false)):
					_is_dragging = true
					_drag_start_cell = hit["cell"] as Vector3i
					_hover_cell = _drag_start_cell
					_last_drag_hover_cell = _drag_start_cell
					cursor_vis.set_drag_box(_compute_tool_cells(_drag_start_cell, _drag_start_cell), _drag_start_cell.y)
			else:
				if _is_dragging:
					_is_dragging = false
					if _drag_start_cell.x >= 0:
						var end_c: Vector3i = _hover_cell if _hover_valid else _drag_start_cell
						_apply_tool_cells(_compute_tool_cells(_drag_start_cell, end_c))
					_drag_start_cell = Vector3i(-1, -1, -1)
					_last_drag_hover_cell = Vector3i(-999, -999, -999)
					cursor_vis.set_drag_box([])
