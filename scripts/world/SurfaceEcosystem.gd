class_name SurfaceEcosystem
extends Node3D

var world: VoxelWorld
var current_slice_y: int = GameConstants.WORLD_Y - 1

# Array of dicts: {"id": int, "type": int, "cell": Vector3i, "charges": float, "max_charges": float, "regrow": float, "node": Node3D, "visual": Node3D}
var harvest_nodes: Array[Dictionary] = []
var decor_items: Array[Dictionary] = [] # {"cell": Vector3i, "node": Node3D}
var decor_root: Node3D
var _next_id: int = 1
var _meshes: Dictionary = {}
var _mats: Dictionary = {}

func _init(p_world: VoxelWorld = null) -> void:
	world = p_world
	_setup_assets()

func _setup_assets() -> void:
	var stem: CylinderMesh = CylinderMesh.new()
	stem.top_radius = 0.04
	stem.bottom_radius = 0.06
	stem.height = 0.45
	stem.radial_segments = 5
	_meshes["stem"] = stem

	var petal: CylinderMesh = CylinderMesh.new()
	petal.top_radius = 0.28
	petal.bottom_radius = 0.14
	petal.height = 0.14
	petal.radial_segments = 6
	_meshes["petal"] = petal

	var berry: SphereMesh = SphereMesh.new()
	berry.radius = 0.20
	berry.height = 0.36
	berry.radial_segments = 7
	berry.rings = 4
	_meshes["berry"] = berry

	var bush: SphereMesh = SphereMesh.new()
	bush.radius = 0.42
	bush.height = 0.58
	bush.radial_segments = 7
	bush.rings = 4
	_meshes["bush"] = bush

	var leaf_blade: BoxMesh = BoxMesh.new()
	leaf_blade.size = Vector3(0.45, 0.08, 0.24)
	_meshes["leaf"] = leaf_blade

	var trunk: CylinderMesh = CylinderMesh.new()
	trunk.top_radius = 0.22
	trunk.bottom_radius = 0.34
	trunk.height = 2.4
	trunk.radial_segments = 6
	_meshes["trunk"] = trunk

	var canopy: CylinderMesh = CylinderMesh.new()
	canopy.top_radius = 0.15
	canopy.bottom_radius = 1.45
	canopy.height = 2.2
	canopy.radial_segments = 7
	_meshes["canopy"] = canopy

	var rock: BoxMesh = BoxMesh.new()
	rock.size = Vector3(0.85, 0.65, 0.78)
	_meshes["rock"] = rock

	var crystal: PrismMesh = PrismMesh.new()
	crystal.size = Vector3(0.32, 0.55, 0.32)
	_meshes["crystal"] = crystal

	_mats["stem"] = _mat(Color(0.24, 0.56, 0.22), 0.85)
	_mats["flower_pink"] = _mat(Color(0.98, 0.46, 0.68), 0.55, Color(0.75, 0.22, 0.42), 0.25)
	_mats["flower_gold"] = _mat(Color(1.00, 0.82, 0.22), 0.45, Color(0.85, 0.58, 0.08), 0.32)
	_mats["flower_violet"] = _mat(Color(0.70, 0.46, 0.96), 0.52, Color(0.42, 0.22, 0.72), 0.28)
	_mats["bush"] = _mat(Color(0.20, 0.48, 0.19), 0.86)
	_mats["fruit_red"] = _mat(Color(0.92, 0.22, 0.24), 0.38)
	_mats["fruit_orange"] = _mat(Color(0.98, 0.56, 0.14), 0.38)
	_mats["leaf"] = _mat(Color(0.34, 0.72, 0.26), 0.72)
	_mats["trunk"] = _mat(Color(0.36, 0.24, 0.14), 0.92)
	_mats["canopy"] = _mat(Color(0.18, 0.44, 0.20), 0.88)
	_mats["rock"] = _mat(Color(0.50, 0.51, 0.55), 0.90)
	_mats["resin"] = _mat(Color(0.96, 0.60, 0.14), 0.26, Color(0.82, 0.40, 0.06), 0.45)

