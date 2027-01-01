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

# Immutable read-only snapshots for worker threads (A* & AntSimPool)
var _world_gen_epoch: int = 0
var _snap_voxel_map: Dictionary = {} # Vector2i -> PackedByteArray
var _snap_dirty_coords: Dictionary = {} # Vector2i -> bool
var _snap_full_rebuild: bool = true
var _snap_cy_map: Dictionary = {} # Vector2i -> PackedFloat32Array (-999.0 = uncached)
var _snap_cy_dirty_coords: Dictionary = {} # Vector2i -> bool
var _snap_cy_full_rebuild: bool = true
var _snap_active_ver: int = -1
var _snap_active_map: Dictionary = {} # Vector2i -> bool

# Async & parallel meshing state
var _async_mesh_jobs: Array[Dictionary] = []
var _max_async_mesh_jobs: int = clampi(OS.get_processor_count() - 1, 2, 4)
var total_parallel_mesh_batches: int = 0
var total_async_meshes_committed: int = 0

func _mark_snapshot_dirty(cx: int, cz: int) -> void:
	var k: Vector2i = Vector2i(cx, cz)
	if not _snap_full_rebuild:
		_snap_dirty_coords[k] = true
	if not _snap_cy_full_rebuild:
		_snap_cy_dirty_coords[k] = true

func _mark_snapshot_full_dirty() -> void:
	_snap_full_rebuild = true
	_snap_dirty_coords.clear()
	_snap_cy_full_rebuild = true
	_snap_cy_dirty_coords.clear()

func _build_chunk_cy_snap(ch: VoxelChunk) -> PackedFloat32Array:
	var sz: int = CS * (WY + 1) * CS
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(sz)
	var cy_arr: PackedFloat32Array = ch.corner_y
	var ok_arr: PackedByteArray = ch.corner_y_ok
	for i in range(sz):
		out[i] = cy_arr[i] if ok_arr[i] != 0 else -999.0
	return out

func get_readonly_corner_y_snapshot() -> Dictionary:
	if not _snap_cy_full_rebuild and _snap_cy_dirty_coords.is_empty():
		return _snap_cy_map
	if _snap_cy_full_rebuild:
		var fresh: Dictionary = {}
		for ch in chunks:
			fresh[ch.chunk_coord] = _build_chunk_cy_snap(ch)
		_snap_cy_map = fresh
		_snap_cy_full_rebuild = false
		_snap_cy_dirty_coords.clear()
	else:
		var next_snap: Dictionary = _snap_cy_map.duplicate(false)
		for k in _snap_cy_dirty_coords.keys():
			var ch_u: VoxelChunk = chunk_map.get(k, null) as VoxelChunk
			if ch_u != null:
				next_snap[k] = _build_chunk_cy_snap(ch_u)
		_snap_cy_map = next_snap
		_snap_cy_dirty_coords.clear()
	return _snap_cy_map

func get_readonly_voxel_snapshot() -> Dictionary:
	if not _snap_full_rebuild and _snap_dirty_coords.is_empty():
		return _snap_voxel_map
	if _snap_full_rebuild:
		var fresh: Dictionary = {}
		for ch in chunks:
			fresh[ch.chunk_coord] = ch.voxels.duplicate()
		_snap_voxel_map = fresh
		_snap_full_rebuild = false
		_snap_dirty_coords.clear()
	else:
		var next_snap: Dictionary = _snap_voxel_map.duplicate(false)
		for k in _snap_dirty_coords.keys():
			var ch_u: VoxelChunk = chunk_map.get(k, null) as VoxelChunk
			if ch_u != null:
				next_snap[k] = ch_u.voxels.duplicate()
		_snap_voxel_map = next_snap
		_snap_dirty_coords.clear()
	return _snap_voxel_map

func get_readonly_active_snapshot() -> Dictionary:
	if _snap_active_ver != active_chunks_version:
		_snap_active_map = active_chunk_map.duplicate(false)
		_snap_active_ver = active_chunks_version
	return _snap_active_map

func _exit_tree() -> void:
	flush_async_mesh_jobs(false)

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
	_mark_snapshot_dirty(cx, cz)

	_c_cx[slot] = cx
	_c_cz[slot] = cz
	_c_obj[slot] = chunk
	return chunk

func _gen_chunk_worker(idx: int, list: Array[VoxelChunk]) -> void:
	var ch: VoxelChunk = list[idx]
	_generate_chunk_terrain(ch, ch.chunk_coord.x, ch.chunk_coord.y)

