class_name RivalColonyManager
extends Node3D

signal diplomacy_changed()
signal event_logged(msg: String)

var world: VoxelWorld
var colony: ColonyManager
var ecosystem: SurfaceEcosystem

var rivals: Array[Dictionary] = []
var rival_ants: Array[Dictionary] = []
var current_slice_y: int = GameConstants.WORLD_Y - 1

var _next_rival_id: int = 1
var _next_ant_id: int = 1
var _mounds_root: Node3D
var _ants_root: Node3D
var _world_seed: int = 4219
var _is_ai_mode: bool = false
var _diplo_ai_timer: float = 0.0

# 5 infinite-world sectors surrounding the starter colony (includes negative X/Z and >96 coords!)
const SECTOR_OFFSETS: Array[Vector2i] = [
	Vector2i(102, 42),
	Vector2i(-10, 50),
	Vector2i(48, -14),
	Vector2i(98, 100),
	Vector2i(-6, 102),
]

const BASE_RES_VALUE: Dictionary = {
	"food": 1.0,
	"soil": 0.8,
	"leaves": 1.1,
	"stone": 1.4,
	"meat": 1.4,
	"resin": 1.8,
}

const MAX_ANTS_PER_RIVAL: int = 6

func setup(p_world: VoxelWorld, p_colony: ColonyManager, p_eco: SurfaceEcosystem) -> void:
	world = p_world
	colony = p_colony
	ecosystem = p_eco
	if not is_instance_valid(_mounds_root):
		_mounds_root = Node3D.new()
		_mounds_root.name = "RivalMounds"
		add_child(_mounds_root)
	if not is_instance_valid(_ants_root):
		_ants_root = Node3D.new()
		_ants_root.name = "RivalAnts"
		add_child(_ants_root)

func clear_all() -> void:
	for ra in rival_ants:
		var n: Node3D = ra.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
	rival_ants.clear()
	for r in rivals:
		var mn: Node3D = r.get("mound_node") as Node3D
		if is_instance_valid(mn):
			mn.queue_free()
	rivals.clear()
	_next_rival_id = 1
	_next_ant_id = 1

func reset_and_spawn(player_race: int, count: int, mix_mode: int, p_seed: int, is_ai_mode: bool = false) -> void:
	clear_all()
	_world_seed = p_seed
	_is_ai_mode = is_ai_mode
	_diplo_ai_timer = 15.0
	var target_count: int = clampi(count, 0, GameConstants.MAX_RIVAL_COLONIES)
	if target_count <= 0:
		diplomacy_changed.emit()
		return

	var race_pool: Array[int] = []
	for rid in AntRaceData.RACE_ORDER:
		if rid != player_race:
			race_pool.append(rid)
	race_pool.append(player_race)

	for i in range(target_count):
		var chosen_race: int = race_pool[i % race_pool.size()]
		var stance: int = GameConstants.DiplomaticStance.NEUTRAL
		if mix_mode == GameConstants.RivalMix.ALL_FOES:
			stance = GameConstants.DiplomaticStance.WAR
		elif mix_mode == GameConstants.RivalMix.ALL_FRIENDS:
			stance = GameConstants.DiplomaticStance.ALLY
		else:
			match i:
				0: stance = GameConstants.DiplomaticStance.WAR
				1: stance = GameConstants.DiplomaticStance.ALLY
				2: stance = GameConstants.DiplomaticStance.NEUTRAL
				3: stance = GameConstants.DiplomaticStance.WAR
				_: stance = GameConstants.DiplomaticStance.ALLY
		_spawn_rival_internal(stance, chosen_race, i)

	update_chunk_visibility(world)
	diplomacy_changed.emit()

func add_rival_colony(initial_stance: int, preferred_race: int = -1) -> Dictionary:
	if rivals.size() >= GameConstants.MAX_RIVAL_COLONIES:
		return {}
	var used_sectors: Dictionary = {}
	for r in rivals:
		used_sectors[int(r.get("sector_idx", 0))] = true
	var sector_idx: int = 0
	for si in range(SECTOR_OFFSETS.size()):
		if not used_sectors.has(si):
			sector_idx = si
			break

	var race_id: int = preferred_race
	if race_id < 0:
		var used_races: Dictionary = {}
		if colony != null:
			used_races[colony.race_id] = true
		for r2 in rivals:
			used_races[int(r2.get("race_id", 0))] = true
		race_id = AntRaceData.RACE_ORDER[rivals.size() % AntRaceData.RACE_ORDER.size()]
		for cand in AntRaceData.RACE_ORDER:
			if not used_races.has(cand):
				race_id = cand
				break

	var created: Dictionary = _spawn_rival_internal(initial_stance, race_id, sector_idx)
	var stance_lbl: String = str(GameConstants.STANCE_NAMES.get(initial_stance, "Neutral"))
	event_logged.emit("Discovered %s (%s) — %s!" % [str(created["name"]), str(AntRaceData.get_race(race_id).get("short_name", "Ants")), stance_lbl])
	update_chunk_visibility(world)
	diplomacy_changed.emit()
	return created

