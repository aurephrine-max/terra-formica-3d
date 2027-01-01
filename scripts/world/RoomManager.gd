class_name RoomManager
extends Node3D

signal rooms_changed()
signal fungus_harvested(cell: Vector3i, amount: int)

var world: VoxelWorld
var current_race_id: int = GameConstants.AntRace.BLACK
var current_slice_y: int = GameConstants.WORLD_Y - 1

# Vector3i -> {"type": int, "node": Node3D, "props": Node3D, "mulch": float, "growth": float, "ready_food": int}
var tiles: Dictionary = {}

# Merged connected same-type rooms on the same Y floor
var merged_rooms: Array[Dictionary] = [] # {"id": int, "type": int, "y": int, "cells": Array[Vector3i], "floor_node": MeshInstance3D}
var tile_to_room_id: Dictionary = {} # Vector3i -> int
var _merged_floors_root: Node3D
var _merged_floor_mat: StandardMaterial3D
var _next_room_id: int = 1
var _defer_merge: bool = false

# Shared low-poly meshes & materials
var _pad_materials: Dictionary = {}
var _prop_meshes: Dictionary = {}
var _prop_materials: Dictionary = {}
var _visual_refresh_timer: float = 0.0
var _stockpiles_dirty: bool = true
var _room_y_mask: int = 0
var _farm_cells: Array[Vector3i] = []
var rooms_version: int = 0
var _snap_rooms_ver: int = -1
var _snap_room_cells: Dictionary = {}

func get_readonly_room_cells() -> Dictionary:
	if _snap_rooms_ver != rooms_version:
		var d: Dictionary = {}
		for k in tiles.keys():
			d[k] = true
		_snap_room_cells = d
		_snap_rooms_ver = rooms_version
	return _snap_room_cells

func has_rooms_on_layer(y: int) -> bool:
	return y >= 0 and y < 30 and ((_room_y_mask & (1 << y)) != 0)

func _rebuild_room_caches() -> void:
	_room_y_mask = 0
	_farm_cells.clear()
	for k in tiles.keys():
		var c: Vector3i = k as Vector3i
		if c.y >= 0 and c.y < 30:
			_room_y_mask |= (1 << c.y)
		if int((tiles[k] as Dictionary).get("type", 0)) == GameConstants.RoomType.FUNGUS_GARDEN:
			_farm_cells.append(c)

func mark_stockpiles_dirty() -> void:
	_stockpiles_dirty = true

const MERGE_DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0),
	Vector3i(-1, 0, 0),
	Vector3i(0, 0, 1),
	Vector3i(0, 0, -1),
]

func _init(p_world: VoxelWorld = null) -> void:
	world = p_world
	_setup_shared_assets()

func _bake_open_crate(sz: Vector3) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx: float = sz.x * 0.5
	var hy: float = sz.y * 0.5
	var hz: float = sz.z * 0.5
	var v000: Vector3 = Vector3(-hx, -hy, -hz)
	var v100: Vector3 = Vector3(hx, -hy, -hz)
	var v101: Vector3 = Vector3(hx, -hy, hz)
	var v001: Vector3 = Vector3(-hx, -hy, hz)
	var v010: Vector3 = Vector3(-hx, hy, -hz)
	var v110: Vector3 = Vector3(hx, hy, -hz)
	var v111: Vector3 = Vector3(hx, hy, hz)
	var v011: Vector3 = Vector3(-hx, hy, hz)
	for f in [
		[v010, v110, v111, v011, Vector3.UP],
		[v111, v110, v100, v101, Vector3.RIGHT],
		[v010, v011, v001, v000, Vector3.LEFT],
		[v011, v111, v101, v001, Vector3.BACK],
		[v110, v010, v000, v100, Vector3.FORWARD],
	]:
		var n: Vector3 = f[4] as Vector3
		st.set_normal(n); st.add_vertex(f[0] as Vector3)
		st.set_normal(n); st.add_vertex(f[1] as Vector3)
		st.set_normal(n); st.add_vertex(f[2] as Vector3)
		st.set_normal(n); st.add_vertex(f[0] as Vector3)
		st.set_normal(n); st.add_vertex(f[2] as Vector3)
		st.set_normal(n); st.add_vertex(f[3] as Vector3)
	return st.commit()

