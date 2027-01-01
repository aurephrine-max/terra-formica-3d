class_name AntUnit
extends Node3D

signal died(ant: AntUnit)

enum State {
	IDLE = 0,
	MOVE_TO_TASK = 1,
	DIGGING = 2,
	BUILDING = 3,
	FORAGING = 4,
	FEEDING_FUNGI = 5,
	HARVESTING_FUNGI = 6,
	HUNTING = 7,
	HAULING_DROP = 8,
	PATROL = 9,
	TENDING_BROOD = 10,
	EATING = 11,
	FIGHTING_RIVAL = 12,
}

const HUNGER_EAT_THRESHOLD: float = 75.0
const HUNGER_SLOW_THRESHOLD: float = 80.0
const HUNGER_STARVE_THRESHOLD: float = 98.0

var ant_id: int = 0
var race_id: int = GameConstants.AntRace.BLACK
var caste: int = GameConstants.AntCaste.WORKER
var tier: int = 1
var max_hp: float = 40.0
var hp: float = 40.0
var move_speed: float = 2.6
var attack_damage: float = 8.0
var carry_capacity: float = 6.0
var hunger: float = 0.0
var _hunger_rate: float = 1.35
var _meal_cost: float = 1.4
var _eat_progress: float = 0.0

var state: int = State.IDLE
var path: Array[Vector3i] = []
var path_idx: int = 0
var _wp_pos: Vector3 = Vector3.ZERO
var _wp_cell: Vector3i = Vector3i.ZERO
var _wp_valid: bool = false
var _waiting_for_path: bool = false
var _pending_path_req_id: int = -1
var _pending_refund: Dictionary = {}
var _sim_state: RefCounted = null

var carrying_key: String = ""
var carrying_amount: float = 0.0
var carrying_bonus_resin: float = 0.0
var carrying_bonus_meat: float = 0.0
var carrying_extras: Dictionary = {}
var _build_carry_key: String = ""

var target_cell: Vector3i = Vector3i(-1, -1, -1)
var stand_cell: Vector3i = Vector3i(-1, -1, -1)
var target_node_id: int = -1
var target_prey: PreyCreature = null
var target_brood_id: int = -1
var target_rival_ant_id: int = -1
var target_rival_mound_id: int = -1
var pending_task: String = ""
var _lane_offset: Vector2 = Vector2.ZERO

var colony: Node = null
var world: VoxelWorld = null
var pathfinder: PathFinder3D = null

# Cached race + tier stats (zero Dictionary lookups inside tick!)
var _dig_mult: float = 1.0
var _build_mult: float = 1.0
var _harvest_mult: float = 1.0
var _fungus_bonus: float = 1.0
var _lifesteal: float = 0.0
var _attack_cd: float = 1.05
var _prey_yield_mult: float = 1.0
var _gaster_glow: bool = false

# Visual parts (baked lightweight connected meshes!)
var visual_root: Node3D
var gaster_node: Node3D
var gaster_base_scale: Vector3 = Vector3.ONE
var gaster_mat: StandardMaterial3D
var tripod_a: MeshInstance3D
var tripod_b: MeshInstance3D
var antennae_node: MeshInstance3D
var carry_anchor: Node3D
var carry_mesh: MeshInstance3D
var _body_mi: MeshInstance3D
var _has_visual_root: bool = false
var _has_tripods: bool = false
var _has_antennae: bool = false
var _body_shadow_on: bool = true

# Ground-height cache (avoids recomputing floor Y every frame when stationary)
var _cached_ground_y: float = 0.0
var _ground_x: float = -9999.0
var _ground_z: float = -9999.0
var _ground_terrain_ver: int = -1
var _anim_frame_skip: int = 0
var _vis_slice: int = -999
var _vis_chunk_ver: int = -1
var _vis_cx: int = 999999
var _vis_cz: int = 999999

var _walk_phase: float = 0.0
var _antenna_phase: float = 0.0
var _action_timer: float = 0.0
var _think_timer: float = 0.0
var _stuck_timer: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _queen_bob: float = 0.0
var _vy: float = 0.0
var _current_pitch: float = 0.0

func setup(p_id: int, p_race: int, p_caste: int, p_colony: Node, p_world: VoxelWorld, p_pf: PathFinder3D, spawn_cell: Vector3i, p_tier: int = 1) -> void:
	ant_id = p_id
	race_id = p_race
	caste = p_caste
	var max_t: int = GameConstants.MAX_QUEEN_LEVEL if caste == GameConstants.AntCaste.QUEEN else GameConstants.MAX_CASTE_TIER
	tier = clampi(p_tier, 1, max_t)
	colony = p_colony
	world = p_world
	pathfinder = p_pf

	_recompute_stats(true)

	position = pathfinder.cell_to_world_pos(spawn_cell)
	_snap_to_ground(1.0)
	_last_pos = position
	_walk_phase = randf() * TAU
	_antenna_phase = randf() * TAU
	_think_timer = randf_range(0.1, 0.7)
	hunger = 0.0 if caste == GameConstants.AntCaste.QUEEN else randf_range(5.0, 35.0)
	# Deterministic personal lane offset (golden angle) so ants walk in natural streams instead of stacking
	if caste != GameConstants.AntCaste.QUEEN:
		var ang: float = float(ant_id) * 2.3999632
		var rad: float = 0.08 + float(ant_id % 5) * 0.025
		_lane_offset = Vector2(cos(ang) * rad, sin(ang) * rad)

	_rebuild_visual()
	_anim_frame_skip = ant_id % 2

