class_name SaveManager
extends RefCounted

const SAVES_DIR: String = "user://saves"
const SETTINGS_PATH: String = "user://settings.cfg"
const AUTOSAVE_SLOT: String = "autosave"
const MANUAL_SLOTS: Array[String] = ["slot_1", "slot_2", "slot_3"]
const ALL_SLOTS: Array[String] = ["autosave", "slot_1", "slot_2", "slot_3"]

static func default_settings() -> Dictionary:
	return {
		"render_distance": GameConstants.DEFAULT_RENDER_DISTANCE,
		"brightness": 1.0,
		"default_speed_idx": 1,
		"autosave_minutes": 3,
		"show_chunk_borders": false,
		"spectator_orbit": true,
		"graphics_preset": 2,
		"msaa_3d": Viewport.MSAA_2X,
		"ssao_enabled": true,
		"glow_enabled": true,
		"shadows_enabled": true,
		"render_scale": 1.0,
		"upscaler_mode": 0,
		"upscaler_quality": 0,
		"fsr_sharpness": 0.20,
		"vram_budget_mb": 768,
		"show_vram_hud": true,
		"vsync_mode": 0,
		"max_fps": 0,
	}

static func load_settings(path: String = SETTINGS_PATH) -> Dictionary:
	var out: Dictionary = default_settings()
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) != OK:
		return out
	out["render_distance"] = clampi(int(cfg.get_value("video", "render_distance", out["render_distance"])), GameConstants.MIN_RENDER_DISTANCE, GameConstants.MAX_RENDER_DISTANCE)
	out["brightness"] = clampf(float(cfg.get_value("video", "brightness", out["brightness"])), 0.65, 1.25)
	out["show_chunk_borders"] = bool(cfg.get_value("video", "show_chunk_borders", out["show_chunk_borders"]))
	out["graphics_preset"] = clampi(int(cfg.get_value("video", "graphics_preset", out["graphics_preset"])), 0, 3)
	out["msaa_3d"] = clampi(int(cfg.get_value("video", "msaa_3d", out["msaa_3d"])), Viewport.MSAA_DISABLED, Viewport.MSAA_4X)
	out["ssao_enabled"] = bool(cfg.get_value("video", "ssao_enabled", out["ssao_enabled"]))
	out["glow_enabled"] = bool(cfg.get_value("video", "glow_enabled", out["glow_enabled"]))
	out["shadows_enabled"] = bool(cfg.get_value("video", "shadows_enabled", out["shadows_enabled"]))
	out["render_scale"] = clampf(float(cfg.get_value("video", "render_scale", out["render_scale"])), 0.50, 1.0)
	out["upscaler_mode"] = clampi(int(cfg.get_value("video", "upscaler_mode", out["upscaler_mode"])), 0, 3)
	out["upscaler_quality"] = clampi(int(cfg.get_value("video", "upscaler_quality", out["upscaler_quality"])), 0, 5)
	out["fsr_sharpness"] = clampf(float(cfg.get_value("video", "fsr_sharpness", out["fsr_sharpness"])), 0.0, 2.0)
	out["vram_budget_mb"] = clampi(int(cfg.get_value("video", "vram_budget_mb", out["vram_budget_mb"])), 128, 4096)
	out["show_vram_hud"] = bool(cfg.get_value("video", "show_vram_hud", out["show_vram_hud"]))
	out["vsync_mode"] = clampi(int(cfg.get_value("video", "vsync_mode", out["vsync_mode"])), 0, 2)
	out["max_fps"] = clampi(int(cfg.get_value("video", "max_fps", out["max_fps"])), 0, 360)
	out["default_speed_idx"] = clampi(int(cfg.get_value("gameplay", "default_speed_idx", out["default_speed_idx"])), 0, 3)
	out["autosave_minutes"] = int(cfg.get_value("gameplay", "autosave_minutes", out["autosave_minutes"]))
	out["spectator_orbit"] = bool(cfg.get_value("gameplay", "spectator_orbit", out["spectator_orbit"]))
	return out

