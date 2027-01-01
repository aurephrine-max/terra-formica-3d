class_name VoxelWorld
extends Node3D

signal voxel_changed(cell: Vector3i, old_type: int, new_type: int)
signal slice_changed(slice_y: int)
signal chunk_stats_changed(active_count: int, built_count: int, total_count: int)

const WX: int = GameConstants.WORLD_X
const WY: int = GameConstants.WORLD_Y
const WZ: int = GameConstants.WORLD_Z
const CS: int = GameConstants.CHUNK_SIZE
const CX_COUNT: int = GameConstants.CHUNKS_X
const CZ_COUNT: int = GameConstants.CHUNKS_Z

var voxels: PackedByteArray
var world_seed: int = 4219
var terrain_version: int = 0
var current_slice_y: int = WY - 1
var surface_heights: PackedInt32Array

# Flat O(1) corner Y cache sized (WX+1)*(WY+1)*(WZ+1) for zero-allocation floor queries
var _corner_y_cache: PackedFloat32Array
var _corner_y_valid: PackedByteArray
const CWX: int = WX + 1
const CWY: int = WY + 1
const CWZ: int = WZ + 1

var render_distance: int = GameConstants.DEFAULT_RENDER_DISTANCE
var show_chunk_borders: bool = false

var terrain_material: StandardMaterial3D
var cap_material: StandardMaterial3D
var border_material: StandardMaterial3D

var chunks: Array[VoxelChunk] = []
var active_chunk_map: Dictionary = {} # Vector2i -> bool
var _active_chunk_flags: PackedByteArray # Flat 64-byte fast lookup for entity culling
var _last_cam_chunk: Vector2i = Vector2i(-999, -999)
var _last_active_count: int = -1
var _last_built_count: int = -1

# Corner cache for watertight faceted polygon-voxel displacement
var _corner_cache: Dictionary = {}

func _init() -> void:
	_setup_materials()
	voxels = PackedByteArray()
	voxels.resize(WX * WY * WZ)
	surface_heights = PackedInt32Array()
	surface_heights.resize(WX * WZ)
	_corner_y_cache = PackedFloat32Array()
	_corner_y_cache.resize(CWX * CWY * CWZ)
	_corner_y_valid = PackedByteArray()
	_corner_y_valid.resize(CWX * CWY * CWZ)
	_active_chunk_flags = PackedByteArray()
	_active_chunk_flags.resize(CX_COUNT * CZ_COUNT)

func _setup_materials() -> void:
	var fnl: FastNoiseLite = FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = 0.09
	fnl.fractal_octaves = 3
	var n_img: Image = fnl.get_seamless_image(128, 128)
	n_img.bump_map_to_normal_map(2.2)
	var terrain_normal_tex: ImageTexture = ImageTexture.create_from_image(n_img)

	terrain_material = StandardMaterial3D.new()
	terrain_material.vertex_color_use_as_albedo = true
	terrain_material.roughness = 0.84
	terrain_material.metallic = 0.05
	terrain_material.normal_enabled = true
	terrain_material.normal_texture = terrain_normal_tex
	terrain_material.normal_scale = 0.65
	terrain_material.uv1_triplanar = true
	terrain_material.uv1_scale = Vector3(0.55, 0.55, 0.55)
	terrain_material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL

	cap_material = StandardMaterial3D.new()
	cap_material.vertex_color_use_as_albedo = true
	cap_material.roughness = 0.94
	cap_material.metallic = 0.0
	cap_material.normal_enabled = true
	cap_material.normal_texture = terrain_normal_tex
	cap_material.normal_scale = 0.45
	cap_material.uv1_triplanar = true
	cap_material.uv1_scale = Vector3(0.55, 0.55, 0.55)
	cap_material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL

	border_material = StandardMaterial3D.new()
	border_material.albedo_color = Color(0.98, 0.82, 0.28, 0.78)
	border_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	border_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

func _idx(x: int, y: int, z: int) -> int:
	return x + z * WX + y * WX * WZ

func _cidx(cx: int, cz: int) -> int:
	return cx + cz * CX_COUNT

func get_chunk_at(cx: int, cz: int) -> VoxelChunk:
	if cx < 0 or cx >= CX_COUNT or cz < 0 or cz >= CZ_COUNT:
		return null
	var ci: int = _cidx(cx, cz)
	if ci >= 0 and ci < chunks.size():
		return chunks[ci]
	return null

func world_to_chunk(pos: Vector3) -> Vector2i:
	var cx: int = clampi(int(floorf(pos.x / float(CS))), 0, CX_COUNT - 1)
	var cz: int = clampi(int(floorf(pos.z / float(CS))), 0, CZ_COUNT - 1)
	return Vector2i(cx, cz)

func is_chunk_active(cx: int, cz: int) -> bool:
	return bool(active_chunk_map.get(Vector2i(cx, cz), false))

func is_world_pos_in_active_chunk(pos: Vector3) -> bool:
	var cx: int = clampi(int(floorf(pos.x * 0.125)), 0, CX_COUNT - 1)
	var cz: int = clampi(int(floorf(pos.z * 0.125)), 0, CZ_COUNT - 1)
	return _active_chunk_flags[cx + cz * CX_COUNT] != 0

func is_cell_in_active_chunk(cell: Vector3i) -> bool:
	var cx: int = clampi(cell.x >> 3, 0, CX_COUNT - 1)
	var cz: int = clampi(cell.z >> 3, 0, CZ_COUNT - 1)
	return _active_chunk_flags[cx + cz * CX_COUNT] != 0

func get_voxel(x: int, y: int, z: int) -> int:
	if x < 0 or x >= WX or y < 0 or y >= WY or z < 0 or z >= WZ:
		return GameConstants.VoxelType.AIR
	return int(voxels[_idx(x, y, z)])

func get_voxel_v(c: Vector3i) -> int:
	return get_voxel(c.x, c.y, c.z)

func is_solid(x: int, y: int, z: int) -> bool:
	if x < 0 or x >= WX or y < 0 or y >= WY or z < 0 or z >= WZ:
		return false
	return GameConstants.is_voxel_solid(int(voxels[_idx(x, y, z)]))

func is_solid_v(c: Vector3i) -> bool:
	return is_solid(c.x, c.y, c.z)

func is_ramp(x: int, y: int, z: int) -> bool:
	if x < 0 or x >= WX or y < 0 or y >= WY or z < 0 or z >= WZ:
		return false
	return int(voxels[_idx(x, y, z)]) == GameConstants.VoxelType.BUILT_RAMP