func refresh_stats() -> void:
	_recompute_stats(false)

func _recompute_stats(full_heal: bool) -> void:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var t_info: Dictionary = GameConstants.get_caste_tier_info(caste, tier)
	var sb: Dictionary = colony.skill_bonuses if (colony != null and "skill_bonuses" in colony) else {}
	var rb: Dictionary = colony.room_skill_bonuses if (colony != null and "room_skill_bonuses" in colony) else {}
	var hb: Dictionary = colony.hall_bonuses if (colony != null and "hall_bonuses" in colony) else {}
	var w_bonus: float = float(sb.get("warrior_bonus_mult", 1.0)) if caste == GameConstants.AntCaste.SOLDIER else 1.0

	var hp_m: float = float(race.get("hp_mult", 1.0)) * float(t_info.get("hp", 1.0)) * float(sb.get("hp_mult", 1.0)) * float(rb.get("nurs_hp_mult", 1.0)) * float(hb.get("hp_mult", 1.0)) * w_bonus
	var spd_m: float = float(race.get("speed_mult", 1.0)) * float(t_info.get("spd", 1.0)) * float(sb.get("speed_mult", 1.0)) * float(rb.get("nurs_speed_mult", 1.0))
	var dmg_m: float = float(race.get("damage_mult", 1.0)) * float(t_info.get("dmg", 1.0)) * float(sb.get("dmg_mult", 1.0)) * float(hb.get("dmg_mult", 1.0)) * w_bonus
	var carry_m: float = float(race.get("carry_mult", 1.0)) * float(t_info.get("carry", 1.0)) * float(sb.get("carry_mult", 1.0)) * float(rb.get("stor_carry_mult", 1.0))

	var hb_db: float = float(hb.get("dig_build_mult", 1.0))
	_dig_mult = float(race.get("dig_mult", 1.0)) * float(t_info.get("dig", 1.0)) * float(sb.get("dig_mult", 1.0)) * hb_db
	_build_mult = float(race.get("build_mult", 1.0)) * float(t_info.get("build", 1.0)) * float(sb.get("build_mult", 1.0)) * hb_db
	_harvest_mult = float(race.get("harvest_mult", 1.0)) * float(t_info.get("harvest", 1.0)) * float(sb.get("harvest_mult", 1.0)) * float(hb.get("harvest_mult", 1.0))
	_fungus_bonus = float(t_info.get("fungus", 1.0))
	_lifesteal = float(race.get("lifesteal", 0.0)) + float(sb.get("bonus_lifesteal", 0.0)) + float(hb.get("bonus_lifesteal", 0.0))
	_attack_cd = 1.05 * float(sb.get("attack_cd_mult", 1.0))
	_prey_yield_mult = float(sb.get("prey_yield_mult", 1.0))
	_gaster_glow = bool(race.get("gaster_glow", false))

	var old_ratio: float = 1.0 if full_heal or max_hp <= 0.0 else clampf(hp / max_hp, 0.25, 1.0)
	var upkeep_m: float = float(race.get("upkeep_mult", 1.0)) * float(sb.get("hunger_mult", 1.0))
	var meal_m: float = upkeep_m * float(rb.get("stor_meal_mult", 1.0)) * float(rb.get("feed_meal_mult", 1.0))
	var tier_rate_m: float = 1.0 + float(tier - 1) * 0.14
	var tier_cost_m: float = 1.0 + float(tier - 1) * 0.18
	match caste:
		GameConstants.AntCaste.QUEEN:
			var q_hp_m: float = float(GameConstants.get_queen_level_info(tier).get("hp_mult", 1.0))
			max_hp = 240.0 * hp_m * q_hp_m
			move_speed = 0.50 * spd_m
			attack_damage = 4.0
			carry_capacity = 0.0
			_hunger_rate = 0.0
			_meal_cost = 0.0
		GameConstants.AntCaste.WORKER:
			max_hp = 38.0 * hp_m
			move_speed = 1.85 * spd_m
			attack_damage = 7.0 * dmg_m
			carry_capacity = 5.5 * carry_m
			_hunger_rate = 1.35 * tier_rate_m * upkeep_m
			_meal_cost = 1.4 * tier_cost_m * meal_m
		GameConstants.AntCaste.SPECIALIST:
			max_hp = 48.0 * hp_m
			move_speed = 2.05 * spd_m
			attack_damage = 11.0 * dmg_m
			carry_capacity = 8.0 * carry_m
			_hunger_rate = 1.50 * tier_rate_m * upkeep_m
			_meal_cost = 1.8 * tier_cost_m * meal_m
		GameConstants.AntCaste.SOLDIER:
			max_hp = 82.0 * hp_m
			move_speed = 1.80 * spd_m
			attack_damage = 17.5 * dmg_m
			carry_capacity = 4.5 * carry_m
			_hunger_rate = 1.80 * tier_rate_m * upkeep_m
			_meal_cost = 2.4 * tier_cost_m * meal_m
		GameConstants.AntCaste.UTILITY, GameConstants.AntCaste.APEX:
			var ci: Dictionary = GameConstants.get_race_caste_info(race_id, caste)
			max_hp = float(ci.get("hp_base", 60.0)) * hp_m
			move_speed = float(ci.get("spd_base", 2.0)) * spd_m
			attack_damage = float(ci.get("dmg_base", 12.0)) * dmg_m
			carry_capacity = float(ci.get("carry_base", 7.0)) * carry_m
			_dig_mult *= float(ci.get("dig_mult", 1.0))
			_build_mult *= float(ci.get("build_mult", 1.0))
			_harvest_mult *= float(ci.get("harvest_mult", 1.0))
			_lifesteal += float(ci.get("lifesteal_add", 0.0))
			_attack_cd *= float(ci.get("attack_cd_mult", 1.0))
			_prey_yield_mult *= float(ci.get("prey_yield_mult", 1.0))
			_hunger_rate = float(ci.get("hunger_rate", 1.65)) * tier_rate_m * upkeep_m
			_meal_cost = float(ci.get("meal_cost", 2.0)) * tier_cost_m * meal_m

	hp = max_hp if full_heal else max_hp * old_ratio

