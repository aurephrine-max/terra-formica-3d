class_name RoomManager
extends Node3D

signal rooms_changed()
signal fungus_harvested(cell: Vector3i, amount: int)

var world: VoxelWorld
var current_race_id: int = GameConstants.AntRace.BLACK
var current_slice_y: int = GameConstants.WORLD_Y - 1

# Vector3i -> {"type": int, "node": Node3D, "pad": MeshInstance3D, "props": Node3D, "mulch": float, "growth": float, "ready_food": int}
var tiles: Dictionary = {}

# Shared low-poly meshes & materials
var _pad_mesh: BoxMesh
var _pad_materials: Dictionary = {}
var _prop_meshes: Dictionary = {}
var _prop_materials: Dictionary = {}
var _visual_refresh_timer: float = 0.0

func _init(p_world: VoxelWorld = null) -> void:
	world = p_world
	_setup_shared_assets()

func _setup_shared_assets() -> void:
	_pad_mesh = BoxMesh.new()
	_pad_mesh.size = Vector3(0.92, 0.08, 0.92)

	for rtype in GameConstants.ROOM_INFO.keys():
		var info: Dictionary = GameConstants.ROOM_INFO[rtype]
		var col: Color = info.get("color", Color.WHITE) as Color
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.78
		if int(rtype) == GameConstants.RoomType.FUNGUS_GARDEN:
			mat.albedo_color = Color(0.24, 0.36, 0.24)
		elif int(rtype) == GameConstants.RoomType.QUEEN_CHAMBER:
			mat.albedo_color = Color(0.66, 0.48, 0.20)
		_pad_materials[int(rtype)] = mat

	var stalk: CylinderMesh = CylinderMesh.new()
	stalk.top_radius = 0.06
	stalk.bottom_radius = 0.085
	stalk.height = 0.36
	stalk.radial_segments = 6
	_prop_meshes["stalk"] = stalk

	var cap: CylinderMesh = CylinderMesh.new()
	cap.top_radius = 0.04
	cap.bottom_radius = 0.22
	cap.height = 0.16
	cap.radial_segments = 7
	_prop_meshes["cap"] = cap

	var orb: SphereMesh = SphereMesh.new()
	orb.radius = 0.16
	orb.height = 0.28
	orb.radial_segments = 7
	orb.rings = 4
	_prop_meshes["orb"] = orb

	var crate: BoxMesh = BoxMesh.new()
	crate.size = Vector3(0.24, 0.20, 0.24)
	_prop_meshes["crate"] = crate

	var crystal: PrismMesh = PrismMesh.new()
	crystal.size = Vector3(0.20, 0.32, 0.20)
	_prop_meshes["crystal"] = crystal

	var egg: SphereMesh = SphereMesh.new()
	egg.radius = 0.11
	egg.height = 0.24
	egg.radial_segments = 6
	egg.rings = 4
	_prop_meshes["egg"] = egg

	var pillar: CylinderMesh = CylinderMesh.new()
	pillar.top_radius = 0.09
	pillar.bottom_radius = 0.13
	pillar.height = 0.56
	pillar.radial_segments = 6
	_prop_meshes["pillar"] = pillar

	_prop_materials["stalk"] = _make_mat(Color(0.88, 0.85, 0.76), 0.78)
	_prop_materials["mushroom_cap"] = _make_mat(Color(0.28, 0.86, 0.56), 0.45, Color(0.14, 0.55, 0.32), 0.55)
	_prop_materials["mushroom_pin"] = _make_mat(Color(0.68, 0.82, 0.72), 0.65)
	_prop_materials["nectar"] = _make_mat(Color(0.98, 0.72, 0.16), 0.25, Color(0.96, 0.60, 0.08), 0.45)
	_prop_materials["prey"] = _make_mat(Color(0.76, 0.16, 0.22), 0.52)
	_prop_materials["berry"] = _make_mat(Color(0.84, 0.26, 0.44), 0.42)
	_prop_materials["soil"] = _make_mat(Color(0.64, 0.38, 0.22), 0.90)
	_prop_materials["stone"] = _make_mat(Color(0.58, 0.61, 0.66), 0.82)
	_prop_materials["leaves"] = _make_mat(Color(0.32, 0.68, 0.28), 0.75)
	_prop_materials["resin"] = _make_mat(Color(0.96, 0.58, 0.14), 0.28, Color(0.75, 0.38, 0.05), 0.35)
	_prop_materials["egg"] = _make_mat(Color(0.98, 0.94, 0.82), 0.42)
	_prop_materials["barracks"] = _make_mat(Color(0.76, 0.22, 0.18), 0.55)
	_prop_materials["queen_gold"] = _make_mat(Color(0.96, 0.76, 0.28), 0.32, Color(0.55, 0.38, 0.08), 0.28)

