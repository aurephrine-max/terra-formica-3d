class_name GameConstants
extends RefCounted

const WORLD_X: int = 96
const WORLD_Y: int = 12
const WORLD_Z: int = 96
const CHUNK_SIZE: int = 8
const CHUNKS_X: int = 12
const CHUNKS_Z: int = 12
const DEFAULT_RENDER_DISTANCE: int = 3
const MIN_RENDER_DISTANCE: int = 2
const MAX_RENDER_DISTANCE: int = 8
const SURFACE_Y: int = 8
const NEST_Y: int = 5
const QUEEN_POS: Vector3i = Vector3i(48, 5, 48)
const ENTRANCE_POS: Vector3i = Vector3i(48, 9, 41)

enum VoxelType {
	AIR = 0,
	BEDROCK = 1,
	TOPSOIL = 2,
	DIRT = 3,
	CLAY = 4,
	STONE = 5,
	ORE_RESIN = 6,
	BUILT_CLAY = 7,
	BUILT_STONE = 8,
	BUILT_RESIN = 9,
	BUILT_RAMP = 10,
}

enum RoomType {
	NONE = 0,
	QUEEN_CHAMBER = 1,
	FOOD_STORAGE = 2,
	RESOURCE_DEPOT = 3,
	FUNGUS_GARDEN = 4,
	NURSERY = 5,
	BARRACKS = 6,
}

enum ToolMode {
	MINE = 0,
	BUILD = 1,
	ROOM = 2,
	CLEAR = 3,
	RALLY = 4,
}

enum MinePattern {
	BOX = 0,
	QUARRY = 1,
	STAIRS = 2,
}

const MAX_MINE_DEPTH: int = WORLD_Y - 2

enum AntRace {
	MUSHROOM = 0,
	NECTAR = 1,
	VAMPIRE = 2,
	RED = 3,
	BLACK = 4,
}

enum AntCaste {
	QUEEN = 0,
	WORKER = 1,
	SPECIALIST = 2,
	SOLDIER = 3,
}

const MAX_ANT_POPULATION: int = 500
const MAX_QUEEN_LEVEL: int = 6
const MAX_CASTE_TIER: int = 5
const CASTE_WORKER: int = AntCaste.WORKER
const CASTE_FARMER: int = AntCaste.SPECIALIST
const CASTE_WARRIOR: int = AntCaste.SOLDIER

const BROOD_BASE_TIME: Dictionary = {
	AntCaste.WORKER: 14.0,
	AntCaste.SPECIALIST: 20.0,
	AntCaste.SOLDIER: 28.0,
}

const BROOD_TIER_TIME_STEP: Dictionary = {
	AntCaste.WORKER: 2.5,
	AntCaste.SPECIALIST: 3.5,
	AntCaste.SOLDIER: 4.5,
}

