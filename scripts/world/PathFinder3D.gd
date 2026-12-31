class_name PathFinder3D
extends RefCounted

const WX: int = GameConstants.WORLD_X
const WY: int = GameConstants.WORLD_Y
const WZ: int = GameConstants.WORLD_Z
const STRIDE_Y: int = WX * WZ
const TOTAL_CELLS: int = WX * WY * WZ

var world: VoxelWorld

# Flat stamped A* buffers (zero Dictionary hashing or array clears per search!)
var _visit_stamp: PackedInt32Array
var _closed_stamp: PackedInt32Array
var _g_arr: PackedFloat32Array
var _came_from: PackedInt32Array
var _search_id: int = 0

# Binary min-heap buffers
var _heap_idx: PackedInt32Array
var _heap_f: PackedFloat32Array
var _heap_size: int = 0

# Shared route cache invalidated automatically on terrain edits
var _route_cache: Dictionary = {} # Vector2i(start_flat, goal_flat) -> Array[Vector3i]
var _cached_terrain_ver: int = -1
const MAX_CACHE_ENTRIES: int = 512
const HEURISTIC_WEIGHT: float = 1.25

const CARDINAL_XZ: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
]

const DIAGONAL_XZ: Array[Vector2i] = [
	Vector2i(1, 1),
	Vector2i(1, -1),
	Vector2i(-1, 1),
	Vector2i(-1, -1),
]

func _init(p_world: VoxelWorld) -> void:
	world = p_world
	_visit_stamp = PackedInt32Array()
	_visit_stamp.resize(TOTAL_CELLS)
	_closed_stamp = PackedInt32Array()
	_closed_stamp.resize(TOTAL_CELLS)
	_g_arr = PackedFloat32Array()
	_g_arr.resize(TOTAL_CELLS)
	_came_from = PackedInt32Array()
	_came_from.resize(TOTAL_CELLS)
	_heap_idx = PackedInt32Array()
	_heap_idx.resize(2048)
	_heap_f = PackedFloat32Array()
	_heap_f.resize(2048)

func _flat(x: int, y: int, z: int) -> int:
	return x + z * WX + y * STRIDE_Y

func _unflat(idx: int) -> Vector3i:
	var y: int = idx / STRIDE_Y
	var rem: int = idx - y * STRIDE_Y
	var z: int = rem / WX
	var x: int = rem - z * WX
	return Vector3i(x, y, z)

func _is_walkable_xyz(x: int, y: int, z: int) -> bool:
	if x < 0 or x >= WX or y <= 0 or y >= WY or z < 0 or z >= WZ:
		return false
	var vt: int = int(world.voxels[x + z * WX + y * STRIDE_Y])
	if vt == GameConstants.VoxelType.BUILT_RAMP:
		return true
	if vt == GameConstants.VoxelType.AIR:
		var below: int = int(world.voxels[x + z * WX + (y - 1) * STRIDE_Y])
		return below != GameConstants.VoxelType.AIR
	return false

func is_walkable(cell: Vector3i) -> bool:
	return _is_walkable_xyz(cell.x, cell.y, cell.z)

func get_ant_stand_height(cell: Vector3i) -> float:
	if world != null:
		return world.get_exact_floor_y(float(cell.x) + 0.5, float(cell.z) + 0.5, cell.y)
	return float(cell.y)

func cell_to_world_pos(cell: Vector3i) -> Vector3:
	return Vector3(float(cell.x) + 0.5, get_ant_stand_height(cell), float(cell.z) + 0.5)

func world_to_cell(pos: Vector3) -> Vector3i:
	return Vector3i(
		clampi(int(floorf(pos.x)), 0, WX - 1),
		clampi(int(floorf(pos.y)), 0, WY - 1),
		clampi(int(floorf(pos.z)), 0, WZ - 1)
	)

func find_nearest_walkable(target: Vector3i, max_radius: int = 3) -> Vector3i:
	if _is_walkable_xyz(target.x, target.y, target.z):
		return target
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_dist: int = 999999
	for r in range(1, max_radius + 1):
		for dy in range(-1, 2):
			for dx in range(-r, r + 1):
				for dz in range(-r, r + 1):
					if absi(dx) != r and absi(dz) != r and dy == 0:
						continue
					var nx: int = target.x + dx
					var ny: int = target.y + dy
					var nz: int = target.z + dz
					if _is_walkable_xyz(nx, ny, nz):
						var d: int = dx * dx + dy * dy + dz * dz
						if d < best_dist:
							best_dist = d
							best = Vector3i(nx, ny, nz)
		if best.x >= 0:
			return best
	return best

