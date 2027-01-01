class_name ColonyManager
extends Node3D

signal resources_changed(resources: Dictionary, caps: Dictionary)
signal population_changed(pop: int, pop_cap: int, soldiers: int, soldier_cap: int)
signal event_logged(msg: String)
signal orders_changed()
signal milestone_updated(milestones: Array[Dictionary])
signal caste_tiers_changed(tiers: Dictionary)
signal queen_level_changed(level: int, rooms_used: int, rooms_max: int, max_room_size: int)
signal skills_changed(unlocked: Dictionary)
signal room_skills_changed(unlocked_room: Dictionary)

var world: VoxelWorld
var pathfinder: PathFinder3D
var room_mgr: RoomManager
var ecosystem: SurfaceEcosystem
var rival_mgr: RivalColonyManager = null

var race_id: int = GameConstants.AntRace.BLACK
var current_slice_y: int = GameConstants.WORLD_Y - 1

var resources: Dictionary = {"food": 20.0, "soil": 20.0, "stone": 8.0, "leaves": 8.0, "resin": 6.0, "meat": 4.0}
var storage_caps: Dictionary = {}
var storage_full_flags: Dictionary = {}
var queen_level: int = 1
var unlocked_skills: Dictionary = {}
var skill_bonuses: Dictionary = SkillTreeData.compute_bonuses({})
var unlocked_room_skills: Dictionary = {}
var room_skill_bonuses: Dictionary = SkillTreeData.compute_room_bonuses({})
var hall_bonuses: Dictionary = {}
var _hall_passive_timer: float = 0.0
var caste_tiers: Dictionary = {
	GameConstants.AntCaste.WORKER: 1,
	GameConstants.AntCaste.SPECIALIST: 1,
	GameConstants.AntCaste.SOLDIER: 1,
	GameConstants.AntCaste.UTILITY: 1,
	GameConstants.AntCaste.APEX: 1,
}

# Player orders
var dig_orders: Dictionary = {} # Vector3i -> float progress (0..hardness)
var build_orders: Dictionary = {} # Vector3i -> {"voxel_type": int, "progress": float, "paid": bool}
var rally_active: bool = false
var rally_cell: Vector3i = Vector3i(-1, -1, -1)

# Entities
var ants: Array[AntUnit] = []
var preys: Array[PreyCreature] = []
var brood_items: Array[Dictionary] = []
var _next_ant_id: int = 1
var _next_prey_id: int = 1
var _next_brood_id: int = 1

# Simulation clocks & economy
var day_time: float = 0.30 # Start bright warm morning
var day_count: int = 1
var auto_hatch: bool = true
var auto_hatch_paused_by_ai: bool = false
var egg_progress: float = 0.0
var total_food_gathered: float = 0.0
var total_voxels_mined: int = 0
var total_voxels_built: int = 0
var total_prey_hunted: int = 0
var total_fungi_fed: int = 0
var total_brood_tended: int = 0
var total_specialty_harvests: int = 0
var total_meals_eaten: int = 0
var total_food_eaten: float = 0.0
var total_enemies_defeated: int = 0
var total_trades_completed: int = 0
var _hungry_log_timer: float = 0.0
var _upkeep_timer: float = 0.0
var _refine_timer: float = 0.0
var _prey_spawn_timer: float = 0.0
var _rescue_timer: float = 0.0
var _hatch_check_timer: float = 0.0
var _milestone_timer: float = 0.0
var _ui_emit_timer: float = 0.0
var _resources_dirty: bool = false

# Per-frame A* budgeting & unified anti-clumping claim tables
const MAX_PATHS_PER_FRAME: int = 8
const MAX_WORKERS_PER_DIG: int = 2
const MAX_WORKERS_PER_BUILD: int = 2
const MAX_FORAGERS_PER_NODE: int = 2

var _paths_used_this_frame: int = 0
var _pending_path_ants: Dictionary = {} # int req_id -> AntUnit
var sim_pool: AntSimPool = AntSimPool.new()

func register_pending_path(req_id: int, ant: AntUnit) -> void:
	_pending_path_ants[req_id] = ant

func mark_order_failed(cell: Vector3i) -> void:
	if cell.y >= 0:
		_failed_order_until[cell] = _sim_time + 2.5

func _poll_async_paths() -> void:
	if pathfinder == null:
		return
	var done: Array[Dictionary] = pathfinder.poll_async_paths()
	for entry in done:
		var rid: int = int(entry["id"])
		var ant: AntUnit = _pending_path_ants.get(rid, null) as AntUnit
		_pending_path_ants.erase(rid)
		if is_instance_valid(ant):
			ant.on_async_path_ready(rid, entry["path"] as Array[Vector3i])

func _exit_tree() -> void:
	_pending_path_ants.clear()
	if pathfinder != null:
		pathfinder.wait_all_async_paths()
var _claims_dirty_frame: bool = true
var _dig_claims: Dictionary = {} # Vector3i -> int
var _build_claims: Dictionary = {} # Vector3i -> int
var _stand_claims: Dictionary = {} # Vector3i -> int
var _fungi_feed_claims: Dictionary = {} # Vector3i -> int
var _fungi_harvest_claims: Dictionary = {} # Vector3i -> int
var _node_claims: Dictionary = {} # int node_id -> int
var _prey_claims: Dictionary = {} # int prey_id -> int
var _brood_claims: Dictionary = {} # int brood_id -> int
var _drop_claims: Dictionary = {} # Vector3i -> int
var _sim_time: float = 0.0
var _failed_order_until: Dictionary = {} # Vector3i -> float sim_time
var _failed_order_tver: int = -1
var _dig_frontier: Array[Vector3i] = []
var _dig_frontier_tver: int = -1
var _dig_frontier_dirty: bool = true

var ants_root: Node3D
var brood_root: Node3D
var prey_root: Node3D
var fx_root: Node3D
const MAX_FX_PARTICLES: int = 18
var _fx_mesh: BoxMesh
var _fx_mat_cache: Dictionary = {}
var _fx_particles: Array[Dictionary] = []

var milestones: Array[Dictionary] = []

func setup(p_world: VoxelWorld, p_pf: PathFinder3D, p_rooms: RoomManager, p_eco: SurfaceEcosystem) -> void:
	world = p_world
	pathfinder = p_pf
	room_mgr = p_rooms
	ecosystem = p_eco

	if not is_instance_valid(ants_root):
		ants_root = Node3D.new()
		ants_root.name = "Ants"
		add_child(ants_root)
	if not is_instance_valid(brood_root):
		brood_root = Node3D.new()
		brood_root.name = "Brood"
		add_child(brood_root)
	if not is_instance_valid(prey_root):
		prey_root = Node3D.new()
		prey_root.name = "Prey"
		add_child(prey_root)
	if not is_instance_valid(fx_root):
		fx_root = Node3D.new()
		fx_root.name = "Particles"
		add_child(fx_root)
	if _fx_mesh == null:
		_fx_mesh = BoxMesh.new()
		_fx_mesh.size = Vector3(0.065, 0.065, 0.065)

	room_mgr.rooms_changed.connect(_on_rooms_changed)

func start_colony(p_race_id: int) -> void:
	race_id = p_race_id
	_clear_entities()
	dig_orders.clear()
	build_orders.clear()
	_sim_time = 0.0
	_rescue_timer = 0.0
	_hatch_check_timer = 0.0
	_failed_order_until.clear()
	_failed_order_tver = -1
	_dig_frontier.clear()
	_dig_frontier_tver = -1
	_dig_frontier_dirty = true
	rally_active = false
	rally_cell = Vector3i(-1, -1, -1)

	day_time = 0.30
	day_count = 1
	egg_progress = 0.0
	total_food_gathered = 0.0
	total_voxels_mined = 0
	total_voxels_built = 0
	total_prey_hunted = 0
	total_fungi_fed = 0
	total_brood_tended = 0
	total_specialty_harvests = 0
	total_meals_eaten = 0
	total_food_eaten = 0.0
	total_enemies_defeated = 0
	total_trades_completed = 0
	_hungry_log_timer = 0.0
	_hall_passive_timer = 0.0
	auto_hatch = true
	auto_hatch_paused_by_ai = false
	queen_level = 1
	unlocked_skills.clear()
	skill_bonuses = SkillTreeData.compute_bonuses({})
	unlocked_room_skills.clear()
	room_skill_bonuses = SkillTreeData.compute_room_bonuses({})
	caste_tiers = {
		GameConstants.AntCaste.WORKER: 1,
		GameConstants.AntCaste.SPECIALIST: 1,
		GameConstants.AntCaste.SOLDIER: 1,
		GameConstants.AntCaste.UTILITY: 1,
		GameConstants.AntCaste.APEX: 1,
	}

	room_mgr.setup_starter_rooms(race_id)
	recompute_caps()

	var race: Dictionary = AntRaceData.get_race(race_id)
	resources = {
		"food": float(race.get("starter_food", 20)),
		"soil": float(race.get("starter_soil", 20)),
		"stone": float(race.get("starter_stone", 8)),
		"leaves": float(race.get("starter_leaves", 8)),
		"resin": float(race.get("starter_resin", 6)),
		"meat": float(race.get("starter_meat", 4)),
	}
	_clamp_resources()

	# Spawn Queen & starter workers anchored cleanly at QUEEN_POS
	var q: Vector3i = GameConstants.QUEEN_POS
	_spawn_ant(GameConstants.AntCaste.QUEEN, q)

	var spawn_spots: Array[Vector3i] = [
		Vector3i(q.x - 1, q.y, q.z - 1),
		Vector3i(q.x + 1, q.y, q.z - 1),
		Vector3i(q.x - 1, q.y, q.z + 1),
		Vector3i(q.x + 1, q.y, q.z + 1),
		Vector3i(q.x, q.y, q.z - 2),
		Vector3i(q.x, q.y, q.z - 3),
	]
	_spawn_ant(GameConstants.AntCaste.WORKER, spawn_spots[0])
	_spawn_ant(GameConstants.AntCaste.WORKER, spawn_spots[1])
	_spawn_ant(GameConstants.AntCaste.WORKER, spawn_spots[2])
	_spawn_ant(GameConstants.AntCaste.SPECIALIST, spawn_spots[3])
	_spawn_ant(GameConstants.AntCaste.WORKER, spawn_spots[4])
	_spawn_ant(GameConstants.AntCaste.SOLDIER, spawn_spots[5])

	# Vampire Ants begin with 1 developing brood so Brood Leechers have live brood right away
	if race_id == GameConstants.AntRace.VAMPIRE:
		_enqueue_brood(GameConstants.AntCaste.WORKER, 0.25)

	# Populate surface roaming bugs & 3 outer-ring boss Titans across the 96x96 forest
	for _i in range(12):
		_spawn_random_prey(-1, true)
	for _i in range(16):
		_spawn_random_prey(-1, false)
	_spawn_random_prey(GameConstants.PreyType.LIZARD, false)
	_spawn_random_prey(GameConstants.PreyType.TOAD, false)
	_spawn_random_prey(GameConstants.PreyType.CENTIPEDE, false)

	_init_milestones()
	set_slice_y(current_slice_y)
	room_mgr.mark_stockpiles_dirty()
	room_mgr.update_stockpile_visuals(1.0, resources, storage_caps)

	resources_changed.emit(resources, storage_caps)
	caste_tiers_changed.emit(caste_tiers)
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	skills_changed.emit(unlocked_skills)
	room_skills_changed.emit(unlocked_room_skills)
	_emit_pop()
	orders_changed.emit()
	milestone_updated.emit(milestones)
	event_logged.emit("Founded %s colony!" % str(race.get("name", "Ant")))

