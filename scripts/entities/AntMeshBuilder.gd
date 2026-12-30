class_name AntMeshBuilder
extends RefCounted

const BODY_HEIGHT: float = 0.145

static var _mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}

static func _get_sphere(key: String, r: float, h: float, seg: int = 8, rings: int = 5) -> SphereMesh:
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

# Exact point-to-point tapered cylinder aligned strictly from p_from -> p_to (zero gaps or floating joints!)
static func _add_limb_segment(parent: Node3D, p_from: Vector3, p_to: Vector3, r_start: float, r_end: float, mat: Material, segs: int = 6) -> MeshInstance3D:
	var vec: Vector3 = p_to - p_from
	var length: float = vec.length()
	if length < 0.0005:
		return null
	var dir: Vector3 = vec / length

	# Build orthonormal basis whose +Y axis matches dir
	var up_ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var x_axis: Vector3 = up_ref.cross(dir).normalized()
	var z_axis: Vector3 = dir.cross(x_axis).normalized()

	var m_key: String = "seg_%.4f_%.4f_%.4f_%d" % [r_start, r_end, length, segs]
	var cyl: CylinderMesh = _get_cyl(m_key, r_end, r_start, length, segs)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = cyl
	mi.material_override = mat
	mi.transform = Transform3D(Basis(x_axis, dir, z_axis), (p_from + p_to) * 0.5)
	parent.add_child(mi)
	return mi

static func _add_joint(parent: Node3D, pos: Vector3, radius: float, mat: Material, segs: int = 6) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = _get_sphere("j_%.4f_%d" % [radius, segs], radius, radius * 2.0, segs, 4)
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

