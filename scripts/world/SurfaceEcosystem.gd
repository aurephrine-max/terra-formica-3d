class_name SurfaceEcosystem
extends Node3D

var world: VoxelWorld
var current_slice_y: int = GameConstants.WORLD_Y - 1

# Array of dicts: {"id": int, "type": int, "cell": Vector3i, "charges": float, "max_charges": float, "regrow": float, "node": Node3D, "visual": Node3D}
var harvest_nodes: Array[Dictionary] = []
var _regrowing_nodes: Array[Dictionary] = []
var _regrowing_ids: Dictionary = {}
var decor_items: Array[Dictionary] = [] # {"cell": Vector3i, "node": Node3D}
var decor_root: Node3D
var harvest_root: Node3D
var _next_id: int = 1
var _baked_meshes: Dictionary = {}
var _flora_mat: StandardMaterial3D
var _glow_flora_mat: StandardMaterial3D
var _eco_normal_tex: ImageTexture
var _world_seed: int = 4219
var _populated_chunks: Dictionary = {} # Vector2i -> bool
var _used_cells: Dictionary = {} # Vector2i -> bool
var _chunk_decor: Dictionary = {} # Vector2i -> Array[Dictionary]
var _chunk_harvest: Dictionary = {} # Vector2i -> Array[Dictionary]
var _exclusion_zones: Array[Dictionary] = [] # {"x": int, "z": int, "r": int}

# MultiMesh GPU decor pools (tree_a, tree_b, rock => <= 3 draw batches total!)
const _HIDDEN_XFORM: Transform3D = Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3(0.0, -9999.0, 0.0))
const _DECOR_INITIAL_CAP: int = 64
var _decor_batches: Dictionary = {} # key -> MultiMeshInstance3D
var _decor_batch_caps: Dictionary = {} # key -> int
var _decor_batch_counts: Dictionary = {} # key -> int
var _batch_transforms: Dictionary = {} # key -> Array[Transform3D]
var _chunk_decor_vis: Dictionary = {} # Vector2i -> bool

func _init(p_world: VoxelWorld = null) -> void:
	world = p_world
	_setup_assets()

func _add_smooth_cone(st: SurfaceTool, base_y: float, height: float, radius: float, segs: int, col: Color, close_bottom: bool = true) -> void:
	var apex: Vector3 = Vector3(0.0, base_y + height, 0.0)
	var base_pts: Array[Vector3] = []
	var norms: Array[Vector3] = []
	var slope_y: float = radius / maxf(0.001, height)
	for i in range(segs):
		var a: float = float(i) * TAU / float(segs)
		var ca: float = cos(a)
		var sa: float = sin(a)
		base_pts.append(Vector3(ca * radius, base_y, sa * radius))
		norms.append(Vector3(ca, slope_y, sa).normalized())
	for i in range(segs):
		var ni: int = (i + 1) % segs
		st.set_color(col.lightened(0.08)); st.set_normal(Vector3.UP); st.add_vertex(apex)
		st.set_color(col); st.set_normal(norms[ni]); st.add_vertex(base_pts[ni])
		st.set_color(col); st.set_normal(norms[i]); st.add_vertex(base_pts[i])
	if close_bottom:
		for i in range(1, segs - 1):
			st.set_color(col.darkened(0.24)); st.set_normal(Vector3.DOWN); st.add_vertex(base_pts[0])
			st.set_color(col.darkened(0.24)); st.set_normal(Vector3.DOWN); st.add_vertex(base_pts[i])
			st.set_color(col.darkened(0.24)); st.set_normal(Vector3.DOWN); st.add_vertex(base_pts[i + 1])