func load_colony_state(save_data: Dictionary) -> bool:
	if save_data.is_empty():
		return false
	var c_data: Dictionary = save_data.get("colony", {}) as Dictionary
	var room_list: Array = save_data.get("rooms", []) as Array
	var ant_list: Array = save_data.get("ants", []) as Array
	var brood_list: Array = save_data.get("brood", []) as Array

	_clear_entities()
	dig_orders.clear()
	build_orders.clear()
	_failed_order_until.clear()
	_failed_order_tver = -1
	_dig_frontier.clear()
	_dig_frontier_tver = -1
	_dig_frontier_dirty = true
	_sim_time = 0.0
	_rescue_timer = 0.0
	_hatch_check_timer = 0.0

	race_id = int(c_data.get("race_id", GameConstants.AntRace.BLACK))
	day_time = float(c_data.get("day_time", 0.30))
	day_count = int(c_data.get("day_count", 1))
	queen_level = clampi(int(c_data.get("queen_level", 1)), 1, GameConstants.MAX_QUEEN_LEVEL)
	auto_hatch = bool(c_data.get("auto_hatch", true))
	auto_hatch_paused_by_ai = false
	egg_progress = float(c_data.get("egg_progress", 0.0))

	caste_tiers = {
		GameConstants.AntCaste.WORKER: 1,
		GameConstants.AntCaste.SPECIALIST: 1,
		GameConstants.AntCaste.SOLDIER: 1,
		GameConstants.AntCaste.UTILITY: 1,
		GameConstants.AntCaste.APEX: 1,
	}
	var saved_tiers: Dictionary = c_data.get("caste_tiers", {}) as Dictionary
	for tk in saved_tiers.keys():
		caste_tiers[int(str(tk))] = clampi(int(saved_tiers[tk]), 1, GameConstants.MAX_CASTE_TIER)

	unlocked_skills.clear()
	var saved_skills: Dictionary = c_data.get("unlocked_skills", {}) as Dictionary
	for sk in saved_skills.keys():
		if bool(saved_skills[sk]):
			unlocked_skills[str(sk)] = true
	skill_bonuses = SkillTreeData.compute_bonuses(unlocked_skills)

	unlocked_room_skills.clear()
	var saved_room_skills: Dictionary = c_data.get("unlocked_room_skills", {}) as Dictionary
	for rsk in saved_room_skills.keys():
		if bool(saved_room_skills[rsk]):
			unlocked_room_skills[str(rsk)] = true
	room_skill_bonuses = SkillTreeData.compute_room_bonuses(unlocked_room_skills)

	room_mgr.load_room_data(race_id, room_list)
	recompute_caps()

	var saved_res: Dictionary = c_data.get("resources", {}) as Dictionary
	for rk in GameConstants.RES_KEYS:
		resources[rk] = float(saved_res.get(rk, 0.0))
	_clamp_resources()

	var stats: Dictionary = c_data.get("stats", {}) as Dictionary
	total_food_gathered = float(stats.get("total_food_gathered", 0.0))
	total_voxels_mined = int(stats.get("total_voxels_mined", 0))
	total_voxels_built = int(stats.get("total_voxels_built", 0))
	total_prey_hunted = int(stats.get("total_prey_hunted", 0))
	total_fungi_fed = int(stats.get("total_fungi_fed", 0))
	total_brood_tended = int(stats.get("total_brood_tended", 0))
	total_specialty_harvests = int(stats.get("total_specialty_harvests", 0))
	total_meals_eaten = int(stats.get("total_meals_eaten", 0))
	total_food_eaten = float(stats.get("total_food_eaten", 0.0))

	var saved_dig: Array = c_data.get("dig_orders", []) as Array
	for dv in saved_dig:
		var dd: Dictionary = dv as Dictionary
		var dc: Vector3i = Vector3i(int(dd.get("x", 0)), int(dd.get("y", 0)), int(dd.get("z", 0)))
		if GameConstants.in_bounds(dc) and GameConstants.is_voxel_mineable(world.get_voxel_v(dc)):
			dig_orders[dc] = float(dd.get("p", 0.0))
	_dig_frontier_dirty = true

	var saved_build: Array = c_data.get("build_orders", []) as Array
	for bv in saved_build:
		var bd: Dictionary = bv as Dictionary
		var bc: Vector3i = Vector3i(int(bd.get("x", 0)), int(bd.get("y", 0)), int(bd.get("z", 0)))
		if GameConstants.in_bounds(bc) and world.get_voxel_v(bc) == GameConstants.VoxelType.AIR:
			build_orders[bc] = {"voxel_type": int(bd.get("vt", 7)), "progress": float(bd.get("p", 0.0))}

	rally_active = bool(c_data.get("rally_active", false))
	var rc_arr: Array = c_data.get("rally_cell", [-1, -1, -1]) as Array
	if rc_arr.size() >= 3:
		rally_cell = Vector3i(int(rc_arr[0]), int(rc_arr[1]), int(rc_arr[2]))

	for av in ant_list:
		var ad: Dictionary = av as Dictionary
		var caste: int = int(ad.get("caste", GameConstants.AntCaste.WORKER))
		var pos_arr: Array = ad.get("pos", [float(GameConstants.QUEEN_POS.x) + 0.5, float(GameConstants.QUEEN_POS.y), float(GameConstants.QUEEN_POS.z) + 0.5]) as Array
		var pos: Vector3 = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		var cell: Vector3i = pathfinder.world_to_cell(pos)
		var ant: AntUnit = _spawn_ant(caste, cell)
		if ant != null:
			ant.position = pos
			var saved_t: int = int(ad.get("tier", ant.tier))
			if saved_t != ant.tier:
				ant.apply_tier(saved_t)
			ant.hp = clampf(float(ad.get("hp", ant.max_hp)), 1.0, ant.max_hp)
			ant.hunger = clampf(float(ad.get("hunger", 0.0)), 0.0, 100.0)
			var ckey: String = str(ad.get("carrying_key", ""))
			var camt: float = float(ad.get("carrying_amount", 0.0))
			if ckey != "" and camt > 0.05:
				ant.set_carry(ckey, camt)
			ant.carrying_bonus_resin = float(ad.get("carrying_bonus_resin", 0.0))
			ant.carrying_bonus_meat = float(ad.get("carrying_bonus_meat", 0.0))
			var cex: Dictionary = ad.get("carrying_extras", {}) as Dictionary
			for ek in cex.keys():
				ant.carrying_extras[str(ek)] = float(cex[ek])

	for brv in brood_list:
		var brd: Dictionary = brv as Dictionary
		var b_caste: int = int(brd.get("caste", GameConstants.AntCaste.WORKER))
		var b_dur: float = maxf(1.0, float(brd.get("duration", GameConstants.get_brood_duration(b_caste, int(brd.get("tier", 1))))))
		var b_prog: float = clampf(float(brd.get("progress", 0.0)), 0.0, b_dur * 0.98)
		var entry: Dictionary = _enqueue_brood(b_caste, b_prog / b_dur)
		entry["tier"] = int(brd.get("tier", entry["tier"]))
		entry["duration"] = b_dur
		entry["progress"] = b_prog
		entry["tend_timer"] = float(brd.get("tend_timer", 0.0))
		entry["milk_cooldown"] = float(brd.get("milk_cooldown", 0.0))
		var bc_arr: Array = brd.get("cell", []) as Array
		if bc_arr.size() >= 3:
			var bcell: Vector3i = Vector3i(int(bc_arr[0]), int(bc_arr[1]), int(bc_arr[2]))
			entry["cell"] = bcell
			var bn: Node3D = entry.get("node") as Node3D
			if is_instance_valid(bn):
				var bid_i: int = int(entry["id"])
				var ang: float = float(bid_i) * 2.3999632
				var rad: float = 0.14 + float(bid_i % 4) * 0.06
				var wx: float = float(bcell.x) + 0.5 + cos(ang) * rad
				var wz: float = float(bcell.z) + 0.5 + sin(ang) * rad
				bn.position = Vector3(wx, get_ground_y_at(wx, wz, bcell.y), wz)

	for _i in range(12):
		_spawn_random_prey(-1, true)
	for _i in range(16):
		_spawn_random_prey(-1, false)

	_init_milestones()
	var saved_ms: Array = c_data.get("milestones", []) as Array
	if not saved_ms.is_empty():
		var ms_typed: Array[Dictionary] = []
		for mv in saved_ms:
			var md: Dictionary = mv as Dictionary
			ms_typed.append({"id": str(md.get("id", "")), "label": str(md.get("label", "")), "done": bool(md.get("done", false))})
		milestones = ms_typed

	set_slice_y(current_slice_y)
	room_mgr.mark_stockpiles_dirty()
	room_mgr.update_stockpile_visuals(1.0, resources, storage_caps)

	resources_changed.emit(resources, storage_caps)
	caste_tiers_changed.emit(caste_tiers)
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	skills_changed.emit(unlocked_skills)
	room_skills_changed.emit(unlocked_room_skills)
	_emit_pop()
	orders_changed.emit()
	milestone_updated.emit(milestones)
	event_logged.emit("Loaded Day %d %s colony!" % [day_count, str(AntRaceData.get_race(race_id).get("short_name", "Ants"))])
	return true

func _clear_entities() -> void:
	_pending_path_ants.clear()
	if pathfinder != null:
		pathfinder.wait_all_async_paths()
	for a in ants:
		if is_instance_valid(a):
			a.queue_free()
	ants.clear()
	for b in brood_items:
		var bn: Node3D = b.get("node") as Node3D
		if is_instance_valid(bn):
			bn.queue_free()
	brood_items.clear()
	for p in preys:
		if is_instance_valid(p):
			p.queue_free()
	preys.clear()
	for fx in _fx_particles:
		var m: MeshInstance3D = fx.get("node") as MeshInstance3D
		if is_instance_valid(m):
			m.queue_free()
	_fx_particles.clear()

func _on_rooms_changed() -> void:
	recompute_caps()
	_relocate_brood_to_nursery()
	resources_changed.emit(resources, storage_caps)
	caste_tiers_changed.emit(caste_tiers)
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	skills_changed.emit(unlocked_skills)
	room_skills_changed.emit(unlocked_room_skills)
	_emit_pop()

func _relocate_brood_to_nursery() -> void:
	if room_mgr == null or brood_items.is_empty():
		return
	var n_cells: Array[Vector3i] = room_mgr.get_room_cells(GameConstants.RoomType.NURSERY)
	if n_cells.is_empty():
		return
	var counts: Dictionary = {}
	for b in brood_items:
		var bc: Vector3i = b["cell"] as Vector3i
		counts[bc] = int(counts.get(bc, 0)) + 1
	for b2 in brood_items:
		var cur_c: Vector3i = b2["cell"] as Vector3i
		if room_mgr.get_room_type_at(cur_c) == GameConstants.RoomType.NURSERY:
			continue
		var best_c: Vector3i = n_cells[0]
		var best_n: int = 999999
		for nc in n_cells:
			var cn: int = int(counts.get(nc, 0))
			if cn < best_n:
				best_n = cn
				best_c = nc
		counts[cur_c] = maxi(0, int(counts.get(cur_c, 0)) - 1)
		counts[best_c] = int(counts.get(best_c, 0)) + 1
		b2["cell"] = best_c
		var bn: Node3D = b2.get("node") as Node3D
		if is_instance_valid(bn):
			var bid_i: int = int(b2["id"])
			var ang: float = float(bid_i) * 2.3999632
			var rad: float = 0.14 + float(bid_i % 4) * 0.06
			var wx: float = float(best_c.x) + 0.5 + cos(ang) * rad
			var wz: float = float(best_c.z) + 0.5 + sin(ang) * rad
			bn.position = Vector3(wx, get_ground_y_at(wx, wz, best_c.y), wz)
			var slice_ok: bool = (current_slice_y >= GameConstants.WORLD_Y - 1) or (best_c.y <= current_slice_y)
			var chunk_ok: bool = world.is_world_pos_in_active_chunk(bn.position) if world != null else true
			bn.visible = slice_ok and chunk_ok

func recompute_caps() -> void:
	var old_hb: Dictionary = hall_bonuses.duplicate()
	_recompute_hall_bonuses()
	storage_caps = room_mgr.compute_storage_caps(race_id, skill_bonuses, room_skill_bonuses)
	_clamp_resources()
	if old_hb != hall_bonuses:
		for a in ants:
			if is_instance_valid(a):
				a.refresh_stats()

func _recompute_hall_bonuses() -> void:
	var ha: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_A) if room_mgr != null else 0
	var hb: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_B) if room_mgr != null else 0
	var out: Dictionary = {
		"hp_mult": 1.0,
		"dmg_mult": 1.0,
		"dig_build_mult": 1.0,
		"harvest_mult": 1.0,
		"bonus_lifesteal": 0.0,
		"fungus_growth_mult": 1.0,
		"refine_mult": 1.0,
		"brood_speed_mult": 1.0,
		"venom_bonus_add": 0.0,
	}
	match race_id:
		GameConstants.AntRace.MUSHROOM:
			out["fungus_growth_mult"] = 1.0 + minf(0.60, float(ha) * 0.12)
		GameConstants.AntRace.NECTAR:
			out["refine_mult"] = 1.0 + minf(1.25, float(ha) * 0.25)
			out["harvest_mult"] = 1.0 + minf(0.40, float(hb) * 0.10)
		GameConstants.AntRace.VAMPIRE:
			out["bonus_lifesteal"] = minf(0.16, float(ha) * 0.04)
			out["dmg_mult"] = 1.0 + minf(0.24, float(ha) * 0.06)
			out["brood_speed_mult"] = 1.0 + minf(0.60, float(hb) * 0.15)
		GameConstants.AntRace.RED:
			out["venom_bonus_add"] = minf(0.24, float(ha) * 0.06)
			out["dig_build_mult"] = 1.0 + minf(0.32, float(hb) * 0.08)
			out["dmg_mult"] = 1.0 + minf(0.24, float(hb) * 0.06)
		GameConstants.AntRace.BLACK:
			out["dig_build_mult"] = 1.0 + minf(0.50, float(ha) * 0.10)
			out["hp_mult"] = 1.0 + minf(0.40, float(hb) * 0.08)
	hall_bonuses = out

func _clamp_resources() -> void:
	storage_full_flags.clear()
	for k in GameConstants.RES_KEYS:
		var cap: float = float(storage_caps.get(k, 50))
		var val: float = float(resources.get(k, 0.0))
		if val >= cap:
			resources[k] = cap
			storage_full_flags[k] = true
		else:
			storage_full_flags[k] = false

func get_resource_int(key: String) -> int:
	return int(floorf(float(resources.get(key, 0.0))))

func get_cap_int(key: String) -> int:
	return int(storage_caps.get(key, 50))

func is_storage_full(key: String) -> bool:
	return bool(storage_full_flags.get(key, false))

func deposit_resource(key: String, amount: float) -> float:
	if not resources.has(key) or amount <= 0.0:
		return 0.0
	var cur: float = float(resources[key])
	var cap: float = float(storage_caps.get(key, 50))
	var accepted: float = maxf(0.0, minf(amount, cap - cur))
	resources[key] = cur + accepted
	if key == "food" and accepted > 0.0:
		total_food_gathered += accepted
	if resources[key] >= cap - 0.01:
		if not bool(storage_full_flags.get(key, false)):
			event_logged.emit("%s storage FULL! Build more rooms." % str(GameConstants.RES_LABELS.get(key, key)))
		storage_full_flags[key] = true
	else:
		storage_full_flags[key] = false
	_resources_dirty = true
	mark_stockpiles_dirty()
	return accepted

func mark_stockpiles_dirty() -> void:
	if room_mgr != null:
		room_mgr.mark_stockpiles_dirty()

func can_afford(cost: Dictionary) -> bool:
	for k in cost.keys():
		if float(resources.get(k, 0.0)) < float(cost[k]):
			return false
	return true

func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for k in cost.keys():
		resources[k] = maxf(0.0, float(resources.get(k, 0.0)) - float(cost[k]))
		storage_full_flags[k] = false
	mark_stockpiles_dirty()
	resources_changed.emit(resources, storage_caps)
	return true

func get_max_rooms() -> int:
	return GameConstants.get_max_rooms_for_queen(queen_level) + int(skill_bonuses.get("extra_max_rooms", 0)) + int(room_skill_bonuses.get("stor_extra_rooms", 0))

func get_max_room_size() -> int:
	return GameConstants.get_max_room_size_for_queen(queen_level) + int(skill_bonuses.get("extra_max_room_size", 0)) + int(room_skill_bonuses.get("stor_extra_size", 0))

func has_room_skill(skill_id: String) -> bool:
	return bool(unlocked_room_skills.get(skill_id, false))

func can_unlock_room_skill(skill_id: String) -> bool:
	if has_room_skill(skill_id):
		return false
	if not SkillTreeData.is_room_prereq_met(skill_id, unlocked_room_skills):
		return false
	var cost: Dictionary = SkillTreeData.get_room_skill_cost(skill_id, race_id)
	return not cost.is_empty() and can_afford(cost)

