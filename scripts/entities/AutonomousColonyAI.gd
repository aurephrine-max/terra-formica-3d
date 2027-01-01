class_name AutonomousColonyAI
extends RefCounted

var colony: ColonyManager
var world: VoxelWorld
var room_mgr: RoomManager
var pathfinder: PathFinder3D

var enabled: bool = false
var status_text: String = "Observing..."
var total_actions: int = 0

var _decision_timer: float = 0.0
var _reach_cache: Dictionary = {}
var _reach_tver: int = -1
var _reach_age: float = 0.0
var _dig_stall_timer: float = 0.0
var _deep_stairs_dug: bool = false
var _diplo_timer: float = 0.0

const COMBINED_SKILL_PRIORITY: Array[String] = [
	"room_stor_1", "room_nurs_1", "room_feed_1", "eco_1", "exc_1",
	"room_nurs_2", "room_feed_2", "room_stor_2", "eco_2", "exc_2", "war_1",
	"room_nurs_3", "room_feed_3", "room_stor_3", "eco_3", "exc_3", "war_2",
	"room_nurs_4", "room_feed_4", "room_stor_4", "eco_4", "exc_4", "war_3", "war_4",
]

const CARD_DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]

func _init(p_colony: ColonyManager = null, p_world: VoxelWorld = null, p_rooms: RoomManager = null, p_pf: PathFinder3D = null) -> void:
	colony = p_colony
	world = p_world
	room_mgr = p_rooms
	pathfinder = p_pf

func reset(p_enabled: bool) -> void:
	enabled = p_enabled
	status_text = "Observing..." if enabled else "Manual Control"
	total_actions = 0
	_decision_timer = 0.0
	_reach_cache.clear()
	_reach_tver = -1
	_reach_age = 0.0
	_dig_stall_timer = 0.0
	_deep_stairs_dug = false
	_diplo_timer = 0.0
	if colony != null:
		colony.auto_hatch_paused_by_ai = false

func tick(delta: float) -> void:
	if not enabled or colony == null or world == null or room_mgr == null:
		return
	_reach_age += delta
	_decision_timer -= delta
	if _decision_timer > 0.0:
		return
	_decision_timer = 0.85

	var reachable: Dictionary = _get_reachable_set()
	_prune_unreachable_dig_orders(reachable)

	var counts: Dictionary = colony.get_pop_counts()
	var q_cost: Dictionary = colony.get_queen_upgrade_cost()
	var at_room_limit: bool = colony.get_built_room_count() >= colony.get_max_rooms()
	var near_size_limit: bool = room_mgr.get_largest_built_room_size() >= maxi(2, colony.get_max_room_size() - 1)
	var saving_for_queen: bool = _should_save_for_queen(counts, q_cost, at_room_limit, near_size_limit)
	colony.auto_hatch_paused_by_ai = saving_for_queen

	var prog_msg: String = _step_progression(counts, q_cost, saving_for_queen, at_room_limit, near_size_limit)
	if prog_msg.begins_with("Upgraded Queen"):
		q_cost = colony.get_queen_upgrade_cost()
		at_room_limit = colony.get_built_room_count() >= colony.get_max_rooms()
		near_size_limit = room_mgr.get_largest_built_room_size() >= maxi(2, colony.get_max_room_size() - 1)
		saving_for_queen = _should_save_for_queen(counts, q_cost, at_room_limit, near_size_limit)
		colony.auto_hatch_paused_by_ai = saving_for_queen

	var build_msg: String = _step_construction(reachable, q_cost, saving_for_queen)
	var diplo_msg: String = _step_diplomacy(counts)
	_step_tactics(counts)
	_nudge_idle_workers_to_dig(saving_for_queen, q_cost)

	if diplo_msg != "":
		status_text = diplo_msg
	elif build_msg != "":
		status_text = build_msg
	elif prog_msg != "":
		status_text = prog_msg
	elif saving_for_queen:
		status_text = _format_queen_savings_status(q_cost)
	else:
		status_text = "Foraging & Growing"

func _get_reachable_set(max_cells: int = 650) -> Dictionary:
	var tver: int = world.terrain_version if world != null else 0
	if not _reach_cache.is_empty() and tver == _reach_tver and _reach_age < 1.5:
		return _reach_cache

	_reach_cache.clear()
	_reach_tver = tver
	_reach_age = 0.0

	var start: Vector3i = GameConstants.QUEEN_POS
	if pathfinder == null or not pathfinder.is_walkable(start):
		start = pathfinder.find_nearest_walkable(start, 3) if pathfinder != null else GameConstants.QUEEN_POS
	if start.y < 0:
		return _reach_cache

	var queue: Array[Vector3i] = [start]
	_reach_cache[start] = true
	var head: int = 0
	while head < queue.size() and _reach_cache.size() < max_cells:
		var cur: Vector3i = queue[head]
		head += 1
		var headroom_ok: bool = (cur.y + 1 < GameConstants.WORLD_Y) and not world.is_solid(cur.x, cur.y + 1, cur.z)
		for d in CARD_DIRS:
			var nx: int = cur.x + d.x
			var nz: int = cur.z + d.z
			for dy in [0, -1, 1]:
				var ny: int = cur.y + dy
				if ny < 1 or ny >= GameConstants.SURFACE_Y:
					continue
				if dy == 1 and not headroom_ok:
					continue
				if dy == -1 and world.is_solid(nx, cur.y, nz):
					continue
				var nb: Vector3i = Vector3i(nx, ny, nz)
				if not _reach_cache.has(nb) and pathfinder.is_walkable(nb):
					_reach_cache[nb] = true
					queue.append(nb)
	return _reach_cache