func _mat(col: Color, rough: float, emission: Color = Color.BLACK, e_energy: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if e_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = e_energy
	return m

func clear_all() -> void:
	for hn in harvest_nodes:
		var n: Node3D = hn.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
	harvest_nodes.clear()
	decor_items.clear()
	if is_instance_valid(decor_root):
		decor_root.queue_free()
		decor_root = null

func populate(seed_val: int = 4219) -> void:
	clear_all()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_val + 1337

	decor_root = Node3D.new()
	decor_root.name = "SurfaceDecor"
	add_child(decor_root)

	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS

	var used_cells: Dictionary = {}
	# Reserve anthill entrance zone
	for x in range(ent.x - 4, ent.x + 5):
		for z in range(ent.z - 3, ent.z + 5):
			used_cells[Vector2i(x, z)] = true

	# Perimeter low-poly trees & boulders across the 96x96 forest diorama
	for _i in range(90):
		var tx: int = rng.randi_range(2, GameConstants.WORLD_X - 3)
		var tz: int = rng.randi_range(2, GameConstants.WORLD_Z - 3)
		var d: float = Vector2(float(tx) - float(q.x), float(tz) - float(q.z)).length()
		if d < 16.0 or used_cells.has(Vector2i(tx, tz)):
			continue
		used_cells[Vector2i(tx, tz)] = true
		_spawn_tree(tx, tz, rng)

	for _i in range(55):
		var rx: int = rng.randi_range(3, GameConstants.WORLD_X - 4)
		var rz: int = rng.randi_range(3, GameConstants.WORLD_Z - 4)
		var d2: float = Vector2(float(rx) - float(q.x), float(rz) - float(q.z)).length()
		if d2 < 12.0 or used_cells.has(Vector2i(rx, rz)):
			continue
		used_cells[Vector2i(rx, rz)] = true
		_spawn_rock(rx, rz, rng)

	# Interactive harvestable nodes spanning near/mid & outer forest rings
	_spawn_cluster(GameConstants.SurfaceNodeType.FLOWER, 22, used_cells, rng, 20, 24.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.FLOWER, 30, used_cells, rng, 20, 42.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.FRUIT_BUSH, 18, used_cells, rng, 16, 24.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.FRUIT_BUSH, 22, used_cells, rng, 16, 42.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.LEAF_SHRUB, 22, used_cells, rng, 22, 24.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.LEAF_SHRUB, 30, used_cells, rng, 22, 42.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.RESIN_ROOT, 14, used_cells, rng, 16, 24.0)
	_spawn_cluster(GameConstants.SurfaceNodeType.RESIN_ROOT, 16, used_cells, rng, 16, 42.0)

	# Guaranteed rich starter ring right outside entrance to prevent early food soft-lock
	_spawn_node_forced(GameConstants.SurfaceNodeType.FLOWER, ent.x - 2, ent.z - 3, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FLOWER, ent.x - 4, ent.z - 4, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.LEAF_SHRUB, ent.x + 2, ent.z - 3, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.LEAF_SHRUB, ent.x + 4, ent.z - 4, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FRUIT_BUSH, ent.x - 3, ent.z - 2, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FRUIT_BUSH, ent.x + 3, ent.z - 5, used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.RESIN_ROOT, ent.x + 3, ent.z - 2, used_cells, rng)

	set_slice_y(current_slice_y)

func _spawn_cluster(ntype: int, count: int, used: Dictionary, rng: RandomNumberGenerator, max_c: int, max_dist: float) -> void:
	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var placed: int = 0
	var attempts: int = 0
	while placed < count and attempts < count * 20:
		attempts += 1
		var x: int = rng.randi_range(4, GameConstants.WORLD_X - 5)
		var z: int = rng.randi_range(4, GameConstants.WORLD_Z - 5)
		var d: float = Vector2(float(x) - float(ent.x), float(z) - float(ent.z)).length()
		if d < 3.5 or d > max_dist:
			continue
		if used.has(Vector2i(x, z)):
			continue
		used[Vector2i(x, z)] = true
		_create_harvest_node(ntype, x, z, float(max_c), rng)
		placed += 1

func _spawn_node_forced(ntype: int, x: int, z: int, used: Dictionary, rng: RandomNumberGenerator) -> void:
	if used.has(Vector2i(x, z)):
		return
	used[Vector2i(x, z)] = true
	_create_harvest_node(ntype, x, z, 14.0, rng)

func _create_harvest_node(ntype: int, x: int, z: int, max_charges: float, rng: RandomNumberGenerator) -> void:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var cell: Vector3i = Vector3i(x, sy + 1, z)
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)

	var root: Node3D = Node3D.new()
	root.position = Vector3(float(x) + 0.5, fy, float(z) + 0.5)
	add_child(root)

	var vis: Node3D = Node3D.new()
	root.add_child(vis)

	match ntype:
		GameConstants.SurfaceNodeType.FLOWER:
			var f_keys: Array[String] = ["flower_pink", "flower_gold", "flower_violet"]
			var f_mat: StandardMaterial3D = _mats[f_keys[rng.randi_range(0, 2)]]
			for i in range(3):
				var ang: float = float(i) * TAU / 3.0 + rng.randf() * 0.6
				var dist: float = rng.randf_range(0.12, 0.28)
				var s: MeshInstance3D = MeshInstance3D.new()
				s.mesh = _meshes["stem"]
				s.material_override = _mats["stem"]
				s.position = Vector3(cos(ang) * dist, 0.22, sin(ang) * dist)
				s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vis.add_child(s)

				var p: MeshInstance3D = MeshInstance3D.new()
				p.mesh = _meshes["petal"]
				p.material_override = f_mat
				p.position = Vector3(cos(ang) * dist, 0.45, sin(ang) * dist)
				p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vis.add_child(p)

		GameConstants.SurfaceNodeType.FRUIT_BUSH:
			var b: MeshInstance3D = MeshInstance3D.new()
			b.mesh = _meshes["bush"]
			b.material_override = _mats["bush"]
			b.position = Vector3(0.0, 0.26, 0.0)
			b.scale = Vector3(1.1, 0.85, 1.1)
			vis.add_child(b)
			var fmat: StandardMaterial3D = _mats["fruit_red" if rng.randf() > 0.4 else "fruit_orange"]
			for i in range(4):
				var a: float = float(i) * TAU / 4.0 + 0.4
				var fr: MeshInstance3D = MeshInstance3D.new()
				fr.mesh = _meshes["berry"]
				fr.material_override = fmat
				fr.position = Vector3(cos(a) * 0.34, 0.34 + rng.randf() * 0.16, sin(a) * 0.34)
				fr.scale = Vector3(0.75, 0.75, 0.75)
				fr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vis.add_child(fr)

		GameConstants.SurfaceNodeType.LEAF_SHRUB:
			for i in range(5):
				var a: float = float(i) * TAU / 5.0
				var lf: MeshInstance3D = MeshInstance3D.new()
				lf.mesh = _meshes["leaf"]
				lf.material_override = _mats["leaf"]
				lf.position = Vector3(cos(a) * 0.22, 0.18 + (i % 2) * 0.12, sin(a) * 0.22)
				lf.rotation = Vector3(0.35, a, 0.25)
				lf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				vis.add_child(lf)
			var core: MeshInstance3D = MeshInstance3D.new()
			core.mesh = _meshes["bush"]
			core.material_override = _mats["leaf"]
			core.position = Vector3(0.0, 0.22, 0.0)
			core.scale = Vector3(0.62, 0.62, 0.62)
			vis.add_child(core)

		GameConstants.SurfaceNodeType.RESIN_ROOT:
			var t: MeshInstance3D = MeshInstance3D.new()
			t.mesh = _meshes["trunk"]
			t.material_override = _mats["trunk"]
			t.scale = Vector3(0.7, 0.32, 0.7)
			t.position = Vector3(0.0, 0.36, 0.0)
			vis.add_child(t)
			for i in range(3):
				var a: float = float(i) * TAU / 3.0
				var cr: MeshInstance3D = MeshInstance3D.new()
				cr.mesh = _meshes["crystal"]
				cr.material_override = _mats["resin"]
				cr.position = Vector3(cos(a) * 0.26, 0.28, sin(a) * 0.26)
				cr.rotation = Vector3(rng.randf_range(-0.2, 0.2), a, rng.randf_range(-0.2, 0.2))
				vis.add_child(cr)

	harvest_nodes.append({
		"id": _next_id,
		"type": ntype,
		"cell": cell,
		"charges": max_charges,
		"max_charges": max_charges,
		"regrow": 0.0,
		"node": root,
		"visual": vis,
	})
	_next_id += 1