func _spawn_rival_internal(stance: int, race_id: int, sector_idx: int) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _world_seed + sector_idx * 7919 + _next_rival_id * 101

	var base_sec: Vector2i = SECTOR_OFFSETS[sector_idx % SECTOR_OFFSETS.size()]
	var mx: int = base_sec.x + rng.randi_range(-4, 4)
	var mz: int = base_sec.y + rng.randi_range(-4, 4)
	var mound_cell: Vector3i = Vector3i(mx, GameConstants.SURFACE_Y + 1, mz)

	if world != null:
		world.carve_rival_anthill(mound_cell)
	if ecosystem != null:
		ecosystem.register_exclusion_zone(mound_cell, 5)

	var profile: Dictionary = GameConstants.RACE_TRADE_PROFILE.get(race_id, {}) as Dictionary
	var name_list: Array = profile.get("names", ["Neighbor Colony"]) as Array
	var c_name: String = str(name_list[(sector_idx + _next_rival_id) % maxi(1, name_list.size())])
	var personality: String = "aggressive" if stance == GameConstants.DiplomaticStance.WAR else ("mercantile" if stance == GameConstants.DiplomaticStance.ALLY else "balanced")
	var rel: float = -55.0 if stance == GameConstants.DiplomaticStance.WAR else (68.0 if stance == GameConstants.DiplomaticStance.ALLY else 12.0)

	var entry: Dictionary = {
		"id": _next_rival_id,
		"name": c_name,
		"race_id": race_id,
		"stance": stance,
		"relation": rel,
		"truce_timer": 0.0,
		"raid_timer": rng.randf_range(24.0, 36.0),
		"aid_cooldown": 0.0,
		"trade_cooldown": 0.0,
		"personality": personality,
		"mound_cell": mound_cell,
		"mound_hp": 320.0,
		"max_mound_hp": 320.0,
		"strength": 24.0 if stance == GameConstants.DiplomaticStance.WAR else 18.0,
		"queen_level": 1,
		"resources": {"food": 60.0, "soil": 50.0, "stone": 30.0, "leaves": 35.0, "resin": 20.0, "meat": 25.0},
		"quick_deals": _generate_quick_deals(race_id),
		"mound_node": null,
		"ring_mat": null,
		"hp_bar_mesh": null,
		"defeated_timer": 0.0,
		"sector_idx": sector_idx,
	}
	_next_rival_id += 1
	_build_mound_visual(entry)
	rivals.append(entry)
	_spawn_rival_ant(entry, "guard")
	return entry

func _generate_quick_deals(race_id: int) -> Array[Dictionary]:
	var prof: Dictionary = GameConstants.RACE_TRADE_PROFILE.get(race_id, {}) as Dictionary
	var wants: Array = prof.get("wants", ["leaves", "stone"]) as Array
	var offers: Array = prof.get("offers", ["food", "resin"]) as Array
	var out: Array[Dictionary] = []
	for i in range(2):
		var gk: String = str(wants[i % wants.size()])
		var rk: String = str(offers[i % offers.size()])
		if gk == rk:
			rk = "food" if gk != "food" else "resin"
		out.append({"give_key": gk, "give_amt": 12, "get_key": rk})
	return out

func _build_mound_visual(r: Dictionary) -> void:
	if not is_instance_valid(_mounds_root):
		return
	var mn: Node3D = Node3D.new()
	var mc: Vector3i = r["mound_cell"] as Vector3i
	var fy: float = world.get_exact_floor_y(float(mc.x) + 0.5, float(mc.z) + 0.5, GameConstants.SURFACE_Y + 2) if world != null else float(GameConstants.SURFACE_Y + 1)
	mn.position = Vector3(float(mc.x) + 0.5, fy, float(mc.z) + 0.5)
	mn.name = "RivalMound_%d" % int(r["id"])

	# Sculpted low-poly anthill dome
	var dome: MeshInstance3D = MeshInstance3D.new()
	var dm: CylinderMesh = CylinderMesh.new()
	dm.top_radius = 0.72
	dm.bottom_radius = 2.05
	dm.height = 1.45
	dm.radial_segments = 8
	dome.mesh = dm
	var race_col: Color = AntRaceData.get_race(int(r["race_id"])).get("primary_color", Color(0.42, 0.28, 0.18)) as Color
	var d_mat: StandardMaterial3D = StandardMaterial3D.new()
	d_mat.albedo_color = race_col.lerp(Color(0.48, 0.34, 0.22), 0.52)
	d_mat.roughness = 0.86
	dome.material_override = d_mat
	dome.position = Vector3(0.0, 0.65, 0.0)
	mn.add_child(dome)

	# Stance ring on ground
	var ring: MeshInstance3D = MeshInstance3D.new()
	var tor: TorusMesh = TorusMesh.new()
	tor.inner_radius = 2.25
	tor.outer_radius = 2.55
	tor.rings = 16
	tor.ring_segments = 6
	ring.mesh = tor
	var r_mat: StandardMaterial3D = StandardMaterial3D.new()
	r_mat.albedo_color = GameConstants.STANCE_COLORS.get(int(r["stance"]), Color.WHITE) as Color
	r_mat.emission_enabled = true
	r_mat.emission = r_mat.albedo_color
	r_mat.emission_energy_multiplier = 0.45
	ring.material_override = r_mat
	ring.position = Vector3(0.0, 0.08, 0.0)
	mn.add_child(ring)

	# Faction banner post
	var pole: MeshInstance3D = MeshInstance3D.new()
	var pm: CylinderMesh = CylinderMesh.new()
	pm.top_radius = 0.05
	pm.bottom_radius = 0.07
	pm.height = 2.6
	pm.radial_segments = 5
	pole.mesh = pm
	var p_mat: StandardMaterial3D = StandardMaterial3D.new()
	p_mat.albedo_color = Color(0.28, 0.22, 0.16)
	pole.material_override = p_mat
	pole.position = Vector3(0.0, 2.1, 0.0)
	mn.add_child(pole)

	var flag: MeshInstance3D = MeshInstance3D.new()
	var fm: BoxMesh = BoxMesh.new()
	fm.size = Vector3(1.15, 0.65, 0.08)
	flag.mesh = fm
	flag.material_override = r_mat
	flag.position = Vector3(0.58, 3.05, 0.0)
	mn.add_child(flag)

	# Mound HP bar (visible when damaged)
	var hp_bar: MeshInstance3D = MeshInstance3D.new()
	var hm: BoxMesh = BoxMesh.new()
	hm.size = Vector3(2.4, 0.18, 0.18)
	hp_bar.mesh = hm
	var h_mat: StandardMaterial3D = StandardMaterial3D.new()
	h_mat.albedo_color = Color(0.95, 0.28, 0.24)
	h_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hp_bar.material_override = h_mat
	hp_bar.position = Vector3(0.0, 3.85, 0.0)
	hp_bar.visible = false
	mn.add_child(hp_bar)

	_mounds_root.add_child(mn)
	r["mound_node"] = mn
	r["ring_mat"] = r_mat
	r["hp_bar_mesh"] = hp_bar

