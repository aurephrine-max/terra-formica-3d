class_name VoxelWorld
extends Node3D

signal voxel_changed(cell: Vector3i, old_type: int, new_type: int)
signal slice_changed(slice_y: int)
signal chunk_stats_changed(active_count: int, built_count: int, total_count: int)

const WY: int = GameConstants.WORLD_Y
const CS: int = GameConstants.CHUNK_SIZE
const CS_SQ: int = CS * CS

var world_seed: int = 4219
var terrain_version: int = 0
var active_chunks_version: int = 0
var current_slice_y: int = WY - 1
var _has_pending_builds: bool = true
var _last_lru_touch_msec: int = 0

var render_distance: int = GameConstants.DEFAULT_RENDER_DISTANCE
var max_inactive_cached_chunks: int = 120
var show_chunk_borders: bool = false

var terrain_material: StandardMaterial3D
var cap_material: StandardMaterial3D
var border_material: StandardMaterial3D

# Dynamic infinite chunk storage
var chunk_map: Dictionary = {} # Vector2i -> VoxelChunk
var chunks: Array[VoxelChunk] = []
var active_chunk_map: Dictionary = {} # Vector2i -> bool

# Fast 4-slot direct-mapped chunk cache for zero-hash neighbor reads in A* & meshing
var _c_cx: PackedInt32Array
var _c_cz: PackedInt32Array
var _c_obj: Array[VoxelChunk]
var _act_cache_cx: int = 999999
var _act_cache_cz: int = 999999
var _act_cache_val: bool = false

var _last_cam_chunk: Vector2i = Vector2i(-999999, -999999)
var _last_cam_pos: Vector3 = Vector3(-999999.0, -999999.0, -999999.0)
var _last_cam_fwd: Vector3 = Vector3.ZERO
var _last_render_dist: int = -1
var _last_frustum_used: bool = false
var _last_active_count: int = -1
var _last_built_count: int = -1

var _noise: FastNoiseLite
var _ore_noise: FastNoiseLite
var _clay_noise: FastNoiseLite

# Corner cache for watertight faceted polygon-voxel displacement (capped to avoid unbounded growth)
var _corner_cache: Dictionary = {}
const MAX_CORNER_CACHE: int = 40000

func _init() -> void:
	_c_cx = PackedInt32Array([999999, 999999, 999999, 999999])
	_c_cz = PackedInt32Array([999999, 999999, 999999, 999999])
	_c_obj = [null, null, null, null]
	_setup_materials()
	_init_noises(world_seed)

func _init_noises(p_seed: int) -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = p_seed
	_noise.frequency = 0.065
	_noise.fractal_octaves = 3

	_ore_noise = FastNoiseLite.new()
	_ore_noise.seed = p_seed + 911
	_ore_noise.frequency = 0.20

	_clay_noise = FastNoiseLite.new()
	_clay_noise.seed = p_seed + 377
	_clay_noise.frequency = 0.14

func _setup_materials() -> void:
	var fnl: FastNoiseLite = FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fnl.frequency = 0.09
	fnl.fractal_octaves = 3
	var n_img: Image = fnl.get_seamless_image(128, 128)
	n_img.bump_map_to_normal_map(2.2)
	n_img.generate_mipmaps()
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

func _lidx(lx: int, y: int, lz: int) -> int:
	return lx + lz * CS + y * CS_SQ

func get_chunk_at(cx: int, cz: int) -> VoxelChunk:
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	if _c_cx[slot] == cx and _c_cz[slot] == cz:
		var cached: VoxelChunk = _c_obj[slot]
		if cached != null:
			return cached
	var ch: VoxelChunk = chunk_map.get(Vector2i(cx, cz), null) as VoxelChunk
	if ch != null:
		_c_cx[slot] = cx
		_c_cz[slot] = cz
		_c_obj[slot] = ch
	return ch

func _get_or_ensure_chunk(cx: int, cz: int) -> VoxelChunk:
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	if _c_cx[slot] == cx and _c_cz[slot] == cz:
		var cached: VoxelChunk = _c_obj[slot]
		if cached != null:
			return cached
	return ensure_chunk_data(cx, cz)

func ensure_chunk_data(cx: int, cz: int) -> VoxelChunk:
	var key: Vector2i = Vector2i(cx, cz)
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	if chunk_map.has(key):
		var existing: VoxelChunk = chunk_map[key] as VoxelChunk
		_c_cx[slot] = cx
		_c_cz[slot] = cz
		_c_obj[slot] = existing
		return existing

	var chunk: VoxelChunk = VoxelChunk.new()
	chunk.setup(key, terrain_material, cap_material, border_material)
	chunk.init_data()
	add_child(chunk)
	chunk_map[key] = chunk
	chunks.append(chunk)

	_generate_chunk_terrain(chunk, cx, cz)
	chunk.is_generated = true
	chunk.is_built = false
	chunk.mark_all_layers_dirty()
	_has_pending_builds = true
	chunk.apply_visibility(false, current_slice_y, show_chunk_borders)

	_c_cx[slot] = cx
	_c_cz[slot] = cz
	_c_obj[slot] = chunk
	return chunk

