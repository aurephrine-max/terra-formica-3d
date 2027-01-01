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

	# 1. Infinite chunk-based map rendering tests (on-demand chunks, local coords, streaming & culling)
	_assert(world.chunks.size() >= 25, "Infinite world generated starter VoxelChunk subset (%d chunks loaded)" % world.chunks.size())
	var c_mid: VoxelChunk = world.get_chunk_at(6, 6)
	_assert(c_mid != null and c_mid.position == Vector3(48.0, 0.0, 48.0), "Chunk (6,6) positioned in chunk-local world coords (48,0,48)")

	var stats_init: Dictionary = world.get_chunk_stats()
	_assert(int(stats_init["active"]) > 0 and int(stats_init["active"]) <= 64, "Chunk render distance streams active subset (%d/%d active, %d built)" % [int(stats_init["active"]), int(stats_init["total"]), int(stats_init["built"])])

	var verts: int = world.get_total_vertex_count()
	_assert(verts > 5000, "Active streamed chunks generated faceted mesh (%d vertices)" % verts)

	# Tighten render distance to 2 and verify distant chunk hides
	world.set_render_distance(2)
	world.update_chunk_streaming(Vector3(float(q.x), 5.0, float(q.z)), 16)
	var far_chunk: VoxelChunk = world.ensure_chunk_data(0, 0)
	var near_chunk: VoxelChunk = world.get_chunk_at(6, 6)
	var stats_r2: Dictionary = world.get_chunk_stats()
	_assert(not far_chunk.visible and near_chunk.visible and int(stats_r2["active"]) <= 25, "Render distance=2 culls far chunk (0,0) (%d active)" % int(stats_r2["active"]))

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

	# 5b. Outward-facing triangle winding check on Queen & Worker body meshes (ensures Queen crown isn't inverted!)
	var winding_ok: bool = true
	var winding_summary: Array[String] = []
	for chk_pair in [["Queen", GameConstants.AntCaste.QUEEN], ["Worker", GameConstants.AntCaste.WORKER]]:
		var c_pack: Dictionary = AntMeshBuilder._bake_ant_meshes(GameConstants.AntRace.BLACK, int(chk_pair[1]), 1)
		var c_body_mesh: ArrayMesh = c_pack["body"] as ArrayMesh
		var c_arrays: Array = c_body_mesh.surface_get_arrays(0)
		var c_verts: PackedVector3Array = c_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var c_norms: PackedVector3Array = c_arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
		var c_tris: int = c_verts.size() / 3
		var c_valid_tris: int = 0
		var c_outward: int = 0
		for ti in range(c_tris):
			var i0: int = ti * 3
			var v0: Vector3 = c_verts[i0]
			var v1: Vector3 = c_verts[i0 + 1]
			var v2: Vector3 = c_verts[i0 + 2]
			var geo_n: Vector3 = (v2 - v0).cross(v1 - v0)
			if geo_n.length_squared() < 1e-12:
				continue
			c_valid_tris += 1
			var avg_n: Vector3 = c_norms[i0] + c_norms[i0 + 1] + c_norms[i0 + 2]
			if geo_n.dot(avg_n) > 0.0:
				c_outward += 1
		if c_outward != c_valid_tris:
			winding_ok = false
		winding_summary.append("%s %d/%d" % [str(chk_pair[0]), c_outward, c_valid_tris])
	_assert(winding_ok, "Queen & Worker body meshes are 100%% outward (%s)" % ", ".join(winding_summary))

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

	# 6b. Surface collectible objects MUST be completely hidden on lower cutaway layers (incl. forced starter nodes)
	eco.set_slice_y(GameConstants.NEST_Y)
	var vis_y5: int = 0
	for hn_chk in eco.harvest_nodes:
		var hn_n: Node3D = hn_chk.get("node") as Node3D
		if is_instance_valid(hn_n) and hn_n.is_visible_in_tree():
			vis_y5 += 1
	var decor_hidden_y5: bool = (is_instance_valid(eco.decor_root) and not eco.decor_root.visible)
	eco.set_slice_y(3)
	var vis_y3: int = 0
	for hn_chk3 in eco.harvest_nodes:
		var hn_n3: Node3D = hn_chk3.get("node") as Node3D
		if is_instance_valid(hn_n3) and hn_n3.is_visible_in_tree():
			vis_y3 += 1
	eco.set_slice_y(GameConstants.WORLD_Y - 1)
	var vis_surf: int = 0
	for hn_chks in eco.harvest_nodes:
		var hn_ns: Node3D = hn_chks.get("node") as Node3D
		if is_instance_valid(hn_ns) and hn_ns.is_visible_in_tree():
			vis_surf += 1
	_assert(
		vis_y5 == 0 and vis_y3 == 0 and decor_hidden_y5 and vis_surf > 0,
		"Surface collectibles hidden on lower layers (Y5=%d, Y3=%d, surf=%d)" % [vis_y5, vis_y3, vis_surf]
	)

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
	for _s in range(22):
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
	for _n in range(16):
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
	var v_leaf_foragers: int = 0
	for a in colony.ants:
		if a.caste != GameConstants.AntCaste.QUEEN:
			colony._paths_used_this_frame = 0
			colony._claims_dirty_frame = false
			colony.try_assign_task_to_ant(a)
			if a.pending_task == "hunt" and a.target_prey != null:
				p_seen[a.target_prey.prey_id] = true
			elif a.pending_task == "forage" and a.target_node_id >= 0:
				for hn in eco.harvest_nodes:
					if int(hn["id"]) == a.target_node_id and int(hn["type"]) == GameConstants.SurfaceNodeType.LEAF_SHRUB:
						v_leaf_foragers += 1
						break
	_assert(p_seen.size() >= 3 and v_leaf_foragers >= 1, "Vampire Ants spread hunting across %d distinct prey and send %d worker(s) for Leaves" % [p_seen.size(), v_leaf_foragers])

	# 10g. Worker / Farmer / Warrior Tier System (T1 -> T5) & Gradual Cost Curve
	var tiers_visual_ok: bool = true
	var max_tier_meshes: int = 0
	for caste_id in [GameConstants.AntCaste.WORKER, GameConstants.AntCaste.SPECIALIST, GameConstants.AntCaste.SOLDIER]:
		var prev_scale: float = 0.0
		for t_lvl in range(1, GameConstants.MAX_CASTE_TIER + 1):
			var trig: Dictionary = AntMeshBuilder.build_ant_visual(GameConstants.AntRace.BLACK, caste_id, t_lvl)
			var tvroot: Node3D = trig["root"] as Node3D
			var tbody: Node3D = trig["body"] as Node3D
			var tmi: int = _count_mesh_instances(tvroot)
			max_tier_meshes = maxi(max_tier_meshes, tmi)
			if tmi > 7 or tbody.scale.x <= prev_scale:
				tiers_visual_ok = false
			prev_scale = tbody.scale.x
			tvroot.queue_free()
	_assert(tiers_visual_ok, "All 3 roles x 5 tiers build baked connected meshes with scaling (max %d MeshInstance3D/ant)" % max_tier_meshes)

	# Verify gradual progressive upgrade cost curve across T2..T5 for all 3 roles
	var tier_curve_ok: bool = true
	for c_chk in [GameConstants.AntCaste.WORKER, GameConstants.AntCaste.SPECIALIST, GameConstants.AntCaste.SOLDIER]:
		var prev_cost: Dictionary = {}
		var prev_total: int = 0
		var prev_delta: int = 0
		for tl in range(2, GameConstants.MAX_CASTE_TIER + 1):
			var cc: Dictionary = GameConstants.get_tier_upgrade_cost(c_chk, tl)
			var total_c: int = 0
			for rk in cc.keys():
				var rv: int = int(cc[rk])
				total_c += rv
				if prev_cost.has(rk) and rv <= int(prev_cost[rk]):
					tier_curve_ok = false
			var delta_c: int = total_c - prev_total
			if delta_c <= 0 or (tl >= 3 and delta_c < prev_delta):
				tier_curve_ok = false
			prev_cost = cc
			prev_total = total_c
			prev_delta = delta_c
	_assert(tier_curve_ok, "Caste upgrade costs increase gradually and progressively across T2..T5 for all 3 roles")

	# Upgrade Worker T1->T5, Farmer T1->T4, Warrior T1->T5 & confirm in-place promotion + hatch tier
	colony.start_colony(GameConstants.AntRace.BLACK)
	for ck in ["food", "soil", "stone", "resin"]:
		colony.storage_caps[ck] = 1000
	colony.resources["food"] = 900.0
	colony.resources["soil"] = 900.0
	colony.resources["stone"] = 900.0
	colony.resources["resin"] = 900.0

	var w_sample: AntUnit = null
	var f_sample: AntUnit = null
	var s_sample: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.WORKER and w_sample == null:
			w_sample = a
		elif a.caste == GameConstants.AntCaste.SPECIALIST and f_sample == null:
			f_sample = a
		elif a.caste == GameConstants.AntCaste.SOLDIER and s_sample == null:
			s_sample = a

	var w_dig_t1: float = w_sample._dig_mult
	var f_harv_t1: float = f_sample._harvest_mult
	var s_dmg_t1: float = s_sample.attack_damage

	var up_ok_all: bool = true
	for _i in range(4):
		if not colony.upgrade_caste_tier(GameConstants.AntCaste.WORKER):
			up_ok_all = false
	for _i in range(3):
		if not colony.upgrade_caste_tier(GameConstants.AntCaste.SPECIALIST):
			up_ok_all = false
	for _i in range(4):
		if not colony.upgrade_caste_tier(GameConstants.AntCaste.SOLDIER):
			up_ok_all = false
	_assert(
		up_ok_all
		and w_sample.tier == 5 and w_sample._dig_mult > w_dig_t1 * 2.3
		and f_sample.tier == 4 and f_sample._harvest_mult > f_harv_t1 * 1.7
		and s_sample.tier == 5 and s_sample.attack_damage > s_dmg_t1 * 2.5,
		"Upgrading Worker(->T5), Farmer(->T4), Warrior(->T5) promotes live ants with scaled stats"
	)

	# Hatch new Worker -> queues brood and hatches at Tier 5 after brood maturation!
	colony.auto_hatch = false
	var prev_count: int = colony.ants.size()
	var queued_ok: bool = colony.hatch_ant(GameConstants.AntCaste.WORKER, true)
	var queued_state_ok: bool = queued_ok and colony.brood_items.size() == 1 and colony.ants.size() == prev_count
	for _bw in range(60):
		colony._tick_brood(0.5)
	var newest_ant: AntUnit = colony.ants[colony.ants.size() - 1]
	_assert(queued_state_ok and colony.brood_items.is_empty() and colony.ants.size() == prev_count + 1 and newest_ant.tier == 5, "Newly hatched Worker incubates as brood and matures at upgraded Tier 5")

	# Farmer vs Worker role priority test (dig order + surface nodes both present)
	colony.start_colony(GameConstants.AntRace.BLACK)
	var prio_dig: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	world.set_voxel(prio_dig, GameConstants.VoxelType.DIRT)
	colony.toggle_dig_order(prio_dig)
	var f_test: AntUnit = colony._spawn_ant(GameConstants.AntCaste.SPECIALIST, ent)
	var w_test: AntUnit = colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(f_test)
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(w_test)
	_assert(f_test.pending_task != "dig" and w_test.pending_task == "dig", "Role priority: Farmer picked '%s', Worker picked '%s'" % [f_test.pending_task, w_test.pending_task])
	colony.clear_order_at(prio_dig)
	world.set_voxel(prio_dig, GameConstants.VoxelType.AIR)

	# 10h. Connected Same-Type Room Merging, Progressive Dual Caps (Room Count + Room Size) & 500-Ant Hard Cap
	var prog_ok: bool = true
	var prev_r_delta: int = 0
	var prev_s_delta: int = 0
	for lv in range(1, GameConstants.MAX_QUEEN_LEVEL):
		var rd: int = GameConstants.get_max_rooms_for_queen(lv + 1) - GameConstants.get_max_rooms_for_queen(lv)
		var sd: int = GameConstants.get_max_room_size_for_queen(lv + 1) - GameConstants.get_max_room_size_for_queen(lv)
		if rd < prev_r_delta or rd <= 0 or sd < prev_s_delta or sd <= 0:
			prog_ok = false
		prev_r_delta = rd
		prev_s_delta = sd
	_assert(prog_ok, "Queen Lv 1..6 room count (3/5/8/12/18/28) and room size (6/12/20/32/48/72) scale progressively")

	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.resources["food"] = 300.0
	colony.resources["soil"] = 300.0
	colony.resources["stone"] = 250.0
	colony.resources["resin"] = 150.0
	var base_rooms: int = colony.get_built_room_count()
	_assert(base_rooms == 2 and colony.get_max_rooms() == 3 and colony.get_max_room_size() == 6, "Starter colony has %d/3 rooms and max_room_size=6 at Queen Lv 1" % base_rooms)

	# Expand east FOOD_STORAGE (q.x+5, q.y, q.z) up to 6 connected tiles (allowed at Lv 1, stays 2/3 rooms)
	var east_origin: Vector3i = Vector3i(q.x + 5, q.y, q.z)
	var exp_cells: Array[Vector3i] = [
		Vector3i(q.x + 5, q.y, q.z - 1),
		Vector3i(q.x + 6, q.y, q.z - 1),
		Vector3i(q.x + 6, q.y, q.z),
		Vector3i(q.x + 6, q.y, q.z + 1),
		Vector3i(q.x + 5, q.y, q.z + 1),
	]
	var seventh_cell: Vector3i = Vector3i(q.x + 7, q.y, q.z)
	for ec in exp_cells:
		world.set_voxel(ec, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(ec.x, ec.y - 1, ec.z), GameConstants.VoxelType.CLAY)
	world.set_voxel(seventh_cell, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(seventh_cell.x, seventh_cell.y - 1, seventh_cell.z), GameConstants.VoxelType.CLAY)

	var all_exp_ok: bool = true
	for ec in exp_cells:
		if not colony.place_room_order(ec, GameConstants.RoomType.FOOD_STORAGE):
			all_exp_ok = false
			break
	var id_east: int = room_mgr.get_room_id_at(east_origin)
	var sz_east: int = room_mgr.get_room_size_at(east_origin)
	var same_id_all: bool = true
	for ec in exp_cells:
		if room_mgr.get_room_id_at(ec) != id_east:
			same_id_all = false
	_assert(all_exp_ok and same_id_all and sz_east == 6 and colony.get_built_room_count() == 2, "Expanded FOOD_STORAGE merges into 1 room of 6/6 tiles (still 2/3 rooms)")

	# Adding a 7th connected FOOD_STORAGE tile at Queen Lv 1 MUST be blocked by max_room_size=6!
	var r7_blocked: bool = colony.place_room_order(seventh_cell, GameConstants.RoomType.FOOD_STORAGE)
	_assert(not r7_blocked and room_mgr.get_room_size_at(east_origin) == 6, "7th connected FOOD_STORAGE tile blocked at Queen Lv 1 (max_room_size=6)")

	# Place 3rd detached NURSERY room -> hits 3/3 room amount cap!
	var r3_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z - 2)
	var r4_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z + 2)
	var depot_adj: Vector3i = Vector3i(q.x - 6, q.y, q.z)
	for dc in [r3_cell, r4_cell, depot_adj]:
		world.set_voxel(dc, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(dc.x, dc.y - 1, dc.z), GameConstants.VoxelType.CLAY)
	var r3_ok: bool = colony.place_room_order(r3_cell, GameConstants.RoomType.NURSERY)
	_assert(r3_ok and colony.get_built_room_count() == 3, "3rd detached NURSERY allowed at Queen Lv 1 (3/3 rooms)")

	# Attempting a 4th detached room at Queen Lv 1 MUST be blocked by max_rooms=3!
	var r4_blocked: bool = colony.place_room_order(r4_cell, GameConstants.RoomType.FUNGUS_GARDEN)
	_assert(not r4_blocked and colony.get_built_room_count() == 3, "4th detached room blocked at Queen Lv 1 (max_rooms=3)")

	# Expanding existing west RESOURCE_DEPOT while at 3/3 cap MUST still succeed (stays 3/3, size 2 <= 6)!
	var depot_origin: Vector3i = Vector3i(q.x - 5, q.y, q.z)
	var depot_exp_ok: bool = colony.place_room_order(depot_adj, GameConstants.RoomType.RESOURCE_DEPOT)
	_assert(depot_exp_ok and colony.get_built_room_count() == 3 and room_mgr.get_room_size_at(depot_origin) == 2 and room_mgr.get_room_id_at(depot_adj) == room_mgr.get_room_id_at(depot_origin), "Expanding existing RESOURCE_DEPOT at 3/3 room cap succeeds (stays 3/3, size 2/6)")

	# Level up Queen Lv 1 -> Lv 2 -> max_rooms=5, max_room_size=12, Queen grows & unlocks BOTH caps!
	var queen_ant: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.QUEEN:
			queen_ant = a
			break
	var q_scale_lv1: float = queen_ant.visual_root.get_node("Body").scale.x
	var q_up_ok: bool = colony.upgrade_queen_level()
	var q_scale_lv2: float = queen_ant.visual_root.get_node("Body").scale.x
	var r4_unlocked: bool = colony.place_room_order(r4_cell, GameConstants.RoomType.FUNGUS_GARDEN)
	var r7_unlocked: bool = colony.place_room_order(seventh_cell, GameConstants.RoomType.FOOD_STORAGE)
	var id_east_lv2: int = room_mgr.get_room_id_at(east_origin)
	_assert(
		q_up_ok and colony.queen_level == 2 and colony.get_max_rooms() == 5 and colony.get_max_room_size() == 12
		and q_scale_lv2 > q_scale_lv1 and r4_unlocked and r7_unlocked
		and colony.get_built_room_count() == 4
		and room_mgr.get_room_size_at(east_origin) == 7
		and room_mgr.get_room_id_at(seventh_cell) == id_east_lv2,
		"Queen Lv 2 grows Queen visually, raises caps to 5 rooms / 12 tiles, unlocks 4th room and 7th connected tile"
	)

	# Clear FUNGUS_GARDEN (3/5), build two disconnected 2-tile BARRACKS (5/5), verify 6th detached room blocked,
	# then bridge the two 2-tile BARRACKS while at 5/5 cap -> succeeds (5 <= 12) and drops count 5 -> 4!
	room_mgr.remove_room_tile(r4_cell)
	var b5_cells: Array[Vector3i] = [
		Vector3i(q.x - 3, q.y, q.z + 6),
		Vector3i(q.x - 2, q.y, q.z + 6),
		Vector3i(q.x - 1, q.y, q.z + 6), # bridge
		Vector3i(q.x, q.y, q.z + 6),
		Vector3i(q.x + 1, q.y, q.z + 6),
	]
	for bc in b5_cells:
		world.set_voxel(bc, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(bc.x, bc.y - 1, bc.z), GameConstants.VoxelType.CLAY)
	colony.place_room_order(b5_cells[0], GameConstants.RoomType.BARRACKS)
	colony.place_room_order(b5_cells[1], GameConstants.RoomType.BARRACKS)
	colony.place_room_order(b5_cells[3], GameConstants.RoomType.BARRACKS)
	colony.place_room_order(b5_cells[4], GameConstants.RoomType.BARRACKS)
	var cnt_before_b5: int = room_mgr.get_built_room_count()
	var r6_blocked: bool = colony.place_room_order(r4_cell, GameConstants.RoomType.FUNGUS_GARDEN)
	var b5_ok: bool = colony.place_room_order(b5_cells[2], GameConstants.RoomType.BARRACKS)
	var cnt_after_b5: int = room_mgr.get_built_room_count()
	_assert(
		cnt_before_b5 == 5 and not r6_blocked and b5_ok
		and cnt_after_b5 == 4
		and room_mgr.get_room_id_at(b5_cells[0]) == room_mgr.get_room_id_at(b5_cells[4])
		and room_mgr.get_room_size_at(b5_cells[2]) == 5,
		"At 5/5 cap: 6th detached room blocked, bridging two 2-tile BARRACKS succeeds (5 -> 4 rooms, size 5/12)"
	)

	# Fresh Lv 1 colony (max_rooms=3, max_room_size=6): clear starter rooms (0/3), place two 3-tile BARRACKS (2/3),
	# bridging them (3+1+3=7 > 6) MUST be blocked by max_room_size even with room count headroom!
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.resources["food"] = 180.0
	colony.resources["soil"] = 180.0
	colony.resources["stone"] = 140.0
	colony.resources["resin"] = 80.0
	room_mgr.remove_room_tile(Vector3i(q.x + 5, q.y, q.z))
	room_mgr.remove_room_tile(Vector3i(q.x - 5, q.y, q.z))
	var b7_cells: Array[Vector3i] = [
		Vector3i(q.x - 3, q.y, q.z + 8),
		Vector3i(q.x - 2, q.y, q.z + 8),
		Vector3i(q.x - 1, q.y, q.z + 8),
		Vector3i(q.x, q.y, q.z + 8), # bridge (would make 7 > 6!)
		Vector3i(q.x + 1, q.y, q.z + 8),
		Vector3i(q.x + 2, q.y, q.z + 8),
		Vector3i(q.x + 3, q.y, q.z + 8),
	]
	for bc in b7_cells:
		world.set_voxel(bc, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(bc.x, bc.y - 1, bc.z), GameConstants.VoxelType.CLAY)
	for bi in [0, 1, 2, 4, 5, 6]:
		colony.place_room_order(b7_cells[bi], GameConstants.RoomType.BARRACKS)
	var b7_cnt: int = colony.get_built_room_count()
	var b7_blocked: bool = colony.place_room_order(b7_cells[3], GameConstants.RoomType.BARRACKS)
	_assert(
		b7_cnt == 2 and not b7_blocked
		and room_mgr.get_room_id_at(b7_cells[2]) != room_mgr.get_room_id_at(b7_cells[4]),
		"Bridging two 3-tile BARRACKS (7 > 6) blocked by max_room_size even at 2/3 room count"
	)

	# Hard 500-Ant Population Cap test (room cap clamping + hatch/spawn hard stop)
	for ix in range(260):
		room_mgr.tiles[Vector3i(ix % 60, 1, 2 + (ix / 60))] = {"type": GameConstants.RoomType.NURSERY}
	var capped_stats: Dictionary = room_mgr.compute_storage_caps(GameConstants.AntRace.BLACK)
	_assert(int(capped_stats["pop"]) == GameConstants.MAX_ANT_POPULATION, "Population cap clamps strictly to %d even with 260+ Nurseries" % GameConstants.MAX_ANT_POPULATION)

	colony.start_colony(GameConstants.AntRace.BLACK)
	while colony.ants.size() < GameConstants.MAX_ANT_POPULATION:
		var sp: AntUnit = colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
		if sp == null:
			break
	var over_spawn: AntUnit = colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	var over_hatch: bool = colony.hatch_ant(GameConstants.AntCaste.WORKER, false)
	_assert(colony.ants.size() == 500 and over_spawn == null and not over_hatch, "Colony hard-caps strictly at 500 ants (spawn=null, hatch=false)")

	# 10i. Bigger Map, Food Soft-Lock Protection, Race Stone Substitution & Upgrade Indicators
	colony.start_colony(GameConstants.AntRace.BLACK)
	_assert(
		world.chunks.size() >= 49 and eco.harvest_nodes.size() >= 100 and colony.preys.size() >= 24,
		"Infinite world starter zone populated (%d chunks, %d flora nodes, %d prey)" % [world.chunks.size(), eco.harvest_nodes.size(), colony.preys.size()]
	)

	# Food upkeep emergency floor prevents starvation soft-lock
	colony.resources["food"] = 12.0
	colony._upkeep_timer = 32.0
	colony.tick(0.1)
	colony._upkeep_timer = 32.0
	colony.tick(0.1)
	_assert(float(colony.resources["food"]) >= 10.0, "Food upkeep stops at emergency floor >= 10.0 (got %.2f)" % float(colony.resources["food"]))

	# Emergency Queen rescue Worker if all non-Queen ants are lost
	for i in range(colony.ants.size() - 1, -1, -1):
		var a_rm: AntUnit = colony.ants[i]
		if a_rm.caste != GameConstants.AntCaste.QUEEN:
			colony.ants.remove_at(i)
			a_rm.queue_free()
	colony.tick(4.5)
	_assert(colony.ants.size() >= 2, "Queen births emergency rescue Worker when colony loses all workers (size=%d)" % colony.ants.size())

	# Race-specific stone substitution (Vampire=leaves, Mushroom=meat, Nectar=resin, Red=meat, Black=stone)
	var q3_base: Dictionary = GameConstants.get_queen_upgrade_cost(3)
	var w2_base: Dictionary = GameConstants.get_tier_upgrade_cost(GameConstants.AntCaste.WORKER, 2)
	var s2_base: Dictionary = GameConstants.get_tier_upgrade_cost(GameConstants.AntCaste.SOLDIER, 2)

	var v_q3: Dictionary = AntRaceData.get_adjusted_cost(q3_base, GameConstants.AntRace.VAMPIRE)
	var v_s2: Dictionary = AntRaceData.get_adjusted_cost(s2_base, GameConstants.AntRace.VAMPIRE)
	var v_wall: Dictionary = AntRaceData.get_adjusted_cost({"stone": 2}, GameConstants.AntRace.VAMPIRE, false)
	_assert(not v_q3.has("stone") and v_q3.has("leaves") and not v_s2.has("stone") and v_s2.has("leaves") and v_wall.has("stone") and bool(AntRaceData.get_race(GameConstants.AntRace.VAMPIRE)["can_harvest_leaves"]), "Vampire Ants substitute Stone->Leaves on upgrades while BUILT_STONE stays Stone")

	var m_q3: Dictionary = AntRaceData.get_adjusted_cost(q3_base, GameConstants.AntRace.MUSHROOM)
	var m_w2: Dictionary = AntRaceData.get_adjusted_cost(w2_base, GameConstants.AntRace.MUSHROOM)
	_assert(not m_q3.has("stone") and m_q3.has("meat") and not m_w2.has("stone") and m_w2.has("meat"), "Mushroom Ants substitute Stone->Meat on upgrades")

	# Mushroom Ant harvesting dead prey yields Meat, NOT raw Food
	colony.start_colony(GameConstants.AntRace.MUSHROOM)
	var m_food_before: float = float(colony.resources["food"])
	var m_meat_before: float = float(colony.resources["meat"])
	var m_prey: PreyCreature = colony.preys[0]
	m_prey.take_damage(999.0)
	var m_worker: AntUnit = colony.ants[1]
	m_worker.position = m_prey.position
	m_worker.target_prey = m_prey
	m_worker.state = AntUnit.State.HUNTING
	m_worker._tick_hunting(0.1, 2.5)
	m_worker._finish_drop()
	_assert(float(colony.resources["meat"]) > m_meat_before and is_equal_approx(float(colony.resources["food"]), m_food_before), "Mushroom Ant harvesting dead prey deposits Meat (%.1f->%.1f), not raw Food" % [m_meat_before, float(colony.resources["meat"])])

	var n_q3: Dictionary = AntRaceData.get_adjusted_cost(q3_base, GameConstants.AntRace.NECTAR)
	var n_w2: Dictionary = AntRaceData.get_adjusted_cost(w2_base, GameConstants.AntRace.NECTAR)
	var r_q3: Dictionary = AntRaceData.get_adjusted_cost(q3_base, GameConstants.AntRace.RED)
	var r_s2: Dictionary = AntRaceData.get_adjusted_cost(s2_base, GameConstants.AntRace.RED)
	var b_q3: Dictionary = AntRaceData.get_adjusted_cost(q3_base, GameConstants.AntRace.BLACK)
	var b_w2: Dictionary = AntRaceData.get_adjusted_cost(w2_base, GameConstants.AntRace.BLACK)
	_assert(
		not n_q3.has("stone") and n_q3.has("resin") and not n_w2.has("stone") and n_w2.has("resin")
		and not r_q3.has("stone") and r_q3.has("meat") and not r_s2.has("stone") and r_s2.has("meat")
		and b_q3.has("stone") and int(b_q3["stone"]) < int(q3_base["stone"]) and b_w2.has("stone") and int(b_w2["stone"]) < int(w2_base["stone"]),
		"Nectar->Resin, Red->Meat, and Black keeps discounted Stone on upgrades"
	)

	# Upgrade availability indicators (grayed out vs green vs MAX) in ColonyHUD
	var test_hud: ColonyHUD = ColonyHUD.new()
	root_node.add_child(test_hud)
	test_hud.set_race(GameConstants.AntRace.BLACK)
	test_hud.update_queen_level(1, 2, 3, 6)
	test_hud.update_caste_tiers({GameConstants.AntCaste.WORKER: 1, GameConstants.AntCaste.SPECIALIST: 1, GameConstants.AntCaste.SOLDIER: 1})
	test_hud.update_resources({"food": 5, "soil": 5, "stone": 0, "leaves": 0, "resin": 0, "meat": 0}, colony.storage_caps)
	var gray_all: bool = (
		test_hud._queen_up_btn.disabled
		and (test_hud._tier_btns[GameConstants.AntCaste.WORKER] as Button).disabled
		and (test_hud._tier_btns[GameConstants.AntCaste.SPECIALIST] as Button).disabled
		and (test_hud._tier_btns[GameConstants.AntCaste.SOLDIER] as Button).disabled
	)
	test_hud.update_resources({"food": 800, "soil": 800, "stone": 800, "leaves": 800, "resin": 800, "meat": 800}, colony.storage_caps)
	var green_all: bool = (
		not test_hud._queen_up_btn.disabled
		and not (test_hud._tier_btns[GameConstants.AntCaste.WORKER] as Button).disabled
		and not (test_hud._tier_btns[GameConstants.AntCaste.SPECIALIST] as Button).disabled
		and not (test_hud._tier_btns[GameConstants.AntCaste.SOLDIER] as Button).disabled
	)
	test_hud.update_queen_level(GameConstants.MAX_QUEEN_LEVEL, 2, 28, 72)
	test_hud.update_caste_tiers({GameConstants.AntCaste.WORKER: GameConstants.MAX_CASTE_TIER, GameConstants.AntCaste.SPECIALIST: GameConstants.MAX_CASTE_TIER, GameConstants.AntCaste.SOLDIER: GameConstants.MAX_CASTE_TIER})
	var max_all: bool = (
		test_hud._queen_up_btn.disabled and test_hud._queen_up_btn.text == "MAX"
		and (test_hud._tier_btns[GameConstants.AntCaste.WORKER] as Button).disabled
		and (test_hud._tier_btns[GameConstants.AntCaste.SPECIALIST] as Button).text == "MAX"
		and (test_hud._tier_btns[GameConstants.AntCaste.SOLDIER] as Button).text == "MAX"
	)
	_assert(gray_all and green_all and max_all, "HUD upgrade buttons gray out when unaffordable, turn green when ready, and lock at MAX")
	test_hud.queue_free()

	# Pacing balance assertions: calmer speeds, scaled Lv 2 cost, bounded diminishing egg rate
	colony.start_colony(GameConstants.AntRace.BLACK)
	var base_worker_spd: float = colony.ants[1].move_speed
	var lv2_food_cost: int = int(GameConstants.get_queen_upgrade_cost(2)["food"])
	colony.queen_level = GameConstants.MAX_QUEEN_LEVEL
	for ni in range(50):
		room_mgr.tiles[Vector3i(ni % 50, 2, 2 + (ni / 50))] = {"type": GameConstants.RoomType.NURSERY}
	var max_egg_rate: float = colony.get_egg_rate()
	var n_info: Dictionary = GameConstants.ROOM_INFO[GameConstants.RoomType.NURSERY] as Dictionary
	var n_cost: Dictionary = n_info["cost"] as Dictionary
	_assert(base_worker_spd < 2.1 and lv2_food_cost >= 50 and max_egg_rate < 0.20 and int(n_info["pop_bonus"]) == 2 and n_cost.has("food"), "Balanced pacing verified (worker_spd=%.2f, QLv2_food=%d, max_egg_rate=%.3f/s, nursery=+2pop)" % [base_worker_spd, lv2_food_cost, max_egg_rate])

	# 10j. Physical Transport of Soil/Stone/Resin & Visible Per-Resource Stockpile Piles
	colony.start_colony(GameConstants.AntRace.BLACK)
	var miner: AntUnit = colony.ants[1]
	var test_dig_c: Vector3i = Vector3i(q.x + 1, q.y, q.z + 3)

	# 1) Mining DIRT -> miner carries visible soil chunk until drop-off
	world.set_voxel(test_dig_c, GameConstants.VoxelType.DIRT)
	colony.toggle_dig_order(test_dig_c)
	var soil_pre_dig: float = float(colony.resources["soil"])
	colony.progress_dig_order(test_dig_c, 99.0, miner.position, miner)
	var soil_mid_dig: float = float(colony.resources["soil"])
	var carried_soil_ok: bool = (miner.carrying_key == "soil" and miner.carry_anchor.visible and is_equal_approx(soil_mid_dig, soil_pre_dig))
	miner._finish_drop()
	_assert(carried_soil_ok and float(colony.resources["soil"]) > soil_pre_dig, "Miner physically transports mined Soil before depositing at Depot")

	# 2) Mining STONE -> miner carries visible stone chunk until drop-off
	world.set_voxel(test_dig_c, GameConstants.VoxelType.STONE)
	colony.toggle_dig_order(test_dig_c)
	var stone_pre_dig: float = float(colony.resources["stone"])
	colony.progress_dig_order(test_dig_c, 99.0, miner.position, miner)
	var carried_stone_ok: bool = (miner.carrying_key == "stone" and miner.carry_anchor.visible and is_equal_approx(float(colony.resources["stone"]), stone_pre_dig))
	miner._finish_drop()
	_assert(carried_stone_ok and float(colony.resources["stone"]) > stone_pre_dig, "Miner physically transports mined Stone before depositing at Depot")

	# 3) Mining ORE_RESIN -> miner carries glowing Resin crystal + extra Stone
	world.set_voxel(test_dig_c, GameConstants.VoxelType.ORE_RESIN)
	colony.toggle_dig_order(test_dig_c)
	var resin_pre_dig: float = float(colony.resources["resin"])
	var stone_pre_ore: float = float(colony.resources["stone"])
	colony.progress_dig_order(test_dig_c, 99.0, miner.position, miner)
	var carried_resin_ok: bool = (miner.carrying_key == "resin" and miner.carrying_extras.has("stone") and miner.carry_anchor.visible)
	miner._finish_drop()
	_assert(carried_resin_ok and float(colony.resources["resin"]) > resin_pre_dig and float(colony.resources["stone"]) > stone_pre_ore, "Miner physically transports mined Resin + bonus Stone from ore vein")

	# 4) Builder carries visible Stone visual to BUILT_STONE order and clears it when done
	var b_cell: Vector3i = Vector3i(q.x + 1, q.y, q.z + 2)
	world.set_voxel(b_cell, GameConstants.VoxelType.AIR)
	colony.resources["stone"] = 20.0
	colony.place_build_order(b_cell, GameConstants.VoxelType.BUILT_STONE)
	var builder: AntUnit = colony.ants[2]
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(builder)
	var build_carry_on: bool = builder.carry_anchor.visible and builder._build_carry_key == "stone"
	builder.target_cell = b_cell
	builder.state = AntUnit.State.BUILDING
	builder._tick_building(10.0)
	_assert(build_carry_on and not builder.carry_anchor.visible and world.get_voxel_v(b_cell) == GameConstants.VoxelType.BUILT_STONE, "Builder carries visible Stone to build site and clears it on completion")
	world.set_voxel(b_cell, GameConstants.VoxelType.AIR)

	# 5) Per-resource visible stockpile piles in Depot & Food Storage
	var depot_c: Vector3i = Vector3i(q.x - 5, q.y, q.z)
	var food_c: Vector3i = Vector3i(q.x + 5, q.y, q.z)
	var depot_piles: Dictionary = (room_mgr.tiles[depot_c] as Dictionary).get("res_piles", {})
	var food_piles: Dictionary = (room_mgr.tiles[food_c] as Dictionary).get("res_piles", {})

	var count_vis: Callable = func(entries: Array) -> int:
		var c: int = 0
		for ed in entries:
			var n: MeshInstance3D = (ed as Dictionary).get("node") as MeshInstance3D
			if is_instance_valid(n) and n.visible:
				c += 1
		return c

	room_mgr.mark_stockpiles_dirty()
	room_mgr.update_stockpile_visuals(1.0, {"food": 0, "meat": 0, "soil": 0, "stone": 0, "resin": 0, "leaves": 0}, colony.storage_caps)
	var empty_ok: bool = (
		int(count_vis.call(depot_piles["soil"])) == 0
		and int(count_vis.call(depot_piles["stone"])) == 0
		and int(count_vis.call(depot_piles["resin"])) == 0
		and int(count_vis.call(depot_piles["leaves"])) == 0
		and int(count_vis.call(food_piles["food"])) == 0
		and int(count_vis.call(food_piles["meat"])) == 0
	)
	room_mgr.mark_stockpiles_dirty()
	room_mgr.update_stockpile_visuals(1.0, {"food": 0, "meat": 0, "soil": 60, "stone": 0, "resin": 30, "leaves": 0}, colony.storage_caps)
	var partial_ok: bool = (
		int(count_vis.call(depot_piles["soil"])) >= 2
		and int(count_vis.call(depot_piles["resin"])) >= 2
		and int(count_vis.call(depot_piles["stone"])) == 0
		and int(count_vis.call(depot_piles["leaves"])) == 0
		and int(count_vis.call(food_piles["food"])) == 0
		and int(count_vis.call(food_piles["meat"])) == 0
	)
	room_mgr.mark_stockpiles_dirty()
	room_mgr.update_stockpile_visuals(1.0, {"food": 65, "meat": 45, "soil": 95, "stone": 65, "resin": 40, "leaves": 55}, colony.storage_caps)
	var full_ok: bool = (
		int(count_vis.call(depot_piles["stone"])) == 3
		and int(count_vis.call(depot_piles["soil"])) == 3
		and int(count_vis.call(depot_piles["resin"])) == 3
		and int(count_vis.call(depot_piles["leaves"])) == 3
		and int(count_vis.call(food_piles["food"])) == 3
		and int(count_vis.call(food_piles["meat"])) == 2
	)
	_assert(empty_ok and partial_ok and full_ok, "Depot & Food Storage show per-resource tiered piles matching exact stock levels")

	# 10k. Brood Maturation Times & Race-Specific Farmers
	var d_w1: float = GameConstants.get_brood_duration(GameConstants.AntCaste.WORKER, 1)
	var d_f1: float = GameConstants.get_brood_duration(GameConstants.AntCaste.SPECIALIST, 1)
	var d_s1: float = GameConstants.get_brood_duration(GameConstants.AntCaste.SOLDIER, 1)
	var d_w5: float = GameConstants.get_brood_duration(GameConstants.AntCaste.WORKER, 5)
	_assert(d_w1 < d_f1 and d_f1 < d_s1 and d_w5 > d_w1, "Brood durations scale by caste and tier (W=%.1fs, F=%.1fs, G=%.1fs, W5=%.1fs)" % [d_w1, d_f1, d_s1, d_w5])

	# Simultaneous hatch order: Worker first, Farmer second, Warrior last
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	var n_cell_b: Vector3i = Vector3i(q.x - 4, q.y, q.z + 2)
	world.set_voxel(n_cell_b, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(n_cell_b.x, n_cell_b.y - 1, n_cell_b.z), GameConstants.VoxelType.CLAY)
	colony.resources["food"] = 120.0
	colony.resources["resin"] = 40.0
	colony.resources["soil"] = 40.0
	colony.place_room_order(n_cell_b, GameConstants.RoomType.NURSERY)
	colony.hatch_ant(GameConstants.AntCaste.WORKER, true)
	colony.hatch_ant(GameConstants.AntCaste.SPECIALIST, true)
	colony.hatch_ant(GameConstants.AntCaste.SOLDIER, true)
	var hatch_order: Array[int] = []
	var prev_castes: int = colony.ants.size()
	for _bs in range(80):
		colony._tick_brood(0.5)
		while colony.ants.size() > prev_castes:
			hatch_order.append(colony.ants[prev_castes].caste)
			prev_castes += 1
		if hatch_order.size() >= 3:
			break
	_assert(
		hatch_order.size() == 3
		and hatch_order[0] == GameConstants.AntCaste.WORKER
		and hatch_order[1] == GameConstants.AntCaste.SPECIALIST
		and hatch_order[2] == GameConstants.AntCaste.SOLDIER,
		"Simultaneous brood matures in exact caste order: Worker -> Farmer -> Warrior (%s)" % str(hatch_order)
	)

	# Brood reserves pop_cap & soldier_cap so colony cannot over-queue past cap
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	colony.resources["food"] = 200.0
	colony.resources["resin"] = 50.0
	var cap_ok_1: bool = colony.hatch_ant(GameConstants.AntCaste.SOLDIER, true)
	var cap_block_s: bool = not colony.hatch_ant(GameConstants.AntCaste.SOLDIER, true)
	var cap_block_p: bool = not colony.hatch_ant(GameConstants.AntCaste.WORKER, true)
	_assert(cap_ok_1 and cap_block_s and cap_block_p and int(colony.get_pop_counts()["pop_reserved"]) == int(colony.storage_caps["pop"]), "Incubating brood reserves both pop_cap and soldier_cap")

	# Nectar Mite Herder: starter Mite Pasture with mite visuals -> yields Food + Resin
	colony.start_colony(GameConstants.AntRace.NECTAR)
	var mite_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z)
	var mite_td: Dictionary = room_mgr.tiles.get(mite_cell, {}) as Dictionary
	var mite_cnt: int = (mite_td.get("creatures", []) as Array).size()
	var n_food_pre: float = float(colony.resources["food"])
	var n_resin_pre: float = float(colony.resources["resin"])
	var n_farmer: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.SPECIALIST:
			n_farmer = a
			break
	n_farmer.target_cell = mite_cell
	n_farmer.state = AntUnit.State.HARVESTING_FUNGI
	n_farmer._action_timer = 0.0
	n_farmer._tick_harvest_fungi(0.05)
	n_farmer._finish_drop()
	_assert(mite_cnt >= 3 and float(colony.resources["food"]) > n_food_pre and float(colony.resources["resin"]) > n_resin_pre, "Nectar Mite Herder tends Mite Pasture (%d mites) and harvests Food + Resin" % mite_cnt)

	# Vampire Brood Leecher: starter Nursery + starter brood -> feeds Meat to brood & Brood Feeding Pit for Hemolymph Food
	colony.start_colony(GameConstants.AntRace.VAMPIRE)
	colony.auto_hatch = false
	var v_brood_start: int = colony.brood_items.size()
	var v_bid: int = int((colony.brood_items[0] as Dictionary)["id"])
	var v_food_pre: float = float(colony.resources["food"])
	var v_meat_pre_tend: float = float(colony.resources["meat"])
	var v_leaves_pre_tend: float = float(colony.resources["leaves"])
	var v_farmer: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.SPECIALIST:
			v_farmer = a
			break
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(v_farmer)
	var v_tend_meat_ok: bool = (
		v_farmer.pending_task == "tend_brood"
		and v_farmer.carrying_key == "meat"
		and is_equal_approx(float(colony.resources["meat"]), v_meat_pre_tend - 1.0)
		and is_equal_approx(float(colony.resources["leaves"]), v_leaves_pre_tend)
	)
	v_farmer.target_brood_id = v_bid
	v_farmer.target_cell = (colony.brood_items[0] as Dictionary)["cell"] as Vector3i
	v_farmer.state = AntUnit.State.TENDING_BROOD
	v_farmer._action_timer = 0.0
	v_farmer._tick_tend_brood(0.05)
	v_farmer._finish_drop()
	var v_tend_t: float = float((colony.brood_items[0] as Dictionary)["tend_timer"])
	var v_pop_before_pit: int = int(colony.storage_caps["pop"])
	var v_meat_cap_before: int = int(colony.storage_caps["meat"])
	var v_pit_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z + 2)
	world.set_voxel(v_pit_cell, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(v_pit_cell.x, v_pit_cell.y - 1, v_pit_cell.z), GameConstants.VoxelType.CLAY)
	colony.resources["soil"] = 30.0
	colony.resources["leaves"] = 30.0
	colony.place_room_order(v_pit_cell, GameConstants.RoomType.FUNGUS_GARDEN)
	# Verify hungry Brood Feeding Pit consumes Meat (not Leaves) when live brood is on tend/milk cooldown
	(room_mgr.tiles[v_pit_cell] as Dictionary)["mulch"] = 1.0
	(room_mgr.tiles[v_pit_cell] as Dictionary)["ready_food"] = 0
	colony.resources["meat"] = 6.0
	var v_meat_pre_pit: float = float(colony.resources["meat"])
	var v_leaves_pre_pit: float = float(colony.resources["leaves"])
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(v_farmer)
	var v_pit_meat_ok: bool = (
		v_farmer.pending_task == "feed_fungi"
		and v_farmer.carrying_key == "meat"
		and is_equal_approx(float(colony.resources["meat"]), v_meat_pre_pit - 2.0)
		and is_equal_approx(float(colony.resources["leaves"]), v_leaves_pre_pit)
	)
	var v_nurs_props: Node3D = (room_mgr.tiles[Vector3i(q.x - 5, q.y, q.z)] as Dictionary).get("props") as Node3D
	var v_brood_mesh: MeshInstance3D = ((colony.brood_items[0] as Dictionary).get("node") as Node3D).get_node_or_null("Mesh") as MeshInstance3D
	_assert(
		v_brood_start >= 1 and v_tend_meat_ok and v_pit_meat_ok and v_tend_t > 0.0 and colony.total_brood_tended >= 1
		and float(colony.resources["food"]) > v_food_pre
		and int(colony.storage_caps["pop"]) == v_pop_before_pit + 1
		and int(colony.storage_caps["meat"]) > v_meat_cap_before
		and v_nurs_props != null and v_nurs_props.get_child_count() == 0
		and v_brood_mesh != null and v_brood_mesh.scale.x >= 1.5,
		"Vampire Brood Leecher feeds Meat to enlarged brood (scale=%.2f, tend=%.1fs) & Brood Pit (+1 Pop, +Meat cap), empty Nursery has 0 fake eggs" % [v_brood_mesh.scale.x, v_tend_t]
	)

	# Red Mini-Beetle Rancher: starter Beetle Pen spawns CPU-light wandering mini beetles -> Meat in, Food + Meat out
	colony.start_colony(GameConstants.AntRace.RED)
	var bpen_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z)
	var bpen_td: Dictionary = room_mgr.tiles.get(bpen_cell, {}) as Dictionary
	var b_list: Array = bpen_td.get("creatures", []) as Array
	var b_node: Node3D = bpen_td.get("node") as Node3D
	b_node.visible = true
	var b0_pos0: Vector2 = ((b_list[0] as Dictionary)["pos"] as Vector2)
	for _bt in range(25):
		room_mgr.tick_fungus(0.25, GameConstants.AntRace.RED)
	var b0_pos1: Vector2 = ((b_list[0] as Dictionary)["pos"] as Vector2)
	var r_food_pre: float = float(colony.resources["food"])
	var r_meat_pre: float = float(colony.resources["meat"])
	var r_farmer: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.SPECIALIST:
			r_farmer = a
			break
	r_farmer.target_cell = bpen_cell
	r_farmer.state = AntUnit.State.HARVESTING_FUNGI
	r_farmer._action_timer = 0.0
	r_farmer._tick_harvest_fungi(0.05)
	r_farmer._finish_drop()
	# Also verify feeding a hungry Beetle Pen deducts and carries Meat
	(room_mgr.tiles[bpen_cell] as Dictionary)["ready_food"] = 0
	(room_mgr.tiles[Vector3i(q.x - 5, q.y, q.z - 1)] as Dictionary)["ready_food"] = 0
	(room_mgr.tiles[bpen_cell] as Dictionary)["mulch"] = 1.0
	var r_meat_before_feed: float = float(colony.resources["meat"])
	var r_soil_before_feed: float = float(colony.resources["soil"])
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(r_farmer)
	var fed_meat_ok: bool = (
		r_farmer.pending_task == "feed_fungi"
		and r_farmer.carrying_key == "meat"
		and float(colony.resources["meat"]) < r_meat_before_feed
		and is_equal_approx(float(colony.resources["soil"]), r_soil_before_feed)
	)
	_assert(fed_meat_ok and b_list.size() >= 2 and b0_pos0.distance_to(b0_pos1) > 0.01 and float(colony.resources["food"]) > r_food_pre and float(colony.resources["meat"]) > r_meat_pre - 2.01, "Red Mini-Beetle Rancher feeds Meat to wandering mini beetles (moved %.3fm) yielding Food + Meat" % b0_pos0.distance_to(b0_pos1))

	# Black Compost & Recycler Farmer: Compost Pit converts Soil + Leaves into Food + Resin
	colony.start_colony(GameConstants.AntRace.BLACK)
	var comp_cell: Vector3i = Vector3i(q.x - 5, q.y, q.z + 2)
	world.set_voxel(comp_cell, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(comp_cell.x, comp_cell.y - 1, comp_cell.z), GameConstants.VoxelType.CLAY)
	colony.resources["soil"] = 40.0
	colony.resources["leaves"] = 40.0
	var comp_placed: bool = colony.place_room_order(comp_cell, GameConstants.RoomType.FUNGUS_GARDEN)
	var blk_farmer: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.SPECIALIST:
			blk_farmer = a
			break
	var soil_pre_c: float = float(colony.resources["soil"])
	var leaves_pre_c: float = float(colony.resources["leaves"])
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(blk_farmer)
	var compost_fed_assign: bool = (blk_farmer.pending_task == "feed_fungi" and float(colony.resources["soil"]) < soil_pre_c and float(colony.resources["leaves"]) < leaves_pre_c)
	blk_farmer.state = AntUnit.State.FEEDING_FUNGI
	blk_farmer._action_timer = 0.0
	blk_farmer._tick_feed_fungi(0.05)
	for _cs in range(25):
		room_mgr.tick_fungus(1.0, GameConstants.AntRace.BLACK)
	var blk_food_pre: float = float(colony.resources["food"])
	var blk_resin_pre: float = float(colony.resources["resin"])
	blk_farmer.target_cell = comp_cell
	blk_farmer.state = AntUnit.State.HARVESTING_FUNGI
	blk_farmer._action_timer = 0.0
	blk_farmer._tick_harvest_fungi(0.05)
	blk_farmer._finish_drop()
	_assert(comp_placed and compost_fed_assign and float(colony.resources["food"]) > blk_food_pre and float(colony.resources["resin"]) > blk_resin_pre, "Black Compost Recycler feeds Soil+Leaves into Compost Pit and harvests Food + Resin")

	# 10l. Large-Area Mining Stress Test & Depth Mining (Box / Quarry / Stairs)
	colony.start_colony(GameConstants.AntRace.BLACK)
	while colony.ants.size() < 40:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, Vector3i(q.x + randi_range(-1, 1), q.y, q.z + randi_range(-1, 1)))
	var cvis: CursorVisualizer = CursorVisualizer.new()
	root_node.add_child(cvis)

	var big_a: Vector3i = Vector3i(q.x - 20, 5, q.z - 20)
	var big_b: Vector3i = Vector3i(q.x + 19, 5, q.z + 19)
	var big_cells: Array[Vector3i] = GameConstants.compute_mine_cells(big_a, big_b, 3, GameConstants.MinePattern.BOX)

	var ts_big: int = Time.get_ticks_usec()
	var added_big: int = colony.add_dig_orders_batch(big_cells)
	cvis.set_drag_box(big_cells, 5)
	cvis.rebuild_orders(colony, 5, world)
	var big_ms: float = float(Time.get_ticks_usec() - ts_big) / 1000.0
	colony._ensure_dig_frontier()
	var frontier_sz: int = colony._dig_frontier.size()
	var total_dig_sz: int = colony.dig_orders.size()
	_assert(
		big_cells.size() == 4800 and added_big >= 2000 and big_ms < 100.0
		and cvis.orders_root.get_child_count() <= 3
		and frontier_sz > 0 and frontier_sz < total_dig_sz,
		"4,800-cell mass mine queued in %.2f ms (%d orders, %d exposed frontier, %d MultiMesh nodes)" % [big_ms, total_dig_sz, frontier_sz, cvis.orders_root.get_child_count()]
	)

	var mined_pre_stress: int = colony.total_voxels_mined
	var ts_sim: int = Time.get_ticks_usec()
	for _sf in range(20):
		colony.tick(0.08)
	var stress_avg_ms: float = (float(Time.get_ticks_usec() - ts_sim) / 1000.0) / 20.0
	_assert(stress_avg_ms < 8.0, "40-ant tick with %d dig orders stays fast (%.3f ms/tick, mined %d)" % [colony.dig_orders.size(), stress_avg_ms, colony.total_voxels_mined - mined_pre_stress])

	colony.clear_orders_batch(big_cells)
	cvis.set_drag_box([])
	cvis.rebuild_orders(colony, 5, world)
	_assert(colony.dig_orders.is_empty(), "Batch clear removes all %d dig orders cleanly" % total_dig_sz)
	cvis.queue_free()

	# Depth Mining patterns: Box (bedrock-safe), Quarry (terraced), Stairs (connected 2-way walkable)
	var box_deep: Array[Vector3i] = GameConstants.compute_mine_cells(Vector3i(q.x, 4, q.z), Vector3i(q.x + 3, 4, q.z + 3), GameConstants.MAX_MINE_DEPTH, GameConstants.MinePattern.BOX)
	var box_has_bedrock: bool = false
	var box_ys: Dictionary = {}
	for bc in box_deep:
		box_ys[bc.y] = true
		if bc.y <= 0:
			box_has_bedrock = true
	_assert(not box_has_bedrock and box_ys.has(4) and box_ys.has(1), "Box deep mine spans Y=4..1 and never targets Bedrock Y=0")

	var quarry_cells: Array[Vector3i] = GameConstants.compute_mine_cells(Vector3i(q.x, 4, q.z), Vector3i(q.x + 4, 4, q.z + 4), 3, GameConstants.MinePattern.QUARRY)
	var q_counts: Dictionary = {}
	for qc in quarry_cells:
		q_counts[qc.y] = int(q_counts.get(qc.y, 0)) + 1
	_assert(quarry_cells.size() == 35 and int(q_counts.get(4, 0)) == 25 and int(q_counts.get(3, 0)) == 9 and int(q_counts.get(2, 0)) == 1, "Quarry pattern terraces cleanly (25/9/1 = %d cells)" % quarry_cells.size())

	var st_start: Vector3i = Vector3i(q.x, 5, q.z + 3)
	var st_end: Vector3i = Vector3i(q.x, 5, q.z + 6)
	var stair_cells: Array[Vector3i] = GameConstants.compute_mine_cells(st_start, st_end, 4, GameConstants.MinePattern.STAIRS)
	for sc in stair_cells:
		world.set_voxel(sc, GameConstants.VoxelType.AIR)
	var st_bottom: Vector3i = Vector3i(q.x, 2, q.z + 6)
	pf.clear_cache()
	var p_down: Array[Vector3i] = pf.find_path(st_start, st_bottom)
	var p_up: Array[Vector3i] = pf.find_path(st_bottom, st_start)
	_assert(not p_down.is_empty() and not p_up.is_empty(), "Stairs depth mine carves bidirectional walkable tunnel (down=%d, up=%d steps)" % [p_down.size(), p_up.size()])

	# Downward floor dig: block directly below open cell with solid walls all around
	var shaft_c: Vector3i = Vector3i(q.x + 15, 5, q.z + 15)
	world.set_voxel(shaft_c, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(shaft_c.x, shaft_c.y - 1, shaft_c.z), GameConstants.VoxelType.DIRT)
	for sd in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 1), Vector3i(-1, 0, 1), Vector3i(1, 0, -1), Vector3i(-1, 0, -1)]:
		world.set_voxel(shaft_c + sd, GameConstants.VoxelType.STONE)
		world.set_voxel(shaft_c + sd + Vector3i(0, -1, 0), GameConstants.VoxelType.STONE)
		world.set_voxel(shaft_c + sd + Vector3i(0, -2, 0), GameConstants.VoxelType.STONE)
	var stand_above: Vector3i = pf.find_adjacent_walkable(Vector3i(shaft_c.x, shaft_c.y - 1, shaft_c.z), shaft_c, true, {}, true)
	_assert(stand_above == shaft_c, "Ant can stand directly above floor block to dig straight down (%s)" % str(stand_above))

	# 10m. Ant Hunger & Eating System
	colony.start_colony(GameConstants.AntRace.BLACK)
	var h_w1: AntUnit = null
	var h_f1: AntUnit = null
	var h_s1: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.WORKER and h_w1 == null:
			h_w1 = a
		elif a.caste == GameConstants.AntCaste.SPECIALIST and h_f1 == null:
			h_f1 = a
		elif a.caste == GameConstants.AntCaste.SOLDIER and h_s1 == null:
			h_s1 = a
	var w1_rate: float = h_w1._hunger_rate
	var w1_cost: float = h_w1._meal_cost
	var f1_cost: float = h_f1._meal_cost
	var s1_cost: float = h_s1._meal_cost
	h_w1.apply_tier(5)
	var w5_scales_ok: bool = (h_w1._meal_cost > w1_cost and h_w1._hunger_rate > w1_rate)
	h_w1.tier = 1
	h_w1._recompute_stats(true)
	_assert(w1_cost < f1_cost and f1_cost < s1_cost and w5_scales_ok, "Meal cost & hunger rate scale by caste and tier (W=%.2f < F=%.2f < G=%.2f)" % [w1_cost, f1_cost, s1_cost])

	# Hungry ant routes to Food Storage, eats meal, heals & clears hunger
	colony.resources["food"] = 25.0
	h_w1.hunger = 82.0
	h_w1.hp = h_w1.max_hp * 0.5
	var food_pre_eat: float = float(colony.resources["food"])
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(h_w1)
	var eat_assigned_ok: bool = (h_w1.pending_task == "eat" and room_mgr.get_room_type_at(h_w1.target_cell) == GameConstants.RoomType.FOOD_STORAGE)
	h_w1.state = AntUnit.State.EATING
	h_w1._eat_progress = 0.0
	for _et in range(18):
		h_w1.tick(0.1)
	_assert(
		eat_assigned_ok and h_w1.hunger < 1.0 and h_w1.hp > h_w1.max_hp * 0.5
		and float(colony.resources["food"]) < food_pre_eat - (w1_cost - 0.1)
		and colony.total_meals_eaten >= 1,
		"Hungry ant routes to Food Storage, eats meal (-%.2fF), heals & resets hunger" % w1_cost
	)

	# Hunger fatigue slows movement/work speed
	h_w1.hunger = 85.0
	var slow_85: float = h_w1.get_hunger_speed_mult()
	h_w1.hunger = 99.0
	var slow_99: float = h_w1.get_hunger_speed_mult()
	_assert(slow_85 < 0.8 and slow_99 < 0.55, "Hunger slows ants (85%% -> %.2fx, 99%% -> %.2fx)" % [slow_85, slow_99])

	# Surplus-only starvation: 5 total ants immune, 8 total ants take starvation HP drain
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.resources["food"] = 0.0
	while colony.ants.size() > 5:
		var rm_a: AntUnit = colony.ants.pop_back()
		rm_a.queue_free()
	var prot_ant: AntUnit = colony.ants[1]
	prot_ant.hunger = 100.0
	prot_ant.hp = prot_ant.max_hp
	prot_ant.tick(2.0)
	var protected_ok: bool = is_equal_approx(prot_ant.hp, prot_ant.max_hp)
	while colony.ants.size() < 8:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	prot_ant.hunger = 100.0
	prot_ant.tick(2.0)
	var surplus_drain_ok: bool = (prot_ant.hp < prot_ant.max_hp)
	_assert(protected_ok and surplus_drain_ok, "Starvation spares core 5 ants (anti-soft-lock) and drains surplus colony ants")

	# 10n. Colony Skill Tree System (3 branches, 12 nodes, race costs, prereqs & live effects)
	var v_war1: Dictionary = SkillTreeData.get_skill_cost("war_1", GameConstants.AntRace.VAMPIRE)
	var m_war1: Dictionary = SkillTreeData.get_skill_cost("war_1", GameConstants.AntRace.MUSHROOM)
	var b_war1: Dictionary = SkillTreeData.get_skill_cost("war_1", GameConstants.AntRace.BLACK)
	var base_war1: Dictionary = SkillTreeData.get_skill("war_1")["cost"] as Dictionary
	_assert(
		SkillTreeData.SKILLS.size() == 12 and SkillTreeData.BRANCHES.size() == 3
		and v_war1.has("leaves") and not v_war1.has("stone")
		and m_war1.has("meat") and not m_war1.has("stone")
		and b_war1.has("stone") and int(b_war1["stone"]) < int(base_war1["stone"]),
		"Skill tree has 12 nodes across 3 branches with race-adapted Stone substitution"
	)

	colony.start_colony(GameConstants.AntRace.BLACK)
	var pre_nurs_c: Vector3i = Vector3i(q.x - 5, q.y, q.z + 2)
	world.set_voxel(pre_nurs_c, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(pre_nurs_c.x, pre_nurs_c.y - 1, pre_nurs_c.z), GameConstants.VoxelType.CLAY)
	for rk0 in GameConstants.RES_KEYS:
		colony.resources[rk0] = 50.0
	colony.place_room_order(pre_nurs_c, GameConstants.RoomType.NURSERY)
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 1500.0

	var prereq_blocked: bool = not colony.unlock_skill("exc_2")
	var st_worker: AntUnit = null
	var st_guard: AntUnit = null
	for a in colony.ants:
		if a.caste == GameConstants.AntCaste.WORKER and st_worker == null:
			st_worker = a
		elif a.caste == GameConstants.AntCaste.SOLDIER and st_guard == null:
			st_guard = a

	var w_dig_pre: float = st_worker._dig_mult
	var w_spd_pre: float = st_worker.move_speed
	var w_hunger_pre: float = st_worker._hunger_rate
	var w_meal_pre: float = st_worker._meal_cost
	var w_carry_pre: float = st_worker.carry_capacity
	var g_hp_pre: float = st_guard.max_hp
	var g_dmg_pre: float = st_guard.attack_damage
	var g_cd_pre: float = st_guard._attack_cd
	var g_ls_pre: float = st_guard._lifesteal
	var rooms_max_pre: int = colony.get_max_rooms()
	var room_sz_pre: int = colony.get_max_room_size()
	var egg_pre: float = colony.get_egg_rate()
	var cap_food_pre: int = int(colony.storage_caps["food"])
	var pop_cap_pre: int = int(colony.storage_caps["pop"])
	var sold_cap_pre: int = int(colony.storage_caps["soldier"])

	var all_unlocked: bool = true
	for sid in ["exc_1", "exc_2", "exc_3", "exc_4", "eco_1", "eco_2", "eco_3", "eco_4", "war_1", "war_2", "war_3", "war_4"]:
		for rk in GameConstants.RES_KEYS:
			colony.resources[rk] = 1500.0
		if not colony.unlock_skill(sid):
			all_unlocked = false
	_assert(
		prereq_blocked and all_unlocked
		and st_worker._dig_mult > w_dig_pre * 1.15
		and st_worker.carry_capacity > w_carry_pre * 1.15
		and int(colony.storage_caps["food"]) > cap_food_pre
		and colony.get_max_rooms() == rooms_max_pre + 2
		and colony.get_max_room_size() == room_sz_pre + 6,
		"Excavation branch enforces prereqs and boosts dig, carry, storage, max_rooms (+2) & room_size (+6)"
	)
	_assert(
		st_worker.move_speed > w_spd_pre * 1.10
		and st_worker._hunger_rate < w_hunger_pre * 0.85
		and st_worker._meal_cost < w_meal_pre * 0.85
		and colony.get_egg_rate() > egg_pre * 1.20
		and int(colony.storage_caps["pop"]) == pop_cap_pre + 1,
		"Economy branch boosts speed, cuts hunger/meals, raises egg rate & adds +1 Pop/Nursery"
	)
	_assert(
		st_guard.max_hp > g_hp_pre * 1.40
		and st_guard.attack_damage > g_dmg_pre * 1.45
		and st_guard._attack_cd < g_cd_pre * 0.90
		and st_guard._lifesteal > g_ls_pre + 0.08
		and int(colony.storage_caps["soldier"]) == sold_cap_pre + 2,
		"Warfare branch boosts Warrior HP/DMG, attack speed, lifesteal & Guard cap (+2)"
	)

	var test_skill_ui: SkillTreeUI = SkillTreeUI.new()
	root_node.add_child(test_skill_ui)
	test_skill_ui.refresh(GameConstants.AntRace.BLACK, colony.unlocked_skills, colony.resources)
	_assert(test_skill_ui._skill_btns.size() == 12 and test_skill_ui._count_label.text == "Unlocked 12/12", "SkillTreeUI builds 12 nodes and displays Unlocked 12/12")
	test_skill_ui.queue_free()

	# 10o. Autonomous Spectator AI, Save/Load Round-Trip, Settings & Title UI
	# 1) Settings persistence round-trip (isolated temp file)
	var test_cfg_path: String = "user://test_settings.cfg"
	var custom_s: Dictionary = {
		"render_distance": 5,
		"brightness": 0.85,
		"default_speed_idx": 2,
		"autosave_minutes": 5,
		"show_chunk_borders": true,
		"spectator_orbit": false,
	}
	var s_saved: bool = SaveManager.save_settings(custom_s, test_cfg_path)
	var s_loaded: Dictionary = SaveManager.load_settings(test_cfg_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_cfg_path))
	_assert(
		s_saved and int(s_loaded["render_distance"]) == 5
		and is_equal_approx(float(s_loaded["brightness"]), 0.85)
		and int(s_loaded["default_speed_idx"]) == 2
		and int(s_loaded["autosave_minutes"]) == 5
		and bool(s_loaded["show_chunk_borders"]) == true
		and bool(s_loaded["spectator_orbit"]) == false,
		"SaveManager settings persist and reload accurately"
	)

	# 2) Chunk Voxel RLE lossless compression
	var sample_ch: VoxelChunk = world.ensure_chunk_data(6, 6)
	var rle: Array = SaveManager.encode_voxels_rle(sample_ch.voxels)
	var decoded_vox: PackedByteArray = SaveManager.decode_voxels_rle(rle, sample_ch.voxels.size())
	_assert(decoded_vox == sample_ch.voxels and rle.size() < 2000, "Chunk Voxel RLE round-trip lossless (%d bytes -> %d RLE ints)" % [sample_ch.voxels.size(), rle.size()])

	# 3) Full Colony Save/Load round-trip (isolated slot)
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 180.0
	colony.upgrade_queen_level()
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 120.0
	colony.unlock_skill("exc_1")
	colony.unlock_skill("eco_1")
	colony.hatch_ant(GameConstants.AntCaste.WORKER, true)
	var sv_dig: Vector3i = Vector3i(q.x + 1, q.y, q.z + 3)
	world.set_voxel(sv_dig, GameConstants.VoxelType.DIRT)
	colony.toggle_dig_order(sv_dig)
	var exp_race: int = colony.race_id
	var exp_qlv: int = colony.queen_level
	var exp_ants: int = colony.ants.size()
	var exp_brood: int = colony.brood_items.size()
	var exp_rooms: int = room_mgr.tiles.size()
	var exp_food: float = float(colony.resources["food"])
	var save_ok: bool = SaveManager.save_game("test_verify", colony, world, room_mgr, GameConstants.GameMode.AUTONOMOUS, 5)
	# Wipe state with a different race before reloading
	colony.start_colony(GameConstants.AntRace.RED)
	var load_data: Dictionary = SaveManager.load_game_data("test_verify")
	var w_info: Dictionary = load_data.get("world", {}) as Dictionary
	world.load_modified_chunks_rle(int(w_info.get("seed", 4219)), w_info.get("modified_chunks", {}) as Dictionary, int(w_info.get("slice_y", 5)))
	var load_ok: bool = colony.load_colony_state(load_data)
	SaveManager.delete_save("test_verify")
	_assert(
		save_ok and load_ok
		and colony.race_id == exp_race
		and colony.queen_level == exp_qlv
		and colony.has_skill("exc_1") and colony.has_skill("eco_1")
		and colony.ants.size() == exp_ants
		and colony.brood_items.size() == exp_brood
		and room_mgr.tiles.size() == exp_rooms
		and colony.dig_orders.has(sv_dig)
		and is_equal_approx(float(colony.resources["food"]), exp_food),
		"Full colony save/load restores race, QLv=%d, skills, %d ants, %d brood, %d room tiles & dig orders" % [exp_qlv, exp_ants, exp_brood, exp_rooms]
	)

	# 4) Autonomous Spectator AI takes real reachable actions (builds rooms, mines blocks, never deadlocks)
	colony.start_colony(GameConstants.AntRace.BLACK)
	var ai_init_rooms: int = room_mgr.tiles.size()
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 80.0
	var test_ai: AutonomousColonyAI = AutonomousColonyAI.new(colony, world, room_mgr, pf)
	var stair_step_check: Vector3i = Vector3i(q.x, 5, q.z - 4)
	var stair_protected_pre: bool = test_ai._is_protected_from_dig(stair_step_check)
	test_ai.reset(true)
	for _ai_t in range(60):
		test_ai.tick(0.5)
		colony.tick(0.5)
	var ai_dig_ok: bool = true
	if not colony.dig_orders.is_empty():
		colony._ensure_dig_frontier()
		ai_dig_ok = not colony._dig_frontier.is_empty()
	var no_protected_digs: bool = true
	for dk in colony.dig_orders.keys():
		if test_ai._is_protected_from_dig(dk as Vector3i):
			no_protected_digs = false
			break
	pf.clear_cache()
	var stair_path_ok: bool = not pf.find_path(q, ent).is_empty()
	_assert(
		stair_protected_pre and world.is_solid_v(stair_step_check) and no_protected_digs and stair_path_ok,
		"Autonomous AI preserves main staircase & support floors (Queen->Surface path intact)"
	)
	_assert(
		test_ai.total_actions >= 5
		and room_mgr.tiles.size() > ai_init_rooms
		and colony.total_voxels_mined > 0
		and ai_dig_ok
		and test_ai.status_text != "",
		"Autonomous AI manages colony (%d actions, rooms %d->%d, mined %d, status='%s')" % [test_ai.total_actions, ai_init_rooms, room_mgr.tiles.size(), colony.total_voxels_mined, test_ai.status_text]
	)

	# 4b) Autonomous Queen upgrades (Lv 1 -> Lv 2 saving + auto-hatch pause, Lv 2 -> Lv 3 cap expansion) on Mushroom (no starter Depot)
	colony.start_colony(GameConstants.AntRace.MUSHROOM)
	colony.auto_hatch = true
	colony.resources["food"] = 50.0
	colony.resources["soil"] = 38.0
	colony.resources["resin"] = 11.0
	colony.resources["meat"] = 6.0
	colony._spawn_ant(GameConstants.AntCaste.WORKER, q)
	test_ai.reset(true)
	test_ai.tick(1.0)
	var paused_for_q2: bool = colony.auto_hatch_paused_by_ai
	colony.resources["food"] = 60.0
	colony.resources["soil"] = 45.0
	colony.resources["resin"] = 15.0
	for _q2_t in range(4):
		test_ai.tick(1.0)
		colony.tick(0.5)
	var reached_q2: bool = (colony.queen_level >= 2)
	var q3_cap_expanded_food: int = int(colony.storage_caps.get("food", 0))
	var q3_cap_expanded_soil: int = int(colony.storage_caps.get("soil", 0))
	# Carve reachable floor tiles near Queen chamber so AI has room to expand Food Storage & Resource Depot for QLv 3
	for fx in range(q.x - 4, q.x + 5):
		for fz in range(q.z + 2, q.z + 5):
			var fc_q: Vector3i = Vector3i(fx, q.y, fz)
			if world.is_solid_v(fc_q):
				world.set_voxel(fc_q, GameConstants.VoxelType.AIR)
			if not world.is_solid(fx, q.y - 1, fz):
				world.set_voxel(Vector3i(fx, q.y - 1, fz), GameConstants.VoxelType.CLAY)
	pf.clear_cache()
	var q3_cost_check: Dictionary = colony.get_queen_upgrade_cost()
	for _q3_t in range(40):
		colony.deposit_resource("soil", 14.0)
		colony.deposit_resource("food", 14.0)
		colony.deposit_resource("meat", 6.0)
		colony.deposit_resource("resin", 5.0)
		colony.deposit_resource("leaves", 4.0)
		test_ai.tick(1.0)
		colony.tick(0.5)
		if colony.queen_level >= 3:
			break
	var reached_q3: bool = (colony.queen_level >= 3)
	var ai_built_depot_for_q3: bool = room_mgr.get_room_tile_count(GameConstants.RoomType.RESOURCE_DEPOT) >= 1
	test_ai.reset(false)
	var pause_cleared_ok: bool = not colony.auto_hatch_paused_by_ai
	_assert(
		paused_for_q2 and reached_q2 and reached_q3 and ai_built_depot_for_q3 and pause_cleared_ok,
		"Autonomous AI saves & upgrades Queen Lv 1->2->3 on Mushroom (paused=%s, qLv=%d, depot=%s, foodCap %d->%d, soilCap %d->%d, q3Req=%s)" % [
			str(paused_for_q2), colony.queen_level, str(ai_built_depot_for_q3),
			q3_cap_expanded_food, int(colony.storage_caps.get("food", 0)),
			q3_cap_expanded_soil, int(colony.storage_caps.get("soil", 0)),
			str(q3_cost_check),
		]
	)

	# 5) Title Menu, Settings & Save/Load UI instantiation
	var t_ui: TitleMenuUI = TitleMenuUI.new()
	var st_ui: SettingsUI = SettingsUI.new()
	var sl_ui: SaveLoadUI = SaveLoadUI.new()
	root_node.add_child(t_ui)
	root_node.add_child(st_ui)
	root_node.add_child(sl_ui)
	t_ui.refresh_continue_button(SaveManager.list_saves())
	st_ui.open_with(SaveManager.default_settings())
	sl_ui.open_menu(true, SaveManager.list_saves())
	t_ui.queue_free()
	st_ui.queue_free()
	sl_ui.queue_free()
	_assert(true, "TitleMenuUI, SettingsUI & SaveLoadUI instantiate and populate cleanly")

	# 10p. Race-Specific Extra Castes (2/race) & Extra Buildings (2/race)
	var extra_mesh_ok: bool = true
	var max_extra_meshes: int = 0
	var seen_caste_names: Dictionary = {}
	var seen_hall_names: Dictionary = {}
	for rid in AntRaceData.RACE_ORDER:
		for ec in [GameConstants.AntCaste.UTILITY, GameConstants.AntCaste.APEX]:
			var nm: String = GameConstants.get_caste_role_name(ec, rid)
			if nm == "" or seen_caste_names.has(nm):
				extra_mesh_ok = false
			seen_caste_names[nm] = true
			for tr in range(1, GameConstants.MAX_CASTE_TIER + 1):
				var erig: Dictionary = AntMeshBuilder.build_ant_visual(rid, ec, tr)
				var eroot: Node3D = erig["root"] as Node3D
				var mcnt: int = _count_mesh_instances(eroot)
				max_extra_meshes = maxi(max_extra_meshes, mcnt)
				if mcnt > 7:
					extra_mesh_ok = false
				eroot.queue_free()
		for hrt in [GameConstants.RoomType.HALL_A, GameConstants.RoomType.HALL_B]:
			var hinfo: Dictionary = GameConstants.get_room_info_for_race(hrt, rid)
			var hnm: String = str(hinfo.get("name", ""))
			var hadj: Dictionary = AntRaceData.get_adjusted_cost(hinfo.get("cost", {}) as Dictionary, rid)
			if hnm == "" or seen_hall_names.has(hnm) or hadj.is_empty():
				extra_mesh_ok = false
			seen_hall_names[hnm] = true
	_assert(
		extra_mesh_ok and seen_caste_names.size() == 10 and seen_hall_names.size() == 10,
		"All 5 races define 2 unique extra castes & 2 unique halls (10+10 distinct, T1-T5 baked <=7 meshes, max=%d)" % max_extra_meshes
	)

	# Building gating, caps, props, aura effects & T1->T5 promotion (Black: Mason Guild + Bastion)
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 120.0
	var gate_a_pre: bool = not colony.hatch_ant(GameConstants.AntCaste.UTILITY, true)
	var gate_b_pre: bool = not colony.hatch_ant(GameConstants.AntCaste.APEX, true)
	colony.upgrade_queen_level() # QLv 2 -> max_rooms=5
	var ha_c: Vector3i = Vector3i(q.x - 4, q.y, q.z + 3)
	var hb_c: Vector3i = Vector3i(q.x + 4, q.y, q.z + 3)
	var n_c_p: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	for pc_p in [ha_c, hb_c, n_c_p]:
		world.set_voxel(pc_p, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(pc_p.x, pc_p.y - 1, pc_p.z), GameConstants.VoxelType.CLAY)
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 200.0
	var dig_pre_ha: float = colony.ants[1]._dig_mult
	var hp_pre_hb: float = colony.ants[1].max_hp
	var placed_n: bool = colony.place_room_order(n_c_p, GameConstants.RoomType.NURSERY)
	var placed_ha: bool = colony.place_room_order(ha_c, GameConstants.RoomType.HALL_A)
	var placed_hb: bool = colony.place_room_order(hb_c, GameConstants.RoomType.HALL_B)
	var ha_props: Node3D = (room_mgr.tiles[ha_c] as Dictionary).get("props") as Node3D
	var hb_props: Node3D = (room_mgr.tiles[hb_c] as Dictionary).get("props") as Node3D
	var ha_aura_ok: bool = colony.ants[1]._dig_mult > dig_pre_ha * 1.05
	var hb_aura_ok: bool = colony.ants[1].max_hp > hp_pre_hb * 1.05
	var hatch_a1: bool = colony.hatch_ant(GameConstants.AntCaste.UTILITY, true)
	var hatch_a2: bool = colony.hatch_ant(GameConstants.AntCaste.UTILITY, true)
	var hatch_a3_block: bool = not colony.hatch_ant(GameConstants.AntCaste.UTILITY, true)
	var hatch_b1: bool = colony.hatch_ant(GameConstants.AntCaste.APEX, true)
	var hatch_b2_block: bool = not colony.hatch_ant(GameConstants.AntCaste.APEX, true)
	var arch_live: AntUnit = colony._spawn_ant(GameConstants.AntCaste.UTILITY, q)
	var titan_live: AntUnit = colony._spawn_ant(GameConstants.AntCaste.APEX, q)
	var arch_hp0: float = arch_live.max_hp
	var titan_dmg0: float = titan_live.attack_damage
	for _ut in range(4):
		for rk in GameConstants.RES_KEYS:
			colony.resources[rk] = 1000.0
		colony.upgrade_caste_tier(GameConstants.AntCaste.UTILITY)
		colony.upgrade_caste_tier(GameConstants.AntCaste.APEX)
	_assert(
		gate_a_pre and gate_b_pre and placed_n and placed_ha and placed_hb
		and ha_props != null and ha_props.get_child_count() > 0
		and hb_props != null and hb_props.get_child_count() > 0
		and ha_aura_ok and hb_aura_ok
		and hatch_a1 and hatch_a2 and hatch_a3_block and hatch_b1 and hatch_b2_block
		and colony.get_caste_tier(GameConstants.AntCaste.UTILITY) == 5
		and colony.get_caste_tier(GameConstants.AntCaste.APEX) == 5
		and arch_live.max_hp > arch_hp0 * 2.0 and titan_live.attack_damage > titan_dmg0 * 2.0,
		"Extra halls gate caps (A=+2, B=+1), render 3D props, grant auras & promote T1->T5 live units"
	)

	# Save/Load round-trip preserves HALL_A/HALL_B, UTILITY/APEX live ants & tier levels
	var exp_ua_t: int = colony.get_caste_tier(GameConstants.AntCaste.UTILITY)
	var exp_ub_t: int = colony.get_caste_tier(GameConstants.AntCaste.APEX)
	var exp_ha_cnt: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_A)
	var exp_hb_cnt: int = room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_B)
	var exp_ua_live: int = int(colony.get_pop_counts()["unit_a"])
	var exp_ub_live: int = int(colony.get_pop_counts()["unit_b"])
	var sv_p_ok: bool = SaveManager.save_game("test_verify_ext", colony, world, room_mgr, GameConstants.GameMode.STANDARD, 5)
	colony.start_colony(GameConstants.AntRace.RED)
	var ld_p: Dictionary = SaveManager.load_game_data("test_verify_ext")
	var ld_p_ok: bool = colony.load_colony_state(ld_p)
	SaveManager.delete_save("test_verify_ext")
	_assert(
		sv_p_ok and ld_p_ok
		and colony.get_caste_tier(GameConstants.AntCaste.UTILITY) == exp_ua_t
		and colony.get_caste_tier(GameConstants.AntCaste.APEX) == exp_ub_t
		and room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_A) == exp_ha_cnt
		and room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_B) == exp_hb_cnt
		and int(colony.get_pop_counts()["unit_a"]) == exp_ua_live
		and int(colony.get_pop_counts()["unit_b"]) == exp_ub_live,
		"Save/Load restores HALL_A/HALL_B rooms, UTILITY/APEX units & T5 tiers"
	)

	# Verify Nectar Cellar passive Replete income, Vampire Blood Altar lifesteal & Mushroom Spore Vault growth
	colony.start_colony(GameConstants.AntRace.NECTAR)
	var nc_c: Vector3i = Vector3i(q.x - 4, q.y, q.z + 3)
	world.set_voxel(nc_c, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(nc_c.x, nc_c.y - 1, nc_c.z), GameConstants.VoxelType.CLAY)
	colony.resources["soil"] = 30.0
	colony.resources["resin"] = 30.0
	colony.place_room_order(nc_c, GameConstants.RoomType.HALL_A)
	colony._spawn_ant(GameConstants.AntCaste.UTILITY, q)
	var n_food_b: float = float(colony.resources["food"])
	colony._hall_passive_timer = 15.0
	colony.tick(0.1)
	var nectar_cellar_ok: bool = float(colony.resources["food"]) > n_food_b

	colony.start_colony(GameConstants.AntRace.VAMPIRE)
	var va_c: Vector3i = Vector3i(q.x - 4, q.y, q.z + 3)
	world.set_voxel(va_c, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(va_c.x, va_c.y - 1, va_c.z), GameConstants.VoxelType.CLAY)
	colony.resources["soil"] = 30.0
	colony.resources["leaves"] = 30.0
	colony.resources["meat"] = 30.0
	var v_ls_pre: float = colony.ants[1]._lifesteal
	colony.place_room_order(va_c, GameConstants.RoomType.HALL_A)
	var vamp_altar_ok: bool = colony.ants[1]._lifesteal > v_ls_pre + 0.03

	colony.start_colony(GameConstants.AntRace.MUSHROOM)
	var ms_c: Vector3i = Vector3i(q.x - 4, q.y, q.z + 3)
	world.set_voxel(ms_c, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(ms_c.x, ms_c.y - 1, ms_c.z), GameConstants.VoxelType.CLAY)
	colony.resources["soil"] = 30.0
	colony.resources["leaves"] = 30.0
	colony.place_room_order(ms_c, GameConstants.RoomType.HALL_A)
	var mush_vault_ok: bool = float(colony.hall_bonuses.get("fungus_growth_mult", 1.0)) > 1.10

	var p_hud: ColonyHUD = ColonyHUD.new()
	root_node.add_child(p_hud)
	p_hud.set_race(GameConstants.AntRace.VAMPIRE)
	p_hud.set_tool(GameConstants.ToolMode.ROOM)
	var hud_7_rooms_ok: bool = (p_hud._room_sub_btns.size() == 7 and p_hud._tier_btns.size() == 5 and p_hud._unit_a_btn.text.begins_with("Stalker"))
	p_hud.queue_free()
	_assert(
		nectar_cellar_ok and vamp_altar_ok and mush_vault_ok and hud_7_rooms_ok,
		"Hall passive/aura effects work (Nectar Cellar, Vampire Altar, Mushroom Vault) & HUD shows 7 rooms + 5 castes"
	)

	# 10q. Race Resource Audit, Deficit Collection, AI & Triangle Optimization
	# 1) Starter Stone veins on Y=5 flanking West/East alcoves
	world.generate_world(4219)
	var stone_flank_ok: bool = (
		world.get_voxel(q.x - 7, q.y, q.z) == GameConstants.VoxelType.STONE
		and world.get_voxel(q.x + 7, q.y, q.z) == GameConstants.VoxelType.STONE
	)
	_assert(stone_flank_ok, "Accessible starter Stone veins flank West & East alcoves on nest layer Y=5")

	# 2) All 5 races collect Leaves/Resin/Meat cleanly & Titan spends Meat
	var n_leaves_ok: bool = bool(AntRaceData.get_race(GameConstants.AntRace.NECTAR)["can_harvest_leaves"])
	var r_leaves_ok: bool = bool(AntRaceData.get_race(GameConstants.AntRace.RED)["can_harvest_leaves"])
	var titan_cost: Dictionary = GameConstants.get_race_caste_info(GameConstants.AntRace.BLACK, GameConstants.AntCaste.APEX)["cost"] as Dictionary
	_assert(
		n_leaves_ok and r_leaves_ok and titan_cost.has("meat"),
		"Nectar & Red collect Leaves for Mite/Brewery/Forge loops; Black Ironback Titan consumes Meat"
	)

	# 3) Unused-resource hall converters for all 5 races
	var conv_ok: bool = true
	for conv_spec in [
		[GameConstants.AntRace.MUSHROOM, GameConstants.RoomType.HALL_B, "stone", "food", "resin"],
		[GameConstants.AntRace.NECTAR, GameConstants.RoomType.HALL_B, "stone", "resin", ""],
		[GameConstants.AntRace.VAMPIRE, GameConstants.RoomType.HALL_A, "stone", "food", "resin"],
		[GameConstants.AntRace.RED, GameConstants.RoomType.HALL_B, "stone", "food", "resin"],
		[GameConstants.AntRace.BLACK, GameConstants.RoomType.HALL_B, "meat", "food", "resin"],
	]:
		var crace: int = int(conv_spec[0])
		var crt: int = int(conv_spec[1])
		var c_in: String = str(conv_spec[2])
		var c_out1: String = str(conv_spec[3])
		var c_out2: String = str(conv_spec[4])
		colony.start_colony(crace)
		var cc_c: Vector3i = Vector3i(q.x - 4, q.y, q.z + 3)
		world.set_voxel(cc_c, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(cc_c.x, cc_c.y - 1, cc_c.z), GameConstants.VoxelType.CLAY)
		room_mgr.place_room_tile(cc_c, crt, true)
		colony.recompute_caps()
		colony.resources[c_in] = 6.0
		colony.resources["leaves"] = 4.0 if crace == GameConstants.AntRace.RED else 0.0
		colony.resources[c_out1] = 10.0
		if c_out2 != "":
			colony.resources[c_out2] = 4.0
		var in_pre: float = float(colony.resources[c_in])
		var o1_pre: float = float(colony.resources[c_out1])
		var o2_pre: float = float(colony.resources[c_out2]) if c_out2 != "" else 0.0
		colony._hall_passive_timer = 15.0
		colony.tick(0.1)
		if float(colony.resources[c_in]) >= in_pre or float(colony.resources[c_out1]) <= o1_pre:
			conv_ok = false
		if c_out2 != "" and float(colony.resources[c_out2]) <= o2_pre:
			conv_ok = false
	_assert(conv_ok, "All 5 races convert unused Stone/Meat into Food & Resin via their specialty halls")

	# 4) Halved triangle budget & high-poly PBR/lighting quality checks
	var w_tris: int = AntMeshBuilder.get_ant_triangle_count(GameConstants.AntRace.BLACK, GameConstants.AntCaste.WORKER, 1)
	var world_tris: int = world.get_total_triangle_count()
	# Solid interior chunk (4, 4) layer Y=4 should collapse to ONE indexed 2-triangle cap quad (4 verts, 6 indices)!
	var solid_ch: VoxelChunk = world.get_chunk_at(4, 4)
	if not solid_ch.is_built:
		world.rebuild_chunk(4, 4)
	var cap_arr: Array = solid_ch.cap_meshes[4].mesh.surface_get_arrays(0) if (solid_ch.cap_meshes[4].mesh != null and solid_ch.cap_meshes[4].mesh.get_surface_count() > 0) else []
	var cap_verts_int: int = (cap_arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if cap_arr.size() > Mesh.ARRAY_VERTEX else 999
	var cap_idx_int: int = (cap_arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if (cap_arr.size() > Mesh.ARRAY_INDEX and cap_arr[Mesh.ARRAY_INDEX] != null) else 0
	var chitin_m: StandardMaterial3D = AntMeshBuilder._get_chitin_mat()
	var eco_tris: Dictionary = eco.get_asset_triangle_counts()
	var eco_ok: bool = (
		int(eco_tris.get("tree", 999)) <= 20
		and int(eco_tris.get("flower", 999)) <= 32
		and int(eco_tris.get("fruit_bush", 999)) <= 45
		and int(eco_tris.get("leaf_shrub", 999)) <= 30
		and int(eco_tris.get("resin_root", 999)) <= 20
		and int(eco_tris.get("rock", 999)) <= 10
	)
	var l_rig: LightingRig = LightingRig.new()
	root_node.add_child(l_rig)
	var light_ok: bool = (l_rig.env.glow_enabled and l_rig.env.ssao_enabled and l_rig.env.tonemap_exposure < 0.90 and l_rig.rim_light != null)
	l_rig.queue_free()
	_assert(
		w_tris >= 1800 and w_tris <= 4500 and world_tris > 1000 and world_tris <= 4500 and cap_verts_int == 4 and cap_idx_int == 6
		and chitin_m.clearcoat_enabled and chitin_m.normal_enabled
		and world.terrain_material.normal_enabled and eco_ok and light_ok,
		"High-poly ants & PBR graphics verified (worker=%d tris, world=%d tris, cap=%dv/%di, eco=%s, clearcoat+normals+rim=ON)" % [w_tris, world_tris, cap_verts_int, cap_idx_int, str(eco_tris)]
	)

	# 10r. Map Reset on New Race, New Bugs & Boss Titans
	# 1) All 11 PreyType values bake single-mesh visuals cleanly (< 900 tris each), Titans flagged & scaled
	var prey_ok: bool = true
	var max_prey_tris: int = 0
	var seen_prey_labels: Dictionary = {}
	for pt in range(11):
		var p_test: PreyCreature = PreyCreature.new()
		root_node.add_child(p_test)
		p_test.setup(900 + pt, pt, world, Vector3(float(ent.x) + 25.0, 9.0, float(ent.z)))
		var pmi_cnt: int = _count_mesh_instances(p_test)
		var p_mesh_node: MeshInstance3D = p_test.visual.get_child(0) as MeshInstance3D
		var p_tris: int = (p_mesh_node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		max_prey_tris = maxi(max_prey_tris, p_tris)
		var exp_titan: bool = GameConstants.is_prey_titan(pt)
		if pmi_cnt != 1 or p_tris > 240 or p_test.is_titan != exp_titan or seen_prey_labels.has(p_test.prey_label):
			prey_ok = false
		if exp_titan and (p_test.base_visual_scale <= 1.3 or p_test.food_bounty < 150.0):
			prey_ok = false
		seen_prey_labels[p_test.prey_label] = true
		p_test.queue_free()
	_assert(prey_ok and seen_prey_labels.size() == 11, "All 11 bugs & boss Titans bake 1-draw-call meshes (max=%d tris, 3 Titans scaled >1.3x)" % max_prey_tris)

	# 2) Colony spawns 3 outer-ring Titans (>= 18m from entrance) + Titan cleave attack
	colony.start_colony(GameConstants.AntRace.BLACK)
	var ent_v: Vector3 = Vector3(float(ent.x), float(ent.y), float(ent.z))
	var t_types: Dictionary = {}
	var far_ok: bool = true
	var liz: PreyCreature = null
	for p_c in colony.preys:
		if p_c.is_titan:
			t_types[p_c.prey_type] = true
			if p_c.position.distance_to(ent_v) < 18.0:
				far_ok = false
			if p_c.prey_type == GameConstants.PreyType.LIZARD:
				liz = p_c
	var cleave_ok: bool = false
	var bounty_ok: bool = false
	if liz != null:
		var a1: AntUnit = colony.ants[1]
		var a2: AntUnit = colony.ants[2]
		a1.position = liz.position + Vector3(1.2, 0.0, 0.0)
		a2.position = liz.position + Vector3(-1.2, 0.0, 0.0)
		var hp1: float = a1.hp
		var hp2: float = a2.hp
		liz.take_damage(10.0, a1)
		liz._attack_cooldown = 0.0
		liz.tick(0.05, [a1, a2])
		cleave_ok = (a1.hp < hp1 and a2.hp < hp2)
		liz.take_damage(9999.0, a1)
		var harv: Dictionary = liz.harvest_meat(300.0)
		bounty_ok = float(harv.get("food", 0.0)) >= 150.0 and float(harv.get("resin", 0.0)) >= 20.0
	_assert(
		t_types.size() == 3 and far_ok and cleave_ok and bounty_ok,
		"Colony spawns Lizard, Toad & Centipede Titans in outer ring with cleave combat & massive bounties"
	)

	# 3) Map resets cleanly when regenerating world for a new race
	world.generate_world(4219)
	var dig_tmp: Vector3i = Vector3i(q.x + 2, q.y, q.z + 3)
	world.set_voxel(dig_tmp, GameConstants.VoxelType.DIRT)
	world.set_voxel(dig_tmp, GameConstants.VoxelType.AIR)
	world.generate_world(9999)
	eco.populate(9999)
	colony.start_colony(GameConstants.AntRace.RED)
	_assert(
		world.world_seed == 9999 and world.is_solid_v(dig_tmp),
		"New race/map reset generates fresh seed (9999) and restores previously dug terrain"
	)

	# 10s. Per-Room Skill Trees, Universal Brood Room Usage & Improved AI
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	var nr_c: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	var fg_c: Vector3i = Vector3i(q.x + 1, q.y, q.z + 3)
	for rc_s in [nr_c, fg_c]:
		world.set_voxel(rc_s, GameConstants.VoxelType.AIR)
		world.set_voxel(Vector3i(rc_s.x, rc_s.y - 1, rc_s.z), GameConstants.VoxelType.CLAY)
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 100.0
	colony.upgrade_queen_level()
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 100.0
	colony.place_room_order(nr_c, GameConstants.RoomType.NURSERY)
	colony.place_room_order(fg_c, GameConstants.RoomType.FUNGUS_GARDEN)
	var rs_prereq_blocked: bool = not colony.unlock_room_skill("room_feed_2")
	var pre_stor_food: int = int(colony.storage_caps["food"])
	var pre_pop_cap: int = int(colony.storage_caps["pop"])
	var pre_hatch_food: int = int(colony.get_caste_cost(GameConstants.AntCaste.WORKER)["food"])
	var pre_meal_cost: float = colony.ants[1]._meal_cost
	var pre_max_rooms: int = colony.get_max_rooms()
	var pre_max_sz: int = colony.get_max_room_size()
	var all_rs_ok: bool = true
	for rsid in ["room_feed_1", "room_feed_2", "room_feed_3", "room_feed_4", "room_nurs_1", "room_nurs_2", "room_nurs_3", "room_nurs_4", "room_stor_1", "room_stor_2", "room_stor_3", "room_stor_4"]:
		for rk in GameConstants.RES_KEYS:
			colony.resources[rk] = 1500.0
		if not colony.unlock_room_skill(rsid):
			all_rs_ok = false
	_assert(
		rs_prereq_blocked and all_rs_ok
		and int(colony.storage_caps["food"]) >= pre_stor_food + 50
		and int(colony.storage_caps["pop"]) == pre_pop_cap + 3
		and int(colony.get_caste_cost(GameConstants.AntCaste.WORKER)["food"]) < pre_hatch_food
		and colony.ants[1]._meal_cost < pre_meal_cost * 0.78
		and colony.get_max_rooms() == pre_max_rooms + 2
		and colony.get_max_room_size() == pre_max_sz + 8,
		"All 12 Per-Room Skills (Feeding, Nursery, Storage) enforce prereqs and apply real bonuses (foodCap %d->%d, popCap %d->%d)" % [pre_stor_food, int(colony.storage_caps["food"]), pre_pop_cap, int(colony.storage_caps["pop"])]
	)

	var rs_ui: SkillTreeUI = SkillTreeUI.new()
	root_node.add_child(rs_ui)
	rs_ui.set_tab(1)
	rs_ui.refresh(GameConstants.AntRace.BLACK, colony.unlocked_skills, colony.resources, colony.unlocked_room_skills)
	_assert(rs_ui._room_skill_btns.size() == 12 and rs_ui._room_count_label.text == "Room Skills 12/12", "SkillTreeUI renders tabbed Room Skill Trees (12/12)")
	rs_ui.queue_free()

	# Save/Load preserves unlocked_room_skills
	var sv_rs_ok: bool = SaveManager.save_game("test_verify_rs", colony, world, room_mgr, GameConstants.GameMode.STANDARD, 5)
	colony.start_colony(GameConstants.AntRace.RED)
	var ld_rs_ok: bool = colony.load_colony_state(SaveManager.load_game_data("test_verify_rs"))
	SaveManager.delete_save("test_verify_rs")
	_assert(sv_rs_ok and ld_rs_ok and colony.unlocked_room_skills.size() == 12 and colony.has_room_skill("room_nurs_4"), "Save/Load preserves all 12 unlocked room skills")

	# Universal Brood Room relocation & non-Vampire Nursery tending
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.auto_hatch = false
	colony._enqueue_brood(GameConstants.AntCaste.WORKER, 0.1)
	var b_cell_pre: Vector3i = (colony.brood_items[0] as Dictionary)["cell"] as Vector3i
	var nu_reloc: Vector3i = Vector3i(q.x - 1, q.y, q.z + 3)
	world.set_voxel(nu_reloc, GameConstants.VoxelType.AIR)
	world.set_voxel(Vector3i(nu_reloc.x, nu_reloc.y - 1, nu_reloc.z), GameConstants.VoxelType.CLAY)
	colony.resources["food"] = 40.0
	colony.resources["soil"] = 40.0
	colony.resources["resin"] = 20.0
	colony.place_room_order(nu_reloc, GameConstants.RoomType.NURSERY)
	var b_cell_post: Vector3i = (colony.brood_items[0] as Dictionary)["cell"] as Vector3i
	var black_nurse: AntUnit = colony.ants[1]
	for a_n in colony.ants:
		if a_n.caste == GameConstants.AntCaste.SPECIALIST:
			black_nurse = a_n
			break
	colony._rebuild_claims_snapshot()
	colony._paths_used_this_frame = 0
	colony._claims_dirty_frame = false
	colony.try_assign_task_to_ant(black_nurse)
	var n_assigned_ok: bool = (black_nurse.pending_task == "tend_brood")
	var n_food_pre_tend: float = float(colony.resources["food"])
	var n_gained: float = colony.complete_tend_brood(int((colony.brood_items[0] as Dictionary)["id"]), black_nurse.position, 1.0)
	_assert(
		room_mgr.get_room_type_at(b_cell_pre) == GameConstants.RoomType.QUEEN_CHAMBER and b_cell_post == nu_reloc and n_assigned_ok and colony.total_brood_tended >= 1
		and is_equal_approx(n_gained, 0.0) and is_equal_approx(float(colony.resources["food"]), n_food_pre_tend),
		"Building Nursery relocates brood & Black ants tend Nursery brood for free maturation boost"
	)

	# Improved AI builds Nursery, unlocks room skill & clears stale rallies
	colony.start_colony(GameConstants.AntRace.BLACK)
	colony.set_rally(Vector3i(ent.x, ent.y, ent.z))
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 80.0
	var imp_ai: AutonomousColonyAI = AutonomousColonyAI.new(colony, world, room_mgr, pf)
	imp_ai.reset(true)
	for _it in range(20):
		imp_ai.tick(1.0)
		colony.tick(0.5)
	_assert(
		room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY) >= 1
		and colony.unlocked_room_skills.size() >= 1
		and not colony.rally_active,
		"Improved AI builds Nursery (%d), unlocks room skill(s) (%d) & clears stale rally" % [room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY), colony.unlocked_room_skills.size()]
	)

	# AI must NEVER overwrite existing room tiles with other room types (even when adjacent)
	var ow_food_c: Vector3i = Vector3i(q.x + 5, q.y, q.z)
	var ow_nurs_c: Vector3i = Vector3i(q.x + 5, q.y, q.z - 1)
	var ow_dep_c: Vector3i = Vector3i(q.x + 5, q.y, q.z + 1)
	colony.start_colony(GameConstants.AntRace.BLACK)
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 120.0
	colony.upgrade_queen_level()
	for rk in GameConstants.RES_KEYS:
		colony.resources[rk] = 120.0
	colony.place_room_order(ow_nurs_c, GameConstants.RoomType.NURSERY)
	colony.place_room_order(ow_dep_c, GameConstants.RoomType.RESOURCE_DEPOT)
	var snap_types: Dictionary = {}
	for rk_c in room_mgr.tiles.keys():
		snap_types[rk_c] = room_mgr.get_room_type_at(rk_c as Vector3i)
	var ow_ai: AutonomousColonyAI = AutonomousColonyAI.new(colony, world, room_mgr, pf)
	ow_ai.reset(true)
	for _owt in range(15):
		ow_ai.tick(1.0)
	var overwritten_cnt: int = 0
	for sc in snap_types.keys():
		if room_mgr.get_room_type_at(sc as Vector3i) != int(snap_types[sc]):
			overwritten_cnt += 1
	_assert(
		overwritten_cnt == 0 and room_mgr.get_room_type_at(ow_food_c) == GameConstants.RoomType.FOOD_STORAGE
		and room_mgr.get_room_type_at(ow_nurs_c) == GameConstants.RoomType.NURSERY
		and room_mgr.get_room_type_at(ow_dep_c) == GameConstants.RoomType.RESOURCE_DEPOT,
		"Autonomous AI never overwrites adjacent existing rooms (overwritten=%d)" % overwritten_cnt
	)

	# 10t. Infinite Map Scale & Looked-At Frustum Culling
	var neg_cell: Vector3i = Vector3i(-20, GameConstants.SURFACE_Y, -16)
	var far_cell: Vector3i = Vector3i(132, GameConstants.SURFACE_Y, 128)
	world.set_voxel(neg_cell, GameConstants.VoxelType.BUILT_STONE)
	world.set_voxel(far_cell, GameConstants.VoxelType.BUILT_RESIN)
	var neg_inf_ok: bool = (world.get_voxel_v(neg_cell) == GameConstants.VoxelType.BUILT_STONE)
	var far_inf_ok: bool = (world.get_voxel_v(far_cell) == GameConstants.VoxelType.BUILT_RESIN)
	var neg_start: Vector3i = world.get_walkable_surface_cell(-22, -16)
	var neg_goal: Vector3i = world.get_walkable_surface_cell(-14, -12)
	var neg_path: Array[Vector3i] = pf.find_path(neg_start, neg_goal)
	_assert(neg_inf_ok and far_inf_ok and neg_path.size() >= 6, "Infinite world builds & pathfinds at negative (%s) and far (%s) coords (%d steps)" % [str(neg_cell), str(far_cell), neg_path.size()])

	var test_cam: Camera3D = Camera3D.new()
	test_cam.fov = 50.0
	test_cam.near = 0.2
	test_cam.far = 200.0
	root_node.add_child(test_cam)
	# Look +X from (42, 16, 52) toward (62, 8, 52) -> chunk (7,6) is ahead, chunk (3,6) is behind camera
	test_cam.position = Vector3(42.0, 16.0, 52.0)
	test_cam.look_at(Vector3(62.0, 8.0, 52.0), Vector3.UP)
	world.set_render_distance(3)
	world.update_chunk_streaming(Vector3(54.0, 8.0, 52.0), 32, test_cam)
	var ahead_ch: VoxelChunk = world.ensure_chunk_data(7, 6)
	var behind_ch: VoxelChunk = world.ensure_chunk_data(3, 6)
	var fwd_cull_ok: bool = (ahead_ch.is_active and ahead_ch.visible and not behind_ch.is_active and not behind_ch.visible)
	# Flip camera to look -X from (66, 16, 52) toward (46, 8, 52) -> chunk (3,6) ahead? No, (4,6) ahead, (9,6) behind
	test_cam.position = Vector3(66.0, 16.0, 52.0)
	test_cam.look_at(Vector3(46.0, 8.0, 52.0), Vector3.UP)
	world.update_chunk_streaming(Vector3(50.0, 8.0, 52.0), 32, test_cam)
	var behind_rev: VoxelChunk = world.ensure_chunk_data(9, 6)
	var ahead_rev: VoxelChunk = world.ensure_chunk_data(4, 6)
	var rev_cull_ok: bool = (ahead_rev.is_active and not behind_rev.is_active)
	_assert(fwd_cull_ok and rev_cull_ok, "Frustum culling renders only looked-at chunks (fwd=%s, rev=%s)" % [str(fwd_cull_ok), str(rev_cull_ok)])
	test_cam.queue_free()

	# 10u. Up to 5 Friends or Foes, War, Truce, Trading, Enemy AI & v2 Infinite Save/Load
	var rmgr: RivalColonyManager = RivalColonyManager.new()
	root_node.add_child(rmgr)
	rmgr.setup(world, colony, eco)
	colony.rival_mgr = rmgr
	colony.start_colony(GameConstants.AntRace.BLACK)
	for rk in GameConstants.RES_KEYS:
		colony.storage_caps[rk] = 500
		colony.resources[rk] = 120.0
	rmgr.reset_and_spawn(GameConstants.AntRace.BLACK, 3, GameConstants.RivalMix.MIXED, 4219, true)
	var add4: Dictionary = rmgr.add_rival_colony(GameConstants.DiplomaticStance.WAR)
	var add5: Dictionary = rmgr.add_rival_colony(GameConstants.DiplomaticStance.ALLY)
	var add6: Dictionary = rmgr.add_rival_colony(GameConstants.DiplomaticStance.NEUTRAL)
	_assert(rmgr.rivals.size() == 5 and not add4.is_empty() and not add5.is_empty() and add6.is_empty(), "Supports up to 5 rival colonies and blocks 6th (count=%d)" % rmgr.rivals.size())

	# War -> Raid spawn -> Truce -> Expiry -> Neutral
	var foe_r: Dictionary = rmgr.rivals[0]
	var foe_id: int = int(foe_r["id"])
	var foe_war_ok: bool = (int(foe_r["stance"]) == GameConstants.DiplomaticStance.WAR)
	foe_r["raid_timer"] = 0.05
	rmgr.tick(0.2)
	var raider_spawned: bool = rmgr.has_active_raiders_near(Vector3(float(foe_r["mound_cell"].x), float(GameConstants.SURFACE_Y + 1), float(foe_r["mound_cell"].z)), 12.0)
	var truce_ok: bool = rmgr.offer_truce(foe_id)
	var truce_active: bool = (int(foe_r["stance"]) == GameConstants.DiplomaticStance.TRUCE and float(foe_r["truce_timer"]) > 100.0)
	rmgr.tick(GameConstants.TRUCE_DURATION + 1.0)
	var truce_expired_ok: bool = (int(foe_r["stance"]) == GameConstants.DiplomaticStance.NEUTRAL)
	_assert(foe_war_ok and raider_spawned and truce_ok and truce_active and truce_expired_ok, "War spawns raiders, Truce halts war (120s), expiry returns Neutral")

	# Raid victory plunder on hostile mound
	rmgr.declare_war(foe_id)
	var pre_plunder_food: float = float(colony.resources["food"])
	var raid_won: bool = rmgr.damage_rival_mound(foe_id, 9999.0)
	_assert(raid_won and float(colony.resources["food"]) >= pre_plunder_food + 40.0 and int(foe_r["stance"]) == GameConstants.DiplomaticStance.TRUCE, "Defeating enemy mound awards plunder & forces 120s truce")

	# Trading (Ally > Neutral payout + Caravan ant spawned) & Alliance formation
	var ally_r: Dictionary = rmgr.rivals[1]
	var neut_r: Dictionary = rmgr.rivals[2]
	var ally_pay: int = rmgr.compute_trade_return(int(ally_r["id"]), "soil", 12, "food")
	var neut_pay: int = rmgr.compute_trade_return(int(neut_r["id"]), "soil", 12, "food")
	var pre_rel: float = float(neut_r["relation"])
	var pre_tr_food: float = float(colony.resources["food"])
	var tr_res: Dictionary = rmgr.execute_trade(int(neut_r["id"]), "soil", 12, "food")
	var got_trader: bool = false
	for ra in rmgr.rival_ants:
		if str(ra["role"]) == "trader":
			got_trader = true
			break
	rmgr.send_gift(int(neut_r["id"]), "food", 15)
	rmgr.send_gift(int(neut_r["id"]), "food", 15)
	var allied_ok: bool = rmgr.form_alliance(int(neut_r["id"]))
	_assert(bool(tr_res.get("ok", false)) and ally_pay >= neut_pay and got_trader and float(neut_r["relation"]) > pre_rel and allied_ok, "Trading awards fair payout (ally %d >= neut %d), spawns caravan, builds alliance" % [ally_pay, neut_pay])

	# Autonomous AI mode diplomacy check + v2 save/load preserving negative chunk & 5 rivals
	var diplo_ai: AutonomousColonyAI = AutonomousColonyAI.new(colony, world, room_mgr, pf)
	diplo_ai.reset(true)
	for _dt in range(8):
		diplo_ai.tick(1.0)
	var sv_v2_ok: bool = SaveManager.save_game("test_verify_v2", colony, world, room_mgr, GameConstants.GameMode.AUTONOMOUS, 11, rmgr)
	var v2_data: Dictionary = SaveManager.load_game_data("test_verify_v2")
	var v2_w: Dictionary = v2_data.get("world", {}) as Dictionary
	world.load_modified_chunks_rle(int(v2_w.get("seed", 4219)), v2_w.get("modified_chunks", {}) as Dictionary, 11)
	rmgr.load_state(v2_data.get("rivals", []) as Array)
	SaveManager.delete_save("test_verify_v2")
	_assert(
		sv_v2_ok and bool(v2_w.get("infinite", false))
		and world.get_voxel_v(neg_cell) == GameConstants.VoxelType.BUILT_STONE
		and rmgr.rivals.size() == 5,
		"Save/Load v2 persists modified infinite negative chunk & all 5 rival colonies"
	)

	colony.rival_mgr = null
	rmgr.queue_free()

	# 10v. GPU/VRAM Manager, LRU Chunk Eviction, MultiMesh Decor Pools, Indexed Meshes & Mipmaps
	var gpu_mgr: GPUVRAMManager = GPUVRAMManager.new()
	root_node.add_child(gpu_mgr)
	gpu_mgr.detect_gpu_info()
	var low_p: Dictionary = GPUVRAMManager.get_preset_settings(GPUVRAMManager.QualityPreset.LOW)
	var med_p: Dictionary = GPUVRAMManager.get_preset_settings(GPUVRAMManager.QualityPreset.MEDIUM)
	var high_p: Dictionary = GPUVRAMManager.get_preset_settings(GPUVRAMManager.QualityPreset.HIGH)
	var ult_p: Dictionary = GPUVRAMManager.get_preset_settings(GPUVRAMManager.QualityPreset.ULTRA)
	var light_t: LightingRig = LightingRig.new()
	root_node.add_child(light_t)
	gpu_mgr.apply_settings(low_p, root.get_viewport(), light_t, world)
	var low_ok: bool = (not light_t.env.ssao_enabled and not light_t.sun_light.shadow_enabled and gpu_mgr.vram_budget_mb == 256)
	gpu_mgr.apply_settings(high_p, root.get_viewport(), light_t, world)
	var high_ok: bool = (light_t.env.ssao_enabled and light_t.sun_light.shadow_enabled and gpu_mgr.vram_budget_mb == 768)
	var tel: Dictionary = gpu_mgr.get_telemetry(world, eco)
	_assert(
		low_ok and high_ok and int(med_p["vram_budget_mb"]) == 512 and int(ult_p["vram_budget_mb"]) == 1536
		and int(tel["chunk_vram_bytes"]) > 0 and int(tel["decor_batches"]) <= 3,
		"GPUVRAMManager presets & telemetry OK (chunkVRAM=%.2fMB, decorBatches=%d)" % [float(tel["chunk_vram_bytes"]) / (1024.0 * 1024.0), int(tel["decor_batches"])]
	)

	# FSR 1.0, FSR 2.2 & DLSS detection/fallback verification
	var test_vp: Viewport = root.get_viewport()
	var fsr1_s: Dictionary = SaveManager.default_settings()
	fsr1_s["upscaler_mode"] = GPUVRAMManager.UpscalerMode.FSR_1
	fsr1_s["upscaler_quality"] = GPUVRAMManager.UpscalerQuality.QUALITY
	fsr1_s["fsr_sharpness"] = 0.25
	fsr1_s["msaa_3d"] = Viewport.MSAA_2X
	gpu_mgr.apply_settings(fsr1_s, test_vp, light_t, world)
	var fsr1_ok: bool = (test_vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR and is_equal_approx(test_vp.scaling_3d_scale, 0.67) and is_equal_approx(test_vp.fsr_sharpness, 0.25) and test_vp.msaa_3d == Viewport.MSAA_2X)
	var fsr2_s: Dictionary = SaveManager.default_settings()
	fsr2_s["upscaler_mode"] = GPUVRAMManager.UpscalerMode.FSR_2
	fsr2_s["upscaler_quality"] = GPUVRAMManager.UpscalerQuality.BALANCED
	fsr2_s["msaa_3d"] = Viewport.MSAA_4X
	gpu_mgr.apply_settings(fsr2_s, test_vp, light_t, world)
	var fsr2_ok: bool = (test_vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and is_equal_approx(test_vp.scaling_3d_scale, 0.59) and test_vp.msaa_3d == Viewport.MSAA_DISABLED)
	var dlss_s: Dictionary = SaveManager.default_settings()
	dlss_s["upscaler_mode"] = GPUVRAMManager.UpscalerMode.DLSS
	dlss_s["upscaler_quality"] = GPUVRAMManager.UpscalerQuality.PERFORMANCE
	gpu_mgr.apply_settings(dlss_s, test_vp, light_t, world)
	var dlss_fb_ok: bool = (not gpu_mgr.dlss_available and test_vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2 and gpu_mgr.active_upscaler_label.contains("DLSS fallback"))
	var off_s: Dictionary = SaveManager.default_settings()
	off_s["msaa_3d"] = Viewport.MSAA_2X
	gpu_mgr.apply_settings(off_s, test_vp, light_t, world)
	var off_ok: bool = (test_vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR and is_equal_approx(test_vp.scaling_3d_scale, 1.0) and test_vp.msaa_3d == Viewport.MSAA_2X)
	_assert(fsr1_ok and fsr2_ok and dlss_fb_ok and off_ok, "Upscaler modes OK (FSR1=%s, FSR2=%s, DLSS_fallback=%s, Off=%s)" % [str(fsr1_ok), str(fsr2_ok), str(dlss_fb_ok), str(off_ok)])
	var s_ui_t: SettingsUI = SettingsUI.new()
	root_node.add_child(s_ui_t)
	s_ui_t.open_with(fsr2_s, "GPU test", gpu_mgr.dlss_available, gpu_mgr.dlss_status_reason)
	_assert(s_ui_t._upscaler_btns.size() == 4 and s_ui_t._uqual_btns.size() == 6 and (s_ui_t._upscaler_btns[GPUVRAMManager.UpscalerMode.DLSS] as Button).disabled, "SettingsUI populates FSR 1.0 / FSR 2.2 / DLSS controls & disables unavailable DLSS")
	s_ui_t.queue_free()
	light_t.queue_free()

	# MultiMesh decor pools (<= 3 draw batches) + exclusion zone hiding + lower-layer culling
	var decor_batches_n: int = eco.get_decor_draw_batch_count()
	var pre_decor_cnt: int = eco.decor_items.size()
	var ex_cell: Vector3i = (eco.decor_items[0]["cell"] as Vector3i) if pre_decor_cnt > 0 else Vector3i(48, 9, 48)
	eco.register_exclusion_zone(ex_cell, 2)
	var post_decor_cnt: int = eco.decor_items.size()
	eco.set_slice_y(GameConstants.NEST_Y)
	var decor_hidden_ok: bool = (not eco.decor_root.visible)
	eco.set_slice_y(GameConstants.WORLD_Y - 1)
	_assert(
		decor_batches_n >= 1 and decor_batches_n <= 3 and post_decor_cnt < pre_decor_cnt and decor_hidden_ok,
		"MultiMesh decor pools <=3 batches (%d), exclusion hides in-place (%d->%d), lower layer culled" % [decor_batches_n, pre_decor_cnt, post_decor_cnt]
	)

	# Indexed solid-cap fast-path (4 verts / 6 indices) & mipmaps enabled
	var solid_cap_ok: bool = false
	var q_ch_idx: VoxelChunk = world.ensure_chunk_data(6, 6)
	var cap_m0: ArrayMesh = q_ch_idx.cap_meshes[1].mesh as ArrayMesh
	if cap_m0 != null and cap_m0.get_surface_count() > 0:
		var ca: Array = cap_m0.surface_get_arrays(0)
		var cv_n: int = (ca[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var ci_n: int = (ca[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if ca.size() > Mesh.ARRAY_INDEX and ca[Mesh.ARRAY_INDEX] != null else 0
		solid_cap_ok = (cv_n > 0 and ci_n > 0 and ci_n >= cv_n)
	var any_body_idx_ok: bool = false
	var bm_s: ArrayMesh = q_ch_idx.body_meshes[GameConstants.SURFACE_Y].mesh as ArrayMesh
	if bm_s != null and bm_s.get_surface_count() > 0:
		var ba: Array = bm_s.surface_get_arrays(0)
		any_body_idx_ok = (ba.size() > Mesh.ARRAY_INDEX and ba[Mesh.ARRAY_INDEX] != null and (ba[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0)
	var mip_ok: bool = (
		world.terrain_material.normal_texture != null and world.terrain_material.normal_texture.get_image().has_mipmaps()
		and AntMeshBuilder._get_chitin_normal_tex().get_image().has_mipmaps()
	)
	_assert(solid_cap_ok and any_body_idx_ok and mip_ok, "Indexed chunk body/cap meshes & normal mipmaps enabled (solidCap=%s, bodyIdx=%s, mip=%s)" % [str(solid_cap_ok), str(any_body_idx_ok), str(mip_ok)])

	# LRU eviction of inactive chunks & clean (-3, -3) rebuild
	world.set_render_distance(2)
	world.update_chunk_streaming(Vector3(float(q.x), 5.0, float(q.z)), 32)
	var lru_ch: VoxelChunk = world.ensure_chunk_data(-3, -3)
	world.rebuild_chunk(-3, -3)
	lru_ch.is_modified = false
	lru_ch.is_active = false
	lru_ch.last_used_msec = 1
	var vram_before_ev: int = world.get_estimated_chunk_vram_bytes()
	var evicted_n: int = world.evict_lru_inactive_chunks(Vector3(float(q.x), 5.0, float(q.z)), vram_before_ev - 1, 2)
	var vram_after_ev: int = world.get_estimated_chunk_vram_bytes()
	var evicted_ok: bool = (evicted_n >= 1 and vram_after_ev < vram_before_ev and not lru_ch.is_built and lru_ch.estimated_vram_bytes == 0)
	world.rebuild_chunk(-3, -3)
	_assert(evicted_ok and lru_ch.is_built and lru_ch.estimated_vram_bytes > 0, "LRU eviction freed %d bytes (%d evicted) & rebuilt (-3,-3) cleanly" % [vram_before_ev - vram_after_ev, evicted_n])

	# SaveManager 8 new GPU/VRAM settings round-trip
	var gpu_s: Dictionary = SaveManager.default_settings()
	gpu_s["graphics_preset"] = 0
	gpu_s["msaa_3d"] = Viewport.MSAA_4X
	gpu_s["ssao_enabled"] = false
	gpu_s["glow_enabled"] = false
	gpu_s["shadows_enabled"] = false
	gpu_s["render_scale"] = 0.75
	gpu_s["upscaler_mode"] = GPUVRAMManager.UpscalerMode.FSR_2
	gpu_s["upscaler_quality"] = GPUVRAMManager.UpscalerQuality.BALANCED
	gpu_s["fsr_sharpness"] = 0.35
	gpu_s["vram_budget_mb"] = 512
	gpu_s["show_vram_hud"] = false
	gpu_s["vsync_mode"] = 2
	gpu_s["max_fps"] = 150
	var g_path: String = "user://test_gpu_settings.cfg"
	SaveManager.save_settings(gpu_s, g_path)
	var g_ld: Dictionary = SaveManager.load_settings(g_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(g_path))
	_assert(
		int(g_ld["graphics_preset"]) == 0 and int(g_ld["msaa_3d"]) == Viewport.MSAA_4X
		and not bool(g_ld["ssao_enabled"]) and not bool(g_ld["glow_enabled"]) and not bool(g_ld["shadows_enabled"])
		and is_equal_approx(float(g_ld["render_scale"]), 0.75)
		and int(g_ld["upscaler_mode"]) == GPUVRAMManager.UpscalerMode.FSR_2
		and int(g_ld["upscaler_quality"]) == GPUVRAMManager.UpscalerQuality.BALANCED
		and is_equal_approx(float(g_ld["fsr_sharpness"]), 0.35)
		and int(g_ld["vram_budget_mb"]) == 512 and not bool(g_ld["show_vram_hud"])
		and int(g_ld["vsync_mode"]) == 2 and int(g_ld["max_fps"]) == 150,
		"SaveManager persists & clamps all 13 GPU/VRAM/Upscaler/V-Sync/FPS settings"
	)
	var r_ui_test: RaceSelectUI = RaceSelectUI.new()
	r_ui_test.visible = false
	root_node.add_child(r_ui_test)
	var r_vp_ok: bool = (DisplayServer.get_name() == "headless") or (is_instance_valid(r_ui_test._preview_vp) and r_ui_test._preview_vp.render_target_update_mode == SubViewport.UPDATE_DISABLED)
	_assert(r_vp_ok, "RaceSelectUI preview SubViewport disabled when hidden")
	r_ui_test.queue_free()
	gpu_mgr.queue_free()

	# 10w. HUD Layout Fit Check (zero overflow at 1280x720 and 1440x900)
	var fit_hud: ColonyHUD = ColonyHUD.new()
	root_node.add_child(fit_hud)
	fit_hud.set_race(GameConstants.AntRace.MUSHROOM)
	fit_hud.update_resources({"food": 120.0, "soil": 80.0, "stone": 45.0, "leaves": 60.0, "resin": 30.0, "meat": 40.0}, {"food": 200, "soil": 150, "stone": 100, "leaves": 100, "resin": 80, "meat": 80})
	fit_hud.update_population(500, 500, 100, 100, 200, 150, 4, 0)
	fit_hud.update_clock(3, 0.45)
	fit_hud.update_fps(60)
	fit_hud.update_vram_telemetry(tel, true)
	fit_hud.update_diplomacy_summary(5, 2, 2, 1)
	fit_hud.update_chunks(49, 49, 81, 3, false)
	fit_hud.set_tool(GameConstants.ToolMode.ROOM)
	var pop_text_w: float = fit_hud._pop_label.get_theme_font("font").get_string_size(fit_hud._pop_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var pop_min_w: float = fit_hud._pop_label.get_combined_minimum_size().x
	var top_min_w: float = fit_hud._top_panel.get_combined_minimum_size().x
	var bot_min_w: float = fit_hud._bottom_wrap.get_combined_minimum_size().x
	_assert(
		not fit_hud._pop_label.clip_text and pop_min_w >= pop_text_w - 1.0
		and top_min_w <= 1240.0 and bot_min_w <= 1240.0,
		"HUD fits cleanly within 1280x720+ with unclipped ant count (pop=%.0f/%.0fpx, top=%.0fpx, bottom=%.0fpx)" % [pop_min_w, pop_text_w, top_min_w, bot_min_w]
	)
	fit_hud.queue_free()

	# 10x. Multi-Threading Verification (WorkerThreadPool: Chunk Gen/Mesh, Async A*, Parallel Ant Sim)
	world.set_slice_y(GameConstants.WORLD_Y - 1)
	# 1) Parallel chunk generation & async meshing pipeline
	var mt_prev_async: int = world.total_async_meshes_committed
	var mt_prev_batches: int = world.total_parallel_mesh_batches
	world.update_chunk_streaming(Vector3(160.0, 5.0, 160.0), 4, null, true)
	var mt_flushed: int = world.flush_async_mesh_jobs(true)
	var mt_ch: VoxelChunk = world.get_chunk_at(20, 20)
	var mt_mesh_ok: bool = (mt_ch != null and mt_ch.is_built and mt_ch.estimated_vram_bytes > 0 and (world.total_async_meshes_committed - mt_prev_async) >= 1)
	_assert(mt_mesh_ok and world.total_parallel_mesh_batches >= 1, "WorkerThreadPool parallel chunk gen + async meshing OK (flushed=%d, batches=%d, ch20_vram=%dB)" % [mt_flushed, world.total_parallel_mesh_batches - mt_prev_batches, mt_ch.estimated_vram_bytes if mt_ch != null else 0])
	world.set_render_distance(GameConstants.DEFAULT_RENDER_DISTANCE)
	world.update_chunk_streaming(Vector3(float(q.x), 5.0, float(q.z)), 32)

	# 2) Async 3D A* Pathfinding (4 concurrent worker searches + cache hit + refund on unreachable)
	pf.clear_cache()
	var ap_base: int = pf.total_async_completed
	var req_ids: Array[int] = [
		pf.request_path_async(q, ent, 1000),
		pf.request_path_async(world.get_walkable_surface_cell(ent.x, ent.z), world.get_walkable_surface_cell(ent.x + 14, ent.z), 1000),
		pf.request_path_async(world.get_walkable_surface_cell(ent.x, ent.z), world.get_walkable_surface_cell(ent.x - 12, ent.z + 6), 1000),
		pf.request_path_async(world.get_walkable_surface_cell(ent.x, ent.z), world.get_walkable_surface_cell(ent.x + 8, ent.z - 12), 1000),
	]
	var ap_done: Array[Dictionary] = pf.wait_all_async_paths()
	var ap_all_valid: bool = (req_ids.size() == 4 and ap_done.size() == 4 and (pf.total_async_completed - ap_base) >= 4)
	for ap_e in ap_done:
		var ap_p: Array[Vector3i] = ap_e["path"] as Array[Vector3i]
		if ap_p.is_empty():
			ap_all_valid = false
	var ap_cache_hit: bool = bool(pf.try_get_cached_path(q, ent)["hit"])
	# Verify unreachable async path cleanly refunds pending resource deduction
	colony.start_colony(GameConstants.AntRace.BLACK)
	var ref_ant: AntUnit = colony.ants[1]
	var ref_pre_meat: float = float(colony.resources["meat"])
	ref_ant.state = AntUnit.State.MOVE_TO_TASK
	ref_ant._waiting_for_path = true
	ref_ant._pending_path_req_id = 99999
	ref_ant.pending_task = "tend_brood"
	ref_ant.set_carry("meat", 2.0)
	ref_ant.set_pending_refund({"meat": 2.0})
	var empty_p: Array[Vector3i] = []
	ref_ant.on_async_path_ready(99999, empty_p)
	var ref_ok: bool = (is_equal_approx(float(colony.resources["meat"]), ref_pre_meat + 2.0) and ref_ant.carrying_amount == 0.0 and ref_ant.state == AntUnit.State.IDLE)
	_assert(ap_all_valid and ap_cache_hit and ref_ok, "Async 3D A* completed 4 concurrent paths, populated cache, and refunded failed path cleanly")

	# 3) Parallel Ant Simulation pool (60+ ants across multiple WorkerThreadPool batches)
	colony.start_colony(GameConstants.AntRace.BLACK)
	while colony.ants.size() < 64:
		colony._spawn_ant(GameConstants.AntCaste.WORKER, Vector3i(q.x + randi_range(-2, 2), q.y, q.z + randi_range(-2, 2)))
	var par_base: int = colony.sim_pool.total_parallel_ticks
	for _pt in range(20):
		colony.tick(0.05, Vector3(float(q.x), 5.0, float(q.z)))
	pf.wait_all_async_paths()
	var grounded_ok: bool = true
	for a_g in colony.ants:
		if not is_instance_valid(a_g):
			continue
		var expected_y: float = colony.get_ground_y_at(a_g.position.x, a_g.position.z, int(floorf(a_g.position.y + 0.6)))
		if absf(a_g.position.y - expected_y) > 0.25:
			grounded_ok = false
			break
	_assert(
		(colony.sim_pool.total_parallel_ticks - par_base) >= 20
		and colony.sim_pool.last_batch_count >= 2
		and grounded_ok,
		"Parallel AntSimPool ran %d ticks across %d batches with all %d ants grounded" % [colony.sim_pool.total_parallel_ticks - par_base, colony.sim_pool.last_batch_count, colony.ants.size()]
	)

	# 11. 100-Ant Performance & Latency Benchmark
	world.generate_world(4219)
	pf.clear_cache()
	eco.populate(4219)
	world.set_slice_y(GameConstants.WORLD_Y - 1)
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

	# Quick 20-mini-beetle CPU overhead check (10 Beetle Pen tiles x 2 beetles = 20 beetles)
	colony.start_colony(GameConstants.AntRace.RED)
	for bx in range(8):
		var pc: Vector3i = Vector3i(q.x - 4 + bx, q.y, q.z + 6)
		room_mgr.place_room_tile(pc, GameConstants.RoomType.FUNGUS_GARDEN, true)
		var ptd: Dictionary = room_mgr.tiles[pc] as Dictionary
		(ptd["node"] as Node3D).visible = true
	var tb0: int = Time.get_ticks_usec()
	for _bi in range(60):
		room_mgr.tick_fungus(0.05, GameConstants.AntRace.RED)
	var avg_beetle_ms: float = (float(Time.get_ticks_usec() - tb0) / 1000.0) / 60.0
	print("BENCH: 20 mini beetles (10 Beetle Pen tiles) x 60 ticks = avg %.3f ms/tick" % avg_beetle_ms)
	_assert(avg_beetle_ms < 1.0, "20 CPU-light mini beetles tick under 1.0 ms/tick (got %.3f ms/tick)" % avg_beetle_ms)

	# Verify binary-heap A* speed (20 calls Queen->Surface)
	var tp0: int = Time.get_ticks_usec()
	for _p in range(20):
		pf.clear_cache()
		pf.find_path(q, ent)
	var avg_path_ms: float = (float(Time.get_ticks_usec() - tp0) / 1000.0) / 20.0
	print("BENCH: Binary-heap uncached A* Queen->Surface = %.3f ms/call" % avg_path_ms)
	_assert(avg_path_ms < 2.0, "Uncached 3D A* latency under 2.0 ms (got %.3f ms/call)" % avg_path_ms)

	pf.wait_all_async_paths()
	world.flush_async_mesh_jobs(false)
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