func unlock_room_skill(skill_id: String) -> bool:
	var sd: Dictionary = SkillTreeData.get_room_skill(skill_id)
	if sd.is_empty() or has_room_skill(skill_id):
		return false
	if not SkillTreeData.is_room_prereq_met(skill_id, unlocked_room_skills):
		return false
	var cost: Dictionary = SkillTreeData.get_room_skill_cost(skill_id, race_id)
	if cost.is_empty() or not spend(cost):
		event_logged.emit("Need more resources to unlock %s." % str(sd.get("name", skill_id)))
		return false
	unlocked_room_skills[skill_id] = true
	room_skill_bonuses = SkillTreeData.compute_room_bonuses(unlocked_room_skills)
	recompute_caps()
	for a in ants:
		if is_instance_valid(a):
			a.refresh_stats()
	spawn_fx(pathfinder.cell_to_world_pos(GameConstants.QUEEN_POS) + Vector3(0.0, 0.55, 0.0), Color(0.56, 0.96, 0.68), 3)
	event_logged.emit("Unlocked room skill: %s!" % str(sd.get("name", skill_id)))
	room_skills_changed.emit(unlocked_room_skills)
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	_emit_pop()
	resources_changed.emit(resources, storage_caps)
	return true

func has_skill(skill_id: String) -> bool:
	return bool(unlocked_skills.get(skill_id, false))

func can_unlock_skill(skill_id: String) -> bool:
	if has_skill(skill_id):
		return false
	if not SkillTreeData.is_prereq_met(skill_id, unlocked_skills):
		return false
	var cost: Dictionary = SkillTreeData.get_skill_cost(skill_id, race_id)
	return not cost.is_empty() and can_afford(cost)

func get_affordable_skill_count() -> int:
	var n: int = 0
	for sid in SkillTreeData.SKILLS.keys():
		if can_unlock_skill(str(sid)):
			n += 1
	return n

func unlock_skill(skill_id: String) -> bool:
	var sd: Dictionary = SkillTreeData.get_skill(skill_id)
	if sd.is_empty() or has_skill(skill_id):
		return false
	if not SkillTreeData.is_prereq_met(skill_id, unlocked_skills):
		return false
	var cost: Dictionary = SkillTreeData.get_skill_cost(skill_id, race_id)
	if cost.is_empty() or not spend(cost):
		event_logged.emit("Need more resources to unlock %s." % str(sd.get("name", skill_id)))
		return false
	unlocked_skills[skill_id] = true
	skill_bonuses = SkillTreeData.compute_bonuses(unlocked_skills)
	recompute_caps()
	for a in ants:
		if is_instance_valid(a):
			a.refresh_stats()
	spawn_fx(pathfinder.cell_to_world_pos(GameConstants.QUEEN_POS) + Vector3(0.0, 0.55, 0.0), Color(0.98, 0.84, 0.30), 3)
	event_logged.emit("Unlocked skill: %s!" % str(sd.get("name", skill_id)))
	skills_changed.emit(unlocked_skills)
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	_emit_pop()
	resources_changed.emit(resources, storage_caps)
	return true

func get_built_room_count() -> int:
	return room_mgr.get_built_room_count() if room_mgr != null else 0

func get_queen_upgrade_cost() -> Dictionary:
	var next_lv: int = queen_level + 1
	if next_lv > GameConstants.MAX_QUEEN_LEVEL:
		return {}
	return AntRaceData.get_adjusted_cost(GameConstants.get_queen_upgrade_cost(next_lv), race_id)

func upgrade_queen_level() -> bool:
	if queen_level >= GameConstants.MAX_QUEEN_LEVEL:
		return false
	var cost: Dictionary = get_queen_upgrade_cost()
	if cost.is_empty() or not spend(cost):
		event_logged.emit("Need more resources to level up Queen to Lv %d." % (queen_level + 1))
		return false
	queen_level += 1
	for a in ants:
		if is_instance_valid(a) and a.caste == GameConstants.AntCaste.QUEEN:
			a.apply_queen_level(queen_level)
			if a.visible:
				spawn_fx(a.position + Vector3(0.0, 0.55, 0.0), Color(1.0, 0.84, 0.28), 3)
	var q_info: Dictionary = GameConstants.get_queen_level_info(queen_level)
	event_logged.emit("Queen ascended to Lv %d (%s) — Max Rooms: %d, Max Size: %d tiles!" % [queen_level, str(q_info.get("title", "")), get_max_rooms(), get_max_room_size()])
	queen_level_changed.emit(queen_level, get_built_room_count(), get_max_rooms(), get_max_room_size())
	return true

func get_caste_tier(caste: int) -> int:
	return int(caste_tiers.get(caste, 1))

func get_tier_upgrade_cost(caste: int) -> Dictionary:
	var next_t: int = get_caste_tier(caste) + 1
	if next_t > GameConstants.MAX_CASTE_TIER:
		return {}
	var base: Dictionary = GameConstants.get_tier_upgrade_cost(caste, next_t)
	return AntRaceData.get_adjusted_cost(base, race_id)

func upgrade_caste_tier(caste: int) -> bool:
	var cur_t: int = get_caste_tier(caste)
	if cur_t >= GameConstants.MAX_CASTE_TIER:
		return false
	var cost: Dictionary = get_tier_upgrade_cost(caste)
	if cost.is_empty() or not spend(cost):
		var role_nm: String = GameConstants.get_caste_role_name(caste, race_id)
		event_logged.emit("Need more resources to upgrade %s to T%d." % [role_nm, cur_t + 1])
		return false
	var next_t: int = cur_t + 1
	caste_tiers[caste] = next_t
	var sparks: int = 0
	for a in ants:
		if is_instance_valid(a) and a.caste == caste:
			a.apply_tier(next_t)
			if sparks < 5 and a.visible:
				spawn_fx(a.position + Vector3(0.0, 0.35, 0.0), Color(0.98, 0.80, 0.28), 2)
				sparks += 1
	var t_info: Dictionary = GameConstants.get_caste_tier_info(caste, next_t)
	event_logged.emit("Promoted %ss to T%d (%s)!" % [GameConstants.get_caste_role_name(caste, race_id), next_t, str(t_info.get("name", "T%d" % next_t))])
	caste_tiers_changed.emit(caste_tiers)
	return true

func get_caste_cost(caste: int) -> Dictionary:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var t_info: Dictionary = GameConstants.get_caste_tier_info(caste, get_caste_tier(caste))
	var hm: float = float(t_info.get("hatch_mult", 1.0))
	var hc_m: float = float(room_skill_bonuses.get("nurs_hatch_cost_mult", 1.0))
	match caste:
		GameConstants.AntCaste.WORKER:
			return {"food": maxi(6, int(round(14.0 * hm * hc_m)))}
		GameConstants.AntCaste.SPECIALIST:
			return {
				"food": maxi(8, int(round(22.0 * hm * hc_m))),
				"resin": maxi(2, int(round(3.0 * hm))),
			}
		GameConstants.AntCaste.SOLDIER:
			var sc: float = float(race.get("soldier_cost_mult", 1.0))
			return {"food": maxi(8, int(round(24.0 * sc * hm * hc_m)))}
		GameConstants.AntCaste.UTILITY, GameConstants.AntCaste.APEX:
			var ci: Dictionary = GameConstants.get_race_caste_info(race_id, caste)
			var raw_c: Dictionary = ci.get("cost", {"food": 24}) as Dictionary
			var scaled: Dictionary = {}
			for rk in raw_c.keys():
				var rks: String = str(rk)
				var f_mul: float = hc_m if rks == "food" else 1.0
				scaled[rks] = maxi(1, int(round(float(raw_c[rk]) * hm * f_mul)))
			return AntRaceData.get_adjusted_cost(scaled, race_id, true)
		_:
			return {"food": maxi(6, int(round(14.0 * hc_m)))}

func get_pop_counts() -> Dictionary:
	var total: int = 0
	var workers: int = 0
	var farmers: int = 0
	var soldiers: int = 0
	var unit_a: int = 0
	var unit_b: int = 0
	var hungry_cnt: int = 0
	for a in ants:
		if is_instance_valid(a):
			total += 1
			if a.caste != GameConstants.AntCaste.QUEEN and a.hunger >= AntUnit.HUNGER_EAT_THRESHOLD:
				hungry_cnt += 1
			if a.caste == GameConstants.AntCaste.WORKER:
				workers += 1
			elif a.caste == GameConstants.AntCaste.SPECIALIST:
				farmers += 1
			elif a.caste == GameConstants.AntCaste.SOLDIER:
				soldiers += 1
			elif a.caste == GameConstants.AntCaste.UTILITY:
				unit_a += 1
			elif a.caste == GameConstants.AntCaste.APEX:
				unit_b += 1
	var brood_cnt: int = brood_items.size()
	var soldiers_brood: int = 0
	var unit_a_brood: int = 0
	var unit_b_brood: int = 0
	for b in brood_items:
		var bc: int = int(b.get("caste", -1))
		if bc == GameConstants.AntCaste.SOLDIER:
			soldiers_brood += 1
		elif bc == GameConstants.AntCaste.UTILITY:
			unit_a_brood += 1
		elif bc == GameConstants.AntCaste.APEX:
			unit_b_brood += 1
	return {
		"pop": total,
		"pop_cap": int(storage_caps.get("pop", 8)),
		"brood": brood_cnt,
		"pop_reserved": total + brood_cnt,
		"workers": workers,
		"farmers": farmers,
		"soldiers": soldiers,
		"soldiers_brood": soldiers_brood,
		"soldiers_reserved": soldiers + soldiers_brood,
		"soldier_cap": int(storage_caps.get("soldier", 2)),
		"unit_a": unit_a,
		"unit_a_brood": unit_a_brood,
		"unit_a_reserved": unit_a + unit_a_brood,
		"unit_a_cap": int(storage_caps.get("unit_a", 0)),
		"unit_b": unit_b,
		"unit_b_brood": unit_b_brood,
		"unit_b_reserved": unit_b + unit_b_brood,
		"unit_b_cap": int(storage_caps.get("unit_b", 0)),
		"hungry": hungry_cnt,
	}

func _brood_stage_for(ratio: float) -> int:
	if ratio < 0.35:
		return 0
	if ratio < 0.72:
		return 1
	return 2

func _pick_brood_cell() -> Vector3i:
	var counts: Dictionary = {}
	for b in brood_items:
		var bc: Vector3i = b["cell"] as Vector3i
		counts[bc] = int(counts.get(bc, 0)) + 1

	var cands: Array[Vector3i] = room_mgr.get_room_cells(GameConstants.RoomType.NURSERY) if room_mgr != null else []
	if cands.is_empty() and room_mgr != null:
		var q_cells: Array[Vector3i] = room_mgr.get_room_cells(GameConstants.RoomType.QUEEN_CHAMBER)
		for qc in q_cells:
			if qc != GameConstants.QUEEN_POS:
				cands.append(qc)
	if cands.is_empty():
		return GameConstants.QUEEN_POS

	var best: Vector3i = cands[0]
	var best_cnt: int = 999999
	for c in cands:
		var n: int = int(counts.get(c, 0))
		if n < best_cnt:
			best_cnt = n
			best = c
	return best

func _enqueue_brood(caste: int, init_ratio: float = 0.0) -> Dictionary:
	var tier: int = get_caste_tier(caste)
	var dur: float = GameConstants.get_brood_duration(caste, tier)
	var prog: float = dur * clampf(init_ratio, 0.0, 0.95)
	var stage: int = _brood_stage_for(prog / maxf(0.1, dur))
	var cell: Vector3i = _pick_brood_cell()
	var bid: int = _next_brood_id
	_next_brood_id += 1

	var ang: float = float(bid) * 2.3999632
	var rad: float = 0.14 + float(bid % 4) * 0.06
	var wx: float = float(cell.x) + 0.5 + cos(ang) * rad
	var wz: float = float(cell.z) + 0.5 + sin(ang) * rad
	var gy: float = get_ground_y_at(wx, wz, cell.y)

	var node: Node3D = AntMeshBuilder.build_brood_visual(stage, caste)
	node.name = "Brood_%d" % bid
	node.position = Vector3(wx, gy, wz)
	node.rotation.y = ang
	if is_instance_valid(brood_root):
		brood_root.add_child(node)
	var slice_ok: bool = (current_slice_y >= GameConstants.WORLD_Y - 1) or (cell.y <= current_slice_y)
	var chunk_ok: bool = world.is_world_pos_in_active_chunk(node.position) if world != null else true
	node.visible = slice_ok and chunk_ok

	var entry: Dictionary = {
		"id": bid,
		"caste": caste,
		"tier": tier,
		"progress": prog,
		"duration": dur,
		"stage": stage,
		"cell": cell,
		"node": node,
		"tend_timer": 0.0,
		"milk_cooldown": 0.0,
	}
	brood_items.append(entry)
	_emit_pop()
	return entry

func hatch_ant(caste: int, pay_cost: bool = true) -> bool:
	var counts: Dictionary = get_pop_counts()
	if int(counts["pop_reserved"]) >= GameConstants.MAX_ANT_POPULATION:
		event_logged.emit("Maximum colony limit (%d ants) reached!" % GameConstants.MAX_ANT_POPULATION)
		return false
	if int(counts["pop_reserved"]) >= int(counts["pop_cap"]):
		event_logged.emit("Population cap reached! Build a Brood Nursery.")
		return false
	if caste == GameConstants.AntCaste.SOLDIER and int(counts["soldiers_reserved"]) >= int(counts["soldier_cap"]):
		event_logged.emit("Soldier limit reached! Build a Guard Barracks.")
		return false
	if caste == GameConstants.AntCaste.UTILITY and int(counts["unit_a_reserved"]) >= int(counts["unit_a_cap"]):
		event_logged.emit("%s limit reached! Build a %s." % [GameConstants.get_caste_role_name(caste, race_id), GameConstants.get_room_name(GameConstants.RoomType.HALL_A, race_id)])
		return false
	if caste == GameConstants.AntCaste.APEX and int(counts["unit_b_reserved"]) >= int(counts["unit_b_cap"]):
		event_logged.emit("%s limit reached! Build a %s." % [GameConstants.get_caste_role_name(caste, race_id), GameConstants.get_room_name(GameConstants.RoomType.HALL_B, race_id)])
		return false
	var cost: Dictionary = get_caste_cost(caste)
	if pay_cost and not spend(cost):
		return false

	var entry: Dictionary = _enqueue_brood(caste, 0.0)
	var bcell: Vector3i = entry["cell"] as Vector3i
	spawn_fx(pathfinder.cell_to_world_pos(bcell) + Vector3(0.0, 0.22, 0.0), Color(0.98, 0.92, 0.72), 1)
	return true

