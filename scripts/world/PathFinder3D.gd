class_name PathFinder3D
extends RefCounted

var world: VoxelWorld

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

func is_walkable(cell: Vector3i) -> bool:
	if not GameConstants.in_bounds(cell) or cell.y <= 0:
		return false
	var vt: int = world.get_voxel_v(cell)
	if vt == GameConstants.VoxelType.BUILT_RAMP:
		return true
	if vt == GameConstants.VoxelType.AIR:
		var below: int = world.get_voxel(cell.x, cell.y - 1, cell.z)
		return GameConstants.is_voxel_solid(below) or below == GameConstants.VoxelType.BUILT_RAMP
	return false

func get_ant_stand_height(cell: Vector3i) -> float:
	if world != null:
		return world.get_exact_floor_y(float(cell.x) + 0.5, float(cell.z) + 0.5, cell.y)
	return float(cell.y)

func cell_to_world_pos(cell: Vector3i) -> Vector3:
	return Vector3(float(cell.x) + 0.5, get_ant_stand_height(cell), float(cell.z) + 0.5)

func world_to_cell(pos: Vector3) -> Vector3i:
	return Vector3i(
		clampi(int(floorf(pos.x)), 0, GameConstants.WORLD_X - 1),
		clampi(int(floorf(pos.y)), 0, GameConstants.WORLD_Y - 1),
		clampi(int(floorf(pos.z)), 0, GameConstants.WORLD_Z - 1)
	)

func find_nearest_walkable(target: Vector3i, max_radius: int = 3) -> Vector3i:
	if is_walkable(target):
		return target
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_dist: float = INF
	for r in range(1, max_radius + 1):
		for dy in range(-1, 2):
			for dx in range(-r, r + 1):
				for dz in range(-r, r + 1):
					if absi(dx) != r and absi(dz) != r and absi(dy) == 0:
						continue
					var cand: Vector3i = Vector3i(target.x + dx, target.y + dy, target.z + dz)
					if is_walkable(cand):
						var d: float = Vector3(cand - target).length_squared()
						if d < best_dist:
							best_dist = d
							best = cand
		if best.x >= 0:
			return best
	return best

func find_adjacent_walkable(target: Vector3i, from_cell: Vector3i, exclude_target: bool = true) -> Vector3i:
	var best: Vector3i = Vector3i(-1, -1, -1)
	var best_score: float = INF

	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				if dx == 0 and dy == 0 and dz == 0:
					continue
				if absi(dx) + absi(dz) > 1:
					continue
				var cand: Vector3i = Vector3i(target.x + dx, target.y + dy, target.z + dz)
				if exclude_target and cand == target:
					continue
				if not is_walkable(cand):
					continue
				var score: float = Vector3(cand - from_cell).length() + float(absi(dy)) * 0.45
				if score < best_score:
					best_score = score
					best = cand

	if best.x >= 0:
		return best

	# Allow diagonal floor neighbors for corner digging/building
	for d in DIAGONAL_XZ:
		for dy in range(-1, 2):
			var cand2: Vector3i = Vector3i(target.x + d.x, target.y + dy, target.z + d.y)
			if exclude_target and cand2 == target:
				continue
			if not is_walkable(cand2):
				continue
			var s2: float = Vector3(cand2 - from_cell).length() + 1.0 + float(absi(dy)) * 0.5
			if s2 < best_score:
				best_score = s2
				best = cand2
	return best

func _get_neighbors(cell: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []

	# Cardinal moves at dy=0, dy=+1, dy=-1
	for d in CARDINAL_XZ:
		var nx: int = cell.x + d.x
		var nz: int = cell.z + d.y

		# Same level
		var same: Vector3i = Vector3i(nx, cell.y, nz)
		if is_walkable(same):
			out.append(same)

		# Step up (+1): need headroom directly above current cell
		if not world.is_solid(cell.x, cell.y + 1, cell.z):
			var up: Vector3i = Vector3i(nx, cell.y + 1, nz)
			if is_walkable(up):
				out.append(up)

		# Step down (-1): need space clear at (nx, cell.y, nz)
		if not world.is_solid(nx, cell.y, nz):
			var down: Vector3i = Vector3i(nx, cell.y - 1, nz)
			if is_walkable(down):
				out.append(down)

	# Unobstructed diagonal moves at dy=0
	for d in DIAGONAL_XZ:
		var nx: int = cell.x + d.x
		var nz: int = cell.z + d.y
		var diag: Vector3i = Vector3i(nx, cell.y, nz)
		if is_walkable(diag):
			if not world.is_solid(cell.x + d.x, cell.y, cell.z) and not world.is_solid(cell.x, cell.y, cell.z + d.y):
				out.append(diag)

	return out

func find_path(start_in: Vector3i, goal_in: Vector3i, max_nodes: int = 950) -> Array[Vector3i]:
	var start: Vector3i = start_in if is_walkable(start_in) else find_nearest_walkable(start_in, 2)
	var goal: Vector3i = goal_in if is_walkable(goal_in) else find_nearest_walkable(goal_in, 2)
	var empty: Array[Vector3i] = []
	if start.x < 0 or goal.x < 0:
		return empty
	if start == goal:
		return [goal]

	var open_heap: Array[Vector3i] = [start]
	var in_open: Dictionary = {start: true}
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var f_score: Dictionary = {start: _heuristic(start, goal)}
	var closed: Dictionary = {}

	var iterations: int = 0
	while not open_heap.is_empty() and iterations < max_nodes:
		iterations += 1
		# Pop lowest f_score (small bounded open list)
		var best_idx: int = 0
		var best_f: float = float(f_score.get(open_heap[0], INF))
		for i in range(1, open_heap.size()):
			var f_val: float = float(f_score.get(open_heap[i], INF))
			if f_val < best_f:
				best_f = f_val
				best_idx = i

		var current: Vector3i = open_heap[best_idx]
		open_heap.remove_at(best_idx)
		in_open.erase(current)

		if current == goal:
			return _reconstruct_path(came_from, current)

		closed[current] = true
		var cur_g: float = float(g_score.get(current, INF))

		for nb in _get_neighbors(current):
			if closed.has(nb):
				continue
			var move_cost: float = 1.0
			if nb.x != current.x and nb.z != current.z:
				move_cost = 1.414
			elif nb.y != current.y:
				move_cost = 1.32
			if world.get_voxel_v(nb) == GameConstants.VoxelType.BUILT_RAMP:
				move_cost *= 0.90

			var tentative_g: float = cur_g + move_cost
			if tentative_g < float(g_score.get(nb, INF)):
				came_from[nb] = current
				g_score[nb] = tentative_g
				f_score[nb] = tentative_g + _heuristic(nb, goal)
				if not in_open.has(nb):
					open_heap.append(nb)
					in_open[nb] = true

	return empty

func _heuristic(a: Vector3i, b: Vector3i) -> float:
	var dx: float = absf(float(a.x - b.x))
	var dy: float = absf(float(a.y - b.y))
	var dz: float = absf(float(a.z - b.z))
	return dx + dz + dy * 1.45

func _reconstruct_path(came_from: Dictionary, current_in: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = [current_in]
	var cur: Vector3i = current_in
	while came_from.has(cur):
		cur = came_from[cur] as Vector3i
		path.push_front(cur)
	return path
