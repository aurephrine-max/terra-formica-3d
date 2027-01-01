class_name AntSimPool
extends RefCounted

const PARALLEL_THRESHOLD: int = 32
const WY: int = GameConstants.WORLD_Y
const CS: int = GameConstants.CHUNK_SIZE
const CS_SQ: int = CS * CS

# Input bitmasks
const IF_QUEEN: int = 1 << 0
const IF_WP_VALID: int = 1 << 1
const IF_WAITING_PATH: int = 1 << 2
const IF_HAS_VROOT: int = 1 << 3
const IF_HAS_TRIPODS: int = 1 << 4
const IF_HAS_ANTENNAE: int = 1 << 5
const IF_SHADOW_ON: int = 1 << 6
const IF_TVER_MATCH: int = 1 << 7
const IF_ANIM_SKIP: int = 1 << 8
const IF_CARRYING: int = 1 << 9
const IF_VISIBLE: int = 1 << 10
const IF_HUNT_TASK: int = 1 << 11
const IF_HAS_NEXT_WP: int = 1 << 12
const IF_NOT_LAST_WP: int = 1 << 13

# Output bitmasks
const OF_MOVED: int = 1 << 0
const OF_ROT_Y: int = 1 << 1
const OF_PITCH: int = 1 << 2
const OF_TRIPOD: int = 1 << 3
const OF_ANTENNA: int = 1 << 4
const OF_VIS_CHANGED: int = 1 << 5
const OF_SHADOW_CHANGED: int = 1 << 6
const OF_WP_COMPUTED: int = 1 << 7
const OF_WP_ARRIVED: int = 1 << 8
const OF_STUCK: int = 1 << 9
const OF_STARVE_DMG: int = 1 << 10
const OF_CRIT_HUNGER: int = 1 << 11
const OF_THINK_READY: int = 1 << 12
const OF_RUN_WORK_STATE: int = 1 << 13
const OF_GROUND_UPDATED: int = 1 << 14
const OF_LAST_POS_UPDATED: int = 1 << 15

class AntSimState extends RefCounted:
	var pos: Vector3 = Vector3.ZERO
	var wp_pos: Vector3 = Vector3.ZERO
	var wp_cell: Vector3i = Vector3i.ZERO
	var last_pos: Vector3 = Vector3.ZERO
	var lane_offset: Vector2 = Vector2.ZERO
	var rot_y: float = 0.0
	var pitch: float = 0.0
	var vy: float = 0.0
	var move_speed: float = 1.85
	var hunger: float = 0.0
	var hunger_rate: float = 1.35
	var walk_phase: float = 0.0
	var antenna_phase: float = 0.0
	var action_timer: float = 0.0
	var think_timer: float = 0.0
	var stuck_timer: float = 0.0
	var queen_bob: float = 0.0
	var ground_y: float = 0.0
	var ground_x: float = -9999.0
	var ground_z: float = -9999.0
	var ground_tver: int = -1
	var vis_slice: int = -999
	var vis_cver: int = -1
	var vis_cx: int = 999999
	var vis_cz: int = 999999
	var state: int = 0
	var in_flags: int = 0
	var out_flags: int = 0
	var out_tripod_rot: float = 0.0
	var out_tripod_a_y: float = 0.0
	var out_tripod_b_y: float = 0.0
	var out_ant_rot_x: float = 0.0

var parallel_enabled: bool = true
var batch_count: int = clampi(OS.get_processor_count(), 2, 6)
var _states: Array[AntSimState] = []
var _ants_buf: Array[AntUnit] = []

var total_parallel_ticks: int = 0
var last_batch_count: int = 0
var last_ant_count: int = 0

static func _hash3_seed(x: int, y: int, z: int, p_seed: int) -> float:
	var n: int = x * 374761393 + y * 668265263 + z * 2147483647 + p_seed * 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0

static func _is_built_type(vtype: int) -> bool:
	return vtype == GameConstants.VoxelType.BUILT_CLAY \
		or vtype == GameConstants.VoxelType.BUILT_STONE \
		or vtype == GameConstants.VoxelType.BUILT_RESIN \
		or vtype == GameConstants.VoxelType.BUILT_RAMP