func _generate_chunk_terrain(chunk: VoxelChunk, cx: int, cz: int) -> void:
	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var x0: int = cx * CS
	var z0: int = cz * CS
	var vox: PackedByteArray = chunk.voxels
	var sh: PackedInt32Array = chunk.surface_heights

	for lx in range(CS):
		var x: int = x0 + lx
		for lz in range(CS):
			var z: int = z0 + lz
			var d_center: float = Vector2(float(x) - float(q.x), float(z) - float(q.z)).length()
			var n: float = _noise.get_noise_2d(float(x), float(z))
			var top_y: int = GameConstants.SURFACE_Y

			if d_center > 12.5:
				if n > 0.34:
					top_y = GameConstants.SURFACE_Y + 1
				elif n < -0.42 and d_center > 16.0:
					top_y = GameConstants.SURFACE_Y - 1

			# Raised low-poly anthill mound rim around starter entrance
			var d_mound: float = Vector2(float(x) - float(ent.x), float(z) - float(ent.z + 1)).length()
			if d_mound >= 1.6 and d_mound <= 3.9:
				top_y = GameConstants.SURFACE_Y + 1

			top_y = clampi(top_y, 7, WY - 2)
			sh[lx + lz * CS] = top_y

			for y in range(WY):
				var vtype: int = GameConstants.VoxelType.AIR
				if y == 0:
					vtype = GameConstants.VoxelType.BEDROCK
				elif y <= top_y:
					if y == top_y:
						vtype = GameConstants.VoxelType.TOPSOIL
					elif y <= 2:
						if _ore_noise.get_noise_3d(float(x), float(y), float(z)) > 0.34:
							vtype = GameConstants.VoxelType.ORE_RESIN
						else:
							vtype = GameConstants.VoxelType.STONE
					elif y == 3:
						var ov: float = _ore_noise.get_noise_3d(float(x), float(y), float(z))
						if ov > 0.38:
							vtype = GameConstants.VoxelType.ORE_RESIN
						elif _clay_noise.get_noise_3d(float(x), float(y), float(z)) > 0.05:
							vtype = GameConstants.VoxelType.STONE
						else:
							vtype = GameConstants.VoxelType.CLAY
					elif y <= 5:
						var cv: float = _clay_noise.get_noise_3d(float(x), float(y), float(z))
						var ov2: float = _ore_noise.get_noise_3d(float(x), float(y), float(z))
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
				vox[lx + lz * CS + y * CS_SQ] = vtype

func world_to_chunk(pos: Vector3) -> Vector2i:
	return Vector2i(int(floorf(pos.x * 0.125)), int(floorf(pos.z * 0.125)))

func cell_to_chunk(x: int, z: int) -> Vector2i:
	return Vector2i(x >> 3, z >> 3)

func is_chunk_active(cx: int, cz: int) -> bool:
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	if _c_cx[slot] == cx and _c_cz[slot] == cz:
		var ch_c: VoxelChunk = _c_obj[slot]
		if ch_c != null:
			return ch_c.is_active
	if cx == _act_cache_cx and cz == _act_cache_cz:
		return _act_cache_val
	var v: bool = bool(active_chunk_map.get(Vector2i(cx, cz), false))
	_act_cache_cx = cx
	_act_cache_cz = cz
	_act_cache_val = v
	return v

func is_world_pos_in_active_chunk(pos: Vector3) -> bool:
	var cx: int = int(floorf(pos.x * 0.125))
	var cz: int = int(floorf(pos.z * 0.125))
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	if _c_cx[slot] == cx and _c_cz[slot] == cz:
		var ch_c: VoxelChunk = _c_obj[slot]
		if ch_c != null:
			return ch_c.is_active
	return is_chunk_active(cx, cz)

func is_cell_in_active_chunk(cell: Vector3i) -> bool:
	return is_chunk_active(cell.x >> 3, cell.z >> 3)

func get_voxel(x: int, y: int, z: int) -> int:
	if y < 0 or y >= WY:
		return GameConstants.VoxelType.AIR
	var cx: int = x >> 3
	var cz: int = z >> 3
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	var ch: VoxelChunk = _c_obj[slot] if (_c_cx[slot] == cx and _c_cz[slot] == cz and _c_obj[slot] != null) else ensure_chunk_data(cx, cz)
	return int(ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ])

func get_voxel_if_loaded(x: int, y: int, z: int) -> int:
	if y < 0 or y >= WY:
		return GameConstants.VoxelType.AIR
	var ch: VoxelChunk = get_chunk_at(x >> 3, z >> 3)
	if ch == null:
		return GameConstants.VoxelType.AIR
	return int(ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ])

func get_voxel_v(c: Vector3i) -> int:
	return get_voxel(c.x, c.y, c.z)

func is_solid(x: int, y: int, z: int) -> bool:
	if y < 0 or y >= WY:
		return false
	var cx: int = x >> 3
	var cz: int = z >> 3
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	var ch: VoxelChunk = _c_obj[slot] if (_c_cx[slot] == cx and _c_cz[slot] == cz and _c_obj[slot] != null) else ensure_chunk_data(cx, cz)
	var vt: int = int(ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ])
	return vt != 0 and vt != 10

func is_solid_v(c: Vector3i) -> bool:
	return is_solid(c.x, c.y, c.z)

func is_ramp(x: int, y: int, z: int) -> bool:
	if y < 0 or y >= WY:
		return false
	var ch: VoxelChunk = _get_or_ensure_chunk(x >> 3, z >> 3)
	return int(ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ]) == GameConstants.VoxelType.BUILT_RAMP

func get_surface_y(x: int, z: int) -> int:
	var ch: VoxelChunk = _get_or_ensure_chunk(x >> 3, z >> 3)
	return int(ch.surface_heights[(x & 7) + (z & 7) * CS])

func _recalc_surface_height(x: int, z: int) -> void:
	var ch: VoxelChunk = _get_or_ensure_chunk(x >> 3, z >> 3)
	var lx: int = x & 7
	var lz: int = z & 7
	var sy: int = 0
	for y in range(WY - 1, -1, -1):
		if GameConstants.is_voxel_solid(int(ch.voxels[lx + lz * CS + y * CS_SQ])):
			sy = y
			break
	ch.surface_heights[lx + lz * CS] = sy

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

func _clear_corner_cache_near(x: int, y: int, z: int) -> void:
	var y0: int = maxi(0, y - 1)
	var y1: int = mini(WY, y + 2)
	for dx in range(x - 1, x + 3):
		for dy in range(y0, y1 + 1):
			for dz in range(z - 1, z + 3):
				_corner_cache.erase(Vector3i(dx, dy, dz))
				var ch_c: VoxelChunk = get_chunk_at(dx >> 3, dz >> 3)
				if ch_c != null:
					ch_c.corner_y_ok[(dx & 7) + (dz & 7) * CS + dy * CS_SQ] = 0