func get_hunger_speed_mult() -> float:
	if hunger < HUNGER_SLOW_THRESHOLD:
		return 1.0
	if hunger < HUNGER_STARVE_THRESHOLD:
		return 0.72
	return 0.48

func _rebuild_visual() -> void:
	if is_instance_valid(visual_root):
		visual_root.queue_free()
	var rig: Dictionary = AntMeshBuilder.build_ant_visual(race_id, caste, tier)
	visual_root = rig["root"] as Node3D
	gaster_node = rig["gaster"] as Node3D
	gaster_base_scale = rig["gaster_base_scale"] as Vector3
	gaster_mat = rig.get("gaster_mat") as StandardMaterial3D
	tripod_a = rig.get("tripod_a") as MeshInstance3D
	tripod_b = rig.get("tripod_b") as MeshInstance3D
	antennae_node = rig.get("antennae") as MeshInstance3D
	carry_anchor = rig["carry_anchor"] as Node3D
	carry_mesh = rig["carry_mesh"] as MeshInstance3D
	_body_mi = rig.get("body_mi") as MeshInstance3D
	_has_visual_root = is_instance_valid(visual_root)
	_has_tripods = is_instance_valid(tripod_a) and is_instance_valid(tripod_b)
	_has_antennae = is_instance_valid(antennae_node)
	_body_shadow_on = true
	add_child(visual_root)
	if carrying_amount > 0.05 and carrying_key != "":
		AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, carrying_key, true)
		_update_gaster_swell()
	elif _build_carry_key != "":
		AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, _build_carry_key, true)

func apply_tier(new_tier: int) -> void:
	var max_t: int = GameConstants.MAX_QUEEN_LEVEL if caste == GameConstants.AntCaste.QUEEN else GameConstants.MAX_CASTE_TIER
	var clamped: int = clampi(new_tier, 1, max_t)
	if clamped == tier:
		return
	tier = clamped
	_recompute_stats(false)
	_rebuild_visual()

func apply_queen_level(new_level: int) -> void:
	if caste != GameConstants.AntCaste.QUEEN:
		return
	apply_tier(new_level)

func get_grid_cell() -> Vector3i:
	return pathfinder.world_to_cell(position)

func set_carry(res_key: String, amt: float) -> void:
	_build_carry_key = ""
	carrying_key = res_key
	carrying_amount = amt
	var has_item: bool = (amt > 0.05 and res_key != "")
	AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, res_key, has_item)
	_update_gaster_swell()

func set_build_carry_visual(res_key: String) -> void:
	_build_carry_key = res_key
	AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, res_key, res_key != "")

func clear_build_carry_visual() -> void:
	if _build_carry_key != "":
		_build_carry_key = ""
		if carrying_amount <= 0.05:
			AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, "", false)

func clear_carry() -> void:
	carrying_key = ""
	carrying_amount = 0.0
	carrying_bonus_resin = 0.0
	carrying_bonus_meat = 0.0
	carrying_extras.clear()
	_build_carry_key = ""
	AntMeshBuilder.set_carry_visual(carry_anchor, carry_mesh, "", false)
	_update_gaster_swell()

func _update_gaster_swell() -> void:
	if not _gaster_glow or not is_instance_valid(gaster_node):
		return
	var fill: float = clampf(carrying_amount / maxf(1.0, carry_capacity), 0.0, 1.0)
	if carrying_key != "food":
		fill *= 0.25
	var swell: float = 1.0 + fill * 0.42
	gaster_node.scale = gaster_base_scale * Vector3(swell, swell, swell * 0.96)
	if is_instance_valid(gaster_mat):
		gaster_mat.emission_energy_multiplier = 0.18 + fill * 0.42

func take_damage(amount: float) -> void:
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		died.emit(self)

func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)

func _get_ground_y(wx: float, wz: float, ref_y: int) -> float:
	var tver: int = world.terrain_version if world != null else 0
	if tver == _ground_terrain_ver and absf(wx - _ground_x) < 0.10 and absf(wz - _ground_z) < 0.10:
		return _cached_ground_y
	var gy: float = float(ref_y)
	if colony != null:
		gy = colony.get_ground_y_at(wx, wz, ref_y)
	elif world != null:
		gy = world.get_exact_floor_y(wx, wz, ref_y)
	_ground_x = wx
	_ground_z = wz
	_ground_terrain_ver = tver
	_cached_ground_y = gy
	return gy