static func _snap_get_voxel(snap_vox: Dictionary, x: int, y: int, z: int, c_cx: PackedInt32Array, c_cz: PackedInt32Array, c_vox: Array, snap_cy: Dictionary, c_cy: Array) -> int:
	if y < 0 or y >= WY:
		return GameConstants.VoxelType.AIR
	var cx: int = x >> 3
	var cz: int = z >> 3
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	var vox_arr: Variant
	if c_cx[slot] == cx and c_cz[slot] == cz:
		vox_arr = c_vox[slot]
	else:
		var k: Vector2i = Vector2i(cx, cz)
		vox_arr = snap_vox.get(k, null)
		c_cx[slot] = cx
		c_cz[slot] = cz
		c_vox[slot] = vox_arr
		c_cy[slot] = snap_cy.get(k, null)
	if vox_arr == null:
		return GameConstants.VoxelType.AIR
	return int((vox_arr as PackedByteArray)[(x & 7) + (z & 7) * CS + y * CS_SQ])

static func _snap_is_solid(snap_vox: Dictionary, x: int, y: int, z: int, c_cx: PackedInt32Array, c_cz: PackedInt32Array, c_vox: Array, snap_cy: Dictionary, c_cy: Array) -> bool:
	var vt: int = _snap_get_voxel(snap_vox, x, y, z, c_cx, c_cz, c_vox, snap_cy, c_cy)
	return vt != 0 and vt != 10

static func _snap_is_flat_topsoil_corner(snap_vox: Dictionary, gx: int, gy: int, gz: int, c_cx: PackedInt32Array, c_cz: PackedInt32Array, c_vox: Array, snap_cy: Dictionary, c_cy: Array) -> bool:
	if gy < GameConstants.SURFACE_Y or gy >= WY:
		return false
	for dx in range(-1, 1):
		for dz in range(-1, 1):
			var cx: int = gx + dx
			var cz: int = gz + dz
			if _snap_get_voxel(snap_vox, cx, gy - 1, cz, c_cx, c_cz, c_vox, snap_cy, c_cy) != GameConstants.VoxelType.TOPSOIL:
				return false
			if _snap_is_solid(snap_vox, cx, gy, cz, c_cx, c_cz, c_vox, snap_cy, c_cy):
				return false
	return true

static func _snap_corner_y(snap_vox: Dictionary, gx: int, gy: int, gz: int, wseed: int, c_cx: PackedInt32Array, c_cz: PackedInt32Array, c_vox: Array, snap_cy: Dictionary, c_cy: Array) -> float:
	if gy <= 0 or gy == 1 or gy >= WY:
		return float(gy)
	# Fast O(1) lookup from precomputed chunk corner_y snapshot
	var cx: int = gx >> 3
	var cz: int = gz >> 3
	var slot: int = (cx & 1) | ((cz & 1) << 1)
	var cy_arr: Variant
	if c_cx[slot] == cx and c_cz[slot] == cz:
		cy_arr = c_cy[slot]
	else:
		var k: Vector2i = Vector2i(cx, cz)
		c_cx[slot] = cx
		c_cz[slot] = cz
		c_vox[slot] = snap_vox.get(k, null)
		cy_arr = snap_cy.get(k, null)
		c_cy[slot] = cy_arr
	if cy_arr != null:
		var cached_y: float = (cy_arr as PackedFloat32Array)[(gx & 7) + (gz & 7) * CS + gy * CS_SQ]
		if cached_y > -100.0:
			return cached_y
	if _snap_is_flat_topsoil_corner(snap_vox, gx, gy, gz, c_cx, c_cz, c_vox, snap_cy, c_cy):
		return float(gy)
	var near_built: bool = false
	for dx in range(-1, 1):
		for dy in range(-1, 1):
			for dz in range(-1, 1):
				var t: int = _snap_get_voxel(snap_vox, gx + dx, gy + dy, gz + dz, c_cx, c_cz, c_vox, snap_cy, c_cy)
				if _is_built_type(t):
					near_built = true
					break
			if near_built:
				break
		if near_built:
			break
	var jy: float = 0.025 if near_built else 0.075
	var oy: float = (_hash3_seed(gx + 19, gy + 7, gz + 31, wseed) * 2.0 - 1.0) * jy
	return float(gy) + oy

