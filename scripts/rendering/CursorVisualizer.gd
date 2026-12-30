class_name CursorVisualizer
extends Node3D

var hover_box: MeshInstance3D
var hover_mat: StandardMaterial3D
var drag_root: Node3D
var orders_root: Node3D
var rally_ring: MeshInstance3D

var _box_mesh: BoxMesh
var _pad_mesh: BoxMesh
var _dig_mat: StandardMaterial3D
var _build_mat: StandardMaterial3D
var _drag_mat: StandardMaterial3D
var _rally_mat: StandardMaterial3D
var _pulse: float = 0.0

func _ready() -> void:
	_box_mesh = BoxMesh.new()
	_box_mesh.size = Vector3(1.04, 1.04, 1.04)

	_pad_mesh = BoxMesh.new()
	_pad_mesh.size = Vector3(1.02, 0.22, 1.02)

	hover_mat = _trans_mat(Color(1.0, 0.82, 0.26, 0.35), Color(1.0, 0.78, 0.18), 0.7)
	_dig_mat = _trans_mat(Color(0.98, 0.42, 0.16, 0.42), Color(0.98, 0.36, 0.10), 0.6)
	_build_mat = _trans_mat(Color(0.32, 0.84, 0.98, 0.40), Color(0.20, 0.72, 0.95), 0.6)
	_drag_mat = _trans_mat(Color(0.98, 0.90, 0.30, 0.32), Color(1.0, 0.85, 0.20), 0.65)
	_rally_mat = _trans_mat(Color(0.98, 0.34, 0.88, 0.65), Color(0.95, 0.24, 0.85), 1.4)

	hover_box = MeshInstance3D.new()
	hover_box.mesh = _box_mesh
	hover_box.material_override = hover_mat
	hover_box.visible = false
	hover_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hover_box)

	drag_root = Node3D.new()
	add_child(drag_root)

	orders_root = Node3D.new()
	add_child(orders_root)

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

func _trans_mat(col: Color, em: Color, e_energy: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = em
	m.emission_energy_multiplier = e_energy
	return m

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

func set_drag_box(cells: Array[Vector3i]) -> void:
	for ch in drag_root.get_children():
		ch.queue_free()
	var cap: int = mini(cells.size(), 90)
	for i in range(cap):
		var c: Vector3i = cells[i]
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _box_mesh
		m.material_override = _drag_mat
		m.scale = Vector3(0.96, 0.96, 0.96)
		m.position = Vector3(float(c.x) + 0.5, float(c.y) + 0.5, float(c.z) + 0.5)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		drag_root.add_child(m)

func rebuild_orders(colony: ColonyManager, slice_y: int) -> void:
	for ch in orders_root.get_children():
		ch.queue_free()

	for k in colony.dig_orders.keys():
		var c: Vector3i = k as Vector3i
		if c.y > slice_y:
			continue
		var m: MeshInstance3D = MeshInstance3D.new()
		m.mesh = _box_mesh
		m.material_override = _dig_mat
		m.scale = Vector3(0.98, 0.98, 0.98)
		m.position = Vector3(float(c.x) + 0.5, float(c.y) + 0.5, float(c.z) + 0.5)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orders_root.add_child(m)

	for k2 in colony.build_orders.keys():
		var c2: Vector3i = k2 as Vector3i
		if c2.y > slice_y:
			continue
		var m2: MeshInstance3D = MeshInstance3D.new()
		m2.mesh = _box_mesh
		m2.material_override = _build_mat
		m2.scale = Vector3(0.92, 0.92, 0.92)
		m2.position = Vector3(float(c2.x) + 0.5, float(c2.y) + 0.5, float(c2.z) + 0.5)
		m2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		orders_root.add_child(m2)

	rally_ring.visible = colony.rally_active and (colony.rally_cell.y <= slice_y + 1)
	if rally_ring.visible:
		rally_ring.position = Vector3(float(colony.rally_cell.x) + 0.5, float(colony.rally_cell.y) + 0.14, float(colony.rally_cell.z) + 0.5)

func tick(delta: float) -> void:
	_pulse += delta * 3.8
	if rally_ring.visible:
		var s: float = 0.85 + sin(_pulse) * 0.22
		rally_ring.scale = Vector3(s, 1.0, s)