func _bake_tri_pyramid(w: float, h: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = w * 0.55
	var apex: Vector3 = Vector3(0.0, h * 0.5, 0.0)
	var b0: Vector3 = Vector3(r, -h * 0.5, 0.0)
	var b1: Vector3 = Vector3(-r * 0.5, -h * 0.5, r * 0.866)
	var b2: Vector3 = Vector3(-r * 0.5, -h * 0.5, -r * 0.866)
	for pr in [[b0, b1], [b1, b2], [b2, b0]]:
		var v0: Vector3 = pr[0] as Vector3
		var v1: Vector3 = pr[1] as Vector3
		var n: Vector3 = (v1 - apex).cross(v0 - apex).normalized()
		st.set_normal(n); st.add_vertex(apex)
		st.set_normal(n); st.add_vertex(v1)
		st.set_normal(n); st.add_vertex(v0)
	st.set_normal(Vector3.DOWN); st.add_vertex(b0)
	st.set_normal(Vector3.DOWN); st.add_vertex(b2)
	st.set_normal(Vector3.DOWN); st.add_vertex(b1)
	return st.commit()

func _setup_shared_assets() -> void:
	var fnl: FastNoiseLite = FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = 0.14
	fnl.fractal_octaves = 2
	var n_img: Image = fnl.get_seamless_image(64, 64)
	n_img.bump_map_to_normal_map(1.25)
	var room_normal_tex: ImageTexture = ImageTexture.create_from_image(n_img)

	_merged_floor_mat = StandardMaterial3D.new()
	_merged_floor_mat.vertex_color_use_as_albedo = true
	_merged_floor_mat.roughness = 0.72
	_merged_floor_mat.metallic = 0.06
	_merged_floor_mat.normal_enabled = true
	_merged_floor_mat.normal_texture = room_normal_tex
	_merged_floor_mat.normal_scale = 0.42
	_merged_floor_mat.uv1_triplanar = true
	_merged_floor_mat.uv1_scale = Vector3(1.5, 1.5, 1.5)
	_merged_floor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL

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
	stalk.radial_segments = 3
	stalk.rings = 0
	stalk.cap_top = false
	stalk.cap_bottom = false
	_prop_meshes["stalk"] = stalk

	var cap: CylinderMesh = CylinderMesh.new()
	cap.top_radius = 0.04
	cap.bottom_radius = 0.22
	cap.height = 0.16
	cap.radial_segments = 4
	cap.rings = 0
	cap.cap_bottom = false
	_prop_meshes["cap"] = cap

	var orb: SphereMesh = SphereMesh.new()
	orb.radius = 0.16
	orb.height = 0.28
	orb.radial_segments = 4
	orb.rings = 1
	_prop_meshes["orb"] = orb

	_prop_meshes["crate"] = _bake_open_crate(Vector3(0.24, 0.20, 0.24))
	_prop_meshes["crystal"] = _bake_tri_pyramid(0.22, 0.32)

	var egg: SphereMesh = SphereMesh.new()
	egg.radius = 0.11
	egg.height = 0.24
	egg.radial_segments = 4
	egg.rings = 1
	_prop_meshes["egg"] = egg

	var pillar: CylinderMesh = CylinderMesh.new()
	pillar.top_radius = 0.09
	pillar.bottom_radius = 0.13
	pillar.height = 0.56
	pillar.radial_segments = 4
	pillar.rings = 0
	pillar.cap_top = false
	pillar.cap_bottom = false
	_prop_meshes["pillar"] = pillar

	_prop_materials["stalk"] = _make_mat(Color(0.88, 0.85, 0.76), 0.78)
	_prop_materials["mushroom_cap"] = _make_mat(Color(0.28, 0.86, 0.56), 0.32, Color(0.14, 0.55, 0.32), 0.58, true)
	_prop_materials["mushroom_pin"] = _make_mat(Color(0.68, 0.82, 0.72), 0.65)
	_prop_materials["nectar"] = _make_mat(Color(0.98, 0.72, 0.16), 0.18, Color(0.96, 0.60, 0.08), 0.50, true)
	_prop_materials["prey"] = _make_mat(Color(0.76, 0.16, 0.22), 0.44)
	_prop_materials["berry"] = _make_mat(Color(0.84, 0.26, 0.44), 0.30, Color.BLACK, 0.0, true)
	_prop_materials["soil"] = _make_mat(Color(0.64, 0.38, 0.22), 0.90)
	_prop_materials["stone"] = _make_mat(Color(0.58, 0.61, 0.66), 0.82)
	_prop_materials["leaves"] = _make_mat(Color(0.32, 0.68, 0.28), 0.75)
	_prop_materials["resin"] = _make_mat(Color(0.96, 0.58, 0.14), 0.20, Color(0.75, 0.38, 0.05), 0.42, true)
	_prop_materials["egg"] = _make_mat(Color(0.98, 0.94, 0.82), 0.38)
	_prop_materials["barracks"] = _make_mat(Color(0.76, 0.22, 0.18), 0.50)
	_prop_materials["queen_gold"] = _make_mat(Color(0.96, 0.76, 0.28), 0.22, Color(0.55, 0.38, 0.08), 0.34, true)
	_prop_materials["humus"] = _make_mat(Color(0.28, 0.20, 0.14), 0.94)
	_prop_materials["moss"] = _make_mat(Color(0.42, 0.58, 0.24), 0.82)
	_prop_materials["brood_rim"] = _make_mat(Color(0.62, 0.14, 0.20), 0.62)
	_prop_materials["pen_rail"] = _make_mat(Color(0.52, 0.28, 0.14), 0.78)
	_prop_materials["spore_glow"] = _make_mat(Color(0.26, 0.90, 0.56), 0.28, Color(0.14, 0.64, 0.34), 0.60, true)
	_prop_materials["blood_ruby"] = _make_mat(Color(0.88, 0.12, 0.22), 0.18, Color(0.64, 0.08, 0.14), 0.60, true)
	_prop_materials["steel_blue"] = _make_mat(Color(0.42, 0.60, 0.80), 0.36)
	_prop_materials["forge_ember"] = _make_mat(Color(0.98, 0.42, 0.12), 0.26, Color(0.86, 0.28, 0.06), 0.64, true)
	_prop_materials["gold_spire"] = _make_mat(Color(1.00, 0.82, 0.28), 0.18, Color(0.86, 0.64, 0.12), 0.52, true)

func _make_mat(col: Color, rough: float, emission: Color = Color.BLACK, e_energy: float = 0.0, glossy: bool = false) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if glossy:
		m.clearcoat_enabled = true
		m.clearcoat = 0.65
		m.clearcoat_roughness = 0.18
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
	_room_y_mask = 0
	_farm_cells.clear()
	rooms_version += 1
	_clear_merged_floors()

func _clear_merged_floors() -> void:
	for mr in merged_rooms:
		var fn: MeshInstance3D = mr.get("floor_node") as MeshInstance3D
		if is_instance_valid(fn):
			fn.queue_free()
	merged_rooms.clear()
	tile_to_room_id.clear()

func setup_starter_rooms(race_id: int) -> void:
	clear_all()
	current_race_id = race_id
	_defer_merge = true

	var q: Vector3i = GameConstants.QUEEN_POS

	# Designate Queen's Chamber (3x3 center floor) -> merges into 1 Queen room
	for x in range(q.x - 1, q.x + 2):
		for z in range(q.z - 1, q.z + 2):
			place_room_tile(Vector3i(x, q.y, z), GameConstants.RoomType.QUEEN_CHAMBER, true)

	# Starter alcove rooms tailored cleanly per race (each non-Queen room starts at 1-3 tiles)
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
		var m_cells: Array[Vector3i] = [
			Vector3i(q.x - 5, q.y, q.z - 1),
			Vector3i(q.x - 5, q.y, q.z),
		]
		for mc in m_cells:
			place_room_tile(mc, GameConstants.RoomType.FUNGUS_GARDEN, true)
			var mtd: Dictionary = tiles[mc]
			mtd["mulch"] = 5.0
			mtd["growth"] = 0.5
			mtd["ready_food"] = 1
			_rebuild_tile_props(mc, mtd)
	elif race_id == GameConstants.AntRace.VAMPIRE:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z - 1), GameConstants.RoomType.NURSERY, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.NURSERY, true)
	elif race_id == GameConstants.AntRace.RED:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		var b_cells: Array[Vector3i] = [
			Vector3i(q.x - 5, q.y, q.z - 1),
			Vector3i(q.x - 5, q.y, q.z),
		]
		for bc in b_cells:
			place_room_tile(bc, GameConstants.RoomType.FUNGUS_GARDEN, true)
			var btd: Dictionary = tiles[bc]
			btd["mulch"] = 5.0
			btd["growth"] = 0.55
			btd["ready_food"] = 1
			_rebuild_tile_props(bc, btd)
	else:
		place_room_tile(Vector3i(q.x + 5, q.y, q.z), GameConstants.RoomType.FOOD_STORAGE, true)
		place_room_tile(Vector3i(q.x - 5, q.y, q.z), GameConstants.RoomType.RESOURCE_DEPOT, true)

	_defer_merge = false
	rebuild_merged_rooms()
	set_slice_y(current_slice_y)
	rooms_changed.emit()

func load_room_data(race_id: int, room_list: Array) -> void:
	clear_all()
	current_race_id = race_id
	_defer_merge = true
	for r_var in room_list:
		var rd: Dictionary = r_var as Dictionary
		var cell: Vector3i = Vector3i(int(rd.get("x", 0)), int(rd.get("y", 0)), int(rd.get("z", 0)))
		var rtype: int = int(rd.get("type", 0))
		if not GameConstants.in_bounds(cell) or rtype == GameConstants.RoomType.NONE:
			continue
		if place_room_tile(cell, rtype, true):
			var td: Dictionary = tiles[cell] as Dictionary
			td["mulch"] = float(rd.get("mulch", 0.0))
			td["growth"] = float(rd.get("growth", 0.0))
			td["ready_food"] = int(rd.get("ready_food", 0))
			_rebuild_tile_props(cell, td)
	_defer_merge = false
	rebuild_merged_rooms()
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

	var props: Node3D = Node3D.new()
	props.name = "Props"
	node.add_child(props)

	var creatures_root: Node3D = Node3D.new()
	creatures_root.name = "Creatures"
	node.add_child(creatures_root)

	var td: Dictionary = {
		"type": rtype,
		"node": node,
		"props": props,
		"creatures_root": creatures_root,
		"creatures": [],
		"mulch": 0.0,
		"growth": 0.0,
		"ready_food": 0,
	}
	tiles[cell] = td
	rooms_version += 1
	if cell.y >= 0 and cell.y < 30:
		_room_y_mask |= (1 << cell.y)
	if rtype == GameConstants.RoomType.FUNGUS_GARDEN:
		_farm_cells.append(cell)
	if world != null:
		world.terrain_version += 1
	var chunk_ok: bool = world.is_cell_in_active_chunk(cell) if world != null else true
	node.visible = (cell.y <= current_slice_y) and chunk_ok
	_rebuild_tile_props(cell, td)
	if not _defer_merge:
		rebuild_merged_rooms()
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
	rooms_version += 1
	_rebuild_room_caches()
	if world != null:
		world.terrain_version += 1
	if not _defer_merge:
		rebuild_merged_rooms()
		rooms_changed.emit()
	return true