func _refresh_mound_visual(r: Dictionary) -> void:
	var r_mat: StandardMaterial3D = r.get("ring_mat") as StandardMaterial3D
	if r_mat != null:
		var col: Color = GameConstants.STANCE_COLORS.get(int(r["stance"]), Color.WHITE) as Color
		r_mat.albedo_color = col
		r_mat.emission = col
	var hp_bar: MeshInstance3D = r.get("hp_bar_mesh") as MeshInstance3D
	if is_instance_valid(hp_bar):
		var ratio: float = clampf(float(r["mound_hp"]) / maxf(1.0, float(r["max_mound_hp"])), 0.0, 1.0)
		hp_bar.visible = (ratio < 0.99)
		hp_bar.scale.x = maxf(0.05, ratio)

func get_rival_by_id(rid: int) -> Dictionary:
	for r in rivals:
		if int(r["id"]) == rid:
			return r
	return {}

func get_rival_ant_by_id(aid: int) -> Dictionary:
	for ra in rival_ants:
		if int(ra["id"]) == aid:
			return ra
	return {}

func get_diplomacy_summary() -> Dictionary:
	var allies: int = 0
	var wars: int = 0
	var truces: int = 0
	var neutrals: int = 0
	for r in rivals:
		match int(r["stance"]):
			GameConstants.DiplomaticStance.ALLY: allies += 1
			GameConstants.DiplomaticStance.WAR: wars += 1
			GameConstants.DiplomaticStance.TRUCE: truces += 1
			_: neutrals += 1
	return {"total": rivals.size(), "allies": allies, "wars": wars, "truces": truces, "neutrals": neutrals}

func declare_war(rid: int) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or int(r["stance"]) == GameConstants.DiplomaticStance.WAR:
		return false
	r["stance"] = GameConstants.DiplomaticStance.WAR
	r["truce_timer"] = 0.0
	r["relation"] = clampf(minf(float(r["relation"]) - 50.0, -40.0), -100.0, 100.0)
	r["raid_timer"] = 12.0
	_refresh_mound_visual(r)
	_spawn_rival_ant(r, "guard")
	event_logged.emit("WAR declared on %s!" % str(r["name"]))
	diplomacy_changed.emit()
	return true

func get_truce_cost(rid: int) -> Dictionary:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty():
		return {}
	var weakened: bool = float(r["mound_hp"]) < float(r["max_mound_hp"]) * 0.70 or float(r["strength"]) < 15.0
	if weakened or float(r["relation"]) >= -20.0:
		return {}
	return {"food": 18, "resin": 6}

func offer_truce(rid: int) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or int(r["stance"]) != GameConstants.DiplomaticStance.WAR:
		return false
	var cost: Dictionary = get_truce_cost(rid)
	if not cost.is_empty() and colony != null and not colony.can_afford(cost):
		return false
	if not cost.is_empty() and colony != null:
		colony.spend(cost)
	r["stance"] = GameConstants.DiplomaticStance.TRUCE
	r["truce_timer"] = GameConstants.TRUCE_DURATION
	r["relation"] = clampf(float(r["relation"]) + 25.0, -100.0, 100.0)
	_recall_raiders(rid)
	_refresh_mound_visual(r)
	event_logged.emit("Signed 120s TRUCE with %s." % str(r["name"]))
	diplomacy_changed.emit()
	return true

