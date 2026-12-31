class_name AntMeshBuilder
extends RefCounted

const BODY_HEIGHT: float = 0.145

static var _baked_ant_cache: Dictionary = {} # key -> {"body": ArrayMesh, "gaster": ArrayMesh, "tripod_a": ArrayMesh, "tripod_b": ArrayMesh, "antennae": ArrayMesh}
static var _baked_prey_cache: Dictionary = {} # prey_type -> ArrayMesh
static var _baked_brood_cache: Dictionary = {} # stage -> ArrayMesh
static var _baked_mite_mesh: ArrayMesh = null
static var _baked_mini_beetle_mesh: ArrayMesh = null
static var _mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _chitin_mat: StandardMaterial3D = null

static func _get_chitin_mat() -> StandardMaterial3D:
	if _chitin_mat != null:
		return _chitin_mat
	_chitin_mat = StandardMaterial3D.new()
	_chitin_mat.vertex_color_use_as_albedo = true
	_chitin_mat.roughness = 0.36
	_chitin_mat.metallic = 0.22
	_chitin_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return _chitin_mat

static func _get_mat(key: String, col: Color, rough: float = 0.44, metal: float = 0.16, emission: Color = Color.BLACK, e_energy: float = 0.0) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if e_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = e_energy
	_mat_cache[key] = mat
	return mat

static func _get_sphere(key: String, r: float, h: float, seg: int = 7, rings: int = 4) -> SphereMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as SphereMesh
	var m: SphereMesh = SphereMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = seg
	m.rings = rings
	_mesh_cache[key] = m
	return m

static func _get_box(key: String, sz: Vector3) -> BoxMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as BoxMesh
	var m: BoxMesh = BoxMesh.new()
	m.size = sz
	_mesh_cache[key] = m
	return m

static func _get_cyl(key: String, rt: float, rb: float, h: float, seg: int = 6) -> CylinderMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as CylinderMesh
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = seg
	_mesh_cache[key] = m
	return m

static func _get_prism(key: String, sz: Vector3) -> PrismMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as PrismMesh
	var m: PrismMesh = PrismMesh.new()
	m.size = sz
	_mesh_cache[key] = m
	return m

# --- Fast SurfaceTool geometry bakers (keeps 100% connected high-detail anatomy in 1 ArrayMesh!) ---
static func _st_append_mesh(st: SurfaceTool, mesh: Mesh, xform: Transform3D, col: Color) -> void:
	var arrays: Array = mesh.get_mesh_arrays()
	if arrays.is_empty():
		return
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var n_basis: Basis = xform.basis.inverse().transposed()
	var count: int = indices.size() if not indices.is_empty() else verts.size()
	for i in range(count):
		var vi: int = indices[i] if not indices.is_empty() else i
		var p: Vector3 = xform * verts[vi]
		var n: Vector3 = (n_basis * norms[vi]).normalized()
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)

static func _st_add_sphere(st: SurfaceTool, pos: Vector3, r: float, sc: Vector3, col: Color, rot: Vector3 = Vector3.ZERO, seg: int = 7, rings: int = 4) -> void:
	var m: SphereMesh = _get_sphere("st_sp_%.4f_%d_%d" % [r, seg, rings], r, r * 2.0, seg, rings)
	var b: Basis = Basis.from_euler(rot).scaled(sc)
	_st_append_mesh(st, m, Transform3D(b, pos), col)