func _snap_to_ground(delta: float) -> void:
	var ref_y: int = int(floorf(position.y + 0.6))
	var gy: float = _get_ground_y(position.x, position.z, ref_y)
	var dy: float = gy - position.y
	if dy < -0.025:
		_vy += 18.0 * delta
		position.y = maxf(gy, position.y - _vy * delta)
		if position.y <= gy + 0.005:
			position.y = gy
			_vy = 0.0
	elif dy > 0.005:
		_vy = 0.0
		position.y = minf(gy, position.y + maxf(dy * 14.0, 3.8) * delta)
	else:
		_vy = 0.0
		position.y = gy

func ensure_not_entombed() -> void:
	var c: Vector3i = get_grid_cell()
	if world.is_solid_v(c):
		var esc: Vector3i = pathfinder.find_nearest_walkable(c, 3)
		if esc.y >= 0:
			position = pathfinder.cell_to_world_pos(esc)
			_snap_to_ground(1.0)
			path.clear()

func set_pending_refund(refund: Dictionary) -> void:
	_pending_refund = refund.duplicate()

func command_move_to(goal_cell: Vector3i, next_state: int, allow_async: bool = true) -> bool:
	_waiting_for_path = false
	_pending_path_req_id = -1
	_pending_refund.clear()
	var my_cell: Vector3i = get_grid_cell()
	var cached: Dictionary = pathfinder.try_get_cached_path(my_cell, goal_cell)
	if bool(cached["hit"]):
		if not bool(cached["valid"]):
			return false
		path = cached["path"] as Array[Vector3i]
		path_idx = 0
		_wp_valid = false
		state = State.MOVE_TO_TASK
		pending_task = _state_to_key(next_state)
		return true
	if allow_async and pathfinder.async_enabled and colony != null:
		var req_id: int = pathfinder.request_path_async(my_cell, goal_cell, 1000)
		if req_id >= 0:
			_waiting_for_path = true
			_pending_path_req_id = req_id
			path.clear()
			path_idx = 0
			_wp_valid = false
			state = State.MOVE_TO_TASK
			pending_task = _state_to_key(next_state)
			colony.register_pending_path(req_id, self)
			return true
		return false
	var p: Array[Vector3i] = pathfinder.find_path(my_cell, goal_cell)
	if p.is_empty():
		return false
	path = p
	path_idx = 0
	_wp_valid = false
	state = State.MOVE_TO_TASK
	pending_task = _state_to_key(next_state)
	return true

func on_async_path_ready(req_id: int, p: Array[Vector3i]) -> void:
	if not _waiting_for_path or req_id != _pending_path_req_id or state != State.MOVE_TO_TASK:
		return
	_waiting_for_path = false
	_pending_path_req_id = -1
	if p.is_empty():
		if not _pending_refund.is_empty():
			if colony != null:
				for rk in _pending_refund.keys():
					colony.deposit_resource(str(rk), float(_pending_refund[rk]))
			clear_carry()
			_pending_refund.clear()
		if pending_task == "drop":
			_finish_drop()
		else:
			if pending_task == "dig" or pending_task == "build":
				clear_build_carry_visual()
				if colony != null:
					colony.mark_order_failed(target_cell)
			state = State.IDLE
			_think_timer = 0.25
		return
	_pending_refund.clear()
	path = p
	path_idx = 0
	_wp_valid = false

func _state_to_key(s: int) -> String:
	match s:
		State.DIGGING: return "dig"
		State.BUILDING: return "build"
		State.FORAGING: return "forage"
		State.FEEDING_FUNGI: return "feed_fungi"
		State.HARVESTING_FUNGI: return "harvest_fungi"
		State.HUNTING: return "hunt"
		State.HAULING_DROP: return "drop"
		State.PATROL: return "patrol"
		State.TENDING_BROOD: return "tend_brood"
		State.EATING: return "eat"
		State.FIGHTING_RIVAL: return "fight_rival"
		_: return "idle"

func _key_to_state(k: String) -> int:
	match k:
		"dig": return State.DIGGING
		"build": return State.BUILDING
		"forage": return State.FORAGING
		"feed_fungi": return State.FEEDING_FUNGI
		"harvest_fungi": return State.HARVESTING_FUNGI
		"hunt": return State.HUNTING
		"drop": return State.HAULING_DROP
		"patrol": return State.PATROL
		"tend_brood": return State.TENDING_BROOD
		"eat": return State.EATING
		"fight_rival": return State.FIGHTING_RIVAL
		_: return State.IDLE

