extends SceneTree

var _failed: bool = false

func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: " + msg)
	else:
		print("FAIL: " + msg)
		_failed = true

func _init() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	print("=== Terra Formica 3D Headless Verification ===")

	var root_node: Node3D = Node3D.new()
	root.add_child(root_node)

	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS

	var world: VoxelWorld = VoxelWorld.new()
	root_node.add_child(world)
	world.generate_world(4219)

	# 1. Chunk-based map rendering tests (8x8 = 64 chunks, local coords, streaming & culling)
	_assert(world.chunks.size() == 64, "World created 64 (8x8) VoxelChunk nodes")
	var c_mid: VoxelChunk = world.get_chunk_at(4, 4)
	_assert(c_mid != null and c_mid.position == Vector3(32.0, 0.0, 32.0), "Chunk (4,4) positioned in chunk-local world coords (32,0,32)")

	var stats_init: Dictionary = world.get_chunk_stats()
	_assert(int(stats_init["active"]) > 0 and int(stats_init["active"]) < 64, "Chunk render distance streams active subset (%d/%d active, %d built)" % [int(stats_init["active"]), int(stats_init["total"]), int(stats_init["built"])])

	var verts: int = world.get_total_vertex_count()
	_assert(verts > 5000, "Active streamed chunks generated faceted mesh (%d vertices)" % verts)

	# Tighten render distance to 2 and verify distant chunk hides
	world.set_render_distance(2)
	world.update_chunk_streaming(Vector3(float(q.x), 5.0, float(q.z)), 16)
	var far_chunk: VoxelChunk = world.get_chunk_at(0, 0)
	var near_chunk: VoxelChunk = world.get_chunk_at(4, 4)
	var stats_r2: Dictionary = world.get_chunk_stats()
	_assert(not far_chunk.visible and near_chunk.visible and int(stats_r2["active"]) <= 25, "Render distance=2 culls far chunk (0,0) (%d/64 active)" % int(stats_r2["active"]))

	# Pan camera focus near (0,0) and verify streaming loads it in
	world.update_chunk_streaming(Vector3(4.0, 5.0, 4.0), 16)
	_assert(far_chunk.visible and far_chunk.is_built, "Streaming activates and meshes chunk (0,0) on camera pan")

	# Restore camera to Queen with default render distance=3
	world.set_render_distance(GameConstants.DEFAULT_RENDER_DISTANCE)
	world.update_chunk_streaming(Vector3(float(q.x), 5.0, float(q.z)), 32)

	# 2. Cutaway slice cap switching
	world.set_slice_y(5)
	var b5: MeshInstance3D = near_chunk.body_meshes[5]
	var b8: MeshInstance3D = near_chunk.body_meshes[8]
	var c5: MeshInstance3D = near_chunk.cap_meshes[5]
	_assert(b5.visible and not b8.visible and c5.visible, "Cutaway slice_y=5 hides Y=8 and shows Y=5 cap")

	world.set_slice_y(GameConstants.WORLD_Y - 1)
	_assert(b8.visible and not c5.visible, "Restoring slice_y=11 shows surface and hides caps")

	# 3. 3D DDA Raycast accuracy at surface and underground slice
	var hit_surf: Dictionary = world.raycast_voxels(Vector3(float(q.x) + 0.5, 20.0, float(q.z) + 0.5), Vector3(0, -1, 0), 40.0, 11)
	_assert(bool(hit_surf.get("hit", false)) and (hit_surf["cell"] as Vector3i).y >= 7, "DDA raycast hits surface voxel at %s" % str(hit_surf.get("cell", Vector3i.ZERO)))

	var hit_sub: Dictionary = world.raycast_voxels(Vector3(float(q.x) + 0.5, 20.0, float(q.z) + 0.5), Vector3(0, -1, 0), 40.0, 5)
	_assert(bool(hit_sub.get("hit", false)) and (hit_sub["cell"] as Vector3i).y <= 5, "DDA raycast respects slice_y=5 cap at %s" % str(hit_sub.get("cell", Vector3i.ZERO)))

	# 4. Exact floor-height sampling
	var fy_exact: float = world.get_exact_floor_y(float(q.x) + 0.5, float(q.z) + 0.5, q.y)
	_assert(fy_exact > 4.8 and fy_exact < 5.2, "Exact bilinear floor Y at Queen Chamber is flush (%.3f)" % fy_exact)

	# 5. Baked Connected High-Detail Ant Rig Check (ALL 5 races — <= 7 MeshInstance3D per ant!)
	var all_rigs_ok: bool = true
	var max_meshes: int = 0
	for rid in AntRaceData.RACE_ORDER:
		var rig: Dictionary = AntMeshBuilder.build_ant_visual(rid, GameConstants.AntCaste.WORKER)
		var vroot: Node3D = rig["root"] as Node3D
		var body_node: Node3D = rig["body"] as Node3D
		var mi_count: int = _count_mesh_instances(vroot)
		max_meshes = maxi(max_meshes, mi_count)
		var ok: bool = (
			int(rig.get("leg_count", 0)) == 6
			and int(rig.get("antenna_count", 0)) == 2
			and is_instance_valid(rig.get("tripod_a"))
			and is_instance_valid(rig.get("tripod_b"))
			and is_instance_valid(rig.get("antennae"))
			and mi_count <= 7
			and is_equal_approx(body_node.position.y, AntMeshBuilder.BODY_HEIGHT)
		)
		if not ok:
			all_rigs_ok = false
		vroot.queue_free()
	_assert(all_rigs_ok, "All 5 races build baked connected 6-leg rigs at exact y=0.0 (max %d MeshInstance3D/ant)" % max_meshes)

	# 6. 3D A* Pathfinding from Queen's Chamber to Surface Entrance
	var pf: PathFinder3D = PathFinder3D.new(world)
	var p_to_surface: Array[Vector3i] = pf.find_path(q, ent)
	_assert(p_to_surface.size() >= 6, "3D A* finds connected tunnel path Queen->Surface (%d steps)" % p_to_surface.size())

	# Setup rooms, ecosystem, and colony manager
	var room_mgr: RoomManager = RoomManager.new(world)
	root_node.add_child(room_mgr)

	var eco: SurfaceEcosystem = SurfaceEcosystem.new(world)
	root_node.add_child(eco)
	eco.populate(4219)

	var colony: ColonyManager = ColonyManager.new()
	root_node.add_child(colony)
	colony.setup(world, pf, room_mgr, eco)

	# 7. Anti-flying & live slice visibility test
	colony.start_colony(GameConstants.AntRace.BLACK)
	var worker: AntUnit = colony.ants[1]
	# Place worker up on surface, slice down to Y=5, tick -> MUST hide!
	worker.position = Vector3(float(ent.x) + 0.5, float(ent.y) + 0.5, float(ent.z) + 0.5)
	colony.set_slice_y(5)
	worker.tick(0.05)
	_assert(not worker.visible, "Ant on surface automatically hides when slice_y=5 (no flying ants above roof)")

	# Restore slice, place worker above mined hole, tick -> MUST drop cleanly to floor!
	colony.set_slice_y(11)
	worker.position = Vector3(float(q.x) + 0.5, float(q.y) + 1.2, float(q.z) + 0.5)
	for _f in range(25):
		worker.tick(0.05)
	var exp_gy: float = colony.get_ground_y_at(worker.position.x, worker.position.z, q.y + 1)
	_assert(absf(worker.position.y - exp_gy) < 0.08, "Gravity grounds airborne ant cleanly to exact floor (y=%.3f vs floor=%.3f)" % [worker.position.y, exp_gy])

	# 8. Voxel mining & building
	var dig_cell: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	world.set_voxel(dig_cell, GameConstants.VoxelType.DIRT)
	var soil_before: float = float(colony.resources["soil"])
	var dig_ok: bool = colony.toggle_dig_order(dig_cell)
	var dig_done: bool = colony.progress_dig_order(dig_cell, 5.0, Vector3(float(dig_cell.x) + 0.5, 5.5, float(dig_cell.z) + 0.5))
	_assert(dig_ok and dig_done and world.get_voxel_v(dig_cell) == GameConstants.VoxelType.AIR and float(colony.resources["soil"]) > soil_before, "Voxel mining removes block and yields resources")

	var build_ok: bool = colony.place_build_order(dig_cell, GameConstants.VoxelType.BUILT_RAMP)
	var build_done: bool = colony.progress_build_order(dig_cell, 5.0, Vector3(float(dig_cell.x) + 0.5, 5.5, float(dig_cell.z) + 0.5))
	_assert(build_ok and build_done and world.get_voxel_v(dig_cell) == GameConstants.VoxelType.BUILT_RAMP, "Voxel building constructs BUILT_RAMP block")
	world.set_voxel(dig_cell, GameConstants.VoxelType.AIR)

	# 9. Room designation & storage capacity expansion (+25% Black Ant bonus & cap clamping)
	var caps_black_before: Dictionary = room_mgr.compute_storage_caps(GameConstants.AntRace.BLACK)
	var caps_red_before: Dictionary = room_mgr.compute_storage_caps(GameConstants.AntRace.RED)
	_assert(int(caps_black_before["food"]) > int(caps_red_before["food"]), "Black Ants receive +25%% room storage bonus (%d vs %d)" % [int(caps_black_before["food"]), int(caps_red_before["food"])])

	var added_room: bool = colony.place_room_order(Vector3i(q.x + 5, q.y, q.z - 1), GameConstants.RoomType.FOOD_STORAGE)
	var caps_after: Dictionary = room_mgr.compute_storage_caps(GameConstants.AntRace.BLACK)
	_assert(added_room and int(caps_after["food"]) > int(caps_black_before["food"]), "Adding Food Storage expands Food cap (%d -> %d)" % [int(caps_black_before["food"]), int(caps_after["food"])])

	colony.deposit_resource("food", 9999.0)
	_assert(colony.get_resource_int("food") == int(caps_after["food"]) and colony.is_storage_full("food"), "Resource storage clamps strictly at room cap and flags full")

	# 10. Simulate ALL 5 playable ant races!
	# 10a. Mushroom Agriculture Ants
	colony.start_colony(GameConstants.AntRace.MUSHROOM)
	var f_tile: Vector3i = room_mgr.get_fungus_tile_needing_food()
	_assert(f_tile.x >= 0, "Mushroom Ants start with hungry Fungus Garden tile")
	var pre_fed_food: float = float(colony.resources["food"])
	colony.complete_feed_fungi(f_tile, 4.0, Vector3(float(f_tile.x) + 0.5, 5.2, float(f_tile.z) + 0.5))
	for _s in range(18):
		room_mgr.tick_fungus(1.0, GameConstants.AntRace.MUSHROOM)
	var harvest_cell: Vector3i = room_mgr.get_fungus_tile_ready_to_harvest()
	var harvested_amt: int = colony.complete_harvest_fungi(harvest_cell, GameConstants.AntRace.MUSHROOM, Vector3(float(harvest_cell.x) + 0.5, 5.2, float(harvest_cell.z) + 0.5))
	colony.deposit_resource("food", float(harvested_amt))
	_assert(colony.total_fungi_fed >= 1 and harvested_amt >= 8 and float(colony.resources["food"]) > pre_fed_food, "Mushroom Ants feed fungi, grow mushrooms, and harvest +%d food" % harvested_amt)

	# 10b. Nectar Ants
	colony.start_colony(GameConstants.AntRace.NECTAR)
	var flower_node: Dictionary = eco.find_nearest_node([GameConstants.SurfaceNodeType.FLOWER, GameConstants.SurfaceNodeType.FRUIT_BUSH], Vector3(float(ent.x), float(ent.y), float(ent.z)))
	_assert(not flower_node.is_empty(), "Surface has flower/fruit nodes for Nectar Ants")
	var n_harv: Dictionary = eco.harvest_from_node(int(flower_node["id"]), 6.0)
	var nectar_resin_before: float = float(colony.resources["resin"])
	for _n in range(8):
		colony.tick(1.0)
	_assert(str(n_harv.get("res_key", "")) == "food" and float(colony.resources["resin"]) > nectar_resin_before, "Nectar Ants harvest flower/fruit food and passively refine bonus Resin")

	# 10c. Vampire Ants
	colony.start_colony(GameConstants.AntRace.VAMPIRE)
	colony.day_time = 0.90
	var night_mult: float = colony.get_ant_speed_mult(GameConstants.AntRace.VAMPIRE)
	var v_prey: PreyCreature = colony.preys[0]
	var killed: bool = v_prey.take_damage(999.0)
	var meat: Dictionary = v_prey.harvest_meat(12.0)
	_assert(night_mult > 1.2 and killed and float(meat.get("food", 0.0)) > 0.0 and colony.total_prey_hunted >= 1, "Vampire Ants get night bonus, hunt prey, and harvest meat")

	# 10d. Red Ants vs Black Ants
	colony.start_colony(GameConstants.AntRace.RED)
	var r_data: Dictionary = AntRaceData.get_race(GameConstants.AntRace.RED)
	var red_cost: Dictionary = AntRaceData.get_adjusted_cost({"soil": 4}, GameConstants.AntRace.RED)
	var black_cost: Dictionary = AntRaceData.get_adjusted_cost({"soil": 4}, GameConstants.AntRace.BLACK)
	_assert(bool(r_data["can_hunt_prey"]) and bool(r_data["can_harvest_fruit"]) and float(r_data["dig_mult"]) >= 1.25 and int(black_cost["soil"]) < int(red_cost["soil"]), "Red Ants have adjusted raider stats; Black Ants have reduced build costs")

	# 10e. Black Ants full colony simulation
	colony.start_colony(GameConstants.AntRace.BLACK)
	for _t in range(40):
		colony.tick(0.25)
	_assert(colony.ants.size() >= 7 and colony.preys.size() >= 10, "Black Ants full colony simulation runs cleanly (%d ants, %d prey)" % [colony.ants.size(), colony.preys.size()])

	# 10f. Smart Task Spreading & Anti-Clumping Tests
	# (i) Dig hard cap (max 2 workers per block) & spillover
	colony.start_colony(GameConstants.AntRace.BLACK)
	var single_dig: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	world.set_voxel(single_dig, GameConstants.VoxelType.DIRT)
	colony.toggle_dig_order(single_dig)
	while colony.ants.size() < 11:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	colony._rebuild_claims_snapshot()
	var dig_assigned: int = 0
	for a in colony.ants:
		if a.caste != GameConstants.AntCaste.QUEEN:
			colony._paths_used_this_frame = 0
			colony._claims_dirty_frame = false
			colony.try_assign_task_to_ant(a)
			if a.pending_task == "dig" and a.target_cell == single_dig:
				dig_assigned += 1
	_assert(dig_assigned == 2, "Single dig order capped at exactly 2 workers (got %d); rest spilled over" % dig_assigned)
	colony.clear_order_at(single_dig)
	world.set_voxel(single_dig, GameConstants.VoxelType.AIR)

	# (ii) Fungus Garden spreading (max 1 harvester & 1 feeder per tile)
	colony.start_colony(GameConstants.AntRace.MUSHROOM)
	var h_seen: Dictionary = {}
	var f_seen: Dictionary = {}
	var dup_fungus: bool = false
	for _k in range(2):
		colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	colony._rebuild_claims_snapshot()
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.WORKER or a.caste == GameConstants.AntCaste.SPECIALIST:
			colony._paths_used_this_frame = 0
			colony._claims_dirty_frame = false
			colony.try_assign_task_to_ant(a)
			if a.pending_task == "harvest_fungi":
				if h_seen.has(a.target_cell):
					dup_fungus = true
				h_seen[a.target_cell] = true
			elif a.pending_task == "feed_fungi":
				if f_seen.has(a.target_cell):
					dup_fungus = true
				f_seen[a.target_cell] = true
	_assert(not dup_fungus and h_seen.size() >= 2, "Mushroom Ants claim distinct Fungus tiles (%d harvest, %d feed, no duplicates)" % [h_seen.size(), f_seen.size()])

	# (iii) Surface foraging spreading (Nectar Ants fan out across >= 4 distinct flower/fruit nodes)
	colony.start_colony(GameConstants.AntRace.NECTAR)
	while colony.ants.size() < 12:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, ent)
	colony._rebuild_claims_snapshot()
	var n_seen: Dictionary = {}
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.WORKER or a.caste == GameConstants.AntCaste.SPECIALIST:
			colony._paths_used_this_frame = 0
			colony._claims_dirty_frame = false
			colony.try_assign_task_to_ant(a)
			if a.pending_task == "forage" and a.target_node_id >= 0:
				n_seen[a.target_node_id] = true
	_assert(n_seen.size() >= 4, "Nectar Ants spread across %d distinct surface flower/fruit nodes" % n_seen.size())

	# (iv) Prey hunting spreading (Vampire Ants fan out across >= 3 distinct prey)
	colony.start_colony(GameConstants.AntRace.VAMPIRE)
	while colony.ants.size() < 10:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, ent)
	colony._rebuild_claims_snapshot()
	var p_seen: Dictionary = {}
	for a in colony.ants:
		if a.caste != GameConstants.AntCaste.QUEEN:
			colony._paths_used_this_frame = 0
			colony._claims_dirty_frame = false
			colony.try_assign_task_to_ant(a)
			if a.pending_task == "hunt" and a.target_prey != null:
				p_seen[a.target_prey.prey_id] = true
	_assert(p_seen.size() >= 3, "Vampire Ants spread hunting across %d distinct prey creatures" % p_seen.size())

	# 11. 100-Ant Performance & Latency Benchmark
	colony.start_colony(GameConstants.AntRace.BLACK)
	while colony.ants.size() < 100:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, Vector3i(q.x + randi_range(-2, 2), q.y, q.z + randi_range(-2, 2)))
	# Queue 16 dig orders across the nest walls
	for dx in range(-4, 4):
		colony.toggle_dig_order(Vector3i(q.x + dx, q.y, q.z + 3))
		colony.toggle_dig_order(Vector3i(q.x + dx, q.y, q.z - 3))
	var focus_pos: Vector3 = Vector3(float(q.x), 5.0, float(q.z))
	# Flush any dirty chunks from earlier tests before timing the 100-ant benchmark
	world.update_chunk_streaming(focus_pos, 64)
	var t0: int = Time.get_ticks_usec()
	var max_tick_ms: float = 0.0
	var mined_before_b: int = colony.total_voxels_mined
	for _b in range(60):
		var ts: int = Time.get_ticks_usec()
		colony.tick(0.05, focus_pos)
		world.update_chunk_streaming(focus_pos, 2)
		var dt_ms: float = float(Time.get_ticks_usec() - ts) / 1000.0
		if dt_ms > max_tick_ms:
			max_tick_ms = dt_ms
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var avg_tick_ms: float = elapsed_ms / 60.0
	var mined_during: int = colony.total_voxels_mined - mined_before_b
	print("BENCH: 100 ants + chunk streaming x 60 ticks = %.2f ms total (avg %.3f ms/tick, max %.3f ms, mined %d blocks)" % [elapsed_ms, avg_tick_ms, max_tick_ms, mined_during])
	_assert(avg_tick_ms < 8.0, "100-ant colony tick latency under 8.0 ms (got %.3f ms/tick)" % avg_tick_ms)

	# Verify binary-heap A* speed (20 calls Queen->Surface)
	var tp0: int = Time.get_ticks_usec()
	for _p in range(20):
		pf.clear_cache()
		pf.find_path(q, ent)
	var avg_path_ms: float = (float(Time.get_ticks_usec() - tp0) / 1000.0) / 20.0
	print("BENCH: Binary-heap uncached A* Queen->Surface = %.3f ms/call" % avg_path_ms)
	_assert(avg_path_ms < 2.0, "Uncached 3D A* latency under 2.0 ms (got %.3f ms/call)" % avg_path_ms)

	root_node.queue_free()

	if _failed:
		print("=== VERIFICATION FAILED ===")
		quit(1)
	else:
		print("ALL_TESTS_PASSED")
		quit(0)

func _count_mesh_instances(node: Node) -> int:
	var c: int = 1 if node is MeshInstance3D else 0
	for ch in node.get_children():
		c += _count_mesh_instances(ch)
	return c