func get_surface_y(x: int, z: int) -> int:
	var cx: int = clampi(x, 0, WX - 1)
	var cz: int = clampi(z, 0, WZ - 1)
	return int(surface_heights[cx + cz * WX])

func _recalc_surface_height(x: int, z: int) -> void:
	var sy: int = 0
	for y in range(WY - 1, -1, -1):
		if is_solid(x, y, z):
			sy = y
			break
	surface_heights[x + z * WX] = sy

func _hash3(x: int, y: int, z: int) -> float:
	var n: int = x * 374761393 + y * 668265263 + z * 2147483647 + world_seed * 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0

func _is_built_type(vtype: int) -> bool:
	return vtype == GameConstants.VoxelType.BUILT_CLAY \
		or vtype == GameConstants.VoxelType.BUILT_STONE \
		or vtype == GameConstants.VoxelType.BUILT_RESIN \
		or vtype == GameConstants.VoxelType.BUILT_RAMP

func _c_idx(gx: int, gy: int, gz: int) -> int:
	return gx + gz * CWX + gy * CWX * CWZ

func _clear_corner_cache_near(x: int, y: int, z: int) -> void:
	var x0: int = maxi(0, x - 1)
	var x1: int = mini(WX, x + 2)
	var y0: int = maxi(0, y - 1)
	var y1: int = mini(WY, y + 2)
	var z0: int = maxi(0, z - 1)
	var z1: int = mini(WZ, z + 2)
	for dx in range(x0, x1 + 1):
		for dy in range(y0, y1 + 1):
			for dz in range(z0, z1 + 1):
				_corner_cache.erase(Vector3i(dx, dy, dz))
				_corner_y_valid[_c_idx(dx, dy, dz)] = 0

func _corner_y_fast(gx: int, gy: int, gz: int) -> float:
	var ci: int = _c_idx(gx, gy, gz)
	if _corner_y_valid[ci] != 0:
		return _corner_y_cache[ci]
	var py: float = corner_pos(gx, gy, gz).y
	_corner_y_cache[ci] = py
	_corner_y_valid[ci] = 1
	return py

func _is_flat_topsoil_corner(gx: int, gy: int, gz: int) -> bool:
	if gy < GameConstants.SURFACE_Y or gy >= WY:
		return false
	for dx in range(-1, 1):
		for dz in range(-1, 1):
			var cx: int = gx + dx
			var cz: int = gz + dz
			if cx < 0 or cx >= WX or cz < 0 or cz >= WZ:
				return false
			if get_voxel(cx, gy - 1, cz) != GameConstants.VoxelType.TOPSOIL:
				return false
			if is_solid(cx, gy, cz):
				return false
	return true

func corner_pos(gx: int, gy: int, gz: int) -> Vector3:
	var key: Vector3i = Vector3i(gx, gy, gz)
	if _corner_cache.has(key):
		return _corner_cache[key] as Vector3

	var on_edge_xz: bool = (gx <= 0 or gx >= WX or gz <= 0 or gz >= WZ)
	var on_edge_y: bool = (gy <= 0 or gy >= WY)

	var flat_top: bool = _is_flat_topsoil_corner(gx, gy, gz)
	var near_built: bool = false
	if not flat_top:
		for dx in range(-1, 1):
			for dy in range(-1, 1):
				for dz in range(-1, 1):
					var t: int = get_voxel(gx + dx, gy + dy, gz + dz)
					if _is_built_type(t):
						near_built = true
						break
				if near_built:
					break
			if near_built:
				break

	var jxz: float = 0.0 if flat_top else (0.03 if near_built else 0.19)
	var jy: float = 0.0 if flat_top else (0.025 if near_built else 0.075)
	if on_edge_xz:
		jxz = 0.0
	if on_edge_y or gy == 1:
		jy = 0.0

	var ox: float = (_hash3(gx, gy, gz) * 2.0 - 1.0) * jxz
	var oy: float = (_hash3(gx + 19, gy + 7, gz + 31) * 2.0 - 1.0) * jy
	var oz: float = (_hash3(gx + 53, gy + 11, gz + 17) * 2.0 - 1.0) * jxz

	var p: Vector3 = Vector3(float(gx) + ox, float(gy) + oy, float(gz) + oz)
	_corner_cache[key] = p
	var ci: int = _c_idx(gx, gy, gz)
	_corner_y_cache[ci] = p.y
	_corner_y_valid[ci] = 1
	return p

# Exact bilinear floor height matching the displaced polygon-voxel top quad (flat O(1) float reads!)
func get_exact_floor_y(wx: float, wz: float, ref_y: int) -> float:
	var ix: int = clampi(int(floorf(wx)), 0, WX - 1)
	var iz: int = clampi(int(floorf(wz)), 0, WZ - 1)
	var start_y: int = clampi(ref_y, 0, WY - 1)

	for y in range(start_y, -1, -1):
		var vt: int = int(voxels[ix + iz * WX + y * WX * WZ])
		if vt == GameConstants.VoxelType.BUILT_RAMP:
			return float(y) + 0.52
		if vt != GameConstants.VoxelType.AIR and not is_solid(ix, y + 1, iz):
			var fx: float = clampf(wx - float(ix), 0.0, 1.0)
			var fz: float = clampf(wz - float(iz), 0.0, 1.0)
			var y00: float = _corner_y_fast(ix, y + 1, iz)
			var y10: float = _corner_y_fast(ix + 1, y + 1, iz)
			var y11: float = _corner_y_fast(ix + 1, y + 1, iz + 1)
			var y01: float = _corner_y_fast(ix, y + 1, iz + 1)
			var top_z0: float = lerpf(y00, y10, fx)
			var top_z1: float = lerpf(y01, y11, fx)
			return lerpf(top_z0, top_z1, fz)

	return 1.0

func _ensure_chunk_nodes() -> void:
	if chunks.size() == CX_COUNT * CZ_COUNT:
		return
	for ch in chunks:
		if is_instance_valid(ch):
			ch.queue_free()
	chunks.clear()

	for cz in range(CZ_COUNT):
		for cx in range(CX_COUNT):
			var chunk: VoxelChunk = VoxelChunk.new()
			chunk.setup(Vector2i(cx, cz), terrain_material, cap_material, border_material)
			add_child(chunk)
			chunks.append(chunk)