func _spawn_tree(x: int, z: int, rng: RandomNumberGenerator) -> void:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)
	var g: Node3D = Node3D.new()
	g.position = Vector3(float(x) + 0.5, fy, float(z) + 0.5)
	var sc: float = rng.randf_range(0.85, 1.35)
	g.scale = Vector3(sc, sc, sc)

	var tr: MeshInstance3D = MeshInstance3D.new()
	tr.mesh = _meshes["trunk"]
	tr.material_override = _mats["trunk"]
	tr.position = Vector3(0.0, 1.2, 0.0)
	g.add_child(tr)

	var c1: MeshInstance3D = MeshInstance3D.new()
	c1.mesh = _meshes["canopy"]
	c1.material_override = _mats["canopy"]
	c1.position = Vector3(0.0, 2.7, 0.0)
	g.add_child(c1)

	var c2: MeshInstance3D = MeshInstance3D.new()
	c2.mesh = _meshes["canopy"]
	c2.material_override = _mats["canopy"]
	c2.scale = Vector3(0.75, 0.78, 0.75)
	c2.position = Vector3(0.0, 3.8, 0.0)
	g.add_child(c2)

	decor_root.add_child(g)
	decor_items.append({"cell": Vector3i(x, sy + 1, z), "node": g})

func _spawn_rock(x: int, z: int, rng: RandomNumberGenerator) -> void:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)
	var r: MeshInstance3D = MeshInstance3D.new()
	r.mesh = _meshes["rock"]
	r.material_override = _mats["rock"]
	var sc: float = rng.randf_range(0.65, 1.25)
	r.scale = Vector3(sc, sc * rng.randf_range(0.7, 1.15), sc)
	r.rotation = Vector3(rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15))
	r.position = Vector3(float(x) + 0.5, fy + 0.22 * sc, float(z) + 0.5)
	decor_root.add_child(r)
	decor_items.append({"cell": Vector3i(x, sy + 1, z), "node": r})

