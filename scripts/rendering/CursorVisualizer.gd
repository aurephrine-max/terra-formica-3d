class_name CursorVisualizer
extends Node3D

const MAX_DRAG_INSTANCES: int = 4096
const MAX_ORDER_INSTANCES: int = 8192

var hover_box: MeshInstance3D
var hover_mat: StandardMaterial3D
var drag_root: Node3D
var orders_root: Node3D
var rally_ring: MeshInstance3D

var _box_mesh: BoxMesh
var _drag_mesh: BoxMesh
var _dig_mesh: BoxMesh
var _build_mesh: BoxMesh
var _pad_mesh: BoxMesh
var _dig_mat: StandardMaterial3D
var _build_mat: StandardMaterial3D
var _drag_mat: StandardMaterial3D
var _rally_mat: StandardMaterial3D

var _drag_mmi: MultiMeshInstance3D
var _drag_mm: MultiMesh
var _dig_mmi: MultiMeshInstance3D
var _dig_mm: MultiMesh
var _build_mmi: MultiMeshInstance3D
var _build_mm: MultiMesh

var _pulse: float = 0.0

func _ready() -> void:
	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3(1.04, 1.04, 1.04)

	_drag_mesh = BoxMesh.new()
	_drag_mesh.size = Vector3(0.96, 0.96, 0.96)

	_dig_mesh = BoxMesh.new()
	_dig_mesh.size = Vector3(0.98, 0.98, 0.98)

	_build_mesh = BoxMesh.new()
	_build_mesh.size = Vector3(0.92, 0.92, 0.92)

	_pad_mesh = BoxMesh.new()
	_pad_mesh.size = Vector3(1.02, 0.22, 1.02)

	hover_mat = _trans_mat(Color(1.0, 0.82, 0.26, 0.35), Color(1.0, 0.78, 0.18), 0.7, false)
	_dig_mat = _trans_mat(Color(0.98, 0.42, 0.16, 0.42), Color(0.98, 0.36, 0.10), 0.5, true)
	_build_mat = _trans_mat(Color(0.32, 0.84, 0.98, 0.40), Color(0.20, 0.72, 0.95), 0.5, true)
	_drag_mat = _trans_mat(Color(0.98, 0.90, 0.30, 0.34), Color(1.0, 0.85, 0.20), 0.5, true)
	_rally_mat = _trans_mat(Color(0.98, 0.34, 0.88, 0.65), Color(0.95, 0.24, 0.85), 1.4, false)

	hover_box = MeshInstance3D.new()
	hover_box.mesh = _box_mesh
	hover_box.material_override = hover_mat
	hover_box.visible = false
	hover_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hover_box)

	drag_root = Node3D.new()
	drag_root.name = "DragRoot"
	add_child(drag_root)

	orders_root = Node3D.new()
	orders_root.name = "OrdersRoot"
	add_child(orders_root)

	_drag_mm = _create_multimesh(_drag_mesh)
	_drag_mmi = _create_mmi("DragMultiMesh", _drag_mm, _drag_mat)
	drag_root.add_child(_drag_mmi)

	_dig_mm = _create_multimesh(_dig_mesh)
	_dig_mmi = _create_mmi("DigOrdersMultiMesh", _dig_mm, _dig_mat)
	orders_root.add_child(_dig_mmi)

	_build_mm = _create_multimesh(_build_mesh)
	_build_mmi = _create_mmi("BuildOrdersMultiMesh", _build_mm, _build_mat)
	orders_root.add_child(_build_mmi)

	var ring_m: CylinderMesh = CylinderMesh.new()
	ring_m.top_radius = 0.55
	ring_m.bottom_radius = 0.72
	ring_m.height = 0.16
	ring_m.radial_segments = 10
	rally_ring = MeshInstance3D.new()
	rally_ring.mesh = ring_m
	rally_ring.material_override = _rally_mat
	rally_ring.visible = false
	rally_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rally_ring)

func _create_multimesh(mesh: Mesh) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = 0
	return mm

func _create_mmi(node_name: String, mm: MultiMesh, mat: StandardMaterial3D) -> MultiMeshInstance3D:
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	return mmi

func _trans_mat(col: Color, em: Color, e_energy: float, use_vertex_color: bool) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 1.0, 1.0, col.a) if use_vertex_color else col
	m.vertex_color_use_as_albedo = use_vertex_color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if not use_vertex_color:
		m.emission_enabled = true
		m.emission = em
		m.emission_energy_multiplier = e_energy
	return m

func _depth_color(base: Color, y: int, top_y: int) -> Color:
	var depth_delta: int = maxi(0, top_y - y)
	var factor: float = clampf(1.0 - float(depth_delta) * 0.085, 0.42, 1.0)
	var r: float = clampf(base.r * (0.94 + factor * 0.06), 0.15, 1.0)
	var g: float = clampf(base.g * factor, 0.08, 1.0)
	var b: float = clampf(base.b * (factor * 0.85), 0.06, 1.0)
	return Color(r, g, b, base.a)

