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
static var _chitin_normal_tex: ImageTexture = null

static func _get_chitin_normal_tex() -> ImageTexture:
	if _chitin_normal_tex != null:
		return _chitin_normal_tex
	var fnl: FastNoiseLite = FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = 0.11
	fnl.fractal_octaves = 3
	var img: Image = fnl.get_seamless_image(128, 128)
	img.bump_map_to_normal_map(1.35)
	img.generate_mipmaps()
	_chitin_normal_tex = ImageTexture.create_from_image(img)
	return _chitin_normal_tex

static func _get_chitin_mat() -> StandardMaterial3D:
	if _chitin_mat != null:
		return _chitin_mat
	_chitin_mat = StandardMaterial3D.new()
	_chitin_mat.vertex_color_use_as_albedo = true
	_chitin_mat.roughness = 0.24
	_chitin_mat.metallic = 0.30
	_chitin_mat.clearcoat_enabled = true
	_chitin_mat.clearcoat = 0.75
	_chitin_mat.clearcoat_roughness = 0.14
	_chitin_mat.rim_enabled = true
	_chitin_mat.rim = 0.26
	_chitin_mat.rim_tint = 0.25
	_chitin_mat.normal_enabled = true
	_chitin_mat.normal_texture = _get_chitin_normal_tex()
	_chitin_mat.normal_scale = 0.42
	_chitin_mat.uv1_triplanar = true
	_chitin_mat.uv1_scale = Vector3(6.0, 6.0, 6.0)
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

static func _get_sphere(key: String, r: float, h: float, seg: int = 5, rings: int = 2) -> SphereMesh:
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

static func _get_cyl(key: String, rt: float, rb: float, h: float, seg: int = 3, cap_ends: bool = false) -> CylinderMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as CylinderMesh
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = rt
	m.bottom_radius = rb
	m.height = h
	m.radial_segments = seg
	m.rings = 0
	m.cap_top = cap_ends
	m.cap_bottom = cap_ends
	_mesh_cache[key] = m
	return m

static func _get_prism(key: String, sz: Vector3) -> PrismMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key] as PrismMesh
	var m: PrismMesh = PrismMesh.new()
	m.size = sz
	_mesh_cache[key] = m
	return m

# --- Fast Smooth-Shaded SurfaceTool Geometry Bakers (high-poly look at <50% triangles!) ---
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

static func _st_add_octahedron(st: SurfaceTool, pos: Vector3, r: float, sc: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var xf: Transform3D = Transform3D(Basis.from_euler(rot).scaled(sc), pos)
	var nb: Basis = xf.basis.inverse().transposed()
	var raw_pts: Array[Vector3] = [
		Vector3(0.0, r, 0.0),
		Vector3(0.0, -r, 0.0),
		Vector3(r, 0.0, 0.0),
		Vector3(-r, 0.0, 0.0),
		Vector3(0.0, 0.0, r),
		Vector3(0.0, 0.0, -r),
	]
	var tris: Array[int] = [
		0, 2, 4,  0, 4, 3,  0, 3, 5,  0, 5, 2,
		1, 4, 2,  1, 3, 4,  1, 5, 3,  1, 2, 5,
	]
	for idx in tris:
		var rp: Vector3 = raw_pts[idx]
		st.set_color(col)
		st.set_normal((nb * rp.normalized()).normalized())
		st.add_vertex(xf * rp)

static func _st_add_sphere(st: SurfaceTool, pos: Vector3, r: float, sc: Vector3, col: Color, rot: Vector3 = Vector3.ZERO, seg: int = 5, rings: int = 2) -> void:
	if r <= 0.025:
		_st_add_octahedron(st, pos, r, sc, col, rot)
		return
	var c_seg: int = clampi(seg, 4, 6)
	var c_rings: int = clampi(rings, 1, 2)
	var m: SphereMesh = _get_sphere("st_sp_%.4f_%d_%d" % [r, c_seg, c_rings], r, r * 2.0, c_seg, c_rings)
	var b: Basis = Basis.from_euler(rot).scaled(sc)
	_st_append_mesh(st, m, Transform3D(b, pos), col)

static func _st_add_box(st: SurfaceTool, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var m: BoxMesh = _get_box("st_bx_%.3f_%.3f_%.3f" % [sz.x, sz.y, sz.z], sz)
	var b: Basis = Basis.from_euler(rot)
	_st_append_mesh(st, m, Transform3D(b, pos), col)

# --- High-Poly Sculpted Ant Geometry Helpers (leaves prey/brood/mites low-tri!) ---
static func _st_add_hp_sphere(st: SurfaceTool, pos: Vector3, r: float, sc: Vector3, col: Color, rot: Vector3 = Vector3.ZERO, seg: int = 12, rings: int = 6) -> void:
	var c_seg: int = clampi(seg, 6, 16)
	var c_rings: int = clampi(rings, 3, 8)
	var m: SphereMesh = _get_sphere("hp_sp_%.4f_%d_%d" % [r, c_seg, c_rings], r, r * 2.0, c_seg, c_rings)
	var b: Basis = Basis.from_euler(rot).scaled(sc)
	_st_append_mesh(st, m, Transform3D(b, pos), col)

static func _st_add_hp_plate(st: SurfaceTool, pos: Vector3, sz: Vector3, col: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var r: float = maxf(0.01, maxf(sz.x, maxf(sz.y, sz.z)) * 0.5)
	var sc: Vector3 = Vector3((sz.x * 0.5) / r, (sz.y * 0.5) / r, (sz.z * 0.5) / r)
	_st_add_hp_sphere(st, pos, r, sc, col, rot, 10, 4)

static func _st_add_hp_limb(st: SurfaceTool, p_from: Vector3, p_to: Vector3, r_start: float, r_end: float, col: Color, segs: int = 8, cap_ends: bool = false) -> void:
	var vec: Vector3 = p_to - p_from
	var length: float = vec.length()
	if length < 0.0005:
		return
	var dir: Vector3 = vec / length
	var up_ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var z_axis: Vector3 = dir.cross(x_axis).normalized()
	var c_segs: int = clampi(segs, 6, 12)

	var p0: Array[Vector3] = []
	var p1: Array[Vector3] = []
	var n_ring: Array[Vector3] = []
	var slope: float = (r_start - r_end) / maxf(0.001, length)
	for i in range(c_segs):
		var ang: float = float(i) * TAU / float(c_segs)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var radial: Vector3 = x_axis * ca + z_axis * sa
		n_ring.append((radial + dir * slope).normalized())
		p0.append(p_from + radial * r_start)
		p1.append(p_to + radial * r_end)

	for i in range(c_segs):
		var ni: int = (i + 1) % c_segs
		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p0[i])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p1[ni])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p0[ni])

		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p0[i])
		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p1[i])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p1[ni])

	if cap_ends:
		var nb: Vector3 = -dir
		for i in range(1, c_segs - 1):
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[0])
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[i])
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[i + 1])
		for i in range(1, c_segs - 1):
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[0])
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[i + 1])
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[i])

# Smooth-shaded tapered limb (default 3-sided prism = 6 tris/segment with smooth radial normals!)
static func _st_add_limb(st: SurfaceTool, p_from: Vector3, p_to: Vector3, r_start: float, r_end: float, col: Color, segs: int = 3, cap_ends: bool = false) -> void:
	var vec: Vector3 = p_to - p_from
	var length: float = vec.length()
	if length < 0.0005:
		return
	var dir: Vector3 = vec / length
	var up_ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var z_axis: Vector3 = dir.cross(x_axis).normalized()
	var c_segs: int = clampi(segs, 3, 5)

	var p0: Array[Vector3] = []
	var p1: Array[Vector3] = []
	var n_ring: Array[Vector3] = []
	var slope: float = (r_start - r_end) / maxf(0.001, length)
	for i in range(c_segs):
		var ang: float = float(i) * TAU / float(c_segs)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var radial: Vector3 = x_axis * ca + z_axis * sa
		n_ring.append((radial + dir * slope).normalized())
		p0.append(p_from + radial * r_start)
		p1.append(p_to + radial * r_end)

	for i in range(c_segs):
		var ni: int = (i + 1) % c_segs
		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p0[i])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p1[ni])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p0[ni])

		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p0[i])
		st.set_color(col); st.set_normal(n_ring[i]); st.add_vertex(p1[i])
		st.set_color(col); st.set_normal(n_ring[ni]); st.add_vertex(p1[ni])

	if cap_ends:
		var nb: Vector3 = -dir
		for i in range(1, c_segs - 1):
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[0])
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[i])
			st.set_color(col); st.set_normal(nb); st.add_vertex(p0[i + 1])
		for i in range(1, c_segs - 1):
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[0])
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[i + 1])
			st.set_color(col); st.set_normal(dir); st.add_vertex(p1[i])

