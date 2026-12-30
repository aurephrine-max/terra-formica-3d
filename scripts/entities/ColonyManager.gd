class_name ColonyManager
extends Node3D

signal resources_changed(resources: Dictionary, caps: Dictionary)
signal population_changed(pop: int, pop_cap: int, soldiers: int, soldier_cap: int)
signal event_logged(msg: String)
signal orders_changed()
signal milestone_updated(milestones: Array[Dictionary])

var world: VoxelWorld
var pathfinder: PathFinder3D
var room_mgr: RoomManager
var ecosystem: SurfaceEcosystem

var race_id: int = GameConstants.AntRace.BLACK
var current_slice_y: int = GameConstants.WORLD_Y - 1

var resources: Dictionary = {"food": 20.0, "soil": 20.0, "stone": 8.0, "leaves": 8.0, "resin": 6.0}
var storage_caps: Dictionary = {}
var storage_full_flags: Dictionary = {}

# Player orders
var dig_orders: Dictionary = {} # Vector3i -> float progress (0..hardness)
var build_orders: Dictionary = {} # Vector3i -> {"voxel_type": int, "progress": float, "paid": bool}
var rally_active: bool = false
var rally_cell: Vector3i = Vector3i(-1, -1, -1)

# Entities
var ants: Array[AntUnit] = []
var preys: Array[PreyCreature] = []
var _next_ant_id: int = 1
var _next_prey_id: int = 1

# Simulation clocks & economy
var day_time: float = 0.30 # Start bright warm morning
var day_count: int = 1
var auto_hatch: bool = true
var egg_progress: float = 0.0
var total_food_gathered: float = 0.0
var total_voxels_mined: int = 0
var total_voxels_built: int = 0
var total_prey_hunted: int = 0
var total_fungi_fed: int = 0
var _upkeep_timer: float = 0.0
var _refine_timer: float = 0.0
var _prey_spawn_timer: float = 0.0
var _milestone_timer: float = 0.0
var _ui_emit_timer: float = 0.0

var ants_root: Node3D
var prey_root: Node3D
var fx_root: Node3D
var _fx_mesh: BoxMesh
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
		_fx_mesh.size = Vector3(0.09, 0.09, 0.09)

	room_mgr.rooms_changed.connect(_on_rooms_changed)