func has_any_adjacent_walkable(target: Vector3i, allow_above: bool = true) -> bool:
	for d in CARDINAL_XZ:
		for dy in range(-1, 2):
			if _is_walkable_xyz(target.x + d.x, target.y + dy, target.z + d.y):
				return true
	if allow_above and _is_walkable_xyz(target.x, target.y + 1, target.z):
		return true
	for d2 in DIAGONAL_XZ:
		for dy2 in range(-1, 2):
			if _is_walkable_xyz(target.x + d2.x, target.y + dy2, target.z + d2.y):
				return true
	return false

func find_adjacent_walkable(target: Vector3i, from_cell: Vector3i, exclude_target: bool = true, occupied_stands: Dictionary = {}, allow_above: bool = false) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_score: float = INF

	for d in CARDINAL_XZ:
		for dy in range(-1, 2):
			var cand: Vector3i = Vector3i(target.x + d.x, target.y + dy, target.z + d.y)
			if exclude_target and cand == target:
				continue
			if not _is_walkable_xyz(cand.x, cand.y, cand.z):
				continue
			var occ: int = int(occupied_stands.get(cand, 0))
			var score: float = Vector3(cand - from_cell).length() + float(absi(dy)) * 0.45 + float(occ) * 4.5
			if score < best_score:
				best_score = score
				best = cand

	if best.x >= 0:
		return best

	for d2 in DIAGONAL_XZ:
		for dy2 in range(-1, 2):
			var cand2: Vector3i = Vector3i(target.x + d2.x, target.y + dy2, target.z + d2.y)
			if exclude_target and cand2 == target:
				continue
			if not _is_walkable_xyz(cand2.x, cand2.y, cand2.z):
				continue
			var occ2: int = int(occupied_stands.get(cand2, 0))
			var s2: float = Vector3(cand2 - from_cell).length() + 1.0 + float(absi(dy2)) * 0.5 + float(occ2) * 4.5
			if s2 < best_score:
				best_score = s2
				best = cand2
	if best.x >= 0:
		return best

	if allow_above:
		var above: Vector3i = Vector3i(target.x, target.y + 1, target.z)
		if _is_walkable_xyz(above.x, above.y, above.z):
			return above
	return best

# Binary min-heap push/pop
func _heap_push(cell_idx: int, f_val: float) -> void:
	if _heap_size >= _heap_idx.size():
		_heap_idx.resize(_heap_idx.size() * 2)
		_heap_f.resize(_heap_f.size() * 2)
	var i: int = _heap_size
	_heap_size += 1
	while i > 0:
		var p: int = (i - 1) >> 1
		if _heap_f[p] <= f_val:
			break
		_heap_idx[i] = _heap_idx[p]
		_heap_f[i] = _heap_f[p]
		i = p
	_heap_idx[i] = cell_idx
	_heap_f[i] = f_val

func _heap_pop() -> int:
	var result: int = _heap_idx[0]
	_heap_size -= 1
	if _heap_size > 0:
		var last_idx: int = _heap_idx[_heap_size]
		var last_f: float = _heap_f[_heap_size]
		var i: int = 0
		var half: int = _heap_size >> 1
		while i < half:
			var left: int = (i << 1) + 1
			var right: int = left + 1
			var smallest: int = left
			if right < _heap_size and _heap_f[right] < _heap_f[left]:
				smallest = right
			if last_f <= _heap_f[smallest]:
				break
			_heap_idx[i] = _heap_idx[smallest]
			_heap_f[i] = _heap_f[smallest]
			i = smallest
		_heap_idx[i] = last_idx
		_heap_f[i] = last_f
	return result

