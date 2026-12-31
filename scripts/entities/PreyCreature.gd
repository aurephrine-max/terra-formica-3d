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
var decay_timer: float = 90.0

var world: VoxelWorld
var visual: Node3D
var _wander_target: Vector3 = Vector3.ZERO
var _wander_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _bob_phase: float = 0.0
var _hit_flash: float = 0.0
var _recent_attacker: Node3D = null

func setup(p_id: int, p_type: int, p_world: VoxelWorld, spawn_pos: Vector3) -> void:
	prey_id = p_id
	prey_type = p_type
	world = p_world
	position = spawn_pos
	_wander_target = spawn_pos
	_bob_phase = randf() * TAU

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

	hp = max_hp
	meat_remaining = food_bounty

	visual = AntMeshBuilder.build_prey_visual(prey_type)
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
			visual.scale = Vector3(0.95, 0.72, 0.95)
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
		var s: float = clampf(0.28 + (meat_remaining / maxf(1.0, food_bounty)) * 0.72, 0.25, 1.0)
		visual.scale = Vector3(s, s * 0.7, s)
	return {"food": take, "meat": take * 0.75, "resin": r_bonus}

func is_depleted() -> bool:
	return is_dead and (meat_remaining <= 0.05 or decay_timer <= 0.0)

func tick(delta: float) -> void:
	if is_dead:
		decay_timer -= delta
		return

	_bob_phase += delta * (4.0 + move_speed * 2.0)
	if _attack_cooldown > 0.0:
		_attack_cooldown -= delta

	if _hit_flash > 0.0:
		_hit_flash -= delta
		if is_instance_valid(visual):
			visual.scale = Vector3(1.12, 0.88, 1.12)
	elif is_instance_valid(visual):
		visual.scale = Vector3.ONE
		visual.position.y = absf(sin(_bob_phase)) * 0.04

	# Fight back if attacked and capable
	if attack_damage > 0.0 and _recent_attacker != null and is_instance_valid(_recent_attacker):
		var d: float = position.distance_to(_recent_attacker.position)
		if d < 1.35:
			var dir_f: Vector3 = (_recent_attacker.position - position)
			dir_f.y = 0.0
			if dir_f.length_squared() > 0.001:
				rotation.y = atan2(-dir_f.x, -dir_f.z)
			if _attack_cooldown <= 0.0:
				_attack_cooldown = 1.55
				if _recent_attacker.has_method("take_damage"):
					_recent_attacker.take_damage(attack_damage)
			return
		elif d > 5.0:
			_recent_attacker = null

	var ent: Vector3i = GameConstants.ENTRANCE_POS
	# Gentle surface wandering
	_wander_timer -= delta
	var to_t: Vector3 = Vector3(_wander_target.x - position.x, 0.0, _wander_target.z - position.z)
	if _wander_timer <= 0.0 or to_t.length() < 0.45:
		_wander_timer = randf_range(3.0, 6.5)
		var ang: float = randf() * TAU
		var dist: float = randf_range(2.0, 5.5)
		var tx: float = clampf(position.x + cos(ang) * dist, 3.0, float(GameConstants.WORLD_X - 4))
		var tz: float = clampf(position.z + sin(ang) * dist, 3.0, float(GameConstants.WORLD_Z - 4))
		if Vector2(tx - float(ent.x), tz - float(ent.z)).length() < 3.5:
			tx = float(ent.x - 9) if tx < float(ent.x) else float(ent.x + 9)
		_wander_target = Vector3(tx, position.y, tz)
		to_t = Vector3(_wander_target.x - position.x, 0.0, _wander_target.z - position.z)

	if to_t.length_squared() > 0.01:
		var dir: Vector3 = to_t.normalized()
		var step: Vector3 = dir * move_speed * delta
		var nx: float = clampf(position.x + step.x, 2.5, float(GameConstants.WORLD_X - 3))
		var nz: float = clampf(position.z + step.z, 2.5, float(GameConstants.WORLD_Z - 3))
		var sy: int = world.get_surface_y(int(floorf(nx)), int(floorf(nz))) if world != null else GameConstants.SURFACE_Y
		position.x = nx
		position.z = nz
		if world != null:
			position.y = world.get_exact_floor_y(nx, nz, sy + 1)
		else:
			position.y = float(sy + 1)
		rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 6.0, 0.0, 1.0))

func update_visibility(slice_y: int, p_world: VoxelWorld = null) -> void:
	var slice_ok: bool = (slice_y >= GameConstants.SURFACE_Y)
	var chunk_ok: bool = true
	if p_world != null:
		chunk_ok = p_world.is_world_pos_in_active_chunk(position)
	visible = slice_ok and chunk_ok

func update_slice_visibility(slice_y: int) -> void:
	update_visibility(slice_y, world)