func _corner_y_fast(gx: int, gy: int, gz: int) -> float:
	var ch: VoxelChunk = _get_or_ensure_chunk(gx >> 3, gz >> 3)
	var ci: int = (gx & 7) + (gz & 7) * CS + gy * CS_SQ
	if ch.corner_y_ok[ci] != 0:
		return ch.corner_y[ci]
	var py: float = corner_pos(gx, gy, gz).y
	ch.corner_y[ci] = py
	ch.corner_y_ok[ci] = 1
	return py

func _is_flat_topsoil_corner(gx: int, gy: int, gz: int) -> bool:
	if gy < GameConstants.SURFACE_Y or gy >= WY:
		return false
	for dx in range(-1, 1):
		for dz in range(-1, 1):
			var cx: int = gx + dx
			var cz: int = gz + dz
			if get_voxel(cx, gy - 1, cz) != GameConstants.VoxelType.TOPSOIL:
				return false
			if is_solid(cx, gy, cz):
				return false
	return true

func corner_pos(gx: int, gy: int, gz: int) -> Vector3:
	var key: Vector3i = Vector3i(gx, gy, gz)
	if _corner_cache.has(key):
		return _corner_cache[key] as Vector3
	if _corner_cache.size() >= MAX_CORNER_CACHE:
		_corner_cache.clear()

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
	if on_edge_y or gy == 1:
		jy = 0.0

	var ox: float = (_hash3(gx, gy, gz) * 2.0 - 1.0) * jxz
	var oy: float = (_hash3(gx + 19, gy + 7, gz + 31) * 2.0 - 1.0) * jy
	var oz: float = (_hash3(gx + 53, gy + 11, gz + 17) * 2.0 - 1.0) * jxz

	var p: Vector3 = Vector3(float(gx) + ox, float(gy) + oy, float(gz) + oz)
	_corner_cache[key] = p
	return p

func get_exact_floor_y(wx: float, wz: float, ref_y: int) -> float:
	var ix: int = int(floorf(wx))
	var iz: int = int(floorf(wz))
	var start_y: int = clampi(ref_y, 0, WY - 1)
	var ch: VoxelChunk = _get_or_ensure_chunk(ix >> 3, iz >> 3)
	var lx: int = ix & 7
	var lz: int = iz & 7

	for y in range(start_y, -1, -1):
		var vt: int = int(ch.voxels[lx + lz * CS + y * CS_SQ])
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

func _clear_all_chunks() -> void:
	for ch in chunks:
		if is_instance_valid(ch):
			ch.queue_free()
	chunks.clear()
	chunk_map.clear()
	active_chunk_map.clear()
	_c_cx[0] = 999999; _c_cx[1] = 999999; _c_cx[2] = 999999; _c_cx[3] = 999999
	_c_cz[0] = 999999; _c_cz[1] = 999999; _c_cz[2] = 999999; _c_cz[3] = 999999
	_c_obj[0] = null; _c_obj[1] = null; _c_obj[2] = null; _c_obj[3] = null
	_act_cache_cx = 999999
	_act_cache_cz = 999999
	_act_cache_val = false

func _invalidate_streaming_cache() -> void:
	_last_cam_chunk = Vector2i(-999999, -999999)
	_last_cam_pos = Vector3(-999999.0, -999999.0, -999999.0)
	_last_cam_fwd = Vector3.ZERO
	_last_render_dist = -1
	_last_active_count = -1
	_last_built_count = -1

func generate_world(p_seed: int = 4219) -> void:
	world_seed = p_seed
	terrain_version += 1
	_corner_cache.clear()
	_clear_all_chunks()
	_init_noises(world_seed)
	_invalidate_streaming_cache()
	_has_pending_builds = true
	active_chunks_version += 1

	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS

	# Pre-generate starter chunks around QUEEN_POS
	for cz in range(3, 9):
		for cx in range(4, 9):
			ensure_chunk_data(cx, cz)

	# 2. Carve guaranteed connected Starter Nest centered at QUEEN_POS
	_carve_box(q.x - 2, q.x + 2, q.y, q.y + 1, q.z - 2, q.z + 2)
	for x in range(q.x - 2, q.x + 3):
		for z in range(q.z - 2, q.z + 3):
			_set_raw(x, q.y - 1, z, GameConstants.VoxelType.CLAY)

	# West Starter Alcove
	_carve_box(q.x - 6, q.x - 4, q.y, q.y + 1, q.z - 1, q.z + 1)
	for x in range(q.x - 6, q.x - 3):
		for z in range(q.z - 1, q.z + 2):
			_set_raw(x, q.y - 1, z, GameConstants.VoxelType.DIRT)
	_carve_box(q.x - 3, q.x - 3, q.y, q.y + 1, q.z, q.z)

	# East Starter Alcove
	_carve_box(q.x + 4, q.x + 6, q.y, q.y + 1, q.z - 1, q.z + 1)
	for x in range(q.x + 4, q.x + 7):
		for z in range(q.z - 1, q.z + 2):
			_set_raw(x, q.y - 1, z, GameConstants.VoxelType.DIRT)
	_carve_box(q.x + 3, q.x + 3, q.y, q.y + 1, q.z, q.z)

	# Rich amber resin pocket nearby south of Queen Chamber
	_set_raw(q.x - 1, q.y, q.z + 4, GameConstants.VoxelType.ORE_RESIN)
	_set_raw(q.x, q.y, q.z + 4, GameConstants.VoxelType.ORE_RESIN)
	_set_raw(q.x + 1, q.y, q.z + 4, GameConstants.VoxelType.ORE_RESIN)

	# Accessible starter Stone veins flanking West & East alcoves on the nest layer (Y=5)
	for sz in range(q.z - 1, q.z + 2):
		_set_raw(q.x - 7, q.y, sz, GameConstants.VoxelType.STONE)
		_set_raw(q.x + 7, q.y, sz, GameConstants.VoxelType.STONE)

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

	for ch in chunks:
		var x0: int = ch.chunk_coord.x * CS
		var z0: int = ch.chunk_coord.y * CS
		for lx in range(CS):
			for lz in range(CS):
				_recalc_surface_height(x0 + lx, z0 + lz)
		ch.is_modified = false # deterministic from seed
		ch.is_built = false
		ch.mark_all_layers_dirty()
		ch.apply_visibility(false, current_slice_y, show_chunk_borders)

	current_slice_y = WY - 1
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