const RACE_FARM_ROOM_INFO: Dictionary = {
	AntRace.MUSHROOM: {
		"name": "Fungus Garden",
		"short": "Fungi Farm",
		"desc": "Ants feed Leaves here to cultivate edible 3D mushrooms (+15 Leaves cap).",
		"cost": {"soil": 4, "leaves": 4},
		"color": Color(0.32, 0.80, 0.54),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 15,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	AntRace.NECTAR: {
		"name": "Mite Pasture",
		"short": "Mite Farm",
		"desc": "Mite Herders tend Honeydew Mites for sweet Nectar (Food) and bonus Resin (+10 Resin cap).",
		"cost": {"soil": 4, "resin": 3},
		"color": Color(0.86, 0.68, 0.24),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 10,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	AntRace.VAMPIRE: {
		"name": "Brood Feeding Pit",
		"short": "Brood Pit",
		"desc": "Feeder brood pit (+1 Pop cap/tile). Brood Leechers milk Nursery/Queen brood for Hemolymph & faster growth.",
		"cost": {"soil": 4, "leaves": 4},
		"color": Color(0.68, 0.20, 0.28),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 1,
		"soldier_bonus": 0,
	},
	AntRace.RED: {
		"name": "Mini-Beetle Pen",
		"short": "Beetle Pen",
		"desc": "Ranches CPU-light Mini Beetles fed Meat to yield Food and Meat (+12 Meat cap).",
		"cost": {"soil": 4, "meat": 3},
		"color": Color(0.76, 0.36, 0.16),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 12,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	AntRace.BLACK: {
		"name": "Compost Pit",
		"short": "Compost",
		"desc": "Compost Recyclers convert excess Soil + Leaves into Food and Resin (+15 Soil, +10 Leaves cap).",
		"cost": {"soil": 4, "leaves": 3},
		"color": Color(0.44, 0.56, 0.30),
		"storage_food": 0,
		"storage_soil": 15,
		"storage_stone": 0,
		"storage_leaves": 10,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
}

const QUEEN_LEVEL_DATA: Dictionary = {
	1: {"title": "Young Queen", "max_rooms": 3, "max_room_size": 6, "egg_mult": 1.00, "scale": 1.72, "hp_mult": 1.00, "cost": {}},
	2: {"title": "Brood Mother", "max_rooms": 5, "max_room_size": 12, "egg_mult": 1.18, "scale": 1.84, "hp_mult": 1.25, "cost": {"food": 55, "soil": 40, "resin": 12}},
	3: {"title": "Matriarch", "max_rooms": 8, "max_room_size": 20, "egg_mult": 1.38, "scale": 1.96, "hp_mult": 1.55, "cost": {"food": 120, "soil": 80, "stone": 38, "resin": 24}},
	4: {"title": "Sovereign Queen", "max_rooms": 12, "max_room_size": 32, "egg_mult": 1.62, "scale": 2.08, "hp_mult": 1.95, "cost": {"food": 225, "soil": 145, "stone": 82, "resin": 48}},
	5: {"title": "Empress", "max_rooms": 18, "max_room_size": 48, "egg_mult": 1.90, "scale": 2.22, "hp_mult": 2.40, "cost": {"food": 385, "soil": 235, "stone": 145, "resin": 82}},
	6: {"title": "Ancient Overqueen", "max_rooms": 28, "max_room_size": 72, "egg_mult": 2.25, "scale": 2.36, "hp_mult": 3.00, "cost": {"food": 620, "soil": 360, "stone": 235, "resin": 132}},
}

const CASTE_TIER_DATA: Dictionary = {
	AntCaste.WORKER: {
		1: {
			"name": "Worker I",
			"scale": 1.00,
			"hp": 1.00,
			"dmg": 1.00,
			"spd": 1.00,
			"carry": 1.00,
			"dig": 1.00,
			"build": 1.00,
			"harvest": 1.00,
			"fungus": 1.00,
			"hatch_mult": 1.00,
			"upgrade_cost": {},
		},
		2: {
			"name": "Excavator II",
			"scale": 1.06,
			"hp": 1.22,
			"dmg": 1.14,
			"spd": 1.06,
			"carry": 1.20,
			"dig": 1.28,
			"build": 1.28,
			"harvest": 1.10,
			"fungus": 1.04,
			"hatch_mult": 1.18,
			"upgrade_cost": {"soil": 30, "stone": 14, "resin": 6},
		},
		3: {
			"name": "Quarryman III",
			"scale": 1.12,
			"hp": 1.48,
			"dmg": 1.30,
			"spd": 1.12,
			"carry": 1.44,
			"dig": 1.60,
			"build": 1.60,
			"harvest": 1.22,
			"fungus": 1.10,
			"hatch_mult": 1.40,
			"upgrade_cost": {"soil": 58, "stone": 32, "resin": 14},
		},
		4: {
			"name": "Siege Mason IV",
			"scale": 1.19,
			"hp": 1.82,
			"dmg": 1.50,
			"spd": 1.18,
			"carry": 1.72,
			"dig": 1.98,
			"build": 1.98,
			"harvest": 1.35,
			"fungus": 1.18,
			"hatch_mult": 1.68,
			"upgrade_cost": {"soil": 105, "stone": 64, "resin": 28},
		},
		5: {
			"name": "Titan Worker V",
			"scale": 1.26,
			"hp": 2.25,
			"dmg": 1.75,
			"spd": 1.24,
			"carry": 2.05,
			"dig": 2.45,
			"build": 2.45,
			"harvest": 1.50,
			"fungus": 1.28,
			"hatch_mult": 2.00,
			"upgrade_cost": {"soil": 185, "stone": 120, "resin": 52},
		},
	},
	AntCaste.SPECIALIST: {
		1: {
			"name": "Farmer I",
			"scale": 1.05,
			"hp": 1.00,
			"dmg": 1.00,
			"spd": 1.00,
			"carry": 1.00,
			"dig": 0.95,
			"build": 1.00,
			"harvest": 1.25,
			"fungus": 1.15,
			"hatch_mult": 1.00,
			"upgrade_cost": {},
		},
		2: {
			"name": "Gatherer II",
			"scale": 1.11,
			"hp": 1.20,
			"dmg": 1.12,
			"spd": 1.07,
			"carry": 1.25,
			"dig": 1.04,
			"build": 1.08,
			"harvest": 1.52,
			"fungus": 1.36,
			"hatch_mult": 1.18,
			"upgrade_cost": {"food": 32, "soil": 24, "resin": 8},
		},
		3: {
			"name": "Cultivator III",
			"scale": 1.17,
			"hp": 1.45,
			"dmg": 1.26,
			"spd": 1.14,
			"carry": 1.55,
			"dig": 1.14,
			"build": 1.18,
			"harvest": 1.85,
			"fungus": 1.62,
			"hatch_mult": 1.40,
			"upgrade_cost": {"food": 64, "soil": 48, "resin": 18},
		},
		4: {
			"name": "Botanist IV",
			"scale": 1.24,
			"hp": 1.75,
			"dmg": 1.42,
			"spd": 1.20,
			"carry": 1.90,
			"dig": 1.25,
			"build": 1.28,
			"harvest": 2.25,
			"fungus": 1.95,
			"hatch_mult": 1.68,
			"upgrade_cost": {"food": 118, "soil": 88, "resin": 34},
		},
		5: {
			"name": "Grand Harvester V",
			"scale": 1.31,
			"hp": 2.12,
			"dmg": 1.62,
			"spd": 1.26,
			"carry": 2.30,
			"dig": 1.38,
			"build": 1.40,
			"harvest": 2.75,
			"fungus": 2.35,
			"hatch_mult": 2.00,
			"upgrade_cost": {"food": 205, "soil": 155, "resin": 62},
		},
	},
	AntCaste.SOLDIER: {
		1: {
			"name": "Warrior I",
			"scale": 1.20,
			"hp": 1.00,
			"dmg": 1.00,
			"spd": 1.00,
			"carry": 1.00,
			"dig": 0.85,
			"build": 0.85,
			"harvest": 1.00,
			"fungus": 1.00,
			"hatch_mult": 1.00,
			"upgrade_cost": {},
		},
		2: {
			"name": "Guard II",
			"scale": 1.27,
			"hp": 1.28,
			"dmg": 1.28,
			"spd": 1.06,
			"carry": 1.12,
			"dig": 0.92,
			"build": 0.92,
			"harvest": 1.06,
			"fungus": 1.00,
			"hatch_mult": 1.18,
			"upgrade_cost": {"food": 36, "stone": 16, "resin": 8},
		},
		3: {
			"name": "Vanguard III",
			"scale": 1.35,
			"hp": 1.62,
			"dmg": 1.62,
			"spd": 1.12,
			"carry": 1.26,
			"dig": 1.00,
			"build": 1.00,
			"harvest": 1.12,
			"fungus": 1.00,
			"hatch_mult": 1.40,
			"upgrade_cost": {"food": 70, "stone": 36, "resin": 18},
		},
		4: {
			"name": "Champion IV",
			"scale": 1.43,
			"hp": 2.05,
			"dmg": 2.05,
			"spd": 1.18,
			"carry": 1.42,
			"dig": 1.10,
			"build": 1.10,
			"harvest": 1.20,
			"fungus": 1.00,
			"hatch_mult": 1.68,
			"upgrade_cost": {"food": 128, "stone": 72, "resin": 34},
		},
		5: {
			"name": "Apex Warlord V",
			"scale": 1.52,
			"hp": 2.60,
			"dmg": 2.60,
			"spd": 1.24,
			"carry": 1.60,
			"dig": 1.20,
			"build": 1.20,
			"harvest": 1.30,
			"fungus": 1.00,
			"hatch_mult": 2.00,
			"upgrade_cost": {"food": 220, "stone": 135, "resin": 64},
		},
	},
}

enum PreyType {
	GRUB = 0,
	BEETLE = 1,
	TERMITE = 2,
	SPIDER = 3,
}

enum SurfaceNodeType {
	FLOWER = 0,
	FRUIT_BUSH = 1,
	LEAF_SHRUB = 2,
	RESIN_ROOT = 3,
}

const RES_KEYS: Array[String] = ["food", "soil", "stone", "leaves", "resin", "meat"]

const RES_LABELS: Dictionary = {
	"food": "Food",
	"soil": "Soil/Clay",
	"stone": "Stone",
	"leaves": "Leaves",
	"resin": "Resin",
	"meat": "Meat",
}

const RES_COLORS: Dictionary = {
	"food": Color(0.95, 0.72, 0.25),
	"soil": Color(0.76, 0.49, 0.30),
	"stone": Color(0.68, 0.72, 0.78),
	"leaves": Color(0.45, 0.80, 0.38),
	"resin": Color(0.96, 0.56, 0.16),
	"meat": Color(0.86, 0.24, 0.28),
}

# Base emergency capacity from the Queen Chamber before building extra rooms
const BASE_STORAGE: Dictionary = {
	"food": 35,
	"soil": 50,
	"stone": 30,
	"leaves": 30,
	"resin": 20,
	"meat": 30,
	"pop": 8,
	"soldier": 2,
}

const VOXEL_INFO: Dictionary = {
	VoxelType.AIR: {
		"name": "Air",
		"hardness": 0.0,
		"solid": false,
		"mineable": false,
		"drop": {},
		"cost": {},
		"color": Color(0, 0, 0, 0),
	},
	VoxelType.BEDROCK: {
		"name": "Bedrock",
		"hardness": 999.0,
		"solid": true,
		"mineable": false,
		"drop": {},
		"cost": {},
		"color": Color(0.18, 0.17, 0.19),
	},
	VoxelType.TOPSOIL: {
		"name": "Topsoil",
		"hardness": 1.5,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 2, "leaves": 1, "food": 1},
		"cost": {},
		"color": Color(0.42, 0.29, 0.18),
	},
	VoxelType.DIRT: {
		"name": "Soil",
		"hardness": 1.4,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 2},
		"cost": {},
		"color": Color(0.46, 0.31, 0.19),
	},
	VoxelType.CLAY: {
		"name": "Rich Clay",
		"hardness": 2.0,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 4},
		"cost": {},
		"color": Color(0.62, 0.34, 0.21),
	},
	VoxelType.STONE: {
		"name": "Stone",
		"hardness": 3.6,
		"solid": true,
		"mineable": true,
		"drop": {"stone": 3},
		"cost": {},
		"color": Color(0.48, 0.49, 0.52),
	},
	VoxelType.ORE_RESIN: {
		"name": "Amber Resin Vein",
		"hardness": 2.8,
		"solid": true,
		"mineable": true,
		"drop": {"resin": 3, "stone": 1},
		"cost": {},
		"color": Color(0.86, 0.54, 0.14),
	},
	VoxelType.BUILT_CLAY: {
		"name": "Clay Wall",
		"hardness": 1.2,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 2},
		"cost": {"soil": 2},
		"color": Color(0.72, 0.44, 0.25),
	},
	VoxelType.BUILT_STONE: {
		"name": "Stone Masonry",
		"hardness": 2.6,
		"solid": true,
		"mineable": true,
		"drop": {"stone": 2},
		"cost": {"stone": 2},
		"color": Color(0.60, 0.62, 0.66),
	},
	VoxelType.BUILT_RESIN: {
		"name": "Resin Seal",
		"hardness": 1.9,
		"solid": true,
		"mineable": true,
		"drop": {"resin": 2},
		"cost": {"resin": 2},
		"color": Color(0.95, 0.62, 0.18),
	},
	VoxelType.BUILT_RAMP: {
		"name": "Tunnel Ramp",
		"hardness": 0.9,
		"solid": false,
		"mineable": true,
		"drop": {"soil": 1},
		"cost": {"soil": 1},
		"color": Color(0.76, 0.54, 0.34),
	},
}