static func _sample_floor_y(snap_vox: Dictionary, snap_cy: Dictionary, room_y_mask: int, snap_rooms: Dictionary, wseed: int, wx: float, wz: float, ref_y: int, c_cx: PackedInt32Array, c_cz: PackedInt32Array, c_vox: Array, c_cy: Array) -> float:
	var ix: int = int(floorf(wx))
	var iz: int = int(floorf(wz))
	var start_y: int = clampi(ref_y, 0, WY - 1)
	var gy: float = 1.0

	for y in range(start_y, -1, -1):
		var vt: int = _snap_get_voxel(snap_vox, ix, y, iz, c_cx, c_cz, c_vox, snap_cy, c_cy)
		if vt == GameConstants.VoxelType.BUILT_RAMP:
			gy = float(y) + 0.52
			break
		if vt != GameConstants.VoxelType.AIR and not _snap_is_solid(snap_vox, ix, y + 1, iz, c_cx, c_cz, c_vox, snap_cy, c_cy):
			var fx: float = clampf(wx - float(ix), 0.0, 1.0)
			var fz: float = clampf(wz - float(iz), 0.0, 1.0)
			var y00: float = _snap_corner_y(snap_vox, ix, y + 1, iz, wseed, c_cx, c_cz, c_vox, snap_cy, c_cy)
			var y10: float = _snap_corner_y(snap_vox, ix + 1, y + 1, iz, wseed, c_cx, c_cz, c_vox, snap_cy, c_cy)
			var y11: float = _snap_corner_y(snap_vox, ix + 1, y + 1, iz + 1, wseed, c_cx, c_cz, c_vox, snap_cy, c_cy)
			var y01: float = _snap_corner_y(snap_vox, ix, y + 1, iz + 1, wseed, c_cx, c_cz, c_vox, snap_cy, c_cy)
			var top_z0: float = lerpf(y00, y10, fx)
			var top_z1: float = lerpf(y01, y11, fx)
			gy = lerpf(top_z0, top_z1, fz)
			break

	var cell_y: int = clampi(int(floorf(gy + 0.15)), 0, WY - 1)
	if cell_y >= 0 and cell_y < 30 and ((room_y_mask & (1 << cell_y)) != 0):
		if snap_rooms.has(Vector3i(ix, cell_y, iz)):
			gy += 0.08
	return gy