func generate_world(p_seed: int = 4219) -> void:
	world_seed = p_seed
	terrain_version += 1
	_corner_cache.clear()
	_corner_y_valid.fill(0)
	_ensure_chunk_nodes()
	_last_cam_chunk = Vector2i(-999, -999)
	_last_active_count = -1
	_last_built_count = -1

	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS

	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = world_seed
	noise.frequency = 0.065
	noise.fractal_octaves = 3

	var ore_noise: FastNoiseLite = FastNoiseLite.new()
	ore_noise.seed = world_seed + 911
	ore_noise.frequency = 0.20

	var clay_noise: FastNoiseLite = FastNoiseLite.new()
	clay_noise.seed = world_seed + 377
	clay_noise.frequency = 0.14

	# 1. Fill strata terrain
	for x in range(WX):
		for z in range(WZ):
			var d_center: float = Vector2(float(x) - float(q.x), float(z) - float(q.z)).length()
			var n: float = noise.get_noise_2d(float(x), float(z))
			var top_y: int = GameConstants.SURFACE_Y

			if d_center > 12.5:
				if n > 0.34:
					top_y = GameConstants.SURFACE_Y + 1
				elif n < -0.42 and d_center > 16.0:
					top_y = GameConstants.SURFACE_Y - 1

			# Raised low-poly anthill mound rim around entrance (ent.x, 9, ent.z+1)
			var d_mound: float = Vector2(float(x) - float(ent.x), float(z) - float(ent.z + 1)).length()
			if d_mound >= 1.6 and d_mound <= 3.9:
				top_y = GameConstants.SURFACE_Y + 1

			# Outer forest ridge border
			if x <= 1 or x >= WX - 2 or z <= 1 or z >= WZ - 2:
				if n > -0.15:
					top_y = GameConstants.SURFACE_Y + 1

			top_y = clampi(top_y, 6, WY - 2)

			for y in range(WY):
				var vtype: int = GameConstants.VoxelType.AIR
				if y == 0:
					vtype = GameConstants.VoxelType.BEDROCK
				elif y <= top_y:
					if y == top_y:
						vtype = GameConstants.VoxelType.TOPSOIL
					elif y <= 2:
						if ore_noise.get_noise_3d(float(x), float(y), float(z)) > 0.34:
							vtype = GameConstants.VoxelType.ORE_RESIN
						else:
							vtype = GameConstants.VoxelType.STONE
					elif y == 3:
						var ov: float = ore_noise.get_noise_3d(float(x), float(y), float(z))
						if ov > 0.38:
							vtype = GameConstants.VoxelType.ORE_RESIN
						elif clay_noise.get_noise_3d(float(x), float(y), float(z)) > 0.05:
							vtype = GameConstants.VoxelType.STONE
						else:
							vtype = GameConstants.VoxelType.CLAY
					elif y <= 5:
						var cv: float = clay_noise.get_noise_3d(float(x), float(y), float(z))
						var ov2: float = ore_noise.get_noise_3d(float(x), float(y), float(z))
						if ov2 > 0.42:
							vtype = GameConstants.VoxelType.ORE_RESIN
						elif cv > 0.16:
							vtype = GameConstants.VoxelType.CLAY
						elif cv < -0.34 and y <= 4:
							vtype = GameConstants.VoxelType.STONE
						else:
							vtype = GameConstants.VoxelType.DIRT
					else:
						vtype = GameConstants.VoxelType.DIRT
				voxels[_idx(x, y, z)] = vtype

	# 2. Carve guaranteed connected Starter Nest centered at QUEEN_POS
	_carve_box(q.x - 2, q.x + 2, q.y, q.y + 1, q.z - 2, q.z + 2)
	for x in range(q.x - 2, q.x + 3):
		for z in range(q.z - 2, q.z + 3):
			voxels[_idx(x, q.y - 1, z)] = GameConstants.VoxelType.CLAY

	# West Starter Alcove
	_carve_box(q.x - 6, q.x - 4, q.y, q.y + 1, q.z - 1, q.z + 1)
	for x in range(q.x - 6, q.x - 3):
		for z in range(q.z - 1, q.z + 2):
			voxels[_idx(x, q.y - 1, z)] = GameConstants.VoxelType.DIRT
	_carve_box(q.x - 3, q.x - 3, q.y, q.y + 1, q.z, q.z)

	# East Starter Alcove
	_carve_box(q.x + 4, q.x + 6, q.y, q.y + 1, q.z - 1, q.z + 1)
	for x in range(q.x + 4, q.x + 7):
		for z in range(q.z - 1, q.z + 2):
			voxels[_idx(x, q.y - 1, z)] = GameConstants.VoxelType.DIRT
	_carve_box(q.x + 3, q.x + 3, q.y, q.y + 1, q.z, q.z)

	# Rich amber resin pocket nearby south of Queen Chamber
	voxels[_idx(q.x - 1, q.y, q.z + 4)] = GameConstants.VoxelType.ORE_RESIN
	voxels[_idx(q.x, q.y, q.z + 4)] = GameConstants.VoxelType.ORE_RESIN
	voxels[_idx(q.x + 1, q.y, q.z + 4)] = GameConstants.VoxelType.ORE_RESIN

	# Accessible starter Stone veins flanking West & East alcoves on the nest layer (Y=5)
	for sz in range(q.z - 1, q.z + 2):
		voxels[_idx(q.x - 7, q.y, sz)] = GameConstants.VoxelType.STONE
		voxels[_idx(q.x + 7, q.y, sz)] = GameConstants.VoxelType.STONE

	# 3. Guaranteed walkable 1-step staircase tunnel North to surface entrance
	var stairs: Array[Vector3i] = [
		Vector3i(q.x, 5, q.z - 2),
		Vector3i(q.x, 5, q.z - 3),
		Vector3i(q.x, 6, q.z - 4),
		Vector3i(q.x, 7, q.z - 5),
		Vector3i(q.x, 8, q.z - 6),
		Vector3i(ent.x, ent.y, ent.z),
	]
	for st in stairs:
		_set_raw(st.x, st.y, st.z, GameConstants.VoxelType.AIR)
		_set_raw(st.x, st.y + 1, st.z, GameConstants.VoxelType.AIR)
		if st.y + 2 < WY:
			_set_raw(st.x, st.y + 2, st.z, GameConstants.VoxelType.AIR)
		if st.y - 1 >= 1 and not is_solid(st.x, st.y - 1, st.z):
			_set_raw(st.x, st.y - 1, st.z, GameConstants.VoxelType.DIRT)

	# Flatten landing tile at surface entrance
	_set_raw(ent.x, 8, ent.z, GameConstants.VoxelType.TOPSOIL)
	_set_raw(ent.x, 9, ent.z, GameConstants.VoxelType.AIR)
	_set_raw(ent.x, 10, ent.z, GameConstants.VoxelType.AIR)
	for dx in range(-1, 2):
		_set_raw(ent.x + dx, 8, ent.z - 1, GameConstants.VoxelType.TOPSOIL)
		_set_raw(ent.x + dx, 9, ent.z - 1, GameConstants.VoxelType.AIR)

	# Entrance clay collar
	_set_raw(ent.x, 9, ent.z + 1, GameConstants.VoxelType.AIR)
	_set_raw(ent.x, 10, ent.z + 1, GameConstants.VoxelType.AIR)
	_set_raw(ent.x - 1, 9, ent.z + 1, GameConstants.VoxelType.CLAY)
	_set_raw(ent.x + 1, 9, ent.z + 1, GameConstants.VoxelType.CLAY)
	_set_raw(ent.x, 9, ent.z + 2, GameConstants.VoxelType.CLAY)

	# Solid clay support steps beneath staircase
	_set_raw(q.x, 4, q.z - 3, GameConstants.VoxelType.CLAY)
	_set_raw(q.x, 5, q.z - 4, GameConstants.VoxelType.CLAY)
	_set_raw(q.x, 6, q.z - 5, GameConstants.VoxelType.CLAY)
	_set_raw(q.x, 7, q.z - 6, GameConstants.VoxelType.CLAY)

	for x in range(ent.x - 3, ent.x + 4):
		for z in range(ent.z - 2, ent.z + 1):
			for y in range(GameConstants.SURFACE_Y + 1, WY):
				_set_raw(x, y, z, GameConstants.VoxelType.AIR)

	for x in range(WX):
		for z in range(WZ):
			_recalc_surface_height(x, z)

	# Mark all 64 chunks dirty/unbuilt; stream only active chunks around Queen initially
	for ch in chunks:
		ch.is_built = false
		ch.mark_all_layers_dirty()
		ch.apply_visibility(false, current_slice_y, show_chunk_borders)

	current_slice_y = WY - 1
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