static func save_settings(settings: Dictionary, path: String = SETTINGS_PATH) -> bool:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("video", "render_distance", clampi(int(settings.get("render_distance", 3)), GameConstants.MIN_RENDER_DISTANCE, GameConstants.MAX_RENDER_DISTANCE))
	cfg.set_value("video", "brightness", clampf(float(settings.get("brightness", 1.0)), 0.65, 1.25))
	cfg.set_value("video", "show_chunk_borders", bool(settings.get("show_chunk_borders", false)))
	cfg.set_value("video", "graphics_preset", clampi(int(settings.get("graphics_preset", 2)), 0, 3))
	cfg.set_value("video", "msaa_3d", clampi(int(settings.get("msaa_3d", Viewport.MSAA_2X)), Viewport.MSAA_DISABLED, Viewport.MSAA_4X))
	cfg.set_value("video", "ssao_enabled", bool(settings.get("ssao_enabled", true)))
	cfg.set_value("video", "glow_enabled", bool(settings.get("glow_enabled", true)))
	cfg.set_value("video", "shadows_enabled", bool(settings.get("shadows_enabled", true)))
	cfg.set_value("video", "render_scale", clampf(float(settings.get("render_scale", 1.0)), 0.50, 1.0))
	cfg.set_value("video", "upscaler_mode", clampi(int(settings.get("upscaler_mode", 0)), 0, 3))
	cfg.set_value("video", "upscaler_quality", clampi(int(settings.get("upscaler_quality", 0)), 0, 5))
	cfg.set_value("video", "fsr_sharpness", clampf(float(settings.get("fsr_sharpness", 0.20)), 0.0, 2.0))
	cfg.set_value("video", "vram_budget_mb", clampi(int(settings.get("vram_budget_mb", 768)), 128, 4096))
	cfg.set_value("video", "show_vram_hud", bool(settings.get("show_vram_hud", true)))
	cfg.set_value("video", "vsync_mode", clampi(int(settings.get("vsync_mode", 0)), 0, 2))
	cfg.set_value("video", "max_fps", clampi(int(settings.get("max_fps", 0)), 0, 360))
	cfg.set_value("gameplay", "default_speed_idx", clampi(int(settings.get("default_speed_idx", 1)), 0, 3))
	cfg.set_value("gameplay", "autosave_minutes", int(settings.get("autosave_minutes", 3)))
	cfg.set_value("gameplay", "spectator_orbit", bool(settings.get("spectator_orbit", true)))
	return cfg.save(path) == OK

static func encode_voxels_rle(voxels: PackedByteArray) -> Array:
	var out: Array = []
	var n: int = voxels.size()
	if n == 0:
		return out
	var cur: int = int(voxels[0])
	var run: int = 1
	for i in range(1, n):
		var v: int = int(voxels[i])
		if v == cur:
			run += 1
		else:
			out.append(cur)
			out.append(run)
			cur = v
			run = 1
	out.append(cur)
	out.append(run)
	return out

static func decode_voxels_rle(rle: Array, expected_size: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(expected_size)
	var pos: int = 0
	var i: int = 0
	var rlen: int = rle.size()
	while i + 1 < rlen and pos < expected_size:
		var val: int = int(rle[i])
		var count: int = int(rle[i + 1])
		var end_p: int = mini(expected_size, pos + count)
		for p in range(pos, end_p):
			out[p] = val
		pos = end_p
		i += 2
	return out

static func slot_path(slot_id: String) -> String:
	return "%s/%s.json" % [SAVES_DIR, slot_id]

static func _ensure_saves_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVES_DIR))