func ensure_chunks_batch_parallel(coords: Array[Vector2i]) -> void:
	if coords.is_empty():
		return
	var seen: Dictionary = {}
	var new_chunks: Array[VoxelChunk] = []
	for key in coords:
		if seen.has(key) or chunk_map.has(key):
			continue
		seen[key] = true
		var chunk: VoxelChunk = VoxelChunk.new()
		chunk.setup(key, terrain_material, cap_material, border_material)
		chunk.init_data()
		add_child(chunk)
		chunk_map[key] = chunk
		chunks.append(chunk)
		new_chunks.append(chunk)
	if new_chunks.is_empty():
		return
	if new_chunks.size() >= 2:
		var gid: int = WorkerThreadPool.add_group_task(_gen_chunk_worker.bind(new_chunks), new_chunks.size(), -1, true)
		WorkerThreadPool.wait_for_group_task_completion(gid)
	else:
		var single: VoxelChunk = new_chunks[0]
		_generate_chunk_terrain(single, single.chunk_coord.x, single.chunk_coord.y)
	for ch in new_chunks:
		ch.is_generated = true
		ch.is_built = false
		ch.mark_all_layers_dirty()
		ch.apply_visibility(false, current_slice_y, show_chunk_borders)
		_mark_snapshot_dirty(ch.chunk_coord.x, ch.chunk_coord.y)
	_has_pending_builds = true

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
					if not _snap_cy_full_rebuild:
						_snap_cy_dirty_coords[ch_c.chunk_coord] = true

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
	flush_async_mesh_jobs(false)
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
	_mark_snapshot_full_dirty()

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
	_world_gen_epoch += 1
	_corner_cache.clear()
	_clear_all_chunks()
	_init_noises(world_seed)
	_invalidate_streaming_cache()
	_has_pending_builds = true
	active_chunks_version += 1

	var q: Vector3i = GameConstants.QUEEN_POS
	var ent: Vector3i = GameConstants.ENTRANCE_POS

	# Pre-generate starter chunks around QUEEN_POS in parallel
	var starter_coords: Array[Vector2i] = []
	for cz in range(3, 9):
		for cx in range(4, 9):
			starter_coords.append(Vector2i(cx, cz))
	ensure_chunks_batch_parallel(starter_coords)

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

	_mark_snapshot_full_dirty()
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
				_mark_snapshot_dirty(x >> 3, z >> 3)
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
	_mark_snapshot_full_dirty()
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
	_mark_snapshot_full_dirty()
	_invalidate_streaming_cache()
	_has_pending_builds = true
	active_chunks_version += 1
	current_slice_y = clampi(slice_y, 1, WY - 1)
	var q: Vector3i = GameConstants.QUEEN_POS
	update_chunk_streaming(Vector3(float(q.x) + 0.5, float(q.y), float(q.z) + 0.5), 64)