func _try_relax(cur_idx: int, cur_g: float, nx: int, ny: int, nz: int, gx: int, gy: int, gz: int, move_cost: float, stamp: int) -> void:
	if not _is_walkable_xyz(nx, ny, nz):
		return
	var nb_idx: int = nx + nz * WX + ny * STRIDE_Y
	if _closed_stamp[nb_idx] == stamp:
		return
	var cost: float = move_cost
	if int(world.voxels[nb_idx]) == GameConstants.VoxelType.BUILT_RAMP:
		cost *= 0.90
	var tent_g: float = cur_g + cost
	if _visit_stamp[nb_idx] != stamp or tent_g < _g_arr[nb_idx]:
		_visit_stamp[nb_idx] = stamp
		_came_from[nb_idx] = cur_idx
		_g_arr[nb_idx] = tent_g
		var h: float = (float(absi(nx - gx) + absi(nz - gz)) + float(absi(ny - gy)) * 1.45) * HEURISTIC_WEIGHT
		_heap_push(nb_idx, tent_g + h)

func clear_cache() -> void:
	_route_cache.clear()

func find_path(start_in: Vector3i, goal_in: Vector3i, max_nodes: int = 1000) -> Array[Vector3i]:
	var start: Vector3i = start_in if _is_walkable_xyz(start_in.x, start_in.y, start_in.z) else find_nearest_walkable(start_in, 2)
	var goal: Vector3i = goal_in if _is_walkable_xyz(goal_in.x, goal_in.y, goal_in.z) else find_nearest_walkable(goal_in, 2)
	var empty: Array[Vector3i] = []
	if start.x < 0 or goal.x < 0:
		return empty
	if start == goal:
		return [goal]

	# Automatic route cache invalidation when terrain changes
	var tver: int = world.terrain_version
	if tver != _cached_terrain_ver:
		_route_cache.clear()
		_cached_terrain_ver = tver

	var start_idx: int = _flat(start.x, start.y, start.z)
	var goal_idx: int = _flat(goal.x, goal.y, goal.z)
	var full_key: Vector2i = Vector2i(start_idx, goal_idx)
	if _route_cache.has(full_key):
		return (_route_cache[full_key] as Array[Vector3i]).duplicate()

	# Two-leg portal split for Underground <-> Surface trips so south-side surface targets never dead-end underground!
	var start_sub: bool = start.y < GameConstants.SURFACE_Y
	var goal_sub: bool = goal.y < GameConstants.SURFACE_Y
	if start_sub != goal_sub:
		var portal: Vector3i = GameConstants.ENTRANCE_POS
		if _is_walkable_xyz(portal.x, portal.y, portal.z) and start != portal and goal != portal:
			var leg1: Array[Vector3i] = _find_path_single(start, portal, 550)
			if not leg1.is_empty():
				var leg2: Array[Vector3i] = _find_path_single(portal, goal, 950)
				if not leg2.is_empty():
					var combined: Array[Vector3i] = leg1.duplicate()
					for i in range(1, leg2.size()):
						combined.append(leg2[i])
					if _route_cache.size() >= MAX_CACHE_ENTRIES:
						_route_cache.clear()
					_route_cache[full_key] = combined.duplicate()
					return combined

	return _find_path_single(start, goal, max_nodes)