func _spawn_ant(caste: int, cell: Vector3i) -> AntUnit:
	if ants.size() >= GameConstants.MAX_ANT_POPULATION:
		return null
	var ant: AntUnit = AntUnit.new()
	ant.name = "Ant_%d" % _next_ant_id
	ants_root.add_child(ant)
	var spawn_lvl: int = queen_level if caste == GameConstants.AntCaste.QUEEN else get_caste_tier(caste)
	ant.setup(_next_ant_id, race_id, caste, self, world, pathfinder, cell, spawn_lvl)
	ant.died.connect(_on_ant_died)
	ant.update_slice_visibility(current_slice_y)
	_next_ant_id += 1
	ants.append(ant)
	return ant

func _on_ant_died(ant: AntUnit) -> void:
	spawn_fx(ant.position + Vector3(0.0, 0.2, 0.0), Color(0.85, 0.16, 0.18), 2)
	ants.erase(ant)
	ant.queue_free()
	_emit_pop()

func _emit_pop() -> void:
	var c: Dictionary = get_pop_counts()
	population_changed.emit(int(c["pop"]), int(c["pop_cap"]), int(c["soldiers"]), int(c["soldier_cap"]))

func _spawn_random_prey(forced_type: int = -1, prefer_near: bool = false) -> void:
	var ptype: int = forced_type
	if ptype < 0:
		var r: float = randf()
		if r < 0.22:
			ptype = GameConstants.PreyType.GRUB
		elif r < 0.39:
			ptype = GameConstants.PreyType.TERMITE
		elif r < 0.54:
			ptype = GameConstants.PreyType.CRICKET
		elif r < 0.67:
			ptype = GameConstants.PreyType.LADYBUG
		elif r < 0.80:
			ptype = GameConstants.PreyType.BEETLE
		elif r < 0.89:
			ptype = GameConstants.PreyType.SPIDER
		elif r < 0.95:
			ptype = GameConstants.PreyType.MANTIS
		else:
			ptype = GameConstants.PreyType.SCORPION

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var x: int = 0
	var z: int = 0
	if GameConstants.is_prey_titan(ptype):
		var tang: float = randf() * TAU
		var tdist: float = randf_range(22.0, 42.0)
		x = int(round(float(ent.x) + cos(tang) * tdist))
		z = int(round(float(ent.z) + sin(tang) * tdist))
	elif prefer_near:
		var ang: float = randf() * TAU
		var dist: float = randf_range(8.0, 25.0)
		x = int(round(float(ent.x) + cos(ang) * dist))
		z = int(round(float(ent.z) + sin(ang) * dist))
	else:
		var ang2: float = randf() * TAU
		var dist2: float = randf_range(16.0, 52.0)
		x = int(round(float(ent.x) + cos(ang2) * dist2))
		z = int(round(float(ent.z) + sin(ang2) * dist2))
	if not GameConstants.is_prey_titan(ptype) and Vector2(float(x) - float(ent.x), float(z) - float(ent.z)).length() < 4.5:
		x = ent.x - 10 if randf() > 0.5 else ent.x + 10
		z = ent.z - 2
	var sy: int = world.get_surface_y(x, z)
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1)
	var spawn_pos: Vector3 = Vector3(float(x) + 0.5, fy, float(z) + 0.5)

	var p: PreyCreature = PreyCreature.new()
	p.name = "Prey_%d" % _next_prey_id
	prey_root.add_child(p)
	p.setup(_next_prey_id, ptype, world, spawn_pos)
	p.died.connect(_on_prey_died)
	p.update_visibility(current_slice_y, world)
	_next_prey_id += 1
	preys.append(p)

func _on_prey_died(p: PreyCreature) -> void:
	total_prey_hunted += 1
	if p.is_titan:
		event_logged.emit("TITAN SLAIN! Brought down a %s — huge meat & resin feast!" % p.prey_label)
		spawn_fx(p.position + Vector3(0.0, 0.55, 0.0), Color(1.0, 0.72, 0.22), 6)
	else:
		event_logged.emit("Hunted a %s! Hauling meat." % p.prey_label)
		spawn_fx(p.position + Vector3(0.0, 0.3, 0.0), Color(0.95, 0.25, 0.28), 3)

func _ensure_dig_frontier() -> void:
	var tver: int = world.terrain_version if world != null else 0
	if not _dig_frontier_dirty and tver == _dig_frontier_tver:
		return
	_dig_frontier.clear()
	for k in dig_orders.keys():
		var c: Vector3i = k as Vector3i
		if pathfinder.has_any_adjacent_walkable(c, true):
			_dig_frontier.append(c)
	_dig_frontier_tver = tver
	_dig_frontier_dirty = false

# --- Player Designations ---
func toggle_dig_order(cell: Vector3i) -> bool:
	if not GameConstants.in_bounds(cell):
		return false
	var vt: int = world.get_voxel_v(cell)
	if not GameConstants.is_voxel_mineable(vt):
		return false
	if dig_orders.has(cell):
		return false
	_failed_order_until.erase(cell)
	dig_orders[cell] = 0.0
	_dig_frontier_dirty = true
	orders_changed.emit()
	return true

func add_dig_orders_batch(cells: Array[Vector3i]) -> int:
	var added: int = 0
	for cell in cells:
		if not GameConstants.in_bounds(cell) or cell.y <= 0:
			continue
		if dig_orders.has(cell):
			continue
		var vt: int = world.get_voxel_v(cell)
		if not GameConstants.is_voxel_mineable(vt):
			continue
		_failed_order_until.erase(cell)
		dig_orders[cell] = 0.0
		added += 1
	if added > 0:
		_dig_frontier_dirty = true
		orders_changed.emit()
	return added

func has_dig_order(cell: Vector3i) -> bool:
	return dig_orders.has(cell)

func progress_dig_order(cell: Vector3i, work: float, fx_pos: Vector3, miner: AntUnit = null) -> bool:
	if not dig_orders.has(cell):
		return false
	var vt: int = world.get_voxel_v(cell)
	if not GameConstants.is_voxel_mineable(vt):
		dig_orders.erase(cell)
		_dig_frontier_dirty = true
		orders_changed.emit()
		return true

	var cur: float = float(dig_orders[cell]) + work
	var req: float = GameConstants.get_voxel_hardness(vt)
	if randf() < 0.06:
		var vc: Color = (GameConstants.VOXEL_INFO.get(vt, {}) as Dictionary).get("color", Color(0.5, 0.35, 0.22))
		spawn_fx(Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5), vc, 1)

	if cur >= req:
		dig_orders.erase(cell)
		_dig_frontier_dirty = true
		var info: Dictionary = GameConstants.VOXEL_INFO.get(vt, {})
		var base_drops: Dictionary = info.get("drop", {})
		var drops: Dictionary = {}
		var my_mult: float = float(skill_bonuses.get("mine_yield_mult", 1.0)) if (vt == GameConstants.VoxelType.CLAY or vt == GameConstants.VoxelType.STONE or vt == GameConstants.VoxelType.ORE_RESIN) else 1.0
		for dk in base_drops.keys():
			drops[str(dk)] = float(base_drops[dk]) * my_mult
		if miner != null and is_instance_valid(miner) and not drops.is_empty():
			var any_room: bool = false
			for dk in drops.keys():
				if not is_storage_full(str(dk)):
					any_room = true
					break
			if any_room:
				var primary_key: String = ""
				for pref in ["resin", "stone", "soil"]:
					if drops.has(pref) and not is_storage_full(pref):
						primary_key = pref
						break
				if primary_key == "":
					for dk in drops.keys():
						var dks: String = str(dk)
						if not is_storage_full(dks):
							primary_key = dks
							break
				if primary_key == "":
					primary_key = str(drops.keys()[0])
				miner.carrying_extras.clear()
				miner.set_carry(primary_key, float(drops[primary_key]))
				for dk in drops.keys():
					var dks2: String = str(dk)
					if dks2 != primary_key:
						miner.carrying_extras[dks2] = float(drops[dk])
		else:
			for dk in drops.keys():
				deposit_resource(str(dk), float(drops[dk]))
		world.set_voxel(cell, GameConstants.VoxelType.AIR)
		total_voxels_mined += 1
		spawn_fx(fx_pos + Vector3(0.0, 0.25, 0.0), Color(0.76, 0.58, 0.36), 2)
		orders_changed.emit()
		return true

	dig_orders[cell] = cur
	return false

func place_build_order(cell: Vector3i, voxel_type: int) -> bool:
	if not GameConstants.in_bounds(cell) or cell.y <= 0:
		return false
	if not GameConstants.BUILDABLE_TYPES.has(voxel_type):
		return false
	if world.get_voxel_v(cell) != GameConstants.VoxelType.AIR:
		return false
	if build_orders.has(cell):
		return false

	var base_cost: Dictionary = (GameConstants.VOXEL_INFO.get(voxel_type, {}) as Dictionary).get("cost", {})
	var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id, false)
	if not spend(cost):
		event_logged.emit("Need resources to build %s." % GameConstants.get_voxel_name(voxel_type))
		return false

	_failed_order_until.erase(cell)
	build_orders[cell] = {"voxel_type": voxel_type, "progress": 0.0}
	orders_changed.emit()
	return true

func place_build_orders_batch(cells: Array[Vector3i], voxel_type: int) -> int:
	if not GameConstants.BUILDABLE_TYPES.has(voxel_type):
		return 0
	var base_cost: Dictionary = (GameConstants.VOXEL_INFO.get(voxel_type, {}) as Dictionary).get("cost", {})
	var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id, false)
	var placed: int = 0
	for cell in cells:
		if not GameConstants.in_bounds(cell) or cell.y <= 0:
			continue
		if build_orders.has(cell) or world.get_voxel_v(cell) != GameConstants.VoxelType.AIR:
			continue
		if not spend(cost):
			event_logged.emit("Need resources to build %s." % GameConstants.get_voxel_name(voxel_type))
			break
		_failed_order_until.erase(cell)
		build_orders[cell] = {"voxel_type": voxel_type, "progress": 0.0}
		placed += 1
	if placed > 0:
		orders_changed.emit()
	return placed

func has_build_order(cell: Vector3i) -> bool:
	return build_orders.has(cell)

func progress_build_order(cell: Vector3i, work: float, _fx_pos: Vector3) -> bool:
	if not build_orders.has(cell):
		return false
	var bo: Dictionary = build_orders[cell]
	var cur: float = float(bo.get("progress", 0.0)) + work
	if cur >= 2.0:
		var vt: int = int(bo.get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
		build_orders.erase(cell)
		world.set_voxel(cell, vt)
		total_voxels_built += 1
		# Safely push ONLY nearby ants out so builders never entomb themselves
		var cell_pos: Vector3 = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
		for a in ants:
			if is_instance_valid(a) and a.position.distance_squared_to(cell_pos) < 6.25:
				a.ensure_not_entombed()
		spawn_fx(cell_pos, Color(0.95, 0.78, 0.42), 2)
		orders_changed.emit()
		return true
	bo["progress"] = cur
	return false

func place_room_order(cell: Vector3i, rtype: int, log_errors: bool = true) -> bool:
	if not room_mgr.can_place_room(cell, rtype):
		return false
	var max_r: int = get_max_rooms()
	var projected_rooms: int = room_mgr.get_projected_room_count_after_place(cell, rtype)
	if projected_rooms > max_r:
		if log_errors:
			event_logged.emit("Room cap (%d/%d rooms) reached! Level up your Queen." % [get_built_room_count(), max_r])
		return false
	var max_sz: int = get_max_room_size()
	var projected_sz: int = room_mgr.get_projected_room_size_after_place(cell, rtype)
	if projected_sz > max_sz:
		if log_errors:
			event_logged.emit("Room size limit (%d tiles) reached! Level up your Queen for bigger rooms." % max_sz)
		return false
	var base_cost: Dictionary = (GameConstants.get_room_info_for_race(rtype, race_id)).get("cost", {})
	var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id)
	var rc_mult: float = float(skill_bonuses.get("room_cost_mult", 1.0))
	if rc_mult < 0.999:
		for ck in cost.keys():
			cost[ck] = maxi(1, int(ceil(float(cost[ck]) * rc_mult)))
	if not spend(cost):
		if log_errors:
			event_logged.emit("Not enough resources for %s." % GameConstants.get_room_name(rtype, race_id))
		return false
	var ok: bool = room_mgr.place_room_tile(cell, rtype)
	if ok:
		spawn_fx(Vector3(float(cell.x) + 0.5, float(cell.y) + 0.25, float(cell.z) + 0.5), (GameConstants.get_room_info_for_race(rtype, race_id)["color"] as Color), 2)
	return ok

func place_room_orders_batch(cells: Array[Vector3i], rtype: int) -> int:
	var placed: int = 0
	var logged_fail: bool = false
	for cell in cells:
		if place_room_order(cell, rtype, not logged_fail):
			placed += 1
		elif room_mgr.can_place_room(cell, rtype):
			logged_fail = true
	return placed

func clear_order_at(cell: Vector3i) -> void:
	var changed: bool = false
	if dig_orders.has(cell):
		dig_orders.erase(cell)
		_dig_frontier_dirty = true
		changed = true
	if build_orders.has(cell):
		var bo: Dictionary = build_orders[cell]
		var vt: int = int(bo.get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
		var base_cost: Dictionary = (GameConstants.VOXEL_INFO.get(vt, {}) as Dictionary).get("cost", {})
		var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id, false)
		for ck in cost.keys():
			deposit_resource(str(ck), float(cost[ck]))
		build_orders.erase(cell)
		changed = true
	if room_mgr.get_room_type_at(cell) != GameConstants.RoomType.NONE:
		room_mgr.remove_room_tile(cell)
	if changed:
		orders_changed.emit()