func _set_raw(x: int, y: int, z: int, vtype: int) -> void:
	if y < 0 or y >= WY:
		return
	var cx: int = x >> 3
	var cz: int = z >> 3
	var ch: VoxelChunk = _get_or_ensure_chunk(cx, cz)
	ch.voxels[(x & 7) + (z & 7) * CS + y * CS_SQ] = vtype
	_mark_snapshot_dirty(cx, cz)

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
	_mark_snapshot_dirty(cx, cz)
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
func update_chunk_streaming(focus_pos: Vector3, build_budget: int = 4, camera: Camera3D = null, async_mode: bool = false) -> bool:
	var cam_chunk: Vector2i = world_to_chunk(focus_pos)
	var changed: bool = false
	var use_cam: bool = (camera != null and is_instance_valid(camera) and camera.is_inside_tree())
	var cam_pos: Vector3 = camera.global_position if use_cam else focus_pos
	var cam_fwd: Vector3 = (-camera.global_transform.basis.z).normalized() if use_cam else Vector3.ZERO
	_last_frustum_used = use_cam

	# Poll completed async mesh jobs first
	if not _async_mesh_jobs.is_empty():
		for ji in range(_async_mesh_jobs.size() - 1, -1, -1):
			var j: Dictionary = _async_mesh_jobs[ji]
			var tid: int = int(j["task_id"])
			if WorkerThreadPool.is_task_completed(tid):
				WorkerThreadPool.wait_for_task_completion(tid)
				_async_mesh_jobs.remove_at(ji)
				if _commit_chunk_mesh_job(j):
					total_async_meshes_committed += 1
					changed = true

	var need_recompute: bool = (
		cam_chunk != _last_cam_chunk
		or render_distance != _last_render_dist
		or (use_cam and (cam_pos.distance_squared_to(_last_cam_pos) > 0.25 or cam_fwd.dot(_last_cam_fwd) < 0.994))
	)
	if not need_recompute and not _has_pending_builds and _async_mesh_jobs.is_empty() and not changed:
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
		var missing_coords: Array[Vector2i] = []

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
							new_active[k] = true
							if not chunk_map.has(k):
								missing_coords.append(k)
			if not missing_coords.is_empty():
				ensure_chunks_batch_parallel(missing_coords)
			for ak in new_active.keys():
				var ch: VoxelChunk = chunk_map.get(ak, null) as VoxelChunk
				if ch != null and not ch.is_active:
					ch.apply_visibility(true, current_slice_y, show_chunk_borders)
					changed = true
		else:
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var ccx2: int = cam_chunk.x + dx
					var ccz2: int = cam_chunk.y + dz
					var k2: Vector2i = Vector2i(ccx2, ccz2)
					new_active[k2] = true
					if not chunk_map.has(k2):
						missing_coords.append(k2)
			if not missing_coords.is_empty():
				ensure_chunks_batch_parallel(missing_coords)
			for ak2 in new_active.keys():
				var ch2: VoxelChunk = chunk_map.get(ak2, null) as VoxelChunk
				if ch2 != null and not ch2.is_active:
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
				if async_mode and ch.is_meshing_async:
					continue
				var dx: int = ch.chunk_coord.x - cam_chunk.x
				var dz: int = ch.chunk_coord.y - cam_chunk.y
				pending.append({"chunk": ch, "dist2": dx * dx + dz * dz})

	# Trim meshes on very distant unmodified chunks to keep GPU memory bounded on infinite journeys
	if built_count > max_inactive_cached_chunks:
		var trim_r: int = render_distance + 6
		for ch in chunks:
			if built_count <= maxi(24, max_inactive_cached_chunks - 20):
				break
			if not ch.is_active and ch.is_built and not ch.is_modified and not ch.is_meshing_async:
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
		if async_mode:
			var slots: int = maxi(0, _max_async_mesh_jobs - _async_mesh_jobs.size())
			var to_dispatch: int = mini(mini(build_budget, slots), pending.size())
			for i in range(to_dispatch):
				var c_async: VoxelChunk = pending[i]["chunk"] as VoxelChunk
				var job: Dictionary = _prepare_chunk_mesh_job(c_async.chunk_coord.x, c_async.chunk_coord.y)
				c_async.is_meshing_async = true
				job["task_id"] = WorkerThreadPool.add_task(_mesh_chunk_job.bind(job))
				_async_mesh_jobs.append(job)
			_has_pending_builds = (pending.size() > to_dispatch) or (not _async_mesh_jobs.is_empty())
		else:
			var to_build: int = mini(build_budget, pending.size())
			if to_build >= 2:
				var batch_coords: Array[Vector2i] = []
				var newly_built: int = 0
				for i in range(to_build):
					var c_b: VoxelChunk = pending[i]["chunk"] as VoxelChunk
					if not c_b.is_built:
						newly_built += 1
					batch_coords.append(c_b.chunk_coord)
				rebuild_chunks_parallel(batch_coords)
				built_count += newly_built
				changed = true
			else:
				var c_obj: VoxelChunk = pending[0]["chunk"] as VoxelChunk
				var was_built: bool = c_obj.is_built
				rebuild_chunk(c_obj.chunk_coord.x, c_obj.chunk_coord.y)
				if not was_built:
					built_count += 1
				changed = true
			_has_pending_builds = (pending.size() > to_build) or (not _async_mesh_jobs.is_empty())
	else:
		_has_pending_builds = not _async_mesh_jobs.is_empty()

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
		"async_in_flight": _async_mesh_jobs.size(),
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

# --- Thread-Safe Pure Worker Chunk Meshing Helpers ---
static func _hash3_seed(x: int, y: int, z: int, p_seed: int) -> float:
	var n: int = x * 374761393 + y * 668265263 + z * 2147483647 + p_seed * 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0

static func _job_get_voxel(vox_3x3: Array[PackedByteArray], base_cx: int, base_cz: int, x: int, y: int, z: int) -> int:
	if y < 0 or y >= WY:
		return GameConstants.VoxelType.AIR
	var dcx: int = (x >> 3) - base_cx
	var dcz: int = (z >> 3) - base_cz
	if dcx < 0 or dcx > 2 or dcz < 0 or dcz > 2:
		return GameConstants.VoxelType.AIR
	return int(vox_3x3[dcx + dcz * 3][(x & 7) + (z & 7) * CS + y * CS_SQ])

static func _job_is_solid(vox_3x3: Array[PackedByteArray], base_cx: int, base_cz: int, x: int, y: int, z: int) -> bool:
	var vt: int = _job_get_voxel(vox_3x3, base_cx, base_cz, x, y, z)
	return vt != 0 and vt != 10

static func _job_is_flat_topsoil_corner(vox_3x3: Array[PackedByteArray], base_cx: int, base_cz: int, gx: int, gy: int, gz: int) -> bool:
	if gy < GameConstants.SURFACE_Y or gy >= WY:
		return false
	for dx in range(-1, 1):
		for dz in range(-1, 1):
			var cx: int = gx + dx
			var cz: int = gz + dz
			if _job_get_voxel(vox_3x3, base_cx, base_cz, cx, gy - 1, cz) != GameConstants.VoxelType.TOPSOIL:
				return false
			if _job_is_solid(vox_3x3, base_cx, base_cz, cx, gy, cz):
				return false
	return true