func start_colony(p_race_id: int) -> void:
	race_id = p_race_id
	_clear_entities()
	dig_orders.clear()
	build_orders.clear()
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
	auto_hatch = true

	room_mgr.setup_starter_rooms(race_id)
	recompute_caps()

	var race: Dictionary = AntRaceData.get_race(race_id)
	resources = {
		"food": float(race.get("starter_food", 20)),
		"soil": float(race.get("starter_soil", 20)),
		"stone": float(race.get("starter_stone", 8)),
		"leaves": float(race.get("starter_leaves", 8)),
		"resin": float(race.get("starter_resin", 6)),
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

	# Populate surface roaming prey insects across the 64x64 forest
	for _i in range(14):
		_spawn_random_prey()

	_init_milestones()
	set_slice_y(current_slice_y)

	resources_changed.emit(resources, storage_caps)
	_emit_pop()
	orders_changed.emit()
	milestone_updated.emit(milestones)
	event_logged.emit("Founded %s colony!" % str(race.get("name", "Ant")))

func _clear_entities() -> void:
	for a in ants:
		if is_instance_valid(a):
			a.queue_free()
	ants.clear()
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
	resources_changed.emit(resources, storage_caps)
	_emit_pop()

func recompute_caps() -> void:
	storage_caps = room_mgr.compute_storage_caps(race_id)
	_clamp_resources()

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
	resources_changed.emit(resources, storage_caps)
	return accepted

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
	resources_changed.emit(resources, storage_caps)
	return true

func get_caste_cost(caste: int) -> Dictionary:
	var race: Dictionary = AntRaceData.get_race(race_id)
	match caste:
		GameConstants.AntCaste.WORKER:
			return {"food": 10}
		GameConstants.AntCaste.SPECIALIST:
			return {"food": 16, "resin": 2}
		GameConstants.AntCaste.SOLDIER:
			var sc: float = float(race.get("soldier_cost_mult", 1.0))
			return {"food": maxi(8, int(round(18.0 * sc)))}
		_:
			return {"food": 10}

func get_pop_counts() -> Dictionary:
	var total: int = 0
	var soldiers: int = 0
	for a in ants:
		if is_instance_valid(a):
			total += 1
			if a.caste == GameConstants.AntCaste.SOLDIER:
				soldiers += 1
	return {
		"pop": total,
		"pop_cap": int(storage_caps.get("pop", 8)),
		"soldiers": soldiers,
		"soldier_cap": int(storage_caps.get("soldier", 2)),
	}

func hatch_ant(caste: int, pay_cost: bool = true) -> bool:
	var counts: Dictionary = get_pop_counts()
	if int(counts["pop"]) >= int(counts["pop_cap"]):
		event_logged.emit("Population cap reached! Build a Brood Nursery.")
		return false
	if caste == GameConstants.AntCaste.SOLDIER and int(counts["soldiers"]) >= int(counts["soldier_cap"]):
		event_logged.emit("Soldier limit reached! Build a Guard Barracks.")
		return false
	var cost: Dictionary = get_caste_cost(caste)
	if pay_cost and not spend(cost):
		return false

	var spawn: Vector3i = pathfinder.find_nearest_walkable(GameConstants.QUEEN_POS, 2)
	if spawn.x < 0:
		spawn = GameConstants.QUEEN_POS
	_spawn_ant(caste, spawn)
	spawn_fx(pathfinder.cell_to_world_pos(spawn) + Vector3(0.0, 0.25, 0.0), Color(0.98, 0.92, 0.72), 6)
	_emit_pop()
	return true

func _spawn_ant(caste: int, cell: Vector3i) -> AntUnit:
	var ant: AntUnit = AntUnit.new()
	ant.name = "Ant_%d" % _next_ant_id
	ants_root.add_child(ant)
	ant.setup(_next_ant_id, race_id, caste, self, world, pathfinder, cell)
	ant.died.connect(_on_ant_died)
	ant.update_slice_visibility(current_slice_y)
	_next_ant_id += 1
	ants.append(ant)
	return ant

func _on_ant_died(ant: AntUnit) -> void:
	spawn_fx(ant.position + Vector3(0.0, 0.2, 0.0), Color(0.85, 0.16, 0.18), 6)
	ants.erase(ant)
	ant.queue_free()
	_emit_pop()

func _emit_pop() -> void:
	var c: Dictionary = get_pop_counts()
	population_changed.emit(int(c["pop"]), int(c["pop_cap"]), int(c["soldiers"]), int(c["soldier_cap"]))

func _spawn_random_prey(forced_type: int = -1) -> void:
	var ptype: int = forced_type
	if ptype < 0:
		var r: float = randf()
		if r < 0.36:
			ptype = GameConstants.PreyType.GRUB
		elif r < 0.64:
			ptype = GameConstants.PreyType.TERMITE
		elif r < 0.88:
			ptype = GameConstants.PreyType.BEETLE
		else:
			ptype = GameConstants.PreyType.SPIDER

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var x: int = randi_range(4, GameConstants.WORLD_X - 5)
	var z: int = randi_range(4, GameConstants.WORLD_Z - 5)
	if Vector2(float(x) - float(ent.x), float(z) - float(ent.z)).length() < 4.5:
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
	event_logged.emit("Hunted a %s! Hauling meat." % p.prey_label)
	spawn_fx(p.position + Vector3(0.0, 0.3, 0.0), Color(0.95, 0.25, 0.28), 8)

# --- Player Designations ---
func toggle_dig_order(cell: Vector3i) -> bool:
	if not GameConstants.in_bounds(cell):
		return false
	var vt: int = world.get_voxel_v(cell)
	if not GameConstants.is_voxel_mineable(vt):
		return false
	if dig_orders.has(cell):
		return false
	dig_orders[cell] = 0.0
	orders_changed.emit()
	return true

func has_dig_order(cell: Vector3i) -> bool:
	return dig_orders.has(cell)

func progress_dig_order(cell: Vector3i, work: float, fx_pos: Vector3) -> bool:
	if not dig_orders.has(cell):
		return false
	var vt: int = world.get_voxel_v(cell)
	if not GameConstants.is_voxel_mineable(vt):
		dig_orders.erase(cell)
		orders_changed.emit()
		return true

	var cur: float = float(dig_orders[cell]) + work
	var req: float = GameConstants.get_voxel_hardness(vt)
	if randf() < 0.28:
		var vc: Color = (GameConstants.VOXEL_INFO.get(vt, {}) as Dictionary).get("color", Color(0.5, 0.35, 0.22))
		spawn_fx(Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5), vc, 2)

	if cur >= req:
		dig_orders.erase(cell)
		var info: Dictionary = GameConstants.VOXEL_INFO.get(vt, {})
		var drops: Dictionary = info.get("drop", {})
		for dk in drops.keys():
			deposit_resource(str(dk), float(drops[dk]))
		world.set_voxel(cell, GameConstants.VoxelType.AIR)
		total_voxels_mined += 1
		spawn_fx(fx_pos + Vector3(0.0, 0.25, 0.0), Color(0.76, 0.58, 0.36), 5)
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
	var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id)
	if not spend(cost):
		event_logged.emit("Need resources to build %s." % GameConstants.get_voxel_name(voxel_type))
		return false

	build_orders[cell] = {"voxel_type": voxel_type, "progress": 0.0}
	orders_changed.emit()
	return true