func _add_smooth_tube(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, segs: int, col: Color) -> void:
	var d: Vector3 = p1 - p0
	var length: float = d.length()
	if length < 0.001:
		return
	var dir: Vector3 = d / length
	var ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var xa: Vector3 = ref.cross(dir).normalized()
	var za: Vector3 = dir.cross(xa).normalized()
	var b_pts: Array[Vector3] = []
	var t_pts: Array[Vector3] = []
	var n_pts: Array[Vector3] = []
	for i in range(segs):
		var a: float = float(i) * TAU / float(segs)
		var rad: Vector3 = xa * cos(a) + za * sin(a)
		n_pts.append(rad)
		b_pts.append(p0 + rad * r0)
		t_pts.append(p1 + rad * r1)
	for i in range(segs):
		var ni: int = (i + 1) % segs
		st.set_color(col.darkened(0.10)); st.set_normal(n_pts[i]); st.add_vertex(b_pts[i])
		st.set_color(col.darkened(0.10)); st.set_normal(n_pts[ni]); st.add_vertex(b_pts[ni])
		st.set_color(col); st.set_normal(n_pts[ni]); st.add_vertex(t_pts[ni])

		st.set_color(col.darkened(0.10)); st.set_normal(n_pts[i]); st.add_vertex(b_pts[i])
		st.set_color(col); st.set_normal(n_pts[ni]); st.add_vertex(t_pts[ni])
		st.set_color(col); st.set_normal(n_pts[i]); st.add_vertex(t_pts[i])

func _add_smooth_octa(st: SurfaceTool, center: Vector3, r: float, sc: Vector3, col: Color, jitter: bool = false) -> void:
	var pts: Array[Vector3] = [
		Vector3(0.0, r * sc.y, 0.0),
		Vector3(0.0, -r * sc.y, 0.0),
		Vector3(r * sc.x, 0.0, 0.0),
		Vector3(-r * sc.x, 0.0, 0.0),
		Vector3(0.0, 0.0, r * sc.z),
		Vector3(0.0, 0.0, -r * sc.z),
	]
	if jitter:
		pts[0] += Vector3(0.08, -0.04, 0.05) * r
		pts[2] += Vector3(0.12, 0.08, -0.06) * r
		pts[3] += Vector3(-0.08, -0.04, 0.10) * r
		pts[4] += Vector3(-0.06, 0.06, 0.10) * r
	var tris: Array[int] = [
		0, 2, 4,  0, 4, 3,  0, 3, 5,  0, 5, 2,
		1, 4, 2,  1, 3, 4,  1, 5, 3,  1, 2, 5,
	]
	for idx in tris:
		var rp: Vector3 = pts[idx]
		st.set_color(col.lightened(0.06) if rp.y > 0.0 else col.darkened(0.12))
		st.set_normal(rp.normalized())
		st.add_vertex(center + rp)

func _add_crystal_spire(st: SurfaceTool, base_pos: Vector3, h: float, r: float, rot: Vector3, col: Color) -> void:
	var xf: Transform3D = Transform3D(Basis.from_euler(rot), base_pos)
	var nb: Basis = xf.basis.inverse().transposed()
	var apex: Vector3 = Vector3(0.0, h, 0.0)
	var b0: Vector3 = Vector3(r, 0.0, 0.0)
	var b1: Vector3 = Vector3(-r * 0.5, 0.0, r * 0.866)
	var b2: Vector3 = Vector3(-r * 0.5, 0.0, -r * 0.866)
	var pairs: Array = [[b0, b1], [b1, b2], [b2, b0]]
	for pr in pairs:
		var v0: Vector3 = pr[0] as Vector3
		var v1: Vector3 = pr[1] as Vector3
		var fn: Vector3 = (v1 - apex).cross(v0 - apex).normalized()
		st.set_color(col.lightened(0.12)); st.set_normal((nb * fn).normalized()); st.add_vertex(xf * apex)
		st.set_color(col); st.set_normal((nb * fn).normalized()); st.add_vertex(xf * v1)
		st.set_color(col.darkened(0.12)); st.set_normal((nb * fn).normalized()); st.add_vertex(xf * v0)