func find_nearest_node(allowed_types: Array[int], from_pos: Vector3, node_claims: Dictionary = {}, max_per_node: int = 2) -> Dictionary:
	var best_idx: int = -1
	var best_score: float = INF
	for i in range(harvest_nodes.size()):
		var hn: Dictionary = harvest_nodes[i]
		if float(hn["charges"]) < 1.0:
			continue
		if not allowed_types.has(int(hn["type"])):
			continue
		var c: Vector3i = hn["cell"] as Vector3i
		var p: Vector3 = Vector3(float(c.x) + 0.5, float(c.y), float(c.z) + 0.5)
		var d: float = p.distance_squared_to(from_pos)
		var cl: int = int(node_claims.get(int(hn["id"]), 0))
		var score: float = d + float(cl * cl) * 160.0
		if cl >= max_per_node:
			score += 2000.0 * float(cl - max_per_node + 1)
		if score < best_score:
			best_score = score
			best_idx = i
	if best_idx >= 0:
		return harvest_nodes[best_idx]
	return {}

func harvest_from_node(node_id: int, amount: float) -> Dictionary:
	for i in range(harvest_nodes.size()):
		var hn: Dictionary = harvest_nodes[i]
		if int(hn["id"]) != node_id:
			continue
		var avail: float = float(hn["charges"])
		if avail <= 0.0:
			return {}
		var taken: float = minf(avail, amount)
		hn["charges"] = avail - taken
		_update_node_scale(hn)
		var ntype: int = int(hn["type"])
		var res_key: String = "food"
		if ntype == GameConstants.SurfaceNodeType.LEAF_SHRUB:
			res_key = "leaves"
		elif ntype == GameConstants.SurfaceNodeType.RESIN_ROOT:
			res_key = "resin"
		return {"res_key": res_key, "amount": taken, "node_type": ntype}
	return {}

func _update_node_scale(hn: Dictionary) -> void:
	var vis: Node3D = hn.get("visual") as Node3D
	if not is_instance_valid(vis):
		return
	var ratio: float = float(hn["charges"]) / maxf(1.0, float(hn["max_charges"]))
	var s: float = clampf(0.28 + ratio * 0.72, 0.28, 1.0)
	vis.scale = Vector3(s, s, s)

func tick(delta: float) -> void:
	for hn in harvest_nodes:
		var ch: float = float(hn["charges"])
		var mx: float = float(hn["max_charges"])
		if ch < mx:
			hn["charges"] = minf(mx, ch + delta * 0.24)
			_update_node_scale(hn)

func set_slice_y(y: int) -> void:
	current_slice_y = y
	update_chunk_visibility(world)

func update_chunk_visibility(p_world: VoxelWorld = null) -> void:
	var w: VoxelWorld = p_world if p_world != null else world
	var show_surface: bool = (current_slice_y >= GameConstants.SURFACE_Y)
	if is_instance_valid(decor_root):
		decor_root.visible = show_surface
	for d in decor_items:
		var n: Node3D = d.get("node") as Node3D
		var c: Vector3i = d.get("cell") as Vector3i
		if is_instance_valid(n):
			var c_ok: bool = w.is_cell_in_active_chunk(c) if w != null else true
			n.visible = show_surface and c_ok
	for hn in harvest_nodes:
		var c2: Vector3i = hn["cell"] as Vector3i
		var n2: Node3D = hn.get("node") as Node3D
		if is_instance_valid(n2):
			var c_ok2: bool = w.is_cell_in_active_chunk(c2) if w != null else true
			n2.visible = (c2.y <= current_slice_y + 1 and show_surface and c_ok2)