func has_build_order(cell: Vector3i) -> bool:
	return build_orders.has(cell)

func progress_build_order(cell: Vector3i, work: float, _fx_pos: Vector3) -> bool:
	if not build_orders.has(cell):
		return false
	var bo: Dictionary = build_orders[cell]
	var cur: float = float(bo.get("progress", 0.0)) + work
	if cur >= 1.1:
		var vt: int = int(bo.get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
		build_orders.erase(cell)
		world.set_voxel(cell, vt)
		total_voxels_built += 1
		# Safely push any ant out so builders never entomb themselves
		for a in ants:
			if is_instance_valid(a):
				a.ensure_not_entombed()
		spawn_fx(Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5), Color(0.95, 0.78, 0.42), 6)
		orders_changed.emit()
		return true
	bo["progress"] = cur
	return false

func place_room_order(cell: Vector3i, rtype: int) -> bool:
	if not room_mgr.can_place_room(cell, rtype):
		return false
	var base_cost: Dictionary = (GameConstants.ROOM_INFO.get(rtype, {}) as Dictionary).get("cost", {})
	var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id)
	if not spend(cost):
		event_logged.emit("Not enough resources for %s." % GameConstants.get_room_name(rtype))
		return false
	var ok: bool = room_mgr.place_room_tile(cell, rtype)
	if ok:
		spawn_fx(Vector3(float(cell.x) + 0.5, float(cell.y) + 0.25, float(cell.z) + 0.5), (GameConstants.ROOM_INFO[rtype]["color"] as Color), 5)
	return ok

func clear_order_at(cell: Vector3i) -> void:
	var changed: bool = false
	if dig_orders.has(cell):
		dig_orders.erase(cell)
		changed = true
	if build_orders.has(cell):
		var bo: Dictionary = build_orders[cell]
		var vt: int = int(bo.get("voxel_type", GameConstants.VoxelType.BUILT_CLAY))
		var base_cost: Dictionary = (GameConstants.VOXEL_INFO.get(vt, {}) as Dictionary).get("cost", {})
		var cost: Dictionary = AntRaceData.get_adjusted_cost(base_cost, race_id)
		for ck in cost.keys():
			deposit_resource(str(ck), float(cost[ck]))
		build_orders.erase(cell)
		changed = true
	if room_mgr.get_room_type_at(cell) != GameConstants.RoomType.NONE:
		room_mgr.remove_room_tile(cell)
	if changed:
		orders_changed.emit()