const BUILDABLE_TYPES: Array[int] = [
	VoxelType.BUILT_CLAY,
	VoxelType.BUILT_RAMP,
	VoxelType.BUILT_STONE,
	VoxelType.BUILT_RESIN,
]

const ROOM_INFO: Dictionary = {
	RoomType.QUEEN_CHAMBER: {
		"name": "Queen's Chamber",
		"short": "Queen",
		"desc": "Heart of the colony. Provides minimal emergency storage.",
		"cost": {},
		"color": Color(0.78, 0.58, 0.22),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.FOOD_STORAGE: {
		"name": "Food Storage",
		"short": "Food Store",
		"desc": "Stores food (+30 Food, +20 Meat cap/tile). Nectar Ants refine bonus Resin here.",
		"cost": {"soil": 4},
		"color": Color(0.92, 0.69, 0.20),
		"storage_food": 30,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 20,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.RESOURCE_DEPOT: {
		"name": "Resource Depot",
		"short": "Depot",
		"desc": "Stores materials (+45 Soil, +30 Stone, +25 Leaves, +18 Resin, +18 Meat/tile).",
		"cost": {"soil": 4},
		"color": Color(0.46, 0.64, 0.78),
		"storage_food": 0,
		"storage_soil": 45,
		"storage_stone": 30,
		"storage_leaves": 25,
		"storage_resin": 18,
		"storage_meat": 18,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.FUNGUS_GARDEN: {
		"name": "Fungus Garden",
		"short": "Fungi Farm",
		"desc": "Ants feed Leaves here to cultivate edible 3D mushrooms (+15 Leaves cap).",
		"cost": {"soil": 4, "leaves": 4},
		"color": Color(0.32, 0.80, 0.54),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 15,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.NURSERY: {
		"name": "Brood Nursery",
		"short": "Nursery",
		"desc": "Expands population (+2 Pop cap/tile) and modestly speeds egg laying & brood maturation.",
		"cost": {"soil": 10, "resin": 5, "food": 8},
		"color": Color(0.94, 0.56, 0.68),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 2,
		"soldier_bonus": 0,
	},
	RoomType.BARRACKS: {
		"name": "Guard Barracks",
		"short": "Barracks",
		"desc": "Raises Soldier limit (+3/tile) and boosts colony defense & hunt speed.",
		"cost": {"soil": 5, "stone": 4},
		"color": Color(0.86, 0.32, 0.28),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 3,
	},
}

const BUILDABLE_ROOMS: Array[int] = [
	RoomType.FOOD_STORAGE,
	RoomType.RESOURCE_DEPOT,
	RoomType.FUNGUS_GARDEN,
	RoomType.NURSERY,
	RoomType.BARRACKS,
]

static func is_voxel_solid(vtype: int) -> bool:
	if vtype == VoxelType.AIR or vtype == VoxelType.BUILT_RAMP:
		return false
	return true

static func is_voxel_mineable(vtype: int) -> bool:
	var info: Dictionary = VOXEL_INFO.get(vtype, {})
	return bool(info.get("mineable", false))

static func get_voxel_hardness(vtype: int) -> float:
	var info: Dictionary = VOXEL_INFO.get(vtype, {})
	return float(info.get("hardness", 1.0))

static func get_voxel_name(vtype: int) -> String:
	var info: Dictionary = VOXEL_INFO.get(vtype, {})
	return str(info.get("name", "Unknown"))

static func get_brood_duration(caste: int, tier: int = 1) -> float:
	var base: float = float(BROOD_BASE_TIME.get(caste, 14.0))
	var step: float = float(BROOD_TIER_TIME_STEP.get(caste, 2.5))
	return base + float(clampi(tier, 1, MAX_CASTE_TIER) - 1) * step

static func get_room_info_for_race(rtype: int, race_id: int) -> Dictionary:
	if rtype == RoomType.FUNGUS_GARDEN and RACE_FARM_ROOM_INFO.has(race_id):
		return RACE_FARM_ROOM_INFO[race_id] as Dictionary
	return ROOM_INFO.get(rtype, {}) as Dictionary

static func get_room_name(rtype: int, race_id: int = -1) -> String:
	var info: Dictionary = get_room_info_for_race(rtype, race_id) if race_id >= 0 else (ROOM_INFO.get(rtype, {}) as Dictionary)
	return str(info.get("name", "Room"))

static func in_bounds(c: Vector3i) -> bool:
	return c.x >= 0 and c.x < WORLD_X and c.y >= 0 and c.y < WORLD_Y and c.z >= 0 and c.z < WORLD_Z

static func compute_mine_cells(a: Vector3i, b: Vector3i, depth: int, pattern: int, fallback_dir: Vector2i = Vector2i(0, 1)) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var top_y: int = clampi(a.y, 1, WORLD_Y - 1)
	var eff_depth: int = clampi(depth, 1, MAX_MINE_DEPTH)
	var bot_y: int = maxi(1, top_y - eff_depth + 1)
	var x0: int = mini(a.x, b.x)
	var x1: int = maxi(a.x, b.x)
	var z0: int = mini(a.z, b.z)
	var z1: int = maxi(a.z, b.z)

	if pattern == MinePattern.QUARRY:
		var num_layers: int = top_y - bot_y + 1
		for layer in range(num_layers):
			var y: int = top_y - layer
			if y < 1:
				break
			var lx0: int = x0 + layer
			var lx1: int = x1 - layer
			var lz0: int = z0 + layer
			var lz1: int = z1 - layer
			if lx0 > lx1 or lz0 > lz1:
				break
			for x in range(lx0, lx1 + 1):
				for z in range(lz0, lz1 + 1):
					var c: Vector3i = Vector3i(x, y, z)
					if in_bounds(c):
						out.append(c)
		return out

	if pattern == MinePattern.STAIRS:
		var dx: int = b.x - a.x
		var dz: int = b.z - a.z
		var step_dir: Vector2i = fallback_dir
		if absi(dx) > absi(dz) and dx != 0:
			step_dir = Vector2i(1 if dx > 0 else -1, 0)
		elif dz != 0:
			step_dir = Vector2i(0, 1 if dz > 0 else -1)
		elif step_dir.x == 0 and step_dir.y == 0:
			step_dir = Vector2i(0, 1)

		var axis_len: int = absi(dx) if step_dir.x != 0 else absi(dz)
		var num_steps: int = mini(top_y, eff_depth)
		if eff_depth == 1 and axis_len > 0:
			num_steps = mini(top_y, axis_len + 1)

		var w0: int = z0 if step_dir.x != 0 else x0
		var w1: int = z1 if step_dir.x != 0 else x1
		var seen: Dictionary = {}
		for k in range(num_steps):
			var yk: int = top_y - k
			if yk < 1:
				break
			var step_x: int = a.x + step_dir.x * k
			var step_z: int = a.z + step_dir.y * k
			for w in range(w0, w1 + 1):
				var cx: int = step_x if step_dir.x != 0 else w
				var cz: int = w if step_dir.x != 0 else step_z
				var base_c: Vector3i = Vector3i(cx, yk, cz)
				if in_bounds(base_c) and not seen.has(base_c):
					seen[base_c] = true
					out.append(base_c)
				var head_c: Vector3i = Vector3i(cx, yk + 1, cz)
				if yk + 1 < WORLD_Y and in_bounds(head_c) and not seen.has(head_c):
					seen[head_c] = true
					out.append(head_c)
		return out

	# Default: MinePattern.BOX
	for y in range(top_y, bot_y - 1, -1):
		for x in range(x0, x1 + 1):
			for z in range(z0, z1 + 1):
				var c: Vector3i = Vector3i(x, y, z)
				if in_bounds(c):
					out.append(c)
	return out

static func get_day_phase(day_time: float) -> String:
	if day_time >= 0.20 and day_time < 0.72:
		return "Day"
	if day_time >= 0.72 and day_time < 0.85:
		return "Dusk"
	if day_time >= 0.08 and day_time < 0.20:
		return "Dawn"
	return "Night"

static func is_night(day_time: float) -> bool:
	return day_time < 0.14 or day_time >= 0.80

static func get_caste_role_name(caste: int) -> String:
	match caste:
		AntCaste.QUEEN: return "Queen"
		AntCaste.WORKER: return "Worker"
		AntCaste.SPECIALIST: return "Farmer"
		AntCaste.SOLDIER: return "Warrior"
		_: return "Worker"

static func get_caste_tier_info(caste: int, tier: int) -> Dictionary:
	var clamped_t: int = clampi(tier, 1, MAX_CASTE_TIER)
	var table: Dictionary = CASTE_TIER_DATA.get(caste, {})
	if table.has(clamped_t):
		return table[clamped_t] as Dictionary
	return {
		"name": "Queen",
		"scale": 1.72,
		"hp": 1.0,
		"dmg": 1.0,
		"spd": 1.0,
		"carry": 1.0,
		"dig": 1.0,
		"build": 1.0,
		"harvest": 1.0,
		"fungus": 1.0,
		"hatch_mult": 1.0,
		"upgrade_cost": {},
	}

static func get_tier_upgrade_cost(caste: int, target_tier: int) -> Dictionary:
	if target_tier < 2 or target_tier > MAX_CASTE_TIER:
		return {}
	var info: Dictionary = get_caste_tier_info(caste, target_tier)
	return (info.get("upgrade_cost", {}) as Dictionary).duplicate()

static func get_queen_level_info(level: int) -> Dictionary:
	var lv: int = clampi(level, 1, MAX_QUEEN_LEVEL)
	return QUEEN_LEVEL_DATA.get(lv, QUEEN_LEVEL_DATA[1]) as Dictionary

static func get_max_rooms_for_queen(level: int) -> int:
	return int(get_queen_level_info(level).get("max_rooms", 3))

static func get_max_room_size_for_queen(level: int) -> int:
	return int(get_queen_level_info(level).get("max_room_size", 6))

static func get_queen_upgrade_cost(target_level: int) -> Dictionary:
	if target_level < 2 or target_level > MAX_QUEEN_LEVEL:
		return {}
	return (get_queen_level_info(target_level).get("cost", {}) as Dictionary).duplicate()