func tick(delta: float, p_speed_mult: float = 1.0, p_slice_y: int = -1, p_cam_pos: Vector3 = Vector3.ZERO) -> void:
	var eff_slice: int = p_slice_y if p_slice_y >= 0 else (int(colony.current_slice_y) if colony != null else GameConstants.WORLD_Y - 1)
	var cver: int = world.active_chunks_version if world != null else 0
	var pcx: int = int(floorf(position.x * 0.125))
	var pcz: int = int(floorf(position.z * 0.125))

	# Queen gently breathes on her royal pedestal (grounded!)
	if caste == GameConstants.AntCaste.QUEEN:
		if _vy != 0.0 or (world != null and world.terrain_version != _ground_terrain_ver) or absf(position.x - _ground_x) >= 0.04 or absf(position.z - _ground_z) >= 0.04 or absf(position.y - _cached_ground_y) >= 0.01:
			_snap_to_ground(delta)
		if eff_slice != _vis_slice or cver != _vis_chunk_ver or pcx != _vis_cx or pcz != _vis_cz:
			update_visibility(eff_slice, world)
		if visible:
			_queen_bob += delta * 1.8
			rotation.y = sin(_queen_bob * 0.35) * 0.16
			if _has_antennae:
				antennae_node.rotation.x = sin(_queen_bob * 2.1) * 0.12
		return

	if _action_timer > 0.0:
		_action_timer -= delta

	# Hunger accumulates for non-Queen ants based on caste, tier, race & activity
	if state != State.EATING:
		var act_mult: float = 1.0
		if state == State.DIGGING or state == State.BUILDING or state == State.HUNTING or state == State.FORAGING:
			act_mult = 1.15
		elif state == State.IDLE or state == State.PATROL:
			act_mult = 0.65
		hunger = minf(100.0, hunger + delta * _hunger_rate * act_mult)

	# Surplus-only starvation drain prevents colony wipe soft-locks
	if hunger >= HUNGER_STARVE_THRESHOLD and colony != null and colony.ants.size() > 5:
		take_damage(delta * 0.55)
		if hp <= 0.0:
			return

	# Critically hungry ants break off non-hauling work to go eat when food is available
	if hunger >= 95.0 and carrying_amount <= 0.05 and (state == State.DIGGING or state == State.BUILDING or state == State.PATROL):
		if colony != null and colony.can_ant_eat(self):
			clear_build_carry_visual()
			state = State.IDLE
			_think_timer = 0.05

	var speed_eff: float = move_speed * p_speed_mult * get_hunger_speed_mult()
	var is_moving: bool = (state == State.MOVE_TO_TASK)

	match state:
		State.IDLE:
			_think_timer -= delta
			if _think_timer <= 0.0:
				if carrying_amount > 0.05:
					_think_timer = 0.25
					_start_drop_trip()
				elif colony != null:
					var assigned: bool = colony.try_assign_task_to_ant(self)
					_think_timer = randf_range(0.32, 0.72) if assigned else randf_range(0.08, 0.22)

		State.MOVE_TO_TASK:
			_tick_move(delta, speed_eff)

		State.DIGGING:
			_tick_digging(delta)

		State.BUILDING:
			_tick_building(delta)

		State.FORAGING:
			_tick_foraging(delta)

		State.FEEDING_FUNGI:
			_tick_feed_fungi(delta)

		State.HARVESTING_FUNGI:
			_tick_harvest_fungi(delta)

		State.TENDING_BROOD:
			_tick_tend_brood(delta)

		State.EATING:
			_tick_eating(delta)

		State.HUNTING:
			_tick_hunting(delta, speed_eff)

		State.FIGHTING_RIVAL:
			_tick_fighting_rival(delta, speed_eff)

		State.HAULING_DROP:
			_finish_drop()

		State.PATROL:
			_think_timer -= delta
			if _think_timer <= 0.0:
				state = State.IDLE
				_think_timer = randf_range(0.45, 1.0)

	if not is_moving:
		if _vy != 0.0 or (world != null and world.terrain_version != _ground_terrain_ver) or absf(position.x - _ground_x) >= 0.04 or absf(position.z - _ground_z) >= 0.04 or absf(position.y - _cached_ground_y) >= 0.01:
			_snap_to_ground(delta)

	var cur_cx: int = int(floorf(position.x * 0.125))
	var cur_cz: int = int(floorf(position.z * 0.125))
	if eff_slice != _vis_slice or cver != _vis_chunk_ver or cur_cx != _vis_cx or cur_cz != _vis_cz:
		update_visibility(eff_slice, world)

	# Skip ALL visual animations for hidden / culled ants!
	if not visible:
		return

	if not is_moving and absf(_current_pitch) > 0.005:
		_current_pitch = lerpf(_current_pitch, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		if _has_visual_root:
			visual_root.rotation.x = _current_pitch

	# Distance LOD: disable far shadows & throttle/skip antenna wiggle
	var cam_d2: float = position.distance_squared_to(p_cam_pos) if p_cam_pos != Vector3.ZERO else 0.0
	if _body_mi != null:
		var want_sh: bool = (cam_d2 <= 784.0)
		if want_sh != _body_shadow_on:
			_body_shadow_on = want_sh
			_body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if cam_d2 > 1024.0:
		return
	var far_lod: bool = (cam_d2 > 324.0)
	_anim_frame_skip = (_anim_frame_skip + 1) & 1
	if not far_lod or _anim_frame_skip == 0:
		_antenna_phase += delta * (8.4 if far_lod else 4.2)
		if _has_antennae:
			antennae_node.rotation.x = sin(_antenna_phase) * 0.14

func _tick_move(delta: float, speed_eff: float) -> void:
	if _waiting_for_path:
		_snap_to_ground(delta)
		return
	if pending_task == "hunt" and target_prey != null and is_instance_valid(target_prey):
		var d_prey: float = position.distance_to(target_prey.position)
		if d_prey < 1.15:
			path.clear()
			state = State.HUNTING
			return

	if path_idx >= path.size():
		_wp_valid = false
		state = _key_to_state(pending_task)
		_action_timer = 0.0
		return

	if not _wp_valid:
		_wp_cell = path[path_idx]
		var base_wp: Vector3 = pathfinder.cell_to_world_pos(_wp_cell)
		if caste != GameConstants.AntCaste.QUEEN and path_idx < path.size() - 1:
			base_wp.x = clampf(base_wp.x + _lane_offset.x, float(_wp_cell.x) + 0.22, float(_wp_cell.x) + 0.78)
			base_wp.z = clampf(base_wp.z + _lane_offset.y, float(_wp_cell.z) + 0.22, float(_wp_cell.z) + 0.78)
		_wp_pos = base_wp
		_wp_valid = true

	var hx: float = _wp_pos.x - position.x
	var hz: float = _wp_pos.z - position.z
	var h_dist2: float = hx * hx + hz * hz

	if h_dist2 < 0.0256:
		path_idx += 1
		_wp_valid = false
		if path_idx >= path.size():
			position.x = _wp_pos.x
			position.z = _wp_pos.z
			_snap_to_ground(delta)
			state = _key_to_state(pending_task)
			_action_timer = 0.0
		return

	var h_dist: float = sqrt(h_dist2)
	var inv_d: float = 1.0 / h_dist
	var dir_x: float = hx * inv_d
	var dir_z: float = hz * inv_d
	var move_len: float = minf(speed_eff * delta, h_dist)
	var prev_y: float = position.y
	position.x += dir_x * move_len
	position.z += dir_z * move_len

	# Ground-lock strictly to the exact polygon floor beneath the ant (handles ramps & dy=+-1 steps smoothly!)
	var ref_y: int = maxi(_wp_cell.y, int(floorf(position.y + 0.6)))
	var gy: float = _get_ground_y(position.x, position.z, ref_y)
	var climb_dy: float = gy - position.y
	if climb_dy < -0.025:
		_vy += 18.0 * delta
		position.y = maxf(gy, position.y - _vy * delta)
		if position.y <= gy + 0.005:
			position.y = gy
			_vy = 0.0
	elif climb_dy > 0.005:
		_vy = 0.0
		position.y = minf(gy, position.y + maxf(climb_dy * 12.0, speed_eff * 1.45) * delta)
	else:
		_vy = 0.0
		position.y = gy

	# Tilt body smoothly along slopes/steps (-Z is forward so positive X rotation tilts nose up!)
	var actual_dy: float = position.y - prev_y
	var target_pitch: float = clampf(atan2(actual_dy, maxf(0.02, move_len)), -0.60, 0.60)
	_current_pitch = lerpf(_current_pitch, target_pitch, clampf(delta * 10.0, 0.0, 1.0))
	if _has_visual_root:
		visual_root.rotation.x = _current_pitch

	var yaw: float = atan2(-dir_x, -dir_z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(delta * 11.0, 0.0, 1.0))

	_animate_legs(delta, speed_eff)

	_stuck_timer += delta
	if _stuck_timer > 1.8:
		if position.distance_to(_last_pos) < 0.14:
			path.clear()
			clear_build_carry_visual()
			state = State.IDLE
			_think_timer = 0.35
		_last_pos = position
		_stuck_timer = 0.0

func _animate_legs(delta: float, spd: float) -> void:
	if not visible or not _has_tripods:
		return
	if not _body_shadow_on and _anim_frame_skip != 0:
		return
	_walk_phase += delta * (11.0 + spd * 3.2)
	var s: float = sin(_walk_phase)
	var lift: float = maxf(0.0, cos(_walk_phase)) * 0.032
	var lift_b: float = maxf(0.0, -cos(_walk_phase)) * 0.032
	tripod_a.rotation.y = s * 0.09
	tripod_a.position.y = lift
	tripod_b.rotation.y = -s * 0.09
	tripod_b.position.y = lift_b

func _tick_digging(delta: float) -> void:
	if colony == null or not colony.has_dig_order(target_cell):
		state = State.IDLE
		return
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.6, 1.4)
	var done: bool = colony.progress_dig_order(target_cell, delta * 0.55 * _dig_mult * get_hunger_speed_mult(), position, self)
	if done:
		if carrying_amount > 0.05:
			_start_drop_trip()
		else:
			state = State.IDLE
			_think_timer = randf_range(0.12, 0.28)