func _setup_assets() -> void:
	var fnl: FastNoiseLite = FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = 0.11
	fnl.fractal_octaves = 2
	var img: Image = fnl.get_seamless_image(64, 64)
	img.bump_map_to_normal_map(1.8)
	img.generate_mipmaps()
	_eco_normal_tex = ImageTexture.create_from_image(img)

	_flora_mat = StandardMaterial3D.new()
	_flora_mat.vertex_color_use_as_albedo = true
	_flora_mat.roughness = 0.62
	_flora_mat.rim_enabled = true
	_flora_mat.rim = 0.25
	_flora_mat.normal_enabled = true
	_flora_mat.normal_texture = _eco_normal_tex
	_flora_mat.normal_scale = 0.55
	_flora_mat.uv1_triplanar = true
	_flora_mat.uv1_scale = Vector3(2.5, 2.5, 2.5)
	_flora_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL

	_glow_flora_mat = _flora_mat.duplicate() as StandardMaterial3D
	_glow_flora_mat.roughness = 0.28
	_glow_flora_mat.clearcoat_enabled = true
	_glow_flora_mat.clearcoat = 0.72
	_glow_flora_mat.clearcoat_roughness = 0.18
	_glow_flora_mat.rim = 0.36

	# 1. Baked Trees: 3-seg trunk (6 tris) + 2 x 4-seg cones (12 tris) = 18 tris (was 40!)
	for tk in [["tree_a", Color(0.18, 0.46, 0.20)], ["tree_b", Color(0.24, 0.50, 0.18)]]:
		var st_t: SurfaceTool = SurfaceTool.new()
		st_t.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_smooth_tube(st_t, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 2.2, 0.0), 0.34, 0.20, 3, Color(0.36, 0.24, 0.14))
		_add_smooth_cone(st_t, 1.6, 2.2, 1.48, 4, tk[1] as Color, true)
		_add_smooth_cone(st_t, 2.9, 1.8, 1.12, 4, (tk[1] as Color).lightened(0.06), true)
		st_t.index()
		_baked_meshes[str(tk[0])] = st_t.commit()

	# 2. Baked Flowers: 3 x 3-seg stems (18 tris) + 3 x 4-tri open cups (12 tris) = 30 tris (was 69!)
	for fk in [["flower_pink", Color(0.98, 0.46, 0.68)], ["flower_gold", Color(1.0, 0.82, 0.22)], ["flower_violet", Color(0.70, 0.46, 0.96)]]:
		var st_f: SurfaceTool = SurfaceTool.new()
		st_f.begin(Mesh.PRIMITIVE_TRIANGLES)
		var fcol: Color = fk[1] as Color
		for i in range(3):
			var ang: float = float(i) * TAU / 3.0
			var bp: Vector3 = Vector3(cos(ang) * 0.22, 0.0, sin(ang) * 0.22)
			var tp: Vector3 = bp + Vector3(0.0, 0.46 + float(i % 2) * 0.06, 0.0)
			_add_smooth_tube(st_f, bp, tp, 0.048, 0.032, 3, Color(0.24, 0.56, 0.22))
			# 4-tri open flower cup (zero underside cap)
			var pr: float = 0.22
			var c_pts: Array[Vector3] = [
				tp + Vector3(pr, 0.09, 0.0),
				tp + Vector3(0.0, 0.09, pr),
				tp + Vector3(-pr, 0.09, 0.0),
				tp + Vector3(0.0, 0.09, -pr),
			]
			for ci in range(4):
				var cni: int = (ci + 1) % 4
				var fn: Vector3 = (c_pts[ci] - tp).cross(c_pts[cni] - tp).normalized()
				st_f.set_color(fcol.darkened(0.08)); st_f.set_normal(Vector3.UP); st_f.add_vertex(tp)
				st_f.set_color(fcol.lightened(0.08)); st_f.set_normal((-fn + Vector3.UP).normalized()); st_f.add_vertex(c_pts[cni])
				st_f.set_color(fcol.lightened(0.08)); st_f.set_normal((-fn + Vector3.UP).normalized()); st_f.add_vertex(c_pts[ci])
		st_f.index()
		_baked_meshes[str(fk[0])] = st_f.commit()

	# 3. Baked Fruit Bushes: 1 dome (16 tris) + 3 octa-berries (24 tris) = 40 tris (was 120!)
	for bk in [["fruit_red", Color(0.92, 0.22, 0.24)], ["fruit_orange", Color(0.98, 0.56, 0.14)]]:
		var st_b: SurfaceTool = SurfaceTool.new()
		st_b.begin(Mesh.PRIMITIVE_TRIANGLES)
		_add_smooth_octa(st_b, Vector3(0.0, 0.26, 0.0), 0.44, Vector3(1.12, 0.78, 1.12), Color(0.20, 0.48, 0.19))
		for i in range(3):
			var a: float = float(i) * TAU / 3.0 + 0.4
			_add_smooth_octa(st_b, Vector3(cos(a) * 0.34, 0.38 + float(i % 2) * 0.08, sin(a) * 0.34), 0.16, Vector3.ONE, bk[1] as Color)
		st_b.index()
		_baked_meshes[str(bk[0])] = st_b.commit()

	# 4. Baked Leaf Shrub: 4 sculpted diamond leaves (16 tris) + 1 bud (8 tris) = 24 tris (was 78!)
	var st_l: SurfaceTool = SurfaceTool.new()
	st_l.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lcol: Color = Color(0.34, 0.72, 0.26)
	for i in range(4):
		var a: float = float(i) * TAU / 4.0
		var dir: Vector3 = Vector3(cos(a), 0.0, sin(a))
		var side: Vector3 = Vector3(-sin(a), 0.0, cos(a))
		var p_base: Vector3 = dir * 0.06 + Vector3(0.0, 0.12, 0.0)
		var p_mid_l: Vector3 = dir * 0.28 + side * 0.18 + Vector3(0.0, 0.24, 0.0)
		var p_mid_r: Vector3 = dir * 0.28 - side * 0.18 + Vector3(0.0, 0.24, 0.0)
		var p_tip: Vector3 = dir * 0.52 + Vector3(0.0, 0.16, 0.0)
		var n_up: Vector3 = Vector3(dir.x * 0.15, 0.96, dir.z * 0.15).normalized()
		# Top 2 tris + underside 2 tris? No: 4 leaves x 2 top + 2 subtle tilt = 16 tris with double-sided look via thick diamond!
		var p_top_c: Vector3 = dir * 0.28 + Vector3(0.0, 0.29, 0.0)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_base)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_mid_l)
		st_l.set_color(lcol.lightened(0.08)); st_l.set_normal(Vector3.UP); st_l.add_vertex(p_top_c)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_base)
		st_l.set_color(lcol.lightened(0.08)); st_l.set_normal(Vector3.UP); st_l.add_vertex(p_top_c)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_mid_r)
		st_l.set_color(lcol.lightened(0.08)); st_l.set_normal(Vector3.UP); st_l.add_vertex(p_top_c)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_mid_l)
		st_l.set_color(lcol.lightened(0.14)); st_l.set_normal(n_up); st_l.add_vertex(p_tip)
		st_l.set_color(lcol.lightened(0.08)); st_l.set_normal(Vector3.UP); st_l.add_vertex(p_top_c)
		st_l.set_color(lcol.lightened(0.14)); st_l.set_normal(n_up); st_l.add_vertex(p_tip)
		st_l.set_color(lcol); st_l.set_normal(n_up); st_l.add_vertex(p_mid_r)
	_add_smooth_octa(st_l, Vector3(0.0, 0.20, 0.0), 0.24, Vector3(1.0, 0.72, 1.0), lcol.darkened(0.12))
	st_l.index()
	_baked_meshes["leaf_shrub"] = st_l.commit()

	# 5. Baked Resin Root: 4-seg stump (8 tris) + 3 x 3-sided amber crystal spires (9 tris) = 17 tris (was 34!)
	var st_r: SurfaceTool = SurfaceTool.new()
	st_r.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_smooth_tube(st_r, Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.56, 0.0), 0.26, 0.16, 4, Color(0.36, 0.24, 0.14))
	for i in range(3):
		var a: float = float(i) * TAU / 3.0
		_add_crystal_spire(st_r, Vector3(cos(a) * 0.24, 0.04, sin(a) * 0.24), 0.52, 0.17, Vector3(0.18 if i == 0 else -0.14, a, 0.16 if i == 1 else -0.12), Color(0.96, 0.60, 0.14))
	st_r.index()
	_baked_meshes["resin_root"] = st_r.commit()

	# 6. Baked Sculpted Boulder: smooth irregular octahedron = 8 tris (was 12!)
	var st_rk: SurfaceTool = SurfaceTool.new()
	st_rk.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_smooth_octa(st_rk, Vector3.ZERO, 0.52, Vector3(1.12, 0.78, 1.04), Color(0.50, 0.51, 0.55), true)
	st_rk.index()
	_baked_meshes["rock"] = st_rk.commit()

