class_name PreyCreature
extends Node3D

signal died(prey: PreyCreature)

var prey_id: int = 0
var prey_type: int = GameConstants.PreyType.GRUB
var prey_label: String = "Grub"
var max_hp: float = 30.0
var hp: float = 30.0
var attack_damage: float = 0.0
var move_speed: float = 1.4
var food_bounty: float = 18.0
var resin_bounty: float = 0.0
var meat_remaining: float = 18.0
var is_dead: bool = false
var is_titan: bool = false
var attack_reach: float = 1.35
var harvest_reach: float = 1.05
var base_visual_scale: float = 1.0
var decay_timer: float = 90.0

var world: VoxelWorld
var visual: Node3D
var _wander_target: Vector3 = Vector3.ZERO
var _wander_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _bob_phase: float = 0.0
var _hit_flash: float = 0.0
var _recent_attacker: Node3D = null
var _vis_slice: int = -999
var _vis_chunk_ver: int = -1
var _vis_cx: int = 999999
var _vis_cz: int = 999999
var _offscreen_dt: float = 0.0
var _offscreen_skip: int = 0

func setup(p_id: int, p_type: int, p_world: VoxelWorld, spawn_pos: Vector3) -> void:
	prey_id = p_id
	prey_type = p_type
	is_titan = GameConstants.is_prey_titan(p_type)
	world = p_world
	position = spawn_pos
	_wander_target = spawn_pos
	_bob_phase = randf() * TAU
	attack_reach = 1.35
	harvest_reach = 1.05
	base_visual_scale = 1.0
	decay_timer = 180.0 if is_titan else 90.0

	match p_type:
		GameConstants.PreyType.GRUB:
			prey_label = "Forest Grub"
			max_hp = 26.0
			attack_damage = 0.0
			move_speed = 0.68
			food_bounty = 20.0
			resin_bounty = 0.0
		GameConstants.PreyType.BEETLE:
			prey_label = "Forest Beetle"
			max_hp = 52.0
			attack_damage = 5.5
			move_speed = 1.15
			food_bounty = 28.0
			resin_bounty = 3.0
		GameConstants.PreyType.TERMITE:
			prey_label = "Bark Termite"
			max_hp = 22.0
			attack_damage = 2.0
			move_speed = 1.45
			food_bounty = 14.0
			resin_bounty = 1.0
		GameConstants.PreyType.SPIDER:
			prey_label = "Wolf Spider"
			max_hp = 88.0
			attack_damage = 11.5
			move_speed = 1.65
			food_bounty = 48.0
			resin_bounty = 6.0
		GameConstants.PreyType.CRICKET:
			prey_label = "Meadow Cricket"
			max_hp = 34.0
			attack_damage = 3.0
			move_speed = 1.95
			food_bounty = 24.0
			resin_bounty = 1.0
		GameConstants.PreyType.LADYBUG:
			prey_label = "Spotted Ladybug"
			max_hp = 42.0
			attack_damage = 2.5
			move_speed = 1.25
			food_bounty = 26.0
			resin_bounty = 4.0
		GameConstants.PreyType.MANTIS:
			prey_label = "Praying Mantis"
			max_hp = 115.0
			attack_damage = 15.0
			move_speed = 1.55
			food_bounty = 62.0
			resin_bounty = 8.0
		GameConstants.PreyType.SCORPION:
			prey_label = "Bark Scorpion"
			max_hp = 145.0
			attack_damage = 18.0
			move_speed = 1.35
			food_bounty = 75.0
			resin_bounty = 12.0
		GameConstants.PreyType.LIZARD:
			prey_label = "Forest Skink Lizard"
			max_hp = 420.0
			attack_damage = 26.0
			move_speed = 1.45
			food_bounty = 210.0
			resin_bounty = 24.0
			attack_reach = 2.15
			harvest_reach = 1.80
			base_visual_scale = 1.45
		GameConstants.PreyType.TOAD:
			prey_label = "Mossback Giant Toad"
			max_hp = 520.0
			attack_damage = 30.0
			move_speed = 0.92
			food_bounty = 250.0
			resin_bounty = 28.0
			attack_reach = 2.20
			harvest_reach = 1.85
			base_visual_scale = 1.50
		GameConstants.PreyType.CENTIPEDE:
			prey_label = "Crimson Titan Centipede"
			max_hp = 360.0
			attack_damage = 24.0
			move_speed = 1.75
			food_bounty = 185.0
			resin_bounty = 30.0
			attack_reach = 2.10
			harvest_reach = 1.80
			base_visual_scale = 1.35

	hp = max_hp
	meat_remaining = food_bounty

	visual = AntMeshBuilder.build_prey_visual(prey_type)
	visual.scale = Vector3.ONE * base_visual_scale
	add_child(visual)

func take_damage(amount: float, attacker: Node3D = null) -> bool:
	if is_dead:
		return false
	hp -= amount
	_hit_flash = 0.14
	if attacker != null and is_instance_valid(attacker):
		_recent_attacker = attacker
	if hp <= 0.0:
		hp = 0.0
		is_dead = true
		if is_instance_valid(visual):
			visual.rotation.z = PI * 0.45
			visual.scale = Vector3(0.95, 0.72, 0.95) * base_visual_scale
		died.emit(self)
		return true
	return false

func harvest_meat(amount: float) -> Dictionary:
	if not is_dead or meat_remaining <= 0.0:
		return {}
	var take: float = minf(meat_remaining, amount)
	meat_remaining -= take
	var r_bonus: float = 0.0
	if meat_remaining <= 0.05 and resin_bounty > 0.0:
		r_bonus = resin_bounty
		resin_bounty = 0.0
	if is_instance_valid(visual):
		var s: float = clampf(0.28 + (meat_remaining / maxf(1.0, food_bounty)) * 0.72, 0.25, 1.0) * base_visual_scale
		visual.scale = Vector3(s, s * 0.7, s)
	return {"food": take, "meat": take * 0.75, "resin": r_bonus}