func form_alliance(rid: int) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty():
		return false
	var st: int = int(r["stance"])
	if st == GameConstants.DiplomaticStance.ALLY or st == GameConstants.DiplomaticStance.WAR:
		return false
	if float(r["relation"]) < 45.0:
		return false
	r["stance"] = GameConstants.DiplomaticStance.ALLY
	r["truce_timer"] = 0.0
	r["relation"] = maxf(float(r["relation"]), 65.0)
	_refresh_mound_visual(r)
	event_logged.emit("Formed ALLIANCE with %s! (+25%% trade bonus)" % str(r["name"]))
	diplomacy_changed.emit()
	return true

func break_alliance(rid: int) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or int(r["stance"]) != GameConstants.DiplomaticStance.ALLY:
		return false
	r["stance"] = GameConstants.DiplomaticStance.NEUTRAL
	r["relation"] = 15.0
	_refresh_mound_visual(r)
	event_logged.emit("Ended alliance with %s." % str(r["name"]))
	diplomacy_changed.emit()
	return true

func send_gift(rid: int, res_key: String = "food", amount: int = 15) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or colony == null:
		return false
	var cost: Dictionary = {res_key: amount}
	if not colony.can_afford(cost):
		return false
	colony.spend(cost)
	var r_res: Dictionary = r["resources"] as Dictionary
	r_res[res_key] = float(r_res.get(res_key, 0.0)) + float(amount)
	r["relation"] = clampf(float(r["relation"]) + 22.0, -100.0, 100.0)
	if int(r["stance"]) == GameConstants.DiplomaticStance.WAR and float(r["relation"]) >= -10.0:
		r["stance"] = GameConstants.DiplomaticStance.TRUCE
		r["truce_timer"] = GameConstants.TRUCE_DURATION
		_recall_raiders(rid)
		_refresh_mound_visual(r)
		event_logged.emit("%s accepted your gift and agreed to a Truce!" % str(r["name"]))
	else:
		event_logged.emit("Sent %d %s gift to %s (+22 relation)." % [amount, str(GameConstants.RES_LABELS.get(res_key, res_key)), str(r["name"])])
	diplomacy_changed.emit()
	return true

func request_ally_aid(rid: int) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or int(r["stance"]) != GameConstants.DiplomaticStance.ALLY:
		return false
	if float(r.get("aid_cooldown", 0.0)) > 0.0:
		return false
	var any_war: bool = false
	for r2 in rivals:
		if int(r2["stance"]) == GameConstants.DiplomaticStance.WAR:
			any_war = true
			break
	if not any_war:
		return false
	r["aid_cooldown"] = 75.0
	_spawn_rival_ant(r, "ally_escort")
	_spawn_rival_ant(r, "ally_escort")
	event_logged.emit("%s dispatched 2 allied escorts to defend your colony!" % str(r["name"]))
	diplomacy_changed.emit()
	return true

func compute_trade_return(rid: int, give_key: String, give_amt: int, get_key: String) -> int:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or give_amt <= 0 or give_key == get_key:
		return 0
	var st: int = int(r["stance"])
	if st == GameConstants.DiplomaticStance.WAR:
		return 0
	var v_give: float = float(BASE_RES_VALUE.get(give_key, 1.0)) * float(give_amt)
	var v_get: float = float(BASE_RES_VALUE.get(get_key, 1.0))
	var prof: Dictionary = GameConstants.RACE_TRADE_PROFILE.get(int(r["race_id"]), {}) as Dictionary
	var wants: Array = prof.get("wants", []) as Array
	var offers: Array = prof.get("offers", []) as Array
	var mult: float = 1.0
	if wants.has(give_key):
		mult *= 1.20
	if offers.has(get_key):
		mult *= 1.15
	match st:
		GameConstants.DiplomaticStance.ALLY: mult *= 1.25
		GameConstants.DiplomaticStance.TRUCE: mult *= 0.90
		_: mult *= 1.0
	return maxi(1, int(round((v_give / maxf(0.2, v_get)) * mult)))

func execute_trade(rid: int, give_key: String, give_amt: int, get_key: String) -> Dictionary:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or colony == null:
		return {"ok": false}
	if int(r["stance"]) == GameConstants.DiplomaticStance.WAR:
		return {"ok": false}
	var ret_amt: int = compute_trade_return(rid, give_key, give_amt, get_key)
	if ret_amt <= 0:
		return {"ok": false}
	var cost: Dictionary = {give_key: give_amt}
	if not colony.can_afford(cost):
		return {"ok": false}
	colony.spend(cost)
	colony.deposit_resource(get_key, float(ret_amt))
	colony.total_trades_completed += 1
	r["relation"] = clampf(float(r["relation"]) + 12.0, -100.0, 100.0)
	_spawn_rival_ant(r, "trader", give_key)
	event_logged.emit("Traded %d %s -> %d %s with %s (+12 rel)." % [give_amt, str(GameConstants.RES_LABELS.get(give_key, give_key)), ret_amt, str(GameConstants.RES_LABELS.get(get_key, get_key)), str(r["name"])])
	diplomacy_changed.emit()
	return {"ok": true, "received": ret_amt, "get_key": get_key}