static func _st_add_box(st: SurfaceTool, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var m: BoxMesh = _get_box("st_bx_%.3f_%.3f_%.3f" % [sz.x, sz.y, sz.z], sz)
	var b: Basis = Basis.from_euler(rot)
	_st_append_mesh(st, m, Transform3D(b, pos), col)

static func _st_add_limb(st: SurfaceTool, p_from: Vector3, p_to: Vector3, r_start: float, r_end: float, col: Color, segs: int = 6) -> void:
	var vec: Vector3 = p_to - p_from
	var length: float = vec.length()
	if length < 0.0005:
		return
	var dir: Vector3 = vec / length
	var up_ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var z_axis: Vector3 = dir.cross(x_axis).normalized()
	var cyl: CylinderMesh = _get_cyl("st_cy_%.4f_%.4f_%.4f_%d" % [r_start, r_end, length, segs], r_end, r_start, length, segs)
	_st_append_mesh(st, cyl, Transform3D(Basis(x_axis, dir, z_axis), (p_from + p_to) * 0.5), col)

static func _bake_ant_meshes(race_id: int, caste: int, tier: int = 1) -> Dictionary:
	var max_t: int = GameConstants.MAX_QUEEN_LEVEL if caste == GameConstants.AntCaste.QUEEN else GameConstants.MAX_CASTE_TIER
	var t_clamped: int = clampi(tier, 1, max_t)
	var key: String = "%d_%d_%d" % [race_id, caste, t_clamped]
	if _baked_ant_cache.has(key):
		return _baked_ant_cache[key] as Dictionary

	var race: Dictionary = AntRaceData.get_race(race_id)
	var prim: Color = race.get("primary_color", Color(0.2, 0.2, 0.2)) as Color
	var sec: Color = race.get("secondary_color", Color(0.4, 0.4, 0.4)) as Color
	var acc: Color = race.get("accent_color", Color(0.8, 0.8, 0.8)) as Color
	var dark: Color = prim.darkened(0.32)
	var band: Color = sec.darkened(0.38)
	var joint: Color = prim.lightened(0.14)
	var bronze_col: Color = Color(0.82, 0.56, 0.28)
	var silver_col: Color = Color(0.78, 0.84, 0.90)
	var gold_col: Color = Color(0.98, 0.78, 0.24)
	var platinum_col: Color = Color(0.86, 0.92, 1.00)
	var mythic_col: Color = Color(1.00, 0.86, 0.34)
	var eye_col: Color = Color(0.95, 0.14, 0.20) if race_id == GameConstants.AntRace.VAMPIRE else Color(0.05, 0.05, 0.06)
	var gaster_glow: bool = bool(race.get("gaster_glow", false))

	# 1. Baked Body (3-segment thorax + spines/wings/crest + cervix + sculpted head/cheeks/clypeus/eyes/ocelli/crown/mandibles + 2-node waist)
	var st_body: SurfaceTool = SurfaceTool.new()
	st_body.begin(Mesh.PRIMITIVE_TRIANGLES)

	_st_add_limb(st_body, Vector3(0.0, 0.012, -0.13), Vector3(0.0, 0.008, 0.125), 0.044, 0.042, dark, 7)
	_st_add_sphere(st_body, Vector3(0.0, 0.014, -0.095), 0.072, Vector3(1.04, 0.92, 1.18), prim, Vector3.ZERO, 8, 5)
	_st_add_sphere(st_body, Vector3(0.0, 0.022, 0.002), 0.064, Vector3(0.88, 0.95, 1.18), sec, Vector3.ZERO, 8, 5)
	_st_add_sphere(st_body, Vector3(0.0, 0.008, 0.092), 0.066, Vector3(0.92, 0.96, 1.20), prim, Vector3.ZERO, 8, 5)

	if race_id == GameConstants.AntRace.RED or race_id == GameConstants.AntRace.VAMPIRE or caste == GameConstants.AntCaste.SOLDIER:
		for sx in [-1.0, 1.0]:
			_st_add_limb(st_body, Vector3(sx * 0.032, 0.052, 0.088), Vector3(sx * 0.058, 0.098, 0.132), 0.014, 0.003, acc, 5)

	if caste == GameConstants.AntCaste.QUEEN:
		for sx in [-1.0, 1.0]:
			_st_add_box(st_body, Vector3(sx * 0.048, 0.064, 0.012), Vector3(0.038, 0.016, 0.105), gold_col if t_clamped >= 3 else acc, Vector3(-0.12, -sx * 0.22, -sx * 0.35))
		if t_clamped >= 3:
			_st_add_box(st_body, Vector3(0.0, 0.078, -0.005), Vector3(0.118, 0.022, 0.155), gold_col)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_limb(st_body, Vector3(sx * 0.045, 0.072, 0.080), Vector3(sx * 0.088, 0.145, 0.135), 0.018, 0.004, gold_col, 5)

	if caste == GameConstants.AntCaste.SPECIALIST:
		_st_add_box(st_body, Vector3(0.0, 0.072, 0.002), Vector3(0.092, 0.026, 0.072), acc)

	# Baked visual tier armor, harvest pods & war-horns (zero extra draw calls!)
	if caste == GameConstants.AntCaste.WORKER and t_clamped >= 2:
		var w_trim: Color = bronze_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		_st_add_box(st_body, Vector3(0.0, 0.068, -0.02), Vector3(0.105, 0.022, 0.16), w_trim)
		if t_clamped >= 3:
			_st_add_box(st_body, Vector3(0.0, 0.082, 0.01), Vector3(0.068, 0.018, 0.19), w_trim)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_box(st_body, Vector3(sx * 0.068, 0.052, -0.045), Vector3(0.032, 0.036, 0.088), platinum_col if t_clamped == 4 else mythic_col)
	elif caste == GameConstants.AntCaste.SPECIALIST and t_clamped >= 2:
		var f_trim: Color = acc if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		for sx in [-1.0, 1.0]:
			_st_add_sphere(st_body, Vector3(sx * 0.068, 0.044, 0.056), 0.036, Vector3(0.9, 1.0, 1.25), acc, Vector3.ZERO, 6, 4)
		_st_add_box(st_body, Vector3(0.0, 0.084, 0.004), Vector3(0.112, 0.020, 0.095), f_trim)
		if t_clamped >= 3:
			_st_add_limb(st_body, Vector3(0.0, 0.090, 0.004), Vector3(0.0, 0.135, -0.020), 0.036, 0.012, f_trim, 6)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_box(st_body, Vector3(sx * 0.062, 0.072, 0.025), Vector3(0.024, 0.018, 0.105), platinum_col if t_clamped == 4 else mythic_col)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_limb(st_body, Vector3(sx * 0.036, 0.092, 0.015), Vector3(sx * 0.068, 0.155, -0.030), 0.018, 0.004, mythic_col, 5)
	elif caste == GameConstants.AntCaste.SOLDIER and t_clamped >= 2:
		var s_trim: Color = silver_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		for sx in [-1.0, 1.0]:
			_st_add_limb(st_body, Vector3(sx * 0.042, 0.052, 0.075), Vector3(sx * 0.082, 0.125, 0.145), 0.020, 0.004, s_trim, 5)
		_st_add_box(st_body, Vector3(0.0, 0.076, -0.025), Vector3(0.118, 0.026, 0.13), s_trim)
		if t_clamped >= 3:
			for sx in [-1.0, 1.0]:
				_st_add_limb(st_body, Vector3(sx * 0.045, 0.068, -0.085), Vector3(sx * 0.072, 0.140, -0.045), 0.018, 0.003, s_trim, 5)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_box(st_body, Vector3(sx * 0.074, 0.056, -0.015), Vector3(0.034, 0.038, 0.115), platinum_col if t_clamped == 4 else mythic_col)
				_st_add_limb(st_body, Vector3(sx * 0.048, 0.072, -0.090), Vector3(sx * 0.095, 0.168, -0.075), 0.020, 0.004, s_trim, 5)

	var head_anchor: Vector3 = Vector3(0.0, 0.012, -0.185)
	_st_add_limb(st_body, Vector3(0.0, 0.014, -0.115), head_anchor + Vector3(0.0, 0.0, 0.038), 0.028, 0.026, dark, 6)

	var head_r: float = 0.092 if caste == GameConstants.AntCaste.SOLDIER else 0.078
	if race_id == GameConstants.AntRace.VAMPIRE and caste == GameConstants.AntCaste.SPECIALIST:
		head_r = 0.086

	_st_add_sphere(st_body, head_anchor, head_r, Vector3(1.10, 0.90, 1.06), prim, Vector3.ZERO, 8, 5)
	for sx in [-1.0, 1.0]:
		_st_add_sphere(st_body, head_anchor + Vector3(sx * head_r * 0.58, 0.012, head_r * 0.34), head_r * 0.56, Vector3(0.96, 0.92, 1.05), prim, Vector3.ZERO, 6, 4)
		_st_add_sphere(st_body, head_anchor + Vector3(sx * head_r * 0.86, 0.018, -head_r * 0.30), 0.024, Vector3(0.75, 1.0, 1.18), eye_col, Vector3.ZERO, 6, 4)

	_st_add_box(st_body, head_anchor + Vector3(0.0, -head_r * 0.18, -head_r * 0.72), Vector3(head_r * 1.08, head_r * 0.42, head_r * 0.52), dark)

	if caste == GameConstants.AntCaste.QUEEN or caste == GameConstants.AntCaste.SPECIALIST:
		var oc_col: Color = Color(0.98, 0.82, 0.40)
		for op in [Vector3(0.0, head_r * 0.76, -0.008), Vector3(-0.022, head_r * 0.72, 0.016), Vector3(0.022, head_r * 0.72, 0.016)]:
			_st_add_sphere(st_body, head_anchor + op, 0.010, Vector3.ONE, oc_col, Vector3.ZERO, 5, 3)

	if caste == GameConstants.AntCaste.QUEEN:
		var crown_top: float = 0.068 + float(t_clamped - 1) * 0.006
		var crown_h: float = 1.15 + float(t_clamped - 1) * 0.09
		_st_add_limb(st_body, head_anchor + Vector3(0.0, head_r * 0.68, 0.01), head_anchor + Vector3(0.0, head_r * crown_h, 0.01), 0.048, crown_top, gold_col, 6)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_limb(st_body, head_anchor + Vector3(sx * 0.038, head_r * 0.90, 0.01), head_anchor + Vector3(sx * 0.072, head_r * (crown_h + 0.32), -0.02), 0.016, 0.003, gold_col, 5)
	elif caste == GameConstants.AntCaste.SOLDIER and t_clamped >= 3:
		var sh_col: Color = gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col)
		for sx in [-1.0, 1.0]:
			_st_add_limb(st_body, head_anchor + Vector3(sx * head_r * 0.56, head_r * 0.58, -0.01), head_anchor + Vector3(sx * head_r * 0.92, head_r * 1.32, -0.09), 0.018, 0.003, sh_col, 5)
		if t_clamped >= 5:
			_st_add_limb(st_body, head_anchor + Vector3(0.0, head_r * 0.72, 0.01), head_anchor + Vector3(0.0, head_r * 1.52, -0.05), 0.022, 0.005, mythic_col, 5)
	elif caste == GameConstants.AntCaste.WORKER and t_clamped >= 2:
		var h_trim: Color = bronze_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		_st_add_box(st_body, head_anchor + Vector3(0.0, head_r * 0.72, 0.0), Vector3(head_r * 1.25, 0.022, 0.046), h_trim)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_limb(st_body, head_anchor + Vector3(sx * head_r * 0.42, head_r * 0.68, 0.0), head_anchor + Vector3(sx * head_r * 0.68, head_r * 1.28, -0.04), 0.016, 0.004, mythic_col, 5)

	var has_fangs: bool = bool(race.get("has_fangs", false))
	var has_shears: bool = bool(race.get("has_shears", false))
	for sx in [-1.0, 1.0]:
		var j_base: Vector3 = head_anchor + Vector3(sx * 0.034, -0.026, -head_r * 0.76)
		_st_add_sphere(st_body, j_base, 0.014, Vector3.ONE, dark, Vector3.ZERO, 5, 3)
		if has_fangs:
			var f_mid: Vector3 = j_base + Vector3(sx * 0.026, -0.010, -0.072)
			var f_tip: Vector3 = f_mid + Vector3(-sx * 0.036, -0.008, -0.076)
			_st_add_limb(st_body, j_base, f_mid, 0.016, 0.011, dark, 5)
			_st_add_limb(st_body, f_mid, f_tip, 0.011, 0.003, Color(0.95, 0.22, 0.28), 5)
		elif has_shears:
			var sh_mid: Vector3 = j_base + Vector3(sx * 0.030, -0.002, -0.048)
			var sh_tip: Vector3 = sh_mid + Vector3(-sx * 0.034, 0.0, -0.046)
			_st_add_limb(st_body, j_base, sh_mid, 0.018, 0.016, acc, 5)
			_st_add_limb(st_body, sh_mid, sh_tip, 0.015, 0.005, acc, 5)
		else:
			var m_mid: Vector3 = j_base + Vector3(sx * 0.022, -0.004, -0.040)
			var m_tip: Vector3 = m_mid + Vector3(-sx * 0.028, 0.0, -0.036)
			_st_add_limb(st_body, j_base, m_mid, 0.014, 0.011, acc, 5)
			_st_add_limb(st_body, m_mid, m_tip, 0.010, 0.003, acc, 5)

	# 2-Node Waist (Petiole + Post-Petiole)
	var gaster_pivot_pos: Vector3 = Vector3(0.0, 0.016, 0.242)
	_st_add_limb(st_body, Vector3(0.0, 0.006, 0.112), gaster_pivot_pos + Vector3(0.0, 0.0, 0.028), 0.026, 0.028, dark, 6)
	_st_add_sphere(st_body, Vector3(0.0, 0.022, 0.160), 0.032, Vector3(0.85, 1.15, 0.90), prim, Vector3.ZERO, 6, 4)
	_st_add_sphere(st_body, Vector3(0.0, 0.018, 0.208), 0.036, Vector3(0.95, 1.05, 0.92), sec, Vector3.ZERO, 6, 4)
	var body_mesh: ArrayMesh = st_body.commit()

	# 2. Baked Gaster (4-tergite chitin plates + stinger; Nectar uses separate glowing honey core!)
	var st_gaster: SurfaceTool = SurfaceTool.new()
	st_gaster.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not gaster_glow:
		_st_add_sphere(st_gaster, Vector3(0.0, 0.012, 0.118), 0.098, Vector3(1.04, 1.0, 1.24), sec, Vector3(PI * 0.45, 0.0, 0.0), 8, 5)
	var band_specs: Array = [
		{"z": 0.048, "y": 0.014, "r": 0.090, "sx": 1.06, "sy": 0.92, "sz": 0.56, "c": band},
		{"z": 0.104, "y": 0.018, "r": 0.104, "sx": 1.10, "sy": 0.96, "sz": 0.58, "c": prim if gaster_glow else band},
		{"z": 0.162, "y": 0.012, "r": 0.092, "sx": 1.06, "sy": 0.94, "sz": 0.55, "c": band},
		{"z": 0.214, "y": 0.002, "r": 0.064, "sx": 0.98, "sy": 0.90, "sz": 0.60, "c": prim},
	]
	for bs in band_specs:
		var sy_val: float = 0.50 if gaster_glow else float(bs["sy"])
		var yy_val: float = float(bs["y"]) + (0.018 if gaster_glow else 0.0)
		_st_add_sphere(st_gaster, Vector3(0.0, yy_val, float(bs["z"])), float(bs["r"]), Vector3(float(bs["sx"]), sy_val, float(bs["sz"])), bs["c"] as Color, Vector3.ZERO, 8, 4)

	if bool(race.get("has_stinger", false)):
		_st_add_limb(st_gaster, Vector3(0.0, -0.004, 0.236), Vector3(0.0, -0.018, 0.335), 0.016, 0.002, Color(1.0, 0.48, 0.18), 5)
	if t_clamped >= 3 and caste != GameConstants.AntCaste.QUEEN:
		var g_trim: Color = gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col)
		_st_add_box(st_gaster, Vector3(0.0, 0.106, 0.112), Vector3(0.062, 0.016, 0.175), g_trim)
		if t_clamped >= 5:
			_st_add_sphere(st_gaster, Vector3(0.0, 0.016, 0.112), 0.104, Vector3(1.06, 0.96, 0.28), mythic_col, Vector3.ZERO, 8, 4)
	elif caste == GameConstants.AntCaste.QUEEN and t_clamped >= 5:
		_st_add_box(st_gaster, Vector3(0.0, 0.108, 0.112), Vector3(0.088, 0.020, 0.205), gold_col)
		_st_add_sphere(st_gaster, Vector3(0.0, 0.018, 0.112), 0.108, Vector3(1.06, 0.95, 0.30), gold_col, Vector3.ZERO, 8, 4)
	var gaster_mesh: ArrayMesh = st_gaster.commit()

	# 3. Baked Connected 2-Segment Elbowed Antennae (local to socket anchor at front of head)
	var st_ant: SurfaceTool = SurfaceTool.new()
	st_ant.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		var s0: Vector3 = Vector3(sx * 0.032, 0.0, 0.0)
		var elbow: Vector3 = s0 + Vector3(sx * 0.058, 0.040, -0.095)
		var tip: Vector3 = elbow + Vector3(sx * 0.034, -0.032, -0.092)
		_st_add_sphere(st_ant, s0, 0.012, Vector3.ONE, joint, Vector3.ZERO, 5, 3)
		_st_add_limb(st_ant, s0, elbow, 0.009, 0.007, acc, 5)
		_st_add_sphere(st_ant, elbow, 0.009, Vector3.ONE, joint, Vector3.ZERO, 5, 3)
		_st_add_limb(st_ant, elbow, tip, 0.007, 0.009, acc, 5)
		_st_add_sphere(st_ant, tip, 0.010, Vector3.ONE, acc, Vector3.ZERO, 5, 3)
	var antennae_mesh: ArrayMesh = st_ant.commit()

	# 4. Baked Alternating Tripod Leg Meshes (exact foot landing at y = 0.000 in AntVisual space!)
	var st_ta: SurfaceTool = SurfaceTool.new()
	st_ta.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_tb: SurfaceTool = SurfaceTool.new()
	st_tb.begin(Mesh.PRIMITIVE_TRIANGLES)

	var leg_z: Array[float] = [-0.085, 0.005, 0.095]
	var leg_yaw: Array[float] = [0.46, 0.0, -0.52]
	var hip_y: float = -0.025
	for i in range(3):
		for s_idx in range(2):
			var side: float = -1.0 if s_idx == 0 else 1.0
			var is_tripod_a: bool = ((i + s_idx) % 2 == 0) # FL, MR, BL vs FR, ML, BR
			var target_st: SurfaceTool = st_ta if is_tripod_a else st_tb

			var rot_y: Basis = Basis(Vector3.UP, side * leg_yaw[i])
			var hip: Vector3 = Vector3(side * 0.050, hip_y, leg_z[i])
			var knee: Vector3 = hip + rot_y * Vector3(side * 0.105, 0.055, 0.0)
			var ankle: Vector3 = knee + rot_y * Vector3(side * 0.095, -0.145, 0.0)
			var foot: Vector3 = knee + rot_y * Vector3(side * 0.135, -0.175, 0.0)

			_st_add_sphere(target_st, hip, 0.018, Vector3.ONE, dark, Vector3.ZERO, 5, 3)
			_st_add_limb(target_st, hip, knee, 0.014, 0.010, prim, 5)
			_st_add_sphere(target_st, knee, 0.012, Vector3.ONE, joint, Vector3.ZERO, 5, 3)
			_st_add_limb(target_st, knee, ankle, 0.010, 0.007, prim, 5)
			_st_add_sphere(target_st, ankle, 0.008, Vector3.ONE, joint, Vector3.ZERO, 5, 3)
			_st_add_limb(target_st, ankle, foot, 0.007, 0.004, dark, 5)

	var tripod_a_mesh: ArrayMesh = st_ta.commit()
	var tripod_b_mesh: ArrayMesh = st_tb.commit()

	var pack: Dictionary = {
		"body": body_mesh,
		"gaster": gaster_mesh,
		"tripod_a": tripod_a_mesh,
		"tripod_b": tripod_b_mesh,
		"antennae": antennae_mesh,
		"head_r": head_r,
		"gaster_glow": gaster_glow,
	}
	_baked_ant_cache[key] = pack
	return pack