func carve_rival_anthill(ent: Vector3i) -> void:
	for x in range(ent.x - 4, ent.x + 5):
		for z in range(ent.z - 4, ent.z + 5):
			var d: float = Vector2(float(x - ent.x), float(z - ent.z)).length()
			if d <= 4.2:
				_set_raw(x, GameConstants.SURFACE_Y, z, GameConstants.VoxelType.TOPSOIL)
				for y in range(GameConstants.SURFACE_Y + 1, WY):
					_set_raw(x, y, z, GameConstants.VoxelType.AIR)
				if d >= 1.5 and d <= 2.9:
					_set_raw(x, GameConstants.SURFACE_Y + 1, z, GameConstants.VoxelType.CLAY)
				elif d < 1.5:
					_set_raw(x, GameConstants.SURFACE_Y, z, GameConstants.VoxelType.CLAY)
				_recalc_surface_height(x, z)
				_clear_corner_cache_near(x, GameConstants.SURFACE_Y + 1, z)
				var ch: VoxelChunk = ensure_chunk_data(x >> 3, z >> 3)
				ch.is_modified = true
				_mark_layers_dirty(x >> 3, z >> 3, GameConstants.SURFACE_Y - 1, GameConstants.SURFACE_Y + 2)
				if (x & 7) == 0:
					_mark_layers_dirty((x >> 3) - 1, z >> 3, GameConstants.SURFACE_Y - 1, GameConstants.SURFACE_Y + 2)
				if (x & 7) == CS - 1:
					_mark_layers_dirty((x >> 3) + 1, z >> 3, GameConstants.SURFACE_Y - 1, GameConstants.SURFACE_Y + 2)
				if (z & 7) == 0:
					_mark_layers_dirty(x >> 3, (z >> 3) - 1, GameConstants.SURFACE_Y - 1, GameConstants.SURFACE_Y + 2)
				if (z & 7) == CS - 1:
					_mark_layers_dirty(x >> 3, (z >> 3) + 1, GameConstants.SURFACE_Y - 1, GameConstants.SURFACE_Y + 2)
	terrain_version += 1

func get_modified_chunks_rle() -> Dictionary:
	var out: Dictionary = {}
	for ch in chunks:
		if ch.is_modified:
			var key: String = "%d,%d" % [ch.chunk_coord.x, ch.chunk_coord.y]
			out[key] = SaveManager.encode_voxels_rle(ch.voxels)
	return out

func load_modified_chunks_rle(p_seed: int, mod_chunks: Dictionary, slice_y: int) -> void:
	generate_world(p_seed)
	var expected: int = CS * WY * CS
	for k in mod_chunks.keys():
		var parts: PackedStringArray = str(k).split(",")
		if parts.size() < 2:
			continue
		var cx: int = int(parts[0])
		var cz: int = int(parts[1])
		var rle: Array = mod_chunks[k] as Array
		var decoded: PackedByteArray = SaveManager.decode_voxels_rle(rle, expected)
		if decoded.size() == expected:
			var ch: VoxelChunk = ensure_chunk_data(cx, cz)
			ch.voxels = decoded
			ch.is_modified = true
			var x0: int = cx * CS
			var z0: int = cz * CS
			for lx in range(CS):
				for lz in range(CS):
					_recalc_surface_height(x0 + lx, z0 + lz)
			ch.is_built = false
			ch.mark_all_layers_dirty()
	_corner_cache.clear()
	terrain_version += 1
	_invalidate_streaming_cache()
	_has_pending_builds = true
	active_chunks_version += 1
	current_slice_y = clampi(slice_y, 1, WY - 1)
	var q: Vector3i = GameConstants.QUEEN_POS
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

# Legacy v1 96x12x96 save loader
func load_voxel_data(p_seed: int, raw_voxels: PackedByteArray, slice_y: int) -> void:
	generate_world(p_seed)
	var wx: int = GameConstants.WORLD_X
	var wz: int = GameConstants.WORLD_Z
	if raw_voxels.size() == wx * WY * wz:
		for cz in range(GameConstants.CHUNKS_Z):
			for cx in range(GameConstants.CHUNKS_X):
				var ch: VoxelChunk = ensure_chunk_data(cx, cz)
				var x0: int = cx * CS
				var z0: int = cz * CS
				for y in range(WY):
					for lz in range(CS):
						for lx in range(CS):
							ch.voxels[lx + lz * CS + y * CS_SQ] = raw_voxels[(x0 + lx) + (z0 + lz) * wx + y * wx * wz]
				for lz in range(CS):
					for lx in range(CS):
						_recalc_surface_height(x0 + lx, z0 + lz)
				ch.is_modified = true
				ch.is_built = false
				ch.mark_all_layers_dirty()
	_corner_cache.clear()
	terrain_version += 1
	_invalidate_streaming_cache()
	_has_pending_builds = true
	active_chunks_version += 1
	current_slice_y = clampi(slice_y, 1, WY - 1)
	var q: Vector3i = GameConstants.QUEEN_POS
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