static func save_game(slot_id: String, colony: ColonyManager, world: VoxelWorld, room_mgr: RoomManager, game_mode: int, slice_y: int, rival_mgr: RivalColonyManager = null) -> bool:
	if colony == null or world == null or room_mgr == null:
		return false
	_ensure_saves_dir()

	var race: Dictionary = AntRaceData.get_race(colony.race_id)
	var rooms_out: Array = []
	for k in room_mgr.tiles.keys():
		var c: Vector3i = k as Vector3i
		var td: Dictionary = room_mgr.tiles[k] as Dictionary
		rooms_out.append({
			"x": c.x,
			"y": c.y,
			"z": c.z,
			"type": int(td.get("type", 0)),
			"mulch": float(td.get("mulch", 0.0)),
			"growth": float(td.get("growth", 0.0)),
			"ready_food": int(td.get("ready_food", 0)),
		})

	var dig_out: Array = []
	for dk in colony.dig_orders.keys():
		var dc: Vector3i = dk as Vector3i
		dig_out.append({"x": dc.x, "y": dc.y, "z": dc.z, "p": float(colony.dig_orders[dk])})

	var build_out: Array = []
	for bk in colony.build_orders.keys():
		var bc: Vector3i = bk as Vector3i
		var bo: Dictionary = colony.build_orders[bk] as Dictionary
		build_out.append({"x": bc.x, "y": bc.y, "z": bc.z, "vt": int(bo.get("voxel_type", 7)), "p": float(bo.get("progress", 0.0))})

	var tiers_out: Dictionary = {}
	for tk in colony.caste_tiers.keys():
		tiers_out[str(int(tk))] = int(colony.caste_tiers[tk])

	var ants_out: Array = []
	for a in colony.ants:
		if not is_instance_valid(a):
			continue
		ants_out.append({
			"caste": a.caste,
			"tier": a.tier,
			"hp": a.hp,
			"hunger": a.hunger,
			"pos": [a.position.x, a.position.y, a.position.z],
			"carrying_key": a.carrying_key,
			"carrying_amount": a.carrying_amount,
			"carrying_bonus_resin": a.carrying_bonus_resin,
			"carrying_bonus_meat": a.carrying_bonus_meat,
			"carrying_extras": a.carrying_extras.duplicate(),
		})

	var brood_out: Array = []
	for b in colony.brood_items:
		var bc2: Vector3i = b["cell"] as Vector3i
		brood_out.append({
			"caste": int(b["caste"]),
			"tier": int(b["tier"]),
			"progress": float(b["progress"]),
			"duration": float(b["duration"]),
			"cell": [bc2.x, bc2.y, bc2.z],
			"tend_timer": float(b["tend_timer"]),
			"milk_cooldown": float(b["milk_cooldown"]),
		})

	var payload: Dictionary = {
		"meta": {
			"version": 2,
			"slot_id": slot_id,
			"saved_at": Time.get_datetime_string_from_system(false, true),
			"race_id": colony.race_id,
			"race_name": str(race.get("short_name", "Ants")),
			"game_mode": game_mode,
			"day_count": colony.day_count,
			"pop": ants_out.size(),
			"queen_level": colony.queen_level,
			"rooms_built": colony.get_built_room_count(),
		},
		"world": {
			"seed": world.world_seed,
			"slice_y": slice_y,
			"infinite": true,
			"modified_chunks": world.get_modified_chunks_rle(),
		},
		"rivals": rival_mgr.serialize_state() if rival_mgr != null else [],
		"rooms": rooms_out,
		"colony": {
			"race_id": colony.race_id,
			"day_time": colony.day_time,
			"day_count": colony.day_count,
			"queen_level": colony.queen_level,
			"auto_hatch": colony.auto_hatch,
			"egg_progress": colony.egg_progress,
			"resources": colony.resources.duplicate(),
			"caste_tiers": tiers_out,
			"unlocked_skills": colony.unlocked_skills.duplicate(),
			"unlocked_room_skills": colony.unlocked_room_skills.duplicate(),
			"stats": {
				"total_food_gathered": colony.total_food_gathered,
				"total_voxels_mined": colony.total_voxels_mined,
				"total_voxels_built": colony.total_voxels_built,
				"total_prey_hunted": colony.total_prey_hunted,
				"total_fungi_fed": colony.total_fungi_fed,
				"total_brood_tended": colony.total_brood_tended,
				"total_specialty_harvests": colony.total_specialty_harvests,
				"total_meals_eaten": colony.total_meals_eaten,
				"total_food_eaten": colony.total_food_eaten,
			},
			"milestones": colony.milestones.duplicate(true),
			"dig_orders": dig_out,
			"build_orders": build_out,
			"rally_active": colony.rally_active,
			"rally_cell": [colony.rally_cell.x, colony.rally_cell.y, colony.rally_cell.z],
		},
		"ants": ants_out,
		"brood": brood_out,
	}

	var f: FileAccess = FileAccess.open(slot_path(slot_id), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload))
	f.close()
	return true

static func load_game_data(slot_id: String) -> Dictionary:
	var p: String = slot_path(slot_id)
	if not FileAccess.file_exists(p):
		return {}
	var f: FileAccess = FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var txt: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}

static func list_saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid in ALL_SLOTS:
		var data: Dictionary = load_game_data(sid)
		if data.is_empty():
			out.append({"slot_id": sid, "exists": false})
		else:
			var meta: Dictionary = (data.get("meta", {}) as Dictionary).duplicate()
			meta["slot_id"] = sid
			meta["exists"] = true
			out.append(meta)
	return out

static func delete_save(slot_id: String) -> bool:
	var p: String = slot_path(slot_id)
	if not FileAccess.file_exists(p):
		return false
	var err: Error = DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	return err == OK