func get_asset_triangle_counts() -> Dictionary:
	var out: Dictionary = {}
	for pair in [
		["tree", "tree_a"],
		["flower", "flower_pink"],
		["fruit_bush", "fruit_red"],
		["leaf_shrub", "leaf_shrub"],
		["resin_root", "resin_root"],
		["rock", "rock"],
	]:
		var m: ArrayMesh = _baked_meshes.get(str(pair[1])) as ArrayMesh
		var tris: int = 0
		if m != null and m.get_surface_count() > 0:
			var arr: Array = m.surface_get_arrays(0)
			if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null:
				tris = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
				tris = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		out[str(pair[0])] = tris
	return out

func get_decor_draw_batch_count() -> int:
	return _decor_batches.size()

func _ensure_decor_batches() -> void:
	if not is_instance_valid(decor_root):
		decor_root = Node3D.new()
		decor_root.name = "SurfaceDecor"
		add_child(decor_root)
	if not _decor_batches.is_empty():
		return
	for key in ["tree_a", "tree_b", "rock"]:
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "DecorBatch_" + str(key)
		mmi.material_override = _flora_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if str(key) != "rock" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _baked_meshes[str(key)] as ArrayMesh
		mm.instance_count = _DECOR_INITIAL_CAP
		mm.visible_instance_count = 0
		mmi.multimesh = mm
		decor_root.add_child(mmi)
		_decor_batches[str(key)] = mmi
		_decor_batch_caps[str(key)] = _DECOR_INITIAL_CAP
		_decor_batch_counts[str(key)] = 0
		var t_arr: Array[Transform3D] = []
		_batch_transforms[str(key)] = t_arr