func set_hover(cell: Vector3i, visible_flag: bool, mode: int) -> void:
	hover_box.visible = visible_flag
	if not visible_flag:
		return
	match mode:
		GameConstants.ToolMode.MINE:
			hover_box.mesh = _box_mesh
			hover_mat.albedo_color = Color(1.0, 0.48, 0.18, 0.36)
			hover_box.position = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
		GameConstants.ToolMode.BUILD:
			hover_box.mesh = _box_mesh
			hover_mat.albedo_color = Color(0.32, 0.85, 0.98, 0.36)
			hover_box.position = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
		GameConstants.ToolMode.ROOM:
			hover_box.mesh = _pad_mesh
			hover_mat.albedo_color = Color(0.38, 0.92, 0.54, 0.42)
			hover_box.position = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.12, float(cell.z) + 0.5)
		GameConstants.ToolMode.CLEAR:
			hover_box.mesh = _box_mesh
			hover_mat.albedo_color = Color(0.95, 0.25, 0.25, 0.36)
			hover_box.position = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
		_:
			hover_box.mesh = _pad_mesh
			hover_mat.albedo_color = Color(0.95, 0.36, 0.86, 0.42)
			hover_box.position = Vector3(float(cell.x) + 0.5, float(cell.y) + 0.14, float(cell.z) + 0.5)

func set_drag_box(cells: Array[Vector3i], top_y: int = -1) -> void:
	if _drag_mm == null or _drag_mmi == null:
		return
	var total: int = cells.size()
	if total == 0:
		_drag_mm.instance_count = 0
		_drag_mmi.visible = false
		return

	var ref_top: int = top_y
	if ref_top < 0:
		ref_top = cells[0].y
		for c0 in cells:
			if c0.y > ref_top:
				ref_top = c0.y

	var count: int = mini(total, MAX_DRAG_INSTANCES)
	var stride: float = float(total) / float(count) if total > count else 1.0
	var base_col: Color = Color(1.0, 0.86, 0.26, 0.44)
	_drag_mm.instance_count = count
	_drag_mmi.visible = true
	for i in range(count):
		var idx: int = i if total <= count else mini(total - 1, int(floorf(float(i) * stride)))
		var c: Vector3i = cells[idx]
		_drag_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(c.x) + 0.5, float(c.y) + 0.5, float(c.z) + 0.5)))
		_drag_mm.set_instance_color(i, _depth_color(base_col, c.y, ref_top))

func rebuild_orders(colony: ColonyManager, slice_y: int, p_world: VoxelWorld = null) -> void:
	if _dig_mm != null and _dig_mmi != null:
		var dig_cells: Array[Vector3i] = []
		for k in colony.dig_orders.keys():
			var c: Vector3i = k as Vector3i
			if c.y > slice_y:
				continue
			if p_world != null and not p_world.is_cell_in_active_chunk(c):
				continue
			dig_cells.append(c)
		var d_total: int = dig_cells.size()
		var d_count: int = mini(d_total, MAX_ORDER_INSTANCES)
		_dig_mm.instance_count = d_count
		_dig_mmi.visible = (d_count > 0)
		if d_count > 0:
			var d_stride: float = float(d_total) / float(d_count) if d_total > d_count else 1.0
			var d_base: Color = Color(0.98, 0.42, 0.16, 0.46)
			for i in range(d_count):
				var idx: int = i if d_total <= d_count else mini(d_total - 1, int(floorf(float(i) * d_stride)))
				var dc: Vector3i = dig_cells[idx]
				_dig_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(dc.x) + 0.5, float(dc.y) + 0.5, float(dc.z) + 0.5)))
				_dig_mm.set_instance_color(i, _depth_color(d_base, dc.y, slice_y))

	if _build_mm != null and _build_mmi != null:
		var build_cells: Array[Vector3i] = []
		for k2 in colony.build_orders.keys():
			var c2: Vector3i = k2 as Vector3i
			if c2.y > slice_y:
				continue
			if p_world != null and not p_world.is_cell_in_active_chunk(c2):
				continue
			build_cells.append(c2)
		var b_total: int = build_cells.size()
		var b_count: int = mini(b_total, MAX_ORDER_INSTANCES)
		_build_mm.instance_count = b_count
		_build_mmi.visible = (b_count > 0)
		if b_count > 0:
			var b_stride: float = float(b_total) / float(b_count) if b_total > b_count else 1.0
			var b_base: Color = Color(0.32, 0.84, 0.98, 0.44)
			for i in range(b_count):
				var idx2: int = i if b_total <= b_count else mini(b_total - 1, int(floorf(float(i) * b_stride)))
				var bc: Vector3i = build_cells[idx2]
				_build_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(float(bc.x) + 0.5, float(bc.y) + 0.5, float(bc.z) + 0.5)))
				_build_mm.set_instance_color(i, _depth_color(b_base, bc.y, slice_y))

	rally_ring.visible = colony.rally_active and (colony.rally_cell.y <= slice_y + 1)
	if rally_ring.visible:
		rally_ring.position = Vector3(float(colony.rally_cell.x) + 0.5, float(colony.rally_cell.y) + 0.14, float(colony.rally_cell.z) + 0.5)

func tick(delta: float) -> void:
	_pulse += delta * 3.8
	if rally_ring.visible:
		var s: float = 0.85 + sin(_pulse) * 0.22
		rally_ring.scale = Vector3(s, 1.0, s)