func clear_orders_batch(cells: Array[Vector3i]) -> int:
	var cleared: int = 0
	var room_cells: Array[Vector3i] = []
	for cell in cells:
		if dig_orders.has(cell):
			dig_orders.erase(cell)
			_dig_frontier_dirty = true
			cleared += 1
		if build_orders.has(cell):
			var bo: Dictionary = build_orders[cell]
			var vt: int = int(bo.get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
			var base_cost: Dictionary = (GameConstants.VOXEL_INFO.get(vt, {}) as Dictionary).get("cost", {})
			var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id, false)
			for ck in cost.keys():
				deposit_resource(str(ck), float(cost[ck]))
			build_orders.erase(cell)
			cleared += 1
		if room_mgr.get_room_type_at(cell) != GameConstants.RoomType.NONE:
			room_cells.append(cell)
	if not room_cells.is_empty():
		cleared += room_mgr.remove_room_tiles_batch(room_cells)
	if cleared > 0:
		orders_changed.emit()
	return cleared

func set_rally(cell: Vector3i) -> void:
	var walk: Vector3i = pathfinder.find_nearest_walkable(cell, 3)
	if walk.y >= 0:
		rally_active = true
		rally_cell = walk
		event_logged.emit("Pheromone rally placed at (%d, %d, %d)." % [walk.x, walk.y, walk.z])
		orders_changed.emit()

func clear_rally() -> void:
	rally_active = false
	rally_cell = Vector3i(-1, -1, -1)
	orders_changed.emit()

# --- Task Assignment & Race AI ---
func get_ant_speed_mult(p_race: int) -> float:
	if p_race == GameConstants.AntRace.VAMPIRE and GameConstants.is_night(day_time):
		return 1.24
	return 1.0

func get_combat_damage_mult(p_race: int, target_pos: Vector3) -> float:
	var mult: float = 1.0
	if p_race == GameConstants.AntRace.VAMPIRE and GameConstants.is_night(day_time):
		mult *= 1.28
	# Red Ant venom swarm bonus (+ Venom Brewery aura)
	if p_race == GameConstants.AntRace.RED:
		var allies_near: int = 0
		for a in ants:
			if is_instance_valid(a) and a.state == AntUnit.State.HUNTING and a.position.distance_to(target_pos) < 3.2:
				allies_near += 1
		var venom_step: float = 0.22 + float(hall_bonuses.get("venom_bonus_add", 0.0))
		mult *= 1.0 + maxf(0.0, float(allies_near - 1)) * venom_step
	# Barracks defense bonus
	var b_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.BARRACKS)
	mult *= 1.0 + minf(0.35, float(b_tiles) * 0.05)
	return mult

func assign_task_to_ant(ant: AntUnit) -> void:
	try_assign_task_to_ant(ant)

func _rebuild_claims_snapshot() -> void:
	_dig_claims.clear()
	_build_claims.clear()
	_stand_claims.clear()
	_fungi_feed_claims.clear()
	_fungi_harvest_claims.clear()
	_node_claims.clear()
	_prey_claims.clear()
	_brood_claims.clear()
	_drop_claims.clear()

	for a in ants:
		if not is_instance_valid(a):
			continue
		var st: int = a.state
		var pt: String = a.pending_task
		if st == AntUnit.State.DIGGING or (st == AntUnit.State.MOVE_TO_TASK and pt == "dig"):
			if a.target_cell.y >= 0:
				_dig_claims[a.target_cell] = int(_dig_claims.get(a.target_cell, 0)) + 1
			if a.stand_cell.y >= 0:
				_stand_claims[a.stand_cell] = int(_stand_claims.get(a.stand_cell, 0)) + 1
		elif st == AntUnit.State.BUILDING or (st == AntUnit.State.MOVE_TO_TASK and pt == "build"):
			if a.target_cell.y >= 0:
				_build_claims[a.target_cell] = int(_build_claims.get(a.target_cell, 0)) + 1
			if a.stand_cell.y >= 0:
				_stand_claims[a.stand_cell] = int(_stand_claims.get(a.stand_cell, 0)) + 1
		elif st == AntUnit.State.FEEDING_FUNGI or (st == AntUnit.State.MOVE_TO_TASK and pt == "feed_fungi"):
			if a.target_cell.y >= 0:
				_fungi_feed_claims[a.target_cell] = int(_fungi_feed_claims.get(a.target_cell, 0)) + 1
		elif st == AntUnit.State.HARVESTING_FUNGI or (st == AntUnit.State.MOVE_TO_TASK and pt == "harvest_fungi"):
			if a.target_cell.y >= 0:
				_fungi_harvest_claims[a.target_cell] = int(_fungi_harvest_claims.get(a.target_cell, 0)) + 1
		elif st == AntUnit.State.TENDING_BROOD or (st == AntUnit.State.MOVE_TO_TASK and pt == "tend_brood"):
			if a.target_brood_id >= 0:
				_brood_claims[a.target_brood_id] = int(_brood_claims.get(a.target_brood_id, 0)) + 1
		elif st == AntUnit.State.FORAGING or (st == AntUnit.State.MOVE_TO_TASK and pt == "forage"):
			if a.target_node_id >= 0:
				_node_claims[a.target_node_id] = int(_node_claims.get(a.target_node_id, 0)) + 1
		elif st == AntUnit.State.HUNTING or (st == AntUnit.State.MOVE_TO_TASK and pt == "hunt"):
			if a.target_prey != null and is_instance_valid(a.target_prey):
				var pid: int = a.target_prey.prey_id
				_prey_claims[pid] = int(_prey_claims.get(pid, 0)) + 1
		elif st == AntUnit.State.HAULING_DROP or (st == AntUnit.State.MOVE_TO_TASK and pt == "drop") or st == AntUnit.State.EATING or (st == AntUnit.State.MOVE_TO_TASK and pt == "eat"):
			if a.target_cell.y >= 0:
				_drop_claims[a.target_cell] = int(_drop_claims.get(a.target_cell, 0)) + 1

func _get_prey_squad_cap(p: PreyCreature) -> int:
	if p.is_dead:
		return 5 if p.is_titan else 2
	var base: int = 2
	if p.is_titan:
		base = 8
	elif p.prey_type == GameConstants.PreyType.BEETLE:
		base = 3
	elif p.prey_type == GameConstants.PreyType.SPIDER or p.prey_type == GameConstants.PreyType.MANTIS or p.prey_type == GameConstants.PreyType.SCORPION:
		base = 4
	if race_id == GameConstants.AntRace.RED:
		base += 1
	return base