func _alloc_decor_instance(key: String, xform: Transform3D, start_visible: bool) -> int:
	_ensure_decor_batches()
	var mmi: MultiMeshInstance3D = _decor_batches[key] as MultiMeshInstance3D
	var mm: MultiMesh = mmi.multimesh
	var idx: int = int(_decor_batch_counts[key])
	var cap: int = int(_decor_batch_caps[key])
	var t_arr: Array[Transform3D] = _batch_transforms[key] as Array[Transform3D]
	if idx >= cap:
		var new_cap: int = cap * 2
		mm.instance_count = new_cap
		for i in range(t_arr.size()):
			mm.set_instance_transform(i, t_arr[i])
		_decor_batch_caps[key] = new_cap
	t_arr.append(xform if start_visible else _HIDDEN_XFORM)
	mm.set_instance_transform(idx, xform if start_visible else _HIDDEN_XFORM)
	_decor_batch_counts[key] = idx + 1
	mm.visible_instance_count = idx + 1
	return idx

func clear_all() -> void:
	for hn in harvest_nodes:
		var n: Node3D = hn.get("node") as Node3D
		if is_instance_valid(n):
			n.queue_free()
	harvest_nodes.clear()
	_regrowing_nodes.clear()
	_regrowing_ids.clear()
	decor_items.clear()
	_populated_chunks.clear()
	_used_cells.clear()
	_chunk_decor.clear()
	_chunk_harvest.clear()
	_chunk_decor_vis.clear()
	_exclusion_zones.clear()
	_decor_batches.clear()
	_decor_batch_caps.clear()
	_decor_batch_counts.clear()
	_batch_transforms.clear()
	if is_instance_valid(decor_root):
		decor_root.queue_free()
		decor_root = null
	if is_instance_valid(harvest_root):
		harvest_root.queue_free()
		harvest_root = null

func register_exclusion_zone(cell: Vector3i, radius: int = 5) -> void:
	_exclusion_zones.append({"x": cell.x, "z": cell.z, "r": radius})
	# Hide any pooled MultiMesh decor already inside the rival anthill pad in-place
	var r2: int = radius * radius
	for i in range(decor_items.size() - 1, -1, -1):
		var d: Dictionary = decor_items[i]
		var c: Vector3i = d["cell"] as Vector3i
		var dx: int = c.x - cell.x
		var dz: int = c.z - cell.z
		if dx * dx + dz * dz <= r2:
			d["hidden"] = true
			var bkey: String = str(d.get("batch", ""))
			var bidx: int = int(d.get("idx", -1))
			if bidx >= 0 and _decor_batches.has(bkey):
				var mm: MultiMesh = (_decor_batches[bkey] as MultiMeshInstance3D).multimesh
				mm.set_instance_transform(bidx, _HIDDEN_XFORM)
				var t_arr: Array[Transform3D] = _batch_transforms[bkey] as Array[Transform3D]
				if bidx < t_arr.size():
					t_arr[bidx] = _HIDDEN_XFORM
			decor_items.remove_at(i)