func _is_adjacent_to_reachable(cell: Vector3i, reachable: Dictionary) -> bool:
	for d in CARD_DIRS:
		for dy in [0, -1, 1]:
			if reachable.has(Vector3i(cell.x + d.x, cell.y + dy, cell.z + d.z)):
				return true
	if reachable.has(Vector3i(cell.x, cell.y + 1, cell.z)):
		return true
	return false

func _is_protected_from_dig(cell: Vector3i) -> bool:
	if not GameConstants.in_bounds(cell):
		return true
	if cell.y >= GameConstants.SURFACE_Y:
		return true
	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS
	if absi(cell.x - q.x) <= 1 and cell.z >= ent.z - 1 and cell.z <= q.z - 2:
		return true
	var above: Vector3i = Vector3i(cell.x, cell.y + 1, cell.z)
	if GameConstants.in_bounds(above):
		if (pathfinder != null and pathfinder.is_walkable(above)) or (room_mgr != null and room_mgr.get_room_type_at(above) != GameConstants.RoomType.NONE):
			return true
	return false

func _prune_unreachable_dig_orders(reachable: Dictionary) -> void:
	if colony.dig_orders.is_empty():
		_dig_stall_timer = 0.0
		return
	var stale: Array[Vector3i] = []
	var any_reachable: bool = false
	for k in colony.dig_orders.keys():
		var c: Vector3i = k as Vector3i
		if not GameConstants.is_voxel_mineable(world.get_voxel_v(c)) or _is_protected_from_dig(c):
			stale.append(c)
		elif _is_adjacent_to_reachable(c, reachable):
			any_reachable = true
	if not stale.is_empty():
		colony.clear_orders_batch(stale)
	if not colony.dig_orders.is_empty() and not any_reachable:
		_dig_stall_timer += 0.85
		if _dig_stall_timer >= 1.5:
			_dig_stall_timer = 0.0
			var to_clear: Array[Vector3i] = []
			for k2 in colony.dig_orders.keys():
				to_clear.append(k2 as Vector3i)
			colony.clear_orders_batch(to_clear)
	else:
		_dig_stall_timer = 0.0

func _should_save_for_queen(counts: Dictionary, q_cost: Dictionary, at_room_limit: bool, near_size_limit: bool) -> bool:
	if colony.queen_level >= GameConstants.MAX_QUEEN_LEVEL or q_cost.is_empty():
		return false
	if int(counts.get("pop", 0)) < 5:
		return false
	if at_room_limit or near_size_limit:
		return true
	var target_pop: int = 8 if colony.queen_level == 1 else (12 + (colony.queen_level - 2) * 5)
	return int(counts.get("pop_reserved", 0)) >= target_pop