static func _job_corner_pos(vox_3x3: Array[PackedByteArray], base_cx: int, base_cz: int, gx: int, gy: int, gz: int, p_seed: int, x_start: int, z_start: int, local_corners: PackedVector3Array, local_ok: PackedByteArray) -> Vector3:
	var li: int = (gx - x_start) + (gz - z_start) * 9 + gy * 81
	if local_ok[li] != 0:
		return local_corners[li]

	var on_edge_y: bool = (gy <= 0 or gy >= WY)
	var flat_top: bool = _job_is_flat_topsoil_corner(vox_3x3, base_cx, base_cz, gx, gy, gz)
	var near_built: bool = false
	if not flat_top:
		for dx in range(-1, 1):
			for dy in range(-1, 1):
				for dz in range(-1, 1):
					var t: int = _job_get_voxel(vox_3x3, base_cx, base_cz, gx + dx, gy + dy, gz + dz)
					if t == GameConstants.VoxelType.BUILT_CLAY or t == GameConstants.VoxelType.BUILT_STONE or t == GameConstants.VoxelType.BUILT_RESIN or t == GameConstants.VoxelType.BUILT_RAMP:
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

	var ox: float = (_hash3_seed(gx, gy, gz, p_seed) * 2.0 - 1.0) * jxz
	var oy: float = (_hash3_seed(gx + 19, gy + 7, gz + 31, p_seed) * 2.0 - 1.0) * jy
	var oz: float = (_hash3_seed(gx + 53, gy + 11, gz + 17, p_seed) * 2.0 - 1.0) * jxz

	var p: Vector3 = Vector3(float(gx) + ox, float(gy) + oy, float(gz) + oz)
	local_corners[li] = p
	local_ok[li] = 1
	return p

static func _job_ao_factor(side1: bool, side2: bool, corner: bool) -> float:
	if side1 and side2:
		return 0.58
	var occ: int = (1 if side1 else 0) + (1 if side2 else 0) + (1 if corner else 0)
	if occ == 2:
		return 0.74
	if occ == 1:
		return 0.87
	return 1.0

static func _job_ao_fast(vox_3x3: Array[PackedByteArray], base_cx: int, base_cz: int, nx: int, ny: int, nz: int, ux: int, uy: int, uz: int, vx: int, vy: int, vz: int) -> float:
	var s1: bool = _job_is_solid(vox_3x3, base_cx, base_cz, nx + ux, ny + uy, nz + uz)
	var s2: bool = _job_is_solid(vox_3x3, base_cx, base_cz, nx + vx, ny + vy, nz + vz)
	var cn: bool = _job_is_solid(vox_3x3, base_cx, base_cz, nx + ux + vx, ny + uy + vy, nz + uz + vz)
	return _job_ao_factor(s1, s2, cn)

static func _job_voxel_color(vtype: int, x: int, y: int, z: int, face_dir: Vector3i, p_seed: int) -> Color:
	var h: float = _hash3_seed(x * 3, y * 5, z * 7, p_seed) * 0.10 - 0.05
	var base: Color
	match vtype:
		GameConstants.VoxelType.BEDROCK:
			base = Color(0.18, 0.17, 0.20)
		GameConstants.VoxelType.TOPSOIL:
			if face_dir == Vector3i(0, 1, 0):
				var meadow_shift: float = _hash3_seed(x, z, 99, p_seed) * 0.14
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

static func _job_cap_color(vtype: int) -> Color:
	var c: Color = (GameConstants.VOXEL_INFO.get(vtype, {}) as Dictionary).get("color", Color(0.28, 0.20, 0.14))
	return Color(c.r * 0.42, c.g * 0.40, c.b * 0.38, 1.0)

static func _job_add_quad(st: SurfaceTool, v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3, c0: Color, c1: Color, c2: Color, c3: Color) -> void:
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

static func _job_add_ramp_block(st: SurfaceTool, x: int, y: int, z: int, chunk_origin: Vector3, p_seed: int) -> int:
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

	var top_col: Color = _job_voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(0, 1, 0), p_seed)
	var sx_col: Color = _job_voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(1, 0, 0), p_seed)
	var sz_col: Color = _job_voxel_color(GameConstants.VoxelType.BUILT_RAMP, x, y, z, Vector3i(0, 0, 1), p_seed)

	_job_add_quad(st, c010, c110, c111, c011, top_col, top_col, top_col, top_col)
	_job_add_quad(st, c111, c110, c100, c101, sx_col, sx_col, sx_col.darkened(0.18), sx_col.darkened(0.18))
	_job_add_quad(st, c010, c011, c001, c000, sx_col, sx_col, sx_col.darkened(0.18), sx_col.darkened(0.18))
	_job_add_quad(st, c011, c111, c101, c001, sz_col, sz_col, sz_col.darkened(0.18), sz_col.darkened(0.18))
	_job_add_quad(st, c110, c010, c000, c100, sz_col, sz_col, sz_col.darkened(0.18), sz_col.darkened(0.18))
	return 10