func _tick_building(delta: float) -> void:
	if colony == null or not colony.has_build_order(target_cell):
		clear_build_carry_visual()
		state = State.IDLE
		return
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.5, 1.2)
	var done: bool = colony.progress_build_order(target_cell, delta * 0.60 * _build_mult * get_hunger_speed_mult(), position)
	if done:
		clear_build_carry_visual()
		state = State.IDLE
		_think_timer = randf_range(0.12, 0.28)

func _tick_foraging(delta: float) -> void:
	if colony == null:
		state = State.IDLE
		return
	_animate_legs(delta * 0.5, 1.2)
	if _action_timer > 0.0:
		return
	_action_timer = 1.10
	var res: Dictionary = colony.harvest_surface_node(target_node_id, carry_capacity * _harvest_mult * 0.45)
	if res.is_empty():
		if carrying_amount > 0.05:
			_start_drop_trip()
		else:
			state = State.IDLE
		return
	var rkey: String = str(res.get("res_key", "food"))
	var amt: float = float(res.get("amount", 0.0))
	set_carry(rkey, carrying_amount + amt)
	if carrying_amount >= carry_capacity * 0.9 or amt <= 0.1:
		_start_drop_trip()

func _tick_feed_fungi(delta: float) -> void:
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.5, 1.0)
	if _action_timer > 0.0:
		return
	_action_timer = 0.95
	if colony != null:
		var amt: float = carrying_amount if carrying_amount > 0.1 else 3.0
		colony.complete_feed_fungi(target_cell, maxf(2.5, amt * _fungus_bonus), position)
	clear_carry()
	state = State.IDLE
	_think_timer = 0.25