func load_voxel_data(p_seed: int, raw_voxels: PackedByteArray, slice_y: int) -> void:
	world_seed = p_seed
	terrain_version += 1
	_corner_cache.clear()
	_corner_y_valid.fill(0)
	_ensure_chunk_nodes()
	_last_cam_chunk = Vector2i(-999, -999)
	_last_active_count = -1
	_last_built_count = -1
	if raw_voxels.size() == voxels.size():
		voxels = raw_voxels.duplicate()
	for x in range(WX):
		for z in range(WZ):
			_recalc_surface_height(x, z)
	for ch in chunks:
		ch.is_built = false
		ch.mark_all_layers_dirty()
		ch.apply_visibility(false, current_slice_y, show_chunk_borders)
	current_slice_y = clampi(slice_y, 1, WY - 1)
	var q: Vector3i = GameConstants.QUEEN_POS
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

func _set_raw(x: int, y: int, z: int, vtype: int) -> void:
	if x < 0 or x >= WX or y < 0 or y >= WY or z < 0 or z >= WZ:
		return
	voxels[_idx(x, y, z)] = vtype

func _carve_box(x0: int, x1: int, y0: int, y1: int, z0: int, z1: int) -> void:
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			for z in range(z0, z1 + 1):
				_set_raw(x, y, z, GameConstants.VoxelType.AIR)

func set_voxel(cell: Vector3i, vtype: int) -> bool:
	if not GameConstants.in_bounds(cell):
		return false
	if cell.y == 0 and vtype != GameConstants.VoxelType.BEDROCK:
		return false
	var old_type: int = get_voxel_v(cell)
	if old_type == vtype:
		return false

	voxels[_idx(cell.x, cell.y, cell.z)] = vtype
	terrain_version += 1
	_clear_corner_cache_near(cell.x, cell.y, cell.z)
	_recalc_surface_height(cell.x, cell.z)

	var cx: int = cell.x / CS
	var cz: int = cell.z / CS
	var y_lo: int = cell.y - 1
	var y_hi: int = cell.y + 1
	_mark_layers_dirty(cx, cz, y_lo, y_hi)
	if cell.x % CS == 0 and cx > 0:
		_mark_layers_dirty(cx - 1, cz, y_lo, y_hi)
	if cell.x % CS == CS - 1 and cx < CX_COUNT - 1:
		_mark_layers_dirty(cx + 1, cz, y_lo, y_hi)
	if cell.z % CS == 0 and cz > 0:
		_mark_layers_dirty(cx, cz - 1, y_lo, y_hi)
	if cell.z % CS == CS - 1 and cz < CZ_COUNT - 1:
		_mark_layers_dirty(cx, cz + 1, y_lo, y_hi)

	voxel_changed.emit(cell, old_type, vtype)
	return true

func _mark_layers_dirty(cx: int, cz: int, y_min: int, y_max: int) -> void:
	var ch: VoxelChunk = get_chunk_at(cx, cz)
	if ch == null:
		return
	ch.mark_layers_dirty(y_min, y_max)

func set_render_distance(dist: int) -> void:
	render_distance = clampi(dist, GameConstants.MIN_RENDER_DISTANCE, GameConstants.MAX_RENDER_DISTANCE)
	_last_cam_chunk = Vector2i(-999, -999)

func set_show_chunk_borders(show: bool) -> void:
	show_chunk_borders = show
	for ch in chunks:
		ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)