func _find_path_single(start: Vector3i, goal: Vector3i, max_nodes: int) -> Array[Vector3i]:
	var empty: Array[Vector3i] = []
	if start == goal:
		return [goal]

	var start_idx: int = _flat(start.x, start.y, start.z)
	var goal_idx: int = _flat(goal.x, goal.y, goal.z)
	var cache_key: Vector2i = Vector2i(start_idx, goal_idx)
	if _route_cache.has(cache_key):
		return (_route_cache[cache_key] as Array[Vector3i]).duplicate()

	_search_id += 1
	if _search_id > 2000000000:
		_visit_stamp.fill(0)
		_closed_stamp.fill(0)
		_search_id = 1
	var stamp: int = _search_id

	_heap_size = 0
	_visit_stamp[start_idx] = stamp
	_g_arr[start_idx] = 0.0
	_came_from[start_idx] = -1
	var start_h: float = (float(absi(start.x - goal.x) + absi(start.z - goal.z)) + float(absi(start.y - goal.y)) * 1.45) * HEURISTIC_WEIGHT
	_heap_push(start_idx, start_h)

	var gx: int = goal.x
	var gy: int = goal.y
	var gz: int = goal.z
	var voxels: PackedByteArray = world.voxels

	var iterations: int = 0
	while _heap_size > 0 and iterations < max_nodes:
		iterations += 1
		var cur_idx: int = _heap_pop()
		if _closed_stamp[cur_idx] == stamp:
			continue
		if cur_idx == goal_idx:
			var path: Array[Vector3i] = _reconstruct_path(cur_idx)
			if _route_cache.size() >= MAX_CACHE_ENTRIES:
				_route_cache.clear()
			_route_cache[cache_key] = path.duplicate()
			return path

		_closed_stamp[cur_idx] = stamp
		var cur_g: float = _g_arr[cur_idx]

		var cy: int = cur_idx / STRIDE_Y
		var rem: int = cur_idx - cy * STRIDE_Y
		var cz: int = rem / WX
		var cx: int = rem - cz * WX

		var headroom_clear: bool = (cy + 1 < WY) and (int(voxels[cx + cz * WX + (cy + 1) * STRIDE_Y]) == GameConstants.VoxelType.AIR or int(voxels[cx + cz * WX + (cy + 1) * STRIDE_Y]) == GameConstants.VoxelType.BUILT_RAMP)

		# Cardinal + step up/down inline
		# +X
		if cx + 1 < WX:
			_try_relax(cur_idx, cur_g, cx + 1, cy, cz, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(cur_idx, cur_g, cx + 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not GameConstants.is_voxel_solid(int(voxels[(cx + 1) + cz * WX + cy * STRIDE_Y])):
				_try_relax(cur_idx, cur_g, cx + 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)
		# -X
		if cx > 0:
			_try_relax(cur_idx, cur_g, cx - 1, cy, cz, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(cur_idx, cur_g, cx - 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not GameConstants.is_voxel_solid(int(voxels[(cx - 1) + cz * WX + cy * STRIDE_Y])):
				_try_relax(cur_idx, cur_g, cx - 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)
		# +Z
		if cz + 1 < WZ:
			_try_relax(cur_idx, cur_g, cx, cy, cz + 1, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(cur_idx, cur_g, cx, cy + 1, cz + 1, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not GameConstants.is_voxel_solid(int(voxels[cx + (cz + 1) * WX + cy * STRIDE_Y])):
				_try_relax(cur_idx, cur_g, cx, cy - 1, cz + 1, gx, gy, gz, 1.32, stamp)
		# -Z
		if cz > 0:
			_try_relax(cur_idx, cur_g, cx, cy, cz - 1, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(cur_idx, cur_g, cx, cy + 1, cz - 1, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not GameConstants.is_voxel_solid(int(voxels[cx + (cz - 1) * WX + cy * STRIDE_Y])):
				_try_relax(cur_idx, cur_g, cx, cy - 1, cz - 1, gx, gy, gz, 1.32, stamp)

		# Unobstructed diagonals at dy=0
		var y_off: int = cy * STRIDE_Y
		var z_off: int = cz * WX
		var open_px: bool = (cx + 1 < WX) and not GameConstants.is_voxel_solid(int(voxels[(cx + 1) + z_off + y_off]))
		var open_nx: bool = (cx > 0) and not GameConstants.is_voxel_solid(int(voxels[(cx - 1) + z_off + y_off]))
		var open_pz: bool = (cz + 1 < WZ) and not GameConstants.is_voxel_solid(int(voxels[cx + (cz + 1) * WX + y_off]))
		var open_nz: bool = (cz > 0) and not GameConstants.is_voxel_solid(int(voxels[cx + (cz - 1) * WX + y_off]))

		if open_px and open_pz:
			_try_relax(cur_idx, cur_g, cx + 1, cy, cz + 1, gx, gy, gz, 1.414, stamp)
		if open_px and open_nz:
			_try_relax(cur_idx, cur_g, cx + 1, cy, cz - 1, gx, gy, gz, 1.414, stamp)
		if open_nx and open_pz:
			_try_relax(cur_idx, cur_g, cx - 1, cy, cz + 1, gx, gy, gz, 1.414, stamp)
		if open_nx and open_nz:
			_try_relax(cur_idx, cur_g, cx - 1, cy, cz - 1, gx, gy, gz, 1.414, stamp)

	if _heap_size == 0 or max_nodes >= 700:
		if _route_cache.size() >= MAX_CACHE_ENTRIES:
			_route_cache.clear()
		_route_cache[cache_key] = empty
	return empty

func _reconstruct_path(end_idx: int) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	var cur: int = end_idx
	while cur >= 0:
		path.push_front(_unflat(cur))
		cur = _came_from[cur]
	return path