static func build_ant_visual(race_id: int, caste: int, tier: int = 1) -> Dictionary:
	var max_t: int = GameConstants.MAX_QUEEN_LEVEL if caste == GameConstants.AntCaste.QUEEN else GameConstants.MAX_CASTE_TIER
	var t_clamped: int = clampi(tier, 1, max_t)
	var pack: Dictionary = _bake_ant_meshes(race_id, caste, t_clamped)
	var gaster_glow: bool = bool(pack["gaster_glow"])
	var head_r: float = float(pack["head_r"])
	var mat_chitin: StandardMaterial3D = _get_chitin_mat()

	var scale_mult: float = 1.0
	if caste == GameConstants.AntCaste.QUEEN:
		scale_mult = float(GameConstants.get_queen_level_info(t_clamped).get("scale", 1.72))
	else:
		var tier_info: Dictionary = GameConstants.get_caste_tier_info(caste, t_clamped)
		scale_mult = float(tier_info.get("scale", 1.0))

	var root: Node3D = Node3D.new()
	root.name = "AntVisual"

	var body_pivot: Node3D = Node3D.new()
	body_pivot.name = "Body"
	body_pivot.scale = Vector3(scale_mult, scale_mult, scale_mult)
	body_pivot.position = Vector3(0.0, BODY_HEIGHT * scale_mult, 0.0)
	root.add_child(body_pivot)

	# 1. Single draw call for entire connected thorax + neck + head + mandibles + waist (ONLY shadow caster!)
	var body_mi: MeshInstance3D = MeshInstance3D.new()
	body_mi.mesh = pack["body"] as ArrayMesh
	body_mi.material_override = mat_chitin
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body_pivot.add_child(body_mi)

	# 2. Gaster (1 MeshInstance3D, +1 glowing honey core ONLY for Nectar Ants)
	var gaster_pivot: Node3D = Node3D.new()
	gaster_pivot.name = "GasterPivot"
	gaster_pivot.position = Vector3(0.0, 0.016, 0.242)
	var g_scale: Vector3 = Vector3.ONE
	if caste == GameConstants.AntCaste.QUEEN:
		g_scale = Vector3(1.26, 1.18, 1.48)
	elif gaster_glow:
		g_scale = Vector3(1.14, 1.10, 1.18)
	gaster_pivot.scale = g_scale
	body_pivot.add_child(gaster_pivot)

	var gaster_mi: MeshInstance3D = MeshInstance3D.new()
	gaster_mi.mesh = pack["gaster"] as ArrayMesh
	gaster_mi.material_override = mat_chitin
	gaster_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gaster_pivot.add_child(gaster_mi)

	var mat_gaster: StandardMaterial3D = null
	if gaster_glow:
		mat_gaster = StandardMaterial3D.new()
		mat_gaster.albedo_color = Color(1.0, 0.78, 0.18)
		mat_gaster.roughness = 0.18
		mat_gaster.metallic = 0.05
		mat_gaster.emission_enabled = true
		mat_gaster.emission = Color(1.0, 0.68, 0.12)
		mat_gaster.emission_energy_multiplier = 0.50
		var core_mi: MeshInstance3D = MeshInstance3D.new()
		core_mi.mesh = _get_sphere("nectar_core", 0.098, 0.22, 8, 5)
		core_mi.rotation = Vector3(PI * 0.45, 0.0, 0.0)
		core_mi.scale = Vector3(1.04, 1.0, 1.24)
		core_mi.position = Vector3(0.0, 0.012, 0.118)
		core_mi.material_override = mat_gaster
		core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gaster_pivot.add_child(core_mi)

	# 3. Alternating Tripod A & B legs (2 draw calls total for all 6 connected 3-segment legs!)
	var tripod_a: MeshInstance3D = MeshInstance3D.new()
	tripod_a.mesh = pack["tripod_a"] as ArrayMesh
	tripod_a.material_override = mat_chitin
	tripod_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(tripod_a)

	var tripod_b: MeshInstance3D = MeshInstance3D.new()
	tripod_b.mesh = pack["tripod_b"] as ArrayMesh
	tripod_b.material_override = mat_chitin
	tripod_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(tripod_b)

	# 4. Connected elbowed antennae (1 draw call, gentle twitch animation)
	var antennae_mi: MeshInstance3D = MeshInstance3D.new()
	antennae_mi.mesh = pack["antennae"] as ArrayMesh
	antennae_mi.material_override = mat_chitin
	antennae_mi.position = Vector3(0.0, 0.036, -0.185 - head_r * 0.72)
	antennae_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(antennae_mi)

	# 5. Carry item anchor between mandibles (hidden when empty)
	var carry_anchor: Node3D = Node3D.new()
	carry_anchor.position = Vector3(0.0, -0.003, -0.185 - head_r - 0.105)
	carry_anchor.visible = false
	body_pivot.add_child(carry_anchor)

	var carry_mesh: MeshInstance3D = MeshInstance3D.new()
	carry_mesh.mesh = _get_sphere("carry_orb", 0.062, 0.11, 6, 4)
	carry_mesh.material_override = _get_mat("carry_default", Color(0.95, 0.72, 0.25), 0.45)
	carry_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	carry_anchor.add_child(carry_mesh)

	return {
		"root": root,
		"body": body_pivot,
		"gaster": gaster_pivot,
		"gaster_base_scale": g_scale,
		"gaster_mat": mat_gaster,
		"tripod_a": tripod_a,
		"tripod_b": tripod_b,
		"antennae": antennae_mi,
		"carry_anchor": carry_anchor,
		"carry_mesh": carry_mesh,
		"leg_count": 6,
		"antenna_count": 2,
	}