func set_rally(cell: Vector3i) -> void:
	var walk: Vector3i = pathfinder.find_nearest_walkable(cell, 3)
	if walk.x >= 0:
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
	# Red Ant venom swarm bonus
	if p_race == GameConstants.AntRace.RED:
		var allies_near: int = 0
		for a in ants:
			if is_instance_valid(a) and a.state == AntUnit.State.HUNTING and a.position.distance_to(target_pos) < 3.2:
				allies_near += 1
		mult *= 1.0 + maxf(0.0, float(allies_near - 1)) * 0.22
	# Barracks defense bonus
	var b_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.BARRACKS)
	mult *= 1.0 + minf(0.35, float(b_tiles) * 0.05)
	return mult

func assign_task_to_ant(ant: AntUnit) -> void:
	var my_cell: Vector3i = ant.get_grid_cell()
	var race: Dictionary = AntRaceData.get_race(race_id)

	# 1. Soldiers prioritize hunting prey / defending near rally
	if ant.caste == GameConstants.AntCaste.SOLDIER:
		if _try_assign_hunt(ant, true):
			return
		if rally_active and randf() < 0.7:
			ant.command_move_to(rally_cell, AntUnit.State.PATROL)
			return

	# 2. Player Dig Orders (high priority for workers/specialists)
	if not dig_orders.is_empty():
		var best_dig: Vector3i = _pick_closest_order_cell(dig_orders.keys(), ant.position)
		if best_dig.x >= 0:
			var stand: Vector3i = pathfinder.find_adjacent_walkable(best_dig, my_cell, true)
			if stand.x >= 0 and ant.command_move_to(stand, AntUnit.State.DIGGING):
				ant.target_cell = best_dig
				return

	# 3. Player Build Orders
	if not build_orders.is_empty():
		var best_build: Vector3i = _pick_closest_order_cell(build_orders.keys(), ant.position)
		if best_build.x >= 0:
			var stand_b: Vector3i = pathfinder.find_adjacent_walkable(best_build, my_cell, true)
			if stand_b.x >= 0 and ant.command_move_to(stand_b, AntUnit.State.BUILDING):
				ant.target_cell = best_build
				return

	# 4. Race-specific Economy Loops
	# 4a. Fungus Gardens (Mushroom Ants & Black Ants)
	if bool(race.get("can_farm_fungi", false)):
		# First harvest ready mushrooms
		var ready_cell: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest()
		if ready_cell.x >= 0 and not is_storage_full("food"):
			if ant.command_move_to(ready_cell, AntUnit.State.HARVESTING_FUNGI):
				ant.target_cell = ready_cell
				return
		# Feed hungry fungus tiles using stored leaves (or fetch leaves first!)
		var hungry_cell: Vector3i = room_mgr.get_fungus_tile_needing_food()
		if hungry_cell.x >= 0:
			if float(resources.get("leaves", 0.0)) >= 2.0:
				resources["leaves"] = maxf(0.0, float(resources["leaves"]) - 2.0)
				ant.set_carry("leaves", 2.0)
				if ant.command_move_to(hungry_cell, AntUnit.State.FEEDING_FUNGI):
					ant.target_cell = hungry_cell
					resources_changed.emit(resources, storage_caps)
					return
				else:
					deposit_resource("leaves", 2.0)
					ant.clear_carry()
			else:
				if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.LEAF_SHRUB]):
					return

	# 4b. Vampire Ants & Red Ants: Hunt Prey!
	if bool(race.get("can_hunt_prey", false)):
		var want_hunt: bool = (race_id == GameConstants.AntRace.VAMPIRE) or (ant.caste == GameConstants.AntCaste.SPECIALIST) or (randf() < 0.58)
		if race_id == GameConstants.AntRace.BLACK:
			want_hunt = (randf() < 0.25)
		if want_hunt and not is_storage_full("food"):
			if _try_assign_hunt(ant, false):
				return

	# 4c. Surface Foraging tailored by race diet
	var allowed_nodes: Array[int] = []
	if bool(race.get("can_harvest_flowers", false)) and not is_storage_full("food"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.FLOWER)
	if bool(race.get("can_harvest_fruit", false)) and not is_storage_full("food"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.FRUIT_BUSH)
	if bool(race.get("can_harvest_leaves", false)) and not is_storage_full("leaves"):
		allowed_nodes.append(GameConstants.SurfaceNodeType.LEAF_SHRUB)
	if float(resources.get("resin", 0.0)) < float(storage_caps.get("resin", 20)) * 0.65 and randf() < 0.28:
		allowed_nodes.append(GameConstants.SurfaceNodeType.RESIN_ROOT)

	if not allowed_nodes.is_empty():
		if _try_assign_surface_node(ant, allowed_nodes):
			return

	# 4d. If resin still low and food full, grab resin root
	if not is_storage_full("resin"):
		if _try_assign_surface_node(ant, [GameConstants.SurfaceNodeType.RESIN_ROOT]):
			return

	# 5. Idle Rally or gentle patrol around nest
	if rally_active:
		ant.command_move_to(rally_cell, AntUnit.State.PATROL)
		return

	var q_offset: Vector3i = Vector3i(
		GameConstants.QUEEN_POS.x + randi_range(-2, 2),
		GameConstants.QUEEN_POS.y,
		GameConstants.QUEEN_POS.z + randi_range(-2, 2)
	)
	if pathfinder.is_walkable(q_offset):
		ant.command_move_to(q_offset, AntUnit.State.PATROL)