func _make_mat(col: Color, rough: float, emission: Color = Color.BLACK, e_energy: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if e_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = e_energy
	return m

func clear_all() -> void:
	for k in tiles.keys():
		var data: Dictionary = tiles[k]
		var n: Node3D = data.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
	tiles.clear()

func setup_starter_rooms(race_id: int) -> void:
	clear_all()
	current_race_id = race_id

	var q: Vector3i = GameConstants.QUEEN_POS

	# Designate Queen's Chamber (3x3 center floor)
	for x in range(q.x - 1, q.x + 2):
		for z in range(q.z - 1, q.z + 2):
			place_room_tile(Vector3i(x, q.y, z), GameConstants.RoomType.QUEEN_CHAMBER, true)

	# Starter alcove rooms tailored cleanly per race
	if race_id == GameConstants.AntRace.MUSHROOM:
		var f_cells: Array[Vector3i] = [
			Vector3i(q.x - 5, q.y, q.z - 1),
			Vector3i(q.x - 5, q.y, q.z),
			Vector3i(q.x - 5, q.y, q.z + 1),
		]
		for fc in f_cells:
			place_room_tile(fc, GameConstants.RoomType.FUNGUS_GARDEN, true)
			var td: Dictionary = tiles[fc]
			td["mulch"] = 6.0
			td["growth"] = 0.45
			td["ready_food"] = 1
			_rebuild_tile_props(fc, td)
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
	elif race_id == GameConstants.AntRace.NECTAR:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z - 1), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.RESOURCE_DEPOT, true)
	elif race_id == GameConstants.AntRace.VAMPIRE:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.BARRACKS, true)
	elif race_id == GameConstants.AntRace.RED:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.BARRACKS, true)
	else:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.RESOURCE_DEPOT, true)

	set_slice_y(current_slice_y)
	rooms_changed.emit()

func can_place_room(cell: Vector3i, rtype: int) -> bool:
	if not GameConstants.in_bounds(cell) or cell.y <= 0:
		return false
	if rtype == GameConstants.RoomType.NONE or not GameConstants.ROOM_INFO.has(rtype):
		return false
	if world != null:
		var vt: int = world.get_voxel_v(cell)
		if vt != GameConstants.VoxelType.AIR:
			return false
		if not world.is_solid(cell.x, cell.y - 1, cell.z):
			return false
	if tiles.has(cell):
		var cur_type: int = int((tiles[cell] as Dictionary).get("type", 0))
		if cur_type == GameConstants.RoomType.QUEEN_CHAMBER:
			return false
		if cur_type == rtype:
			return false
	return true

func place_room_tile(cell: Vector3i, rtype: int, force: bool = false) -> bool:
	if not force and not can_place_room(cell, rtype):
		return false
	if tiles.has(cell):
		remove_room_tile(cell, true)

	var node: Node3D = Node3D.new()
	node.name = "Room_%d_%d_%d" % [cell.x, cell.y, cell.z]
	var floor_y: float = world.get_exact_floor_y(float(cell.x) + 0.5, float(cell.z) + 0.5, cell.y) if world != null else float(cell.y)
	node.position = Vector3(float(cell.x) + 0.5, floor_y + 0.04, float(cell.z) + 0.5)
	add_child(node)

	var pad: MeshInstance3D = MeshInstance3D.new()
	pad.mesh = _pad_mesh
	pad.material_override = _pad_materials.get(rtype, _pad_materials[GameConstants.RoomType.FOOD_STORAGE])
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(pad)

	var props: Node3D = Node3D.new()
	props.name = "Props"
	node.add_child(props)

	var td: Dictionary = {
		"type": rtype,
		"node": node,
		"pad": pad,
		"props": props,
		"mulch": 0.0,
		"growth": 0.0,
		"ready_food": 0,
	}
	tiles[cell] = td
	if world != null:
		world.terrain_version += 1
	var chunk_ok: bool = world.is_cell_in_active_chunk(cell) if world != null else true
	node.visible = (cell.y <= current_slice_y) and chunk_ok
	_rebuild_tile_props(cell, td)
	rooms_changed.emit()
	return true