func _recall_raiders(rid: int) -> void:
	for ra in rival_ants:
		if int(ra["rival_id"]) == rid and str(ra["role"]) == "raider":
			ra["returning"] = true
			ra["target_ant"] = null

func _count_ants_for_rival(rid: int) -> int:
	var c: int = 0
	for ra in rival_ants:
		if int(ra["rival_id"]) == rid:
			c += 1
	return c

func _spawn_rival_ant(r: Dictionary, role: String, carry_key: String = "") -> Dictionary:
	var rid: int = int(r["id"])
	if _count_ants_for_rival(rid) >= MAX_ANTS_PER_RIVAL and role != "trader":
		return {}
	var race_id: int = int(r["race_id"])
	var caste: int = GameConstants.AntCaste.SOLDIER if (role == "raider" or role == "guard" or role == "ally_escort") else GameConstants.AntCaste.WORKER
	var rig: Dictionary = AntMeshBuilder.build_ant_visual(race_id, caste, 1)
	var vroot: Node3D = rig["root"] as Node3D

	var mc: Vector3i = r["mound_cell"] as Vector3i
	var ang: float = randf() * TAU
	var sx: float = float(mc.x) + 0.5 + cos(ang) * 2.1
	var sz: float = float(mc.z) + 0.5 + sin(ang) * 2.1
	var sy: float = world.get_exact_floor_y(sx, sz, GameConstants.SURFACE_Y + 2) if world != null else float(GameConstants.SURFACE_Y + 1)
	vroot.position = Vector3(sx, sy, sz)

	# Colored faction ring underneath ant for instant Friend/Foe/Trader readability
	var ring: MeshInstance3D = MeshInstance3D.new()
	var tor: TorusMesh = TorusMesh.new()
	tor.inner_radius = 0.24
	tor.outer_radius = 0.30
	tor.rings = 10
	tor.ring_segments = 4
	ring.mesh = tor
	var rm: StandardMaterial3D = StandardMaterial3D.new()
	var rc: Color = Color(0.98, 0.80, 0.24) if role == "trader" else (Color(0.32, 0.88, 0.46) if role == "ally_escort" else (Color(0.96, 0.24, 0.22) if role == "raider" else (GameConstants.STANCE_COLORS.get(int(r["stance"]), Color.WHITE) as Color)))
	rm.albedo_color = rc
	rm.emission_enabled = true
	rm.emission = rc
	rm.emission_energy_multiplier = 0.5
	ring.material_override = rm
	ring.position = Vector3(0.0, 0.04, 0.0)
	vroot.add_child(ring)

	if role == "trader" and carry_key != "":
		AntMeshBuilder.set_carry_visual(rig["carry_anchor"] as Node3D, rig["carry_mesh"] as MeshInstance3D, carry_key, true)

	if is_instance_valid(_ants_root):
		_ants_root.add_child(vroot)

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var ent_pos: Vector3 = Vector3(float(ent.x) + 0.5, float(ent.y), float(ent.z) + 0.5)
	var hp_val: float = 55.0 if caste == GameConstants.AntCaste.SOLDIER else 34.0
	var spd_val: float = 2.05 if role == "trader" else 1.85
	var dmg_val: float = 9.5 if role == "raider" else (11.5 if role == "ally_escort" else 7.5)

	var entry: Dictionary = {
		"id": _next_ant_id,
		"rival_id": rid,
		"race_id": race_id,
		"caste": caste,
		"role": role,
		"hp": hp_val,
		"max_hp": hp_val,
		"dmg": dmg_val,
		"speed": spd_val,
		"attack_cd": 0.0,
		"node": vroot,
		"ring_mat": rm,
		"pos": vroot.position,
		"target_pos": ent_pos if (role == "raider" or role == "trader" or role == "ally_escort") else vroot.position,
		"target_ant": null,
		"tripod_a": rig.get("tripod_a") as MeshInstance3D,
		"tripod_b": rig.get("tripod_b") as MeshInstance3D,
		"walk_phase": randf() * TAU,
		"returning": false,
		"carry_key": carry_key,
	}
	_next_ant_id += 1
	rival_ants.append(entry)
	return entry

func damage_rival_ant(ant_entry: Dictionary, amount: float, _attacker_pos: Vector3 = Vector3.ZERO) -> bool:
	if ant_entry.is_empty():
		return false
	var hp: float = float(ant_entry["hp"]) - amount
	ant_entry["hp"] = hp
	if hp <= 0.0:
		var aid: int = int(ant_entry["id"])
		var rid: int = int(ant_entry["rival_id"])
		var pos: Vector3 = ant_entry["pos"] as Vector3
		var n: Node3D = ant_entry.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
		for i in range(rival_ants.size() - 1, -1, -1):
			if int(rival_ants[i]["id"]) == aid:
				rival_ants.remove_at(i)
				break
		var r: Dictionary = get_rival_by_id(rid)
		if not r.is_empty():
			r["strength"] = maxf(4.0, float(r["strength"]) - 3.5)
		if colony != null:
			colony.deposit_resource("food", 6.0)
			colony.deposit_resource("meat", 5.0)
			colony.deposit_resource("resin", 2.0)
			colony.total_enemies_defeated += 1
			colony.spawn_fx(pos + Vector3(0.0, 0.25, 0.0), Color(0.96, 0.28, 0.22), 2)
		return true
	return false