func try_assign_task_to_ant(ant: AntUnit) -> bool:
	if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
		return false
	if world != null and world.terrain_version != _failed_order_tver:
		_failed_order_tver = world.terrain_version
		_failed_order_until.clear()
	if _claims_dirty_frame:
		_claims_dirty_frame = false
		_rebuild_claims_snapshot()

	ant.stand_cell = Vector3i(-1, -1, -1)
	var my_cell: Vector3i = ant.get_grid_cell()
	var race: Dictionary = AntRaceData.get_race(race_id)

	# 0. Hungry ants prioritize eating at Food Storage (or gathering food if empty!)
	if ant.hunger >= AntUnit.HUNGER_EAT_THRESHOLD:
		if can_ant_eat(ant):
			var eat_cell: Vector3i = get_drop_cell("food", ant.position)
			_paths_used_this_frame += 1
			if ant.command_move_to(eat_cell, AntUnit.State.EATING):
				ant.target_cell = eat_cell
				ant._eat_progress = 0.0
				return true
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return false
		else:
			if _hungry_log_timer <= 0.0:
				_hungry_log_timer = 25.0
				event_logged.emit("Ants are hungry! Food Storage is empty.")
			var h_econ: int = _try_assign_economy_task(ant, race)
			if h_econ == 1:
				return true
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return false

	var extra_role_tag: String = ""
	if ant.caste == GameConstants.AntCaste.UTILITY or ant.caste == GameConstants.AntCaste.APEX:
		extra_role_tag = str(GameConstants.get_race_caste_info(race_id, ant.caste).get("role_tag", ""))

	# 1. Warriors (SOLDIER) & combat/hybrid race units defend vs hostile rival raiders, siege rallied mounds, or hunt prey
	if ant.caste == GameConstants.AntCaste.SOLDIER or extra_role_tag == "combat" or extra_role_tag == "hybrid":
		if rival_mgr != null:
			var ent_pos_r: Vector3 = Vector3(float(GameConstants.ENTRANCE_POS.x) + 0.5, float(GameConstants.ENTRANCE_POS.y), float(GameConstants.ENTRANCE_POS.z) + 0.5)
			var search_org: Vector3 = Vector3(float(rally_cell.x) + 0.5, float(rally_cell.y), float(rally_cell.z) + 0.5) if rally_active else ent_pos_r
			var enemy_ra: Dictionary = rival_mgr.find_nearest_hostile_ant(search_org, 28.0)
			if not enemy_ra.is_empty():
				var er_cell: Vector3i = pathfinder.world_to_cell(enemy_ra["pos"] as Vector3)
				_paths_used_this_frame += 1
				if ant.command_move_to(er_cell, AntUnit.State.FIGHTING_RIVAL):
					ant.target_rival_ant_id = int(enemy_ra["id"])
					ant.target_rival_mound_id = -1
					return true
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return false
			if rally_active:
				var hm: Dictionary = rival_mgr.find_hostile_mound_near(search_org, 12.0)
				if not hm.is_empty():
					var hmc: Vector3i = hm["mound_cell"] as Vector3i
					_paths_used_this_frame += 1
					if ant.command_move_to(hmc, AntUnit.State.FIGHTING_RIVAL):
						ant.target_rival_ant_id = -1
						ant.target_rival_mound_id = int(hm["id"])
						return true
					if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
						return false
		var s_can_hunt: bool = bool(race.get("can_hunt_prey", false))
		var s_can_eat: bool = bool(race.get("can_eat_prey", true))
		var s_want_prey: bool = s_can_hunt and ((not is_storage_full("food")) if s_can_eat else (not is_storage_full("meat")))
		if s_want_prey and _try_assign_hunt(ant, true):
			return true
		if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
			return false
		if extra_role_tag == "hybrid" and race_id == GameConstants.AntRace.VAMPIRE:
			var h_b: Dictionary = _pick_brood_to_tend()
			if not h_b.is_empty() and float(resources.get("meat", 0.0)) >= 1.0:
				var hb_cell: Vector3i = h_b["cell"] as Vector3i
				var hb_id: int = int(h_b["id"])
				resources["meat"] = maxf(0.0, float(resources["meat"]) - 1.0)
				ant.set_carry("meat", 1.0)
				_paths_used_this_frame += 1
				if ant.command_move_to(hb_cell, AntUnit.State.TENDING_BROOD):
					if ant._waiting_for_path:
						ant.set_pending_refund({"meat": 1.0})
					ant.target_cell = hb_cell
					ant.target_brood_id = hb_id
					_brood_claims[hb_id] = int(_brood_claims.get(hb_id, 0)) + 1
					_resources_dirty = true
					return true
				deposit_resource("meat", 1.0)
				ant.clear_carry()
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return false
		if rally_active and randf() < 0.7:
			_paths_used_this_frame += 1
			ant.command_move_to(rally_cell, AntUnit.State.PATROL)
			return true

	# 2. Farmers (SPECIALIST) & forage/nurse race units prioritize economy BEFORE digging/building!
	var is_farmer: bool = (ant.caste == GameConstants.AntCaste.SPECIALIST) or extra_role_tag == "forage" or extra_role_tag == "nurse"
	if is_farmer:
		var farm_res: int = _try_assign_economy_task(ant, race)
		if farm_res == 1:
			return true
		if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
			return false
		if extra_role_tag == "nurse":
			var ha_cells: Array[Vector3i] = room_mgr.get_room_cells(GameConstants.RoomType.HALL_A)
			var n_tgt: Vector3i = ha_cells[0] if not ha_cells.is_empty() else GameConstants.QUEEN_POS
			_paths_used_this_frame += 1
			ant.command_move_to(n_tgt, AntUnit.State.PATROL)
			return true

	# 3. Player Dig Orders (uses exposed frontier cache + top-down preference for depth mining!)
	if not dig_orders.is_empty():
		_ensure_dig_frontier()
		if not _dig_frontier.is_empty():
			var best_dig: Vector3i = _pick_spread_order_cell(_dig_frontier, _dig_claims, ant.position, MAX_WORKERS_PER_DIG, true)
			if best_dig.y >= 0:
				var stand: Vector3i = pathfinder.find_adjacent_walkable(best_dig, my_cell, true, _stand_claims, true)
				if stand.y >= 0:
					_paths_used_this_frame += 1
					if ant.command_move_to(stand, AntUnit.State.DIGGING):
						ant.target_cell = best_dig
						ant.stand_cell = stand
						_dig_claims[best_dig] = int(_dig_claims.get(best_dig, 0)) + 1
						_stand_claims[stand] = int(_stand_claims.get(stand, 0)) + 1
						return true
					_failed_order_until[best_dig] = _sim_time + 2.5
					if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
						return false
				else:
					_failed_order_until[best_dig] = _sim_time + 2.5

	# 4. Player Build Orders (hard cap MAX_WORKERS_PER_BUILD per block)
	if not build_orders.is_empty():
		var best_build: Vector3i = _pick_spread_order_cell(build_orders.keys(), _build_claims, ant.position, MAX_WORKERS_PER_BUILD)
		if best_build.y >= 0:
			var stand_b: Vector3i = pathfinder.find_adjacent_walkable(best_build, my_cell, true, _stand_claims)
			if stand_b.y >= 0:
				_paths_used_this_frame += 1
				if ant.command_move_to(stand_b, AntUnit.State.BUILDING):
					ant.target_cell = best_build
					ant.stand_cell = stand_b
					var bvt: int = int((build_orders[best_build] as Dictionary).get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
					var b_mat: String = "stone" if bvt == GameConstants.VoxelType.BUILT_STONE else ("resin" if bvt == GameConstants.VoxelType.BUILT_RESIN else "soil")
					ant.set_build_carry_visual(b_mat)
					_build_claims[best_build] = int(_build_claims.get(best_build, 0)) + 1
					_stand_claims[stand_b] = int(_stand_claims.get(stand_b, 0)) + 1
					return true
				_failed_order_until[best_build] = _sim_time + 2.5
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return false
			else:
				_failed_order_until[best_build] = _sim_time + 2.5

	# 5. Workers/Warriors fallback to race economy loops when no dig/build slots remain
	if not is_farmer:
		var econ_res: int = _try_assign_economy_task(ant, race)
		if econ_res == 1:
			return true
		if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
			return false

	if rally_active:
		_paths_used_this_frame += 1
		ant.command_move_to(rally_cell, AntUnit.State.PATROL)
		return true

	var q_offset: Vector3i = Vector3i(
		GameConstants.QUEEN_POS.x + randi_range(-2, 2),
		GameConstants.QUEEN_POS.y,
		GameConstants.QUEEN_POS.z + randi_range(-2, 2)
	)
	if pathfinder.is_walkable(q_offset):
		_paths_used_this_frame += 1
		ant.command_move_to(q_offset, AntUnit.State.PATROL)
	return true

func _try_assign_economy_task(ant: AntUnit, race: Dictionary) -> int:
	# Returns 1 if assigned, 0 if no task available / budget spent
	var can_eat_prey: bool = bool(race.get("can_eat_prey", true))
	var low_food: bool = float(resources.get("food", 0.0)) < maxf(20.0, float(storage_caps.get("food", 50)) * 0.25)
	var farm_mode: String = str(race.get("farm_mode", "fungi"))
	var is_farmer: bool = (ant.caste == GameConstants.AntCaste.SPECIALIST)

	if farm_mode == "fungi" and bool(race.get("can_farm_fungi", false)):
		var ready_cell: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims)
		if ready_cell.y >= 0 and not is_storage_full("food"):
			_paths_used_this_frame += 1
			if ant.command_move_to(ready_cell, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = ready_cell
				_fungi_harvest_claims[ready_cell] = int(_fungi_harvest_claims.get(ready_cell, 0)) + 1
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		var hungry_cell: Vector3i = room_mgr.get_fungus_tile_needing_food(_fungi_feed_claims)
		if hungry_cell.y >= 0:
			if float(resources.get("leaves", 0.0)) >= 2.0:
				resources["leaves"] = maxf(0.0, float(resources["leaves"]) - 2.0)
				ant.set_carry("leaves", 2.0)
				_paths_used_this_frame += 1
				if ant.command_move_to(hungry_cell, AntUnit.State.FEEDING_FUNGI):
					if ant._waiting_for_path:
						ant.set_pending_refund({"leaves": 2.0})
					ant.target_cell = hungry_cell
					_fungi_feed_claims[hungry_cell] = int(_fungi_feed_claims.get(hungry_cell, 0)) + 1
					_resources_dirty = true
					return 1
				else:
					deposit_resource("leaves", 2.0)
					ant.clear_carry()
					if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
						return 0
			else:
				if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.LEAF_SHRUB]):
					return 1
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0
	elif farm_mode == "mites" and (is_farmer or randf() < 0.20):
		var m_ready: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims)
		if m_ready.y >= 0 and (not is_storage_full("food") or not is_storage_full("resin")):
			_paths_used_this_frame += 1
			if ant.command_move_to(m_ready, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = m_ready
				_fungi_harvest_claims[m_ready] = int(_fungi_harvest_claims.get(m_ready, 0)) + 1
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		var m_hungry: Vector3i = room_mgr.get_fungus_tile_needing_food(_fungi_feed_claims)
		if m_hungry.y >= 0:
			if float(resources.get("leaves", 0.0)) >= 1.0:
				resources["leaves"] = maxf(0.0, float(resources["leaves"]) - 1.0)
				ant.set_carry("leaves", 1.0)
				_paths_used_this_frame += 1
				if ant.command_move_to(m_hungry, AntUnit.State.FEEDING_FUNGI):
					if ant._waiting_for_path:
						ant.set_pending_refund({"leaves": 1.0})
					ant.target_cell = m_hungry
					_fungi_feed_claims[m_hungry] = int(_fungi_feed_claims.get(m_hungry, 0)) + 1
					_resources_dirty = true
					return 1
				deposit_resource("leaves", 1.0)
				ant.clear_carry()
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0
			elif not is_storage_full("leaves") and _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.LEAF_SHRUB]):
				return 1
			else:
				_paths_used_this_frame += 1
				if ant.command_move_to(m_hungry, AntUnit.State.FEEDING_FUNGI):
					if ant._waiting_for_path:
						ant.set_pending_refund({"leaves": 1.0})
					ant.target_cell = m_hungry
					_fungi_feed_claims[m_hungry] = int(_fungi_feed_claims.get(m_hungry, 0)) + 1
					return 1
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0
	elif farm_mode == "brood" and is_farmer:
		var best_b: Dictionary = _pick_brood_to_tend()
		if not best_b.is_empty() and float(resources.get("meat", 0.0)) >= 1.0:
			var b_cell: Vector3i = best_b["cell"] as Vector3i
			var b_id: int = int(best_b["id"])
			resources["meat"] = maxf(0.0, float(resources["meat"]) - 1.0)
			ant.set_carry("meat", 1.0)
			_paths_used_this_frame += 1
			if ant.command_move_to(b_cell, AntUnit.State.TENDING_BROOD):
				if ant._waiting_for_path:
					ant.set_pending_refund({"meat": 1.0})
				ant.target_cell = b_cell
				ant.target_brood_id = b_id
				_brood_claims[b_id] = int(_brood_claims.get(b_id, 0)) + 1
				_resources_dirty = true
				return 1
			else:
				deposit_resource("meat", 1.0)
				ant.clear_carry()
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0
		var v_ready: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims)
		if v_ready.y >= 0 and not is_storage_full("food"):
			_paths_used_this_frame += 1
			if ant.command_move_to(v_ready, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = v_ready
				_fungi_harvest_claims[v_ready] = int(_fungi_harvest_claims.get(v_ready, 0)) + 1
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		var v_hungry: Vector3i = room_mgr.get_fungus_tile_needing_food(_fungi_feed_claims)
		if v_hungry.y >= 0 and float(resources.get("meat", 0.0)) >= 2.0:
			resources["meat"] = maxf(0.0, float(resources["meat"]) - 2.0)
			ant.set_carry("meat", 2.0)
			_paths_used_this_frame += 1
			if ant.command_move_to(v_hungry, AntUnit.State.FEEDING_FUNGI):
				if ant._waiting_for_path:
					ant.set_pending_refund({"meat": 2.0})
				ant.target_cell = v_hungry
				_fungi_feed_claims[v_hungry] = int(_fungi_feed_claims.get(v_hungry, 0)) + 1
				_resources_dirty = true
				return 1
			else:
				deposit_resource("meat", 2.0)
				ant.clear_carry()
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0
	elif farm_mode == "beetles" and (is_farmer or room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims).y >= 0):
		var r_ready: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims)
		if r_ready.y >= 0 and (not is_storage_full("food") or not is_storage_full("meat")):
			_paths_used_this_frame += 1
			if ant.command_move_to(r_ready, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = r_ready
				_fungi_harvest_claims[r_ready] = int(_fungi_harvest_claims.get(r_ready, 0)) + 1
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		if is_farmer:
			var r_hungry: Vector3i = room_mgr.get_fungus_tile_needing_food(_fungi_feed_claims)
			if r_hungry.y >= 0 and float(resources.get("meat", 0.0)) >= 2.0:
				resources["meat"] = maxf(0.0, float(resources["meat"]) - 2.0)
				ant.set_carry("meat", 2.0)
				_paths_used_this_frame += 1
				if ant.command_move_to(r_hungry, AntUnit.State.FEEDING_FUNGI):
					if ant._waiting_for_path:
						ant.set_pending_refund({"meat": 2.0})
					ant.target_cell = r_hungry
					_fungi_feed_claims[r_hungry] = int(_fungi_feed_claims.get(r_hungry, 0)) + 1
					_resources_dirty = true
					return 1
				else:
					deposit_resource("meat", 2.0)
					ant.clear_carry()
					if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
						return 0
	elif farm_mode == "compost" and (is_farmer or room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims).y >= 0):
		var c_ready: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest(_fungi_harvest_claims)
		if c_ready.y >= 0 and (not is_storage_full("food") or not is_storage_full("resin")):
			_paths_used_this_frame += 1
			if ant.command_move_to(c_ready, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = c_ready
				_fungi_harvest_claims[c_ready] = int(_fungi_harvest_claims.get(c_ready, 0)) + 1
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		if is_farmer:
			var c_hungry: Vector3i = room_mgr.get_fungus_tile_needing_food(_fungi_feed_claims)
			if c_hungry.y >= 0:
				if float(resources.get("soil", 0.0)) >= 3.0 and float(resources.get("leaves", 0.0)) >= 2.0:
					resources["soil"] = maxf(0.0, float(resources["soil"]) - 3.0)
					resources["leaves"] = maxf(0.0, float(resources["leaves"]) - 2.0)
					ant.set_carry("leaves", 2.0)
					_paths_used_this_frame += 1
					if ant.command_move_to(c_hungry, AntUnit.State.FEEDING_FUNGI):
						if ant._waiting_for_path:
							ant.set_pending_refund({"soil": 3.0, "leaves": 2.0})
						ant.target_cell = c_hungry
						_fungi_feed_claims[c_hungry] = int(_fungi_feed_claims.get(c_hungry, 0)) + 1
						_resources_dirty = true
						return 1
					else:
						deposit_resource("soil", 3.0)
						deposit_resource("leaves", 2.0)
						ant.clear_carry()
						if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
							return 0
				elif float(resources.get("leaves", 0.0)) < 2.0 and not is_storage_full("leaves"):
					if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.LEAF_SHRUB]):
						return 1
					if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
						return 0

	# Universal Brood Nursery tending (non-Vampire races tend live brood free for +50%/+75% maturation speed!)
	if race_id != GameConstants.AntRace.VAMPIRE and not brood_items.is_empty() and room_mgr != null and room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY) > 0:
		var econ_role_tag: String = ""
		if ant.caste == GameConstants.AntCaste.UTILITY or ant.caste == GameConstants.AntCaste.APEX:
			econ_role_tag = str(GameConstants.get_race_caste_info(race_id, ant.caste).get("role_tag", ""))
		var wants_nurse: bool = is_farmer or econ_role_tag == "nurse" or (not low_food and dig_orders.is_empty() and ant.caste == GameConstants.AntCaste.WORKER and ant.ant_id % 3 == 0)
		if wants_nurse:
			var nb: Dictionary = _pick_brood_to_tend()
			if not nb.is_empty():
				var nbc: Vector3i = nb["cell"] as Vector3i
				var nbid: int = int(nb["id"])
				_paths_used_this_frame += 1
				if ant.command_move_to(nbc, AntUnit.State.TENDING_BROOD):
					ant.target_cell = nbc
					ant.target_brood_id = nbid
					_brood_claims[nbid] = int(_brood_claims.get(nbid, 0)) + 1
					return 1
				if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
					return 0

	# Deficit-aware deterministic Worker gathering lanes so no race resource goes uncollected
	if not low_food and ant.caste == GameConstants.AntCaste.WORKER:
		var lane: int = ant.ant_id % 4
		if lane == 0 and race_id != GameConstants.AntRace.VAMPIRE and bool(race.get("can_harvest_leaves", false)) and not is_storage_full("leaves") and float(resources.get("leaves", 0.0)) < maxf(12.0, float(storage_caps.get("leaves", 30)) * 0.45):
			if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.LEAF_SHRUB]):
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		elif lane == 1 and not is_storage_full("resin") and float(resources.get("resin", 0.0)) < maxf(6.0, float(storage_caps.get("resin", 20)) * 0.30):
			if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.RESIN_ROOT]):
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0
		elif lane == 2 and bool(race.get("can_hunt_prey", false)) and not can_eat_prey and not is_storage_full("meat") and float(resources.get("meat", 0.0)) < maxf(12.0, float(storage_caps.get("meat", 30)) * 0.50):
			if _try_assign_hunt(ant, false):
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0

	if bool(race.get("can_hunt_prey", false)):
		var want_hunt: bool = false
		if race_id == GameConstants.AntRace.VAMPIRE:
			var leaf_ratio: float = float(resources.get("leaves", 0.0)) / maxf(1.0, float(storage_caps.get("leaves", 30)))
			var food_ratio: float = float(resources.get("food", 0.0)) / maxf(1.0, float(storage_caps.get("food", 50)))
			var need_leaves: bool = false
			if not is_storage_full("leaves") and ant.caste == GameConstants.AntCaste.WORKER:
				if not low_food:
					need_leaves = (leaf_ratio < 0.50 and (ant.ant_id % 2 == 0)) or (leaf_ratio < 0.85 and (ant.ant_id % 3 == 0)) or (leaf_ratio < food_ratio * 0.55)
				else:
					need_leaves = (float(resources.get("leaves", 0.0)) < 6.0 and (ant.ant_id % 4 == 0))
			want_hunt = ((not is_storage_full("food")) or (not is_storage_full("meat"))) and (not need_leaves)
		elif not can_eat_prey:
			# Mushroom Ants hunt prey for Meat upgrades once food isn't critically low
			want_hunt = (float(resources.get("food", 0.0)) >= 12.0) and (not is_storage_full("meat")) and (ant.caste == GameConstants.AntCaste.SOLDIER or randf() < 0.45)
		else:
			if race_id == GameConstants.AntRace.BLACK:
				want_hunt = (randf() < (0.52 if low_food else 0.25))
			else:
				want_hunt = (ant.caste == GameConstants.AntCaste.SPECIALIST) or (randf() < (0.78 if low_food else 0.58))
			want_hunt = want_hunt and ((not is_storage_full("food")) or (not low_food and not is_storage_full("meat")))
		if want_hunt:
			if _try_assign_hunt(ant, false):
				return 1
			if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
				return 0

	var allowed_nodes: Array[int] = []
	if bool(race.get("can_harvest_flowers", false)) and not is_storage_full("food"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.FLOWER)
	if bool(race.get("can_harvest_fruit", false)) and not is_storage_full("food"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.FRUIT_BUSH)
	if bool(race.get("can_harvest_leaves", false)) and not is_storage_full("leaves"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.LEAF_SHRUB)
	if not low_food and float(resources.get("resin", 0.0)) < float(storage_caps.get("resin", 20)) * 0.85 and randf() < 0.28:
		allowed_nodes.append(GameConstants.SurfaceNodeType.RESIN_ROOT)

	if not allowed_nodes.is_empty():
		if _try_assign_surface_node(ant, allowed_nodes):
			return 1
		if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
			return 0

	if not low_food and not is_storage_full("resin"):
		if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.RESIN_ROOT]):
			return 1

	return 0