func _prepare_chunk_mesh_job(cx: int, cz: int) -> Dictionary:
	var missing: Array[Vector2i] = []
	for dcz in range(-1, 2):
		for dcx in range(-1, 2):
			var k: Vector2i = Vector2i(cx + dcx, cz + dcz)
			if not chunk_map.has(k):
				missing.append(k)
	if not missing.is_empty():
		ensure_chunks_batch_parallel(missing)

	var vox_3x3: Array[PackedByteArray] = []
	vox_3x3.resize(9)
	for dcz in range(-1, 2):
		for dcx in range(-1, 2):
			var nch: VoxelChunk = chunk_map[Vector2i(cx + dcx, cz + dcz)] as VoxelChunk
			vox_3x3[(dcx + 1) + (dcz + 1) * 3] = nch.voxels.duplicate()

	var ch: VoxelChunk = chunk_map[Vector2i(cx, cz)] as VoxelChunk
	var mask: int = ((1 << WY) - 1) if (not ch.is_built or ch.dirty_layers_mask == 0) else ch.dirty_layers_mask
	return {
		"cx": cx,
		"cz": cz,
		"mask": mask,
		"seed": world_seed,
		"vox_3x3": vox_3x3,
		"epoch": _world_gen_epoch,
		"mesh_gen_id": ch.mesh_gen_id,
		"layers": [],
		"task_id": -1,
	}