func damage_rival_mound(rid: int, amount: float) -> bool:
	var r: Dictionary = get_rival_by_id(rid)
	if r.is_empty() or int(r["stance"]) != GameConstants.DiplomaticStance.WAR:
		return false
	r["mound_hp"] = maxf(0.0, float(r["mound_hp"]) - amount)
	_refresh_mound_visual(r)
	if float(r["mound_hp"]) <= 0.0:
		r["stance"] = GameConstants.DiplomaticStance.TRUCE
		r["truce_timer"] = GameConstants.TRUCE_DURATION
		r["defeated_timer"] = 45.0
		r["strength"] = 10.0
		r["mound_hp"] = float(r["max_mound_hp"]) * 0.45
		_recall_raiders(rid)
		_refresh_mound_visual(r)
		if colony != null:
			colony.deposit_resource("food", 45.0)
			colony.deposit_resource("stone", 25.0)
			colony.deposit_resource("resin", 16.0)
			colony.deposit_resource("meat", 25.0)
			if colony.rally_active:
				colony.clear_rally()
		event_logged.emit("RAID VICTORY! Plundered %s (+45 Food, +25 Stone, +16 Resin, +25 Meat). Forced 120s Truce!" % str(r["name"]))
		diplomacy_changed.emit()
		return true
	return false