static func build_ant_visual(race_id: int, caste: int) -> Dictionary:
	var race: Dictionary = AntRaceData.get_race(race_id)
	var prim: Color = race.get("primary_color", Color(0.2, 0.2, 0.2)) as Color
	var sec: Color = race.get("secondary_color", Color(0.4, 0.4, 0.4)) as Color
	var acc: Color = race.get("accent_color", Color(0.8, 0.8, 0.8)) as Color
	var gaster_glow: bool = bool(race.get("gaster_glow", false))

	var root: Node3D = Node3D.new()
	root.name = "AntVisual"

	var scale_mult: float = 1.0
	if caste == GameConstants.AntCaste.QUEEN:
		scale_mult = 1.72
	elif caste == GameConstants.AntCaste.SOLDIER:
		scale_mult = 1.24
	elif caste == GameConstants.AntCaste.SPECIALIST:
		scale_mult = 1.10

	var mat_primary: StandardMaterial3D = _get_mat("race_p_%d" % race_id, prim, 0.38, 0.24)
	var mat_dark: StandardMaterial3D = _get_mat("race_d_%d" % race_id, prim.darkened(0.32), 0.46, 0.20)
	var mat_secondary: StandardMaterial3D = _get_mat("race_s_%d" % race_id, sec, 0.32, 0.20)
	var mat_band: StandardMaterial3D = _get_mat("race_b_%d" % race_id, sec.darkened(0.38), 0.40, 0.24)
	var mat_eye: StandardMaterial3D
	if race_id == GameConstants.AntRace.VAMPIRE:
		mat_eye = _get_mat("vamp_eye", Color(0.95, 0.14, 0.20), 0.14, 0.30, Color(0.90, 0.10, 0.16), 0.90)
	else:
		mat_eye = _get_mat("ant_eye", Color(0.04, 0.04, 0.05), 0.12, 0.45)

	var mat_accent: StandardMaterial3D = _get_mat("race_a_%d" % race_id, acc, 0.28, 0.28, acc if gaster_glow else Color.BLACK, 0.45 if gaster_glow else 0.0)
	var mat_joint: StandardMaterial3D = _get_mat("race_j_%d" % race_id, prim.lightened(0.14), 0.44, 0.22)

	# Unique gaster core material for Nectar glowing swell modulation
	var mat_gaster: StandardMaterial3D
	if gaster_glow:
		mat_gaster = StandardMaterial3D.new()
		mat_gaster.albedo_color = Color(1.0, 0.78, 0.18)
		mat_gaster.roughness = 0.18
		mat_gaster.metallic = 0.05
		mat_gaster.emission_enabled = true
		mat_gaster.emission = Color(1.0, 0.68, 0.12)
		mat_gaster.emission_energy_multiplier = 0.48
	else:
		mat_gaster = mat_secondary

	var body: Node3D = Node3D.new()
	body.name = "Body"
	body.scale = Vector3(scale_mult, scale_mult, scale_mult)
	body.position = Vector3(0.0, BODY_HEIGHT * scale_mult, 0.0)
	root.add_child(body)

	# =========================================================
	# 1. CONNECTED 3-SEGMENT MESOSOMA (THORAX) facing -Z forward
	# =========================================================
	# Solid internal chitin spine connecting pronotum -> mesonotum -> propodeum
	_add_limb_segment(body, Vector3(0.0, 0.012, -0.13), Vector3(0.0, 0.008, 0.125), 0.044, 0.042, mat_dark, 7)

	# Pronotum (front rounded shoulder shield)
	var pronotum: MeshInstance3D = MeshInstance3D.new()
	pronotum.mesh = _get_sphere("ant_pron", 0.072, 0.145, 8, 5)
	pronotum.scale = Vector3(1.04, 0.92, 1.18)
	pronotum.position = Vector3(0.0, 0.014, -0.095)
	pronotum.material_override = mat_primary
	body.add_child(pronotum)

	# Mesonotum (arched middle thorax)
	var mesonotum: MeshInstance3D = MeshInstance3D.new()
	mesonotum.mesh = _get_sphere("ant_meso", 0.064, 0.13, 8, 5)
	mesonotum.scale = Vector3(0.88, 0.95, 1.18)
	mesonotum.position = Vector3(0.0, 0.022, 0.002)
	mesonotum.material_override = mat_secondary
	body.add_child(mesonotum)

	# Propodeum (rear thorax arch)
	var propodeum: MeshInstance3D = MeshInstance3D.new()
	propodeum.mesh = _get_sphere("ant_prop", 0.066, 0.135, 8, 5)
	propodeum.scale = Vector3(0.92, 0.96, 1.20)
	propodeum.position = Vector3(0.0, 0.008, 0.092)
	propodeum.material_override = mat_primary
	body.add_child(propodeum)

	# Dorsal spines for aggressive races / Soldiers
	if race_id == GameConstants.AntRace.RED or race_id == GameConstants.AntRace.VAMPIRE or caste == GameConstants.AntCaste.SOLDIER:
		for sx in [-1.0, 1.0]:
			_add_limb_segment(
				body,
				Vector3(sx * 0.032, 0.052, 0.088),
				Vector3(sx * 0.058, 0.098, 0.132),
				0.014, 0.003, mat_accent, 5
			)

	# Queen wing-scar royal plates
	if caste == GameConstants.AntCaste.QUEEN:
		for sx in [-1.0, 1.0]:
			var wp: MeshInstance3D = MeshInstance3D.new()
			wp.mesh = _get_box("q_wingscar", Vector3(0.038, 0.016, 0.105))
			wp.material_override = mat_accent
			wp.position = Vector3(sx * 0.048, 0.064, 0.012)
			wp.rotation = Vector3(-0.12, -sx * 0.22, -sx * 0.35)
			body.add_child(wp)

	# Shoulder crest for Specialist
	if caste == GameConstants.AntCaste.SPECIALIST:
		var crest: MeshInstance3D = MeshInstance3D.new()
		crest.mesh = _get_box("spec_crest", Vector3(0.092, 0.026, 0.072))
		crest.material_override = mat_accent
		crest.position = Vector3(0.0, 0.072, 0.002)
		body.add_child(crest)

	# =========================================================
	# 2. NECK (CERVIX) & DETAILED SCULPTED HEAD
	# =========================================================
	var head_anchor: Vector3 = Vector3(0.0, 0.012, -0.185)
	_add_limb_segment(body, Vector3(0.0, 0.014, -0.115), head_anchor + Vector3(0.0, 0.0, 0.038), 0.028, 0.026, mat_dark, 6)

	var head_node: Node3D = Node3D.new()
	head_node.name = "HeadPivot"
	head_node.position = head_anchor
	body.add_child(head_node)

	var head_r: float = 0.092 if caste == GameConstants.AntCaste.SOLDIER else 0.078
	if race_id == GameConstants.AntRace.VAMPIRE and caste == GameConstants.AntCaste.SPECIALIST:
		head_r = 0.086

	# Main cranium
	var head: MeshInstance3D = MeshInstance3D.new()
	head.mesh = _get_sphere("ant_head_%.3f" % head_r, head_r, head_r * 1.9, 9, 5)
	head.scale = Vector3(1.10, 0.90, 1.06)
	head.material_override = mat_primary
	head_node.add_child(head)

	# Sculpted occipital cheek lobes
	for sx in [-1.0, 1.0]:
		var cheek: MeshInstance3D = MeshInstance3D.new()
		cheek.mesh = _get_sphere("ant_cheek_%.3f" % head_r, head_r * 0.56, head_r * 1.1, 7, 4)
		cheek.position = Vector3(sx * head_r * 0.58, 0.012, head_r * 0.34)
		cheek.scale = Vector3(0.96, 0.92, 1.05)
		cheek.material_override = mat_primary
		head_node.add_child(cheek)

	# Frontal clypeus ridge (connects jaws solidly into face)
	var clyp: MeshInstance3D = MeshInstance3D.new()
	clyp.mesh = _get_box("ant_clyp", Vector3(head_r * 1.08, head_r * 0.42, head_r * 0.52))
	clyp.position = Vector3(0.0, -head_r * 0.18, -head_r * 0.72)
	clyp.material_override = mat_dark
	head_node.add_child(clyp)

	# Compound eyes & Queen/Specialist ocelli
	for sx in [-1.0, 1.0]:
		var eye: MeshInstance3D = MeshInstance3D.new()
		eye.mesh = _get_sphere("ant_eye", 0.024, 0.048, 7, 4)
		eye.scale = Vector3(0.75, 1.0, 1.18)
		eye.position = Vector3(sx * head_r * 0.86, 0.018, -head_r * 0.30)
		eye.material_override = mat_eye
		head_node.add_child(eye)

	if caste == GameConstants.AntCaste.QUEEN or caste == GameConstants.AntCaste.SPECIALIST:
		var ocellus_mat: StandardMaterial3D = _get_mat("ocellus_m", Color(0.98, 0.82, 0.40), 0.2, 0.2, Color(0.7, 0.5, 0.1), 0.35)
		for op in [Vector3(0.0, head_r * 0.76, -0.008), Vector3(-0.022, head_r * 0.72, 0.016), Vector3(0.022, head_r * 0.72, 0.016)]:
			_add_joint(head_node, op, 0.010, ocellus_mat, 5)

	# Queen crown ridge
	if caste == GameConstants.AntCaste.QUEEN:
		var crown: MeshInstance3D = MeshInstance3D.new()
		crown.mesh = _get_cyl("q_crown", 0.068, 0.048, 0.052, 6)
		crown.material_override = _get_mat("q_gold", Color(0.98, 0.80, 0.28), 0.24, 0.72, Color(0.65, 0.42, 0.08), 0.35)
		crown.position = Vector3(0.0, head_r * 0.90, 0.01)
		head_node.add_child(crown)

	# Connected 2-segment Elbowed Antennae with true parent-child socket pivots
	var antenna_pivots: Array[Node3D] = []
	for sx in [-1.0, 1.0]:
		var socket_pos: Vector3 = Vector3(sx * 0.032, 0.024, -head_r * 0.72)
		var scape_pivot: Node3D = Node3D.new()
		scape_pivot.position = socket_pos
		head_node.add_child(scape_pivot)
		_add_joint(scape_pivot, Vector3.ZERO, 0.012, mat_joint, 5)

		var elbow: Vector3 = Vector3(sx * 0.058, 0.040, -0.095)
		_add_limb_segment(scape_pivot, Vector3.ZERO, elbow, 0.009, 0.007, mat_accent, 5)
		_add_joint(scape_pivot, elbow, 0.009, mat_joint, 5)

		var fun_pivot: Node3D = Node3D.new()
		fun_pivot.position = elbow
		scape_pivot.add_child(fun_pivot)
		var tip: Vector3 = Vector3(sx * 0.034, -0.032, -0.092)
		_add_limb_segment(fun_pivot, Vector3.ZERO, tip, 0.007, 0.009, mat_accent, 5)
		_add_joint(fun_pivot, tip, 0.010, mat_accent, 5)
		antenna_pivots.append(scape_pivot)

	# Connected Race-Specific Mandibles / Fangs / Leaf Shears (2-segment curved jaws)
	var has_fangs: bool = bool(race.get("has_fangs", false))
	var has_shears: bool = bool(race.get("has_shears", false))
	for sx in [-1.0, 1.0]:
		var j_base: Vector3 = Vector3(sx * 0.034, -0.026, -head_r * 0.76)
		_add_joint(head_node, j_base, 0.014, mat_dark, 5)
		if has_fangs:
			var f_mat: StandardMaterial3D = _get_mat("fang_mat", Color(0.95, 0.22, 0.28), 0.20, 0.45, Color(0.75, 0.08, 0.14), 0.42)
			var f_mid: Vector3 = j_base + Vector3(sx * 0.026, -0.010, -0.072)
			var f_tip: Vector3 = f_mid + Vector3(-sx * 0.036, -0.008, -0.076)
			_add_limb_segment(head_node, j_base, f_mid, 0.016, 0.011, mat_dark, 5)
			_add_limb_segment(head_node, f_mid, f_tip, 0.011, 0.003, f_mat, 5)
		elif has_shears:
			var sh_mid: Vector3 = j_base + Vector3(sx * 0.030, -0.002, -0.048)
			var sh_tip: Vector3 = sh_mid + Vector3(-sx * 0.034, 0.0, -0.046)
			_add_limb_segment(head_node, j_base, sh_mid, 0.018, 0.016, mat_accent, 5)
			_add_limb_segment(head_node, sh_mid, sh_tip, 0.015, 0.005, mat_accent, 5)
		else:
			var m_mid: Vector3 = j_base + Vector3(sx * 0.022, -0.004, -0.040)
			var m_tip: Vector3 = m_mid + Vector3(-sx * 0.028, 0.0, -0.036)
			_add_limb_segment(head_node, j_base, m_mid, 0.014, 0.011, mat_accent, 5)
			_add_limb_segment(head_node, m_mid, m_tip, 0.010, 0.003, mat_accent, 5)

	# =========================================================
	# 3. 2-NODE CONNECTED WAIST (PETIOLE + POST-PETIOLE)
	# =========================================================
	var gaster_pivot_pos: Vector3 = Vector3(0.0, 0.016, 0.242)
	_add_limb_segment(body, Vector3(0.0, 0.006, 0.112), gaster_pivot_pos + Vector3(0.0, 0.0, 0.028), 0.026, 0.028, mat_dark, 6)

	var petiole: MeshInstance3D = MeshInstance3D.new()
	petiole.mesh = _get_sphere("ant_pet", 0.032, 0.068, 7, 4)
	petiole.scale = Vector3(0.85, 1.15, 0.90)
	petiole.position = Vector3(0.0, 0.022, 0.160)
	petiole.material_override = mat_primary
	body.add_child(petiole)

	var post_petiole: MeshInstance3D = MeshInstance3D.new()
	post_petiole.mesh = _get_sphere("ant_ppet", 0.036, 0.072, 7, 4)
	post_petiole.scale = Vector3(0.95, 1.05, 0.92)
	post_petiole.position = Vector3(0.0, 0.018, 0.208)
	post_petiole.material_override = mat_secondary
	body.add_child(post_petiole)

	# =========================================================
	# 4. DETAILED 4-TERGITE SEGMENTED GASTER (+Z abdomen)
	# =========================================================
	var gaster_pivot: Node3D = Node3D.new()
	gaster_pivot.name = "GasterPivot"
	gaster_pivot.position = gaster_pivot_pos
	body.add_child(gaster_pivot)

	var g_scale: Vector3 = Vector3(1.0, 1.0, 1.0)
	if caste == GameConstants.AntCaste.QUEEN:
		g_scale = Vector3(1.26, 1.18, 1.48)
	elif gaster_glow:
		g_scale = Vector3(1.14, 1.10, 1.18)
	gaster_pivot.scale = g_scale

	# Inner gaster core (glows visibly between bands on Nectar Ants!)
	var gaster_core: MeshInstance3D = MeshInstance3D.new()
	gaster_core.mesh = _get_sphere("ant_gcore", 0.098, 0.24, 9, 5)
	gaster_core.rotation = Vector3(PI * 0.45, 0.0, 0.0)
	gaster_core.scale = Vector3(1.04, 1.0, 1.24)
	gaster_core.position = Vector3(0.0, 0.012, 0.118)
	gaster_core.material_override = mat_gaster
	gaster_pivot.add_child(gaster_core)

	# Overlapping chitin tergite plates along the gaster
	var band_specs: Array = [
		{"z": 0.048, "y": 0.014, "r": 0.090, "sx": 1.06, "sy": 0.92, "sz": 0.56, "m": mat_band},
		{"z": 0.104, "y": 0.018, "r": 0.104, "sx": 1.10, "sy": 0.96, "sz": 0.58, "m": mat_primary if gaster_glow else mat_band},
		{"z": 0.162, "y": 0.012, "r": 0.092, "sx": 1.06, "sy": 0.94, "sz": 0.55, "m": mat_band},
		{"z": 0.214, "y": 0.002, "r": 0.064, "sx": 0.98, "sy": 0.90, "sz": 0.60, "m": mat_primary},
	]
	for i in range(band_specs.size()):
		var bs: Dictionary = band_specs[i]
		var terg: MeshInstance3D = MeshInstance3D.new()
		var rr: float = float(bs["r"])
		terg.mesh = _get_sphere("terg_%d" % i, rr, rr * 1.9, 9, 5)
		terg.scale = Vector3(float(bs["sx"]), float(bs["sy"]), float(bs["sz"]))
		terg.position = Vector3(0.0, float(bs["y"]) + (0.018 if gaster_glow else 0.0), float(bs["z"]))
		if gaster_glow:
			terg.scale.y = 0.50 # Leaves glowing amber nectar belly & sides vividly exposed!
		terg.material_override = bs["m"] as Material
		gaster_pivot.add_child(terg)

	# Connected Red Ant Stinger (child of GasterPivot so it moves with gaster!)
	if bool(race.get("has_stinger", false)):
		var sting_mat: StandardMaterial3D = _get_mat("sting_mat", Color(1.0, 0.48, 0.18), 0.22, 0.35, Color(0.92, 0.28, 0.06), 0.5)
		_add_limb_segment(gaster_pivot, Vector3(0.0, -0.004, 0.236), Vector3(0.0, -0.018, 0.335), 0.016, 0.002, sting_mat, 5)

	# =========================================================
	# 5. SIX CONNECTED 3-SEGMENT LEGS (EXACT y = 0.000 FOOT PLANT)
	# =========================================================
	var leg_pivots: Array[Node3D] = []
	var knee_pivots: Array[Node3D] = []
	var leg_z: Array[float] = [-0.085, 0.005, 0.095]
	var leg_yaw: Array[float] = [0.46, 0.0, -0.52]

	# Foot height check in Body space: hip_y (-0.025) + knee_y (+0.055) + foot_y (-0.175) = -0.145 == -BODY_HEIGHT
	var hip_y: float = -0.025
	var knee_local: Vector3 = Vector3(0.105, 0.055, 0.0)
	var ankle_local: Vector3 = Vector3(0.095, -0.145, 0.0)
	var foot_local: Vector3 = Vector3(0.135, -0.175, 0.0)

	for i in range(3):
		for side in [-1.0, 1.0]:
			var hip: Node3D = Node3D.new()
			hip.position = Vector3(side * 0.050, hip_y, leg_z[i])
			hip.rotation.y = side * leg_yaw[i]
			body.add_child(hip)
			_add_joint(hip, Vector3.ZERO, 0.018, mat_dark, 6)

			var knee_pos: Vector3 = Vector3(side * knee_local.x, knee_local.y, 0.0)
			_add_limb_segment(hip, Vector3.ZERO, knee_pos, 0.014, 0.010, mat_primary, 6)
			_add_joint(hip, knee_pos, 0.012, mat_joint, 6)

			var knee_pivot: Node3D = Node3D.new()
			knee_pivot.position = knee_pos
			hip.add_child(knee_pivot)

			var ankle_pos: Vector3 = Vector3(side * ankle_local.x, ankle_local.y, 0.0)
			var foot_pos: Vector3 = Vector3(side * foot_local.x, foot_local.y, 0.0)
			_add_limb_segment(knee_pivot, Vector3.ZERO, ankle_pos, 0.010, 0.007, mat_primary, 6)
			_add_joint(knee_pivot, ankle_pos, 0.008, mat_joint, 5)
			_add_limb_segment(knee_pivot, ankle_pos, foot_pos, 0.007, 0.004, mat_dark, 5)

			leg_pivots.append(hip)
			knee_pivots.append(knee_pivot)

	# Held carry item anchor positioned right between mandibles
	var carry_anchor: Node3D = Node3D.new()
	carry_anchor.position = Vector3(0.0, -0.015, -head_r - 0.105)
	carry_anchor.visible = false
	head_node.add_child(carry_anchor)

	var carry_mesh: MeshInstance3D = MeshInstance3D.new()
	carry_mesh.mesh = _get_sphere("carry_orb", 0.062, 0.11, 7, 4)
	carry_mesh.material_override = _get_mat("carry_default", Color(0.95, 0.72, 0.25), 0.45)
	carry_anchor.add_child(carry_mesh)

	return {
		"root": root,
		"body": body,
		"gaster": gaster_pivot,
		"gaster_core": gaster_core,
		"gaster_base_scale": g_scale,
		"gaster_mat": mat_gaster,
		"legs": leg_pivots,
		"knees": knee_pivots,
		"antennae": antenna_pivots,
		"carry_anchor": carry_anchor,
		"carry_mesh": carry_mesh,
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
	elif res_key == "prey":
		carry_mesh.mesh = _get_sphere("carry_prey", 0.072, 0.13, 6, 4)
		carry_mesh.material_override = _get_mat("carry_prey_m", Color(0.82, 0.18, 0.24), 0.48)
	elif res_key == "fungus":
		carry_mesh.mesh = _get_cyl("carry_fungi", 0.024, 0.092, 0.078, 6)
		carry_mesh.material_override = _get_mat("carry_fungi_m", Color(0.30, 0.88, 0.56), 0.42, 0.0, Color(0.16, 0.58, 0.34), 0.45)
	else:
		carry_mesh.mesh = _get_sphere("carry_food", 0.068, 0.125, 7, 4)
		carry_mesh.material_override = _get_mat("carry_food_m", Color(0.98, 0.74, 0.20), 0.30, 0.0, Color(0.75, 0.48, 0.08), 0.35)

static func build_prey_visual(prey_type: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "PreyVisual"

	match prey_type:
		GameConstants.PreyType.GRUB:
			var m: StandardMaterial3D = _get_mat("prey_grub", Color(0.90, 0.86, 0.68), 0.60)
			var hm: StandardMaterial3D = _get_mat("prey_grub_h", Color(0.68, 0.42, 0.20), 0.46)
			for i in range(4):
				var seg: MeshInstance3D = MeshInstance3D.new()
				var r: float = 0.125 if (i == 1 or i == 2) else 0.095
				seg.mesh = _get_sphere("grub_%d" % i, r, r * 1.9, 8, 5)
				seg.position = Vector3(0.0, r * 0.90, float(i - 1) * 0.14)
				seg.material_override = hm if i == 0 else m
				root.add_child(seg)
			# Small connected nub legs near front
			for sx in [-1.0, 1.0]:
				_add_limb_segment(root, Vector3(sx * 0.08, 0.06, -0.06), Vector3(sx * 0.12, 0.0, -0.06), 0.018, 0.010, hm, 5)

		GameConstants.PreyType.BEETLE:
			var shell: StandardMaterial3D = _get_mat("prey_beetle", Color(0.16, 0.38, 0.34), 0.20, 0.58)
			var dark_m: StandardMaterial3D = _get_mat("prey_b_leg", Color(0.09, 0.13, 0.13), 0.55)
			var b: MeshInstance3D = MeshInstance3D.new()
			b.mesh = _get_sphere("beetle_body", 0.21, 0.40, 9, 5)
			b.scale = Vector3(1.05, 0.72, 1.32)
			b.position = Vector3(0.0, 0.17, 0.04)
			b.material_override = shell
			root.add_child(b)
			var h: MeshInstance3D = MeshInstance3D.new()
			h.mesh = _get_sphere("beetle_head", 0.11, 0.20, 7, 4)
			h.position = Vector3(0.0, 0.16, -0.22)
			h.material_override = dark_m
			root.add_child(h)
			_add_limb_segment(root, Vector3(0.0, 0.18, -0.27), Vector3(0.0, 0.30, -0.44), 0.028, 0.008, dark_m, 6)
			for sx in [-1.0, 1.0]:
				for sz in [-0.10, 0.04, 0.18]:
					var hip: Vector3 = Vector3(sx * 0.15, 0.12, sz)
					var knee: Vector3 = Vector3(sx * 0.26, 0.18, sz)
					var foot: Vector3 = Vector3(sx * 0.33, 0.0, sz)
					_add_joint(root, hip, 0.022, dark_m, 5)
					_add_limb_segment(root, hip, knee, 0.018, 0.014, dark_m, 5)
					_add_limb_segment(root, knee, foot, 0.013, 0.007, dark_m, 5)

		GameConstants.PreyType.TERMITE:
			var tm: StandardMaterial3D = _get_mat("prey_term", Color(0.76, 0.62, 0.42), 0.62)
			var th: StandardMaterial3D = _get_mat("prey_term_h", Color(0.54, 0.34, 0.18), 0.52)
			var b: MeshInstance3D = MeshInstance3D.new()
			b.mesh = _get_sphere("term_b", 0.105, 0.24, 7, 4)
			b.scale = Vector3(0.95, 0.9, 1.35)
			b.position = Vector3(0.0, 0.11, 0.11)
			b.material_override = tm
			root.add_child(b)
			_add_limb_segment(root, Vector3(0.0, 0.11, 0.03), Vector3(0.0, 0.12, -0.09), 0.045, 0.042, th, 6)
			var h: MeshInstance3D = MeshInstance3D.new()
			h.mesh = _get_sphere("term_h", 0.088, 0.17, 7, 4)
			h.position = Vector3(0.0, 0.12, -0.12)
			h.material_override = th
			root.add_child(h)
			for sx in [-1.0, 1.0]:
				for sz in [-0.04, 0.06, 0.15]:
					var hip: Vector3 = Vector3(sx * 0.06, 0.09, sz)
					var knee: Vector3 = Vector3(sx * 0.14, 0.13, sz)
					var foot: Vector3 = Vector3(sx * 0.18, 0.0, sz)
					_add_limb_segment(root, hip, knee, 0.012, 0.009, th, 5)
					_add_limb_segment(root, knee, foot, 0.009, 0.005, th, 5)

		GameConstants.PreyType.SPIDER:
			var sm: StandardMaterial3D = _get_mat("prey_spid", Color(0.20, 0.14, 0.16), 0.44, 0.14)
			var em: StandardMaterial3D = _get_mat("prey_spid_e", Color(0.95, 0.22, 0.18), 0.20, 0.0, Color(0.9, 0.15, 0.12), 0.85)
			var abd: MeshInstance3D = MeshInstance3D.new()
			abd.mesh = _get_sphere("sp_abd", 0.21, 0.40, 9, 5)
			abd.position = Vector3(0.0, 0.22, 0.19)
			abd.material_override = sm
			root.add_child(abd)
			_add_limb_segment(root, Vector3(0.0, 0.20, 0.06), Vector3(0.0, 0.20, -0.08), 0.058, 0.058, sm, 6)
			var ceph: MeshInstance3D = MeshInstance3D.new()
			ceph.mesh = _get_sphere("sp_ceph", 0.145, 0.27, 8, 5)
			ceph.position = Vector3(0.0, 0.20, -0.12)
			ceph.material_override = sm
			root.add_child(ceph)
			for sx in [-1.0, 1.0]:
				var e: MeshInstance3D = MeshInstance3D.new()
				e.mesh = _get_sphere("sp_eye", 0.032, 0.06, 6, 4)
				e.position = Vector3(sx * 0.065, 0.23, -0.24)
				e.material_override = em
				root.add_child(e)
				var z_offs: Array[float] = [-0.18, -0.10, -0.02, 0.06]
				var splay_z: Array[float] = [-0.18, -0.06, 0.08, 0.22]
				for i in range(4):
					var hip: Vector3 = Vector3(sx * 0.11, 0.17, z_offs[i])
					var knee: Vector3 = Vector3(sx * 0.28, 0.30, z_offs[i] + splay_z[i] * 0.5)
					var foot: Vector3 = Vector3(sx * 0.42, 0.0, z_offs[i] + splay_z[i])
					_add_joint(root, hip, 0.020, sm, 5)
					_add_limb_segment(root, hip, knee, 0.018, 0.014, sm, 5)
					_add_joint(root, knee, 0.015, sm, 5)
					_add_limb_segment(root, knee, foot, 0.013, 0.006, sm, 5)

	return root