static func set_carry_visual(carry_anchor: Node3D, carry_mesh: MeshInstance3D, res_key: String, active: bool) -> void:
	if not is_instance_valid(carry_anchor) or not is_instance_valid(carry_mesh):
		return
	carry_anchor.visible = active
	if not active:
		return
	if res_key == "leaves":
		carry_mesh.mesh = _get_box("carry_leaf", Vector3(0.16, 0.025, 0.12))
		carry_mesh.material_override = _get_mat("carry_leaf_m", Color(0.32, 0.78, 0.28), 0.72)
	elif res_key == "soil":
		carry_mesh.mesh = _get_box("carry_soil", Vector3(0.095, 0.095, 0.095))
		carry_mesh.material_override = _get_mat("carry_soil_m", Color(0.68, 0.40, 0.22), 0.90)
	elif res_key == "stone":
		carry_mesh.mesh = _get_box("carry_stone", Vector3(0.095, 0.088, 0.095))
		carry_mesh.material_override = _get_mat("carry_stone_m", Color(0.62, 0.65, 0.70), 0.80)
	elif res_key == "resin":
		carry_mesh.mesh = _get_prism("carry_resin", Vector3(0.085, 0.135, 0.085))
		carry_mesh.material_override = _get_mat("carry_resin_m", Color(0.98, 0.60, 0.14), 0.25, 0.2, Color(0.85, 0.45, 0.06), 0.4)
	elif res_key == "prey" or res_key == "meat":
		carry_mesh.mesh = _get_sphere("carry_prey", 0.072, 0.13, 6, 4)
		carry_mesh.material_override = _get_mat("carry_prey_m", Color(0.82, 0.18, 0.24), 0.48)
	elif res_key == "fungus":
		carry_mesh.mesh = _get_cyl("carry_fungi", 0.024, 0.092, 0.078, 6)
		carry_mesh.material_override = _get_mat("carry_fungi_m", Color(0.30, 0.88, 0.56), 0.42, 0.0, Color(0.16, 0.58, 0.34), 0.45)
	else:
		carry_mesh.mesh = _get_sphere("carry_food", 0.068, 0.125, 6, 4)
		carry_mesh.material_override = _get_mat("carry_food_m", Color(0.98, 0.74, 0.20), 0.30, 0.0, Color(0.75, 0.48, 0.08), 0.35)

