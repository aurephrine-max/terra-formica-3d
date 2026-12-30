class_name GameConstants
extends RefCounted

const WORLD_X: int = 64
const WORLD_Y: int = 12
const WORLD_Z: int = 64
const CHUNK_SIZE: int = 8
const CHUNKS_X: int = 8
const CHUNKS_Z: int = 8
const DEFAULT_RENDER_DISTANCE: int = 3
const MIN_RENDER_DISTANCE: int = 2
const MAX_RENDER_DISTANCE: int = 6
const SURFACE_Y: int = 8
const NEST_Y: int = 5
const QUEEN_POS: Vector3i = Vector3i(32, 5, 32)
const ENTRANCE_POS: Vector3i = Vector3i(32, 9, 25)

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

const RES_KEYS: Array[String] = ["food", "soil", "stone", "leaves", "resin"]

const RES_LABELS: Dictionary = {
	"food": "Food",
	"soil": "Soil/Clay",
	"stone": "Stone",
	"leaves": "Leaves",
	"resin": "Resin",
}

const RES_COLORS: Dictionary = {
	"food": Color(0.95, 0.72, 0.25),
	"soil": Color(0.76, 0.49, 0.30),
	"stone": Color(0.68, 0.72, 0.78),
	"leaves": Color(0.45, 0.80, 0.38),
	"resin": Color(0.96, 0.56, 0.16),
}

# Base emergency capacity from the Queen Chamber before building extra rooms
const BASE_STORAGE: Dictionary = {
	"food": 35,
	"soil": 50,
	"stone": 30,
	"leaves": 30,
	"resin": 20,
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
		"hardness": 1.1,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 2, "leaves": 1},
		"cost": {},
		"color": Color(0.42, 0.29, 0.18),
	},
	VoxelType.DIRT: {
		"name": "Soil",
		"hardness": 1.0,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 2},
		"cost": {},
		"color": Color(0.46, 0.31, 0.19),
	},
	VoxelType.CLAY: {
		"name": "Rich Clay",
		"hardness": 1.4,
		"solid": true,
		"mineable": true,
		"drop": {"soil": 4},
		"cost": {},
		"color": Color(0.62, 0.34, 0.21),
	},
	VoxelType.STONE: {
		"name": "Stone",
		"hardness": 2.4,
		"solid": true,
		"mineable": true,
		"drop": {"stone": 3},
		"cost": {},
		"color": Color(0.48, 0.49, 0.52),
	},
	VoxelType.ORE_RESIN: {
		"name": "Amber Resin Vein",
		"hardness": 1.8,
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
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.FOOD_STORAGE: {
		"name": "Food Storage",
		"short": "Food Store",
		"desc": "Stores food (+30 Food cap/tile). Nectar Ants refine bonus Resin here.",
		"cost": {"soil": 2},
		"color": Color(0.92, 0.69, 0.20),
		"storage_food": 30,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.RESOURCE_DEPOT: {
		"name": "Resource Depot",
		"short": "Depot",
		"desc": "Stores materials (+45 Soil, +30 Stone, +25 Leaves, +18 Resin/tile).",
		"cost": {"soil": 2},
		"color": Color(0.46, 0.64, 0.78),
		"storage_food": 0,
		"storage_soil": 45,
		"storage_stone": 30,
		"storage_leaves": 25,
		"storage_resin": 18,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.FUNGUS_GARDEN: {
		"name": "Fungus Garden",
		"short": "Fungi Farm",
		"desc": "Ants feed Leaves here to cultivate edible 3D mushrooms (+15 Leaves cap).",
		"cost": {"soil": 2, "leaves": 2},
		"color": Color(0.32, 0.80, 0.54),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 15,
		"storage_resin": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	RoomType.NURSERY: {
		"name": "Brood Nursery",
		"short": "Nursery",
		"desc": "Expands population (+4 Pop cap/tile) and speeds Queen egg laying.",
		"cost": {"soil": 3, "resin": 1},
		"color": Color(0.94, 0.56, 0.68),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"pop_bonus": 4,
		"soldier_bonus": 0,
	},
	RoomType.BARRACKS: {
		"name": "Guard Barracks",
		"short": "Barracks",
		"desc": "Raises Soldier limit (+3/tile) and boosts colony defense & hunt speed.",
		"cost": {"soil": 2, "stone": 2},
		"color": Color(0.86, 0.32, 0.28),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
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

static func get_room_name(rtype: int) -> String:
	var info: Dictionary = ROOM_INFO.get(rtype, {})
	return str(info.get("name", "Room"))

static func in_bounds(c: Vector3i) -> bool:
	return c.x >= 0 and c.x < WORLD_X and c.y >= 0 and c.y < WORLD_Y and c.z >= 0 and c.z < WORLD_Z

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