func remove_room_tiles_batch(cells: Array[Vector3i]) -> int:
	var removed: int = 0
	_defer_merge = true
	for c in cells:
		if remove_room_tile(c):
			removed += 1
	_defer_merge = false
	if removed > 0:
		rebuild_merged_rooms()
		rooms_changed.emit()
	return removed

# --- Connected Same-Type Room Merging (BFS + Seamless Merged Floor Mesh) ---
func _ensure_merged_root() -> void:
	if not is_instance_valid(_merged_floors_root):
		_merged_floors_root = Node3D.new()
		_merged_floors_root.name = "MergedRoomFloors"
		add_child(_merged_floors_root)

func rebuild_merged_rooms() -> void:
	_ensure_merged_root()
	_clear_merged_floors()
	var visited: Dictionary = {}

	for k in tiles.keys():
		var start: Vector3i = k as Vector3i
		if visited.has(start):
			continue
		var rtype: int = int((tiles[start] as Dictionary).get("type", 0))
		if rtype == GameConstants.RoomType.NONE:
			continue

		# BFS flood-fill orthogonally connected tiles of the same RoomType on the same Y floor
		var comp: Array[Vector3i] = []
		var queue: Array[Vector3i] = [start]
		visited[start] = true
		while not queue.is_empty():
			var cur: Vector3i = queue.pop_back()
			comp.append(cur)
			for d in MERGE_DIRS:
				var nb: Vector3i = cur + d
				if not visited.has(nb) and tiles.has(nb):
					if int((tiles[nb] as Dictionary).get("type", 0)) == rtype:
						visited[nb] = true
						queue.append(nb)

		var rid: int = _next_room_id
		_next_room_id += 1
		var comp_set: Dictionary = {}
		for c in comp:
			comp_set[c] = true
			tile_to_room_id[c] = rid

		var floor_mi: MeshInstance3D = _build_merged_room_floor(rid, rtype, comp, comp_set)
		_merged_floors_root.add_child(floor_mi)
		merged_rooms.append({
			"id": rid,
			"type": rtype,
			"y": start.y,
			"cells": comp,
			"floor_node": floor_mi,
		})

	update_chunk_visibility(world)

func _build_merged_room_floor(rid: int, rtype: int, cells: Array[Vector3i], comp_set: Dictionary) -> MeshInstance3D:
	var base_mat: StandardMaterial3D = _pad_materials.get(rtype, _pad_materials[GameConstants.RoomType.FOOD_STORAGE]) as StandardMaterial3D
	var fill_col: Color = base_mat.albedo_color
	if rtype == GameConstants.RoomType.FUNGUS_GARDEN or rtype == GameConstants.RoomType.HALL_A or rtype == GameConstants.RoomType.HALL_B:
		var rf_info: Dictionary = GameConstants.get_room_info_for_race(rtype, current_race_id)
		fill_col = (rf_info.get("color", Color(0.32, 0.80, 0.54)) as Color).darkened(0.32)
	var rim_col: Color = fill_col.lightened(0.24)
	var wall_col: Color = fill_col.darkened(0.26)

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inset: float = 0.04
	var slab_h: float = 0.08
	var rim_w: float = 0.075
	var rim_h: float = 0.032

	for c in cells:
		var fy: float = world.get_exact_floor_y(float(c.x) + 0.5, float(c.z) + 0.5, c.y) if world != null else float(c.y)
		var y0: float = fy
		var y1: float = fy + slab_h

		# Seamless full span on shared interior edges; clean inset ONLY on outer room boundaries
		var open_nx: bool = not comp_set.has(Vector3i(c.x - 1, c.y, c.z))
		var open_px: bool = not comp_set.has(Vector3i(c.x + 1, c.y, c.z))
		var open_nz: bool = not comp_set.has(Vector3i(c.x, c.y, c.z - 1))
		var open_pz: bool = not comp_set.has(Vector3i(c.x, c.y, c.z + 1))

		var x0: float = float(c.x) + (inset if open_nx else 0.0)
		var x1: float = float(c.x + 1) - (inset if open_px else 0.0)
		var z0: float = float(c.z) + (inset if open_nz else 0.0)
		var z1: float = float(c.z + 1) - (inset if open_pz else 0.0)

		# Main top surface
		_rm_add_quad(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), fill_col)

		# Outer beveled sides & raised perimeter trim border ONLY along outer room edges
		if open_nx:
			_rm_add_quad(st, Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(x0, y0, z0), wall_col)
			_rm_add_quad(st, Vector3(x0, y1 + rim_h, z0), Vector3(x0 + rim_w, y1 + rim_h, z0), Vector3(x0 + rim_w, y1 + rim_h, z1), Vector3(x0, y1 + rim_h, z1), rim_col)
		if open_px:
			_rm_add_quad(st, Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), wall_col)
			_rm_add_quad(st, Vector3(x1 - rim_w, y1 + rim_h, z0), Vector3(x1, y1 + rim_h, z0), Vector3(x1, y1 + rim_h, z1), Vector3(x1 - rim_w, y1 + rim_h, z1), rim_col)
		if open_nz:
			_rm_add_quad(st, Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x1, y0, z0), wall_col)
			_rm_add_quad(st, Vector3(x0, y1 + rim_h, z0), Vector3(x1, y1 + rim_h, z0), Vector3(x1, y1 + rim_h, z0 + rim_w), Vector3(x0, y1 + rim_h, z0 + rim_w), rim_col)
		if open_pz:
			_rm_add_quad(st, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(x0, y0, z1), wall_col)
			_rm_add_quad(st, Vector3(x0, y1 + rim_h, z1 - rim_w), Vector3(x1, y1 + rim_h, z1 - rim_w), Vector3(x1, y1 + rim_h, z1), Vector3(x0, y1 + rim_h, z1), rim_col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "MergedRoom_%d_T%d" % [rid, rtype]
	mi.mesh = st.commit()
	mi.material_override = _merged_floor_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _rm_add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, col: Color) -> void:
	var n: Vector3 = (v2 - v0).cross(v1 - v0).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v0)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v1)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v2)

	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v0)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v2)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(v3)

func get_built_room_count() -> int:
	var count: int = 0
	for mr in merged_rooms:
		if int(mr["type"]) != GameConstants.RoomType.QUEEN_CHAMBER:
			count += 1
	return count

func get_room_id_at(cell: Vector3i) -> int:
	return int(tile_to_room_id.get(cell, -1))

func get_merged_room(room_id: int) -> Dictionary:
	for mr in merged_rooms:
		if int(mr["id"]) == room_id:
			return mr
	return {}

func get_room_size_at(cell: Vector3i) -> int:
	var rid: int = get_room_id_at(cell)
	if rid < 0:
		return 0
	var mr: Dictionary = get_merged_room(rid)
	if mr.is_empty():
		return 0
	return (mr["cells"] as Array[Vector3i]).size()

func get_largest_built_room_size() -> int:
	var best: int = 0
	for mr in merged_rooms:
		if int(mr["type"]) != GameConstants.RoomType.QUEEN_CHAMBER:
			var sz: int = (mr["cells"] as Array[Vector3i]).size()
			if sz > best:
				best = sz
	return best