func _is_excluded(x: int, z: int) -> bool:
	for ez in _exclusion_zones:
		var dx: int = x - int(ez["x"])
		var dz: int = z - int(ez["z"])
		var r: int = int(ez["r"])
		if dx * dx + dz * dz <= r * r:
			return true
	return false

func _chunk_hash(cx: int, cz: int) -> int:
	var n: int = cx * 73856093 ^ cz * 19349663 ^ _world_seed * 83492791
	return abs(n)

func ensure_chunk_populated(cx: int, cz: int) -> void:
	var ck: Vector2i = Vector2i(cx, cz)
	if _populated_chunks.has(ck):
		return
	_populated_chunks[ck] = true
	if not is_instance_valid(decor_root):
		decor_root = Node3D.new()
		decor_root.name = "SurfaceDecor"
		add_child(decor_root)
	if not is_instance_valid(harvest_root):
		harvest_root = Node3D.new()
		harvest_root.name = "SurfaceHarvest"
		add_child(harvest_root)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _chunk_hash(cx, cz) + 41
	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var cs: int = GameConstants.CHUNK_SIZE
	var x0: int = cx * cs
	var z0: int = cz * cs
	var dec_list: Array = []
	var h_list: Array = []

	# 1 tree attempt (outside inner clearing)
	if rng.randf() < 0.72:
		var tx: int = x0 + rng.randi_range(0, cs - 1)
		var tz: int = z0 + rng.randi_range(0, cs - 1)
		var dq: float = Vector2(float(tx - q.x), float(tz - q.z)).length()
		if dq >= 16.0 and not _used_cells.has(Vector2i(tx, tz)) and not _is_excluded(tx, tz):
			_used_cells[Vector2i(tx, tz)] = true
			dec_list.append(_spawn_tree(tx, tz, rng))

	# 1 rock attempt
	if rng.randf() < 0.45:
		var rx: int = x0 + rng.randi_range(0, cs - 1)
		var rz: int = z0 + rng.randi_range(0, cs - 1)
		var dq2: float = Vector2(float(rx - q.x), float(rz - q.z)).length()
		if dq2 >= 12.0 and not _used_cells.has(Vector2i(rx, rz)) and not _is_excluded(rx, rz):
			_used_cells[Vector2i(rx, rz)] = true
			dec_list.append(_spawn_rock(rx, rz, rng))

	# 1-2 harvest nodes per chunk across the infinite meadow
	var h_count: int = 2 if rng.randf() < 0.55 else 1
	for _hi in range(h_count):
		var hx: int = x0 + rng.randi_range(0, cs - 1)
		var hz: int = z0 + rng.randi_range(0, cs - 1)
		var de: float = Vector2(float(hx - ent.x), float(hz - ent.z)).length()
		if de < 3.5 or _used_cells.has(Vector2i(hx, hz)) or _is_excluded(hx, hz):
			continue
		_used_cells[Vector2i(hx, hz)] = true
		var roll: float = rng.randf()
		var ntype: int = GameConstants.SurfaceNodeType.FLOWER
		var max_c: float = 20.0
		if roll < 0.30:
			ntype = GameConstants.SurfaceNodeType.FLOWER; max_c = 20.0
		elif roll < 0.54:
			ntype = GameConstants.SurfaceNodeType.FRUIT_BUSH; max_c = 16.0
		elif roll < 0.84:
			ntype = GameConstants.SurfaceNodeType.LEAF_SHRUB; max_c = 22.0
		else:
			ntype = GameConstants.SurfaceNodeType.RESIN_ROOT; max_c = 16.0
		h_list.append(_create_harvest_node(ntype, hx, hz, max_c, rng))

	if _chunk_decor.has(ck):
		(_chunk_decor[ck] as Array).append_array(dec_list)
	else:
		_chunk_decor[ck] = dec_list
	if _chunk_harvest.has(ck):
		(_chunk_harvest[ck] as Array).append_array(h_list)
	else:
		_chunk_harvest[ck] = h_list