func _set_raw(x: int, y: int, z: int, vtype: int) -> void:
	if y < 0 or y >= WY:
		return
	var ch: VoxelChunk = _get_or_ensure_chunk(x >> 3, z >> 3)
	ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ] = vtype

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
	var cx: int = cell.x >> 3
	var cz: int = cell.z >> 3
	var ch: VoxelChunk = ensure_chunk_data(cx, cz)
	var lx: int = cell.x & 7
	var lz: int = cell.z & 7
	var li: int = lx + lz * CS + cell.y * CS_SQ
	var old_type: int = int(ch.voxels[li])
	if old_type == vtype:
		return false

	ch.voxels[li] = vtype
	ch.is_modified = true
	terrain_version += 1
	_clear_corner_cache_near(cell.x, cell.y, cell.z)
	_recalc_surface_height(cell.x, cell.z)

	var y_lo: int = cell.y - 1
	var y_hi: int = cell.y + 1
	_mark_layers_dirty(cx, cz, y_lo, y_hi)
	if lx == 0:
		_mark_layers_dirty(cx - 1, cz, y_lo, y_hi)
	if lx == CS - 1:
		_mark_layers_dirty(cx + 1, cz, y_lo, y_hi)
	if lz == 0:
		_mark_layers_dirty(cx, cz - 1, y_lo, y_hi)
	if lz == CS - 1:
		_mark_layers_dirty(cx, cz + 1, y_lo, y_hi)

	voxel_changed.emit(cell, old_type, vtype)
	return true

func _mark_layers_dirty(cx: int, cz: int, y_min: int, y_max: int) -> void:
	var ch: VoxelChunk = get_chunk_at(cx, cz)
	if ch == null:
		return
	ch.mark_layers_dirty(y_min, y_max)
	_has_pending_builds = true

func set_render_distance(dist: int) -> void:
	render_distance = clampi(dist, GameConstants.MIN_RENDER_DISTANCE, GameConstants.MAX_RENDER_DISTANCE)
	_invalidate_streaming_cache()

func set_show_chunk_borders(show: bool) -> void:
	show_chunk_borders = show
	for ch in chunks:
		ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)

func _is_chunk_in_frustum(cx: int, cz: int, cam_inv: Transform3D, half_tan_v: float, half_tan_h: float, cam_near: float, cam_far: float) -> bool:
	var x0: float = float(cx * CS) - 1.0
	var x1: float = x0 + float(CS) + 2.0
	var z0: float = float(cz * CS) - 1.0
	var z1: float = z0 + float(CS) + 2.0
	var y0: float = 0.0
	var y1: float = float(WY) + 2.0

	var any_in_front: bool = false
	var min_x_over_z: float = INF
	var max_x_over_z: float = -INF
	var min_y_over_z: float = INF
	var max_y_over_z: float = -INF
	var all_behind: bool = true
	var all_far: bool = true

	for ix in range(2):
		var px: float = x0 if ix == 0 else x1
		for iy in range(2):
			var py: float = y0 if iy == 0 else y1
			for iz in range(2):
				var pz: float = z0 if iz == 0 else z1
				var lp: Vector3 = cam_inv * Vector3(px, py, pz)
				var depth: float = -lp.z
				if depth > cam_near * 0.5:
					all_behind = false
					any_in_front = true
				if depth < cam_far:
					all_far = false
				var safe_d: float = maxf(depth, 0.25)
				var rx: float = lp.x / safe_d
				var ry: float = lp.y / safe_d
				if rx < min_x_over_z: min_x_over_z = rx
				if rx > max_x_over_z: max_x_over_z = rx
				if ry < min_y_over_z: min_y_over_z = ry
				if ry > max_y_over_z: max_y_over_z = ry

	if all_behind or all_far or not any_in_front:
		return false
	if max_x_over_z < -half_tan_h or min_x_over_z > half_tan_h:
		return false
	if max_y_over_z < -half_tan_v or min_y_over_z > half_tan_v:
		return false
	return true