func get_projected_room_count_after_place(cell: Vector3i, rtype: int) -> int:
	var sim_types: Dictionary = {}
	for k in tiles.keys():
		sim_types[k] = int((tiles[k] as Dictionary).get("type", 0))
	sim_types[cell] = rtype

	var visited: Dictionary = {}
	var built_count: int = 0
	for k2 in sim_types.keys():
		var start: Vector3i = k2 as Vector3i
		if visited.has(start):
			continue
		var rt: int = int(sim_types[start])
		var q: Array[Vector3i] = [start]
		visited[start] = true
		while not q.is_empty():
			var cur: Vector3i = q.pop_back()
			for d in MERGE_DIRS:
				var nb: Vector3i = cur + d
				if not visited.has(nb) and sim_types.has(nb) and int(sim_types[nb]) == rt:
					visited[nb] = true
					q.append(nb)
		if rt != GameConstants.RoomType.NONE and rt != GameConstants.RoomType.QUEEN_CHAMBER:
			built_count += 1
	return built_count

func get_projected_room_size_after_place(cell: Vector3i, rtype: int) -> int:
	# BFS from cell across orthogonally connected same-type tiles on cell.y, treating cell as rtype
	var visited: Dictionary = {cell: true}
	var queue: Array[Vector3i] = [cell]
	var size: int = 0
	while not queue.is_empty():
		var cur: Vector3i = queue.pop_back()
		size += 1
		for d in MERGE_DIRS:
			var nb: Vector3i = cur + d
			if not visited.has(nb) and tiles.has(nb):
				if int((tiles[nb] as Dictionary).get("type", 0)) == rtype:
					visited[nb] = true
					queue.append(nb)
	return size

func can_place_room_with_limit(cell: Vector3i, rtype: int, max_rooms: int, max_room_size: int) -> bool:
	if not can_place_room(cell, rtype):
		return false
	if get_projected_room_count_after_place(cell, rtype) > max_rooms:
		return false
	return get_projected_room_size_after_place(cell, rtype) <= max_room_size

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
	if res_key == "food" or res_key == "meat":
		target_room = GameConstants.RoomType.FOOD_STORAGE
	elif res_key == "leaves":
		target_room = GameConstants.RoomType.RESOURCE_DEPOT

	var cands: Array[Vector3i] = get_room_cells(target_room)
	if cands.is_empty() and res_key == "meat":
		cands = get_room_cells(GameConstants.RoomType.RESOURCE_DEPOT)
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