func _mesh_chunk_job(job: Dictionary) -> void:
	var cx: int = int(job["cx"])
	var cz: int = int(job["cz"])
	var base_cx: int = cx - 1
	var base_cz: int = cz - 1
	var mask: int = int(job["mask"])
	var p_seed: int = int(job["seed"])
	var vox_3x3: Array[PackedByteArray] = job["vox_3x3"] as Array[PackedByteArray]

	var x_start: int = cx * CS
	var x_end: int = x_start + CS
	var z_start: int = cz * CS
	var z_end: int = z_start + CS
	var origin: Vector3 = Vector3(float(x_start), 0.0, float(z_start))

	var local_corners: PackedVector3Array = PackedVector3Array()
	local_corners.resize(9 * (WY + 1) * 9)
	var local_ok: PackedByteArray = PackedByteArray()
	local_ok.resize(9 * (WY + 1) * 9)

	var layers: Array = []
	layers.resize(WY)

	for y in range(WY):
		if (mask & (1 << y)) == 0:
			continue
		var st_body: SurfaceTool = SurfaceTool.new()
		st_body.begin(Mesh.PRIMITIVE_TRIANGLES)
		var body_tris: int = 0

		var st_cap: SurfaceTool = SurfaceTool.new()
		st_cap.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cap_tris: int = 0

		var fully_solid_cap: bool = (y < WY - 1)
		if fully_solid_cap:
			for bx in range(x_start - 1, x_end + 1):
				for bz in range(z_start - 1, z_end + 1):
					var bv: int = _job_get_voxel(vox_3x3, base_cx, base_cz, bx, y, bz)
					if bv == GameConstants.VoxelType.AIR or bv == GameConstants.VoxelType.BUILT_RAMP or not _job_is_solid(vox_3x3, base_cx, base_cz, bx, y + 1, bz):
						fully_solid_cap = false
						break
				if not fully_solid_cap:
					break
		if fully_solid_cap:
			var rep_v: int = _job_get_voxel(vox_3x3, base_cx, base_cz, x_start, y, z_start)
			var cc: Color = _job_cap_color(rep_v)
			var fy_top: float = float(y + 1)
			_job_add_quad(
				st_cap,
				Vector3(0.0, fy_top, 0.0),
				Vector3(float(CS), fy_top, 0.0),
				Vector3(float(CS), fy_top, float(CS)),
				Vector3(0.0, fy_top, float(CS)),
				cc, cc, cc, cc
			)
			st_cap.index()
			layers[y] = {"body_arrays": [], "cap_arrays": st_cap.commit_to_arrays(), "body_tris": 0, "cap_tris": 2}
			continue

		var merged_top: PackedByteArray = PackedByteArray()
		merged_top.resize(CS_SQ)
		if y >= GameConstants.SURFACE_Y - 1:
			var eligible: PackedByteArray = PackedByteArray()
			eligible.resize(CS_SQ)
			for lx in range(CS):
				var wx_e: int = x_start + lx
				for lz in range(CS):
					var wz_e: int = z_start + lz
					if _job_get_voxel(vox_3x3, base_cx, base_cz, wx_e, y, wz_e) != GameConstants.VoxelType.TOPSOIL or _job_is_solid(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e):
						continue
					if not (_job_is_flat_topsoil_corner(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e) and _job_is_flat_topsoil_corner(vox_3x3, base_cx, base_cz, wx_e + 1, y + 1, wz_e) and _job_is_flat_topsoil_corner(vox_3x3, base_cx, base_cz, wx_e + 1, y + 1, wz_e + 1) and _job_is_flat_topsoil_corner(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e + 1)):
						continue
					if _job_ao_fast(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, -1) < 0.99 or _job_ao_fast(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, -1) < 0.99 or _job_ao_fast(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e, 1, 0, 0, 0, 0, 1) < 0.99 or _job_ao_fast(vox_3x3, base_cx, base_cz, wx_e, y + 1, wz_e, -1, 0, 0, 0, 0, 1) < 0.99:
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
							var tc: Color = _job_voxel_color(GameConstants.VoxelType.TOPSOIL, x_start + mx, y, z_start + mz, Vector3i(0, 1, 0), p_seed)
							cr += tc.r; cg += tc.g; cb += tc.b; cnt += 1
					var avg_c: Color = Color(cr / float(cnt), cg / float(cnt), cb / float(cnt))
					var fy_g: float = float(y + 1)
					_job_add_quad(
						st_body,
						Vector3(float(lx), fy_g, float(lz)),
						Vector3(float(lx + rw), fy_g, float(lz)),
						Vector3(float(lx + rw), fy_g, float(lz + rh)),
						Vector3(float(lx), fy_g, float(lz + rh)),
						avg_c, avg_c, avg_c, avg_c
					)
					body_tris += 2

		var merged_cap: PackedByteArray = PackedByteArray()
		merged_cap.resize(CS_SQ)
		if y < WY - 1:
			var cap_el: PackedByteArray = PackedByteArray()
			cap_el.resize(CS_SQ)
			for lx in range(CS):
				var wx_c: int = x_start + lx
				for lz in range(CS):
					var wz_c: int = z_start + lz
					var vtc: int = _job_get_voxel(vox_3x3, base_cx, base_cz, wx_c, y, wz_c)
					if vtc == GameConstants.VoxelType.AIR or vtc == GameConstants.VoxelType.BUILT_RAMP or not _job_is_solid(vox_3x3, base_cx, base_cz, wx_c, y + 1, wz_c):
						continue
					var ok_c: bool = true
					for nx in range(wx_c - 1, wx_c + 2):
						for nz in range(wz_c - 1, wz_c + 2):
							if not _job_is_solid(vox_3x3, base_cx, base_cz, nx, y, nz) or not _job_is_solid(vox_3x3, base_cx, base_cz, nx, y + 1, nz):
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
					var rep_vc: int = _job_get_voxel(vox_3x3, base_cx, base_cz, x_start + lx, y, z_start + lz)
					var rw_c: int = 1
					while lx + rw_c < CS and cap_el[(lx + rw_c) + lz * CS] != 0 and merged_cap[(lx + rw_c) + lz * CS] == 0 and _job_get_voxel(vox_3x3, base_cx, base_cz, x_start + lx + rw_c, y, z_start + lz) == rep_vc:
						rw_c += 1
					var rh_c: int = 1
					var can_gc: bool = true
					while lz + rh_c < CS and can_gc:
						for tx in range(lx, lx + rw_c):
							var ti: int = tx + (lz + rh_c) * CS
							if cap_el[ti] == 0 or merged_cap[ti] != 0 or _job_get_voxel(vox_3x3, base_cx, base_cz, x_start + tx, y, z_start + lz + rh_c) != rep_vc:
								can_gc = false
								break
						if can_gc:
							rh_c += 1
					for mz in range(lz, lz + rh_c):
						for mx in range(lx, lx + rw_c):
							merged_cap[mx + mz * CS] = 1
					var cc_g: Color = _job_cap_color(rep_vc)
					var fy_cg: float = float(y + 1)
					_job_add_quad(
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
				var vtype: int = _job_get_voxel(vox_3x3, base_cx, base_cz, x, y, z)
				if vtype == GameConstants.VoxelType.AIR:
					continue

				if vtype == GameConstants.VoxelType.BUILT_RAMP:
					body_tris += _job_add_ramp_block(st_body, x, y, z, origin, p_seed)
					continue

				var li: int = (x - x_start) + (z - z_start) * CS
				var open_top: bool = not _job_is_solid(vox_3x3, base_cx, base_cz, x, y + 1, z)
				var need_top: bool = open_top and merged_top[li] == 0
				var need_cap: bool = (not open_top) and merged_cap[li] == 0
				var open_px: bool = not _job_is_solid(vox_3x3, base_cx, base_cz, x + 1, y, z)
				var open_nx: bool = not _job_is_solid(vox_3x3, base_cx, base_cz, x - 1, y, z)
				var open_pz: bool = not _job_is_solid(vox_3x3, base_cx, base_cz, x, y, z + 1)
				var open_nz: bool = not _job_is_solid(vox_3x3, base_cx, base_cz, x, y, z - 1)
				if not (need_top or need_cap or open_px or open_nx or open_pz or open_nz):
					continue

				var c000: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x, y, z, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c100: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x + 1, y, z, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c101: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x + 1, y, z + 1, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c001: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x, y, z + 1, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c010: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x, y + 1, z, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c110: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x + 1, y + 1, z, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c111: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x + 1, y + 1, z + 1, p_seed, x_start, z_start, local_corners, local_ok) - origin
				var c011: Vector3 = _job_corner_pos(vox_3x3, base_cx, base_cz, x, y + 1, z + 1, p_seed, x_start, z_start, local_corners, local_ok) - origin

				if need_top:
					var col: Color = _job_voxel_color(vtype, x, y, z, Vector3i(0, 1, 0), p_seed)
					var a0: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y + 1, z, -1, 0, 0, 0, 0, -1)
					var a1: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y + 1, z, 1, 0, 0, 0, 0, -1)
					var a2: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y + 1, z, 1, 0, 0, 0, 0, 1)
					var a3: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y + 1, z, -1, 0, 0, 0, 0, 1)
					_job_add_quad(st_body, c010, c110, c111, c011, col * a0, col * a1, col * a2, col * a3)
					body_tris += 2
				elif need_cap:
					var cap_col: Color = _job_cap_color(vtype)
					_job_add_quad(st_cap, c010, c110, c111, c011, cap_col, cap_col, cap_col, cap_col)
					cap_tris += 2

				if open_px:
					var col_px: Color = _job_voxel_color(vtype, x, y, z, Vector3i(1, 0, 0), p_seed)
					var p0: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x + 1, y, z, 0, 1, 0, 0, 0, 1)
					var p1: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x + 1, y, z, 0, 1, 0, 0, 0, -1)
					var p2: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x + 1, y, z, 0, -1, 0, 0, 0, -1)
					var p3: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x + 1, y, z, 0, -1, 0, 0, 0, 1)
					_job_add_quad(st_body, c111, c110, c100, c101, col_px * p0, col_px * p1, col_px * p2, col_px * p3)
					body_tris += 2

				if open_nx:
					var col_nx: Color = _job_voxel_color(vtype, x, y, z, Vector3i(-1, 0, 0), p_seed)
					var n0: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x - 1, y, z, 0, 1, 0, 0, 0, -1)
					var n1: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x - 1, y, z, 0, 1, 0, 0, 0, 1)
					var n2: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x - 1, y, z, 0, -1, 0, 0, 0, 1)
					var n3: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x - 1, y, z, 0, -1, 0, 0, 0, -1)
					_job_add_quad(st_body, c010, c011, c001, c000, col_nx * n0, col_nx * n1, col_nx * n2, col_nx * n3)
					body_tris += 2

				if open_pz:
					var col_pz: Color = _job_voxel_color(vtype, x, y, z, Vector3i(0, 0, 1), p_seed)
					var z0: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z + 1, -1, 0, 0, 0, 1, 0)
					var z1: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z + 1, 1, 0, 0, 0, 1, 0)
					var z2: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z + 1, 1, 0, 0, 0, -1, 0)
					var z3: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z + 1, -1, 0, 0, 0, -1, 0)
					_job_add_quad(st_body, c011, c111, c101, c001, col_pz * z0, col_pz * z1, col_pz * z2, col_pz * z3)
					body_tris += 2

				if open_nz:
					var col_nz: Color = _job_voxel_color(vtype, x, y, z, Vector3i(0, 0, -1), p_seed)
					var m0: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z - 1, 1, 0, 0, 0, 1, 0)
					var m1: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z - 1, -1, 0, 0, 0, 1, 0)
					var m2: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z - 1, -1, 0, 0, 0, -1, 0)
					var m3: float = _job_ao_fast(vox_3x3, base_cx, base_cz, x, y, z - 1, 1, 0, 0, 0, -1, 0)
					_job_add_quad(st_body, c110, c010, c000, c100, col_nz * m0, col_nz * m1, col_nz * m2, col_nz * m3)
					body_tris += 2

		var b_arr: Array = []
		if body_tris > 0:
			st_body.index()
			b_arr = st_body.commit_to_arrays()
		var c_arr: Array = []
		if cap_tris > 0:
			st_cap.index()
			c_arr = st_cap.commit_to_arrays()
		layers[y] = {"body_arrays": b_arr, "cap_arrays": c_arr, "body_tris": body_tris, "cap_tris": cap_tris}

	job["local_corners"] = local_corners
	job["local_ok"] = local_ok
	job["layers"] = layers