# True camera-driven chunk streaming: activates chunks within render_distance, hides outside, meshes nearest-first up to build_budget
func update_chunk_streaming(focus_pos: Vector3, build_budget: int = 4) -> bool:
	var cam_chunk: Vector2i = world_to_chunk(focus_pos)
	var changed: bool = false

	if cam_chunk != _last_cam_chunk:
		_last_cam_chunk = cam_chunk
		active_chunk_map.clear()
		for cz in range(CZ_COUNT):
			for cx in range(CX_COUNT):
				var in_range: bool = maxi(absi(cx - cam_chunk.x), absi(cz - cam_chunk.y)) <= render_distance
				var ch: VoxelChunk = get_chunk_at(cx, cz)
				if ch != null:
					active_chunk_map[Vector2i(cx, cz)] = in_range
					_active_chunk_flags[cx + cz * CX_COUNT] = 1 if in_range else 0
					if ch.is_active != in_range:
						ch.apply_visibility(in_range, current_slice_y, show_chunk_borders)
						changed = true

	# Gather active chunks that still need meshing
	var pending: Array[Dictionary] = []
	var active_count: int = 0
	var built_count: int = 0
	for ch in chunks:
		if ch.is_built:
			built_count += 1
		if ch.is_active:
			active_count += 1
			if ch.is_dirty or not ch.is_built:
				var dx: int = ch.chunk_coord.x - cam_chunk.x
				var dz: int = ch.chunk_coord.y - cam_chunk.y
				pending.append({"chunk": ch, "dist2": dx * dx + dz * dz})

	if not pending.is_empty():
		# Prioritize already-built dirty chunks (live dig/build edits) ahead of unbuilt distant chunks
		pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ca: VoxelChunk = a["chunk"] as VoxelChunk
			var cb: VoxelChunk = b["chunk"] as VoxelChunk
			if ca.is_built != cb.is_built:
				return ca.is_built
			return int(a["dist2"]) < int(b["dist2"])
		)
		var to_build: int = mini(build_budget, pending.size())
		for i in range(to_build):
			var c_obj: VoxelChunk = pending[i]["chunk"] as VoxelChunk
			var was_built: bool = c_obj.is_built
			rebuild_chunk(c_obj.chunk_coord.x, c_obj.chunk_coord.y)
			if not was_built:
				built_count += 1
			changed = true

	if active_count != _last_active_count or built_count != _last_built_count:
		_last_active_count = active_count
		_last_built_count = built_count
		chunk_stats_changed.emit(active_count, built_count, chunks.size())

	return changed

func get_chunk_stats() -> Dictionary:
	var active_c: int = 0
	var built_c: int = 0
	for ch in chunks:
		if ch.is_active:
			active_c += 1
		if ch.is_built:
			built_c += 1
	return {
		"active": active_c,
		"built": built_c,
		"total": chunks.size(),
		"render_distance": render_distance,
	}

func _voxel_color(vtype: int, x: int, y: int, z: int, face_dir: Vector3i) -> Color:
	var h: float = _hash3(x * 3, y * 5, z * 7) * 0.10 - 0.05
	var base: Color
	match vtype:
		GameConstants.VoxelType.BEDROCK:
			base = Color(0.18, 0.17, 0.20)
		GameConstants.VoxelType.TOPSOIL:
			if face_dir == Vector3i(0, 1, 0):
				var meadow_shift: float = _hash3(x, z, 99) * 0.14
				base = Color(0.24 + meadow_shift * 0.55, 0.54 + meadow_shift * 0.55, 0.18 + meadow_shift * 0.22)
			else:
				base = Color(0.40, 0.26, 0.15)
		GameConstants.VoxelType.DIRT:
			base = Color(0.46, 0.30, 0.18)
		GameConstants.VoxelType.CLAY:
			base = Color(0.68, 0.33, 0.19)
		GameConstants.VoxelType.STONE:
			base = Color(0.45, 0.48, 0.54)
		GameConstants.VoxelType.ORE_RESIN:
			base = Color(0.94, 0.56, 0.12)
		GameConstants.VoxelType.BUILT_CLAY:
			base = Color(0.76, 0.47, 0.27)
		GameConstants.VoxelType.BUILT_STONE:
			base = Color(0.62, 0.64, 0.69)
		GameConstants.VoxelType.BUILT_RESIN:
			base = Color(0.95, 0.63, 0.18)
		GameConstants.VoxelType.BUILT_RAMP:
			base = Color(0.79, 0.57, 0.36)
		_:
			base = Color(0.5, 0.5, 0.5)

	var shade: float = 1.0
	if face_dir == Vector3i(0, 1, 0):
		shade = 1.05
	elif face_dir == Vector3i(0, -1, 0):
		shade = 0.65
	elif face_dir.x != 0:
		shade = 0.90
	else:
		shade = 0.84

	return Color(
		clampf((base.r + h) * shade, 0.02, 1.0),
		clampf((base.g + h) * shade, 0.02, 1.0),
		clampf((base.b + h) * shade, 0.02, 1.0),
		1.0
	)

func _cap_color(vtype: int) -> Color:
	var c: Color = (GameConstants.VOXEL_INFO.get(vtype, {}) as Dictionary).get("color", Color(0.28, 0.20, 0.14))
	return Color(c.r * 0.42, c.g * 0.40, c.b * 0.38, 1.0)

func _ao_factor(side1: bool, side2: bool, corner: bool) -> float:
	if side1 and side2:
		return 0.58
	var occ: int = (1 if side1 else 0) + (1 if side2 else 0) + (1 if corner else 0)
	if occ == 2:
		return 0.74
	if occ == 1:
		return 0.87
	return 1.0

func _add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, c0: Color, c1: Color, c2: Color, c3: Color) -> void:
	var n1: Vector3 = (v2 - v0).cross(v1 - v0).normalized()
	st.set_normal(n1)
	st.set_color(c0)
	st.add_vertex(v0)
	st.set_normal(n1)
	st.set_color(c1)
	st.add_vertex(v1)
	st.set_normal(n1)
	st.set_color(c2)
	st.add_vertex(v2)

	var n2: Vector3 = (v3 - v0).cross(v2 - v0).normalized()
	st.set_normal(n2)
	st.set_color(c0)
	st.add_vertex(v0)
	st.set_normal(n2)
	st.set_color(c2)
	st.add_vertex(v2)
	st.set_normal(n2)
	st.set_color(c3)
	st.add_vertex(v3)

func _add_ramp_block(st: SurfaceTool, x: int, y: int, z: int, chunk_origin: Vector3) -> int:
	var h: float = 0.52
	var inset: float = 0.04
	var x0: float = float(x) + inset - chunk_origin.x
	var x1: float = float(x + 1) - inset - chunk_origin.x
	var z0: float = float(z) + inset - chunk_origin.z
	var z1: float = float(z + 1) - inset - chunk_origin.z
	var y0: float = float(y)
	var y1: float = float(y) + h

	var c000: Vector3 = Vector3(x0, y0, z0)
	var c100: Vector3 = Vector3(x1, y0, z0)
	var c101: Vector3 = Vector3(x1, y0, z1)
	var c001: Vector3 = Vector3(x0, y0, z1)
	var c010: Vector3 = Vector3(x0 + 0.05, y1, z0 + 0.05)
	var c110: Vector3 = Vector3(x1 - 0.05, y1, z0 + 0.05)
	var c111: Vector3 = Vector3(x1 - 0.05, y1, z1 - 0.05)
	var c011: Vector3 = Vector3(x0 + 0.05, y1, z1 - 0.05)

	var top_col: Color = _voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(0, 1, 0))
	var sx_col: Color = _voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(1, 0, 0))
	var sz_col: Color = _voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(0, 0, 1))

	_add_quad(st, c010, c110, c111, c011, top_col, top_col, top_col, top_col)
	_add_quad(st, c111, c110, c100, c101, sx_col, sx_col, sx_col.darkened(0.18), sx_col.darkened(0.18))
	_add_quad(st, c010, c011, c001, c000, sx_col, sx_col, sx_col.darkened(0.18), sx_col.darkened(0.18))
	_add_quad(st, c011, c111, c101, c001, sz_col, sz_col, sz_col.darkened(0.18), sz_col.darkened(0.18))
	_add_quad(st, c110, c010, c000, c100, sz_col, sz_col, sz_col.darkened(0.18), sz_col.darkened(0.18))
	return 10