func compute_storage_caps(race_id: int, skill_bonuses: Dictionary = {}, room_bonuses: Dictionary = {}) -> Dictionary:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var s_mult: float = float(race.get("storage_mult", 1.0)) * float(skill_bonuses.get("storage_mult", 1.0))
	var stor_room_mult: float = float(room_bonuses.get("stor_cap_mult", 1.0))
	var extra_nurs_pop: int = int(skill_bonuses.get("extra_nursery_pop", 0)) + int(room_bonuses.get("nurs_extra_pop", 0))
	var extra_bar_sold: int = int(skill_bonuses.get("extra_barracks_soldier", 0))
	var feed_cap_bonus: int = int(room_bonuses.get("feed_cap_bonus", 0))
	var feed_spec_key: String = "meat" if (race_id == GameConstants.AntRace.VAMPIRE or race_id == GameConstants.AntRace.RED) else "leaves"

	var food_cap: int = int(GameConstants.BASE_STORAGE["food"])
	var soil_cap: int = int(GameConstants.BASE_STORAGE["soil"])
	var stone_cap: int = int(GameConstants.BASE_STORAGE["stone"])
	var leaves_cap: int = int(GameConstants.BASE_STORAGE["leaves"])
	var resin_cap: int = int(GameConstants.BASE_STORAGE["resin"])
	var meat_cap: int = int(GameConstants.BASE_STORAGE["meat"])
	var pop_cap: int = int(GameConstants.BASE_STORAGE["pop"])
	var soldier_cap: int = int(GameConstants.BASE_STORAGE["soldier"]) + int(skill_bonuses.get("extra_base_soldier", 0))
	var unit_a_cap: int = 0
	var unit_b_cap: int = 0

	var add_food: int = 0
	var add_soil: int = 0
	var add_stone: int = 0
	var add_leaves: int = 0
	var add_resin: int = 0
	var add_meat: int = 0

	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		var rtype: int = int(td.get("type", 0))
		var info: Dictionary = GameConstants.get_room_info_for_race(rtype, race_id)
		var r_stor_m: float = stor_room_mult if (rtype == GameConstants.RoomType.FOOD_STORAGE or rtype == GameConstants.RoomType.RESOURCE_DEPOT) else 1.0
		add_food += int(round(float(info.get("storage_food", 0)) * r_stor_m))
		add_soil += int(round(float(info.get("storage_soil", 0)) * r_stor_m))
		add_stone += int(round(float(info.get("storage_stone", 0)) * r_stor_m))
		add_leaves += int(round(float(info.get("storage_leaves", 0)) * r_stor_m))
		add_resin += int(round(float(info.get("storage_resin", 0)) * r_stor_m))
		add_meat += int(round(float(info.get("storage_meat", 0)) * r_stor_m))
		if rtype == GameConstants.RoomType.FUNGUS_GARDEN and feed_cap_bonus > 0:
			if feed_spec_key == "meat":
				add_meat += feed_cap_bonus
			else:
				add_leaves += feed_cap_bonus
		pop_cap += int(info.get("pop_bonus", 0))
		if rtype == GameConstants.RoomType.NURSERY:
			pop_cap += extra_nurs_pop
		soldier_cap += int(info.get("soldier_bonus", 0))
		if rtype == GameConstants.RoomType.BARRACKS:
			soldier_cap += extra_bar_sold
		unit_a_cap += int(info.get("unit_a_bonus", 0))
		unit_b_cap += int(info.get("unit_b_bonus", 0))

	# Race storage multiplier boosts ALL built room capacity (Black Ants: +25%)
	food_cap += int(round(float(add_food) * s_mult))
	soil_cap += int(round(float(add_soil) * s_mult))
	stone_cap += int(round(float(add_stone) * s_mult))
	leaves_cap += int(round(float(add_leaves) * s_mult))
	resin_cap += int(round(float(add_resin) * s_mult))
	meat_cap += int(round(float(add_meat) * s_mult))

	# Hard colony population cap locked at 500 ants
	pop_cap = mini(pop_cap, GameConstants.MAX_ANT_POPULATION)

	return {
		"food": food_cap,
		"soil": soil_cap,
		"stone": stone_cap,
		"leaves": leaves_cap,
		"resin": resin_cap,
		"meat": meat_cap,
		"pop": pop_cap,
		"soldier": soldier_cap,
		"unit_a": unit_a_cap,
		"unit_b": unit_b_cap,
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

func harvest_specialty_tile(cell: Vector3i, race_id: int) -> Dictionary:
	if not tiles.has(cell):
		return {}
	var td: Dictionary = tiles[cell]
	if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
		return {}
	var rf: int = int(td.get("ready_food", 0))
	if rf <= 0:
		return {}
	td["ready_food"] = rf - 1
	var race: Dictionary = AntRaceData.get_race(race_id)
	var out: Dictionary = {}
	match race_id:
		GameConstants.AntRace.NECTAR:
			out = {"food": 6.0, "resin": 1.5}
		GameConstants.AntRace.VAMPIRE:
			out = {"food": 6.5}
		GameConstants.AntRace.RED:
			out = {"food": 5.0, "meat": 4.0}
		GameConstants.AntRace.BLACK:
			out = {"food": 7.0, "resin": 2.5}
		_:
			out = {"food": float(maxi(4, int(race.get("fungi_yield", 8))))}
	_rebuild_tile_props(cell, td)
	fungus_harvested.emit(cell, int(round(float(out.get("food", 0.0)))))
	return out

func harvest_tile(cell: Vector3i, race_id: int) -> int:
	var res: Dictionary = harvest_specialty_tile(cell, race_id)
	return int(round(float(res.get("food", 0.0))))

func tick_fungus(delta: float, race_id: int, growth_mult: float = 1.0, decay_mult: float = 1.0, max_ready: int = 3) -> void:
	var passive_rate: float = 0.0
	var fed_rate: float = 0.055
	var decay_rate: float = 0.09
	match race_id:
		GameConstants.AntRace.NECTAR:
			passive_rate = 0.024
			fed_rate = 0.072
			decay_rate = 0.08
		GameConstants.AntRace.VAMPIRE:
			passive_rate = 0.022
			fed_rate = 0.068
			decay_rate = 0.085
		GameConstants.AntRace.RED:
			passive_rate = 0.020
			fed_rate = 0.068
			decay_rate = 0.085
		GameConstants.AntRace.BLACK:
			passive_rate = 0.0
			fed_rate = 0.064
			decay_rate = 0.085
		_:
			passive_rate = 0.0
			fed_rate = 0.055
			decay_rate = 0.09

	for cell in _farm_cells:
		if not tiles.has(cell):
			continue
		var td: Dictionary = tiles[cell]
		if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
			continue
		var mulch: float = float(td.get("mulch", 0.0))
		var rf: int = int(td.get("ready_food", 0))
		var eff_rate: float = (fed_rate if mulch > 0.01 else passive_rate) * growth_mult
		if eff_rate > 0.0 and rf < max_ready:
			var g: float = float(td.get("growth", 0.0)) + delta * eff_rate
			if mulch > 0.01:
				mulch = maxf(0.0, mulch - delta * decay_rate * decay_mult)
			if g >= 1.0:
				g -= 1.0
				rf += 1
				td["ready_food"] = rf
				td["mulch"] = mulch
				td["growth"] = g
				_rebuild_tile_props(cell, td)
			else:
				td["mulch"] = mulch
				td["growth"] = g

		# CPU-light ambient creature AI (no A*, no physics, skips hidden tiles)
		var node: Node3D = td.get("node") as Node3D
		if is_instance_valid(node) and node.visible:
			_tick_tile_creatures(cell, td, delta, race_id)

func _ensure_tile_creatures(cell: Vector3i, td: Dictionary) -> void:
	if int(td.get("type", 0)) != GameConstants.RoomType.FUNGUS_GARDEN:
		return
	var c_root: Node3D = td.get("creatures_root") as Node3D
	if not is_instance_valid(c_root):
		return
	var list: Array = td.get("creatures", []) as Array
	if not list.is_empty():
		return
	if current_race_id == GameConstants.AntRace.NECTAR:
		var spots: Array[Vector2] = [Vector2(-0.18, -0.14), Vector2(0.16, -0.10), Vector2(0.0, 0.18)]
		for i in range(spots.size()):
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = AntMeshBuilder.get_mite_mesh()
			mi.material_override = AntMeshBuilder._get_chitin_mat()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(spots[i].x, 0.07, spots[i].y)
			mi.rotation.y = float(i) * 2.1
			c_root.add_child(mi)
			list.append({"node": mi, "home": spots[i], "phase": float(i) * 1.9 + float(cell.x + cell.z) * 0.3})
	elif current_race_id == GameConstants.AntRace.RED:
		var b_spots: Array[Vector2] = [Vector2(-0.16, -0.12), Vector2(0.16, 0.12)]
		for i in range(b_spots.size()):
			var bmi: MeshInstance3D = MeshInstance3D.new()
			bmi.mesh = AntMeshBuilder.get_mini_beetle_mesh()
			bmi.material_override = AntMeshBuilder._get_chitin_mat()
			bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bmi.position = Vector3(b_spots[i].x, 0.07, b_spots[i].y)
			var ang: float = randf() * TAU
			bmi.rotation.y = ang
			c_root.add_child(bmi)
			list.append({
				"node": bmi,
				"pos": b_spots[i],
				"target": b_spots[i],
				"state": 0, # 0=GRAZE, 1=WANDER
				"timer": randf_range(0.4, 1.4),
				"speed": randf_range(0.24, 0.34),
				"yaw": ang,
				"phase": randf() * TAU,
			})
	td["creatures"] = list

func _tick_tile_creatures(cell: Vector3i, td: Dictionary, delta: float, race_id: int) -> void:
	var list: Array = td.get("creatures", []) as Array
	if list.is_empty():
		return
	var growth: float = float(td.get("growth", 0.0))
	var ready: int = int(td.get("ready_food", 0))
	if race_id == GameConstants.AntRace.NECTAR:
		var base_sc: float = 0.85 + (0.33 if ready > 0 else clampf(growth * 0.25, 0.0, 0.25))
		for c in list:
			var cd: Dictionary = c as Dictionary
			var mi: MeshInstance3D = cd.get("node") as MeshInstance3D
			if not is_instance_valid(mi):
				continue
			var ph: float = float(cd["phase"]) + delta * 2.2
			cd["phase"] = ph
			var home: Vector2 = cd["home"] as Vector2
			mi.position = Vector3(home.x + sin(ph) * 0.035, 0.07, home.y + cos(ph * 0.85) * 0.035)
			mi.rotation.y += delta * 0.35 * sin(ph * 0.7)
			var pulse: float = base_sc * (1.0 + sin(ph * 1.4) * 0.06)
			mi.scale = Vector3(pulse, pulse, pulse)
	elif race_id == GameConstants.AntRace.RED:
		var min_x: float = -0.46 if _is_same_farm(cell + Vector3i(-1, 0, 0)) else -0.34
		var max_x: float = 0.46 if _is_same_farm(cell + Vector3i(1, 0, 0)) else 0.34
		var min_z: float = -0.46 if _is_same_farm(cell + Vector3i(0, 0, -1)) else -0.34
		var max_z: float = 0.46 if _is_same_farm(cell + Vector3i(0, 0, 1)) else 0.34
		var sc: float = 0.58 + clampf(growth + float(ready) * 0.5, 0.0, 1.0) * 0.48
		for c in list:
			var cd2: Dictionary = c as Dictionary
			var bmi: MeshInstance3D = cd2.get("node") as MeshInstance3D
			if not is_instance_valid(bmi):
				continue
			var st: int = int(cd2["state"])
			var tm: float = float(cd2["timer"]) - delta
			var pos: Vector2 = cd2["pos"] as Vector2
			var tgt: Vector2 = cd2["target"] as Vector2
			var yaw: float = float(cd2["yaw"])
			var ph2: float = float(cd2["phase"])
			if st == 0:
				# GRAZE
				ph2 += delta * 2.0
				bmi.position.y = 0.07 + absf(sin(ph2)) * 0.006
				if tm <= 0.0:
					cd2["state"] = 1
					cd2["target"] = Vector2(randf_range(min_x, max_x), randf_range(min_z, max_z))
					tm = randf_range(1.6, 3.2)
			else:
				# WANDER
				var diff: Vector2 = tgt - pos
				var dist: float = diff.length()
				if dist < 0.03 or tm <= 0.0:
					cd2["state"] = 0
					tm = randf_range(0.8, 2.2)
				else:
					var spd: float = float(cd2["speed"])
					var step: Vector2 = (diff / dist) * minf(spd * delta, dist)
					pos += step
					var want_yaw: float = atan2(-step.x, -step.y)
					yaw = lerp_angle(yaw, want_yaw, clampf(delta * 8.0, 0.0, 1.0))
					ph2 += delta * 12.0
					bmi.position = Vector3(pos.x, 0.07 + absf(sin(ph2)) * 0.015, pos.y)
			bmi.rotation.y = yaw
			bmi.scale = Vector3(sc, sc, sc)
			cd2["pos"] = pos
			cd2["timer"] = tm
			cd2["yaw"] = yaw
			cd2["phase"] = ph2

func _is_same_farm(c: Vector3i) -> bool:
	return tiles.has(c) and int((tiles[c] as Dictionary).get("type", 0)) == GameConstants.RoomType.FUNGUS_GARDEN

func update_stockpile_visuals(delta: float, resources: Dictionary, caps: Dictionary) -> void:
	_visual_refresh_timer += delta
	var min_wait: float = 0.25 if _stockpiles_dirty else 0.45
	if _visual_refresh_timer < min_wait:
		return
	_visual_refresh_timer = 0.0
	_stockpiles_dirty = false

	var ratios: Dictionary = {}
	var vals: Dictionary = {}
	for rk in GameConstants.RES_KEYS:
		var v: float = float(resources.get(rk, 0.0))
		var c: float = maxf(1.0, float(caps.get(rk, 1)))
		vals[rk] = v
		ratios[rk] = clampf(v / c, 0.0, 1.0)

	var food_tiles: Array[Vector3i] = []
	var depot_tiles: Array[Vector3i] = []
	for k in tiles.keys():
		var td_g: Dictionary = tiles[k]
		var rt_g: int = int(td_g.get("type", 0))
		if rt_g == GameConstants.RoomType.FOOD_STORAGE:
			food_tiles.append(k as Vector3i)
		elif rt_g == GameConstants.RoomType.RESOURCE_DEPOT:
			depot_tiles.append(k as Vector3i)

	food_tiles.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.y != b.y: return a.y < b.y
		if a.z != b.z: return a.z < b.z
		return a.x < b.x
	)
	depot_tiles.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.y != b.y: return a.y < b.y
		if a.z != b.z: return a.z < b.z
		return a.x < b.x
	)

	_apply_piles_for_group(food_tiles, vals, ratios)
	_apply_piles_for_group(depot_tiles, vals, ratios)