# Infinite chunk streaming + looked-at perspective frustum culling
func update_chunk_streaming(focus_pos: Vector3, build_budget: int = 4, camera: Camera3D = null) -> bool:
	var cam_chunk: Vector2i = world_to_chunk(focus_pos)
	var changed: bool = false
	var use_cam: bool = (camera != null and is_instance_valid(camera) and camera.is_inside_tree())
	var cam_pos: Vector3 = camera.global_position if use_cam else focus_pos
	var cam_fwd: Vector3 = (-camera.global_transform.basis.z).normalized() if use_cam else Vector3.ZERO
	_last_frustum_used = use_cam

	var need_recompute: bool = (
		cam_chunk != _last_cam_chunk
		or render_distance != _last_render_dist
		or (use_cam and (cam_pos.distance_squared_to(_last_cam_pos) > 0.25 or cam_fwd.dot(_last_cam_fwd) < 0.994))
	)
	if not need_recompute and not _has_pending_builds:
		return false

	if need_recompute:
		_last_cam_chunk = cam_chunk
		_last_render_dist = render_distance
		_last_cam_pos = cam_pos
		_last_cam_fwd = cam_fwd
		_act_cache_cx = 999999
		_act_cache_cz = 999999

		var new_active: Dictionary = {}
		var r: int = render_distance

		if use_cam:
			var cam_inv: Transform3D = camera.global_transform.affine_inverse()
			var vp_size: Vector2 = camera.get_viewport().get_visible_rect().size if camera.get_viewport() != null else Vector2(1280.0, 720.0)
			var aspect: float = clampf(vp_size.x / maxf(1.0, vp_size.y), 0.75, 2.8)
			var half_tan_v: float = tan(deg_to_rad(camera.fov * 0.5)) * 1.15
			var half_tan_h: float = half_tan_v * aspect
			var cam_near: float = camera.near
			var cam_far: float = camera.far

			var fwd_xz: Vector2 = Vector2(cam_fwd.x, cam_fwd.z)
			var center_c: Vector2i = cam_chunk
			if fwd_xz.length_squared() > 0.01:
				var shift: Vector2 = fwd_xz.normalized() * float(maxi(1, r / 2))
				center_c = Vector2i(cam_chunk.x + int(round(shift.x)), cam_chunk.y + int(round(shift.y)))

			var search_r: int = r + 1
			var tested: Dictionary = {}
			for base_c in [cam_chunk, center_c]:
				for dz in range(-search_r, search_r + 1):
					for dx in range(-search_r, search_r + 1):
						var ccx: int = base_c.x + dx
						var ccz: int = base_c.y + dz
						var k: Vector2i = Vector2i(ccx, ccz)
						if tested.has(k):
							continue
						tested[k] = true
						# Keep within generous distance of focus target so infinite streaming stays bounded
						if maxi(absi(ccx - cam_chunk.x), absi(ccz - cam_chunk.y)) > r + 2:
							continue
						if _is_chunk_in_frustum(ccx, ccz, cam_inv, half_tan_v, half_tan_h, cam_near, cam_far):
							var ch: VoxelChunk = ensure_chunk_data(ccx, ccz)
							new_active[k] = true
							if not ch.is_active:
								ch.apply_visibility(true, current_slice_y, show_chunk_borders)
								changed = true
		else:
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var ccx2: int = cam_chunk.x + dx
					var ccz2: int = cam_chunk.y + dz
					var k2: Vector2i = Vector2i(ccx2, ccz2)
					var ch2: VoxelChunk = ensure_chunk_data(ccx2, ccz2)
					new_active[k2] = true
					if not ch2.is_active:
						ch2.apply_visibility(true, current_slice_y, show_chunk_borders)
						changed = true

		# Hide any previously active chunk no longer looked at / in range
		for prev_k in active_chunk_map.keys():
			if not new_active.has(prev_k):
				var pch: VoxelChunk = chunk_map.get(prev_k, null) as VoxelChunk
				if pch != null and pch.is_active:
					pch.apply_visibility(false, current_slice_y, show_chunk_borders)
					changed = true

		active_chunk_map = new_active

	# Gather active chunks needing meshing + count built chunks
	var pending: Array[Dictionary] = []
	var active_count: int = 0
	var built_count: int = 0
	var now_msec: int = Time.get_ticks_msec()
	var update_lru: bool = need_recompute or (now_msec - _last_lru_touch_msec >= 1000)
	if update_lru:
		_last_lru_touch_msec = now_msec
	for ch in chunks:
		if ch.is_built:
			built_count += 1
		if ch.is_active:
			if update_lru:
				ch.last_used_msec = now_msec
			active_count += 1
			if ch.is_dirty or not ch.is_built:
				var dx: int = ch.chunk_coord.x - cam_chunk.x
				var dz: int = ch.chunk_coord.y - cam_chunk.y
				pending.append({"chunk": ch, "dist2": dx * dx + dz * dz})

	# Trim meshes on very distant unmodified chunks to keep GPU memory bounded on infinite journeys
	if built_count > max_inactive_cached_chunks:
		var trim_r: int = render_distance + 6
		for ch in chunks:
			if built_count <= maxi(24, max_inactive_cached_chunks - 20):
				break
			if not ch.is_active and ch.is_built and not ch.is_modified:
				if maxi(absi(ch.chunk_coord.x - cam_chunk.x), absi(ch.chunk_coord.y - cam_chunk.y)) > trim_r:
					ch.unload_meshes()
					_has_pending_builds = true
					built_count -= 1

	if not pending.is_empty():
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
		_has_pending_builds = (pending.size() > to_build)
	else:
		_has_pending_builds = false

	if changed:
		active_chunks_version += 1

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
		"frustum_culled": _last_frustum_used,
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
	var ch: VoxelChunk = ensure_chunk_data(cx, cz)
	var mask: int = ((1 << WY) - 1) if (not ch.is_built or ch.dirty_layers_mask == 0) else ch.dirty_layers_mask
	var x_start: int = cx * CS
	var x_end: int = x_start + CS
	var z_start: int = cz * CS
	var z_end: int = z_start + CS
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

		# Fast-path: if the entire 8x8 layer + 1-cell border is solid and capped above, emit ONE 2-tri cap quad
		var fully_solid_cap: bool = (y < WY - 1)
		if fully_solid_cap:
			for bx in range(x_start - 1, x_end + 1):
				for bz in range(z_start - 1, z_end + 1):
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
				Vector3(float(CS), fy_top, 0.0),
				Vector3(float(CS), fy_top, float(CS)),
				Vector3(0.0, fy_top, float(CS)),
				cc, cc, cc, cc
			)
			ch.body_meshes[y].mesh = null
			st_cap.index()
			ch.cap_meshes[y].mesh = st_cap.commit()
			ch.set_layer_vram_bytes(y, 0, 2)
			continue

		# Greedy 2D merge for flat TOPSOIL plateau quads
		var merged_top: PackedByteArray = PackedByteArray()
		merged_top.resize(CS_SQ)
		if y >= GameConstants.SURFACE_Y - 1:
			var eligible: PackedByteArray = PackedByteArray()
			eligible.resize(CS_SQ)
			for lx in range(CS):
				var wx_e: int = x_start + lx
				for lz in range(CS):
					var wz_e: int = z_start + lz
					if get_voxel(wx_e, y, wz_e) != GameConstants.VoxelType.TOPSOIL or is_solid(wx_e, y + 1, wz_e):
						continue
					if not (_is_flat_topsoil_corner(wx_e, y + 1, wz_e) and _is_flat_topsoil_corner(wx_e + 1, y + 1, wz_e) and _is_flat_topsoil_corner(wx_e + 1, y + 1, wz_e + 1) and _is_flat_topsoil_corner(wx_e, y + 1, wz_e + 1)):
						continue
					if _ao_fast(wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, -1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, -1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, 1) < 0.99 or _ao_fast(wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, 1) < 0.99:
						continue
					eligible[lx + lz * CS] = 1
			for lz in range(CS):
				for lx in range(CS):
					var li: int = lx + lz * CS
					if eligible[li] == 0 or merged_top[li] != 0:
						continue
					var rw: int = 1
					while lx + rw < CS and eligible[(lx + rw) + lz * CS] != 0 and merged_top[(lx + rw) + lz * CS] == 0:
						rw += 1
					var rh: int = 1
					var can_grow: bool = true
					while lz + rh < CS and can_grow:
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

		# Greedy 2D merge for flat interior cutaway st_cap quads
		var merged_cap: PackedByteArray = PackedByteArray()
		merged_cap.resize(CS_SQ)
		if y < WY - 1:
			var cap_el: PackedByteArray = PackedByteArray()
			cap_el.resize(CS_SQ)
			for lx in range(CS):
				var wx_c: int = x_start + lx
				for lz in range(CS):
					var wz_c: int = z_start + lz
					var vtc: int = get_voxel(wx_c, y, wz_c)
					if vtc == GameConstants.VoxelType.AIR or vtc == GameConstants.VoxelType.BUILT_RAMP or not is_solid(wx_c, y + 1, wz_c):
						continue
					var ok_c: bool = true
					for nx in range(wx_c - 1, wx_c + 2):
						for nz in range(wz_c - 1, wz_c + 2):
							if not is_solid(nx, y, nz) or not is_solid(nx, y + 1, nz):
								ok_c = false
								break
						if not ok_c:
							break
					if ok_c:
						cap_el[lx + lz * CS] = 1
			for lz in range(CS):
				for lx in range(CS):
					var li: int = lx + lz * CS
					if cap_el[li] == 0 or merged_cap[li] != 0:
						continue
					var rep_vc: int = get_voxel(x_start + lx, y, z_start + lz)
					var rw_c: int = 1
					while lx + rw_c < CS and cap_el[(lx + rw_c) + lz * CS] != 0 and merged_cap[(lx + rw_c) + lz * CS] == 0 and get_voxel(x_start + lx + rw_c, y, z_start + lz) == rep_vc:
						rw_c += 1
					var rh_c: int = 1
					var can_gc: bool = true
					while lz + rh_c < CS and can_gc:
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

				var li: int = (x - x_start) + (z - z_start) * CS
				var open_top: bool = not is_solid(x, y + 1, z)
				var need_top: bool = open_top and merged_top[li] == 0
				var need_cap: bool = (not open_top) and merged_cap[li] == 0
				var open_px: bool = not is_solid(x + 1, y, z)
				var open_nx: bool = not is_solid(x - 1, y, z)
				var open_pz: bool = not is_solid(x, y, z + 1)
				var open_nz: bool = not is_solid(x, y, z - 1)
				if not (need_top or need_cap or open_px or open_nx or open_pz or open_nz):
					continue

				var c000: Vector3 = corner_pos(x, y, z) - origin
				var c100: Vector3 = corner_pos(x + 1, y, z) - origin
				var c101: Vector3 = corner_pos(x + 1, y, z + 1) - origin
				var c001: Vector3 = corner_pos(x, y, z + 1) - origin
				var c010: Vector3 = corner_pos(x, y + 1, z) - origin
				var c110: Vector3 = corner_pos(x + 1, y + 1, z) - origin
				var c111: Vector3 = corner_pos(x + 1, y + 1, z + 1) - origin
				var c011: Vector3 = corner_pos(x, y + 1, z + 1) - origin

				if need_top:
					var col: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 1, 0))
					var a0: float = _ao_fast(x, y + 1, z, -1, 0, 0, 0, 0, -1)
					var a1: float = _ao_fast(x, y + 1, z, 1, 0, 0, 0, 0, -1)
					var a2: float = _ao_fast(x, y + 1, z, 1, 0, 0, 0, 0, 1)
					var a3: float = _ao_fast(x, y + 1, z, -1, 0, 0, 0, 0, 1)
					_add_quad(st_body, c010, c110, c111, c011, col * a0, col * a1, col * a2, col * a3)
					body_tris += 2
				elif need_cap:
					var cap_col: Color = _cap_color(vtype)
					_add_quad(st_cap, c010, c110, c111, c011, cap_col, cap_col, cap_col, cap_col)
					cap_tris += 2

				if open_px:
					var col_px: Color = _voxel_color(vtype, x, y, z, Vector3i(1, 0, 0))
					var p0: float = _ao_fast(x + 1, y, z, 0, 1, 0, 0, 0, 1)
					var p1: float = _ao_fast(x + 1, y, z, 0, 1, 0, 0, 0, -1)
					var p2: float = _ao_fast(x + 1, y, z, 0, -1, 0, 0, 0, -1)
					var p3: float = _ao_fast(x + 1, y, z, 0, -1, 0, 0, 0, 1)
					_add_quad(st_body, c111, c110, c100, c101, col_px * p0, col_px * p1, col_px * p2, col_px * p3)
					body_tris += 2

				if open_nx:
					var col_nx: Color = _voxel_color(vtype, x, y, z, Vector3i(-1, 0, 0))
					var n0: float = _ao_fast(x - 1, y, z, 0, 1, 0, 0, 0, -1)
					var n1: float = _ao_fast(x - 1, y, z, 0, 1, 0, 0, 0, 1)
					var n2: float = _ao_fast(x - 1, y, z, 0, -1, 0, 0, 0, 1)
					var n3: float = _ao_fast(x - 1, y, z, 0, -1, 0, 0, 0, -1)
					_add_quad(st_body, c010, c011, c001, c000, col_nx * n0, col_nx * n1, col_nx * n2, col_nx * n3)
					body_tris += 2

				if open_pz:
					var col_pz: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 0, 1))
					var z0: float = _ao_fast(x, y, z + 1, -1, 0, 0, 0, 1, 0)
					var z1: float = _ao_fast(x, y, z + 1, 1, 0, 0, 0, 1, 0)
					var z2: float = _ao_fast(x, y, z + 1, 1, 0, 0, 0, -1, 0)
					var z3: float = _ao_fast(x, y, z + 1, -1, 0, 0, 0, -1, 0)
					_add_quad(st_body, c011, c111, c101, c001, col_pz * z0, col_pz * z1, col_pz * z2, col_pz * z3)
					body_tris += 2

				if open_nz:
					var col_nz: Color = _voxel_color(vtype, x, y, z, Vector3i(0, 0, -1))
					var m0: float = _ao_fast(x, y, z - 1, 1, 0, 0, 0, 1, 0)
					var m1: float = _ao_fast(x, y, z - 1, -1, 0, 0, 0, 1, 0)
					var m2: float = _ao_fast(x, y, z - 1, -1, 0, 0, 0, -1, 0)
					var m3: float = _ao_fast(x, y, z - 1, 1, 0, 0, 0, -1, 0)
					_add_quad(st_body, c110, c010, c000, c100, col_nz * m0, col_nz * m1, col_nz * m2, col_nz * m3)
					body_tris += 2

		if body_tris > 0:
			st_body.index()
			ch.body_meshes[y].mesh = st_body.commit()
		else:
			ch.body_meshes[y].mesh = null
		if cap_tris > 0:
			st_cap.index()
			ch.cap_meshes[y].mesh = st_cap.commit()
		else:
			ch.cap_meshes[y].mesh = null
		ch.set_layer_vram_bytes(y, body_tris, cap_tris)

	ch.is_built = true
	ch.is_dirty = false
	ch.dirty_layers_mask = 0
	ch.recalculate_vram_estimate()
	ch.touch_lru()
	ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)