# Smooth-shaded elliptical lathe along Z axis (rings_data entries: {"z", "y", "rx", "ry", "col"})
static func _st_add_lathe(st: SurfaceTool, rings_data: Array, segs: int, xform: Transform3D = Transform3D.IDENTITY, close_caps: bool = true) -> void:
	var n_rings: int = rings_data.size()
	if n_rings < 2 or segs < 3:
		return
	var nb: Basis = xform.basis.inverse().transposed()
	var pts: Array = []
	var norms: Array = []
	var cols: Array[Color] = []

	for ri in range(n_rings):
		var rd: Dictionary = rings_data[ri] as Dictionary
		var z: float = float(rd["z"])
		var y: float = float(rd["y"])
		var rx: float = float(rd["rx"])
		var ry: float = float(rd["ry"])
		cols.append(rd["col"] as Color)

		var dz: float = 0.0
		var dr: float = 0.0
		if ri == 0:
			var r_nxt: Dictionary = rings_data[1] as Dictionary
			dz = float(r_nxt["z"]) - z
			dr = ((float(r_nxt["rx"]) + float(r_nxt["ry"])) - (rx + ry)) * 0.5
		elif ri == n_rings - 1:
			var r_prv: Dictionary = rings_data[n_rings - 2] as Dictionary
			dz = z - float(r_prv["z"])
			dr = ((rx + ry) - (float(r_prv["rx"]) + float(r_prv["ry"]))) * 0.5
		else:
			var r_nxt2: Dictionary = rings_data[ri + 1] as Dictionary
			var r_prv2: Dictionary = rings_data[ri - 1] as Dictionary
			dz = float(r_nxt2["z"]) - float(r_prv2["z"])
			dr = ((float(r_nxt2["rx"]) + float(r_nxt2["ry"])) - (float(r_prv2["rx"]) + float(r_prv2["ry"]))) * 0.5

		var ring_pts: Array[Vector3] = []
		var ring_norms: Array[Vector3] = []
		for si in range(segs):
			var ang: float = float(si) * TAU / float(segs)
			var ca: float = cos(ang)
			var sa: float = sin(ang)
			var lp: Vector3 = Vector3(ca * rx, y + sa * ry, z)
			var ln: Vector3 = Vector3(ca * (dz if dz >= 0.0 else -dz), sa * (dz if dz >= 0.0 else -dz), -dr * signf(dz if dz != 0.0 else 1.0))
			if ln.length_squared() < 0.00001:
				ln = Vector3(ca, sa, 0.0)
			ring_pts.append(xform * lp)
			ring_norms.append((nb * ln.normalized()).normalized())
		pts.append(ring_pts)
		norms.append(ring_norms)

	for ri in range(n_rings - 1):
		var c0: Color = cols[ri]
		var c1: Color = cols[ri + 1]
		var p_a: Array[Vector3] = pts[ri] as Array[Vector3]
		var p_b: Array[Vector3] = pts[ri + 1] as Array[Vector3]
		var n_a: Array[Vector3] = norms[ri] as Array[Vector3]
		var n_b: Array[Vector3] = norms[ri + 1] as Array[Vector3]
		for si in range(segs):
			var sn: int = (si + 1) % segs
			st.set_color(c0); st.set_normal(n_a[si]); st.add_vertex(p_a[si])
			st.set_color(c1); st.set_normal(n_b[si]); st.add_vertex(p_b[si])
			st.set_color(c1); st.set_normal(n_b[sn]); st.add_vertex(p_b[sn])

			st.set_color(c0); st.set_normal(n_a[si]); st.add_vertex(p_a[si])
			st.set_color(c1); st.set_normal(n_b[sn]); st.add_vertex(p_b[sn])
			st.set_color(c0); st.set_normal(n_a[sn]); st.add_vertex(p_a[sn])

	if close_caps:
		var rd0: Dictionary = rings_data[0] as Dictionary
		var rdn: Dictionary = rings_data[n_rings - 1] as Dictionary
		var c_front: Vector3 = xform * Vector3(0.0, float(rd0["y"]), float(rd0["z"]) - 0.015)
		var c_back: Vector3 = xform * Vector3(0.0, float(rdn["y"]), float(rdn["z"]) + 0.015)
		var n_front: Vector3 = (nb * Vector3(0.0, 0.0, -1.0)).normalized()
		var n_back: Vector3 = (nb * Vector3(0.0, 0.0, 1.0)).normalized()
		var p_f: Array[Vector3] = pts[0] as Array[Vector3]
		var p_bk: Array[Vector3] = pts[n_rings - 1] as Array[Vector3]
		for si in range(segs):
			var sn: int = (si + 1) % segs
			st.set_color(cols[0]); st.set_normal(n_front); st.add_vertex(c_front)
			st.set_color(cols[0]); st.set_normal(n_front); st.add_vertex(p_f[si])
			st.set_color(cols[0]); st.set_normal(n_front); st.add_vertex(p_f[sn])

			st.set_color(cols[n_rings - 1]); st.set_normal(n_back); st.add_vertex(c_back)
			st.set_color(cols[n_rings - 1]); st.set_normal(n_back); st.add_vertex(p_bk[sn])
			st.set_color(cols[n_rings - 1]); st.set_normal(n_back); st.add_vertex(p_bk[si])

static func get_ant_triangle_count(race_id: int, caste: int, tier: int = 1) -> int:
	var pack: Dictionary = _bake_ant_meshes(race_id, caste, tier)
	var verts: int = 0
	for k in ["body", "gaster", "tripod_a", "tripod_b", "antennae"]:
		var m: ArrayMesh = pack.get(k) as ArrayMesh
		if m != null and m.get_surface_count() > 0:
			var arr: Array = m.surface_get_arrays(0)
			if arr.size() > Mesh.ARRAY_VERTEX:
				verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return verts / 3