func _ao_fast(nx: int, ny: int, nz: int, ux: int, uy: int, uz: int, vx: int, vy: int, vz: int) -> float:
	var s1: bool = is_solid(nx + ux, ny + uy, nz + uz)
	var s2: bool = is_solid(nx + vx, ny + vy, nz + vz)
	var cn: bool = is_solid(nx + ux + vx, ny + uy + vy, nz + uz + vz)
	return _ao_factor(s1, s2, cn)

func rebuild_chunk(cx: int, cz: int) -> void:
	var ch: VoxelChunk = get_chunk_at(cx, cz)
	if ch == null:
		return

	var mask: int = ((1 << WY) - 1) if (not ch.is_built or ch.dirty_layers_mask == 0) else ch.dirty_layers_mask
	var x_start: int = cx * CS
	var x_end: int = mini(x_start + CS, WX)
	var z_start: int = cz * CS
	var z_end: int = mini(z_start + CS, WZ)
	var origin: Vector3 = Vector3(float(x_start), 0.0, float(z_start))

	for y in range(WY):
		if (mask & (1 << y)) == 0:
			continue
		var st_body: SurfaceTool = SurfaceTool.new()
		st_body.begin(Mesh.PRIMITIVE_TRIANGLES)
		var body_tris: int = 0

		var st_cap: SurfaceTool = SurfaceTool.new()
		st_cap.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cap_tris: int = 0

		# Fast-path: if the entire 8x8 layer + 1-cell border is solid and capped above, emit ONE 2-tri cap quad (128 -> 2 tris!)
		var fully_solid_cap: bool = (y < WY - 1)
		if fully_solid_cap:
			for bx in range(x_start - 1, x_end + 1):
				for bz in range(z_start - 1, z_end + 1):
					if bx < 0 or bx >= WX or bz < 0 or bz >= WZ:
						fully_solid_cap = false
						break
					var bv: int = get_voxel(bx, y, bz)
					if bv == GameConstants.VoxelType.AIR or bv == GameConstants.VoxelType.BUILT_RAMP or not is_solid(bx, y + 1, bz):
						fully_solid_cap = false
						break
				if not fully_solid_cap:
					break
		if fully_solid_cap:
			var rep_v: int = get_voxel(x_start, y, z_start)
			var cc: Color = _cap_color(rep_v)
			var fy_top: float = float(y + 1)
			_add_quad(
				st_cap,
				Vector3(0.0, fy_top, 0.0),
				Vector3(float(x_end - x_start), fy_top, 0.0),
				Vector3(float(x_end - x_start), fy_top, float(z_end - z_start)),
				Vector3(0.0, fy_top, float(z_end - z_start)),
				cc, cc, cc, cc
			)
			ch.body_meshes[y].mesh = null
			ch.cap_meshes[y].mesh = st_cap.commit()
			continue

		# Greedy 2D merge for flat TOPSOIL plateau quads (100% watertight, cuts ~60% of world tris!)
		var merged_top: PackedByteArray = PackedByteArray()
		merged_top.resize(CS * CS)
		if y >= GameConstants.SURFACE_Y - 1:
			var eligible: PackedByteArray = PackedByteArray()
			eligible.resize(CS * CS)
			for lx in range(x_end - x_start):
				var wx_e: int = x_start + lx
				for lz in range(z_end - z_start):
					var wz_e: int = z_start + lz
					if get_voxel(wx_e, y, wz_e) != GameConstants.VoxelType.TOPSOIL or is_solid(wx_e, y + 1, wz_e):
						continue
					if not (_is_flat_topsoil_corner(wx_e, y + 1, wz_e) and _is_flat_topsoil_corner(wx_e + 1, y + 1, wz_e) and _is_flat_topsoil_corner(wx_e + 1, y + 1, wz_e + 1) and _is_flat_topsoil_corner(wx_e, y + 1, wz_e + 1)):
						continue
					if _ao_fast(wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, -1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, -1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, 1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, 1) < 0.99:
						continue
					eligible[lx + lz * CS] = 1
			var lw_max: int = x_end - x_start
			var lh_max: int = z_end - z_start
			for lz in range(lh_max):
				for lx in range(lw_max):
					var li: int = lx + lz * CS
					if eligible[li] == 0 or merged_top[li] != 0:
						continue
					var rw: int = 1
					while lx + rw < lw_max and eligible[(lx + rw) + lz * CS] != 0 and merged_top[(lx + rw) + lz * CS] == 0:
						rw += 1
					var rh: int = 1
					var can_grow: bool = true
					while lz + rh < lh_max and can_grow:
						for tx in range(lx, lx + rw):
							var ti: int = tx + (lz + rh) * CS
							if eligible[ti] == 0 or merged_top[ti] != 0:
								can_grow = false
								break
						if can_grow:
							rh += 1
					var cr: float = 0.0
					var cg: float = 0.0
					var cb: float = 0.0
					var cnt: int = 0
					for mz in range(lz, lz + rh):
						for mx in range(lx, lx + rw):
							merged_top[mx + mz * CS] = 1
							var tc: Color = _voxel_color(GameConstants.VoxelType.TOPSOIL, x_start + mx, y, z_start + mz, Vector3i(0, 1, 0))
							cr += tc.r; cg += tc.g; cb += tc.b; cnt += 1
					var avg_c: Color = Color(cr / float(cnt), cg / float(cnt), cb / float(cnt))
					var fy_g: float = float(y + 1)
					_add_quad(
						st_body,
						Vector3(float(lx), fy_g, float(lz)),
						Vector3(float(lx + rw), fy_g, float(lz)),
						Vector3(float(lx + rw), fy_g, float(lz + rh)),
						Vector3(float(lx), fy_g, float(lz + rh)),
						avg_c, avg_c, avg_c, avg_c
					)
					body_tris += 2

		# Greedy 2D merge for flat interior cutaway st_cap quads (cuts Y=7/8 cap tris massively!)
		var merged_cap: PackedByteArray = PackedByteArray()
		merged_cap.resize(CS * CS)
		if y < WY - 1:
			var cap_el: PackedByteArray = PackedByteArray()
			cap_el.resize(CS * CS)
			for lx in range(x_end - x_start):
				var wx_c: int = x_start + lx
				for lz in range(z_end - z_start):
					var wz_c: int = z_start + lz
					var vtc: int = get_voxel(wx_c, y, wz_c)
					if vtc == GameConstants.VoxelType.AIR or vtc == GameConstants.VoxelType.BUILT_RAMP or not is_solid(wx_c, y + 1, wz_c):
						continue
					# Only merge interior cap cells whose 3x3 neighborhood is solid & capped above (watertight!)
					var ok_c: bool = true
					for nx in range(wx_c - 1, wx_c + 2):
						for nz in range(wz_c - 1, wz_c + 2):
							if nx < 0 or nx >= WX or nz < 0 or nz >= WZ or not is_solid(nx, y, nz) or not is_solid(nx, y + 1, nz):
								ok_c = false
								break
						if not ok_c:
							break
					if ok_c:
						cap_el[lx + lz * CS] = 1
			var lw_c: int = x_end - x_start
			var lh_c: int = z_end - z_start
			for lz in range(lh_c):
				for lx in range(lw_c):
					var li: int = lx + lz * CS
					if cap_el[li] == 0 or merged_cap[li] != 0:
						continue
					var rep_vc: int = get_voxel(x_start + lx, y, z_start + lz)
					var rw_c: int = 1
					while lx + rw_c < lw_c and cap_el[(lx + rw_c) + lz * CS] != 0 and merged_cap[(lx + rw_c) + lz * CS] == 0 and get_voxel(x_start + lx + rw_c, y, z_start + lz) == rep_vc:
						rw_c += 1
					var rh_c: int = 1
					var can_gc: bool = true
					while lz + rh_c < lh_c and can_gc:
						for tx in range(lx, lx + rw_c):
							var ti: int = tx + (lz + rh_c) * CS
							if cap_el[ti] == 0 or merged_cap[ti] != 0 or get_voxel(x_start + tx, y, z_start + lz + rh_c) != rep_vc:
								can_gc = false
								break
						if can_gc:
							rh_c += 1
					for mz in range(lz, lz + rh_c):
						for mx in range(lx, lx + rw_c):
							merged_cap[mx + mz * CS] = 1
					var cc_g: Color = _cap_color(rep_vc)
					var fy_cg: float = float(y + 1)
					_add_quad(
						st_cap,
						Vector3(float(lx), fy_cg, float(lz)),
						Vector3(float(lx + rw_c), fy_cg, float(lz)),
						Vector3(float(lx + rw_c), fy_cg, float(lz + rh_c)),
						Vector3(float(lx), fy_cg, float(lz + rh_c)),
						cc_g, cc_g, cc_g, cc_g
					)
					cap_tris += 2

		for x in range(x_start, x_end):
			for z in range(z_start, z_end):
				var vtype: int = get_voxel(x, y, z)
				if vtype == GameConstants.VoxelType.AIR:
					continue

				if vtype == GameConstants.VoxelType.BUILT_RAMP:
					body_tris += _add_ramp_block(st_body, x, y, z, origin)
					continue

				# Chunk-local vertices for tight GPU frustum culling AABBs
				var c000: Vector3 = corner_pos(x, y, z) - origin
				var c100: Vector3 = corner_pos(x + 1, y, z) - origin
				var c101: Vector3 = corner_pos(x + 1, y, z + 1) - origin
				var c001: Vector3 = corner_pos(x, y, z + 1) - origin
				var c010: Vector3 = corner_pos(x, y + 1, z) - origin
				var c110: Vector3 = corner_pos(x + 1, y + 1, z) - origin
				var c111: Vector3 = corner_pos(x + 1, y + 1, z + 1) - origin
				var c011: Vector3 = corner_pos(x, y + 1, z + 1) - origin

				if not is_solid(x, y + 1, z):
					if merged_top[(x - x_start) + (z - z_start) * CS] == 0:
						var col: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 1, 0))
						var a0: float = _ao_fast(x, y + 1, z, -1, 0, 0, 0, 0, -1)
						var a1: float = _ao_fast(x, y + 1, z, 1, 0, 0, 0, 0, -1)
						var a2: float = _ao_fast(x, y + 1, z, 1, 0, 0, 0, 0, 1)
						var a3: float = _ao_fast(x, y + 1, z, -1, 0, 0, 0, 0, 1)
						_add_quad(st_body, c010, c110, c111, c011, col * a0, col * a1, col * a2, col * a3)
						body_tris += 2
				else:
					if merged_cap[(x - x_start) + (z - z_start) * CS] == 0:
						var cap_col: Color = _cap_color(vtype)
						_add_quad(st_cap, c010, c110, c111, c011, cap_col, cap_col, cap_col, cap_col)
						cap_tris += 2

				# Underside (0, -1, 0) faces skipped: top-down orbital camera never sees solid ceilings

				if not is_solid(x + 1, y, z):
					var col_px: Color = _voxel_color(vtype, x, y, z, Vector3i(1, 0, 0))
					var p0: float = _ao_fast(x + 1, y, z, 0, 1, 0, 0, 0, 1)
					var p1: float = _ao_fast(x + 1, y, z, 0, 1, 0, 0, 0, -1)
					var p2: float = _ao_fast(x + 1, y, z, 0, -1, 0, 0, 0, -1)
					var p3: float = _ao_fast(x + 1, y, z, 0, -1, 0, 0, 0, 1)
					_add_quad(st_body, c111, c110, c100, c101, col_px * p0, col_px * p1, col_px * p2, col_px * p3)
					body_tris += 2

				if not is_solid(x - 1, y, z):
					var col_nx: Color = _voxel_color(vtype, x, y, z, Vector3i(-1, 0, 0))
					var n0: float = _ao_fast(x - 1, y, z, 0, 1, 0, 0, 0, -1)
					var n1: float = _ao_fast(x - 1, y, z, 0, 1, 0, 0, 0, 1)
					var n2: float = _ao_fast(x - 1, y, z, 0, -1, 0, 0, 0, 1)
					var n3: float = _ao_fast(x - 1, y, z, 0, -1, 0, 0, 0, -1)
					_add_quad(st_body, c010, c011, c001, c000, col_nx * n0, col_nx * n1, col_nx * n2, col_nx * n3)
					body_tris += 2

				if not is_solid(x, y, z + 1):
					var col_pz: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 0, 1))
					var z0: float = _ao_fast(x, y, z + 1, -1, 0, 0, 0, 1, 0)
					var z1: float = _ao_fast(x, y, z + 1, 1, 0, 0, 0, 1, 0)
					var z2: float = _ao_fast(x, y, z + 1, 1, 0, 0, 0, -1, 0)
					var z3: float = _ao_fast(x, y, z + 1, -1, 0, 0, 0, -1, 0)
					_add_quad(st_body, c011, c111, c101, c001, col_pz * z0, col_pz * z1, col_pz * z2, col_pz * z3)
					body_tris += 2

				if not is_solid(x, y, z - 1):
					var col_nz: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 0, -1))
					var m0: float = _ao_fast(x, y, z - 1, 1, 0, 0, 0, 1, 0)
					var m1: float = _ao_fast(x, y, z - 1, -1, 0, 0, 0, 1, 0)
					var m2: float = _ao_fast(x, y, z - 1, -1, 0, 0, 0, -1, 0)
					var m3: float = _ao_fast(x, y, z - 1, 1, 0, 0, 0, -1, 0)
					_add_quad(st_body, c110, c010, c000, c100, col_nz * m0, col_nz * m1, col_nz * m2, col_nz * m3)
					body_tris += 2

		ch.body_meshes[y].mesh = st_body.commit() if body_tris > 0 else null
		ch.cap_meshes[y].mesh = st_cap.commit() if cap_tris > 0 else null

	ch.is_built = true
	ch.is_dirty = false
	ch.dirty_layers_mask = 0
	ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)