func set_slice_y(y: int) -> void:
	current_slice_y = clampi(y, 1, WY - 1)
	active_chunks_version += 1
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
	var total: int = 0
	for ch in chunks:
		if ch.is_built:
			total += ch.get_triangle_count()
	return total

func get_estimated_chunk_vram_bytes() -> int:
	var total: int = 0
	for ch in chunks:
		if ch.is_built:
			total += ch.estimated_vram_bytes
	return total

func evict_lru_inactive_chunks(focus_pos: Vector3, target_vram_bytes: int = -1, max_evict: int = 9999) -> int:
	var cam_chunk: Vector2i = world_to_chunk(focus_pos)
	var cur_bytes: int = get_estimated_chunk_vram_bytes()
	if target_vram_bytes >= 0 and cur_bytes <= target_vram_bytes and max_evict >= 9999:
		return 0

	var cands: Array[Dictionary] = []
	for ch in chunks:
		if ch.is_built and not ch.is_active:
			var dx: int = ch.chunk_coord.x - cam_chunk.x
			var dz: int = ch.chunk_coord.y - cam_chunk.y
			cands.append({
				"chunk": ch,
				"modified": 1 if ch.is_modified else 0,
				"lru": ch.last_used_msec,
				"dist2": dx * dx + dz * dz,
			})
	if cands.is_empty():
		return 0

	# Evict unmodified inactive chunks first, then oldest LRU timestamp, then farthest from focus
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["modified"]) != int(b["modified"]):
			return int(a["modified"]) < int(b["modified"])
		if int(a["lru"]) != int(b["lru"]):
			return int(a["lru"]) < int(b["lru"])
		return int(a["dist2"]) > int(b["dist2"])
	)

	var evicted: int = 0
	for entry in cands:
		if evicted >= max_evict:
			break
		if target_vram_bytes >= 0 and cur_bytes <= target_vram_bytes:
			break
		var ch_e: VoxelChunk = entry["chunk"] as VoxelChunk
		cur_bytes -= ch_e.estimated_vram_bytes
		ch_e.unload_meshes()
		_has_pending_builds = true
		evicted += 1
	return evicted