func remove_room_tile(cell: Vector3i, force: bool = false) -> bool:
	if not tiles.has(cell):
		return false
	var td: Dictionary = tiles[cell]
	if not force and int(td.get("type", 0)) == GameConstants.RoomType.QUEEN_CHAMBER:
		return false
	var node: Node3D = td.get("node") as Node3D
	if is_instance_valid(node):
		node.queue_free()
	tiles.erase(cell)
	if world != null:
		world.terrain_version += 1
	rooms_changed.emit()
	return true

func get_room_type_at(cell: Vector3i) -> int:
	if not tiles.has(cell):
		return GameConstants.RoomType.NONE
	return int((tiles[cell] as Dictionary).get("type", 0))

func get_room_cells(rtype: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		if int(td.get("type", 0)) == rtype:
			out.append(k as Vector3i)
	return out

func get_room_tile_count(rtype: int) -> int:
	var count: int = 0
	for k in tiles.keys():
		if int((tiles[k] as Dictionary).get("type", 0)) == rtype:
			count += 1
	return count

func get_drop_cell_for(res_key: String, from_pos: Vector3, drop_claims: Dictionary = {}) -> Vector3i:
	var target_room: int = GameConstants.RoomType.RESOURCE_DEPOT
	if res_key == "food":
		target_room = GameConstants.RoomType.FOOD_STORAGE
	elif res_key == "leaves":
		target_room = GameConstants.RoomType.RESOURCE_DEPOT

	var cands: Array[Vector3i] = get_room_cells(target_room)
	if cands.is_empty():
		cands = get_room_cells(GameConstants.RoomType.QUEEN_CHAMBER)
	if cands.is_empty():
		return GameConstants.QUEEN_POS

	var best: Vector3i = cands[0]
	var best_score: float = INF
	for c in cands:
		var d: float = Vector3(float(c.x) + 0.5, float(c.y), float(c.z) + 0.5).distance_squared_to(from_pos)
		var cl: int = int(drop_claims.get(c, 0))
		var score: float = d + float(cl * cl) * 18.0
		if score < best_score:
			best_score = score
			best = c
	return best

func compute_storage_caps(race_id: int) -> Dictionary:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var s_mult: float = float(race.get("storage_mult", 1.0))

	var food_cap: int = int(GameConstants.BASE_STORAGE["food"])
	var soil_cap: int = int(GameConstants.BASE_STORAGE["soil"])
	var stone_cap: int = int(GameConstants.BASE_STORAGE["stone"])
	var leaves_cap: int = int(GameConstants.BASE_STORAGE["leaves"])
	var resin_cap: int = int(GameConstants.BASE_STORAGE["resin"])
	var pop_cap: int = int(GameConstants.BASE_STORAGE["pop"])
	var soldier_cap: int = int(GameConstants.BASE_STORAGE["soldier"])

	var add_food: int = 0
	var add_soil: int = 0
	var add_stone: int = 0
	var add_leaves: int = 0
	var add_resin: int = 0

	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		var rtype: int = int(td.get("type", 0))
		var info: Dictionary = GameConstants.ROOM_INFO.get(rtype, {})
		add_food += int(info.get("storage_food", 0))
		add_soil += int(info.get("storage_soil", 0))
		add_stone += int(info.get("storage_stone", 0))
		add_leaves += int(info.get("storage_leaves", 0))
		add_resin += int(info.get("storage_resin", 0))
		pop_cap += int(info.get("pop_bonus", 0))
		soldier_cap += int(info.get("soldier_bonus", 0))

	# Race storage multiplier boosts ALL built room capacity (Black Ants: +25%)
	food_cap += int(round(float(add_food) * s_mult))
	soil_cap += int(round(float(add_soil) * s_mult))
	stone_cap += int(round(float(add_stone) * s_mult))
	leaves_cap += int(round(float(add_leaves) * s_mult))
	resin_cap += int(round(float(add_resin) * s_mult))

	return {
		"food": food_cap,
		"soil": soil_cap,
		"stone": stone_cap,
		"leaves": leaves_cap,
		"resin": resin_cap,
		"pop": pop_cap,
		"soldier": soldier_cap,
	}

# --- Fungus Garden Simulation ---
func get_fungus_tile_needing_food(claimed: Dictionary = {}) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var lowest_mulch: float = 6.5
	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
			continue
		var cell: Vector3i = k as Vector3i
		if int(claimed.get(cell, 0)) >= 1:
			continue
		var m: float = float(td.get("mulch", 0.0))
		if m < lowest_mulch:
			lowest_mulch = m
			best = cell
	return best

func get_fungus_tile_ready_to_harvest(claimed: Dictionary = {}) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_ready: int = 0
	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
			continue
		var rf: int = int(td.get("ready_food", 0))
		if rf <= 0:
			continue
		var cell: Vector3i = k as Vector3i
		if int(claimed.get(cell, 0)) >= 1:
			continue
		if rf > best_ready:
			best_ready = rf
			best = cell
	return best

func feed_tile(cell: Vector3i, amount: float) -> bool:
	if not tiles.has(cell):
		return false
	var td: Dictionary = tiles[cell]
	if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
		return false
	td["mulch"] = clampf(float(td.get("mulch", 0.0)) + amount, 0.0, 10.0)
	_rebuild_tile_props(cell, td)
	return true

func harvest_tile(cell: Vector3i, race_id: int) -> int:
	if not tiles.has(cell):
		return 0
	var td: Dictionary = tiles[cell]
	if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
		return 0
	var rf: int = int(td.get("ready_food", 0))
	if rf <= 0:
		return 0
	td["ready_food"] = rf - 1
	var race: Dictionary = AntRaceData.get_race(race_id)
	var yld: int = maxi(4, int(race.get("fungi_yield", 6)))
	_rebuild_tile_props(cell, td)
	fungus_harvested.emit(cell, yld)
	return yld

func tick_fungus(delta: float, race_id: int) -> void:
	var growth_rate: float = 0.14 if race_id == GameConstants.AntRace.MUSHROOM else 0.09
	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
			continue
		var mulch: float = float(td.get("mulch", 0.0))
		var rf: int = int(td.get("ready_food", 0))
		if mulch > 0.01 and rf < 3:
			var g: float = float(td.get("growth", 0.0)) + delta * growth_rate
			mulch = maxf(0.0, mulch - delta * 0.22)
			if g >= 1.0:
				g -= 1.0
				rf += 1
				td["ready_food"] = rf
				td["mulch"] = mulch
				td["growth"] = g
				_rebuild_tile_props(k as Vector3i, td)
			else:
				td["mulch"] = mulch
				td["growth"] = g

func update_stockpile_visuals(delta: float, resources: Dictionary, caps: Dictionary) -> void:
	_visual_refresh_timer += delta
	if _visual_refresh_timer < 0.85:
		return
	_visual_refresh_timer = 0.0

	var food_ratio: float = float(resources.get("food", 0)) / maxf(1.0, float(caps.get("food", 1)))
	var mat_ratio: float = (
		float(resources.get("soil", 0)) / maxf(1.0, float(caps.get("soil", 1)))
		+ float(resources.get("stone", 0)) / maxf(1.0, float(caps.get("stone", 1)))
		+ float(resources.get("resin", 0)) / maxf(1.0, float(caps.get("resin", 1)))
	) / 3.0

	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		var rtype: int = int(td.get("type", 0))
		var props: Node3D = td.get("props") as Node3D
		if not is_instance_valid(props):
			continue
		if rtype == GameConstants.RoomType.FOOD_STORAGE:
			var s: float = clampf(0.35 + food_ratio * 0.90, 0.25, 1.25)
			props.scale = Vector3(s, s, s)
			props.visible = float(resources.get("food", 0)) > 0.5
		elif rtype == GameConstants.RoomType.RESOURCE_DEPOT:
			var s2: float = clampf(0.35 + mat_ratio * 0.90, 0.25, 1.25)
			props.scale = Vector3(s2, s2, s2)
			props.visible = true
		elif rtype == GameConstants.RoomType.FUNGUS_GARDEN:
			_rebuild_tile_props(k as Vector3i, td)

func _rebuild_tile_props(cell: Vector3i, td: Dictionary) -> void:
	var props: Node3D = td.get("props") as Node3D
	if not is_instance_valid(props):
		return
	for ch in props.get_children():
		ch.queue_free()

	var rtype: int = int(td.get("type", 0))
	match rtype:
		GameConstants.RoomType.QUEEN_CHAMBER:
			if cell == GameConstants.QUEEN_POS:
				# Decorative royal amber pedestal rim markers at corners
				for ox in [-0.36, 0.36]:
					for oz in [-0.36, 0.36]:
						var m: MeshInstance3D = MeshInstance3D.new()
						m.mesh = _prop_meshes["crystal"]
						m.material_override = _prop_materials["queen_gold"]
						m.scale = Vector3(0.45, 0.45, 0.45)
						m.position = Vector3(ox, 0.08, oz)
						props.add_child(m)

		GameConstants.RoomType.FOOD_STORAGE:
			var race: Dictionary = AntRaceData.get_race(current_race_id)
			var style: String = str(race.get("food_prop_style", "mixed"))
			var offsets: Array[Vector3] = [
				Vector3(-0.20, 0.14, -0.18),
				Vector3(0.20, 0.14, -0.14),
				Vector3(0.0, 0.16, 0.18),
			]
			for i in range(offsets.size()):
				var m: MeshInstance3D = MeshInstance3D.new()
				if style == "mushroom":
					m.mesh = _prop_meshes["cap"]
					m.material_override = _prop_materials["mushroom_cap"]
					m.scale = Vector3(0.7, 0.85, 0.7)
				elif style == "nectar":
					m.mesh = _prop_meshes["orb"]
					m.material_override = _prop_materials["nectar"]
					m.scale = Vector3(0.95, 1.05, 0.95)
				elif style == "prey":
					m.mesh = _prop_meshes["orb"]
					m.material_override = _prop_materials["prey"]
					m.scale = Vector3(0.85, 0.75, 1.05)
				elif style == "raider":
					m.mesh = _prop_meshes["orb"]
					m.material_override = _prop_materials["berry" if i % 2 == 0 else "prey"]
					m.scale = Vector3(0.85, 0.80, 0.85)
				else:
					m.mesh = _prop_meshes["orb" if i != 1 else "crate"]
					m.material_override = _prop_materials["nectar" if i == 0 else ("berry" if i == 1 else "mushroom_cap")]
					m.scale = Vector3(0.78, 0.78, 0.78)
				m.position = offsets[i]
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(m)

		GameConstants.RoomType.RESOURCE_DEPOT:
			var specs: Array = [
				{"mesh": "crate", "mat": "soil", "pos": Vector3(-0.22, 0.12, -0.18)},
				{"mesh": "crate", "mat": "stone", "pos": Vector3(0.22, 0.12, -0.16)},
				{"mesh": "crystal", "mat": "resin", "pos": Vector3(0.18, 0.18, 0.20)},
				{"mesh": "orb", "mat": "leaves", "pos": Vector3(-0.18, 0.12, 0.18)},
			]
			for sp in specs:
				var m: MeshInstance3D = MeshInstance3D.new()
				m.mesh = _prop_meshes[sp["mesh"]]
				m.material_override = _prop_materials[sp["mat"]]
				m.position = sp["pos"]
				m.scale = Vector3(0.85, 0.85, 0.85)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(m)

		GameConstants.RoomType.FUNGUS_GARDEN:
			var mulch: float = float(td.get("mulch", 0.0))
			var growth: float = float(td.get("growth", 0.0))
			var ready: int = int(td.get("ready_food", 0))

			# Leaf mulch bed if fed
			if mulch > 0.2:
				var bed: MeshInstance3D = MeshInstance3D.new()
				bed.mesh = _prop_meshes["crate"]
				bed.material_override = _prop_materials["leaves"]
				bed.scale = Vector3(3.0, 0.25 + clampf(mulch / 10.0, 0.0, 0.5), 3.0)
				bed.position = Vector3(0.0, 0.06, 0.0)
				props.add_child(bed)

			# Growing pinheads / mature glowing mushrooms
			var mush_count: int = maxi(ready, 1 if growth > 0.15 else 0)
			var spots: Array[Vector3] = [
				Vector3(-0.20, 0.08, -0.14),
				Vector3(0.18, 0.08, 0.10),
				Vector3(-0.04, 0.08, 0.22),
			]
			for i in range(mini(mush_count, 3)):
				var is_mature: bool = (i < ready)
				var sc: float = 1.0 if is_mature else (0.35 + growth * 0.55)
				var st: MeshInstance3D = MeshInstance3D.new()
				st.mesh = _prop_meshes["stalk"]
				st.material_override = _prop_materials["stalk"]
				st.scale = Vector3(sc, sc, sc)
				st.position = spots[i] + Vector3(0.0, 0.18 * sc, 0.0)
				st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(st)

				var cp: MeshInstance3D = MeshInstance3D.new()
				cp.mesh = _prop_meshes["cap"]
				cp.material_override = _prop_materials["mushroom_cap" if is_mature else "mushroom_pin"]
				cp.scale = Vector3(sc, sc, sc)
				cp.position = spots[i] + Vector3(0.0, 0.36 * sc, 0.0)
				cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(cp)

		GameConstants.RoomType.NURSERY:
			var epos: Array[Vector3] = [
				Vector3(-0.18, 0.12, -0.12),
				Vector3(0.16, 0.12, -0.10),
				Vector3(0.0, 0.12, 0.18),
			]
			for ep in epos:
				var e: MeshInstance3D = MeshInstance3D.new()
				e.mesh = _prop_meshes["egg"]
				e.material_override = _prop_materials["egg"]
				e.rotation = Vector3(0.3, randf() * TAU, 0.2)
				e.position = ep
				e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(e)

		GameConstants.RoomType.BARRACKS:
			var p: MeshInstance3D = MeshInstance3D.new()
			p.mesh = _prop_meshes["pillar"]
			p.material_override = _prop_materials["barracks"]
			p.position = Vector3(-0.28, 0.28, -0.28)
			props.add_child(p)
			var cr: MeshInstance3D = MeshInstance3D.new()
			cr.mesh = _prop_meshes["crystal"]
			cr.material_override = _prop_materials["barracks"]
			cr.scale = Vector3(0.6, 0.8, 0.6)
			cr.position = Vector3(-0.28, 0.62, -0.28)
			props.add_child(cr)

func set_slice_y(y: int) -> void:
	current_slice_y = y
	update_chunk_visibility(world)

func update_chunk_visibility(p_world: VoxelWorld = null) -> void:
	var w: VoxelWorld = p_world if p_world != null else world
	for k in tiles.keys():
		var cell: Vector3i = k as Vector3i
		var td: Dictionary = tiles[k]
		var n: Node3D = td.get("node") as Node3D
		if is_instance_valid(n):
			var c_ok: bool = w.is_cell_in_active_chunk(cell) if w != null else true
			n.visible = (cell.y <= current_slice_y) and c_ok

func get_stats_summary() -> Dictionary:
	return {
		"food_tiles": get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE),
		"depot_tiles": get_room_tile_count(GameConstants.RoomType.RESOURCE_DEPOT),
		"fungus_tiles": get_room_tile_count(GameConstants.RoomType.FUNGUS_GARDEN),
		"nursery_tiles": get_room_tile_count(GameConstants.RoomType.NURSERY),
		"barracks_tiles": get_room_tile_count(GameConstants.RoomType.BARRACKS),
	}