func _worker_step_slice(b_idx: int, count: int, nb: int, delta: float, speed_mult: float, slice_y: int, cam_pos: Vector3, snap_vox: Dictionary, snap_cy: Dictionary, snap_act: Dictionary, snap_rooms: Dictionary, room_y_mask: int, tver: int, cver: int, wseed: int, total_ants: int) -> void:
	var i0: int = (b_idx * count) / nb
	var i1: int = ((b_idx + 1) * count) / nb
	if i1 <= i0:
		return

	var c_cx: PackedInt32Array = PackedInt32Array([999999, 999999, 999999, 999999])
	var c_cz: PackedInt32Array = PackedInt32Array([999999, 999999, 999999, 999999])
	var c_vox: Array = [null, null, null, null]
	var c_cy: Array = [null, null, null, null]
	var use_cam_d: bool = (cam_pos != Vector3.ZERO)

	for i in range(i0, i1):
		var s: AntSimState = _states[i]
		var fl: int = s.in_flags
		var ofl: int = 0
		var p: Vector3 = s.pos
		var st: int = s.state
		var is_queen: bool = (fl & IF_QUEEN) != 0
		var tver_ok: bool = (fl & IF_TVER_MATCH) != 0
		var cur_gy: float = s.ground_y
		var cur_gx: float = s.ground_x
		var cur_gz: float = s.ground_z
		var cur_vy: float = s.vy
		var cur_vis: bool = (fl & IF_VISIBLE) != 0
		var cur_sh: bool = (fl & IF_SHADOW_ON) != 0
		var anim_skip: int = 1 if (fl & IF_ANIM_SKIP) != 0 else 0

		if is_queen:
			if cur_vy != 0.0 or not tver_ok or absf(p.x - cur_gx) >= 0.04 or absf(p.z - cur_gz) >= 0.04 or absf(p.y - cur_gy) >= 0.01:
				var ref_yq: int = int(floorf(p.y + 0.6))
				if not tver_ok or absf(p.x - cur_gx) >= 0.10 or absf(p.z - cur_gz) >= 0.10:
					cur_gy = _sample_floor_y(snap_vox, snap_cy, room_y_mask, snap_rooms, wseed, p.x, p.z, ref_yq, c_cx, c_cz, c_vox, c_cy)
					cur_gx = p.x
					cur_gz = p.z
					ofl |= OF_GROUND_UPDATED
				var dyq: float = cur_gy - p.y
				if dyq < -0.025:
					cur_vy += 18.0 * delta
					p.y = maxf(cur_gy, p.y - cur_vy * delta)
					if p.y <= cur_gy + 0.005:
						p.y = cur_gy
						cur_vy = 0.0
				elif dyq > 0.005:
					cur_vy = 0.0
					p.y = minf(cur_gy, p.y + maxf(dyq * 14.0, 3.8) * delta)
				else:
					cur_vy = 0.0
					p.y = cur_gy
				ofl |= OF_MOVED

			var pcxq: int = int(floorf(p.x * 0.125))
			var pczq: int = int(floorf(p.z * 0.125))
			if slice_y != s.vis_slice or cver != s.vis_cver or pcxq != s.vis_cx or pczq != s.vis_cz:
				var my_yq: int = int(floorf(p.y + 0.15))
				var sok_q: bool = (slice_y >= WY - 1) or (my_yq <= slice_y)
				var cok_q: bool = bool(snap_act.get(Vector2i(pcxq, pczq), false))
				cur_vis = sok_q and cok_q
				s.vis_slice = slice_y
				s.vis_cver = cver
				s.vis_cx = pcxq
				s.vis_cz = pczq
				ofl |= OF_VIS_CHANGED

			if cur_vis:
				var qb: float = s.queen_bob + delta * 1.8
				s.queen_bob = qb
				s.rot_y = sin(qb * 0.35) * 0.16
				ofl |= OF_ROT_Y
				if (fl & IF_HAS_ANTENNAE) != 0:
					s.out_ant_rot_x = sin(qb * 2.1) * 0.12
					ofl |= OF_ANTENNA

			s.pos = p
			s.vy = cur_vy
			s.ground_y = cur_gy
			s.ground_x = cur_gx
			s.ground_z = cur_gz
			s.out_flags = ofl
			s.in_flags = (fl | IF_VISIBLE) if cur_vis else (fl & ~IF_VISIBLE)
			continue

		# Non-Queen ants
		if s.action_timer > 0.0:
			s.action_timer -= delta

		var h: float = s.hunger
		if st != AntUnit.State.EATING:
			var act_mult: float = 1.0
			if st == AntUnit.State.DIGGING or st == AntUnit.State.BUILDING or st == AntUnit.State.HUNTING or st == AntUnit.State.FORAGING:
				act_mult = 1.15
			elif st == AntUnit.State.IDLE or st == AntUnit.State.PATROL:
				act_mult = 0.65
			h = minf(100.0, h + delta * s.hunger_rate * act_mult)
			s.hunger = h

		if h >= AntUnit.HUNGER_STARVE_THRESHOLD and total_ants > 5:
			ofl |= OF_STARVE_DMG

		if h >= 95.0 and (fl & IF_CARRYING) == 0 and (st == AntUnit.State.DIGGING or st == AntUnit.State.BUILDING or st == AntUnit.State.PATROL):
			ofl |= OF_CRIT_HUNGER

		var h_spd_mult: float = 1.0
		if h >= AntUnit.HUNGER_STARVE_THRESHOLD:
			h_spd_mult = 0.48
		elif h >= AntUnit.HUNGER_SLOW_THRESHOLD:
			h_spd_mult = 0.72
		var speed_eff: float = s.move_speed * speed_mult * h_spd_mult

		var is_moving: bool = (st == AntUnit.State.MOVE_TO_TASK and (fl & IF_WAITING_PATH) == 0)
		var cur_pitch: float = s.pitch
		var cur_rot_y: float = s.rot_y
		var w_phase: float = s.walk_phase
		var next_anim_skip: int = anim_skip

		if st == AntUnit.State.IDLE or st == AntUnit.State.PATROL:
			s.think_timer -= delta
			if s.think_timer <= 0.0:
				ofl |= OF_THINK_READY
		elif st == AntUnit.State.MOVE_TO_TASK:
			if (fl & IF_WAITING_PATH) == 0:
				if (fl & IF_HAS_NEXT_WP) == 0:
					ofl |= OF_WP_ARRIVED
				else:
					var wpp: Vector3 = s.wp_pos
					if (fl & IF_WP_VALID) == 0:
						var wc: Vector3i = s.wp_cell
						var wpx: float = float(wc.x) + 0.5
						var wpz: float = float(wc.z) + 0.5
						if (fl & IF_NOT_LAST_WP) != 0:
							wpx = clampf(wpx + s.lane_offset.x, float(wc.x) + 0.22, float(wc.x) + 0.78)
							wpz = clampf(wpz + s.lane_offset.y, float(wc.z) + 0.22, float(wc.z) + 0.78)
						var wpy: float = _sample_floor_y(snap_vox, snap_cy, room_y_mask, snap_rooms, wseed, float(wc.x) + 0.5, float(wc.z) + 0.5, wc.y, c_cx, c_cz, c_vox, c_cy)
						wpp = Vector3(wpx, wpy, wpz)
						s.wp_pos = wpp
						ofl |= OF_WP_COMPUTED

					var hx: float = wpp.x - p.x
					var hz: float = wpp.z - p.z
					var h_dist2: float = hx * hx + hz * hz
					if h_dist2 < 0.0256:
						ofl |= OF_WP_ARRIVED
					else:
						var h_dist: float = sqrt(h_dist2)
						var inv_d: float = 1.0 / h_dist
						var dir_x: float = hx * inv_d
						var dir_z: float = hz * inv_d
						var move_len: float = minf(speed_eff * delta, h_dist)
						var prev_y: float = p.y
						p.x += dir_x * move_len
						p.z += dir_z * move_len

						var ref_ym: int = maxi(s.wp_cell.y, int(floorf(p.y + 0.6)))
						if not tver_ok or absf(p.x - cur_gx) >= 0.10 or absf(p.z - cur_gz) >= 0.10:
							cur_gy = _sample_floor_y(snap_vox, snap_cy, room_y_mask, snap_rooms, wseed, p.x, p.z, ref_ym, c_cx, c_cz, c_vox, c_cy)
							cur_gx = p.x
							cur_gz = p.z
							ofl |= OF_GROUND_UPDATED

						var climb_dy: float = cur_gy - p.y
						if climb_dy < -0.025:
							cur_vy += 18.0 * delta
							p.y = maxf(cur_gy, p.y - cur_vy * delta)
							if p.y <= cur_gy + 0.005:
								p.y = cur_gy
								cur_vy = 0.0
						elif climb_dy > 0.005:
							cur_vy = 0.0
							p.y = minf(cur_gy, p.y + maxf(climb_dy * 12.0, speed_eff * 1.45) * delta)
						else:
							cur_vy = 0.0
							p.y = cur_gy

						var actual_dy: float = p.y - prev_y
						var tgt_pitch: float = clampf(atan2(actual_dy, maxf(0.02, move_len)), -0.60, 0.60)
						cur_pitch = lerpf(cur_pitch, tgt_pitch, clampf(delta * 10.0, 0.0, 1.0))
						var yaw: float = atan2(-dir_x, -dir_z)
						cur_rot_y = lerp_angle(cur_rot_y, yaw, clampf(delta * 11.0, 0.0, 1.0))
						ofl |= OF_MOVED | OF_PITCH | OF_ROT_Y

						if cur_vis and (fl & IF_HAS_TRIPODS) != 0:
							if cur_sh or anim_skip == 0:
								w_phase += delta * (11.0 + speed_eff * 3.2)
								s.out_tripod_rot = sin(w_phase) * 0.09
								s.out_tripod_a_y = maxf(0.0, cos(w_phase)) * 0.032
								s.out_tripod_b_y = maxf(0.0, -cos(w_phase)) * 0.032
								ofl |= OF_TRIPOD

						s.stuck_timer += delta
						if s.stuck_timer > 1.8:
							if p.distance_to(s.last_pos) < 0.14:
								ofl |= OF_STUCK
							s.last_pos = p
							ofl |= OF_LAST_POS_UPDATED
							s.stuck_timer = 0.0
		else:
			ofl |= OF_RUN_WORK_STATE

		# Stationary ground snap
		if not is_moving and (ofl & OF_RUN_WORK_STATE) == 0:
			if cur_vy != 0.0 or not tver_ok or absf(p.x - cur_gx) >= 0.04 or absf(p.z - cur_gz) >= 0.04 or absf(p.y - cur_gy) >= 0.01:
				var ref_ys: int = int(floorf(p.y + 0.6))
				if not tver_ok or absf(p.x - cur_gx) >= 0.10 or absf(p.z - cur_gz) >= 0.10:
					cur_gy = _sample_floor_y(snap_vox, snap_cy, room_y_mask, snap_rooms, wseed, p.x, p.z, ref_ys, c_cx, c_cz, c_vox, c_cy)
					cur_gx = p.x
					cur_gz = p.z
					ofl |= OF_GROUND_UPDATED
				var dys: float = cur_gy - p.y
				if dys < -0.025:
					cur_vy += 18.0 * delta
					p.y = maxf(cur_gy, p.y - cur_vy * delta)
					if p.y <= cur_gy + 0.005:
						p.y = cur_gy
						cur_vy = 0.0
				elif dys > 0.005:
					cur_vy = 0.0
					p.y = minf(cur_gy, p.y + maxf(dys * 14.0, 3.8) * delta)
				else:
					cur_vy = 0.0
					p.y = cur_gy
				ofl |= OF_MOVED

		# Chunk + slice visibility check
		var cur_cx: int = int(floorf(p.x * 0.125))
		var cur_cz: int = int(floorf(p.z * 0.125))
		if slice_y != s.vis_slice or cver != s.vis_cver or cur_cx != s.vis_cx or cur_cz != s.vis_cz:
			var my_y: int = int(floorf(p.y + 0.15))
			var slice_ok: bool = (slice_y >= WY - 1) or (my_y <= slice_y)
			var chunk_ok: bool = bool(snap_act.get(Vector2i(cur_cx, cur_cz), false))
			cur_vis = slice_ok and chunk_ok
			s.vis_slice = slice_y
			s.vis_cver = cver
			s.vis_cx = cur_cx
			s.vis_cz = cur_cz
			ofl |= OF_VIS_CHANGED

		if cur_vis:
			if not is_moving and absf(cur_pitch) > 0.005:
				cur_pitch = lerpf(cur_pitch, 0.0, clampf(delta * 8.0, 0.0, 1.0))
				ofl |= OF_PITCH
			var cam_d2: float = p.distance_squared_to(cam_pos) if use_cam_d else 0.0
			var want_sh: bool = (cam_d2 <= 784.0)
			if want_sh != cur_sh:
				cur_sh = want_sh
				ofl |= OF_SHADOW_CHANGED
			if cam_d2 <= 1024.0:
				var far_lod: bool = (cam_d2 > 324.0)
				next_anim_skip = (anim_skip + 1) & 1
				if not far_lod or next_anim_skip == 0:
					var aph: float = s.antenna_phase + delta * (8.4 if far_lod else 4.2)
					s.antenna_phase = aph
					if (fl & IF_HAS_ANTENNAE) != 0:
						s.out_ant_rot_x = sin(aph) * 0.14
						ofl |= OF_ANTENNA

		var out_in_fl: int = fl
		out_in_fl = (out_in_fl | IF_VISIBLE) if cur_vis else (out_in_fl & ~IF_VISIBLE)
		out_in_fl = (out_in_fl | IF_SHADOW_ON) if cur_sh else (out_in_fl & ~IF_SHADOW_ON)
		out_in_fl = (out_in_fl | IF_ANIM_SKIP) if next_anim_skip != 0 else (out_in_fl & ~IF_ANIM_SKIP)

		s.pos = p
		s.rot_y = cur_rot_y
		s.pitch = cur_pitch
		s.vy = cur_vy
		s.walk_phase = w_phase
		s.ground_y = cur_gy
		s.ground_x = cur_gx
		s.ground_z = cur_gz
		s.in_flags = out_in_fl
		s.out_flags = ofl