func raycast_voxels(origin: Vector3, dir: Vector3, max_dist: float = 180.0, slice_y: int = -1) -> Dictionary:
	var eff_slice: int = current_slice_y if slice_y < 0 else slice_y
	var d: Vector3 = dir.normalized()
	if d.length_squared() < 0.0001:
		return {"hit": false}

	# Clip only against the vertical Y slab [0 .. eff_slice+1] (infinite XZ!)
	var y_min: float = 0.0
	var y_max: float = float(eff_slice + 1)
	var tmin: float = 0.0
	var tmax: float = max_dist
	var enter_normal: Vector3i = Vector3i.ZERO

	if absf(d.y) < 0.000001:
		if origin.y < y_min or origin.y > y_max:
			return {"hit": false}
	else:
		var t1: float = (y_min - origin.y) / d.y
		var t2: float = (y_max - origin.y) / d.y
		var n_sign: int = -1
		if t1 > t2:
			var tmp: float = t1
			t1 = t2
			t2 = tmp
			n_sign = 1
		if t1 > tmin:
			tmin = t1
			enter_normal = Vector3i(0, n_sign, 0)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return {"hit": false}

	var t_enter: float = maxf(0.0, tmin + 0.001)
	var p: Vector3 = origin + d * t_enter

	var ix: int = int(floorf(p.x))
	var iy: int = clampi(int(floorf(p.y)), 0, eff_slice)
	var iz: int = int(floorf(p.z))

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

	for _i in range(360):
		if t_curr > max_dist:
			break
		if iy < 0 or iy > eff_slice:
			break

		var vt: int = get_voxel_if_loaded(ix, iy, iz)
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
	return Vector3i(x, clampi(sy + 1, 1, WY - 1), z)

func cell_center_world(cell: Vector3i) -> Vector3:
	return Vector3(float(cell.x) + 0.5, float(cell.y) + 0.5, float(cell.z) + 0.5)