func set_slice_y(y: int) -> void:
	current_slice_y = clampi(y, 1, WY - 1)
	for ch in chunks:
		ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)
	slice_changed.emit(current_slice_y)

func get_total_vertex_count() -> int:
	var total: int = 0
	for ch in chunks:
		if ch.is_built:
			total += ch.get_vertex_count()
	return total

func get_total_triangle_count() -> int:
	return get_total_vertex_count() / 3

func raycast_voxels(origin: Vector3, dir: Vector3, max_dist: float = 180.0, slice_y: int = -1) -> Dictionary:
	var eff_slice: int = current_slice_y if slice_y < 0 else slice_y
	var d: Vector3 = dir.normalized()
	if d.length_squared() < 0.0001:
		return {"hit": false}

	var t_enter: float = 0.0
	var bmin: Vector3 = Vector3(0.0, 0.0, 0.0)
	var bmax: Vector3 = Vector3(float(WX), float(eff_slice + 1), float(WZ))
	var tmin: float = -INF
	var tmax: float = INF
	var enter_normal: Vector3i = Vector3i.ZERO

	for axis in range(3):
		var o_a: float = origin[axis]
		var d_a: float = d[axis]
		if absf(d_a) < 0.000001:
			if o_a < bmin[axis] or o_a > bmax[axis]:
				return {"hit": false}
		else:
			var t1: float = (bmin[axis] - o_a) / d_a
			var t2: float = (bmax[axis] - o_a) / d_a
			var n_sign: int = -1
			if t1 > t2:
				var tmp: float = t1
				t1 = t2
				t2 = tmp
				n_sign = 1
			if t1 > tmin:
				tmin = t1
				enter_normal = Vector3i.ZERO
				enter_normal[axis] = n_sign
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return {"hit": false}

	if tmax < 0.0 or tmin > max_dist:
		return {"hit": false}

	t_enter = maxf(0.0, tmin + 0.001)
	var p: Vector3 = origin + d * t_enter

	var ix: int = clampi(int(floorf(p.x)), 0, WX - 1)
	var iy: int = clampi(int(floorf(p.y)), 0, eff_slice)
	var iz: int = clampi(int(floorf(p.z)), 0, WZ - 1)

	var step_x: int = 1 if d.x >= 0.0 else -1
	var step_y: int = 1 if d.y >= 0.0 else -1
	var step_z: int = 1 if d.z >= 0.0 else -1

	var t_delta_x: float = absf(1.0 / d.x) if absf(d.x) > 0.000001 else INF
	var t_delta_y: float = absf(1.0 / d.y) if absf(d.y) > 0.000001 else INF
	var t_delta_z: float = absf(1.0 / d.z) if absf(d.z) > 0.000001 else INF

	var next_x: float = float(ix + (1 if step_x > 0 else 0))
	var next_y: float = float(iy + (1 if step_y > 0 else 0))
	var next_z: float = float(iz + (1 if step_z > 0 else 0))

	var t_max_x: float = t_enter + ((next_x - p.x) / d.x if absf(d.x) > 0.000001 else INF)
	var t_max_y: float = t_enter + ((next_y - p.y) / d.y if absf(d.y) > 0.000001 else INF)
	var t_max_z: float = t_enter + ((next_z - p.z) / d.z if absf(d.z) > 0.000001 else INF)

	var hit_normal: Vector3i = enter_normal
	var t_curr: float = t_enter

	for _i in range(340):
		if t_curr > max_dist:
			break
		if ix < 0 or ix >= WX or iy < 0 or iy > eff_slice or iz < 0 or iz >= WZ:
			break

		var vt: int = get_voxel(ix, iy, iz)
		if vt != GameConstants.VoxelType.AIR:
			return {
				"hit": true,
				"cell": Vector3i(ix, iy, iz),
				"normal": hit_normal,
				"pos": origin + d * t_curr,
				"voxel_type": vt,
			}

		if t_max_x < t_max_y and t_max_x < t_max_z:
			ix += step_x
			t_curr = t_max_x
			t_max_x += t_delta_x
			hit_normal = Vector3i(-step_x, 0, 0)
		elif t_max_y < t_max_z:
			iy += step_y
			t_curr = t_max_y
			t_max_y += t_delta_y
			hit_normal = Vector3i(0, -step_y, 0)
		else:
			iz += step_z
			t_curr = t_max_z
			t_max_z += t_delta_z
			hit_normal = Vector3i(0, 0, -step_z)

	return {"hit": false}

func get_walkable_surface_cell(x: int, z: int) -> Vector3i:
	var sy: int = get_surface_y(x, z)
	return Vector3i(clampi(x, 0, WX - 1), clampi(sy + 1, 1, WY - 1), clampi(z, 0, WZ - 1))

func cell_center_world(cell: Vector3i) -> Vector3:
	return Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