# Baked single-draw-call prey meshes!
static func _bake_prey_mesh(prey_type: int) -> ArrayMesh:
	if _baked_prey_cache.has(prey_type):
		return _baked_prey_cache[prey_type] as ArrayMesh

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	match prey_type:
		GameConstants.PreyType.GRUB:
			var body_c: Color = Color(0.90, 0.86, 0.68)
			var head_c: Color = Color(0.68, 0.42, 0.20)
			for i in range(4):
				var r: float = 0.125 if (i == 1 or i == 2) else 0.095
				_st_add_sphere(st, Vector3(0.0, r * 0.90, float(i - 1) * 0.14), r, Vector3.ONE, head_c if i == 0 else body_c, Vector3.ZERO, 7, 4)
			for sx in [-1.0, 1.0]:
				_st_add_limb(st, Vector3(sx * 0.08, 0.06, -0.06), Vector3(sx * 0.12, 0.0, -0.06), 0.018, 0.010, head_c, 5)

		GameConstants.PreyType.BEETLE:
			var shell_c: Color = Color(0.16, 0.42, 0.36)
			var dark_c: Color = Color(0.10, 0.14, 0.14)
			_st_add_sphere(st, Vector3(0.0, 0.17, 0.04), 0.21, Vector3(1.05, 0.72, 1.32), shell_c, Vector3.ZERO, 8, 5)
			_st_add_sphere(st, Vector3(0.0, 0.16, -0.22), 0.11, Vector3.ONE, dark_c, Vector3.ZERO, 7, 4)
			_st_add_limb(st, Vector3(0.0, 0.18, -0.27), Vector3(0.0, 0.30, -0.44), 0.028, 0.008, dark_c, 6)
			for sx in [-1.0, 1.0]:
				for sz in [-0.10, 0.04, 0.18]:
					var hip: Vector3 = Vector3(sx * 0.15, 0.12, sz)
					var knee: Vector3 = Vector3(sx * 0.26, 0.18, sz)
					var foot: Vector3 = Vector3(sx * 0.33, 0.0, sz)
					_st_add_sphere(st, hip, 0.022, Vector3.ONE, dark_c, Vector3.ZERO, 5, 3)
					_st_add_limb(st, hip, knee, 0.018, 0.014, dark_c, 5)
					_st_add_limb(st, knee, foot, 0.013, 0.007, dark_c, 5)

		GameConstants.PreyType.TERMITE:
			var tm_c: Color = Color(0.76, 0.62, 0.42)
			var th_c: Color = Color(0.54, 0.34, 0.18)
			_st_add_sphere(st, Vector3(0.0, 0.11, 0.11), 0.105, Vector3(0.95, 0.9, 1.35), tm_c, Vector3.ZERO, 7, 4)
			_st_add_limb(st, Vector3(0.0, 0.11, 0.03), Vector3(0.0, 0.12, -0.09), 0.045, 0.042, th_c, 6)
			_st_add_sphere(st, Vector3(0.0, 0.12, -0.12), 0.088, Vector3.ONE, th_c, Vector3.ZERO, 7, 4)
			for sx in [-1.0, 1.0]:
				for sz in [-0.04, 0.06, 0.15]:
					var hip: Vector3 = Vector3(sx * 0.06, 0.09, sz)
					var knee: Vector3 = Vector3(sx * 0.14, 0.13, sz)
					var foot: Vector3 = Vector3(sx * 0.18, 0.0, sz)
					_st_add_limb(st, hip, knee, 0.012, 0.009, th_c, 5)
					_st_add_limb(st, knee, foot, 0.009, 0.005, th_c, 5)

		GameConstants.PreyType.SPIDER:
			var sm_c: Color = Color(0.22, 0.14, 0.17)
			var eye_c: Color = Color(0.95, 0.22, 0.18)
			_st_add_sphere(st, Vector3(0.0, 0.22, 0.19), 0.21, Vector3.ONE, sm_c, Vector3.ZERO, 8, 5)
			_st_add_limb(st, Vector3(0.0, 0.20, 0.06), Vector3(0.0, 0.20, -0.08), 0.058, 0.058, sm_c, 6)
			_st_add_sphere(st, Vector3(0.0, 0.20, -0.12), 0.145, Vector3.ONE, sm_c, Vector3.ZERO, 7, 4)
			for sx in [-1.0, 1.0]:
				_st_add_sphere(st, Vector3(sx * 0.065, 0.23, -0.24), 0.032, Vector3.ONE, eye_c, Vector3.ZERO, 5, 3)
				var z_offs: Array[float] = [-0.18, -0.10, -0.02, 0.06]
				var splay_z: Array[float] = [-0.18, -0.06, 0.08, 0.22]
				for i in range(4):
					var hip: Vector3 = Vector3(sx * 0.11, 0.17, z_offs[i])
					var knee: Vector3 = Vector3(sx * 0.28, 0.30, z_offs[i] + splay_z[i] * 0.5)
					var foot: Vector3 = Vector3(sx * 0.42, 0.0, z_offs[i] + splay_z[i])
					_st_add_sphere(st, hip, 0.020, Vector3.ONE, sm_c, Vector3.ZERO, 5, 3)
					_st_add_limb(st, hip, knee, 0.018, 0.014, sm_c, 5)
					_st_add_sphere(st, knee, 0.015, Vector3.ONE, sm_c, Vector3.ZERO, 5, 3)
					_st_add_limb(st, knee, foot, 0.013, 0.006, sm_c, 5)

	var am: ArrayMesh = st.commit()
	_baked_prey_cache[prey_type] = am
	return am