func _tick_harvest_fungi(delta: float) -> void:
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.5, 1.0)
	if _action_timer > 0.0:
		return
	_action_timer = 0.95
	if colony != null:
		var gained: Dictionary = colony.complete_harvest_specialty(target_cell, race_id, position, _fungus_bonus)
		var f: float = float(gained.get("food", 0.0))
		var r: float = float(gained.get("resin", 0.0))
		var m: float = float(gained.get("meat", 0.0))
		if f + r + m > 0.05:
			carrying_bonus_resin += r
			carrying_bonus_meat += m
			if f > 0.05:
				set_carry("food", f)
			elif m > 0.05:
				carrying_bonus_meat -= m
				set_carry("meat", m)
			else:
				carrying_bonus_resin -= r
				set_carry("resin", r)
			_start_drop_trip()
			return
	state = State.IDLE
	_think_timer = 0.25

func _tick_tend_brood(delta: float) -> void:
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.5, 1.0)
	if _action_timer > 0.0:
		return
	_action_timer = 0.90
	var food_gained: float = 0.0
	if colony != null:
		food_gained = colony.complete_tend_brood(target_brood_id, position, _fungus_bonus)
	clear_carry()
	target_brood_id = -1
	if food_gained > 0.05:
		set_carry("food", food_gained)
		_start_drop_trip()
		return
	state = State.IDLE
	_think_timer = 0.25

func _tick_eating(delta: float) -> void:
	_face_cell(target_cell, delta)
	_animate_legs(delta * 0.35, 0.8)
	_eat_progress += delta
	if _eat_progress >= 1.6:
		_eat_progress = 0.0
		if colony != null:
			colony.complete_ant_eat(self, position)
		state = State.IDLE
		_think_timer = 0.25

func _tick_hunting(delta: float, speed_eff: float) -> void:
	if target_prey == null or not is_instance_valid(target_prey) or target_prey.is_depleted():
		target_prey = null
		state = State.IDLE
		return

	var d: float = position.distance_to(target_prey.position)
	var dy_prey: float = absf(position.y - target_prey.position.y)
	# If prey is on a different floor elevation, re-path cleanly instead of walking horizontally through air!
	if dy_prey > 1.15:
		var pcell: Vector3i = pathfinder.world_to_cell(target_prey.position)
		if not command_move_to(pcell, State.HUNTING):
			target_prey = null
			state = State.IDLE
		return

	var reach: float = target_prey.harvest_reach
	if target_prey.is_dead:
		if d > reach:
			var mv: Vector3 = (target_prey.position - position)
			mv.y = 0.0
			position += mv.normalized() * speed_eff * delta
			_snap_to_ground(delta)
			rotation.y = lerp_angle(rotation.y, atan2(-mv.x, -mv.z), clampf(delta * 8.0, 0.0, 1.0))
			_animate_legs(delta, speed_eff)
			return
		# Harvest prey carcass meat
		var res: Dictionary = target_prey.harvest_meat(carry_capacity)
		var f: float = float(res.get("food", 0.0)) * _prey_yield_mult
		var m: float = float(res.get("meat", 0.0)) * _prey_yield_mult
		var r: float = float(res.get("resin", 0.0))
		if f > 0.0:
			var can_eat: bool = bool(AntRaceData.get_race(race_id).get("can_eat_prey", true))
			carrying_bonus_resin += r
			if can_eat:
				carrying_bonus_meat += m
				set_carry("food", f)
			else:
				set_carry("meat", f)
			_start_drop_trip()
		else:
			target_prey = null
			state = State.IDLE
		return

	# Alive: pursue and strike
	if d > reach:
		var mv2: Vector3 = (target_prey.position - position)
		mv2.y = 0.0
		position += mv2.normalized() * speed_eff * delta
		_snap_to_ground(delta)
		rotation.y = lerp_angle(rotation.y, atan2(-mv2.x, -mv2.z), clampf(delta * 10.0, 0.0, 1.0))
		_animate_legs(delta, speed_eff)
		return

	# Strike!
	var face: Vector3 = target_prey.position - position
	if face.length_squared() > 0.001:
		rotation.y = atan2(-face.x, -face.z)
	if _action_timer > 0.0:
		return
	_action_timer = _attack_cd

	var dmg: float = attack_damage
	if colony != null:
		dmg *= colony.get_combat_damage_mult(race_id, target_prey.position)

	var killed: bool = target_prey.take_damage(dmg, self)
	if _lifesteal > 0.0:
		heal(dmg * _lifesteal)
	if colony != null:
		colony.spawn_fx(target_prey.position + Vector3(0.0, 0.25, 0.0), Color(0.95, 0.22, 0.24), 1)
	if killed:
		_action_timer = 0.25