func _apply_piles_for_group(room_cells: Array[Vector3i], vals: Dictionary, ratios: Dictionary) -> void:
	var n: int = room_cells.size()
	for i in range(n):
		var td: Dictionary = tiles[room_cells[i]]
		var res_piles: Dictionary = td.get("res_piles", {})
		for rk in res_piles.keys():
			var rks: String = str(rk)
			var val: float = float(vals.get(rks, 0.0))
			var ratio: float = float(ratios.get(rks, 0.0))
			var entries: Array = res_piles[rk] as Array
			var tier_count: int = entries.size()
			var fill: float = 0.0
			if val > 0.25:
				fill = ratio if n <= 1 else clampf(ratio * float(n) - float(i) * 0.72, 0.0, 1.0)
				if i == 0:
					fill = maxf(fill, 0.12)
			var sc_mult: float = 0.55 + fill * 0.55
			for t in range(tier_count):
				var ent_d: Dictionary = entries[t] as Dictionary
				var m: MeshInstance3D = ent_d.get("node") as MeshInstance3D
				if not is_instance_valid(m):
					continue
				var thresh: float = 0.01 if t == 0 else ((0.48 if tier_count == 2 else (0.32 if t == 1 else 0.66)))
				if fill > thresh:
					m.visible = true
					m.scale = (ent_d["base_scale"] as Vector3) * sc_mult
				else:
					m.visible = false