static func build_prey_visual(prey_type: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "PreyVisual"
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _bake_prey_mesh(prey_type)
	mi.material_override = _get_chitin_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
	return root

static func get_brood_mesh(stage: int) -> ArrayMesh:
	var s: int = clampi(stage, 0, 2)
	if _baked_brood_cache.has(s):
		return _baked_brood_cache[s] as ArrayMesh

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if s == 0:
		# Egg cluster: pearlescent ovoid eggs resting on floor
		var egg_c: Color = Color(0.98, 0.94, 0.82)
		_st_add_sphere(st, Vector3(0.0, 0.052, 0.0), 0.056, Vector3(0.85, 0.82, 1.32), egg_c, Vector3.ZERO, 6, 4)
		_st_add_sphere(st, Vector3(-0.048, 0.042, 0.028), 0.045, Vector3(0.85, 0.80, 1.25), egg_c.darkened(0.04), Vector3(0.0, 0.5, 0.0), 6, 4)
		_st_add_sphere(st, Vector3(0.046, 0.040, -0.025), 0.042, Vector3(0.85, 0.78, 1.22), egg_c.lightened(0.02), Vector3(0.0, -0.4, 0.0), 6, 4)
	elif s == 1:
		# Larva: plump 4-segment curled cream grub
		var larv_c: Color = Color(0.95, 0.88, 0.72)
		var larv_shade: Color = Color(0.88, 0.79, 0.62)
		var segs: Array[Vector3] = [
			Vector3(-0.068, 0.042, -0.022),
			Vector3(-0.018, 0.056, 0.018),
			Vector3(0.042, 0.054, 0.016),
			Vector3(0.088, 0.040, -0.018),
		]
		var radii: Array[float] = [0.042, 0.056, 0.054, 0.038]
		for i in range(4):
			_st_add_sphere(st, segs[i], radii[i], Vector3(1.05, 0.90, 1.02), larv_c if i % 2 == 0 else larv_shade, Vector3.ZERO, 6, 4)
	else:
		# Pupa: warm silk-tan cocoon with subtle darkened bands
		var silk_c: Color = Color(0.86, 0.76, 0.56)
		var band_c: Color = Color(0.72, 0.60, 0.40)
		_st_add_sphere(st, Vector3(0.0, 0.072, 0.0), 0.078, Vector3(0.92, 0.88, 1.62), silk_c, Vector3.ZERO, 7, 4)
		for bz in [-0.055, 0.0, 0.055]:
			_st_add_sphere(st, Vector3(0.0, 0.074, bz), 0.074, Vector3(0.98, 0.92, 0.24), band_c, Vector3.ZERO, 7, 3)

	var am: ArrayMesh = st.commit()
	_baked_brood_cache[s] = am
	return am

static func build_brood_visual(stage: int, caste: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Brood"
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = get_brood_mesh(stage)
	mi.material_override = _get_chitin_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sc: float = 1.65
	if caste == GameConstants.AntCaste.SPECIALIST:
		sc = 1.85
	elif caste == GameConstants.AntCaste.SOLDIER:
		sc = 2.15
	mi.scale = Vector3(sc, sc, sc)
	root.add_child(mi)
	return root

static func get_mite_mesh() -> ArrayMesh:
	if _baked_mite_mesh != null:
		return _baked_mite_mesh
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body_c: Color = Color(0.95, 0.82, 0.56)
	var leg_c: Color = Color(0.72, 0.52, 0.26)
	var drop_c: Color = Color(1.0, 0.74, 0.14)
	_st_add_sphere(st, Vector3(0.0, 0.052, 0.008), 0.052, Vector3(1.05, 0.86, 1.18), body_c, Vector3.ZERO, 7, 4)
	_st_add_sphere(st, Vector3(0.0, 0.044, -0.052), 0.026, Vector3(0.95, 0.85, 1.05), leg_c, Vector3.ZERO, 5, 3)
	_st_add_sphere(st, Vector3(0.0, 0.095, 0.024), 0.024, Vector3.ONE, drop_c, Vector3.ZERO, 6, 4)
	for sx in [-1.0, 1.0]:
		for sz in [-0.022, 0.008, 0.038]:
			_st_add_limb(st, Vector3(sx * 0.036, 0.038, sz), Vector3(sx * 0.068, 0.0, sz), 0.009, 0.005, leg_c, 4)
	_baked_mite_mesh = st.commit()
	return _baked_mite_mesh

static func get_mini_beetle_mesh() -> ArrayMesh:
	if _baked_mini_beetle_mesh != null:
		return _baked_mini_beetle_mesh
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shell_c: Color = Color(0.68, 0.28, 0.12)
	var pron_c: Color = Color(0.32, 0.14, 0.08)
	var dark_c: Color = Color(0.16, 0.10, 0.08)
	_st_add_sphere(st, Vector3(0.0, 0.066, 0.020), 0.068, Vector3(1.06, 0.72, 1.28), shell_c, Vector3.ZERO, 7, 4)
	_st_add_sphere(st, Vector3(0.0, 0.058, -0.060), 0.042, Vector3(1.04, 0.78, 0.92), pron_c, Vector3.ZERO, 6, 4)
	_st_add_limb(st, Vector3(0.0, 0.066, -0.082), Vector3(0.0, 0.118, -0.140), 0.012, 0.003, dark_c, 5)
	for sx in [-1.0, 1.0]:
		for sz in [-0.036, 0.016, 0.064]:
			var hip: Vector3 = Vector3(sx * 0.048, 0.046, sz)
			var knee: Vector3 = Vector3(sx * 0.082, 0.064, sz)
			var foot: Vector3 = Vector3(sx * 0.106, 0.0, sz)
			_st_add_limb(st, hip, knee, 0.009, 0.007, dark_c, 4)
			_st_add_limb(st, knee, foot, 0.007, 0.004, dark_c, 4)
	_baked_mini_beetle_mesh = st.commit()
	return _baked_mini_beetle_mesh