func _get_queen_cap_shortfall_rooms(q_cost: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for rk in q_cost.keys():
		var rks: String = str(rk)
		if float(colony.storage_caps.get(rks, 0)) < float(q_cost[rk]):
			var rt: int = GameConstants.RoomType.FOOD_STORAGE if (rks == "food" or rks == "meat") else GameConstants.RoomType.RESOURCE_DEPOT
			if not out.has(rt):
				out.append(rt)
	return out

func _keeps_queen_reserve(cost: Dictionary, q_cost: Dictionary) -> bool:
	for k in cost.keys():
		var ks: String = str(k)
		if q_cost.has(ks) and float(colony.resources.get(ks, 0.0)) - float(cost[k]) < float(q_cost[ks]):
			return false
	return true

func _needs_mining_for_queen(q_cost: Dictionary, cap_rooms: Array[int]) -> bool:
	if not cap_rooms.is_empty():
		return true
	for mk in ["soil", "stone", "resin"]:
		if q_cost.has(mk) and float(colony.resources.get(mk, 0.0)) < float(q_cost[mk]):
			return true
	return false

func _format_queen_savings_status(q_cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k in q_cost.keys():
		var ks: String = str(k)
		var cur_v: float = float(colony.resources.get(ks, 0.0))
		var req_v: float = float(q_cost[k])
		if cur_v < req_v:
			parts.append("%s %d/%d" % [str(GameConstants.RES_LABELS.get(ks, ks)), int(floorf(cur_v)), int(req_v)])
			if parts.size() >= 2:
				break
	if parts.is_empty():
		return "Upgrading Queen to Lv %d" % (colony.queen_level + 1)
	return "Saving for Queen Lv %d (%s)" % [colony.queen_level + 1, ", ".join(parts)]

func _step_progression(counts: Dictionary, q_cost: Dictionary, saving_for_queen: bool, at_room_limit: bool, near_size_limit: bool) -> String:
	var need_nursery: bool = int(counts["pop_reserved"]) >= int(counts["pop_cap"]) - 1

	if _try_upgrade_queen(saving_for_queen, at_room_limit, near_size_limit, q_cost):
		return "Upgraded Queen to Lv %d" % colony.queen_level
	if not saving_for_queen:
		var sk_name: String = _try_unlock_any_skill(need_nursery)
		if sk_name != "":
			return "Unlocked %s" % sk_name
		var promo_msg: String = _try_upgrade_caste_tier(need_nursery)
		if promo_msg != "":
			return promo_msg
	var brood_msg: String = _try_hatch_balanced_ant(saving_for_queen, q_cost)
	if brood_msg != "":
		return brood_msg
	return ""

func _step_construction(reachable: Dictionary, q_cost: Dictionary, saving_for_queen: bool) -> String:
	var room_msg: String = _try_place_needed_room(reachable, q_cost, saving_for_queen)
	var dig_msg: String = ""
	if room_msg == "" or colony.dig_orders.is_empty():
		dig_msg = _try_expand_excavation(reachable, q_cost, saving_for_queen)
	if room_msg != "":
		return room_msg
	if dig_msg != "":
		return dig_msg
	var build_msg: String = _try_place_voxel_build(reachable, saving_for_queen)
	if build_msg != "":
		return build_msg
	return ""

func _step_diplomacy(counts: Dictionary) -> String:
	if colony == null or colony.rival_mgr == null:
		return ""
	var rmgr: RivalColonyManager = colony.rival_mgr
	if rmgr.rivals.is_empty():
		return ""
	var ent: Vector3 = Vector3(float(GameConstants.ENTRANCE_POS.x) + 0.5, float(GameConstants.ENTRANCE_POS.y), float(GameConstants.ENTRANCE_POS.z) + 0.5)

	# Immediate raid defense overrides passive rally
	var near_raider: Dictionary = rmgr.find_nearest_hostile_ant(ent, 24.0)
	if not near_raider.is_empty():
		var nr_pos: Vector3 = near_raider["pos"] as Vector3
		colony.set_rally(pathfinder.world_to_cell(nr_pos))
		for ally_r in rmgr.rivals:
			if int(ally_r["stance"]) == GameConstants.DiplomaticStance.ALLY and float(ally_r.get("aid_cooldown", 0.0)) <= 0.0:
				rmgr.request_ally_aid(int(ally_r["id"]))
				break
		var foe_r: Dictionary = rmgr.get_rival_by_id(int(near_raider["rival_id"]))
		return "Defending vs %s raiders!" % str(foe_r.get("name", "Enemy"))

	_diplo_timer -= 0.85
	if _diplo_timer > 0.0:
		return ""
	_diplo_timer = 5.0

	var pop: int = int(counts.get("pop", 0))
	var soldiers: int = int(counts.get("soldiers", 0))
	var food: float = float(colony.resources.get("food", 0.0))

	# 1. Negotiate truce if losing/low food
	for r in rmgr.rivals:
		if int(r["stance"]) == GameConstants.DiplomaticStance.WAR and (food < 16.0 or soldiers < 2):
			if rmgr.offer_truce(int(r["id"])):
				total_actions += 1
				return "Signed truce with %s" % str(r["name"])

	# 2. Form alliances with friendly neighbors
	for r2 in rmgr.rivals:
		var st2: int = int(r2["stance"])
		if (st2 == GameConstants.DiplomaticStance.NEUTRAL or st2 == GameConstants.DiplomaticStance.TRUCE) and float(r2["relation"]) >= 48.0:
			if rmgr.form_alliance(int(r2["id"])):
				total_actions += 1
				return "Allied with %s" % str(r2["name"])

	# 3. Smart trading: swap surplus resource for needed resource
	var best_surplus: String = ""
	var best_surplus_r: float = 0.64
	var best_need: String = ""
	var best_need_r: float = 0.42
	for rk in GameConstants.RES_KEYS:
		var cap: float = maxf(1.0, float(colony.storage_caps.get(rk, 30)))
		var amt: float = float(colony.resources.get(rk, 0.0))
		var ratio: float = amt / cap
		if ratio > best_surplus_r and amt >= 18.0:
			best_surplus_r = ratio
			best_surplus = rk
		if ratio < best_need_r:
			best_need_r = ratio
			best_need = rk
	if best_surplus != "" and best_need != "" and best_surplus != best_need:
		var best_rid: int = -1
		var best_ret: int = 0
		var best_rname: String = ""
		for r3 in rmgr.rivals:
			if int(r3["stance"]) == GameConstants.DiplomaticStance.WAR:
				continue
			var ret: int = rmgr.compute_trade_return(int(r3["id"]), best_surplus, 12, best_need)
			if ret > best_ret:
				best_ret = ret
				best_rid = int(r3["id"])
				best_rname = str(r3["name"])
		if best_rid >= 0 and best_ret >= 6:
			var tr: Dictionary = rmgr.execute_trade(best_rid, best_surplus, 12, best_need)
			if bool(tr.get("ok", false)):
				total_actions += 1
				return "Traded with %s" % best_rname

	# 4. Counter-raid weakest enemy mound when strong
	if pop >= 18 and soldiers >= 4 and food >= 35.0:
		var weak_r: Dictionary = {}
		var low_hp: float = INF
		for r4 in rmgr.rivals:
			if int(r4["stance"]) == GameConstants.DiplomaticStance.WAR and float(r4["mound_hp"]) < low_hp:
				low_hp = float(r4["mound_hp"])
				weak_r = r4
		if not weak_r.is_empty():
			var mc: Vector3i = weak_r["mound_cell"] as Vector3i
			colony.set_rally(mc)
			return "Counter-raiding %s!" % str(weak_r["name"])

	return ""

func _step_tactics(counts: Dictionary) -> void:
	var pop: int = int(counts.get("pop", 0))
	var ent: Vector3 = Vector3(float(GameConstants.ENTRANCE_POS.x), float(GameConstants.ENTRANCE_POS.y), float(GameConstants.ENTRANCE_POS.z))
	if colony.rally_active:
		var rpos: Vector3 = Vector3(float(colony.rally_cell.x) + 0.5, float(colony.rally_cell.y), float(colony.rally_cell.z) + 0.5)
		var any_near: bool = false
		if pop >= 12:
			for p in colony.preys:
				if is_instance_valid(p) and not p.is_dead and p.position.distance_squared_to(rpos) <= 36.0:
					any_near = true
					break
		if not any_near:
			colony.clear_rally()
		return

	var combat_force: int = int(counts.get("soldiers", 0))
	for a in colony.ants:
		if is_instance_valid(a) and (a.caste == GameConstants.AntCaste.UTILITY or a.caste == GameConstants.AntCaste.APEX):
			var rt: String = str(GameConstants.get_race_caste_info(colony.race_id, a.caste).get("role_tag", ""))
			if rt == "combat" or rt == "hybrid":
				combat_force += 1
	if combat_force >= 5 and pop >= 16 and float(colony.resources.get("food", 0.0)) >= 35.0:
		var best_p: PreyCreature = null
		var best_d: float = 999999.0
		for p2 in colony.preys:
			if not is_instance_valid(p2) or p2.is_dead:
				continue
			var d_ent: float = p2.position.distance_to(ent)
			if d_ent > 34.0:
				continue
			var sc: float = d_ent - (8.0 if p2.hp < p2.max_hp else 0.0)
			if sc < best_d:
				best_d = sc
				best_p = p2
		if best_p != null:
			colony.set_rally(pathfinder.world_to_cell(best_p.position))

func _try_upgrade_queen(saving_for_queen: bool, at_room_limit: bool, near_size_limit: bool, q_cost: Dictionary) -> bool:
	if colony.queen_level >= GameConstants.MAX_QUEEN_LEVEL:
		return false
	if q_cost.is_empty() or not colony.can_afford(q_cost):
		return false
	var food_need: float = float(q_cost.get("food", 0))
	var food_cap: float = float(colony.storage_caps.get("food", 35))
	var food_ok: bool = saving_for_queen or at_room_limit or near_size_limit or float(colony.resources.get("food", 0.0)) >= food_need + 8.0 or food_cap < food_need + 8.0
	if food_ok and colony.upgrade_queen_level():
		total_actions += 1
		colony.auto_hatch_paused_by_ai = false
		return true
	return false

func _owns_room_for_skill(sid: String) -> bool:
	if sid.begins_with("room_nurs_"):
		return room_mgr.get_room_tile_count(GameConstants.RoomType.NURSERY) > 0
	if sid.begins_with("room_feed_"):
		return room_mgr.get_room_tile_count(GameConstants.RoomType.FUNGUS_GARDEN) > 0
	if sid.begins_with("room_stor_"):
		return (room_mgr.get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE) + room_mgr.get_room_tile_count(GameConstants.RoomType.RESOURCE_DEPOT)) > 0
	return true

func _try_unlock_any_skill(reserve_resin: bool) -> String:
	var min_resin: float = 5.0 if reserve_resin else 0.0
	for sid in COMBINED_SKILL_PRIORITY:
		var is_room: bool = sid.begins_with("room_")
		if is_room:
			if not _owns_room_for_skill(sid) or not colony.can_unlock_room_skill(sid):
				continue
			var r_cost: Dictionary = SkillTreeData.get_room_skill_cost(sid, colony.race_id)
			if float(colony.resources.get("food", 0.0)) - float(r_cost.get("food", 0)) < 16.0:
				continue
			if float(colony.resources.get("resin", 0.0)) - float(r_cost.get("resin", 0)) < min_resin:
				continue
			if colony.unlock_room_skill(sid):
				total_actions += 1
				return str(SkillTreeData.get_room_skill(sid).get("name", sid))
		else:
			if not colony.can_unlock_skill(sid):
				continue
			var cost: Dictionary = SkillTreeData.get_skill_cost(sid, colony.race_id)
			if float(colony.resources.get("food", 0.0)) - float(cost.get("food", 0)) < 16.0:
				continue
			if float(colony.resources.get("resin", 0.0)) - float(cost.get("resin", 0)) < min_resin:
				continue
			if colony.unlock_skill(sid):
				total_actions += 1
				return str(SkillTreeData.get_skill(sid).get("name", sid))
	return ""

func _try_upgrade_caste_tier(reserve_resin: bool) -> String:
	var min_resin: float = 5.0 if reserve_resin else 0.0
	var counts: Dictionary = colony.get_pop_counts()
	var caste_list: Array[int] = [GameConstants.AntCaste.WORKER, GameConstants.AntCaste.SPECIALIST, GameConstants.AntCaste.SOLDIER]
	if int(counts.get("unit_a", 0)) > 0:
		caste_list.append(GameConstants.AntCaste.UTILITY)
	if int(counts.get("unit_b", 0)) > 0:
		caste_list.append(GameConstants.AntCaste.APEX)
	for caste in caste_list:
		var cost: Dictionary = colony.get_tier_upgrade_cost(caste)
		if cost.is_empty() or not colony.can_afford(cost):
			continue
		if float(colony.resources.get("food", 0.0)) - float(cost.get("food", 0)) < 22.0:
			continue
		if float(colony.resources.get("resin", 0.0)) - float(cost.get("resin", 0)) < min_resin:
			continue
		if colony.upgrade_caste_tier(caste):
			total_actions += 1
			return "Promoted %ss to T%d" % [GameConstants.get_caste_role_name(caste, colony.race_id), colony.get_caste_tier(caste)]
	return ""

func _try_hatch_balanced_ant(saving_for_queen: bool, q_cost: Dictionary) -> String:
	var counts: Dictionary = colony.get_pop_counts()
	var pop_res: int = int(counts["pop_reserved"])
	if pop_res >= int(counts["pop_cap"]) or pop_res >= GameConstants.MAX_ANT_POPULATION:
		return ""
	if colony.brood_items.size() >= 4 or float(colony.resources.get("food", 0.0)) < 26.0:
		return ""
	var w: int = int(counts["workers"])
	var f: int = int(counts["farmers"])
	var s_res: int = int(counts["soldiers_reserved"])
	var s_cap: int = int(counts["soldier_cap"])
	var ua_res: int = int(counts.get("unit_a_reserved", 0))
	var ua_cap: int = int(counts.get("unit_a_cap", 0))
	var ub_res: int = int(counts.get("unit_b_reserved", 0))
	var ub_cap: int = int(counts.get("unit_b_cap", 0))
	var total: int = maxi(1, pop_res)
	var worker_floor: int = maxi(3, int(float(total) * 0.42))
	var farm_tiles: int = room_mgr.get_room_tile_count(GameConstants.RoomType.FUNGUS_GARDEN)
	var low_food_or_spec: bool = (float(colony.resources.get("food", 0.0)) / maxf(1.0, float(colony.storage_caps.get("food", 35)))) < 0.35
	var meat_low: bool = (float(colony.resources.get("meat", 0.0)) / maxf(1.0, float(colony.storage_caps.get("meat", 30)))) < 0.35
	var farmer_target: float = 0.36 if (low_food_or_spec and farm_tiles > 0) else 0.30
	var soldier_target: float = 0.28 if (meat_low and (colony.race_id == GameConstants.AntRace.VAMPIRE or colony.race_id == GameConstants.AntRace.RED or colony.race_id == GameConstants.AntRace.MUSHROOM)) else 0.22

	var want: int = GameConstants.AntCaste.WORKER
	if w < worker_floor:
		want = GameConstants.AntCaste.WORKER
	elif ub_res < ub_cap and float(colony.resources.get("food", 0.0)) >= 40.0:
		want = GameConstants.AntCaste.APEX
	elif ua_res < ua_cap and float(colony.resources.get("food", 0.0)) >= 30.0:
		want = GameConstants.AntCaste.UTILITY
	elif s_res < s_cap and float(s_res) / float(total) < soldier_target:
		want = GameConstants.AntCaste.SOLDIER
	elif float(f) / float(total) < farmer_target and float(colony.resources.get("resin", 0.0)) >= 3.0:
		want = GameConstants.AntCaste.SPECIALIST
	if saving_for_queen:
		if int(counts["pop"]) < 6 or w < 3:
			want = GameConstants.AntCaste.WORKER
		elif not _keeps_queen_reserve(colony.get_caste_cost(want), q_cost):
			return ""
	if colony.hatch_ant(want, true):
		total_actions += 1
		return "Laying %s Brood" % GameConstants.get_caste_role_name(want, colony.race_id)
	return ""

func _try_place_needed_room(reachable: Dictionary, q_cost: Dictionary, saving_for_queen: bool) -> String:
	var stats: Dictionary = room_mgr.get_stats_summary()
	var food_tiles: int = int(stats["food_tiles"])
	var depot_tiles: int = int(stats["depot_tiles"])
	var farm_tiles: int = int(stats["fungus_tiles"])
	var nursery_tiles: int = int(stats["nursery_tiles"])
	var barracks_tiles: int = int(stats["barracks_tiles"])
	var hall_a_tiles: int = int(stats.get("hall_a_tiles", 0))
	var hall_b_tiles: int = int(stats.get("hall_b_tiles", 0))
	var counts: Dictionary = colony.get_pop_counts()
	var pop: int = int(counts["pop"])
	var pop_res: int = int(counts["pop_reserved"])
	var pop_cap: int = int(counts["pop_cap"])
	var sold_res: int = int(counts["soldiers_reserved"])
	var sold_cap: int = int(counts["soldier_cap"])
	var want_nursery: int = maxi(1, colony.queen_level * 2 - 1)

	var f_ratio: float = float(colony.resources.get("food", 0.0)) / maxf(1.0, float(colony.storage_caps.get("food", 35)))
	var mat_high: bool = false
	var overflow_food: bool = (f_ratio >= 0.85 or float(colony.resources.get("meat", 0.0)) >= float(colony.storage_caps.get("meat", 30)) * 0.85)
	var overflow_mat: bool = false
	for mk in ["soil", "stone", "leaves", "resin"]:
		var mr: float = float(colony.resources.get(mk, 0.0)) / maxf(1.0, float(colony.storage_caps.get(mk, 20)))
		if mr >= 0.60:
			mat_high = true
		if mr >= 0.85:
			overflow_mat = true

	var cap_rooms: Array[int] = _get_queen_cap_shortfall_rooms(q_cost)
	var candidates: Array[int] = []
	for cr in cap_rooms:
		if not candidates.has(cr):
			candidates.append(cr)
	if (nursery_tiles == 0 or pop_res >= pop_cap - 1 or nursery_tiles < want_nursery) and not candidates.has(GameConstants.RoomType.NURSERY):
		candidates.append(GameConstants.RoomType.NURSERY)
	if (food_tiles < 3 or f_ratio >= 0.60 or overflow_food) and not candidates.has(GameConstants.RoomType.FOOD_STORAGE):
		candidates.append(GameConstants.RoomType.FOOD_STORAGE)
	if (depot_tiles < 2 or mat_high or overflow_mat) and not candidates.has(GameConstants.RoomType.RESOURCE_DEPOT):
		candidates.append(GameConstants.RoomType.RESOURCE_DEPOT)
	if (farm_tiles < maxi(3, pop / 4) or (colony.race_id == GameConstants.AntRace.VAMPIRE and colony.queen_level >= 2 and farm_tiles < maxi(2, pop / 5))) and not candidates.has(GameConstants.RoomType.FUNGUS_GARDEN):
		candidates.append(GameConstants.RoomType.FUNGUS_GARDEN)
	if ((barracks_tiles == 0 and pop >= 9) or (sold_res >= sold_cap and pop >= 10)) and not candidates.has(GameConstants.RoomType.BARRACKS):
		candidates.append(GameConstants.RoomType.BARRACKS)
	if ((hall_a_tiles == 0 and (pop >= 7 or colony.queen_level >= 2)) or (hall_a_tiles < 2 and pop >= 14)) and not candidates.has(GameConstants.RoomType.HALL_A):
		candidates.append(GameConstants.RoomType.HALL_A)
	if hall_b_tiles == 0 and pop >= 10 and colony.queen_level >= 2 and not candidates.has(GameConstants.RoomType.HALL_B):
		candidates.append(GameConstants.RoomType.HALL_B)

	if not saving_for_queen and float(colony.resources.get("soil", 0.0)) >= 12.0:
		var expand_cap: int = mini(colony.get_max_room_size(), 6 + colony.queen_level * 2)
		var pairs: Array = [
			[food_tiles, GameConstants.RoomType.FOOD_STORAGE],
			[depot_tiles, GameConstants.RoomType.RESOURCE_DEPOT],
			[farm_tiles, GameConstants.RoomType.FUNGUS_GARDEN],
			[nursery_tiles, GameConstants.RoomType.NURSERY],
		]
		pairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		for p in pairs:
			var rt: int = int(p[1])
			var limit_r: int = want_nursery if rt == GameConstants.RoomType.NURSERY else expand_cap
			if int(p[0]) < limit_r and not candidates.has(rt):
				candidates.append(rt)

	for rtype in candidates:
		var r_info: Dictionary = GameConstants.get_room_info_for_race(rtype, colony.race_id)
		var cost: Dictionary = AntRaceData.get_adjusted_cost(r_info.get("cost", {}) as Dictionary, colony.race_id)
		if saving_for_queen and not cap_rooms.has(rtype) and not _keeps_queen_reserve(cost, q_cost):
			continue
		if not colony.can_afford(cost):
			continue
		var cell: Vector3i = _find_best_room_cell(rtype, reachable)
		if cell.y < 0:
			continue
		if room_mgr.get_room_type_at(cell) != GameConstants.RoomType.NONE:
			continue
		if colony.place_room_order(cell, rtype, false):
			total_actions += 1
			return "Building %s" % GameConstants.get_room_name(rtype, colony.race_id)
	return ""

func _find_best_room_cell(rtype: int, reachable: Dictionary) -> Vector3i:
	var max_r: int = colony.get_max_rooms()
	var max_sz: int = colony.get_max_room_size()
	var existing: Array[Vector3i] = room_mgr.get_room_cells(rtype)
	var q: Vector3i = GameConstants.QUEEN_POS

	for ec in existing:
		for d in RoomManager.MERGE_DIRS:
			var cand: Vector3i = ec + d
			if not reachable.has(cand):
				continue
			if cand.y > q.y or cand.y < 1:
				continue
			if room_mgr.get_room_type_at(cand) != GameConstants.RoomType.NONE:
				continue
			if cand.x == q.x and cand.z >= q.z - 4 and cand.z <= q.z - 2 and cand.y == q.y:
				continue
			if room_mgr.can_place_room_with_limit(cand, rtype, max_r, max_sz):
				return cand

	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_d2: int = 999999
	for k in reachable.keys():
		var c: Vector3i = k as Vector3i
		if c.y > q.y or c.y < 1:
			continue
		if room_mgr.get_room_type_at(c) != GameConstants.RoomType.NONE:
			continue
		if c.x == q.x and c.z >= q.z - 4 and c.z <= q.z - 2 and c.y == q.y:
			continue
		if not room_mgr.can_place_room_with_limit(c, rtype, max_r, max_sz):
			continue
		var d2: int = (c.x - q.x) * (c.x - q.x) + (c.z - q.z) * (c.z - q.z) + (c.y - q.y) * (c.y - q.y) * 16
		if d2 < best_d2:
			best_d2 = d2
			best = c
	return best

func _try_expand_excavation(reachable: Dictionary, q_cost: Dictionary, saving_for_queen: bool) -> String:
	var cap_rooms: Array[int] = _get_queen_cap_shortfall_rooms(q_cost)
	if saving_for_queen and not _needs_mining_for_queen(q_cost, cap_rooms):
		return ""
	if colony.dig_orders.size() >= 10:
		return ""
	var q: Vector3i = GameConstants.QUEEN_POS

	var resin_target: float = minf(float(colony.storage_caps.get("resin", 20)) - 0.5, maxf(18.0, float(q_cost.get("resin", 0)) + 4.0))
	var has_halls: bool = (room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_A) + room_mgr.get_room_tile_count(GameConstants.RoomType.HALL_B)) > 0
	var base_stone: float = 20.0 if (colony.race_id == GameConstants.AntRace.BLACK or has_halls) else 16.0
	var stone_target: float = minf(float(colony.storage_caps.get("stone", 30)) - 0.5, maxf(base_stone, float(q_cost.get("stone", 0)) + 4.0))
	var need_resin: bool = float(colony.resources.get("resin", 0.0)) < resin_target
	var need_stone: bool = float(colony.resources.get("stone", 0.0)) < stone_target
	if need_resin or need_stone:
		var vein_digs: Array[Vector3i] = _find_nearby_vein_cells(reachable, need_resin, need_stone)
		if not vein_digs.is_empty():
			var added_v: int = colony.add_dig_orders_batch(vein_digs)
			if added_v > 0:
				total_actions += 1
				return "Mining Ore Veins"

	var blueprints: Array = [
		{"x0": q.x - 1, "x1": q.x + 1, "z0": q.z + 3, "z1": q.z + 5, "y": q.y, "name": "South Resin Hall"},
		{"x0": q.x - 7, "x1": q.x - 4, "z0": q.z - 2, "z1": q.z + 2, "y": q.y, "name": "West Wing"},
		{"x0": q.x + 4, "x1": q.x + 7, "z0": q.z - 2, "z1": q.z + 2, "y": q.y, "name": "East Wing"},
		{"x0": q.x - 6, "x1": q.x - 3, "z0": q.z + 3, "z1": q.z + 5, "y": q.y, "name": "Southwest Chamber"},
		{"x0": q.x + 3, "x1": q.x + 6, "z0": q.z + 3, "z1": q.z + 5, "y": q.y, "name": "Southeast Chamber"},
		{"x0": q.x - 6, "x1": q.x - 3, "z0": q.z - 4, "z1": q.z - 2, "y": q.y, "name": "Northwest Chamber"},
		{"x0": q.x + 3, "x1": q.x + 6, "z0": q.z - 4, "z1": q.z - 2, "y": q.y, "name": "Northeast Chamber"},
		{"x0": q.x - 10, "x1": q.x - 8, "z0": q.z - 2, "z1": q.z + 2, "y": q.y, "name": "Outer West Hall"},
		{"x0": q.x + 8, "x1": q.x + 10, "z0": q.z - 2, "z1": q.z + 2, "y": q.y, "name": "Outer East Hall"},
	]
	if _deep_stairs_dug:
		blueprints.append({"x0": q.x - 2, "x1": q.x + 2, "z0": q.z + 7, "z1": q.z + 9, "y": 2, "name": "Deep South Vein"})
		blueprints.append({"x0": q.x - 6, "x1": q.x - 3, "z0": q.z + 6, "z1": q.z + 8, "y": 2, "name": "Deep West Ore Hall"})
		blueprints.append({"x0": q.x + 3, "x1": q.x + 6, "z0": q.z + 6, "z1": q.z + 8, "y": 2, "name": "Deep East Ore Hall"})

	for bp in blueprints:
		var bpd: Dictionary = bp as Dictionary
		var by: int = int(bpd["y"])
		var cells: Array[Vector3i] = []
		var touches: bool = false
		for x in range(int(bpd["x0"]), int(bpd["x1"]) + 1):
			for z in range(int(bpd["z0"]), int(bpd["z1"]) + 1):
				var c: Vector3i = Vector3i(x, by, z)
				if not GameConstants.in_bounds(c) or colony.has_dig_order(c):
					continue
				if not GameConstants.is_voxel_mineable(world.get_voxel_v(c)):
					continue
				if _is_protected_from_dig(c):
					continue
				if _is_adjacent_to_reachable(c, reachable):
					touches = true
				cells.append(c)
		if touches and not cells.is_empty():
			cells.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
				var ta: int = 0 if _is_adjacent_to_reachable(a, reachable) else 1
				var tb: int = 0 if _is_adjacent_to_reachable(b, reachable) else 1
				return ta < tb
			)
			var batch: Array[Vector3i] = []
			for i in range(mini(6, cells.size())):
				batch.append(cells[i])
			var added_bp: int = colony.add_dig_orders_batch(batch)
			if added_bp > 0:
				total_actions += 1
				return "Digging %s" % str(bpd["name"])

	if colony.queen_level >= 2 and not _deep_stairs_dug and reachable.has(Vector3i(q.x, q.y, q.z + 3)):
		var stairs: Array[Vector3i] = []
		for sc_raw in GameConstants.compute_mine_cells(
			Vector3i(q.x, q.y, q.z + 4),
			Vector3i(q.x, q.y, q.z + 6),
			4,
			GameConstants.MinePattern.STAIRS
		):
			if not _is_protected_from_dig(sc_raw):
				stairs.append(sc_raw)
		var st_touches: bool = false
		for sc in stairs:
			if GameConstants.is_voxel_mineable(world.get_voxel_v(sc)) and _is_adjacent_to_reachable(sc, reachable):
				st_touches = true
				break
		if st_touches:
			_deep_stairs_dug = true
			var added_st: int = colony.add_dig_orders_batch(stairs)
			if added_st > 0:
				total_actions += 1
				return "Mining Deep Vein Stairs"

	var frontier: Array[Vector3i] = []
	var seen: Dictionary = {}
	for rk in reachable.keys():
		var rc: Vector3i = rk as Vector3i
		if rc.y != q.y and not (_deep_stairs_dug and rc.y == 2):
			continue
		for d in CARD_DIRS:
			var nc: Vector3i = Vector3i(rc.x + d.x, rc.y, rc.z + d.z)
			if seen.has(nc) or not GameConstants.in_bounds(nc) or colony.has_dig_order(nc):
				continue
			if GameConstants.is_voxel_mineable(world.get_voxel_v(nc)) and not _is_protected_from_dig(nc):
				seen[nc] = true
				frontier.append(nc)
				if frontier.size() >= 6:
					break
		if frontier.size() >= 6:
			break
	if not frontier.is_empty():
		var added_f: int = colony.add_dig_orders_batch(frontier)
		if added_f > 0:
			total_actions += 1
			return "Expanding Nest Frontier"
	return ""