func _add_pile_mesh(props: Node3D, mesh_key: String, mat_key: String, pos: Vector3, base_scale: Vector3, rot: Vector3 = Vector3.ZERO) -> Dictionary:
	var m: MeshInstance3D = MeshInstance3D.new()
	m.mesh = _prop_meshes[mesh_key]
	m.material_override = _prop_materials[mat_key]
	m.position = pos
	m.rotation = rot
	m.scale = base_scale
	m.visible = false
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	props.add_child(m)
	return {"node": m, "base_scale": base_scale}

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
			var f_entries: Array = []
			var offsets: Array[Vector3] = [
				Vector3(-0.20, 0.14, -0.18),
				Vector3(0.20, 0.14, -0.18),
				Vector3(0.0, 0.18, -0.02),
			]
			for i in range(offsets.size()):
				var mk: String = "orb"
				var matk: String = "nectar"
				var bsc: Vector3 = Vector3(0.78, 0.78, 0.78)
				if style == "mushroom":
					mk = "cap"; matk = "mushroom_cap"; bsc = Vector3(0.70, 0.85, 0.70)
				elif style == "nectar":
					mk = "orb"; matk = "nectar"; bsc = Vector3(0.88, 0.96, 0.88)
				elif style == "prey":
					mk = "orb"; matk = "prey"; bsc = Vector3(0.80, 0.70, 0.96)
				elif style == "raider":
					mk = "orb"; matk = "berry" if i % 2 == 0 else "prey"; bsc = Vector3(0.80, 0.76, 0.80)
				else:
					mk = "orb" if i != 1 else "crate"
					matk = "nectar" if i == 0 else ("berry" if i == 1 else "mushroom_cap")
					bsc = Vector3(0.74, 0.74, 0.74)
				f_entries.append(_add_pile_mesh(props, mk, matk, offsets[i], bsc))
			var m_entries: Array = [
				_add_pile_mesh(props, "orb", "prey", Vector3(-0.18, 0.13, 0.22), Vector3(0.85, 0.65, 1.05)),
				_add_pile_mesh(props, "orb", "prey", Vector3(0.18, 0.14, 0.22), Vector3(0.88, 0.68, 1.08)),
			]
			td["res_piles"] = {"food": f_entries, "meat": m_entries}
			_stockpiles_dirty = true

		GameConstants.RoomType.RESOURCE_DEPOT:
			var soil_p: Array = [
				_add_pile_mesh(props, "crate", "soil", Vector3(-0.26, 0.11, -0.24), Vector3(0.78, 0.72, 0.78)),
				_add_pile_mesh(props, "crate", "soil", Vector3(-0.14, 0.11, -0.16), Vector3(0.68, 0.64, 0.68)),
				_add_pile_mesh(props, "crate", "soil", Vector3(-0.20, 0.24, -0.20), Vector3(0.60, 0.56, 0.60), Vector3(0.0, 0.5, 0.0)),
			]
			var stone_p: Array = [
				_add_pile_mesh(props, "crate", "stone", Vector3(0.24, 0.11, -0.24), Vector3(0.78, 0.70, 0.78)),
				_add_pile_mesh(props, "crate", "stone", Vector3(0.13, 0.11, -0.14), Vector3(0.66, 0.66, 0.66)),
				_add_pile_mesh(props, "crate", "stone", Vector3(0.19, 0.24, -0.19), Vector3(0.62, 0.58, 0.62), Vector3(0.0, 0.25, 0.0)),
			]
			var resin_p: Array = [
				_add_pile_mesh(props, "crystal", "resin", Vector3(0.24, 0.14, 0.18), Vector3(0.68, 0.78, 0.68)),
				_add_pile_mesh(props, "crystal", "resin", Vector3(0.13, 0.14, 0.25), Vector3(0.58, 0.68, 0.58), Vector3(0.15, 0.6, 0.1)),
				_add_pile_mesh(props, "crystal", "resin", Vector3(0.19, 0.22, 0.21), Vector3(0.76, 1.05, 0.76), Vector3(-0.1, 0.3, 0.0)),
			]
			var leaf_p: Array = [
				_add_pile_mesh(props, "orb", "leaves", Vector3(-0.24, 0.11, 0.18), Vector3(0.78, 0.56, 0.78)),
				_add_pile_mesh(props, "orb", "leaves", Vector3(-0.12, 0.11, 0.25), Vector3(0.66, 0.52, 0.66)),
				_add_pile_mesh(props, "orb", "leaves", Vector3(-0.18, 0.21, 0.21), Vector3(0.64, 0.50, 0.64)),
			]
			td["res_piles"] = {"soil": soil_p, "stone": stone_p, "resin": resin_p, "leaves": leaf_p}
			_stockpiles_dirty = true

		GameConstants.RoomType.FUNGUS_GARDEN:
			var mulch: float = float(td.get("mulch", 0.0))
			var growth: float = float(td.get("growth", 0.0))
			var ready: int = int(td.get("ready_food", 0))

			if current_race_id == GameConstants.AntRace.NECTAR:
				# Mite Pasture: low moss/sap pad + golden honeydew droplets when ready (mites live in Creatures)
				var mpad: MeshInstance3D = MeshInstance3D.new()
				mpad.mesh = _prop_meshes["crate"]
				mpad.material_override = _prop_materials["moss"]
				mpad.scale = Vector3(2.9, 0.22 + clampf(mulch / 12.0, 0.0, 0.26), 2.9)
				mpad.position = Vector3(0.0, 0.05, 0.0)
				mpad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(mpad)
				var drop_spots: Array[Vector3] = [
					Vector3(-0.22, 0.13, 0.16),
					Vector3(0.22, 0.13, -0.14),
					Vector3(0.02, 0.14, -0.24),
				]
				for i in range(mini(ready, 3)):
					var d_mi: MeshInstance3D = MeshInstance3D.new()
					d_mi.mesh = _prop_meshes["orb"]
					d_mi.material_override = _prop_materials["nectar"]
					d_mi.scale = Vector3(0.48, 0.52, 0.48)
					d_mi.position = drop_spots[i]
					d_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(d_mi)
				_ensure_tile_creatures(cell, td)
			elif current_race_id == GameConstants.AntRace.VAMPIRE:
				# Brood Feeding Pit: crimson rim basin + feeder larvae meshes
				var basin: MeshInstance3D = MeshInstance3D.new()
				basin.mesh = _prop_meshes["crate"]
				basin.material_override = _prop_materials["brood_rim"]
				basin.scale = Vector3(3.0, 0.24 + clampf(mulch / 14.0, 0.0, 0.24), 3.0)
				basin.position = Vector3(0.0, 0.05, 0.0)
				basin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(basin)
				if mulch > 0.2:
					var bmorsel: MeshInstance3D = MeshInstance3D.new()
					bmorsel.mesh = _prop_meshes["orb"]
					bmorsel.material_override = _prop_materials["prey"]
					bmorsel.scale = Vector3(0.62, 0.42, 0.74)
					bmorsel.position = Vector3(0.0, 0.11, 0.0)
					bmorsel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(bmorsel)
				var larv_spots: Array[Vector3] = [
					Vector3(-0.18, 0.09, -0.14),
					Vector3(0.18, 0.09, 0.08),
					Vector3(-0.02, 0.09, 0.22),
				]
				var l_count: int = maxi(2, mini(ready + 1, 3))
				for i in range(l_count):
					var l_mi: MeshInstance3D = MeshInstance3D.new()
					l_mi.mesh = AntMeshBuilder.get_brood_mesh(1 if i >= ready else 2)
					l_mi.material_override = AntMeshBuilder._get_chitin_mat()
					var l_sc: float = 1.05 if i < ready else (0.72 + growth * 0.25)
					l_mi.scale = Vector3(l_sc, l_sc, l_sc)
					l_mi.position = larv_spots[i]
					l_mi.rotation.y = float(i) * 2.0
					l_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(l_mi)
			elif current_race_id == GameConstants.AntRace.RED:
				# Mini-Beetle Pen: low corner posts + soil bedding (mini beetles live in Creatures)
				var pbed: MeshInstance3D = MeshInstance3D.new()
				pbed.mesh = _prop_meshes["crate"]
				pbed.material_override = _prop_materials["soil"]
				pbed.scale = Vector3(2.95, 0.18 + clampf(mulch / 14.0, 0.0, 0.22), 2.95)
				pbed.position = Vector3(0.0, 0.04, 0.0)
				pbed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(pbed)
				if mulch > 0.2:
					var morsel: MeshInstance3D = MeshInstance3D.new()
					morsel.mesh = _prop_meshes["orb"]
					morsel.material_override = _prop_materials["prey"]
					morsel.scale = Vector3(0.68, 0.45, 0.80)
					morsel.position = Vector3(0.0, 0.10, 0.0)
					morsel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(morsel)
				for px in [-0.38, 0.38]:
					for pz in [-0.38, 0.38]:
						var post: MeshInstance3D = MeshInstance3D.new()
						post.mesh = _prop_meshes["pillar"]
						post.material_override = _prop_materials["pen_rail"]
						post.scale = Vector3(0.45, 0.42, 0.45)
						post.position = Vector3(px, 0.12, pz)
						post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(post)
				_ensure_tile_creatures(cell, td)
			elif current_race_id == GameConstants.AntRace.BLACK:
				# Compost Pit: dark humus heap + green leaf flecks + golden nutrient/resin orbs
				var h_scale_y: float = 0.28 + clampf(mulch / 10.0, 0.0, 0.45)
				var heap: MeshInstance3D = MeshInstance3D.new()
				heap.mesh = _prop_meshes["crate"]
				heap.material_override = _prop_materials["humus"]
				heap.scale = Vector3(3.0, h_scale_y, 3.0)
				heap.position = Vector3(0.0, 0.06, 0.0)
				heap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				props.add_child(heap)
				if mulch > 0.2:
					var flecks: Array[Vector3] = [Vector3(-0.18, 0.11, -0.10), Vector3(0.16, 0.12, 0.14)]
					for fp in flecks:
						var fl: MeshInstance3D = MeshInstance3D.new()
						fl.mesh = _prop_meshes["crate"]
						fl.material_override = _prop_materials["leaves"]
						fl.scale = Vector3(0.55, 0.18, 0.45)
						fl.position = fp
						fl.rotation = Vector3(0.1, 0.5, -0.1)
						fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(fl)
				var c_orbs: Array[Vector3] = [
					Vector3(-0.16, 0.16, 0.16),
					Vector3(0.18, 0.17, -0.12),
					Vector3(0.0, 0.19, 0.0),
				]
				for i in range(mini(ready, 3)):
					var co: MeshInstance3D = MeshInstance3D.new()
					co.mesh = _prop_meshes["crystal" if i == 1 else "orb"]
					co.material_override = _prop_materials["resin" if i == 1 else "nectar"]
					co.scale = Vector3(0.58, 0.58, 0.58)
					co.position = c_orbs[i]
					co.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(co)
			else:
				# MUSHROOM: Leaf mulch bed + glowing 3D mushrooms
				if mulch > 0.2:
					var bed: MeshInstance3D = MeshInstance3D.new()
					bed.mesh = _prop_meshes["crate"]
					bed.material_override = _prop_materials["leaves"]
					bed.scale = Vector3(3.0, 0.25 + clampf(mulch / 10.0, 0.0, 0.5), 3.0)
					bed.position = Vector3(0.0, 0.06, 0.0)
					props.add_child(bed)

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
			# Only real laid/incubating brood managed by ColonyManager renders here
			pass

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

		GameConstants.RoomType.HALL_A:
			match current_race_id:
				GameConstants.AntRace.MUSHROOM:
					for sx in [-0.20, 0.20]:
						var st: MeshInstance3D = MeshInstance3D.new()
						st.mesh = _prop_meshes["stalk"]
						st.material_override = _prop_materials["stalk"]
						st.position = Vector3(sx, 0.20, -sx * 0.4)
						st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(st)
						var sp: MeshInstance3D = MeshInstance3D.new()
						sp.mesh = _prop_meshes["orb"]
						sp.material_override = _prop_materials["spore_glow"]
						sp.scale = Vector3(0.85, 0.85, 0.85)
						sp.position = Vector3(sx, 0.42, -sx * 0.4)
						sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(sp)
				GameConstants.AntRace.NECTAR:
					var base: MeshInstance3D = MeshInstance3D.new()
					base.mesh = _prop_meshes["pillar"]
					base.material_override = _prop_materials["queen_gold"]
					base.scale = Vector3(0.65, 0.65, 0.65)
					base.position = Vector3(0.0, 0.18, 0.0)
					base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(base)
					var glob: MeshInstance3D = MeshInstance3D.new()
					glob.mesh = _prop_meshes["orb"]
					glob.material_override = _prop_materials["nectar"]
					glob.scale = Vector3(1.15, 1.25, 1.15)
					glob.position = Vector3(0.0, 0.44, 0.0)
					glob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(glob)
				GameConstants.AntRace.VAMPIRE:
					var ped: MeshInstance3D = MeshInstance3D.new()
					ped.mesh = _prop_meshes["crate"]
					ped.material_override = _prop_materials["brood_rim"]
					ped.scale = Vector3(1.8, 1.0, 1.8)
					ped.position = Vector3(0.0, 0.12, 0.0)
					ped.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(ped)
					var ruby: MeshInstance3D = MeshInstance3D.new()
					ruby.mesh = _prop_meshes["crystal"]
					ruby.material_override = _prop_materials["blood_ruby"]
					ruby.scale = Vector3(0.95, 1.45, 0.95)
					ruby.position = Vector3(0.0, 0.42, 0.0)
					ruby.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(ruby)
				GameConstants.AntRace.RED:
					var vat: MeshInstance3D = MeshInstance3D.new()
					vat.mesh = _prop_meshes["pillar"]
					vat.material_override = _prop_materials["pen_rail"]
					vat.scale = Vector3(1.4, 0.45, 1.4)
					vat.position = Vector3(0.0, 0.15, 0.0)
					vat.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(vat)
					var v_orb: MeshInstance3D = MeshInstance3D.new()
					v_orb.mesh = _prop_meshes["orb"]
					v_orb.material_override = _prop_materials["forge_ember"]
					v_orb.scale = Vector3(0.95, 0.72, 0.95)
					v_orb.position = Vector3(0.0, 0.30, 0.0)
					v_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(v_orb)
				_:
					var blk1: MeshInstance3D = MeshInstance3D.new()
					blk1.mesh = _prop_meshes["crate"]
					blk1.material_override = _prop_materials["stone"]
					blk1.scale = Vector3(1.4, 0.9, 1.4)
					blk1.position = Vector3(-0.14, 0.13, -0.14)
					blk1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(blk1)
					var post_b: MeshInstance3D = MeshInstance3D.new()
					post_b.mesh = _prop_meshes["pillar"]
					post_b.material_override = _prop_materials["steel_blue"]
					post_b.scale = Vector3(0.75, 0.95, 0.75)
					post_b.position = Vector3(0.22, 0.28, 0.20)
					post_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(post_b)

		GameConstants.RoomType.HALL_B:
			match current_race_id:
				GameConstants.AntRace.MUSHROOM:
					for ox in [-0.24, 0.24]:
						var col_m: MeshInstance3D = MeshInstance3D.new()
						col_m.mesh = _prop_meshes["pillar"]
						col_m.material_override = _prop_materials["mushroom_cap"]
						col_m.scale = Vector3(0.8, 1.05, 0.8)
						col_m.position = Vector3(ox, 0.28, -0.16)
						col_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(col_m)
					var core_m: MeshInstance3D = MeshInstance3D.new()
					core_m.mesh = _prop_meshes["crate"]
					core_m.material_override = _prop_materials["humus"]
					core_m.scale = Vector3(1.5, 0.8, 1.5)
					core_m.position = Vector3(0.0, 0.12, 0.16)
					core_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(core_m)
				GameConstants.AntRace.NECTAR:
					var ob: MeshInstance3D = MeshInstance3D.new()
					ob.mesh = _prop_meshes["crystal"]
					ob.material_override = _prop_materials["gold_spire"]
					ob.scale = Vector3(1.15, 2.0, 1.15)
					ob.position = Vector3(0.0, 0.36, 0.0)
					ob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(ob)
				GameConstants.AntRace.VAMPIRE:
					for sx in [-0.26, 0.26]:
						var cp: MeshInstance3D = MeshInstance3D.new()
						cp.mesh = _prop_meshes["pillar"]
						cp.material_override = _prop_materials["humus"]
						cp.scale = Vector3(0.75, 1.05, 0.75)
						cp.position = Vector3(sx, 0.28, 0.0)
						cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(cp)
					var shrine: MeshInstance3D = MeshInstance3D.new()
					shrine.mesh = _prop_meshes["crystal"]
					shrine.material_override = _prop_materials["blood_ruby"]
					shrine.scale = Vector3(0.85, 1.15, 0.85)
					shrine.position = Vector3(0.0, 0.30, 0.0)
					shrine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(shrine)
				GameConstants.AntRace.RED:
					var anvil: MeshInstance3D = MeshInstance3D.new()
					anvil.mesh = _prop_meshes["crate"]
					anvil.material_override = _prop_materials["barracks"]
					anvil.scale = Vector3(1.7, 0.9, 1.3)
					anvil.position = Vector3(0.0, 0.14, 0.0)
					anvil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(anvil)
					var emb: MeshInstance3D = MeshInstance3D.new()
					emb.mesh = _prop_meshes["crystal"]
					emb.material_override = _prop_materials["forge_ember"]
					emb.scale = Vector3(0.85, 1.35, 0.85)
					emb.position = Vector3(0.0, 0.38, 0.0)
					emb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(emb)
				_:
					for ox in [-0.28, 0.28]:
						var bt: MeshInstance3D = MeshInstance3D.new()
						bt.mesh = _prop_meshes["crate"]
						bt.material_override = _prop_materials["stone"]
						bt.scale = Vector3(0.95, 1.4, 0.95)
						bt.position = Vector3(ox, 0.18, -0.24)
						bt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						props.add_child(bt)
					var spire: MeshInstance3D = MeshInstance3D.new()
					spire.mesh = _prop_meshes["crystal"]
					spire.material_override = _prop_materials["steel_blue"]
					spire.scale = Vector3(0.95, 1.65, 0.95)
					spire.position = Vector3(0.0, 0.34, 0.12)
					spire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					props.add_child(spire)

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
	for mr in merged_rooms:
		var fn: MeshInstance3D = mr.get("floor_node") as MeshInstance3D
		if not is_instance_valid(fn):
			continue
		var slice_ok: bool = int(mr["y"]) <= current_slice_y
		var any_active: bool = (w == null)
		if not any_active:
			for c in (mr["cells"] as Array[Vector3i]):
				if w.is_cell_in_active_chunk(c):
					any_active = true
					break
		fn.visible = slice_ok and any_active

func get_stats_summary() -> Dictionary:
	return {
		"food_tiles": get_room_tile_count(GameConstants.RoomType.FOOD_STORAGE),
		"depot_tiles": get_room_tile_count(GameConstants.RoomType.RESOURCE_DEPOT),
		"fungus_tiles": get_room_tile_count(GameConstants.RoomType.FUNGUS_GARDEN),
		"nursery_tiles": get_room_tile_count(GameConstants.RoomType.NURSERY),
		"barracks_tiles": get_room_tile_count(GameConstants.RoomType.BARRACKS),
		"hall_a_tiles": get_room_tile_count(GameConstants.RoomType.HALL_A),
		"hall_b_tiles": get_room_tile_count(GameConstants.RoomType.HALL_B),
	}