func _mesh_batch_worker(idx: int, jobs: Array[Dictionary]) -> void:
	_mesh_chunk_job(jobs[idx])

func _commit_chunk_mesh_job(job: Dictionary) -> bool:
	var cx: int = int(job["cx"])
	var cz: int = int(job["cz"])
	var ch: VoxelChunk = chunk_map.get(Vector2i(cx, cz), null) as VoxelChunk
	if ch != null:
		ch.is_meshing_async = false
	if int(job["epoch"]) != _world_gen_epoch or ch == null or not is_instance_valid(ch):
		return false

	var layers: Array = job["layers"] as Array
	for y in range(layers.size()):
		var ldata: Variant = layers[y]
		if ldata == null:
			continue
		var ld: Dictionary = ldata as Dictionary
		var b_arr: Array = ld["body_arrays"] as Array
		var c_arr: Array = ld["cap_arrays"] as Array
		if not b_arr.is_empty():
			var bm: ArrayMesh = ArrayMesh.new()
			bm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b_arr)
			ch.body_meshes[y].mesh = bm
		else:
			ch.body_meshes[y].mesh = null
		if not c_arr.is_empty():
			var cm: ArrayMesh = ArrayMesh.new()
			cm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, c_arr)
			ch.cap_meshes[y].mesh = cm
		else:
			ch.cap_meshes[y].mesh = null
		ch.set_layer_vram_bytes(y, int(ld["body_tris"]), int(ld["cap_tris"]))

	if job.has("local_corners") and job.has("local_ok"):
		var lc: PackedVector3Array = job["local_corners"] as PackedVector3Array
		var lok: PackedByteArray = job["local_ok"] as PackedByteArray
		var copied_any: bool = false
		for gy in range(WY + 1):
			var src_y: int = gy * 81
			var dst_y: int = gy * CS_SQ
			for lz in range(CS):
				var src_z: int = src_y + lz * 9
				var dst_z: int = dst_y + lz * CS
				for lx in range(CS):
					if lok[src_z + lx] != 0:
						ch.corner_y[dst_z + lx] = lc[src_z + lx].y
						ch.corner_y_ok[dst_z + lx] = 1
						copied_any = true
		if copied_any and not _snap_cy_full_rebuild:
			_snap_cy_dirty_coords[ch.chunk_coord] = true

	ch.is_built = true
	if ch.mesh_gen_id == int(job["mesh_gen_id"]):
		ch.is_dirty = false
		ch.dirty_layers_mask = 0
	else:
		ch.is_dirty = true
		_has_pending_builds = true
	ch.recalculate_vram_estimate()
	ch.touch_lru()
	ch.apply_visibility(ch.is_active, current_slice_y, show_chunk_borders)
	return true