func _find_nearby_vein_cells(reachable: Dictionary, need_resin: bool, need_stone: bool) -> Array[Vector3i]:
	var q: Vector3i = GameConstants.QUEEN_POS
	var out: Array[Vector3i] = []
	var seen: Dictionary = {}
	for rk in reachable.keys():
		var rc: Vector3i = rk as Vector3i
		if rc.y > q.y:
			continue
		for d in CARD_DIRS:
			var wall_c: Vector3i = rc + d
			if not GameConstants.in_bounds(wall_c) or not GameConstants.is_voxel_mineable(world.get_voxel_v(wall_c)) or _is_protected_from_dig(wall_c):
				continue
			var wt: int = world.get_voxel_v(wall_c)
			var is_ore: bool = (need_resin and wt == GameConstants.VoxelType.ORE_RESIN) or (need_stone and wt == GameConstants.VoxelType.STONE)
			if is_ore and not colony.has_dig_order(wall_c) and not seen.has(wall_c):
				seen[wall_c] = true
				out.append(wall_c)
				if out.size() >= 4:
					return out
			var behind_c: Vector3i = wall_c + d
			if GameConstants.in_bounds(behind_c) and not _is_protected_from_dig(behind_c):
				var bt: int = world.get_voxel_v(behind_c)
				var behind_ore: bool = (need_resin and bt == GameConstants.VoxelType.ORE_RESIN) or (need_stone and bt == GameConstants.VoxelType.STONE)
				if behind_ore and not colony.has_dig_order(wall_c) and not seen.has(wall_c):
					seen[wall_c] = true
					out.append(wall_c)
					if not colony.has_dig_order(behind_c) and not seen.has(behind_c):
						seen[behind_c] = true
						out.append(behind_c)
					if out.size() >= 4:
						return out
	return out