func step_ants(colony: ColonyManager, ants: Array[AntUnit], delta: float, speed_mult: float, slice_y: int, cam_pos: Vector3, world: VoxelWorld, room_mgr: RoomManager) -> void:
	var total_ants: int = ants.size()
	if total_ants <= 0:
		return

	var snap_vox: Dictionary = world.get_readonly_voxel_snapshot() if world != null else {}
	var snap_cy: Dictionary = world.get_readonly_corner_y_snapshot() if world != null else {}
	var snap_act: Dictionary = world.get_readonly_active_snapshot() if world != null else {}
	var snap_rooms: Dictionary = room_mgr.get_readonly_room_cells() if room_mgr != null else {}
	var room_y_mask: int = room_mgr._room_y_mask if room_mgr != null else 0
	var tver: int = world.terrain_version if world != null else 0
	var cver: int = world.active_chunks_version if world != null else 0
	var wseed: int = world.world_seed if world != null else 4219

	if _states.size() < total_ants:
		_states.resize(total_ants)
		_ants_buf.resize(total_ants)

	# 1. Lightweight sync into each ant's persistent AntSimState (zero Packed*Array copies!)
	var count: int = 0
	for ai in range(total_ants):
		var a: AntUnit = ants[ai]
		if not is_instance_valid(a):
			continue
		var s: AntSimState = a._sim_state as AntSimState
		if s == null:
			s = AntSimState.new()
			s.pos = a.position
			s.wp_pos = a._wp_pos
			s.wp_cell = a._wp_cell
			s.last_pos = a._last_pos
			s.lane_offset = a._lane_offset
			s.rot_y = a.rotation.y
			s.pitch = a._current_pitch
			s.vy = a._vy
			s.walk_phase = a._walk_phase
			s.antenna_phase = a._antenna_phase
			s.stuck_timer = a._stuck_timer
			s.queen_bob = a._queen_bob
			s.ground_y = a._cached_ground_y
			s.ground_x = a._ground_x
			s.ground_z = a._ground_z
			s.vis_cx = a._vis_cx
			s.vis_cz = a._vis_cz
			a._sim_state = s
		else:
			s.pos = a.position

		var st: int = a.state
		s.state = st
		s.hunger = a.hunger
		s.move_speed = a.move_speed
		s.hunger_rate = a._hunger_rate
		s.action_timer = a._action_timer
		s.think_timer = a._think_timer
		s.ground_tver = a._ground_terrain_ver
		s.vis_slice = a._vis_slice
		s.vis_cver = a._vis_chunk_ver

		var fl: int = 0
		if a.caste == GameConstants.AntCaste.QUEEN: fl |= IF_QUEEN
		if a._has_visual_root: fl |= IF_HAS_VROOT
		if a._has_tripods: fl |= IF_HAS_TRIPODS
		if a._has_antennae: fl |= IF_HAS_ANTENNAE
		if a._body_shadow_on: fl |= IF_SHADOW_ON
		if a._ground_terrain_ver == tver: fl |= IF_TVER_MATCH
		if a._anim_frame_skip != 0: fl |= IF_ANIM_SKIP
		if a.carrying_amount > 0.05: fl |= IF_CARRYING
		if a.visible: fl |= IF_VISIBLE

		if st == AntUnit.State.MOVE_TO_TASK:
			if a._waiting_for_path:
				fl |= IF_WAITING_PATH
			if a._wp_valid:
				fl |= IF_WP_VALID
				s.wp_pos = a._wp_pos
				s.wp_cell = a._wp_cell
			if a.pending_task == "hunt":
				fl |= IF_HUNT_TASK
			var p_sz: int = a.path.size()
			if a.path_idx < p_sz:
				fl |= IF_HAS_NEXT_WP
				if a.path_idx < p_sz - 1:
					fl |= IF_NOT_LAST_WP
				if not a._wp_valid:
					s.wp_cell = a.path[a.path_idx]
		s.in_flags = fl
		s.out_flags = 0

		_states[count] = s
		_ants_buf[count] = a
		count += 1

	var nb: int = clampi(mini(batch_count, count / 12), 2, batch_count)
	last_ant_count = count
	last_batch_count = nb
	if count <= 0:
		return

	# 2. Parallel WorkerThreadPool dispatch
	var gid: int = WorkerThreadPool.add_group_task(
		_worker_step_slice.bind(count, nb, delta, speed_mult, slice_y, cam_pos, snap_vox, snap_cy, snap_act, snap_rooms, room_y_mask, tver, cver, wseed, total_ants),
		nb,
		-1,
		true
	)
	WorkerThreadPool.wait_for_group_task_completion(gid)
	total_parallel_ticks += 1

	# 3. Main-thread writeback (only touches Node3D when out_flags bit is set!)
	for i in range(count):
		var a: AntUnit = _ants_buf[i]
		if not is_instance_valid(a):
			continue
		var s: AntSimState = _states[i]
		var ofl: int = s.out_flags
		var infl: int = s.in_flags

		a.hunger = s.hunger
		a._action_timer = s.action_timer
		a._think_timer = s.think_timer
		a._vy = s.vy
		a._walk_phase = s.walk_phase
		a._antenna_phase = s.antenna_phase
		a._stuck_timer = s.stuck_timer
		a._queen_bob = s.queen_bob
		a._anim_frame_skip = 1 if (infl & IF_ANIM_SKIP) != 0 else 0

		if ofl == 0:
			continue

		if (ofl & OF_GROUND_UPDATED) != 0:
			a._cached_ground_y = s.ground_y
			a._ground_x = s.ground_x
			a._ground_z = s.ground_z
			a._ground_terrain_ver = tver
		if (ofl & OF_MOVED) != 0:
			a.position = s.pos
		if (ofl & OF_ROT_Y) != 0:
			a.rotation.y = s.rot_y
		if (ofl & OF_PITCH) != 0:
			a._current_pitch = s.pitch
			if a._has_visual_root:
				a.visual_root.rotation.x = a._current_pitch
		if (ofl & OF_TRIPOD) != 0 and a._has_tripods:
			a.tripod_a.rotation.y = s.out_tripod_rot
			a.tripod_a.position.y = s.out_tripod_a_y
			a.tripod_b.rotation.y = -s.out_tripod_rot
			a.tripod_b.position.y = s.out_tripod_b_y
		if (ofl & OF_ANTENNA) != 0 and a._has_antennae:
			a.antennae_node.rotation.x = s.out_ant_rot_x
		if (ofl & OF_VIS_CHANGED) != 0:
			a._vis_slice = s.vis_slice
			a._vis_chunk_ver = s.vis_cver
			a._vis_cx = s.vis_cx
			a._vis_cz = s.vis_cz
			a.visible = (infl & IF_VISIBLE) != 0
		if (ofl & OF_SHADOW_CHANGED) != 0 and a._body_mi != null:
			var want_sh: bool = (infl & IF_SHADOW_ON) != 0
			a._body_shadow_on = want_sh
			a._body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if (ofl & OF_WP_COMPUTED) != 0:
			a._wp_pos = s.wp_pos
			a._wp_cell = s.wp_cell
			a._wp_valid = true
		if (ofl & OF_LAST_POS_UPDATED) != 0:
			a._last_pos = s.last_pos

		if (ofl & OF_STARVE_DMG) != 0:
			a.take_damage(delta * 0.55)
			if not is_instance_valid(a) or a.hp <= 0.0:
				continue

		if (ofl & OF_CRIT_HUNGER) != 0 and colony.can_ant_eat(a):
			a.clear_build_carry_visual()
			a.state = AntUnit.State.IDLE
			a._think_timer = 0.05
			continue

		if a.state == AntUnit.State.MOVE_TO_TASK and (infl & IF_HUNT_TASK) != 0 and a.target_prey != null and is_instance_valid(a.target_prey):
			if a.position.distance_to(a.target_prey.position) < 1.15:
				a.path.clear()
				a._waiting_for_path = false
				a.state = AntUnit.State.HUNTING
				continue

		if (ofl & OF_WP_ARRIVED) != 0:
			if a.path_idx >= a.path.size():
				a._wp_valid = false
				a.state = a._key_to_state(a.pending_task)
				a._action_timer = 0.0
			else:
				a.path_idx += 1
				a._wp_valid = false
				if a.path_idx >= a.path.size():
					a.position.x = s.wp_pos.x
					a.position.z = s.wp_pos.z
					a._snap_to_ground(delta)
					a.state = a._key_to_state(a.pending_task)
					a._action_timer = 0.0
			continue

		if (ofl & OF_STUCK) != 0:
			a.path.clear()
			a.clear_build_carry_visual()
			a.state = AntUnit.State.IDLE
			a._think_timer = 0.35
			continue

		if (ofl & OF_THINK_READY) != 0:
			if a.state == AntUnit.State.IDLE:
				if a.carrying_amount > 0.05:
					a._think_timer = 0.25
					a._start_drop_trip()
				else:
					var assigned: bool = colony.try_assign_task_to_ant(a)
					a._think_timer = randf_range(0.32, 0.72) if assigned else randf_range(0.08, 0.22)
			elif a.state == AntUnit.State.PATROL:
				a.state = AntUnit.State.IDLE
				a._think_timer = randf_range(0.45, 1.0)
			continue

		if (ofl & OF_RUN_WORK_STATE) != 0:
			var h_spd_mult: float = 1.0 if a.hunger < AntUnit.HUNGER_SLOW_THRESHOLD else (0.72 if a.hunger < AntUnit.HUNGER_STARVE_THRESHOLD else 0.48)
			var speed_eff: float = a.move_speed * speed_mult * h_spd_mult
			match a.state:
				AntUnit.State.DIGGING:
					a._tick_digging(delta)
				AntUnit.State.BUILDING:
					a._tick_building(delta)
				AntUnit.State.FORAGING:
					a._tick_foraging(delta)
				AntUnit.State.FEEDING_FUNGI:
					a._tick_feed_fungi(delta)
				AntUnit.State.HARVESTING_FUNGI:
					a._tick_harvest_fungi(delta)
				AntUnit.State.TENDING_BROOD:
					a._tick_tend_brood(delta)
				AntUnit.State.EATING:
					a._tick_eating(delta)
				AntUnit.State.HUNTING:
					a._tick_hunting(delta, speed_eff)
				AntUnit.State.FIGHTING_RIVAL:
					a._tick_fighting_rival(delta, speed_eff)
				AntUnit.State.HAULING_DROP:
					a._finish_drop()
			if is_instance_valid(a):
				a._snap_to_ground(delta)