func find_nearest_hostile_ant(pos: Vector3, max_dist: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d2: float = max_dist * max_dist
	for ra in rival_ants:
		if str(ra["role"]) != "raider":
			var r: Dictionary = get_rival_by_id(int(ra["rival_id"]))
			if r.is_empty() or int(r["stance"]) != GameConstants.DiplomaticStance.WAR:
				continue
		var rp: Vector3 = ra["pos"] as Vector3
		var d2: float = rp.distance_squared_to(pos)
		if d2 < best_d2:
			best_d2 = d2
			best = ra
	return best

func find_hostile_mound_near(pos: Vector3, max_dist: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d2: float = max_dist * max_dist
	for r in rivals:
		if int(r["stance"]) != GameConstants.DiplomaticStance.WAR:
			continue
		var mc: Vector3i = r["mound_cell"] as Vector3i
		var mp: Vector3 = Vector3(float(mc.x) + 0.5, float(mc.y), float(mc.z) + 0.5)
		var d2: float = mp.distance_squared_to(pos)
		if d2 < best_d2:
			best_d2 = d2
			best = r
	return best

func has_active_raiders_near(pos: Vector3, max_dist: float) -> bool:
	var d2_max: float = max_dist * max_dist
	for ra in rival_ants:
		if str(ra["role"]) == "raider" and not bool(ra["returning"]):
			if (ra["pos"] as Vector3).distance_squared_to(pos) <= d2_max:
				return true
	return false

func tick(delta: float) -> void:
	if rivals.is_empty():
		return

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var ent_pos: Vector3 = Vector3(float(ent.x) + 0.5, float(ent.y), float(ent.z) + 0.5)
	var changed: bool = false

	# 1. Rival colony simulation (economy, truce timers, raids, enemy AI diplomacy)
	for r in rivals:
		var rid: int = int(r["id"])
		var st: int = int(r["stance"])

		if float(r.get("aid_cooldown", 0.0)) > 0.0:
			r["aid_cooldown"] = maxf(0.0, float(r["aid_cooldown"]) - delta)

		if float(r["mound_hp"]) < float(r["max_mound_hp"]) and st != GameConstants.DiplomaticStance.WAR:
			r["mound_hp"] = minf(float(r["max_mound_hp"]), float(r["mound_hp"]) + delta * 1.4)
			_refresh_mound_visual(r)

		r["strength"] = minf(60.0, float(r["strength"]) + delta * 0.16)

		if st == GameConstants.DiplomaticStance.TRUCE:
			var tt: float = float(r["truce_timer"]) - delta
			r["truce_timer"] = maxf(0.0, tt)
			if tt <= 0.0:
				r["stance"] = GameConstants.DiplomaticStance.NEUTRAL
				# Honoring a full truce cools hostilities so AI doesn't instantly re-declare war on the same frame
				r["relation"] = maxf(float(r["relation"]), 0.0)
				_refresh_mound_visual(r)
				event_logged.emit("Truce with %s expired — now Neutral." % str(r["name"]))
				changed = true

		if st == GameConstants.DiplomaticStance.WAR:
			r["raid_timer"] = float(r["raid_timer"]) - delta
			if float(r["raid_timer"]) <= 0.0:
				r["raid_timer"] = randf_range(28.0, 42.0)
				var raid_sz: int = clampi(2 + int(float(r["strength"]) / 20.0), 2, 4)
				for _ri in range(raid_sz):
					_spawn_rival_ant(r, "raider")
				event_logged.emit("%s launched a raid (%d soldiers)!" % [str(r["name"]), raid_sz])

	# Periodic AI-mode diplomatic dynamism
	if _is_ai_mode:
		_diplo_ai_timer -= delta
		if _diplo_ai_timer <= 0.0:
			_diplo_ai_timer = 35.0
			for r in rivals:
				var st2: int = int(r["stance"])
				if st2 == GameConstants.DiplomaticStance.NEUTRAL and str(r["personality"]) == "aggressive" and float(r["relation"]) < 0.0:
					declare_war(int(r["id"]))
					changed = true
					break

	# 2. Tick active rival ants
	for i in range(rival_ants.size() - 1, -1, -1):
		var ra: Dictionary = rival_ants[i]
		var n: Node3D = ra.get("node") as Node3D
		if not is_instance_valid(n):
			rival_ants.remove_at(i)
			continue
		if float(ra["attack_cd"]) > 0.0:
			ra["attack_cd"] = maxf(0.0, float(ra["attack_cd"]) - delta)

		var r: Dictionary = get_rival_by_id(int(ra["rival_id"]))
		if r.is_empty():
			n.queue_free()
			rival_ants.remove_at(i)
			continue

		var role: String = str(ra["role"])
		var pos: Vector3 = ra["pos"] as Vector3
		var mc: Vector3i = r["mound_cell"] as Vector3i
		var mound_pos: Vector3 = Vector3(float(mc.x) + 0.5, float(mc.y), float(mc.z) + 0.5)
		var speed: float = float(ra["speed"])
		var moved: bool = false

		if role == "raider" and not bool(ra["returning"]):
			var target_a: AntUnit = _find_nearest_player_ant_surface(pos, 11.0)
			if target_a != null:
				var d: float = pos.distance_to(target_a.position)
				if d > 1.05:
					pos = _step_surface(pos, target_a.position, speed * delta, n)
					moved = true
				else:
					_face_pos(n, target_a.position)
					if float(ra["attack_cd"]) <= 0.0:
						ra["attack_cd"] = 1.15
						target_a.take_damage(float(ra["dmg"]))
						if colony != null:
							colony.spawn_fx(target_a.position + Vector3(0.0, 0.25, 0.0), Color(0.95, 0.30, 0.20), 1)
			else:
				if pos.distance_to(ent_pos) > 2.2:
					pos = _step_surface(pos, ent_pos, speed * delta, n)
					moved = true
		elif role == "ally_escort":
			var foe: Dictionary = find_nearest_hostile_ant(pos, 18.0)
			if not foe.is_empty():
				var fpos: Vector3 = foe["pos"] as Vector3
				if pos.distance_to(fpos) > 1.05:
					pos = _step_surface(pos, fpos, speed * delta, n)
					moved = true
				elif float(ra["attack_cd"]) <= 0.0:
					ra["attack_cd"] = 1.05
					damage_rival_ant(foe, float(ra["dmg"]), pos)
			elif not bool(ra["returning"]):
				if pos.distance_to(ent_pos) > 3.5:
					pos = _step_surface(pos, ent_pos, speed * delta, n)
					moved = true
				else:
					ra["returning"] = true
			else:
				if pos.distance_to(mound_pos) > 2.4:
					pos = _step_surface(pos, mound_pos, speed * delta, n)
					moved = true
				else:
					n.queue_free()
					rival_ants.remove_at(i)
					continue
		elif role == "trader":
			var goal_t: Vector3 = mound_pos if bool(ra["returning"]) else ent_pos
			if pos.distance_to(goal_t) > 2.2:
				pos = _step_surface(pos, goal_t, speed * delta, n)
				moved = true
			else:
				if not bool(ra["returning"]):
					ra["returning"] = true
				else:
					n.queue_free()
					rival_ants.remove_at(i)
					continue
		elif role == "raider" and bool(ra["returning"]):
			if pos.distance_to(mound_pos) > 2.4:
				pos = _step_surface(pos, mound_pos, speed * delta, n)
				moved = true
			else:
				n.queue_free()
				rival_ants.remove_at(i)
				continue
		else:
			# Guard gently orbits mound
			if pos.distance_to(mound_pos) > 4.5:
				pos = _step_surface(pos, mound_pos, speed * 0.7 * delta, n)
				moved = true

		ra["pos"] = pos
		n.position = pos
		if moved:
			var wp: float = float(ra["walk_phase"]) + delta * 14.0
			ra["walk_phase"] = wp
			var ta: MeshInstance3D = ra.get("tripod_a") as MeshInstance3D
			var tb: MeshInstance3D = ra.get("tripod_b") as MeshInstance3D
			if is_instance_valid(ta):
				ta.rotation.y = sin(wp) * 0.09
			if is_instance_valid(tb):
				tb.rotation.y = -sin(wp) * 0.09

		var slice_ok: bool = (current_slice_y >= GameConstants.SURFACE_Y)
		var chunk_ok: bool = world.is_world_pos_in_active_chunk(pos) if world != null else true
		n.visible = slice_ok and chunk_ok

	if changed:
		diplomacy_changed.emit()

func _find_nearest_player_ant_surface(pos: Vector3, max_dist: float) -> AntUnit:
	if colony == null:
		return null
	var best: AntUnit = null
	var best_d2: float = max_dist * max_dist
	for a in colony.ants:
		if not is_instance_valid(a) or a.caste == GameConstants.AntCaste.QUEEN:
			continue
		if a.position.y < float(GameConstants.SURFACE_Y) - 0.5:
			continue
		var d2: float = a.position.distance_squared_to(pos)
		if d2 < best_d2:
			best_d2 = d2
			best = a
	return best

func _step_surface(pos: Vector3, target: Vector3, step_len: float, node: Node3D) -> Vector3:
	var dir: Vector3 = target - pos
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return pos
	dir = dir.normalized()
	var nx: float = pos.x + dir.x * step_len
	var nz: float = pos.z + dir.z * step_len
	var ny: float = world.get_exact_floor_y(nx, nz, GameConstants.SURFACE_Y + 2) if world != null else float(GameConstants.SURFACE_Y + 1)
	if is_instance_valid(node):
		node.rotation.y = atan2(-dir.x, -dir.z)
	return Vector3(nx, ny, nz)

func _face_pos(node: Node3D, target: Vector3) -> void:
	if not is_instance_valid(node):
		return
	var d: Vector3 = target - node.position
	if d.length_squared() > 0.001:
		node.rotation.y = atan2(-d.x, -d.z)

func set_slice_y(sy: int) -> void:
	current_slice_y = sy
	update_chunk_visibility(world)

func update_chunk_visibility(p_world: VoxelWorld = null) -> void:
	var w: VoxelWorld = p_world if p_world != null else world
	var slice_ok: bool = (current_slice_y >= GameConstants.SURFACE_Y)
	for r in rivals:
		var mn: Node3D = r.get("mound_node") as Node3D
		if is_instance_valid(mn):
			var c_ok: bool = w.is_world_pos_in_active_chunk(mn.position) if w != null else true
			mn.visible = slice_ok and c_ok
	for ra in rival_ants:
		var an: Node3D = ra.get("node") as Node3D
		if is_instance_valid(an):
			var c_ok2: bool = w.is_world_pos_in_active_chunk(an.position) if w != null else true
			an.visible = slice_ok and c_ok2

func serialize_state() -> Array:
	var out: Array = []
	for r in rivals:
		var mc: Vector3i = r["mound_cell"] as Vector3i
		out.append({
			"id": int(r["id"]),
			"name": str(r["name"]),
			"race_id": int(r["race_id"]),
			"stance": int(r["stance"]),
			"relation": float(r["relation"]),
			"truce_timer": float(r["truce_timer"]),
			"raid_timer": float(r["raid_timer"]),
			"aid_cooldown": float(r.get("aid_cooldown", 0.0)),
			"personality": str(r["personality"]),
			"mound_cell": [mc.x, mc.y, mc.z],
			"mound_hp": float(r["mound_hp"]),
			"max_mound_hp": float(r["max_mound_hp"]),
			"strength": float(r["strength"]),
			"sector_idx": int(r.get("sector_idx", 0)),
		})
	return out

func load_state(arr: Array) -> void:
	clear_all()
	var max_id: int = 0
	for rv in arr:
		var rd: Dictionary = rv as Dictionary
		var rid: int = int(rd.get("id", _next_rival_id))
		if rid > max_id:
			max_id = rid
		var race_id: int = int(rd.get("race_id", GameConstants.AntRace.RED))
		var mc_arr: Array = rd.get("mound_cell", [102, 9, 42]) as Array
		var mc: Vector3i = Vector3i(int(mc_arr[0]), int(mc_arr[1]), int(mc_arr[2]))
		if world != null:
			world.carve_rival_anthill(mc)
		if ecosystem != null:
			ecosystem.register_exclusion_zone(mc, 5)
		var entry: Dictionary = {
			"id": rid,
			"name": str(rd.get("name", "Neighbor Colony")),
			"race_id": race_id,
			"stance": int(rd.get("stance", GameConstants.DiplomaticStance.NEUTRAL)),
			"relation": float(rd.get("relation", 0.0)),
			"truce_timer": float(rd.get("truce_timer", 0.0)),
			"raid_timer": float(rd.get("raid_timer", 30.0)),
			"aid_cooldown": float(rd.get("aid_cooldown", 0.0)),
			"trade_cooldown": 0.0,
			"personality": str(rd.get("personality", "balanced")),
			"mound_cell": mc,
			"mound_hp": float(rd.get("mound_hp", 320.0)),
			"max_mound_hp": float(rd.get("max_mound_hp", 320.0)),
			"strength": float(rd.get("strength", 20.0)),
			"queen_level": 1,
			"resources": {"food": 60.0, "soil": 50.0, "stone": 30.0, "leaves": 35.0, "resin": 20.0, "meat": 25.0},
			"quick_deals": _generate_quick_deals(race_id),
			"mound_node": null,
			"ring_mat": null,
			"hp_bar_mesh": null,
			"defeated_timer": 0.0,
			"sector_idx": int(rd.get("sector_idx", 0)),
		}
		_build_mound_visual(entry)
		rivals.append(entry)
	_next_rival_id = max_id + 1
	update_chunk_visibility(world)
	diplomacy_changed.emit()