static func get_prey_triangle_count(prey_type: int) -> int:
	var m: ArrayMesh = _bake_prey_mesh(prey_type)
	if m != null and m.get_surface_count() > 0:
		var arr: Array = m.surface_get_arrays(0)
		if arr.size() > Mesh.ARRAY_VERTEX:
			return (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return 0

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
	var dark: Color = prim.darkened(0.28)
	var band: Color = prim.darkened(0.16)
	var bronze_col: Color = Color(0.50, 0.36, 0.22)
	var silver_col: Color = Color(0.52, 0.54, 0.56)
	var gold_col: Color = Color(0.68, 0.54, 0.26)
	var platinum_col: Color = Color(0.62, 0.65, 0.68)
	var mythic_col: Color = Color(0.76, 0.64, 0.36)
	var eye_col: Color = Color(0.42, 0.09, 0.11) if race_id == GameConstants.AntRace.VAMPIRE else Color(0.04, 0.04, 0.05)
	var gaster_glow: bool = bool(race.get("gaster_glow", false))

	# 1. High-Poly Sculpted Alitrunk / Thorax + 2-Node Waist + Coxal Sockets + Head + Eyes + Ocelli + Mandibles
	var st_body: SurfaceTool = SurfaceTool.new()
	st_body.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Continuous 14-seg x 10-ring organic insect alitrunk (neck -> pronotum -> suture -> mesonotum -> groove -> propodeum -> waist taper)
	var thorax_rings: Array = [
		{"z": -0.152, "y": 0.012, "rx": 0.028, "ry": 0.026, "col": dark},
		{"z": -0.128, "y": 0.015, "rx": 0.056, "ry": 0.050, "col": prim},
		{"z": -0.095, "y": 0.020, "rx": 0.074, "ry": 0.068, "col": prim},
		{"z": -0.060, "y": 0.016, "rx": 0.066, "ry": 0.058, "col": dark},
		{"z": -0.028, "y": 0.024, "rx": 0.056, "ry": 0.056, "col": sec},
		{"z": 0.008, "y": 0.028, "rx": 0.062, "ry": 0.064, "col": sec},
		{"z": 0.042, "y": 0.015, "rx": 0.048, "ry": 0.046, "col": dark},
		{"z": 0.078, "y": 0.018, "rx": 0.064, "ry": 0.062, "col": prim},
		{"z": 0.110, "y": 0.014, "rx": 0.052, "ry": 0.050, "col": prim},
		{"z": 0.132, "y": 0.012, "rx": 0.028, "ry": 0.026, "col": dark},
	]
	_st_add_lathe(st_body, thorax_rings, 14, Transform3D.IDENTITY, true)

	# Continuous 12-seg x 7-ring sculpted 2-node waist (petiole + post-petiole hourglass)
	var waist_rings: Array = [
		{"z": 0.125, "y": 0.012, "rx": 0.025, "ry": 0.024, "col": dark},
		{"z": 0.146, "y": 0.022, "rx": 0.036, "ry": 0.042, "col": prim},
		{"z": 0.168, "y": 0.018, "rx": 0.030, "ry": 0.034, "col": dark},
		{"z": 0.192, "y": 0.015, "rx": 0.022, "ry": 0.022, "col": dark},
		{"z": 0.214, "y": 0.020, "rx": 0.038, "ry": 0.038, "col": sec},
		{"z": 0.236, "y": 0.017, "rx": 0.032, "ry": 0.030, "col": prim},
		{"z": 0.252, "y": 0.016, "rx": 0.024, "ry": 0.024, "col": dark},
	]
	_st_add_lathe(st_body, waist_rings, 12, Transform3D.IDENTITY, true)

	# 6 subtle coxal socket collars anchoring legs seamlessly into thorax underside
	for cz in [-0.085, 0.005, 0.095]:
		for sx in [-1.0, 1.0]:
			_st_add_hp_sphere(st_body, Vector3(sx * 0.046, -0.022, cz), 0.022, Vector3(1.0, 0.9, 1.1), dark, Vector3.ZERO, 8, 3)

	if race_id == GameConstants.AntRace.RED or race_id == GameConstants.AntRace.VAMPIRE or caste == GameConstants.AntCaste.SOLDIER:
		for sx in [-1.0, 1.0]:
			_st_add_hp_limb(st_body, Vector3(sx * 0.032, 0.052, 0.088), Vector3(sx * 0.058, 0.098, 0.132), 0.015, 0.003, acc, 6)

	if caste == GameConstants.AntCaste.QUEEN:
		for sx in [-1.0, 1.0]:
			_st_add_hp_plate(st_body, Vector3(sx * 0.052, 0.068, 0.018), Vector3(0.048, 0.020, 0.125), gold_col if t_clamped >= 3 else acc, Vector3(-0.12, -sx * 0.22, -sx * 0.35))
		if t_clamped >= 3:
			_st_add_hp_plate(st_body, Vector3(0.0, 0.082, -0.004), Vector3(0.126, 0.028, 0.165), gold_col)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_hp_limb(st_body, Vector3(sx * 0.045, 0.072, 0.080), Vector3(sx * 0.088, 0.145, 0.135), 0.019, 0.004, gold_col, 6)

	if caste == GameConstants.AntCaste.SPECIALIST:
		_st_add_hp_plate(st_body, Vector3(0.0, 0.076, 0.004), Vector3(0.098, 0.030, 0.078), acc)

	var v_style: String = ""
	if caste == GameConstants.AntCaste.UTILITY or caste == GameConstants.AntCaste.APEX:
		v_style = str(GameConstants.get_race_caste_info(race_id, caste).get("visual_style", ""))

	# Baked high-poly visual tier armor, harvest pods & war-horns (zero extra draw calls!)
	if caste == GameConstants.AntCaste.WORKER and t_clamped >= 2:
		var w_trim: Color = bronze_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		_st_add_hp_plate(st_body, Vector3(0.0, 0.070, -0.020), Vector3(0.112, 0.026, 0.168), w_trim)
		if t_clamped >= 3:
			_st_add_hp_plate(st_body, Vector3(0.0, 0.084, 0.010), Vector3(0.074, 0.022, 0.198), w_trim)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_hp_plate(st_body, Vector3(sx * 0.068, 0.052, -0.045), Vector3(0.036, 0.040, 0.094), platinum_col if t_clamped == 4 else mythic_col)
	elif caste == GameConstants.AntCaste.SPECIALIST and t_clamped >= 2:
		var f_trim: Color = acc if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		for sx in [-1.0, 1.0]:
			_st_add_hp_sphere(st_body, Vector3(sx * 0.068, 0.044, 0.056), 0.036, Vector3(0.9, 1.0, 1.25), acc, Vector3.ZERO, 10, 4)
		_st_add_hp_plate(st_body, Vector3(0.0, 0.084, 0.004), Vector3(0.118, 0.024, 0.102), f_trim)
		if t_clamped >= 3:
			_st_add_hp_limb(st_body, Vector3(0.0, 0.090, 0.004), Vector3(0.0, 0.135, -0.020), 0.036, 0.012, f_trim, 8)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_hp_plate(st_body, Vector3(sx * 0.062, 0.072, 0.025), Vector3(0.028, 0.022, 0.112), platinum_col if t_clamped == 4 else mythic_col)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_hp_limb(st_body, Vector3(sx * 0.036, 0.092, 0.015), Vector3(sx * 0.068, 0.155, -0.030), 0.018, 0.004, mythic_col, 6)
	elif caste == GameConstants.AntCaste.SOLDIER and t_clamped >= 2:
		var s_trim: Color = silver_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		for sx in [-1.0, 1.0]:
			_st_add_hp_limb(st_body, Vector3(sx * 0.042, 0.052, 0.075), Vector3(sx * 0.082, 0.125, 0.145), 0.020, 0.004, s_trim, 6)
		_st_add_hp_plate(st_body, Vector3(0.0, 0.078, -0.025), Vector3(0.124, 0.030, 0.138), s_trim)
		if t_clamped >= 3:
			for sx in [-1.0, 1.0]:
				_st_add_hp_limb(st_body, Vector3(sx * 0.045, 0.068, -0.085), Vector3(sx * 0.072, 0.140, -0.045), 0.018, 0.003, s_trim, 6)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_hp_plate(st_body, Vector3(sx * 0.074, 0.056, -0.015), Vector3(0.038, 0.042, 0.122), platinum_col if t_clamped == 4 else mythic_col)
				_st_add_hp_limb(st_body, Vector3(sx * 0.048, 0.072, -0.090), Vector3(sx * 0.095, 0.168, -0.075), 0.020, 0.004, s_trim, 6)
	elif caste == GameConstants.AntCaste.UTILITY or caste == GameConstants.AntCaste.APEX:
		match v_style:
			"spore":
				for sx in [-1.0, 1.0]:
					_st_add_hp_sphere(st_body, Vector3(sx * 0.068, 0.068, 0.025), 0.044, Vector3(0.95, 1.05, 1.15), Color(0.32, 0.44, 0.30), Vector3.ZERO, 10, 4)
			"mycel_major":
				_st_add_hp_plate(st_body, Vector3(0.0, 0.082, -0.010), Vector3(0.152, 0.040, 0.192), acc)
				for sx in [-1.0, 1.0]:
					_st_add_hp_plate(st_body, Vector3(sx * 0.078, 0.058, -0.040), Vector3(0.046, 0.046, 0.118), sec)
			"winged_scout":
				for sx in [-1.0, 1.0]:
					_st_add_hp_plate(st_body, Vector3(sx * 0.068, 0.080, 0.095), Vector3(0.074, 0.016, 0.255), Color(0.64, 0.52, 0.28), Vector3(0.16, -sx * 0.18, -sx * 0.22))
			"stalker":
				for sx in [-1.0, 1.0]:
					_st_add_hp_limb(st_body, Vector3(sx * 0.038, 0.060, 0.030), Vector3(sx * 0.096, 0.145, 0.175), 0.022, 0.004, Color(0.44, 0.12, 0.15), 7)
			"matron":
				_st_add_hp_plate(st_body, Vector3(0.0, 0.084, -0.020), Vector3(0.138, 0.034, 0.178), Color(0.44, 0.12, 0.15))
				for sx in [-1.0, 1.0]:
					_st_add_hp_limb(st_body, Vector3(sx * 0.045, 0.078, -0.080), Vector3(sx * 0.092, 0.175, -0.045), 0.020, 0.004, Color(0.44, 0.12, 0.15), 7)
			"spitter":
				_st_add_hp_limb(st_body, Vector3(0.0, 0.068, 0.020), Vector3(0.0, 0.140, -0.035), 0.034, 0.012, Color(0.56, 0.26, 0.12), 8)
			"fire_major":
				_st_add_hp_plate(st_body, Vector3(0.0, 0.084, -0.015), Vector3(0.155, 0.038, 0.198), Color(0.56, 0.26, 0.12))
				for sx in [-1.0, 1.0]:
					_st_add_hp_plate(st_body, Vector3(sx * 0.080, 0.062, -0.025), Vector3(0.044, 0.048, 0.132), Color(0.46, 0.20, 0.09))
			"architect":
				for sx in [-1.0, 1.0]:
					_st_add_hp_plate(st_body, Vector3(sx * 0.064, 0.066, 0.020), Vector3(0.048, 0.050, 0.122), Color(0.28, 0.32, 0.38))
			"titan":
				_st_add_hp_sphere(st_body, Vector3(0.0, 0.078, -0.008), 0.094, Vector3(1.25, 0.52, 1.48), Color(0.22, 0.25, 0.30), Vector3.ZERO, 12, 5)
				for sx in [-1.0, 1.0]:
					_st_add_hp_limb(st_body, Vector3(sx * 0.052, 0.078, -0.085), Vector3(sx * 0.098, 0.155, -0.095), 0.022, 0.005, Color(0.28, 0.32, 0.38), 7)
		if t_clamped >= 2:
			var u_trim: Color = silver_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
			_st_add_hp_plate(st_body, Vector3(0.0, 0.092, 0.005), Vector3(0.102, 0.022, 0.132), u_trim)
			if t_clamped >= 4:
				for sx in [-1.0, 1.0]:
					_st_add_hp_limb(st_body, Vector3(sx * 0.042, 0.084, -0.075), Vector3(sx * 0.082, 0.158, -0.065), 0.018, 0.004, u_trim, 6)

	var head_anchor: Vector3 = Vector3(0.0, 0.012, -0.185)
	var head_r: float = 0.092 if caste == GameConstants.AntCaste.SOLDIER else 0.078
	if race_id == GameConstants.AntRace.VAMPIRE and caste == GameConstants.AntCaste.SPECIALIST:
		head_r = 0.086

	# Smooth cervix neck bridge
	_st_add_hp_limb(st_body, Vector3(0.0, 0.014, -0.132), head_anchor + Vector3(0.0, 0.0, 0.042), 0.029, 0.026, dark, 10)
	# Sculpted heart-tapered head capsule + cheek/genae lobes + clypeus dome
	_st_add_hp_sphere(st_body, head_anchor, head_r, Vector3(1.12, 0.90, 1.08), prim, Vector3.ZERO, 14, 7)
	for sx in [-1.0, 1.0]:
		_st_add_hp_sphere(st_body, head_anchor + Vector3(sx * head_r * 0.56, 0.010, head_r * 0.34), head_r * 0.54, Vector3(0.95, 0.90, 1.06), prim, Vector3.ZERO, 10, 5)
		_st_add_hp_sphere(st_body, head_anchor + Vector3(sx * head_r * 0.86, 0.020, -head_r * 0.28), 0.026, Vector3(0.76, 1.02, 1.18), eye_col, Vector3.ZERO, 12, 5)
	_st_add_hp_sphere(st_body, head_anchor + Vector3(0.0, -head_r * 0.20, -head_r * 0.72), head_r * 0.52, Vector3(1.08, 0.50, 0.62), dark, Vector3.ZERO, 10, 4)

	# 3 gleaming dorsal ocelli on Queen, Specialist, Soldier & Apex
	if caste == GameConstants.AntCaste.QUEEN or caste == GameConstants.AntCaste.SPECIALIST or caste == GameConstants.AntCaste.SOLDIER or caste == GameConstants.AntCaste.APEX:
		var oc_col: Color = Color(0.48, 0.38, 0.22)
		for op in [Vector3(0.0, head_r * 0.78, -0.008), Vector3(-0.022, head_r * 0.74, 0.016), Vector3(0.022, head_r * 0.74, 0.016)]:
			_st_add_hp_sphere(st_body, head_anchor + op, 0.010, Vector3.ONE, oc_col, Vector3.ZERO, 8, 3)

	if caste == GameConstants.AntCaste.QUEEN:
		var r_base: float = 0.056 + float(t_clamped - 1) * 0.003
		var r_top: float = 0.050 + float(t_clamped - 1) * 0.003
		var crown_h: float = 1.15 + float(t_clamped - 1) * 0.09
		_st_add_hp_limb(st_body, head_anchor + Vector3(0.0, head_r * 0.68, 0.01), head_anchor + Vector3(0.0, head_r * crown_h, 0.01), r_base, r_top, gold_col, 10, true)
		# 5-prong royal diadem around top rim + front amber jewel
		var rim_r: float = r_top * 0.94
		for pi in range(5):
			var pang: float = (float(pi) - 2.0) * 0.62
			var pbase: Vector3 = head_anchor + Vector3(sin(pang) * rim_r, head_r * crown_h * 0.97, 0.01 - cos(pang) * rim_r)
			var ptip: Vector3 = pbase + Vector3(sin(pang) * 0.018, 0.042 + (0.016 if pi == 2 else 0.0), -cos(pang) * 0.010)
			_st_add_hp_limb(st_body, pbase, ptip, 0.012, 0.003, gold_col, 6)
		_st_add_hp_sphere(st_body, head_anchor + Vector3(0.0, head_r * (0.68 + crown_h) * 0.52, 0.01 - r_base * 0.98), 0.016, Vector3.ONE, Color(0.66, 0.30, 0.12), Vector3.ZERO, 8, 4)
		if t_clamped >= 4:
			for sx in [-1.0, 1.0]:
				_st_add_hp_limb(st_body, head_anchor + Vector3(sx * 0.038, head_r * 0.90, 0.01), head_anchor + Vector3(sx * 0.072, head_r * (crown_h + 0.32), -0.02), 0.016, 0.003, gold_col, 6)
	elif caste == GameConstants.AntCaste.SOLDIER and t_clamped >= 3:
		var sh_col: Color = gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col)
		for sx in [-1.0, 1.0]:
			_st_add_hp_limb(st_body, head_anchor + Vector3(sx * head_r * 0.56, head_r * 0.58, -0.01), head_anchor + Vector3(sx * head_r * 0.92, head_r * 1.32, -0.09), 0.018, 0.003, sh_col, 6)
		if t_clamped >= 5:
			_st_add_hp_limb(st_body, head_anchor + Vector3(0.0, head_r * 0.72, 0.01), head_anchor + Vector3(0.0, head_r * 1.52, -0.05), 0.022, 0.005, mythic_col, 7)
	elif caste == GameConstants.AntCaste.WORKER and t_clamped >= 2:
		var h_trim: Color = bronze_col if t_clamped == 2 else (gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col))
		_st_add_hp_plate(st_body, head_anchor + Vector3(0.0, head_r * 0.72, 0.0), Vector3(head_r * 1.25, 0.024, 0.048), h_trim)
		if t_clamped >= 5:
			for sx in [-1.0, 1.0]:
				_st_add_hp_limb(st_body, head_anchor + Vector3(sx * head_r * 0.42, head_r * 0.68, 0.0), head_anchor + Vector3(sx * head_r * 0.68, head_r * 1.28, -0.04), 0.016, 0.004, mythic_col, 6)

	# Articulated 3-segment curved mandibles with basal condyle joints & 2 sculpted inner teeth per jaw
	var has_fangs: bool = bool(race.get("has_fangs", false))
	var has_shears: bool = bool(race.get("has_shears", false))
	for sx in [-1.0, 1.0]:
		var j_base: Vector3 = head_anchor + Vector3(sx * 0.036, -0.026, -head_r * 0.72)
		_st_add_hp_sphere(st_body, j_base, 0.015, Vector3.ONE, dark, Vector3.ZERO, 6, 3)
		if has_fangs:
			var f1: Vector3 = j_base + Vector3(sx * 0.024, -0.008, -0.046)
			var f2: Vector3 = f1 + Vector3(-sx * 0.006, -0.005, -0.048)
			var f_tip: Vector3 = f2 + Vector3(-sx * 0.038, -0.008, -0.056)
			_st_add_hp_limb(st_body, j_base, f1, 0.016, 0.013, dark, 8)
			_st_add_hp_limb(st_body, f1, f2, 0.013, 0.009, dark.lerp(Color(0.55, 0.14, 0.16), 0.45), 8)
			_st_add_hp_limb(st_body, f2, f_tip, 0.009, 0.002, Color(0.55, 0.14, 0.16), 8)
			_st_add_hp_limb(st_body, f1, f1 + Vector3(-sx * 0.020, 0.0, -0.012), 0.006, 0.001, prim.lerp(acc, 0.35), 6)
			_st_add_hp_limb(st_body, f2, f2 + Vector3(-sx * 0.018, 0.0, -0.010), 0.005, 0.001, prim.lerp(acc, 0.35), 6)
		elif has_shears:
			var s1: Vector3 = j_base + Vector3(sx * 0.026, -0.002, -0.030)
			var s2: Vector3 = s1 + Vector3(-sx * 0.008, 0.0, -0.032)
			var s_tip: Vector3 = s2 + Vector3(-sx * 0.032, 0.0, -0.032)
			_st_add_hp_limb(st_body, j_base, s1, 0.018, 0.017, dark, 8)
			_st_add_hp_limb(st_body, s1, s2, 0.017, 0.014, prim.lerp(acc, 0.35), 8)
			_st_add_hp_limb(st_body, s2, s_tip, 0.014, 0.004, prim.lerp(acc, 0.35), 8)
			_st_add_hp_limb(st_body, s1, s1 + Vector3(-sx * 0.018, 0.0, -0.006), 0.007, 0.002, dark, 6)
			_st_add_hp_limb(st_body, s2, s2 + Vector3(-sx * 0.016, 0.0, -0.006), 0.006, 0.002, dark, 6)
		else:
			var m1: Vector3 = j_base + Vector3(sx * 0.020, -0.003, -0.026)
			var m2: Vector3 = m1 + Vector3(-sx * 0.004, -0.001, -0.026)
			var m_tip: Vector3 = m2 + Vector3(-sx * 0.028, 0.0, -0.026)
			_st_add_hp_limb(st_body, j_base, m1, 0.014, 0.012, dark, 8)
			_st_add_hp_limb(st_body, m1, m2, 0.012, 0.009, prim.lerp(acc, 0.35), 8)
			_st_add_hp_limb(st_body, m2, m_tip, 0.009, 0.003, prim.lerp(acc, 0.35), 8)
			_st_add_hp_limb(st_body, m1, m1 + Vector3(-sx * 0.014, 0.0, -0.006), 0.005, 0.001, dark, 6)
			_st_add_hp_limb(st_body, m2, m2 + Vector3(-sx * 0.013, 0.0, -0.006), 0.004, 0.001, dark, 6)

	var body_mesh: ArrayMesh = st_body.commit()

	# 2. High-Poly 4-Tergite Segmented Lathe Gaster (16-seg x 13-ring with overlapping seam grooves!)
	var st_gaster: SurfaceTool = SurfaceTool.new()
	st_gaster.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not gaster_glow:
		var seam: Color = dark.darkened(0.18)
		var gaster_rings: Array = [
			{"z": 0.002, "y": 0.014, "rx": 0.032, "ry": 0.030, "col": dark},
			{"z": 0.032, "y": 0.015, "rx": 0.082, "ry": 0.074, "col": prim},
			{"z": 0.056, "y": 0.016, "rx": 0.100, "ry": 0.090, "col": band},
			{"z": 0.076, "y": 0.016, "rx": 0.092, "ry": 0.082, "col": seam},
			{"z": 0.098, "y": 0.018, "rx": 0.114, "ry": 0.102, "col": sec},
			{"z": 0.122, "y": 0.018, "rx": 0.116, "ry": 0.104, "col": sec},
			{"z": 0.140, "y": 0.016, "rx": 0.098, "ry": 0.086, "col": seam},
			{"z": 0.162, "y": 0.014, "rx": 0.102, "ry": 0.090, "col": band},
			{"z": 0.182, "y": 0.012, "rx": 0.086, "ry": 0.076, "col": seam},
			{"z": 0.200, "y": 0.009, "rx": 0.078, "ry": 0.070, "col": prim},
			{"z": 0.218, "y": 0.006, "rx": 0.056, "ry": 0.050, "col": band},
			{"z": 0.232, "y": 0.004, "rx": 0.034, "ry": 0.030, "col": prim},
			{"z": 0.242, "y": 0.002, "rx": 0.014, "ry": 0.014, "col": dark},
		]
		_st_add_lathe(st_gaster, gaster_rings, 16, Transform3D.IDENTITY, true)
	else:
		# 4 sculpted smooth curved dorsal tergite plates exposing the glowing translucent honey core
		for bs in [
			{"z": 0.044, "y": 0.034, "r": 0.086, "c": band},
			{"z": 0.096, "y": 0.038, "r": 0.102, "c": prim},
			{"z": 0.150, "y": 0.035, "r": 0.098, "c": band},
			{"z": 0.198, "y": 0.026, "r": 0.074, "c": prim},
		]:
			_st_add_hp_sphere(st_gaster, Vector3(0.0, float(bs["y"]), float(bs["z"])), float(bs["r"]), Vector3(1.08, 0.46, 0.40), bs["c"] as Color, Vector3.ZERO, 12, 4)

	if bool(race.get("has_stinger", false)) or v_style == "fire_major":
		var st_mid: Vector3 = Vector3(0.0, -0.008, 0.292)
		var st_len: float = 0.382 if v_style == "fire_major" else 0.342
		var st_r: float = 0.019 if v_style == "fire_major" else 0.016
		_st_add_hp_limb(st_gaster, Vector3(0.0, -0.004, 0.232), st_mid, st_r, st_r * 0.55, prim.lerp(Color(0.58, 0.24, 0.12), 0.5), 8)
		_st_add_hp_limb(st_gaster, st_mid, Vector3(0.0, -0.024, st_len), st_r * 0.55, 0.002, Color(0.58, 0.24, 0.12), 8)
	if v_style == "spitter":
		_st_add_hp_sphere(st_gaster, Vector3(0.0, 0.098, 0.105), 0.048, Vector3(1.1, 0.9, 1.25), Color(0.56, 0.26, 0.12), Vector3.ZERO, 10, 4)
	elif v_style == "matron":
		for bz in [0.055, 0.125, 0.185]:
			_st_add_hp_plate(st_gaster, Vector3(0.0, 0.104, bz), Vector3(0.124, 0.024, 0.036), Color(0.44, 0.12, 0.15))
	elif v_style == "titan":
		_st_add_hp_plate(st_gaster, Vector3(0.0, 0.108, 0.115), Vector3(0.136, 0.028, 0.204), Color(0.28, 0.32, 0.38))
	if t_clamped >= 3 and caste != GameConstants.AntCaste.QUEEN:
		var g_trim: Color = gold_col if t_clamped == 3 else (platinum_col if t_clamped == 4 else mythic_col)
		_st_add_hp_plate(st_gaster, Vector3(0.0, 0.108, 0.112), Vector3(0.068, 0.020, 0.184), g_trim)
		if t_clamped >= 5:
			_st_add_hp_sphere(st_gaster, Vector3(0.0, 0.016, 0.112), 0.106, Vector3(1.08, 0.96, 0.28), mythic_col, Vector3.ZERO, 12, 4)
	elif caste == GameConstants.AntCaste.QUEEN and t_clamped >= 5:
		_st_add_hp_plate(st_gaster, Vector3(0.0, 0.110, 0.112), Vector3(0.094, 0.024, 0.214), gold_col)
		_st_add_hp_sphere(st_gaster, Vector3(0.0, 0.018, 0.112), 0.110, Vector3(1.08, 0.95, 0.30), gold_col, Vector3.ZERO, 12, 4)
	var gaster_mesh: ArrayMesh = st_gaster.commit()

	# 3. High-Poly Elbowed Club-Antennae (socket bulb + scape + elbow + funiculus + sensory club + rounded tip)
	var st_ant: SurfaceTool = SurfaceTool.new()
	st_ant.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sx in [-1.0, 1.0]:
		var s0: Vector3 = Vector3(sx * 0.032, 0.0, 0.0)
		var elbow: Vector3 = s0 + Vector3(sx * 0.058, 0.040, -0.095)
		var fun_mid: Vector3 = elbow + Vector3(sx * 0.022, -0.018, -0.058)
		var tip: Vector3 = elbow + Vector3(sx * 0.034, -0.032, -0.092)
		_st_add_hp_sphere(st_ant, s0, 0.012, Vector3.ONE, dark, Vector3.ZERO, 8, 4)
		_st_add_hp_limb(st_ant, s0, elbow, 0.010, 0.007, prim, 8)
		_st_add_hp_sphere(st_ant, elbow, 0.009, Vector3.ONE, dark, Vector3.ZERO, 8, 4)
		_st_add_hp_limb(st_ant, elbow, fun_mid, 0.007, 0.008, prim, 8)
		_st_add_hp_limb(st_ant, fun_mid, tip, 0.008, 0.012, prim.lightened(0.10), 8)
		_st_add_hp_sphere(st_ant, tip, 0.012, Vector3(0.95, 0.95, 1.15), prim.lightened(0.10), Vector3.ZERO, 8, 4)
	var antennae_mesh: ArrayMesh = st_ant.commit()

	# 4. High-Poly Connected 3-Segment Smooth Alternating Tripod Legs (exact foot.y = -0.145!)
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
			var is_tripod_a: bool = ((i + s_idx) % 2 == 0)
			var target_st: SurfaceTool = st_ta if is_tripod_a else st_tb

			var rot_y: Basis = Basis(Vector3.UP, side * leg_yaw[i])
			var hip: Vector3 = Vector3(side * 0.050, hip_y, leg_z[i])
			var knee: Vector3 = hip + rot_y * Vector3(side * 0.105, 0.055, 0.0)
			var ankle: Vector3 = knee + rot_y * Vector3(side * 0.095, -0.145, 0.0)
			var foot: Vector3 = knee + rot_y * Vector3(side * 0.135, -0.175, 0.0)

			_st_add_hp_sphere(target_st, hip, 0.018, Vector3.ONE, dark, Vector3.ZERO, 8, 4)
			_st_add_hp_limb(target_st, hip, knee, 0.016, 0.011, prim, 8)
			_st_add_hp_sphere(target_st, knee, 0.013, Vector3.ONE, sec, Vector3.ZERO, 8, 4)
			_st_add_hp_limb(target_st, knee, ankle, 0.011, 0.007, prim, 8)
			_st_add_hp_sphere(target_st, ankle, 0.008, Vector3.ONE, dark, Vector3.ZERO, 6, 3)
			_st_add_hp_limb(target_st, ankle, foot, 0.007, 0.004, dark, 6)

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

	var body_mi: MeshInstance3D = MeshInstance3D.new()
	body_mi.mesh = pack["body"] as ArrayMesh
	body_mi.material_override = mat_chitin
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body_pivot.add_child(body_mi)

	var gaster_pivot: Node3D = Node3D.new()
	gaster_pivot.name = "GasterPivot"
	gaster_pivot.position = Vector3(0.0, 0.016, 0.242)
	var g_scale: Vector3 = Vector3.ONE
	if caste == GameConstants.AntCaste.QUEEN:
		g_scale = Vector3(1.26, 1.18, 1.48)
	elif race_id == GameConstants.AntRace.NECTAR and caste == GameConstants.AntCaste.UTILITY:
		g_scale = Vector3(1.52, 1.48, 1.56)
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
		mat_gaster.albedo_color = Color(0.76, 0.50, 0.14)
		mat_gaster.roughness = 0.14
		mat_gaster.metallic = 0.08
		mat_gaster.clearcoat_enabled = true
		mat_gaster.clearcoat = 0.85
		mat_gaster.emission_enabled = true
		mat_gaster.emission = Color(0.64, 0.38, 0.08)
		mat_gaster.emission_energy_multiplier = 0.22
		var core_mi: MeshInstance3D = MeshInstance3D.new()
		core_mi.mesh = _get_sphere("nectar_core_hp", 0.098, 0.22, 14, 8)
		core_mi.rotation = Vector3(PI * 0.45, 0.0, 0.0)
		core_mi.scale = Vector3(1.04, 1.0, 1.24)
		core_mi.position = Vector3(0.0, 0.012, 0.118)
		core_mi.material_override = mat_gaster
		core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gaster_pivot.add_child(core_mi)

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

	var antennae_mi: MeshInstance3D = MeshInstance3D.new()
	antennae_mi.mesh = pack["antennae"] as ArrayMesh
	antennae_mi.material_override = mat_chitin
	antennae_mi.position = Vector3(0.0, 0.036, -0.185 - head_r * 0.72)
	antennae_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body_pivot.add_child(antennae_mi)

	var carry_anchor: Node3D = Node3D.new()
	carry_anchor.position = Vector3(0.0, -0.003, -0.185 - head_r - 0.105)
	carry_anchor.visible = false
	body_pivot.add_child(carry_anchor)

	var carry_mesh: MeshInstance3D = MeshInstance3D.new()
	carry_mesh.mesh = _get_sphere("carry_orb_hp", 0.062, 0.11, 10, 5)
	carry_mesh.material_override = _get_mat("carry_default", Color(0.95, 0.72, 0.25), 0.45)
	carry_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	carry_anchor.add_child(carry_mesh)

	return {
		"root": root,
		"body": body_pivot,
		"body_mi": body_mi,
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
		carry_mesh.mesh = _get_sphere("carry_prey_hp", 0.072, 0.13, 10, 5)
		carry_mesh.material_override = _get_mat("carry_prey_m", Color(0.82, 0.18, 0.24), 0.48)
	elif res_key == "fungus":
		carry_mesh.mesh = _get_cyl("carry_fungi_hp", 0.024, 0.092, 0.078, 8)
		carry_mesh.material_override = _get_mat("carry_fungi_m", Color(0.30, 0.88, 0.56), 0.42, 0.0, Color(0.16, 0.58, 0.34), 0.45)
	else:
		carry_mesh.mesh = _get_sphere("carry_food_hp", 0.068, 0.125, 10, 5)
		carry_mesh.material_override = _get_mat("carry_food_m", Color(0.98, 0.74, 0.20), 0.30, 0.0, Color(0.75, 0.48, 0.08), 0.35)

# Baked single-draw-call smooth-shaded prey & Titan meshes (all <= 230 tris!)
static func _bake_prey_mesh(prey_type: int) -> ArrayMesh:
	if _baked_prey_cache.has(prey_type):
		return _baked_prey_cache[prey_type] as ArrayMesh

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	match prey_type:
		GameConstants.PreyType.GRUB:
			var body_c: Color = Color(0.90, 0.86, 0.68)
			var head_c: Color = Color(0.68, 0.42, 0.20)
			_st_add_lathe(st, [
				{"z": -0.22, "y": 0.09, "rx": 0.07, "ry": 0.068, "col": head_c},
				{"z": -0.10, "y": 0.11, "rx": 0.11, "ry": 0.105, "col": body_c},
				{"z": 0.04, "y": 0.12, "rx": 0.125, "ry": 0.118, "col": body_c.darkened(0.06)},
				{"z": 0.18, "y": 0.11, "rx": 0.105, "ry": 0.098, "col": body_c},
				{"z": 0.28, "y": 0.08, "rx": 0.055, "ry": 0.050, "col": body_c.darkened(0.08)},
			], 5, Transform3D.IDENTITY, true)
			for sx in [-1.0, 1.0]:
				_st_add_limb(st, Vector3(sx * 0.08, 0.06, -0.06), Vector3(sx * 0.12, 0.0, -0.06), 0.018, 0.010, head_c, 3)

		GameConstants.PreyType.BEETLE:
			var shell_c: Color = Color(0.16, 0.42, 0.36)
			var dark_c: Color = Color(0.10, 0.14, 0.14)
			_st_add_lathe(st, [
				{"z": -0.28, "y": 0.15, "rx": 0.09, "ry": 0.08, "col": dark_c},
				{"z": -0.12, "y": 0.17, "rx": 0.18, "ry": 0.12, "col": shell_c.darkened(0.08)},
				{"z": 0.06, "y": 0.18, "rx": 0.22, "ry": 0.15, "col": shell_c},
				{"z": 0.24, "y": 0.15, "rx": 0.14, "ry": 0.10, "col": shell_c.darkened(0.10)},
			], 6, Transform3D.IDENTITY, true)
			_st_add_limb(st, Vector3(0.0, 0.18, -0.26), Vector3(0.0, 0.30, -0.44), 0.028, 0.008, dark_c, 3)
			for sx in [-1.0, 1.0]:
				for sz in [-0.10, 0.04, 0.18]:
					var hip: Vector3 = Vector3(sx * 0.15, 0.12, sz)
					var knee: Vector3 = Vector3(sx * 0.26, 0.18, sz)
					var foot: Vector3 = Vector3(sx * 0.33, 0.0, sz)
					_st_add_limb(st, hip, knee, 0.018, 0.013, dark_c, 3)
					_st_add_limb(st, knee, foot, 0.012, 0.006, dark_c, 3)

		GameConstants.PreyType.TERMITE:
			var tm_c: Color = Color(0.76, 0.62, 0.42)
			var th_c: Color = Color(0.54, 0.34, 0.18)
			_st_add_lathe(st, [
				{"z": -0.18, "y": 0.12, "rx": 0.075, "ry": 0.072, "col": th_c},
				{"z": -0.05, "y": 0.11, "rx": 0.044, "ry": 0.044, "col": th_c},
				{"z": 0.10, "y": 0.11, "rx": 0.105, "ry": 0.095, "col": tm_c},
				{"z": 0.22, "y": 0.10, "rx": 0.055, "ry": 0.052, "col": tm_c.darkened(0.10)},
			], 5, Transform3D.IDENTITY, true)
			for sx in [-1.0, 1.0]:
				for sz in [-0.04, 0.06, 0.15]:
					var hip: Vector3 = Vector3(sx * 0.06, 0.09, sz)
					var knee: Vector3 = Vector3(sx * 0.14, 0.13, sz)
					var foot: Vector3 = Vector3(sx * 0.18, 0.0, sz)
					_st_add_limb(st, hip, knee, 0.012, 0.009, th_c, 3)
					_st_add_limb(st, knee, foot, 0.009, 0.005, th_c, 3)

		GameConstants.PreyType.SPIDER:
			var sm_c: Color = Color(0.22, 0.14, 0.17)
			var eye_c: Color = Color(0.95, 0.22, 0.18)
			_st_add_sphere(st, Vector3(0.0, 0.22, 0.19), 0.21, Vector3.ONE, sm_c, Vector3.ZERO, 5, 2)
			_st_add_sphere(st, Vector3(0.0, 0.20, -0.12), 0.145, Vector3.ONE, sm_c.lightened(0.08), Vector3.ZERO, 5, 1)
			for sx in [-1.0, 1.0]:
				_st_add_octahedron(st, Vector3(sx * 0.065, 0.23, -0.24), 0.032, Vector3.ONE, eye_c)
				var z_offs: Array[float] = [-0.18, -0.10, -0.02, 0.06]
				var splay_z: Array[float] = [-0.18, -0.06, 0.08, 0.22]
				for i in range(4):
					var hip: Vector3 = Vector3(sx * 0.11, 0.17, z_offs[i])
					var knee: Vector3 = Vector3(sx * 0.28, 0.30, z_offs[i] + splay_z[i] * 0.5)
					var foot: Vector3 = Vector3(sx * 0.42, 0.0, z_offs[i] + splay_z[i])
					_st_add_limb(st, hip, knee, 0.019, 0.014, sm_c, 3)
					_st_add_limb(st, knee, foot, 0.013, 0.006, sm_c, 3)

		GameConstants.PreyType.CRICKET:
			var cr_c: Color = Color(0.38, 0.56, 0.24)
			var cr_w: Color = Color(0.56, 0.52, 0.30)
			var cr_d: Color = Color(0.24, 0.34, 0.14)
			_st_add_lathe(st, [
				{"z": -0.19, "y": 0.15, "rx": 0.068, "ry": 0.065, "col": cr_d},
				{"z": -0.05, "y": 0.14, "rx": 0.088, "ry": 0.082, "col": cr_c},
				{"z": 0.12, "y": 0.14, "rx": 0.095, "ry": 0.085, "col": cr_c},
				{"z": 0.24, "y": 0.12, "rx": 0.042, "ry": 0.038, "col": cr_d},
			], 5, Transform3D.IDENTITY, true)
			_st_add_box(st, Vector3(0.0, 0.19, 0.09), Vector3(0.16, 0.028, 0.28), cr_w, Vector3(-0.08, 0.0, 0.0))
			for sx in [-1.0, 1.0]:
				_st_add_limb(st, Vector3(sx * 0.04, 0.18, -0.19), Vector3(sx * 0.12, 0.26, -0.38), 0.008, 0.003, cr_d, 3)
				for sz in [-0.07, 0.02]:
					_st_add_limb(st, Vector3(sx * 0.08, 0.11, sz), Vector3(sx * 0.18, 0.0, sz - 0.04), 0.012, 0.006, cr_d, 3)
				var hk: Vector3 = Vector3(sx * 0.19, 0.28, 0.12)
				_st_add_limb(st, Vector3(sx * 0.09, 0.13, 0.12), hk, 0.024, 0.016, cr_c, 3)
				_st_add_limb(st, hk, Vector3(sx * 0.22, 0.0, 0.26), 0.014, 0.006, cr_d, 3)

		GameConstants.PreyType.LADYBUG:
			var lb_r: Color = Color(0.90, 0.16, 0.14)
			var lb_k: Color = Color(0.09, 0.09, 0.11)
			_st_add_sphere(st, Vector3(0.0, 0.14, 0.03), 0.19, Vector3(1.06, 0.78, 1.18), lb_r, Vector3.ZERO, 6, 2)
			_st_add_sphere(st, Vector3(0.0, 0.12, -0.17), 0.085, Vector3(1.08, 0.80, 0.88), lb_k, Vector3.ZERO, 4, 1)
			for sp in [Vector3(0.0, 0.27, 0.04), Vector3(-0.09, 0.24, -0.02), Vector3(0.09, 0.24, -0.02), Vector3(-0.10, 0.22, 0.11), Vector3(0.10, 0.22, 0.11)]:
				_st_add_box(st, sp, Vector3(0.048, 0.024, 0.048), lb_k)
			for sx in [-1.0, 1.0]:
				for sz in [-0.08, 0.03, 0.13]:
					_st_add_limb(st, Vector3(sx * 0.14, 0.09, sz), Vector3(sx * 0.24, 0.0, sz), 0.012, 0.006, lb_k, 3)

		GameConstants.PreyType.MANTIS:
			var mn_g: Color = Color(0.32, 0.72, 0.22)
			var mn_d: Color = Color(0.18, 0.44, 0.14)
			var mn_e: Color = Color(0.94, 0.80, 0.20)
			_st_add_lathe(st, [
				{"z": 0.02, "y": 0.19, "rx": 0.06, "ry": 0.055, "col": mn_g},
				{"z": 0.20, "y": 0.21, "rx": 0.14, "ry": 0.11, "col": mn_g},
				{"z": 0.42, "y": 0.17, "rx": 0.06, "ry": 0.05, "col": mn_d},
			], 5, Transform3D.IDENTITY, true)
			_st_add_limb(st, Vector3(0.0, 0.22, 0.04), Vector3(0.0, 0.42, -0.22), 0.046, 0.036, mn_g, 3)
			_st_add_sphere(st, Vector3(0.0, 0.44, -0.28), 0.082, Vector3(1.25, 0.85, 0.88), mn_d, Vector3.ZERO, 4, 1)
			for sx in [-1.0, 1.0]:
				_st_add_octahedron(st, Vector3(sx * 0.082, 0.46, -0.32), 0.024, Vector3.ONE, mn_e)
				var elbow: Vector3 = Vector3(sx * 0.12, 0.28, -0.32)
				_st_add_limb(st, Vector3(sx * 0.04, 0.38, -0.20), elbow, 0.022, 0.018, mn_g, 3)
				_st_add_limb(st, elbow, Vector3(sx * 0.10, 0.18, -0.44), 0.018, 0.005, mn_e, 3)
				for sz in [0.06, 0.20]:
					var mk: Vector3 = Vector3(sx * 0.22, 0.22, sz)
					_st_add_limb(st, Vector3(sx * 0.06, 0.19, sz), mk, 0.014, 0.010, mn_g, 3)
					_st_add_limb(st, mk, Vector3(sx * 0.34, 0.0, sz + 0.04), 0.010, 0.005, mn_d, 3)

		GameConstants.PreyType.SCORPION:
			var sc_b: Color = Color(0.56, 0.32, 0.14)
			var sc_d: Color = Color(0.32, 0.18, 0.08)
			var sc_v: Color = Color(0.96, 0.62, 0.14)
			_st_add_lathe(st, [
				{"z": -0.25, "y": 0.14, "rx": 0.09, "ry": 0.055, "col": sc_d},
				{"z": -0.05, "y": 0.14, "rx": 0.18, "ry": 0.090, "col": sc_b},
				{"z": 0.20, "y": 0.15, "rx": 0.10, "ry": 0.065, "col": sc_b.darkened(0.08)},
			], 5, Transform3D.IDENTITY, true)
			for sx in [-1.0, 1.0]:
				var cl_mid: Vector3 = Vector3(sx * 0.24, 0.15, -0.26)
				_st_add_limb(st, Vector3(sx * 0.10, 0.14, -0.18), cl_mid, 0.026, 0.022, sc_b, 3)
				_st_add_octahedron(st, cl_mid + Vector3(-sx * 0.02, 0.0, -0.12), 0.068, Vector3(0.85, 0.70, 1.45), sc_d)
				for sz in [-0.10, -0.02, 0.06, 0.14]:
					_st_add_limb(st, Vector3(sx * 0.14, 0.12, sz), Vector3(sx * 0.30, 0.0, sz), 0.014, 0.006, sc_d, 3)
			var t_pts: Array[Vector3] = [Vector3(0.0, 0.16, 0.22), Vector3(0.0, 0.30, 0.34), Vector3(0.0, 0.44, 0.26), Vector3(0.0, 0.48, 0.10), Vector3(0.0, 0.42, -0.02)]
			for ti in range(t_pts.size() - 1):
				_st_add_limb(st, t_pts[ti], t_pts[ti + 1], 0.042 - float(ti) * 0.007, 0.036 - float(ti) * 0.007, sc_v if ti == 3 else sc_b, 3)

		GameConstants.PreyType.LIZARD:
			var lz_g: Color = Color(0.24, 0.48, 0.26)
			var lz_b: Color = Color(0.56, 0.50, 0.30)
			var lz_c: Color = Color(0.76, 0.48, 0.18)
			var lz_e: Color = Color(0.98, 0.82, 0.16)
			# Single smooth sculpted torso+neck+head+snout lathe!
			_st_add_lathe(st, [
				{"z": -1.04, "y": 0.30, "rx": 0.055, "ry": 0.050, "col": lz_g},
				{"z": -0.66, "y": 0.34, "rx": 0.20, "ry": 0.14, "col": lz_g},
				{"z": -0.34, "y": 0.27, "rx": 0.16, "ry": 0.13, "col": lz_b},
				{"z": 0.04, "y": 0.26, "rx": 0.28, "ry": 0.19, "col": lz_g},
				{"z": 0.44, "y": 0.24, "rx": 0.15, "ry": 0.13, "col": lz_g},
			], 6, Transform3D.IDENTITY, true)
			# Dorsal crest ridge
			for cz in [-0.20, 0.02, 0.24]:
				_st_add_box(st, Vector3(0.0, 0.43, cz), Vector3(0.06, 0.12, 0.11), lz_c, Vector3(-0.22, 0.0, 0.0))
			for sx in [-1.0, 1.0]:
				_st_add_octahedron(st, Vector3(sx * 0.16, 0.41, -0.70), 0.036, Vector3.ONE, lz_e)
				for sz in [-0.24, 0.30]:
					var elbow_l: Vector3 = Vector3(sx * 0.42, 0.20, sz)
					_st_add_limb(st, Vector3(sx * 0.22, 0.22, sz), elbow_l, 0.085, 0.068, lz_g, 3)
					_st_add_limb(st, elbow_l, Vector3(sx * 0.48, 0.0, sz - 0.08), 0.066, 0.042, lz_b, 3)
			var lt: Array[Vector3] = [Vector3(0.0, 0.24, 0.44), Vector3(0.08, 0.20, 0.76), Vector3(0.22, 0.15, 1.08), Vector3(0.44, 0.09, 1.48)]
			for ti in range(lt.size() - 1):
				_st_add_limb(st, lt[ti], lt[ti + 1], 0.15 - float(ti) * 0.038, 0.11 - float(ti) * 0.032, lz_g if ti % 2 == 0 else lz_c, 3)

		GameConstants.PreyType.TOAD:
			var td_m: Color = Color(0.30, 0.36, 0.20)
			var td_t: Color = Color(0.68, 0.62, 0.42)
			var td_w: Color = Color(0.20, 0.22, 0.14)
			var td_e: Color = Color(0.98, 0.72, 0.14)
			_st_add_lathe(st, [
				{"z": -0.58, "y": 0.28, "rx": 0.26, "ry": 0.15, "col": td_t},
				{"z": -0.24, "y": 0.32, "rx": 0.42, "ry": 0.28, "col": td_m},
				{"z": 0.16, "y": 0.35, "rx": 0.50, "ry": 0.34, "col": td_m},
				{"z": 0.54, "y": 0.28, "rx": 0.26, "ry": 0.20, "col": td_t},
			], 6, Transform3D.IDENTITY, true)
			for wp in [Vector3(-0.20, 0.60, 0.08), Vector3(0.18, 0.58, 0.18)]:
				_st_add_box(st, wp, Vector3(0.12, 0.06, 0.12), td_w)
			for sx in [-1.0, 1.0]:
				_st_add_octahedron(st, Vector3(sx * 0.24, 0.54, -0.32), 0.088, Vector3.ONE, td_e)
				_st_add_limb(st, Vector3(sx * 0.36, 0.28, -0.22), Vector3(sx * 0.46, 0.0, -0.40), 0.095, 0.068, td_m, 3)
				var hknee: Vector3 = Vector3(sx * 0.54, 0.42, 0.26)
				_st_add_limb(st, Vector3(sx * 0.38, 0.26, 0.22), hknee, 0.14, 0.11, td_m, 3)
				_st_add_limb(st, hknee, Vector3(sx * 0.56, 0.0, 0.46), 0.095, 0.062, td_t, 3)

		GameConstants.PreyType.CENTIPEDE:
			var cp_r: Color = Color(0.54, 0.12, 0.12)
			var cp_o: Color = Color(0.94, 0.44, 0.12)
			var cp_d: Color = Color(0.18, 0.08, 0.08)
			var c_rings: Array = []
			for i in range(6):
				var pz: float = -0.68 + float(i) * 0.28
				var rx_c: float = 0.19 if i % 2 == 0 else 0.13
				c_rings.append({"z": pz, "y": 0.20, "rx": rx_c, "ry": 0.11, "col": cp_r if i % 2 == 0 else cp_d})
				for sx in [-1.0, 1.0]:
					_st_add_limb(st, Vector3(sx * 0.16, 0.18, pz), Vector3(sx * 0.44, 0.0, pz + 0.04), 0.028, 0.012, cp_o, 3)
			_st_add_lathe(st, c_rings, 5, Transform3D.IDENTITY, true)
			for sx in [-1.0, 1.0]:
				_st_add_limb(st, Vector3(sx * 0.10, 0.20, -0.78), Vector3(sx * 0.22, 0.16, -1.04), 0.036, 0.008, cp_o, 3)
				_st_add_limb(st, Vector3(sx * 0.08, 0.24, -0.82), Vector3(sx * 0.28, 0.34, -1.16), 0.016, 0.004, cp_d, 3)
				_st_add_limb(st, Vector3(sx * 0.08, 0.20, 0.82), Vector3(sx * 0.24, 0.28, 1.12), 0.022, 0.005, cp_o, 3)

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
		var egg_c: Color = Color(0.98, 0.94, 0.82)
		_st_add_sphere(st, Vector3(0.0, 0.052, 0.0), 0.056, Vector3(0.85, 0.82, 1.32), egg_c, Vector3.ZERO, 4, 1)
		_st_add_sphere(st, Vector3(-0.048, 0.042, 0.028), 0.045, Vector3(0.85, 0.80, 1.25), egg_c.darkened(0.04), Vector3(0.0, 0.5, 0.0), 4, 1)
		_st_add_sphere(st, Vector3(0.046, 0.040, -0.025), 0.042, Vector3(0.85, 0.78, 1.22), egg_c.lightened(0.02), Vector3(0.0, -0.4, 0.0), 4, 1)
	elif s == 1:
		var larv_c: Color = Color(0.95, 0.88, 0.72)
		var larv_shade: Color = Color(0.88, 0.79, 0.62)
		_st_add_lathe(st, [
			{"z": -0.08, "y": 0.042, "rx": 0.036, "ry": 0.034, "col": larv_c},
			{"z": -0.02, "y": 0.054, "rx": 0.056, "ry": 0.050, "col": larv_shade},
			{"z": 0.04, "y": 0.052, "rx": 0.054, "ry": 0.048, "col": larv_c},
			{"z": 0.09, "y": 0.040, "rx": 0.034, "ry": 0.032, "col": larv_shade},
		], 5, Transform3D.IDENTITY, true)
	else:
		var silk_c: Color = Color(0.86, 0.76, 0.56)
		var band_c: Color = Color(0.72, 0.60, 0.40)
		_st_add_lathe(st, [
			{"z": -0.11, "y": 0.072, "rx": 0.042, "ry": 0.040, "col": band_c},
			{"z": -0.04, "y": 0.074, "rx": 0.076, "ry": 0.070, "col": silk_c},
			{"z": 0.04, "y": 0.074, "rx": 0.076, "ry": 0.070, "col": band_c},
			{"z": 0.11, "y": 0.072, "rx": 0.040, "ry": 0.038, "col": silk_c},
		], 5, Transform3D.IDENTITY, true)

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
	elif caste == GameConstants.AntCaste.UTILITY:
		sc = 1.95
	elif caste == GameConstants.AntCaste.SOLDIER:
		sc = 2.15
	elif caste == GameConstants.AntCaste.APEX:
		sc = 2.35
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
	_st_add_sphere(st, Vector3(0.0, 0.052, 0.008), 0.052, Vector3(1.05, 0.86, 1.18), body_c, Vector3.ZERO, 4, 1)
	_st_add_octahedron(st, Vector3(0.0, 0.095, 0.024), 0.024, Vector3.ONE, drop_c)
	for sx in [-1.0, 1.0]:
		for sz in [-0.022, 0.008, 0.038]:
			_st_add_limb(st, Vector3(sx * 0.036, 0.038, sz), Vector3(sx * 0.068, 0.0, sz), 0.009, 0.005, leg_c, 3)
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
	_st_add_lathe(st, [
		{"z": -0.075, "y": 0.058, "rx": 0.036, "ry": 0.030, "col": pron_c},
		{"z": 0.015, "y": 0.066, "rx": 0.070, "ry": 0.048, "col": shell_c},
		{"z": 0.092, "y": 0.056, "rx": 0.042, "ry": 0.032, "col": shell_c.darkened(0.12)},
	], 5, Transform3D.IDENTITY, true)
	_st_add_limb(st, Vector3(0.0, 0.066, -0.072), Vector3(0.0, 0.118, -0.140), 0.012, 0.003, dark_c, 3)
	for sx in [-1.0, 1.0]:
		for sz in [-0.032, 0.018, 0.064]:
			_st_add_limb(st, Vector3(sx * 0.048, 0.046, sz), Vector3(sx * 0.102, 0.0, sz), 0.009, 0.004, dark_c, 3)
	_baked_mini_beetle_mesh = st.commit()
	return _baked_mini_beetle_mesh