func _wait_async_job_for(cx: int, cz: int) -> void:
	for ji in range(_async_mesh_jobs.size() - 1, -1, -1):
		var j: Dictionary = _async_mesh_jobs[ji]
		if int(j["cx"]) == cx and int(j["cz"]) == cz:
			WorkerThreadPool.wait_for_task_completion(int(j["task_id"]))
			_async_mesh_jobs.remove_at(ji)
			var ch_w: VoxelChunk = chunk_map.get(Vector2i(cx, cz), null) as VoxelChunk
			if ch_w != null:
				ch_w.is_meshing_async = false

func flush_async_mesh_jobs(commit: bool = true) -> int:
	var count: int = 0
	for j in _async_mesh_jobs:
		WorkerThreadPool.wait_for_task_completion(int(j["task_id"]))
		if commit:
			if _commit_chunk_mesh_job(j):
				total_async_meshes_committed += 1
				count += 1
		else:
			var ch_f: VoxelChunk = chunk_map.get(Vector2i(int(j["cx"]), int(j["cz"])), null) as VoxelChunk
			if ch_f != null:
				ch_f.is_meshing_async = false
	_async_mesh_jobs.clear()
	return count

func rebuild_chunk(cx: int, cz: int) -> void:
	_wait_async_job_for(cx, cz)
	var job: Dictionary = _prepare_chunk_mesh_job(cx, cz)
	_mesh_chunk_job(job)
	_commit_chunk_mesh_job(job)

func rebuild_chunks_parallel(coords: Array[Vector2i]) -> int:
	if coords.is_empty():
		return 0
	var missing: Array[Vector2i] = []
	var seen_m: Dictionary = {}
	for c in coords:
		_wait_async_job_for(c.x, c.y)
		for dcz in range(-1, 2):
			for dcx in range(-1, 2):
				var nk: Vector2i = Vector2i(c.x + dcx, c.y + dcz)
				if not seen_m.has(nk) and not chunk_map.has(nk):
					seen_m[nk] = true
					missing.append(nk)
	if not missing.is_empty():
		ensure_chunks_batch_parallel(missing)

	var jobs: Array[Dictionary] = []
	for c in coords:
		jobs.append(_prepare_chunk_mesh_job(c.x, c.y))

	if jobs.size() >= 2:
		var gid: int = WorkerThreadPool.add_group_task(_mesh_batch_worker.bind(jobs), jobs.size(), -1, true)
		WorkerThreadPool.wait_for_group_task_completion(gid)
		total_parallel_mesh_batches += 1
	else:
		_mesh_chunk_job(jobs[0])

	var built: int = 0
	for j in jobs:
		if _commit_chunk_mesh_job(j):
			built += 1
	return built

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
		if ch.is_built and not ch.is_active and not ch.is_meshing_async:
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