func _pick_spread_order_cell(keys: Array, claims: Dictionary, from_pos: Vector3, max_workers: int, prefer_top_down: bool = false) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_score: float = INF
	for k in keys:
		var c: Vector3i = k as Vector3i
		if float(_failed_order_until.get(c, -1.0)) > _sim_time:
			continue
		var w_cnt: int = int(claims.get(c, 0))
		if w_cnt >= max_workers:
			continue
		var d: float = Vector3(float(c.x) + 0.5, float(c.y) + 0.5, float(c.z) + 0.5).distance_squared_to(from_pos)
		var score: float = d + float(w_cnt * w_cnt) * 65.0
		if prefer_top_down:
			if dig_orders.has(Vector3i(c.x, c.y + 1, c.z)):
				score += 32.0
			score -= float(c.y) * 1.2
		if score < best_score:
			best_score = score
			best = c
	return best

func _try_assign_surface_node(ant: AntUnit, allowed: Array[int]) -> bool:
	if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
		return false
	var node: Dictionary = ecosystem.find_nearest_node(allowed, ant.position, _node_claims, MAX_FORAGERS_PER_NODE)
	if node.is_empty():
		return false
	var nid: int = int(node["id"])
	var target_c: Vector3i = node["cell"] as Vector3i
	_paths_used_this_frame += 1
	if ant.command_move_to(target_c, AntUnit.State.FORAGING):
		ant.target_node_id = nid
		ant.target_cell = target_c
		_node_claims[nid] = int(_node_claims.get(nid, 0)) + 1
		return true
	return false

func _try_assign_hunt(ant: AntUnit, prefer_live: bool) -> bool:
	if _paths_used_this_frame >= MAX_PATHS_PER_FRAME:
		return false
	var best_p: PreyCreature = null
	var best_score: float = INF
	var fallback_p: PreyCreature = null
	var fallback_score: float = INF
	var is_titan_hunter: bool = (ant.caste == GameConstants.AntCaste.SOLDIER) or (ants.size() >= 14)
	if not is_titan_hunter and (ant.caste == GameConstants.AntCaste.UTILITY or ant.caste == GameConstants.AntCaste.APEX):
		var rt: String = str(GameConstants.get_race_caste_info(race_id, ant.caste).get("role_tag", ""))
		if rt == "combat" or rt == "hybrid" or rt == "build":
			is_titan_hunter = true
	for p in preys:
		if not is_instance_valid(p) or p.is_depleted():
			continue
		if prefer_live and p.is_dead:
			continue
		if p.is_titan and not p.is_dead and p.hp >= p.max_hp and not is_titan_hunter:
			continue
		var d: float = ant.position.distance_to(p.position)
		if p.is_dead:
			d *= 0.45
		var cl: int = int(_prey_claims.get(p.prey_id, 0))
		var cap: int = _get_prey_squad_cap(p)
		var score: float = d + float(cl * cl) * 16.0
		if not p.is_dead and p.hp < p.max_hp:
			score -= 6.0 # Focus-fire injured prey cleanly
		if cl < cap:
			if score < best_score:
				best_score = score
				best_p = p
		else:
			if score < fallback_score:
				fallback_score = score
				fallback_p = p
	var chosen: PreyCreature = best_p if best_p != null else fallback_p
	if chosen == null:
		return false
	var pcell: Vector3i = pathfinder.world_to_cell(chosen.position)
	_paths_used_this_frame += 1
	if ant.command_move_to(pcell, AntUnit.State.HUNTING):
		ant.target_prey = chosen
		_prey_claims[chosen.prey_id] = int(_prey_claims.get(chosen.prey_id, 0)) + 1
		return true
	return false

func harvest_surface_node(node_id: int, amount: float) -> Dictionary:
	return ecosystem.harvest_from_node(node_id, amount)

func can_ant_eat(ant: AntUnit) -> bool:
	return float(resources.get("food", 0.0)) >= maxf(0.5, ant._meal_cost)

func complete_ant_eat(ant: AntUnit, fx_pos: Vector3) -> bool:
	var cur: float = float(resources.get("food", 0.0))
	var cost: float = maxf(0.5, ant._meal_cost)
	if cur >= cost:
		resources["food"] = cur - cost
		ant.hunger = 0.0
		ant.heal(ant.max_hp * 0.15)
		total_meals_eaten += 1
		total_food_eaten += cost
		storage_full_flags["food"] = false
		_resources_dirty = true
		mark_stockpiles_dirty()
		spawn_fx(fx_pos + Vector3(0.0, 0.22, 0.0), Color(0.96, 0.78, 0.30), 1)
		return true
	elif cur > 0.25:
		var frac: float = clampf(cur / cost, 0.0, 1.0)
		resources["food"] = 0.0
		ant.hunger = maxf(0.0, ant.hunger - 100.0 * frac)
		total_meals_eaten += 1
		total_food_eaten += cur
		storage_full_flags["food"] = false
		_resources_dirty = true
		mark_stockpiles_dirty()
		return true
	return false

func complete_feed_fungi(cell: Vector3i, amount: float, fx_pos: Vector3) -> void:
	if room_mgr.feed_tile(cell, amount):
		total_fungi_fed += 1
		spawn_fx(fx_pos + Vector3(0.0, 0.25, 0.0), Color(0.32, 0.88, 0.56), 2)

func complete_harvest_specialty(cell: Vector3i, p_race_id: int, fx_pos: Vector3, bonus_mult: float = 1.0) -> Dictionary:
	var raw: Dictionary = room_mgr.harvest_specialty_tile(cell, p_race_id)
	if raw.is_empty():
		return {}
	var out: Dictionary = {}
	var farm_m: float = float(skill_bonuses.get("farm_mult", 1.0)) * float(room_skill_bonuses.get("feed_yield_mult", 1.0))
	for rk in raw.keys():
		var v: float = float(raw[rk]) * bonus_mult * farm_m
		out[str(rk)] = v
	total_specialty_harvests += 1
	var fx_col: Color = Color(0.56, 0.96, 0.72)
	match p_race_id:
		GameConstants.AntRace.NECTAR: fx_col = Color(1.0, 0.78, 0.22)
		GameConstants.AntRace.VAMPIRE: fx_col = Color(0.92, 0.22, 0.30)
		GameConstants.AntRace.RED: fx_col = Color(0.96, 0.44, 0.18)
		GameConstants.AntRace.BLACK: fx_col = Color(0.68, 0.86, 0.36)
	spawn_fx(fx_pos + Vector3(0.0, 0.30, 0.0), fx_col, 2)
	return out

func complete_harvest_fungi(cell: Vector3i, p_race_id: int, fx_pos: Vector3, bonus_mult: float = 1.0) -> int:
	var res: Dictionary = complete_harvest_specialty(cell, p_race_id, fx_pos, bonus_mult)
	return int(round(float(res.get("food", 0.0))))

func _pick_brood_to_tend() -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -1.0
	var food_full: bool = is_storage_full("food")
	var is_vamp: bool = (race_id == GameConstants.AntRace.VAMPIRE)
	for b in brood_items:
		var bid: int = int(b["id"])
		if int(_brood_claims.get(bid, 0)) >= 1:
			continue
		var can_milk: bool = is_vamp and (float(b["milk_cooldown"]) <= 0.0) and not food_full
		var needs_tend: bool = (float(b["tend_timer"]) <= 0.0)
		if not can_milk and not needs_tend:
			continue
		var score: float = (2.0 if can_milk else 0.0) + (1.0 if needs_tend else 0.0) + (float(b["progress"]) / maxf(1.0, float(b["duration"]))) * 0.5
		if score > best_score:
			best_score = score
			best = b
	return best

func complete_tend_brood(brood_id: int, fx_pos: Vector3, bonus_mult: float = 1.0) -> float:
	for b in brood_items:
		if int(b["id"]) == brood_id:
			b["tend_timer"] = 7.0
			total_brood_tended += 1
			spawn_fx(fx_pos + Vector3(0.0, 0.28, 0.0), Color(0.96, 0.44, 0.62) if race_id != GameConstants.AntRace.VAMPIRE else Color(0.96, 0.30, 0.42), 2)
			if race_id == GameConstants.AntRace.VAMPIRE and float(b["milk_cooldown"]) <= 0.0:
				b["milk_cooldown"] = 8.0
				return maxf(3.5, 4.5 * bonus_mult * float(skill_bonuses.get("farm_mult", 1.0)))
			return 0.0
	return 0.0

func _tick_brood(delta: float) -> void:
	if brood_items.is_empty():
		return
	var race: Dictionary = AntRaceData.get_race(race_id)
	var nursery_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY) if room_mgr != null else 0
	var base_rate: float = (1.0 + minf(0.30, sqrt(float(nursery_tiles)) * 0.06)) * float(race.get("egg_speed_mult", 1.0)) * float(skill_bonuses.get("brood_speed_mult", 1.0)) * float(room_skill_bonuses.get("nurs_brood_speed_mult", 1.0)) * float(hall_bonuses.get("brood_speed_mult", 1.0))
	var tend_mult: float = 1.50 + float(room_skill_bonuses.get("nurs_tend_bonus", 0.0))
	var hatched_any: bool = false
	for i in range(brood_items.size() - 1, -1, -1):
		var b: Dictionary = brood_items[i]
		var tt: float = maxf(0.0, float(b["tend_timer"]) - delta)
		var mc: float = maxf(0.0, float(b["milk_cooldown"]) - delta)
		b["tend_timer"] = tt
		b["milk_cooldown"] = mc

		var eff_rate: float = base_rate * (tend_mult if tt > 0.0 else 1.0)
		var prog: float = float(b["progress"]) + delta * eff_rate
		var dur: float = maxf(1.0, float(b["duration"]))
		b["progress"] = prog

		var node: Node3D = b.get("node") as Node3D
		if prog >= dur:
			var cell: Vector3i = b["cell"] as Vector3i
			var caste: int = int(b["caste"])
			var b_tier: int = maxi(int(b["tier"]), get_caste_tier(caste))
			if is_instance_valid(node):
				node.queue_free()
			brood_items.remove_at(i)
			var spawn: Vector3i = pathfinder.find_nearest_walkable(cell, 2)
			if spawn.x < 0:
				spawn = GameConstants.QUEEN_POS
			var new_ant: AntUnit = _spawn_ant(caste, spawn)
			if new_ant != null and new_ant.tier < b_tier:
				new_ant.apply_tier(b_tier)
			spawn_fx(pathfinder.cell_to_world_pos(spawn) + Vector3(0.0, 0.25, 0.0), Color(0.98, 0.92, 0.72), 2)
			hatched_any = true
			continue

		var new_stage: int = _brood_stage_for(prog / dur)
		if new_stage != int(b["stage"]):
			b["stage"] = new_stage
			if is_instance_valid(node):
				var mi: MeshInstance3D = node.get_node_or_null("Mesh") as MeshInstance3D
				if is_instance_valid(mi):
					mi.mesh = AntMeshBuilder.get_brood_mesh(new_stage)
	if hatched_any:
		_emit_pop()

func get_drop_cell(res_key: String, from_pos: Vector3) -> Vector3i:
	var cell: Vector3i = room_mgr.get_drop_cell_for(res_key, from_pos, _drop_claims)
	_drop_claims[cell] = int(_drop_claims.get(cell, 0)) + 1
	return cell

func get_ground_y_at(wx: float, wz: float, ref_y: int) -> float:
	if world == null:
		return float(ref_y)
	var gy: float = world.get_exact_floor_y(wx, wz, ref_y)
	if room_mgr != null:
		var cell_y: int = clampi(int(floorf(gy + 0.15)), 0, GameConstants.WORLD_Y - 1)
		if room_mgr.has_rooms_on_layer(cell_y):
			var ix: int = int(floorf(wx))
			var iz: int = int(floorf(wz))
			if room_mgr.get_room_type_at(Vector3i(ix, cell_y, iz)) != GameConstants.RoomType.NONE:
				gy += 0.08
	return gy

func get_egg_rate() -> float:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var nursery_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY) if room_mgr != null else 0
	var q_egg_mult: float = float(GameConstants.get_queen_level_info(queen_level).get("egg_mult", 1.0))
	var nursery_bonus: float = minf(0.036, sqrt(float(nursery_tiles)) * 0.008)
	return (0.014 + nursery_bonus) * float(race.get("egg_speed_mult", 1.0)) * q_egg_mult * float(skill_bonuses.get("egg_rate_mult", 1.0)) * float(room_skill_bonuses.get("nurs_egg_rate_mult", 1.0))