func _nudge_idle_workers_to_dig(saving_for_queen: bool, q_cost: Dictionary) -> void:
	if saving_for_queen and not _needs_mining_for_queen(q_cost, _get_queen_cap_shortfall_rooms(q_cost)):
		return
	if colony.dig_orders.is_empty() and colony.build_orders.is_empty():
		return
	if float(colony.resources.get("food", 0.0)) < 14.0:
		return
	var builder_total: int = 0
	var active_diggers: int = 0
	for a in colony.ants:
		if not is_instance_valid(a):
			continue
		var is_builder: bool = (a.caste == GameConstants.AntCaste.WORKER)
		if not is_builder and (a.caste == GameConstants.AntCaste.UTILITY or a.caste == GameConstants.AntCaste.APEX):
			is_builder = str(GameConstants.get_race_caste_info(colony.race_id, a.caste).get("role_tag", "")) == "build"
		if not is_builder:
			continue
		builder_total += 1
		if a.state == AntUnit.State.DIGGING or a.state == AntUnit.State.BUILDING or (a.state == AntUnit.State.MOVE_TO_TASK and (a.pending_task == "dig" or a.pending_task == "build")):
			active_diggers += 1
	var target_diggers: int = clampi(builder_total / 2 + 1, 3, 6)
	if active_diggers >= target_diggers:
		return
	var needed: int = target_diggers - active_diggers
	for a in colony.ants:
		if needed <= 0:
			break
		if not is_instance_valid(a):
			continue
		var is_builder2: bool = (a.caste == GameConstants.AntCaste.WORKER)
		if not is_builder2 and (a.caste == GameConstants.AntCaste.UTILITY or a.caste == GameConstants.AntCaste.APEX):
			is_builder2 = str(GameConstants.get_race_caste_info(colony.race_id, a.caste).get("role_tag", "")) == "build"
		if not is_builder2:
			continue
		if a.carrying_amount > 0.05 or a.hunger >= AntUnit.HUNGER_EAT_THRESHOLD:
			continue
		if a.state == AntUnit.State.MOVE_TO_TASK and (a.pending_task == "forage" or a.pending_task == "patrol"):
			a.state = AntUnit.State.IDLE
			a._think_timer = 0.0
			needed -= 1

