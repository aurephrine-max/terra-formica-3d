class_name VoxelChunk
extends Node3D

var chunk_coord: Vector2i = Vector2i.ZERO
var body_meshes: Array[MeshInstance3D] = []
var cap_meshes: Array[MeshInstance3D] = []
var border_mesh: MeshInstance3D

var voxels: PackedByteArray
var surface_heights: PackedInt32Array
var corner_y: PackedFloat32Array
var corner_y_ok: PackedByteArray
var is_generated: bool = false
var is_modified: bool = false

var is_built: bool = false
var is_dirty: bool = true
var dirty_layers_mask: int = 0
var is_active: bool = false
var last_used_msec: int = 0
var estimated_vram_bytes: int = 0
var layer_vram_bytes: PackedInt32Array
var mesh_gen_id: int = 0
var is_meshing_async: bool = false

func touch_lru() -> void:
	last_used_msec = Time.get_ticks_msec()

func unload_meshes() -> void:
	clear_meshes()

func set_layer_vram_bytes(y: int, body_tris: int, cap_tris: int) -> void:
	if y >= 0 and y < layer_vram_bytes.size():
		layer_vram_bytes[y] = (body_tris + cap_tris) * 92

func recalculate_vram_estimate() -> int:
	var total: int = 0
	for b in layer_vram_bytes:
		total += b
	estimated_vram_bytes = total
	return total

func init_data() -> void:
	var cs: int = GameConstants.CHUNK_SIZE
	var wy: int = GameConstants.WORLD_Y
	voxels = PackedByteArray()
	voxels.resize(cs * wy * cs)
	surface_heights = PackedInt32Array()
	surface_heights.resize(cs * cs)
	corner_y = PackedFloat32Array()
	corner_y.resize(cs * (wy + 1) * cs)
	corner_y_ok = PackedByteArray()
	corner_y_ok.resize(cs * (wy + 1) * cs)
	layer_vram_bytes = PackedInt32Array()
	layer_vram_bytes.resize(wy)
	is_generated = false
	is_modified = false

func clear_meshes() -> void:
	for bm in body_meshes:
		if is_instance_valid(bm):
			bm.mesh = null
	for cm in cap_meshes:
		if is_instance_valid(cm):
			cm.mesh = null
	for i in range(layer_vram_bytes.size()):
		layer_vram_bytes[i] = 0
	is_built = false
	is_dirty = true
	dirty_layers_mask = (1 << GameConstants.WORLD_Y) - 1
	estimated_vram_bytes = 0
	mesh_gen_id += 1

func mark_layers_dirty(y_min: int, y_max: int) -> void:
	is_dirty = true
	mesh_gen_id += 1
	var lo: int = clampi(y_min, 0, GameConstants.WORLD_Y - 1)
	var hi: int = clampi(y_max, 0, GameConstants.WORLD_Y - 1)
	for y in range(lo, hi + 1):
		dirty_layers_mask |= (1 << y)

func mark_all_layers_dirty() -> void:
	is_dirty = true
	mesh_gen_id += 1
	dirty_layers_mask = (1 << GameConstants.WORLD_Y) - 1

func setup(coord: Vector2i, terrain_mat: Material, cap_mat: Material, border_mat: Material) -> void:
	chunk_coord = coord
	var cs: int = GameConstants.CHUNK_SIZE
	name = "Chunk_%d_%d" % [coord.x, coord.y]
	position = Vector3(float(coord.x * cs), 0.0, float(coord.y * cs))

	body_meshes.clear()
	cap_meshes.clear()
	for y in range(GameConstants.WORLD_Y):
		var bm: MeshInstance3D = MeshInstance3D.new()
		bm.name = "Body_Y%d" % y
		bm.material_override = terrain_mat
		bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		bm.visible = false
		add_child(bm)
		body_meshes.append(bm)

		var cm: MeshInstance3D = MeshInstance3D.new()
		cm.name = "Cap_Y%d" % y
		cm.material_override = cap_mat
		cm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cm.visible = false
		add_child(cm)
		cap_meshes.append(cm)

	# Optional chunk boundary debug wireframe (toggled via F3 or HUD Grid button)
	border_mesh = MeshInstance3D.new()
	border_mesh.name = "ChunkBorder"
	border_mesh.material_override = border_mat
	border_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	border_mesh.visible = false
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var s: float = float(cs)
	var y_top: float = 0.08
	var corners: Array[Vector3] = [
		Vector3(0.0, y_top, 0.0),
		Vector3(s, y_top, 0.0),
		Vector3(s, y_top, s),
		Vector3(0.0, y_top, s),
	]
	for i in range(4):
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		st.add_vertex(a)
		st.add_vertex(b)
		# Vertical corner posts down 10 units
		st.add_vertex(Vector3(a.x, -4.0, a.z))
		st.add_vertex(Vector3(a.x, 4.0, a.z))
	border_mesh.mesh = st.commit()
	add_child(border_mesh)

func apply_visibility(active: bool, slice_y: int, show_borders: bool) -> void:
	is_active = active
	visible = active
	if not active:
		if is_instance_valid(border_mesh):
			border_mesh.visible = false
		return

	var wy: int = GameConstants.WORLD_Y
	for y in range(wy):
		var bm: MeshInstance3D = body_meshes[y]
		var cm: MeshInstance3D = cap_meshes[y]
		bm.visible = (y <= slice_y)
		if bm.visible:
			var cast_sh: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if slice_y >= GameConstants.SURFACE_Y + 1 and y < GameConstants.SURFACE_Y - 1:
				cast_sh = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bm.cast_shadow = cast_sh as GeometryInstance3D.ShadowCastingSetting
		cm.visible = (y == slice_y and slice_y < wy - 1)

	if is_instance_valid(border_mesh):
		border_mesh.visible = show_borders
		border_mesh.position.y = float(slice_y) + 0.06 if slice_y < wy - 1 else float(GameConstants.SURFACE_Y + 1) + 0.06

func get_vertex_count() -> int:
	var total: int = 0
	for bm in body_meshes:
		if bm.mesh != null and bm.mesh.get_surface_count() > 0:
			var arrays: Array = bm.mesh.surface_get_arrays(0)
			if arrays.size() > Mesh.ARRAY_VERTEX:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total

func get_triangle_count() -> int:
	var total: int = 0
	for bm in body_meshes:
		if bm.mesh != null and bm.mesh.get_surface_count() > 0:
			var arrays: Array = bm.mesh.surface_get_arrays(0)
			if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] != null:
				total += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			elif arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] != null:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total