func populate(seed_val: int = 4219) -> void:
	clear_all()
	_world_seed = seed_val
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_val + 1337

	decor_root = Node3D.new()
	decor_root.name = "SurfaceDecor"
	add_child(decor_root)
	harvest_root = Node3D.new()
	harvest_root.name = "SurfaceHarvest"
	add_child(harvest_root)

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	for x in range(ent.x - 4, ent.x + 5):
		for z in range(ent.z - 3, ent.z + 5):
			_used_cells[Vector2i(x, z)] = true

	# Guaranteed starter harvest nodes right outside our entrance
	_spawn_node_forced(GameConstants.SurfaceNodeType.FLOWER, ent.x - 2, ent.z - 3, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FLOWER, ent.x - 4, ent.z - 4, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.LEAF_SHRUB, ent.x + 2, ent.z - 3, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.LEAF_SHRUB, ent.x + 4, ent.z - 4, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FRUIT_BUSH, ent.x - 3, ent.z - 2, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.FRUIT_BUSH, ent.x + 3, ent.z - 5, _used_cells, rng)
	_spawn_node_forced(GameConstants.SurfaceNodeType.RESIN_ROOT, ent.x + 3, ent.z - 2, _used_cells, rng)

	# Pre-populate starter chunks so starter foraging has rich nearby patches
	for cz in range(1, 11):
		for cx in range(1, 11):
			ensure_chunk_populated(cx, cz)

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
	var entry: Dictionary = _create_harvest_node(ntype, x, z, 14.0, rng)
	var ck: Vector2i = Vector2i(x >> 3, z >> 3)
	if not _chunk_harvest.has(ck):
		_chunk_harvest[ck] = []
	(_chunk_harvest[ck] as Array).append(entry)

func _create_harvest_node(ntype: int, x: int, z: int, max_charges: float, rng: RandomNumberGenerator) -> Dictionary:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var cell: Vector3i = Vector3i(x, sy + 1, z)
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)

	var root: Node3D = Node3D.new()
	root.position = Vector3(float(x) + 0.5, fy, float(z) + 0.5)
	root.visible = (current_slice_y >= GameConstants.SURFACE_Y and cell.y <= current_slice_y + 1)
	if not is_instance_valid(harvest_root):
		harvest_root = Node3D.new()
		harvest_root.name = "SurfaceHarvest"
		add_child(harvest_root)
	harvest_root.add_child(root)

	var vis: MeshInstance3D = MeshInstance3D.new()
	vis.rotation.y = rng.randf() * TAU
	match ntype:
		GameConstants.SurfaceNodeType.FLOWER:
			var f_keys: Array[String] = ["flower_pink", "flower_gold", "flower_violet"]
			vis.mesh = _baked_meshes[f_keys[rng.randi_range(0, 2)]] as ArrayMesh
			vis.material_override = _glow_flora_mat
			vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		GameConstants.SurfaceNodeType.FRUIT_BUSH:
			vis.mesh = _baked_meshes["fruit_red" if rng.randf() > 0.4 else "fruit_orange"] as ArrayMesh
			vis.material_override = _glow_flora_mat
			vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		GameConstants.SurfaceNodeType.LEAF_SHRUB:
			vis.mesh = _baked_meshes["leaf_shrub"] as ArrayMesh
			vis.material_override = _flora_mat
			vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		GameConstants.SurfaceNodeType.RESIN_ROOT:
			vis.mesh = _baked_meshes["resin_root"] as ArrayMesh
			vis.material_override = _glow_flora_mat
			vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(vis)

	var entry: Dictionary = {
		"id": _next_id,
		"type": ntype,
		"cell": cell,
		"charges": max_charges,
		"max_charges": max_charges,
		"regrow": 0.0,
		"node": root,
		"visual": vis,
	}
	harvest_nodes.append(entry)
	_next_id += 1
	return entry

func _spawn_tree(x: int, z: int, rng: RandomNumberGenerator) -> Dictionary:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)
	var bkey: String = "tree_a" if rng.randf() > 0.38 else "tree_b"
	var sc: float = rng.randf_range(0.85, 1.35)
	var b: Basis = Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(Vector3(sc, sc, sc))
	var xf: Transform3D = Transform3D(b, Vector3(float(x) + 0.5, fy, float(z) + 0.5))
	var start_vis: bool = (current_slice_y >= GameConstants.SURFACE_Y) and (world == null or world.is_chunk_active(x >> 3, z >> 3))
	var idx: int = _alloc_decor_instance(bkey, xf, start_vis)
	var entry: Dictionary = {"cell": Vector3i(x, sy + 1, z), "batch": bkey, "idx": idx, "xform": xf, "hidden": false}
	decor_items.append(entry)
	return entry