func _pick_closest_order_cell(keys: Array, from_pos: Vector3) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_d: float = INF
	for k in keys:
		var c: Vector3i = k as Vector3i
		var d: float = Vector3(float(c.x) + 0.5, float(c.y) + 0.5, float(c.z) + 0.5).distance_squared_to(from_pos)
		if d < best_d:
			best_d = d
			best = c
	return best

func _try_assign_surface_node(ant: AntUnit, allowed: Array[int]) -> bool:
	var node: Dictionary = ecosystem.find_nearest_node(allowed, ant.position)
	if node.is_empty():
		return false
	var target_c: Vector3i = node["cell"] as Vector3i
	if ant.command_move_to(target_c, AntUnit.State.FORAGING):
		ant.target_node_id = int(node["id"])
		ant.target_cell = target_c
		return true
	return false

func _try_assign_hunt(ant: AntUnit, prefer_live: bool) -> bool:
	var best_p: PreyCreature = null
	var best_score: float = INF
	for p in preys:
		if not is_instance_valid(p) or p.is_depleted():
			continue
		if prefer_live and p.is_dead:
			continue
		var d: float = ant.position.distance_to(p.position)
		if p.is_dead:
			d *= 0.45 # Prefer quick meat pickup when non-soldier
		if d < best_score:
			best_score = d
			best_p = p
	if best_p == null:
		return false
	var pcell: Vector3i = pathfinder.world_to_cell(best_p.position)
	if ant.command_move_to(pcell, AntUnit.State.HUNTING):
		ant.target_prey = best_p
		return true
	return false

func harvest_surface_node(node_id: int, amount: float) -> Dictionary:
	return ecosystem.harvest_from_node(node_id, amount)

func complete_feed_fungi(cell: Vector3i, amount: float, fx_pos: Vector3) -> void:
	if room_mgr.feed_tile(cell, amount):
		total_fungi_fed += 1
		spawn_fx(fx_pos + Vector3(0.0, 0.25, 0.0), Color(0.32, 0.88, 0.56), 5)

func complete_harvest_fungi(cell: Vector3i, p_race_id: int, fx_pos: Vector3) -> int:
	var amt: int = room_mgr.harvest_tile(cell, p_race_id)
	if amt > 0:
		spawn_fx(fx_pos + Vector3(0.0, 0.30, 0.0), Color(0.56, 0.96, 0.72), 6)
	return amt

func get_drop_cell(res_key: String, from_pos: Vector3) -> Vector3i:
	return room_mgr.get_drop_cell_for(res_key, from_pos)

func get_ground_y_at(wx: float, wz: float, ref_y: int) -> float:
	if world == null:
		return float(ref_y)
	var gy: float = world.get_exact_floor_y(wx, wz, ref_y)
	if room_mgr != null:
		var ix: int = clampi(int(floorf(wx)), 0, GameConstants.WORLD_X - 1)
		var iz: int = clampi(int(floorf(wz)), 0, GameConstants.WORLD_Z - 1)
		var cell_y: int = clampi(int(floorf(gy + 0.15)), 0, GameConstants.WORLD_Y - 1)
		if room_mgr.get_room_type_at(Vector3i(ix, cell_y, iz)) != GameConstants.RoomType.NONE:
			gy += 0.08
	return gy