# --- Simulation Tick ---
func tick(delta: float, cam_pos: Vector3 = Vector3.ZERO) -> void:
	_paths_used_this_frame = 0
	_claims_dirty_frame = true
	_sim_time += delta
	if world != null and world.terrain_version != _failed_order_tver:
		_failed_order_tver = world.terrain_version
		_failed_order_until.clear()

	# Day/night cycle (300s = 5 minutes per full day)
	day_time += delta / 300.0
	if day_time >= 1.0:
		day_time -= 1.0
		day_count += 1
		event_logged.emit("Dawn of Day %d" % day_count)

	ecosystem.tick(delta)
	if rival_mgr != null:
		rival_mgr.tick(delta)
	room_mgr.tick_fungus(
		delta,
		race_id,
		float(hall_bonuses.get("fungus_growth_mult", 1.0)) * float(room_skill_bonuses.get("feed_growth_mult", 1.0)),
		float(room_skill_bonuses.get("feed_decay_mult", 1.0)),
		3 + int(room_skill_bonuses.get("feed_max_ready", 0))
	)
	room_mgr.update_stockpile_visuals(delta, resources, storage_caps)
	_tick_brood(delta)

	# Queen passive egg production (auto-hatch with diminishing Nursery returns; polled at 5 Hz)
	var race: Dictionary = AntRaceData.get_race(race_id)
	if auto_hatch and not auto_hatch_paused_by_ai:
		_hatch_check_timer += delta
		if _hatch_check_timer >= 0.20:
			var dt_hatch: float = _hatch_check_timer
			_hatch_check_timer = 0.0
			var egg_rate: float = get_egg_rate()
			var counts: Dictionary = get_pop_counts()
			if int(counts["pop_reserved"]) < GameConstants.MAX_ANT_POPULATION and int(counts["pop_reserved"]) < int(counts["pop_cap"]) and float(resources.get("food", 0.0)) >= 16.0:
				egg_progress += dt_hatch * egg_rate
				if egg_progress >= 1.0:
					egg_progress = 0.0
					var next_caste: int = GameConstants.AntCaste.WORKER
					var roll: float = randf()
					if int(counts["unit_b_reserved"]) < int(counts["unit_b_cap"]) and roll < 0.08:
						next_caste = GameConstants.AntCaste.APEX
					elif int(counts["unit_a_reserved"]) < int(counts["unit_a_cap"]) and roll < 0.18:
						next_caste = GameConstants.AntCaste.UTILITY
					elif int(counts["soldiers_reserved"]) < int(counts["soldier_cap"]) and roll < 0.34:
						next_caste = GameConstants.AntCaste.SOLDIER
					elif roll < 0.64:
						next_caste = GameConstants.AntCaste.SPECIALIST
					hatch_ant(next_caste, true)

	# Food upkeep tick (passive Queen royal upkeep; individual ants eat real meals from storage)
	_hungry_log_timer = maxf(0.0, _hungry_log_timer - delta)
	_upkeep_timer += delta
	if _upkeep_timer >= 32.0:
		_upkeep_timer = 0.0
		var upkeep: float = maxf(0.6, (1.0 + float(queen_level - 1) * 0.7) * float(race.get("upkeep_mult", 1.0)))
		var cur_food: float = float(resources.get("food", 0.0))
		if cur_food > 10.0:
			resources["food"] = maxf(10.0, cur_food - upkeep)
			_resources_dirty = true

	# Emergency Queen rescue Worker hatch if all non-Queen ants are lost
	if ants.size() <= 1:
		_rescue_timer += delta
		if _rescue_timer >= 4.0:
			_rescue_timer = 0.0
			var r_spawn: Vector3i = pathfinder.find_nearest_walkable(GameConstants.QUEEN_POS, 2)
			if r_spawn.y < 0:
				r_spawn = GameConstants.QUEEN_POS
			_spawn_ant(GameConstants.AntCaste.WORKER, r_spawn)
			_emit_pop()
			event_logged.emit("Queen birthed an emergency Worker to save the colony!")
	else:
		_rescue_timer = 0.0

	# Nectar Ants passive Resin refining from Food Storage tiles!
	var refine_room_m: float = float(room_skill_bonuses.get("stor_refine_mult", 1.0))
	var refine_rate: float = float(race.get("resin_refine_per_food_tile", 0.0)) * float(hall_bonuses.get("refine_mult", 1.0)) * refine_room_m
	if refine_rate > 0.0:
		_refine_timer += delta
		if _refine_timer >= 14.0:
			_refine_timer = 0.0
			var f_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE)
			if f_tiles >= 2:
				deposit_resource("resin", float(f_tiles) * refine_rate * 2.0)

	# Race-specific Hall passive generation, room skill passives & unused-resource converters
	_hall_passive_timer += delta
	if _hall_passive_timer >= 15.0:
		_hall_passive_timer = 0.0
		var f_pass: float = float(room_skill_bonuses.get("feed_passive_food", 0.0))
		if f_pass > 0.0:
			var fg_cnt: int = mini(8, room_mgr.get_room_tile_count(GameConstants.RoomType.FUNGUS_GARDEN))
			if fg_cnt > 0:
				deposit_resource("food", float(fg_cnt) * f_pass)
		var s_pass: float = float(room_skill_bonuses.get("stor_passive_food", 0.0))
		if s_pass > 0.0:
			var fs_cnt: int = mini(8, room_mgr.get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE))
			if fs_cnt > 0:
				deposit_resource("food", float(fs_cnt) * s_pass)
		var ha_cnt: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_A)
		var hb_cnt: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_B)
		if race_id == GameConstants.AntRace.MUSHROOM:
			var f_cnt: int = mini(4, hb_cnt)
			if f_cnt > 0:
				if float(resources.get("leaves", 0.0)) >= 3.0:
					var cycles: int = mini(f_cnt, int(floorf((float(resources["leaves"]) - 1.0) / 2.0)))
					if cycles > 0:
						resources["leaves"] = maxf(0.0, float(resources["leaves"]) - float(cycles) * 2.0)
						deposit_resource("food", float(cycles) * 5.0 * refine_room_m)
						deposit_resource("resin", float(cycles) * 1.5 * refine_room_m)
						_resources_dirty = true
				if float(resources.get("stone", 0.0)) >= 2.0:
					resources["stone"] = maxf(0.0, float(resources["stone"]) - 2.0)
					deposit_resource("food", 3.5 * refine_room_m)
					deposit_resource("resin", 1.5 * refine_room_m)
					_resources_dirty = true
		elif race_id == GameConstants.AntRace.NECTAR:
			if ha_cnt > 0:
				var repletes: int = 0
				for a_r in ants:
					if is_instance_valid(a_r) and a_r.caste == GameConstants.AntCaste.UTILITY:
						repletes += 1
				if repletes > 0:
					deposit_resource("food", float(repletes) * 1.2 * refine_room_m)
					deposit_resource("resin", float(repletes) * 0.4 * refine_room_m)
			if hb_cnt > 0 and float(resources.get("stone", 0.0)) >= 2.0:
				resources["stone"] = maxf(0.0, float(resources["stone"]) - 2.0)
				deposit_resource("resin", 2.5 * refine_room_m)
				_resources_dirty = true
		elif race_id == GameConstants.AntRace.VAMPIRE:
			if (ha_cnt + hb_cnt) > 0 and float(resources.get("stone", 0.0)) >= 2.0:
				resources["stone"] = maxf(0.0, float(resources["stone"]) - 2.0)
				deposit_resource("food", 2.5 * refine_room_m)
				deposit_resource("resin", 1.5 * refine_room_m)
				_resources_dirty = true
		elif race_id == GameConstants.AntRace.RED:
			if hb_cnt > 0 and float(resources.get("stone", 0.0)) >= 2.0:
				resources["stone"] = maxf(0.0, float(resources["stone"]) - 2.0)
				if float(resources.get("leaves", 0.0)) >= 2.0:
					resources["leaves"] = maxf(0.0, float(resources["leaves"]) - 2.0)
					deposit_resource("food", 4.0 * refine_room_m)
					deposit_resource("resin", 3.0 * refine_room_m)
				else:
					deposit_resource("food", 2.5 * refine_room_m)
					deposit_resource("resin", 1.5 * refine_room_m)
				_resources_dirty = true
		elif race_id == GameConstants.AntRace.BLACK:
			if hb_cnt > 0 and float(resources.get("meat", 0.0)) >= 2.0:
				resources["meat"] = maxf(0.0, float(resources["meat"]) - 2.0)
				deposit_resource("food", 6.0 * refine_room_m)
				deposit_resource("resin", 1.5 * refine_room_m)
				_resources_dirty = true

	# Respawn roaming surface bugs (up to 28) & outer-ring Titans (up to 3)
	_prey_spawn_timer += delta
	var spawn_cd: float = 5.0 if preys.size() < 14 else 11.0
	if _prey_spawn_timer >= spawn_cd:
		_prey_spawn_timer = 0.0
		var reg_cnt: int = 0
		var titan_cnt: int = 0
		var ent_p: Vector3 = Vector3(float(GameConstants.ENTRANCE_POS.x), float(GameConstants.ENTRANCE_POS.y), float(GameConstants.ENTRANCE_POS.z))
		var near_cnt: int = 0
		for p_chk in preys:
			if not is_instance_valid(p_chk):
				continue
			if p_chk.is_titan:
				titan_cnt += 1
			else:
				reg_cnt += 1
				if not p_chk.is_dead and p_chk.position.distance_to(ent_p) <= 24.0:
					near_cnt += 1
		if reg_cnt < 28:
			_spawn_random_prey(-1, near_cnt < 8)
		elif titan_cnt < 3:
			var t_choices: Array[int] = [GameConstants.PreyType.LIZARD, GameConstants.PreyType.TOAD, GameConstants.PreyType.CENTIPEDE]
			_spawn_random_prey(t_choices[randi() % t_choices.size()], false)

	# Tick all ants (parallel WorkerThreadPool batches for larger colonies)
	_poll_async_paths()
	var speed_mult: float = get_ant_speed_mult(race_id)
	var sy: int = current_slice_y
	if sim_pool.parallel_enabled and ants.size() >= AntSimPool.PARALLEL_THRESHOLD:
		sim_pool.step_ants(self, ants, delta, speed_mult, sy, cam_pos, world, room_mgr)
	else:
		for i in range(ants.size() - 1, -1, -1):
			var a: AntUnit = ants[i]
			if is_instance_valid(a):
				a.tick(delta, speed_mult, sy, cam_pos)
	_poll_async_paths()

	# Tick all prey & clean depleted carcasses (only pass ants array to Titans for cleave)
	for i in range(preys.size() - 1, -1, -1):
		var p: PreyCreature = preys[i]
		if not is_instance_valid(p):
			preys.remove_at(i)
			continue
		if p.is_titan:
			p.tick(delta, ants)
		else:
			p.tick(delta)
		p.update_visibility_if_needed(sy, world)
		if p.is_depleted():
			preys.remove_at(i)
			p.queue_free()

	_tick_fx(delta)

	_milestone_timer += delta
	if _milestone_timer >= 1.5:
		_milestone_timer = 0.0
		_update_milestones()

	_ui_emit_timer += delta
	if _ui_emit_timer >= 0.25 and _resources_dirty:
		_ui_emit_timer = 0.0
		_resources_dirty = false
		resources_changed.emit(resources, storage_caps)

# --- Particles ---
func spawn_fx(pos: Vector3, col: Color, count: int = 2) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if int(floorf(pos.y)) > current_slice_y + 1:
		return
	if world != null and not world.is_world_pos_in_active_chunk(pos):
		return
	if _fx_particles.size() >= MAX_FX_PARTICLES:
		return
	var mat_key: String = col.to_html(false)
	var mat: StandardMaterial3D
	if _fx_mat_cache.has(mat_key):
		mat = _fx_mat_cache[mat_key] as StandardMaterial3D
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.65
		_fx_mat_cache[mat_key] = mat
	for _i in range(count):
		if _fx_particles.size() >= MAX_FX_PARTICLES:
			break
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _fx_mesh
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = pos
		fx_root.add_child(m)
		var vel: Vector3 = Vector3(randf_range(-1.4, 1.4), randf_range(0.9, 2.2), randf_range(-1.4, 1.4))
		_fx_particles.append({"node": m, "vel": vel, "life": randf_range(0.22, 0.38)})

func _tick_fx(delta: float) -> void:
	for i in range(_fx_particles.size() - 1, -1, -1):
		var fx: Dictionary = _fx_particles[i]
		var m: MeshInstance3D = fx["node"] as MeshInstance3D
		var life: float = float(fx["life"]) - delta
		if life <= 0.0 or not is_instance_valid(m):
			if is_instance_valid(m):
				m.queue_free()
			_fx_particles.remove_at(i)
			continue
		var vel: Vector3 = fx["vel"] as Vector3
		vel.y -= 7.5 * delta
		m.position += vel * delta
		m.rotation += Vector3(delta * 4.0, delta * 3.0, 0.0)
		var s: float = clampf(life * 2.0, 0.1, 1.0)
		m.scale = Vector3(s, s, s)
		fx["vel"] = vel
		fx["life"] = life

# --- Milestones ---
func _init_milestones() -> void:
	milestones = [
		{"id": "storage", "label": "Expand Storage (4+ Store/Depot tiles)", "done": false},
		{"id": "excavate", "label": "Excavate 12 Polygon Voxels", "done": false},
		{"id": "build", "label": "Build 4 Walls or Ramps", "done": false},
		{"id": "nursery", "label": "Grow Colony to 12 Ants", "done": false},
		{"id": "specialty", "label": _get_specialty_milestone_label(), "done": false},
	]

func _get_specialty_milestone_label() -> String:
	match race_id:
		GameConstants.AntRace.MUSHROOM: return "Feed Fungus Gardens 4 Times"
		GameConstants.AntRace.NECTAR: return "Harvest 80 Nectar/Fruit Food"
		GameConstants.AntRace.VAMPIRE: return "Hunt 3 Surface Prey Insects"
		GameConstants.AntRace.RED: return "Hunt 2 Prey & Build 1 Barracks"
		_: return "Reach 200+ Total Food Capacity"

func _update_milestones() -> void:
	var st_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE) + room_mgr.get_room_tile_count(GameConstants.RoomType.RESOURCE_DEPOT)
	var changed: bool = false
	for m in milestones:
		if bool(m["done"]):
			continue
		var mid: String = str(m["id"])
		var met: bool = false
		if mid == "storage":
			met = (st_tiles >= 4)
		elif mid == "excavate":
			met = (total_voxels_mined >= 12)
		elif mid == "build":
			met = (total_voxels_built >= 4)
		elif mid == "nursery":
			met = (ants.size() >= 12)
		elif mid == "specialty":
			match race_id:
				GameConstants.AntRace.MUSHROOM: met = (total_fungi_fed >= 4)
				GameConstants.AntRace.NECTAR: met = (total_food_gathered >= 80.0)
				GameConstants.AntRace.VAMPIRE: met = (total_prey_hunted >= 3)
				GameConstants.AntRace.RED: met = (total_prey_hunted >= 2 and room_mgr.get_room_tile_count(GameConstants.RoomType.BARRACKS) >= 1)
				_: met = (int(storage_caps.get("food", 0)) >= 200)
		if met:
			m["done"] = true
			changed = true
			event_logged.emit("Milestone complete: %s!" % str(m["label"]))
	if changed:
		milestone_updated.emit(milestones)

func set_slice_y(y: int) -> void:
	current_slice_y = y
	update_chunk_visibility()

func update_chunk_visibility() -> void:
	for a in ants:
		if is_instance_valid(a):
			a.update_visibility(current_slice_y, world)
	for b in brood_items:
		var bn: Node3D = b.get("node") as Node3D
		if is_instance_valid(bn):
			var bcell: Vector3i = b["cell"] as Vector3i
			var slice_ok: bool = (current_slice_y >= GameConstants.WORLD_Y - 1) or (bcell.y <= current_slice_y)
			var chunk_ok: bool = world.is_world_pos_in_active_chunk(bn.position) if world != null else true
			bn.visible = slice_ok and chunk_ok
	for p in preys:
		if is_instance_valid(p):
			p.update_visibility(current_slice_y, world)
	if rival_mgr != null:
		rival_mgr.set_slice_y(current_slice_y)