func _try_place_voxel_build(reachable: Dictionary, saving_for_queen: bool) -> String:
	if saving_for_queen or colony.queen_level < 2:
		return ""
	if not colony.build_orders.is_empty():
		return ""
	if float(colony.resources.get("soil", 0.0)) < 45.0:
		return ""
	var q: Vector3i = GameConstants.QUEEN_POS
	for rk in reachable.keys():
		var c: Vector3i = rk as Vector3i
		if c.y != q.y:
			continue
		if room_mgr.get_room_type_at(c) != GameConstants.RoomType.NONE:
			continue
		if absi(c.x - q.x) <= 1 and c.z <= q.z - 2:
			continue
		if absi(c.x - q.x) == 3 and c.z == q.z:
			continue
		var solid_nb: int = 0
		var open_nb: int = 0
		for d in CARD_DIRS:
			var nb: Vector3i = c + d
			if world.is_solid_v(nb):
				solid_nb += 1
			elif pathfinder.is_walkable(nb):
				open_nb += 1
		if solid_nb >= 2 and open_nb >= 2:
			var vtype: int = GameConstants.VoxelType.BUILT_STONE if float(colony.resources.get("stone", 0.0)) >= 10.0 else GameConstants.VoxelType.BUILT_CLAY
			if colony.place_build_order(c, vtype):
				total_actions += 1
				return "Reinforcing Tunnel Wall"
	return ""