# --- Simulation Tick ---
func tick(delta: float) -> void:
	# Day/night cycle (~160s per full day)
	day_time += delta / 160.0
	if day_time >= 1.0:
		day_time -= 1.0
		day_count += 1
		event_logged.emit("Dawn of Day %d" % day_count)

	ecosystem.tick(delta)
	room_mgr.tick_fungus(delta, race_id)
	room_mgr.update_stockpile_visuals(delta, resources, storage_caps)

	# Queen passive egg production (auto-hatch)
	var race: Dictionary = AntRaceData.get_race(race_id)
	if auto_hatch:
		var nursery_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY)
		var egg_rate: float = (0.045 + float(nursery_tiles) * 0.025) * float(race.get("egg_speed_mult", 1.0))
		var counts: Dictionary = get_pop_counts()
		if int(counts["pop"]) < int(counts["pop_cap"]) and float(resources.get("food", 0.0)) >= 12.0:
			egg_progress += delta * egg_rate
			if egg_progress >= 1.0:
				egg_progress = 0.0
				var next_caste: int = GameConstants.AntCaste.WORKER if randf() < 0.7 else GameConstants.AntCaste.SPECIALIST
				hatch_ant(next_caste, true)

	# Food upkeep tick
	_upkeep_timer += delta
	if _upkeep_timer >= 14.0:
		_upkeep_timer = 0.0
		var upkeep: float = maxf(0.5, float(ants.size()) * 0.35 * float(race.get("upkeep_mult", 1.0)))
		resources["food"] = maxf(0.0, float(resources.get("food", 0.0)) - upkeep)
		resources_changed.emit(resources, storage_caps)

	# Nectar Ants passive Resin refining from Food Storage tiles!
	var refine_rate: float = float(race.get("resin_refine_per_food_tile", 0.0))
	if refine_rate > 0.0:
		_refine_timer += delta
		if _refine_timer >= 6.0:
			_refine_timer = 0.0
			var f_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE)
			if f_tiles >= 2:
				deposit_resource("resin", float(f_tiles) * refine_rate * 2.0)

	# Respawn roaming surface prey steadily
	_prey_spawn_timer += delta
	if _prey_spawn_timer >= 12.0:
		_prey_spawn_timer = 0.0
		if preys.size() < 14:
			_spawn_random_prey()

	# Tick all ants
	for i in range(ants.size() - 1, -1, -1):
		var a: AntUnit = ants[i]
		if is_instance_valid(a):
			a.tick(delta)

	# Tick all prey & clean depleted carcasses
	for i in range(preys.size() - 1, -1, -1):
		var p: PreyCreature = preys[i]
		if not is_instance_valid(p):
			preys.remove_at(i)
			continue
		p.tick(delta)
		p.update_visibility(current_slice_y, world)
		if p.is_depleted():
			preys.remove_at(i)
			p.queue_free()

	_tick_fx(delta)

	_milestone_timer += delta
	if _milestone_timer >= 1.5:
		_milestone_timer = 0.0
		_update_milestones()

	_ui_emit_timer += delta
	if _ui_emit_timer >= 0.45:
		_ui_emit_timer = 0.0
		resources_changed.emit(resources, storage_caps)

# --- Particles ---
func spawn_fx(pos: Vector3, col: Color, count: int = 4) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for _i in range(count):
		if _fx_particles.size() > 75:
			break
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _fx_mesh
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.6
		m.material_override = mat
		m.position = pos
		fx_root.add_child(m)
		var vel: Vector3 = Vector3(randf_range(-1.8, 1.8), randf_range(1.2, 3.0), randf_range(-1.8, 1.8))
		_fx_particles.append({"node": m, "vel": vel, "life": randf_range(0.35, 0.65)})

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
	for p in preys:
		if is_instance_valid(p):
			p.update_visibility(current_slice_y, world)