func is_depleted() -> bool:
	return is_dead and (meat_remaining <= 0.05 or decay_timer <= 0.0)

func tick(delta: float, nearby_ants: Array = []) -> void:
	if is_dead:
		decay_timer -= delta
		return

	_bob_phase += delta * (4.0 + move_speed * 2.0)
	if _attack_cooldown > 0.0:
		_attack_cooldown -= delta

	var eff_delta: float = delta
	if visible:
		_offscreen_dt = 0.0
		_offscreen_skip = 0
		if _hit_flash > 0.0:
			_hit_flash -= delta
			if is_instance_valid(visual):
				visual.scale = Vector3(1.12, 0.88, 1.12) * base_visual_scale
		elif is_instance_valid(visual):
			visual.scale = Vector3.ONE * base_visual_scale
			visual.position.y = absf(sin(_bob_phase)) * (0.07 if is_titan else 0.04)
	else:
		if _hit_flash > 0.0:
			_hit_flash -= delta
		if _recent_attacker == null or not is_instance_valid(_recent_attacker):
			_offscreen_dt += delta
			_offscreen_skip += 1
			if _offscreen_skip < 3:
				return
			eff_delta = _offscreen_dt
			_offscreen_dt = 0.0
			_offscreen_skip = 0

	# Fight back if attacked and capable (Titans cleave up to 2 extra nearby ants!)
	if attack_damage > 0.0 and _recent_attacker != null and is_instance_valid(_recent_attacker):
		var d: float = position.distance_to(_recent_attacker.position)
		if d < attack_reach:
			var dir_f: Vector3 = (_recent_attacker.position - position)
			dir_f.y = 0.0
			if dir_f.length_squared() > 0.001:
				rotation.y = atan2(-dir_f.x, -dir_f.z)
			if _attack_cooldown <= 0.0:
				_attack_cooldown = 1.95 if is_titan else 1.55
				if _recent_attacker.has_method("take_damage"):
					_recent_attacker.take_damage(attack_damage)
				if is_titan and not nearby_ants.is_empty():
					var cleaved: int = 0
					var cleave_dmg: float = attack_damage * 0.45
					for oa in nearby_ants:
						if cleaved >= 2:
							break
						if oa == _recent_attacker or not is_instance_valid(oa):
							continue
						if position.distance_to((oa as Node3D).position) < attack_reach and oa.has_method("take_damage"):
							oa.take_damage(cleave_dmg)
							cleaved += 1
			return
		elif d > (7.5 if is_titan else 5.0):
			_recent_attacker = null

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	var min_ent_dist: float = 18.0 if is_titan else 3.5
	# Gentle surface wandering
	_wander_timer -= eff_delta
	var to_t: Vector3 = Vector3(_wander_target.x - position.x, 0.0, _wander_target.z - position.z)
	if _wander_timer <= 0.0 or to_t.length() < 0.45:
		_wander_timer = randf_range(3.0, 6.5)
		var ang: float = randf() * TAU
		var dist: float = randf_range(2.0, 5.5)
		var tx: float = position.x + cos(ang) * dist
		var tz: float = position.z + sin(ang) * dist
		var d_ent: float = Vector2(tx - float(ent.x), tz - float(ent.z)).length()
		if d_ent < min_ent_dist:
			var push_d: float = 22.0 if is_titan else 9.0
			tx = float(ent.x - push_d) if tx < float(ent.x) else float(ent.x + push_d)
		elif d_ent > 64.0:
			var back: Vector2 = Vector2(float(ent.x) - position.x, float(ent.z) - position.z).normalized()
			tx = position.x + back.x * dist
			tz = position.z + back.y * dist
		_wander_target = Vector3(tx, position.y, tz)
		to_t = Vector3(_wander_target.x - position.x, 0.0, _wander_target.z - position.z)

	if to_t.length_squared() > 0.01:
		var dir: Vector3 = to_t.normalized()
		var step: Vector3 = dir * move_speed * eff_delta
		var nx: float = position.x + step.x
		var nz: float = position.z + step.z
		var sy: int = world.get_surface_y(int(floorf(nx)), int(floorf(nz))) if world != null else GameConstants.SURFACE_Y
		position.x = nx
		position.z = nz
		if world != null:
			position.y = world.get_exact_floor_y(nx, nz, sy + 1)
		else:
			position.y = float(sy + 1)
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(eff_delta * 6.0, 0.0, 1.0))

func update_visibility(slice_y: int, p_world: VoxelWorld = null) -> void:
	var slice_ok: bool = (slice_y >= GameConstants.SURFACE_Y)
	var chunk_ok: bool = true
	if p_world != null:
		chunk_ok = p_world.is_world_pos_in_active_chunk(position)
		_vis_chunk_ver = p_world.active_chunks_version
	_vis_slice = slice_y
	_vis_cx = int(floorf(position.x * 0.125))
	_vis_cz = int(floorf(position.z * 0.125))
	visible = slice_ok and chunk_ok

func update_visibility_if_needed(slice_y: int, p_world: VoxelWorld = null) -> void:
	var cver: int = p_world.active_chunks_version if p_world != null else 0
	var cx: int = int(floorf(position.x * 0.125))
	var cz: int = int(floorf(position.z * 0.125))
	if slice_y != _vis_slice or cver != _vis_chunk_ver or cx != _vis_cx or cz != _vis_cz:
		update_visibility(slice_y, p_world)

func update_slice_visibility(slice_y: int) -> void:
	update_visibility(slice_y, world)
