class_name PathFinder3D
extends RefCounted

const WY: int = GameConstants.WORLD_Y
const WIN_XZ: int = 128
const WIN_HALF: int = 64
const STRIDE_Y: int = WIN_XZ * WIN_XZ
const TOTAL_CELLS: int = WIN_XZ * WY * WIN_XZ

var world: VoxelWorld

# Sliding stamped A* window buffers (supports infinite XZ world with zero allocations per search!)
var _win_ox: int = 0
var _win_oz: int = 0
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
var _route_cache: Dictionary = {} # String key -> Array[Vector3i]
var _cached_terrain_ver: int = -1
const MAX_CACHE_ENTRIES: int = 512
const HEURISTIC_WEIGHT: float = 1.25
const CS: int = GameConstants.CHUNK_SIZE
const CS_SQ: int = CS * CS
const MAX_ASYNC_WORKERS: int = 4
const MAX_PENDING_REQUESTS: int = 32

class PathWorker extends RefCounted:
	var _win_ox: int = 0
	var _win_oz: int = 0
	var _visit_stamp: PackedInt32Array
	var _closed_stamp: PackedInt32Array
	var _g_arr: PackedFloat32Array
	var _came_from: PackedInt32Array
	var _search_id: int = 0
	var _heap_idx: PackedInt32Array
	var _heap_f: PackedFloat32Array
	var _heap_size: int = 0
	var _wc_cx: PackedInt32Array
	var _wc_cz: PackedInt32Array
	var _wc_vox: Array = [null, null, null, null]

	func _init() -> void:
		_visit_stamp.resize(TOTAL_CELLS)
		_closed_stamp.resize(TOTAL_CELLS)
		_g_arr.resize(TOTAL_CELLS)
		_came_from.resize(TOTAL_CELLS)
		_heap_idx.resize(2048)
		_heap_f.resize(2048)
		_wc_cx = PackedInt32Array([999999, 999999, 999999, 999999])
		_wc_cz = PackedInt32Array([999999, 999999, 999999, 999999])

	func _reset_chunk_cache() -> void:
		_wc_cx[0] = 999999; _wc_cx[1] = 999999; _wc_cx[2] = 999999; _wc_cx[3] = 999999
		_wc_cz[0] = 999999; _wc_cz[1] = 999999; _wc_cz[2] = 999999; _wc_cz[3] = 999999
		_wc_vox[0] = null; _wc_vox[1] = null; _wc_vox[2] = null; _wc_vox[3] = null

	func _snap_get_voxel(snap: Dictionary, x: int, y: int, z: int) -> int:
		if y < 0 or y >= WY:
			return GameConstants.VoxelType.AIR
		var cx: int = x >> 3
		var cz: int = z >> 3
		var slot: int = (cx & 1) | ((cz & 1) << 1)
		var vox_arr: Variant
		if _wc_cx[slot] == cx and _wc_cz[slot] == cz:
			vox_arr = _wc_vox[slot]
		else:
			vox_arr = snap.get(Vector2i(cx, cz), null)
			_wc_cx[slot] = cx
			_wc_cz[slot] = cz
			_wc_vox[slot] = vox_arr
		if vox_arr == null:
			return GameConstants.VoxelType.AIR
		return int((vox_arr as PackedByteArray)[(x & 7) + (z & 7) * CS + y * CS_SQ])

	func _snap_is_solid(snap: Dictionary, x: int, y: int, z: int) -> bool:
		var vt: int = _snap_get_voxel(snap, x, y, z)
		return vt != 0 and vt != 10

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

	func _try_relax(snap: Dictionary, cur_idx: int, cur_g: float, nx: int, ny: int, nz: int, gx: int, gy: int, gz: int, move_cost: float, stamp: int) -> void:
		if ny <= 0 or ny >= WY:
			return
		var lx: int = nx - _win_ox
		var lz: int = nz - _win_oz
		if lx < 0 or lx >= WIN_XZ or lz < 0 or lz >= WIN_XZ:
			return
		var nb_idx: int = lx + lz * WIN_XZ + ny * STRIDE_Y
		if _closed_stamp[nb_idx] == stamp:
			return
		var vt: int = _snap_get_voxel(snap, nx, ny, nz)
		var cost: float = move_cost
		if vt == GameConstants.VoxelType.AIR:
			if _snap_get_voxel(snap, nx, ny - 1, nz) == GameConstants.VoxelType.AIR:
				return
		elif vt == GameConstants.VoxelType.BUILT_RAMP:
			cost *= 0.90
		else:
			return
		var tent_g: float = cur_g + cost
		if _visit_stamp[nb_idx] != stamp or tent_g < _g_arr[nb_idx]:
			_visit_stamp[nb_idx] = stamp
			_came_from[nb_idx] = cur_idx
			_g_arr[nb_idx] = tent_g
			var h: float = (float(absi(nx - gx) + absi(nz - gz)) + float(absi(ny - gy)) * 1.45) * HEURISTIC_WEIGHT
			_heap_push(nb_idx, tent_g + h)

	func _reconstruct(end_idx: int) -> Array[Vector3i]:
		var path: Array[Vector3i] = []
		var cur: int = end_idx
		while cur >= 0:
			var y: int = cur / STRIDE_Y
			var rem: int = cur - y * STRIDE_Y
			var lz: int = rem / WIN_XZ
			var lx: int = rem - lz * WIN_XZ
			path.push_front(Vector3i(_win_ox + lx, y, _win_oz + lz))
			cur = _came_from[cur]
		return path

	func solve_single(snap: Dictionary, start: Vector3i, eff_goal: Vector3i, max_nodes: int) -> Array[Vector3i]:
		var empty: Array[Vector3i] = []
		if start == eff_goal:
			return [eff_goal]
		_reset_chunk_cache()
		_win_ox = ((start.x + eff_goal.x) >> 1) - WIN_HALF
		_win_oz = ((start.z + eff_goal.z) >> 1) - WIN_HALF
		var slx: int = start.x - _win_ox
		var slz: int = start.z - _win_oz
		var glx: int = eff_goal.x - _win_ox
		var glz: int = eff_goal.z - _win_oz
		if slx < 0 or slx >= WIN_XZ or slz < 0 or slz >= WIN_XZ or glx < 0 or glx >= WIN_XZ or glz < 0 or glz >= WIN_XZ:
			return empty
		var start_idx: int = slx + slz * WIN_XZ + start.y * STRIDE_Y
		var goal_idx: int = glx + glz * WIN_XZ + eff_goal.y * STRIDE_Y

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
		var start_h: float = (float(absi(start.x - eff_goal.x) + absi(start.z - eff_goal.z)) + float(absi(start.y - eff_goal.y)) * 1.45) * HEURISTIC_WEIGHT
		_heap_push(start_idx, start_h)

		var gx: int = eff_goal.x
		var gy: int = eff_goal.y
		var gz: int = eff_goal.z
		var iterations: int = 0
		while _heap_size > 0 and iterations < max_nodes:
			iterations += 1
			var cur_idx: int = _heap_pop()
			if _closed_stamp[cur_idx] == stamp:
				continue
			if cur_idx == goal_idx:
				return _reconstruct(cur_idx)
			_closed_stamp[cur_idx] = stamp
			var cur_g: float = _g_arr[cur_idx]

			var cy: int = cur_idx / STRIDE_Y
			var rem: int = cur_idx - cy * STRIDE_Y
			var clz: int = rem / WIN_XZ
			var clx: int = rem - clz * WIN_XZ
			var cx: int = _win_ox + clx
			var cz: int = _win_oz + clz

			var headroom_clear: bool = false
			if cy + 1 < WY:
				var hv: int = _snap_get_voxel(snap, cx, cy + 1, cz)
				headroom_clear = (hv == GameConstants.VoxelType.AIR or hv == GameConstants.VoxelType.BUILT_RAMP)

			_try_relax(snap, cur_idx, cur_g, cx + 1, cy, cz, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(snap, cur_idx, cur_g, cx + 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not _snap_is_solid(snap, cx + 1, cy, cz):
				_try_relax(snap, cur_idx, cur_g, cx + 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)

			_try_relax(snap, cur_idx, cur_g, cx - 1, cy, cz, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(snap, cur_idx, cur_g, cx - 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not _snap_is_solid(snap, cx - 1, cy, cz):
				_try_relax(snap, cur_idx, cur_g, cx - 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)

			_try_relax(snap, cur_idx, cur_g, cx, cy, cz + 1, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(snap, cur_idx, cur_g, cx, cy + 1, cz + 1, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not _snap_is_solid(snap, cx, cy, cz + 1):
				_try_relax(snap, cur_idx, cur_g, cx, cy - 1, cz + 1, gx, gy, gz, 1.32, stamp)

			_try_relax(snap, cur_idx, cur_g, cx, cy, cz - 1, gx, gy, gz, 1.0, stamp)
			if headroom_clear:
				_try_relax(snap, cur_idx, cur_g, cx, cy + 1, cz - 1, gx, gy, gz, 1.32, stamp)
			if cy > 0 and not _snap_is_solid(snap, cx, cy, cz - 1):
				_try_relax(snap, cur_idx, cur_g, cx, cy - 1, cz - 1, gx, gy, gz, 1.32, stamp)

			var open_px: bool = not _snap_is_solid(snap, cx + 1, cy, cz)
			var open_nx: bool = not _snap_is_solid(snap, cx - 1, cy, cz)
			var open_pz: bool = not _snap_is_solid(snap, cx, cy, cz + 1)
			var open_nz: bool = not _snap_is_solid(snap, cx, cy, cz - 1)
			if open_px and open_pz:
				_try_relax(snap, cur_idx, cur_g, cx + 1, cy, cz + 1, gx, gy, gz, 1.414, stamp)
			if open_px and open_nz:
				_try_relax(snap, cur_idx, cur_g, cx + 1, cy, cz - 1, gx, gy, gz, 1.414, stamp)
			if open_nx and open_pz:
				_try_relax(snap, cur_idx, cur_g, cx - 1, cy, cz + 1, gx, gy, gz, 1.414, stamp)
			if open_nx and open_nz:
				_try_relax(snap, cur_idx, cur_g, cx - 1, cy, cz - 1, gx, gy, gz, 1.414, stamp)
		return empty

	func solve_with_portal(snap: Dictionary, start: Vector3i, eff_goal: Vector3i, max_nodes: int, use_portal: bool, portal: Vector3i) -> Array[Vector3i]:
		if use_portal:
			var leg1: Array[Vector3i] = solve_single(snap, start, portal, 550)
			if not leg1.is_empty():
				var leg2: Array[Vector3i] = solve_single(snap, portal, eff_goal, 950)
				if not leg2.is_empty():
					var combined: Array[Vector3i] = leg1.duplicate()
					for i in range(1, leg2.size()):
						combined.append(leg2[i])
					return combined
		return solve_single(snap, start, eff_goal, max_nodes)

var async_enabled: bool = true
var _async_workers: Array[PathWorker] = []
var _worker_busy: Array[bool] = []
var _active_jobs: Array[Dictionary] = []
var _pending_requests: Array[Dictionary] = []
var _next_req_id: int = 1
var _async_epoch: int = 0
var total_async_completed: int = 0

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

func _flat_local(lx: int, y: int, lz: int) -> int:
	return lx + lz * WIN_XZ + y * STRIDE_Y

func _unflat_world(idx: int) -> Vector3i:
	var y: int = idx / STRIDE_Y
	var rem: int = idx - y * STRIDE_Y
	var lz: int = rem / WIN_XZ
	var lx: int = rem - lz * WIN_XZ
	return Vector3i(_win_ox + lx, y, _win_oz + lz)

func _is_walkable_xyz(x: int, y: int, z: int) -> bool:
	if y <= 0 or y >= WY:
		return false
	var vt: int = world.get_voxel(x, y, z)
	if vt == GameConstants.VoxelType.BUILT_RAMP:
		return true
	if vt == GameConstants.VoxelType.AIR:
		var below: int = world.get_voxel(x, y - 1, z)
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
		int(floorf(pos.x)),
		clampi(int(floorf(pos.y)), 0, WY - 1),
		int(floorf(pos.z))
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
		if best.y >= 0:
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

	if best.y >= 0:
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
	if best.y >= 0:
		return best

	if allow_above:
		var above: Vector3i = Vector3i(target.x, target.y + 1, target.z)
		if _is_walkable_xyz(above.x, above.y, above.z):
			return above
	return best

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
	if ny <= 0 or ny >= WY:
		return
	var lx: int = nx - _win_ox
	var lz: int = nz - _win_oz
	if lx < 0 or lx >= WIN_XZ or lz < 0 or lz >= WIN_XZ:
		return
	var nb_idx: int = lx + lz * WIN_XZ + ny * STRIDE_Y
	if _closed_stamp[nb_idx] == stamp:
		return
	var vt: int = world.get_voxel(nx, ny, nz)
	var cost: float = move_cost
	if vt == GameConstants.VoxelType.AIR:
		if world.get_voxel(nx, ny - 1, nz) == GameConstants.VoxelType.AIR:
			return
	elif vt == GameConstants.VoxelType.BUILT_RAMP:
		cost *= 0.90
	else:
		return
	var tent_g: float = cur_g + cost
	if _visit_stamp[nb_idx] != stamp or tent_g < _g_arr[nb_idx]:
		_visit_stamp[nb_idx] = stamp
		_came_from[nb_idx] = cur_idx
		_g_arr[nb_idx] = tent_g
		var h: float = (float(absi(nx - gx) + absi(nz - gz)) + float(absi(ny - gy)) * 1.45) * HEURISTIC_WEIGHT
		_heap_push(nb_idx, tent_g + h)

func clear_cache() -> void:
	_route_cache.clear()
	_async_epoch += 1
	_pending_requests.clear()

func try_get_cached_path(start_in: Vector3i, goal_in: Vector3i) -> Dictionary:
	var start: Vector3i = start_in if _is_walkable_xyz(start_in.x, start_in.y, start_in.z) else find_nearest_walkable(start_in, 2)
	var goal: Vector3i = goal_in if _is_walkable_xyz(goal_in.x, goal_in.y, goal_in.z) else find_nearest_walkable(goal_in, 2)
	var empty: Array[Vector3i] = []
	if start.y < 0 or goal.y < 0:
		return {"hit": true, "valid": false, "path": empty}
	if start == goal:
		var single: Array[Vector3i] = [goal]
		return {"hit": true, "valid": true, "path": single}
	var tver: int = world.terrain_version
	if tver != _cached_terrain_ver:
		_route_cache.clear()
		_cached_terrain_ver = tver
	var full_key: String = _cache_key(start, goal)
	if _route_cache.has(full_key):
		var cached: Array[Vector3i] = (_route_cache[full_key] as Array[Vector3i]).duplicate()
		return {"hit": true, "valid": not cached.is_empty(), "path": cached}
	return {"hit": false, "valid": true, "start": start, "goal": goal}

func _ensure_async_workers() -> void:
	if not _async_workers.is_empty():
		return
	for _i in range(MAX_ASYNC_WORKERS):
		_async_workers.append(PathWorker.new())
		_worker_busy.append(false)

func request_path_async(start_in: Vector3i, goal_in: Vector3i, max_nodes: int = 1000) -> int:
	var start: Vector3i = start_in if _is_walkable_xyz(start_in.x, start_in.y, start_in.z) else find_nearest_walkable(start_in, 2)
	var goal: Vector3i = goal_in if _is_walkable_xyz(goal_in.x, goal_in.y, goal_in.z) else find_nearest_walkable(goal_in, 2)
	if start.y < 0 or goal.y < 0:
		return -1
	if _pending_requests.size() >= MAX_PENDING_REQUESTS:
		return -2

	var eff_goal: Vector3i = goal
	if absi(goal.x - start.x) > 105 or absi(goal.z - start.z) > 105:
		var dir2: Vector2 = Vector2(float(goal.x - start.x), float(goal.z - start.z)).normalized()
		var wx: int = start.x + int(round(dir2.x * 80.0))
		var wz: int = start.z + int(round(dir2.y * 80.0))
		eff_goal = world.get_walkable_surface_cell(wx, wz)

	var use_portal: bool = false
	var portal: Vector3i = GameConstants.ENTRANCE_POS
	var start_sub: bool = start.y < GameConstants.SURFACE_Y
	var goal_sub: bool = eff_goal.y < GameConstants.SURFACE_Y
	if start_sub != goal_sub:
		var q: Vector3i = GameConstants.QUEEN_POS
		var d_start_q: int = maxi(absi(start.x - q.x), absi(start.z - q.z))
		var d_goal_q: int = maxi(absi(eff_goal.x - q.x), absi(eff_goal.z - q.z))
		if d_start_q <= 45 or d_goal_q <= 45:
			if _is_walkable_xyz(portal.x, portal.y, portal.z) and start != portal and eff_goal != portal:
				use_portal = true

	# Ensure chunks covering start..eff_goal (and portal) exist on main thread before snapshotting
	var min_cx: int = mini(start.x >> 3, eff_goal.x >> 3) - 1
	var max_cx: int = maxi(start.x >> 3, eff_goal.x >> 3) + 1
	var min_cz: int = mini(start.z >> 3, eff_goal.z >> 3) - 1
	var max_cz: int = maxi(start.z >> 3, eff_goal.z >> 3) + 1
	if use_portal:
		min_cx = mini(min_cx, (portal.x >> 3) - 1)
		max_cx = maxi(max_cx, (portal.x >> 3) + 1)
		min_cz = mini(min_cz, (portal.z >> 3) - 1)
		max_cz = maxi(max_cz, (portal.z >> 3) + 1)
	if (max_cx - min_cx) <= 14 and (max_cz - min_cz) <= 14:
		var missing: Array[Vector2i] = []
		for cz in range(min_cz, max_cz + 1):
			for cx in range(min_cx, max_cx + 1):
				var ck: Vector2i = Vector2i(cx, cz)
				if not world.chunk_map.has(ck):
					missing.append(ck)
		if not missing.is_empty():
			world.ensure_chunks_batch_parallel(missing)

	var req_id: int = _next_req_id
	_next_req_id += 1
	var req: Dictionary = {
		"id": req_id,
		"start": start,
		"goal": goal,
		"eff_goal": eff_goal,
		"max_nodes": max_nodes,
		"use_portal": use_portal,
		"portal": portal,
		"cache_key": _cache_key(start, goal),
		"worker_idx": -1,
		"snap": {},
		"terrain_ver": world.terrain_version,
		"epoch": _async_epoch,
		"result": [],
		"task_id": -1,
	}
	_pending_requests.append(req)
	_dispatch_async_requests()
	return req_id

func _dispatch_async_requests() -> void:
	if _pending_requests.is_empty():
		return
	_ensure_async_workers()
	while not _pending_requests.is_empty():
		var free_idx: int = -1
		for wi in range(MAX_ASYNC_WORKERS):
			if not _worker_busy[wi]:
				free_idx = wi
				break
		if free_idx < 0:
			break
		var job: Dictionary = _pending_requests.pop_front() as Dictionary
		if int(job["epoch"]) != _async_epoch:
			continue
		_worker_busy[free_idx] = true
		job["worker_idx"] = free_idx
		job["snap"] = world.get_readonly_voxel_snapshot()
		job["terrain_ver"] = world.terrain_version
		job["task_id"] = WorkerThreadPool.add_task(_run_async_job.bind(job))
		_active_jobs.append(job)

func _run_async_job(job: Dictionary) -> void:
	var w: PathWorker = _async_workers[int(job["worker_idx"])]
	var snap: Dictionary = job["snap"] as Dictionary
	var res: Array[Vector3i] = w.solve_with_portal(
		snap,
		job["start"] as Vector3i,
		job["eff_goal"] as Vector3i,
		int(job["max_nodes"]),
		bool(job["use_portal"]),
		job["portal"] as Vector3i
	)
	job["result"] = res

func poll_async_paths() -> Array[Dictionary]:
	var completed: Array[Dictionary] = []
	for i in range(_active_jobs.size() - 1, -1, -1):
		var job: Dictionary = _active_jobs[i]
		var tid: int = int(job["task_id"])
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
			_worker_busy[int(job["worker_idx"])] = false
			_active_jobs.remove_at(i)
			total_async_completed += 1
			var res_path: Array[Vector3i] = job["result"] as Array[Vector3i]
			if int(job["epoch"]) == _async_epoch:
				if int(job["terrain_ver"]) == world.terrain_version:
					if _cached_terrain_ver != world.terrain_version:
						_route_cache.clear()
						_cached_terrain_ver = world.terrain_version
					if _route_cache.size() >= MAX_CACHE_ENTRIES:
						_route_cache.clear()
					_route_cache[str(job["cache_key"])] = res_path.duplicate()
				completed.append({"id": int(job["id"]), "path": res_path})
	_dispatch_async_requests()
	return completed

func wait_all_async_paths() -> Array[Dictionary]:
	var completed: Array[Dictionary] = []
	for job in _active_jobs:
		WorkerThreadPool.wait_for_task_completion(int(job["task_id"]))
		_worker_busy[int(job["worker_idx"])] = false
		total_async_completed += 1
		var res_path: Array[Vector3i] = job["result"] as Array[Vector3i]
		if int(job["epoch"]) == _async_epoch:
			if int(job["terrain_ver"]) == world.terrain_version:
				if _cached_terrain_ver != world.terrain_version:
					_route_cache.clear()
					_cached_terrain_ver = world.terrain_version
				if _route_cache.size() >= MAX_CACHE_ENTRIES:
					_route_cache.clear()
				_route_cache[str(job["cache_key"])] = res_path.duplicate()
			completed.append({"id": int(job["id"]), "path": res_path})
	_active_jobs.clear()
	_pending_requests.clear()
	return completed

func _cache_key(a: Vector3i, b: Vector3i) -> String:
	return "%d,%d,%d>%d,%d,%d" % [a.x, a.y, a.z, b.x, b.y, b.z]

func find_path(start_in: Vector3i, goal_in: Vector3i, max_nodes: int = 1000) -> Array[Vector3i]:
	var start: Vector3i = start_in if _is_walkable_xyz(start_in.x, start_in.y, start_in.z) else find_nearest_walkable(start_in, 2)
	var goal: Vector3i = goal_in if _is_walkable_xyz(goal_in.x, goal_in.y, goal_in.z) else find_nearest_walkable(goal_in, 2)
	var empty: Array[Vector3i] = []
	if start.y < 0 or goal.y < 0:
		return empty
	if start == goal:
		return [goal]

	var tver: int = world.terrain_version
	if tver != _cached_terrain_ver:
		_route_cache.clear()
		_cached_terrain_ver = tver

	var full_key: String = _cache_key(start, goal)
	if _route_cache.has(full_key):
		return (_route_cache[full_key] as Array[Vector3i]).duplicate()

	# Two-leg portal split for Underground <-> Surface trips near our starter colony
	var start_sub: bool = start.y < GameConstants.SURFACE_Y
	var goal_sub: bool = goal.y < GameConstants.SURFACE_Y
	if start_sub != goal_sub:
		var q: Vector3i = GameConstants.QUEEN_POS
		var d_start_q: int = maxi(absi(start.x - q.x), absi(start.z - q.z))
		var d_goal_q: int = maxi(absi(goal.x - q.x), absi(goal.z - q.z))
		if d_start_q <= 45 or d_goal_q <= 45:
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

	# If goal exceeds the 128x128 search window, march to an intermediate surface waypoint ~80 tiles away
	var eff_goal: Vector3i = goal
	var dx_total: int = absi(goal.x - start.x)
	var dz_total: int = absi(goal.z - start.z)
	if dx_total > 105 or dz_total > 105:
		var dir2: Vector2 = Vector2(float(goal.x - start.x), float(goal.z - start.z)).normalized()
		var wx: int = start.x + int(round(dir2.x * 80.0))
		var wz: int = start.z + int(round(dir2.y * 80.0))
		eff_goal = world.get_walkable_surface_cell(wx, wz)

	var cache_key: String = _cache_key(start, eff_goal)
	if _route_cache.has(cache_key):
		return (_route_cache[cache_key] as Array[Vector3i]).duplicate()

	_win_ox = ((start.x + eff_goal.x) >> 1) - WIN_HALF
	_win_oz = ((start.z + eff_goal.z) >> 1) - WIN_HALF

	var slx: int = start.x - _win_ox
	var slz: int = start.z - _win_oz
	var glx: int = eff_goal.x - _win_ox
	var glz: int = eff_goal.z - _win_oz
	if slx < 0 or slx >= WIN_XZ or slz < 0 or slz >= WIN_XZ or glx < 0 or glx >= WIN_XZ or glz < 0 or glz >= WIN_XZ:
		return empty

	var start_idx: int = _flat_local(slx, start.y, slz)
	var goal_idx: int = _flat_local(glx, eff_goal.y, glz)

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
	var start_h: float = (float(absi(start.x - eff_goal.x) + absi(start.z - eff_goal.z)) + float(absi(start.y - eff_goal.y)) * 1.45) * HEURISTIC_WEIGHT
	_heap_push(start_idx, start_h)

	var gx: int = eff_goal.x
	var gy: int = eff_goal.y
	var gz: int = eff_goal.z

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
		var clz: int = rem / WIN_XZ
		var clx: int = rem - clz * WIN_XZ
		var cx: int = _win_ox + clx
		var cz: int = _win_oz + clz

		var headroom_clear: bool = false
		if cy + 1 < WY:
			var hv: int = world.get_voxel(cx, cy + 1, cz)
			headroom_clear = (hv == GameConstants.VoxelType.AIR or hv == GameConstants.VoxelType.BUILT_RAMP)

		# +X
		_try_relax(cur_idx, cur_g, cx + 1, cy, cz, gx, gy, gz, 1.0, stamp)
		if headroom_clear:
			_try_relax(cur_idx, cur_g, cx + 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
		if cy > 0 and not world.is_solid(cx + 1, cy, cz):
			_try_relax(cur_idx, cur_g, cx + 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)
		# -X
		_try_relax(cur_idx, cur_g, cx - 1, cy, cz, gx, gy, gz, 1.0, stamp)
		if headroom_clear:
			_try_relax(cur_idx, cur_g, cx - 1, cy + 1, cz, gx, gy, gz, 1.32, stamp)
		if cy > 0 and not world.is_solid(cx - 1, cy, cz):
			_try_relax(cur_idx, cur_g, cx - 1, cy - 1, cz, gx, gy, gz, 1.32, stamp)
		# +Z
		_try_relax(cur_idx, cur_g, cx, cy, cz + 1, gx, gy, gz, 1.0, stamp)
		if headroom_clear:
			_try_relax(cur_idx, cur_g, cx, cy + 1, cz + 1, gx, gy, gz, 1.32, stamp)
		if cy > 0 and not world.is_solid(cx, cy, cz + 1):
			_try_relax(cur_idx, cur_g, cx, cy - 1, cz + 1, gx, gy, gz, 1.32, stamp)
		# -Z
		_try_relax(cur_idx, cur_g, cx, cy, cz - 1, gx, gy, gz, 1.0, stamp)
		if headroom_clear:
			_try_relax(cur_idx, cur_g, cx, cy + 1, cz - 1, gx, gy, gz, 1.32, stamp)
		if cy > 0 and not world.is_solid(cx, cy, cz - 1):
			_try_relax(cur_idx, cur_g, cx, cy - 1, cz - 1, gx, gy, gz, 1.32, stamp)

		var open_px: bool = not world.is_solid(cx + 1, cy, cz)
		var open_nx: bool = not world.is_solid(cx - 1, cy, cz)
		var open_pz: bool = not world.is_solid(cx, cy, cz + 1)
		var open_nz: bool = not world.is_solid(cx, cy, cz - 1)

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
		path.push_front(_unflat_world(cur))
		cur = _came_from[cur]
	return path