func _spawn_rock(x: int, z: int, rng: RandomNumberGenerator) -> Dictionary:
	var sy: int = world.get_surface_y(x, z) if world != null else GameConstants.SURFACE_Y
	var fy: float = world.get_exact_floor_y(float(x) + 0.5, float(z) + 0.5, sy + 1) if world != null else float(sy + 1)
	var sc: float = rng.randf_range(0.65, 1.25)
	var b: Basis = Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf() * TAU, rng.randf_range(-0.15, 0.15))).scaled(Vector3(sc, sc * rng.randf_range(0.7, 1.15), sc))
	var xf: Transform3D = Transform3D(b, Vector3(float(x) + 0.5, fy + 0.18 * sc, float(z) + 0.5))
	var start_vis: bool = (current_slice_y >= GameConstants.SURFACE_Y) and (world == null or world.is_chunk_active(x >> 3, z >> 3))
	var idx: int = _alloc_decor_instance("rock", xf, start_vis)
	var entry: Dictionary = {"cell": Vector3i(x, sy + 1, z), "batch": "rock", "idx": idx, "xform": xf, "hidden": false}
	decor_items.append(entry)
	return entry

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
		if taken > 0.0 and not _regrowing_ids.has(node_id):
			_regrowing_ids[node_id] = true
			_regrowing_nodes.append(hn)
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
	for i in range(_regrowing_nodes.size() - 1, -1, -1):
		var hn: Dictionary = _regrowing_nodes[i]
		var ch: float = float(hn["charges"])
		var mx: float = float(hn["max_charges"])
		if ch < mx:
			var next_ch: float = minf(mx, ch + delta * 0.24)
			hn["charges"] = next_ch
			_update_node_scale(hn)
			if next_ch >= mx:
				_regrowing_ids.erase(int(hn["id"]))
				_regrowing_nodes.remove_at(i)
		else:
			_regrowing_ids.erase(int(hn["id"]))
			_regrowing_nodes.remove_at(i)

func set_slice_y(y: int) -> void:
	current_slice_y = y
	update_chunk_visibility(world)

func update_chunk_visibility(p_world: VoxelWorld = null) -> void:
	var w: VoxelWorld = p_world if p_world != null else world
	var show_surface: bool = (current_slice_y >= GameConstants.SURFACE_Y)
	if is_instance_valid(decor_root):
		decor_root.visible = show_surface
	if is_instance_valid(harvest_root):
		harvest_root.visible = show_surface
	if w != null and show_surface:
		for ak in w.active_chunk_map.keys():
			var ck: Vector2i = ak as Vector2i
			ensure_chunk_populated(ck.x, ck.y)
	for ck_d in _chunk_decor.keys():
		var ckd: Vector2i = ck_d as Vector2i
		var c_ok: bool = show_surface and (w.is_chunk_active(ckd.x, ckd.y) if w != null else true)
		var prev_vis: bool = bool(_chunk_decor_vis.get(ckd, not c_ok))
		if c_ok == prev_vis:
			continue
		_chunk_decor_vis[ckd] = c_ok
		for d in (_chunk_decor[ck_d] as Array):
			var dd: Dictionary = d as Dictionary
			var bkey: String = str(dd.get("batch", ""))
			var bidx: int = int(dd.get("idx", -1))
			if bidx < 0 or not _decor_batches.has(bkey):
				continue
			var out_xf: Transform3D = (dd["xform"] as Transform3D) if (c_ok and not bool(dd.get("hidden", false))) else _HIDDEN_XFORM
			var mm: MultiMesh = (_decor_batches[bkey] as MultiMeshInstance3D).multimesh
			mm.set_instance_transform(bidx, out_xf)
			var t_arr: Array[Transform3D] = _batch_transforms[bkey] as Array[Transform3D]
			if bidx < t_arr.size():
				t_arr[bidx] = out_xf
	for ck_h in _chunk_harvest.keys():
		var ckh: Vector2i = ck_h as Vector2i
		var c_ok2: bool = w.is_chunk_active(ckh.x, ckh.y) if w != null else true
		for hn in (_chunk_harvest[ck_h] as Array):
			var hnd: Dictionary = hn as Dictionary
			var c2: Vector3i = hnd["cell"] as Vector3i
			var n2: Node3D = hnd.get("node") as Node3D
			if is_instance_valid(n2):
				n2.visible = (c2.y <= current_slice_y + 1 and show_surface and c_ok2)