func _tick_fighting_rival(delta: float, speed_eff: float) -> void:
	if colony == null or colony.rival_mgr == null:
		target_rival_ant_id = -1
		target_rival_mound_id = -1
		state = State.IDLE
		return
	var rmgr: RivalColonyManager = colony.rival_mgr
	if target_rival_ant_id >= 0:
		var ra: Dictionary = rmgr.get_rival_ant_by_id(target_rival_ant_id)
		if ra.is_empty():
			target_rival_ant_id = -1
			state = State.IDLE
			return
		var rinfo: Dictionary = rmgr.get_rival_by_id(int(ra["rival_id"]))
		if rinfo.is_empty() or int(rinfo["stance"]) != GameConstants.DiplomaticStance.WAR:
			target_rival_ant_id = -1
			state = State.IDLE
			return
		var rpos: Vector3 = ra["pos"] as Vector3
		var d: float = position.distance_to(rpos)
		if absf(position.y - rpos.y) > 1.3:
			var rcell: Vector3i = pathfinder.world_to_cell(rpos)
			if not command_move_to(rcell, State.FIGHTING_RIVAL):
				target_rival_ant_id = -1
				state = State.IDLE
			return
		if d > 1.15:
			var mv: Vector3 = rpos - position
			mv.y = 0.0
			position += mv.normalized() * speed_eff * delta
			_snap_to_ground(delta)
			rotation.y = lerp_angle(rotation.y, atan2(-mv.x, -mv.z), clampf(delta * 10.0, 0.0, 1.0))
			_animate_legs(delta, speed_eff)
			return
		var face_r: Vector3 = rpos - position
		if face_r.length_squared() > 0.001:
			rotation.y = atan2(-face_r.x, -face_r.z)
		if _action_timer > 0.0:
			return
		_action_timer = _attack_cd
		var dmg: float = attack_damage * colony.get_combat_damage_mult(race_id, rpos)
		var killed: bool = rmgr.damage_rival_ant(ra, dmg, position)
		if _lifesteal > 0.0:
			heal(dmg * _lifesteal)
		colony.spawn_fx(rpos + Vector3(0.0, 0.25, 0.0), Color(0.95, 0.22, 0.24), 1)
		if killed:
			target_rival_ant_id = -1
			state = State.IDLE
			_action_timer = 0.25
		return

	if target_rival_mound_id >= 0:
		var rm: Dictionary = rmgr.get_rival_by_id(target_rival_mound_id)
		if rm.is_empty() or int(rm["stance"]) != GameConstants.DiplomaticStance.WAR:
			target_rival_mound_id = -1
			state = State.IDLE
			return
		var mc: Vector3i = rm["mound_cell"] as Vector3i
		var mpos: Vector3 = Vector3(float(mc.x) + 0.5, float(mc.y), float(mc.z) + 0.5)
		var dm: float = Vector2(mpos.x - position.x, mpos.z - position.z).length()
		if dm > 2.8:
			var mvm: Vector3 = mpos - position
			mvm.y = 0.0
			position += mvm.normalized() * speed_eff * delta
			_snap_to_ground(delta)
			rotation.y = lerp_angle(rotation.y, atan2(-mvm.x, -mvm.z), clampf(delta * 10.0, 0.0, 1.0))
			_animate_legs(delta, speed_eff)
			return
		if _action_timer > 0.0:
			return
		_action_timer = _attack_cd
		var sdmg: float = attack_damage * 0.9 * colony.get_combat_damage_mult(race_id, mpos)
		var won: bool = rmgr.damage_rival_mound(target_rival_mound_id, sdmg)
		colony.spawn_fx(mpos + Vector3(0.0, 0.65, 0.0), Color(0.98, 0.56, 0.18), 1)
		if won:
			target_rival_mound_id = -1
			state = State.IDLE
		return

	state = State.IDLE

func _start_drop_trip() -> void:
	if colony == null:
		_finish_drop()
		return
	var rkey: String = carrying_key if carrying_key != "" else "food"
	var drop_cell: Vector3i = colony.get_drop_cell(rkey, position)
	target_cell = drop_cell
	if not command_move_to(drop_cell, State.HAULING_DROP):
		_finish_drop()

func _finish_drop() -> void:
	if colony != null and carrying_amount > 0.01:
		colony.deposit_resource(carrying_key, carrying_amount)
		if carrying_bonus_resin > 0.01:
			colony.deposit_resource("resin", carrying_bonus_resin)
		if carrying_bonus_meat > 0.01:
			colony.deposit_resource("meat", carrying_bonus_meat)
		for ek in carrying_extras.keys():
			colony.deposit_resource(str(ek), float(carrying_extras[ek]))
		colony.mark_stockpiles_dirty()
	clear_carry()
	state = State.IDLE
	_think_timer = 0.2

func _face_cell(cell: Vector3i, delta: float) -> void:
	var dir: Vector3 = Vector3(float(cell.x) + 0.5 - position.x, 0.0, float(cell.z) + 0.5 - position.z)
	if dir.length_squared() > 0.001:
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 8.0, 0.0, 1.0))

func update_visibility(slice_y: int, p_world: VoxelWorld = null) -> void:
	var my_y: int = int(floorf(position.y + 0.15))
	var slice_ok: bool = (slice_y >= GameConstants.WORLD_Y - 1) or (my_y <= slice_y)
	var chunk_ok: bool = true
	if p_world != null:
		chunk_ok = p_world.is_world_pos_in_active_chunk(position)
		_vis_chunk_ver = p_world.active_chunks_version
	_vis_slice = slice_y
	_vis_cx = int(floorf(position.x * 0.125))
	_vis_cz = int(floorf(position.z * 0.125))
	visible = slice_ok and chunk_ok

func update_slice_visibility(slice_y: int) -> void:
	update_visibility(slice_y, world)
