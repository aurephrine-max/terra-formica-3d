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
	HALL_A = 7,
	HALL_B = 8,
}

enum ToolMode {
	MINE = 0,
	BUILD = 1,
	ROOM = 2,
	CLEAR = 3,
	RALLY = 4,
}

enum GameMode {
	STANDARD = 0,
	AUTONOMOUS = 1,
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
	UTILITY = 4,
	APEX = 5,
}

const MAX_ANT_POPULATION: int = 500
const MAX_QUEEN_LEVEL: int = 6
const MAX_CASTE_TIER: int = 5
const CASTE_WORKER: int = AntCaste.WORKER
const CASTE_FARMER: int = AntCaste.SPECIALIST
const CASTE_WARRIOR: int = AntCaste.SOLDIER
const CASTE_UTILITY: int = AntCaste.UTILITY
const CASTE_APEX: int = AntCaste.APEX

const BROOD_BASE_TIME: Dictionary = {
	AntCaste.WORKER: 14.0,
	AntCaste.SPECIALIST: 20.0,
	AntCaste.SOLDIER: 28.0,
	AntCaste.UTILITY: 22.0,
	AntCaste.APEX: 34.0,
}

const BROOD_TIER_TIME_STEP: Dictionary = {
	AntCaste.WORKER: 2.5,
	AntCaste.SPECIALIST: 3.5,
	AntCaste.SOLDIER: 4.5,
	AntCaste.UTILITY: 3.5,
	AntCaste.APEX: 5.0,
}

const RACE_EXTRA_CASTES: Dictionary = {
	AntRace.MUSHROOM: {
		AntCaste.UTILITY: {
			"name": "Spore Harvester",
			"short": "Spore Harv",
			"role_tag": "forage",
			"desc": "Swift leaf & fungi specialist. Unlocked by Spore Vault.",
			"cost": {"food": 24, "leaves": 4},
			"hp_base": 46.0, "spd_base": 2.55, "dmg_base": 9.0, "carry_base": 8.5,
			"dig_mult": 1.05, "build_mult": 1.0, "harvest_mult": 1.55,
			"lifesteal_add": 0.0, "attack_cd_mult": 1.0, "prey_yield_mult": 1.0,
			"hunger_rate": 1.55, "meal_cost": 1.8, "visual_style": "spore",
		},
		AntCaste.APEX: {
			"name": "Mycelium Major",
			"short": "Mycel Major",
			"role_tag": "build",
			"desc": "Armored digger-bruiser with mega-shears. Unlocked by Mycelium Foundry.",
			"cost": {"food": 36, "meat": 6, "resin": 4},
			"hp_base": 118.0, "spd_base": 1.75, "dmg_base": 22.0, "carry_base": 9.5,
			"dig_mult": 1.70, "build_mult": 1.65, "harvest_mult": 1.25,
			"lifesteal_add": 0.0, "attack_cd_mult": 1.0, "prey_yield_mult": 1.20,
			"hunger_rate": 2.05, "meal_cost": 2.6, "visual_style": "mycel_major",
		},
	},
	AntRace.NECTAR: {
		AntCaste.UTILITY: {
			"name": "Replete Honeypot",
			"short": "Replete",
			"role_tag": "nurse",
			"desc": "Living nectar vessel; passively yields Food & Resin inside Nectar Cellars.",
			"cost": {"food": 26, "resin": 4},
			"hp_base": 56.0, "spd_base": 1.52, "dmg_base": 7.0, "carry_base": 13.5,
			"dig_mult": 0.85, "build_mult": 1.0, "harvest_mult": 1.35,
			"lifesteal_add": 0.0, "attack_cd_mult": 1.0, "prey_yield_mult": 1.0,
			"hunger_rate": 1.15, "meal_cost": 1.3, "visual_style": "replete",
		},
		AntCaste.APEX: {
			"name": "Amber Winged Scout",
			"short": "Amber Scout",
			"role_tag": "forage",
			"desc": "Blazing-fast winged nectar harvester. Unlocked by Sun Spire Atrium.",
			"cost": {"food": 34, "resin": 8},
			"hp_base": 62.0, "spd_base": 2.95, "dmg_base": 12.0, "carry_base": 9.5,
			"dig_mult": 0.95, "build_mult": 1.0, "harvest_mult": 1.85,
			"lifesteal_add": 0.0, "attack_cd_mult": 0.92, "prey_yield_mult": 1.0,
			"hunger_rate": 1.85, "meal_cost": 2.2, "visual_style": "winged_scout",
		},
	},
	AntRace.VAMPIRE: {
		AntCaste.UTILITY: {
			"name": "Crimson Stalker",
			"short": "Stalker",
			"role_tag": "combat",
			"desc": "Lethal lifesteal hunter. Unlocked by Blood Altar.",
			"cost": {"food": 24, "meat": 5},
			"hp_base": 64.0, "spd_base": 2.65, "dmg_base": 21.0, "carry_base": 6.5,
			"dig_mult": 0.95, "build_mult": 0.90, "harvest_mult": 1.25,
			"lifesteal_add": 0.14, "attack_cd_mult": 0.88, "prey_yield_mult": 1.35,
			"hunger_rate": 1.75, "meal_cost": 2.1, "visual_style": "stalker",
		},
		AntCaste.APEX: {
			"name": "Dread Matron",
			"short": "Dread Matron",
			"role_tag": "hybrid",
			"desc": "Apex predator & brood nurse. Unlocked by Sanguine Crypt.",
			"cost": {"food": 38, "meat": 10, "leaves": 6},
			"hp_base": 138.0, "spd_base": 2.00, "dmg_base": 28.0, "carry_base": 8.5,
			"dig_mult": 1.05, "build_mult": 0.95, "harvest_mult": 1.35,
			"lifesteal_add": 0.20, "attack_cd_mult": 0.90, "prey_yield_mult": 1.45,
			"hunger_rate": 2.15, "meal_cost": 2.8, "visual_style": "matron",
		},
	},
	AntRace.RED: {
		AntCaste.UTILITY: {
			"name": "Acid Spitter",
			"short": "Spitter",
			"role_tag": "combat",
			"desc": "Rapid-strike venom striker. Unlocked by Venom Brewery.",
			"cost": {"food": 22, "meat": 4, "resin": 3},
			"hp_base": 58.0, "spd_base": 2.35, "dmg_base": 22.0, "carry_base": 6.0,
			"dig_mult": 1.05, "build_mult": 1.05, "harvest_mult": 1.20,
			"lifesteal_add": 0.0, "attack_cd_mult": 0.78, "prey_yield_mult": 1.15,
			"hunger_rate": 1.75, "meal_cost": 2.1, "visual_style": "spitter",
		},
		AntCaste.APEX: {
			"name": "Siege Fire-Major",
			"short": "Fire Major",
			"role_tag": "build",
			"desc": "Heavy siege builder & raider. Unlocked by War Forge.",
			"cost": {"food": 36, "meat": 8, "resin": 4},
			"hp_base": 132.0, "spd_base": 1.85, "dmg_base": 26.0, "carry_base": 8.0,
			"dig_mult": 1.85, "build_mult": 1.85, "harvest_mult": 1.15,
			"lifesteal_add": 0.0, "attack_cd_mult": 0.95, "prey_yield_mult": 1.20,
			"hunger_rate": 2.15, "meal_cost": 2.8, "visual_style": "fire_major",
		},
	},
	AntRace.BLACK: {
		AntCaste.UTILITY: {
			"name": "Tunnel Architect",
			"short": "Architect",
			"role_tag": "build",
			"desc": "Master excavator & mason. Unlocked by Mason Guild.",
			"cost": {"food": 22, "soil": 6, "stone": 4},
			"hp_base": 56.0, "spd_base": 2.25, "dmg_base": 11.0, "carry_base": 10.5,
			"dig_mult": 1.85, "build_mult": 1.95, "harvest_mult": 1.25,
			"lifesteal_add": 0.0, "attack_cd_mult": 1.0, "prey_yield_mult": 1.0,
			"hunger_rate": 1.50, "meal_cost": 1.7, "visual_style": "architect",
		},
		AntCaste.APEX: {
			"name": "Ironback Titan",
			"short": "Titan",
			"role_tag": "combat",
			"desc": "Armored living fortress vanguard. Unlocked by Citadel Bastion.",
			"cost": {"food": 32, "stone": 8, "meat": 5, "resin": 4},
			"hp_base": 155.0, "spd_base": 1.72, "dmg_base": 25.0, "carry_base": 9.5,
			"dig_mult": 1.35, "build_mult": 1.35, "harvest_mult": 1.15,
			"lifesteal_add": 0.0, "attack_cd_mult": 1.0, "prey_yield_mult": 1.15,
			"hunger_rate": 2.05, "meal_cost": 2.6, "visual_style": "titan",
		},
	},
}

const RACE_HALL_A_INFO: Dictionary = {
	AntRace.MUSHROOM: {
		"name": "Spore Vault", "short": "Spore Vault",
		"desc": "+2 Spore Harvester cap, +25 Leaves cap, +12% Fungi growth/tile.",
		"cost": {"soil": 5, "leaves": 6}, "color": Color(0.22, 0.74, 0.44),
		"storage_food": 0, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 25, "storage_resin": 0, "storage_meat": 0,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 2, "unit_b_bonus": 0,
	},
	AntRace.NECTAR: {
		"name": "Nectar Cellar", "short": "Nectar Cellar",
		"desc": "+2 Replete cap, +45 Food, +15 Resin, +25% Resin refining & Replete output/tile.",
		"cost": {"soil": 5, "leaves": 3, "resin": 4}, "color": Color(0.96, 0.74, 0.16),
		"storage_food": 45, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 15, "storage_meat": 0,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 2, "unit_b_bonus": 0,
	},
	AntRace.VAMPIRE: {
		"name": "Blood Altar", "short": "Blood Altar",
		"desc": "+2 Crimson Stalker cap, +25 Meat, +4% lifesteal & +6% DMG/tile; offers excess Stone for Food & Resin.",
		"cost": {"soil": 5, "leaves": 5, "meat": 4}, "color": Color(0.58, 0.12, 0.20),
		"storage_food": 0, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 25,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 2, "unit_b_bonus": 0,
	},
	AntRace.RED: {
		"name": "Venom Brewery", "short": "Venom Vat",
		"desc": "+2 Acid Spitter cap, +18 Meat, +15 Leaves, +12 Resin, +6% venom swarm DMG/tile.",
		"cost": {"soil": 5, "meat": 4, "leaves": 3, "resin": 3}, "color": Color(0.92, 0.42, 0.12),
		"storage_food": 0, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 15, "storage_resin": 12, "storage_meat": 18,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 2, "unit_b_bonus": 0,
	},
	AntRace.BLACK: {
		"name": "Mason Guild", "short": "Mason Guild",
		"desc": "+2 Tunnel Architect cap, +35 Soil, +25 Stone, +10% dig/build speed/tile.",
		"cost": {"soil": 5, "stone": 4}, "color": Color(0.36, 0.56, 0.74),
		"storage_food": 0, "storage_soil": 35, "storage_stone": 25, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 0,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 2, "unit_b_bonus": 0,
	},
}

const RACE_HALL_B_INFO: Dictionary = {
	AntRace.MUSHROOM: {
		"name": "Mycelium Foundry", "short": "Foundry",
		"desc": "+1 Mycelium Major cap, +20 Meat cap; converts excess Leaves & Stone into Food & Resin.",
		"cost": {"soil": 7, "meat": 5, "resin": 4}, "color": Color(0.42, 0.64, 0.28),
		"storage_food": 0, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 20,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 0, "unit_b_bonus": 1,
	},
	AntRace.NECTAR: {
		"name": "Sun Spire Atrium", "short": "Sun Atrium",
		"desc": "+1 Amber Scout cap, +20 Food, +20 Resin, +10% surface harvest/tile; crystallizes Stone into Resin.",
		"cost": {"soil": 6, "leaves": 4, "resin": 6, "food": 8}, "color": Color(0.98, 0.84, 0.36),
		"storage_food": 20, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 20, "storage_meat": 0,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 0, "unit_b_bonus": 1,
	},
	AntRace.VAMPIRE: {
		"name": "Sanguine Crypt", "short": "Blood Crypt",
		"desc": "+1 Dread Matron cap, +1 Pop, +20 Meat, +15% brood speed/tile; offers excess Stone for Food & Resin.",
		"cost": {"soil": 7, "leaves": 7, "meat": 6}, "color": Color(0.38, 0.08, 0.16),
		"storage_food": 0, "storage_soil": 0, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 20,
		"pop_bonus": 1, "soldier_bonus": 0, "unit_a_bonus": 0, "unit_b_bonus": 1,
	},
	AntRace.RED: {
		"name": "War Forge", "short": "War Forge",
		"desc": "+1 Siege Fire-Major cap, +20 Soil, +20 Meat, +8% dig/build & +6% DMG/tile; smelts Stone + Leaves into Food & Resin.",
		"cost": {"soil": 7, "meat": 6, "resin": 4}, "color": Color(0.76, 0.22, 0.10),
		"storage_food": 0, "storage_soil": 20, "storage_stone": 0, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 20,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 0, "unit_b_bonus": 1,
	},
	AntRace.BLACK: {
		"name": "Citadel Bastion", "short": "Bastion",
		"desc": "+1 Ironback Titan cap, +25 Stone, +25 Food, +18 Meat, +8% Max HP/tile; cures excess Meat into Food & Resin.",
		"cost": {"soil": 7, "stone": 6, "resin": 3}, "color": Color(0.28, 0.40, 0.58),
		"storage_food": 25, "storage_soil": 0, "storage_stone": 25, "storage_leaves": 0, "storage_resin": 0, "storage_meat": 18,
		"pop_bonus": 0, "soldier_bonus": 0, "unit_a_bonus": 0, "unit_b_bonus": 1,
	},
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
		"desc": "Mite Herders feed Leaves to Honeydew Mites for sweet Nectar (Food) & bonus Resin (+15 Leaves, +10 Resin cap).",
		"cost": {"soil": 4, "resin": 3},
		"color": Color(0.86, 0.68, 0.24),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 15,
		"storage_resin": 10,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
	},
	AntRace.VAMPIRE: {
		"name": "Brood Feeding Pit",
		"short": "Brood Pit",
		"desc": "Meat-fed brood pit (+1 Pop, +10 Meat cap/tile). Brood Leechers feed Meat to pits & Nursery brood for Hemolymph Food & faster growth.",
		"cost": {"soil": 4, "leaves": 4},
		"color": Color(0.68, 0.20, 0.28),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 10,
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
	AntCaste.UTILITY: {
		1: {"name": "Specialist I", "scale": 1.08, "hp": 1.00, "dmg": 1.00, "spd": 1.00, "carry": 1.00, "dig": 1.00, "build": 1.00, "harvest": 1.00, "fungus": 1.05, "hatch_mult": 1.00, "upgrade_cost": {}},
		2: {"name": "Specialist II", "scale": 1.14, "hp": 1.24, "dmg": 1.22, "spd": 1.06, "carry": 1.22, "dig": 1.20, "build": 1.20, "harvest": 1.22, "fungus": 1.22, "hatch_mult": 1.18, "upgrade_cost": {"food": 34, "soil": 26, "resin": 10}},
		3: {"name": "Specialist III", "scale": 1.20, "hp": 1.52, "dmg": 1.48, "spd": 1.12, "carry": 1.48, "dig": 1.44, "build": 1.44, "harvest": 1.48, "fungus": 1.42, "hatch_mult": 1.40, "upgrade_cost": {"food": 68, "soil": 52, "resin": 20}},
		4: {"name": "Specialist IV", "scale": 1.27, "hp": 1.88, "dmg": 1.80, "spd": 1.18, "carry": 1.78, "dig": 1.72, "build": 1.72, "harvest": 1.78, "fungus": 1.66, "hatch_mult": 1.68, "upgrade_cost": {"food": 124, "soil": 94, "resin": 38}},
		5: {"name": "Specialist V", "scale": 1.34, "hp": 2.32, "dmg": 2.20, "spd": 1.24, "carry": 2.15, "dig": 2.08, "build": 2.08, "harvest": 2.15, "fungus": 1.95, "hatch_mult": 2.00, "upgrade_cost": {"food": 215, "soil": 160, "resin": 66}},
	},
	AntCaste.APEX: {
		1: {"name": "Apex I", "scale": 1.28, "hp": 1.00, "dmg": 1.00, "spd": 1.00, "carry": 1.00, "dig": 1.00, "build": 1.00, "harvest": 1.00, "fungus": 1.10, "hatch_mult": 1.00, "upgrade_cost": {}},
		2: {"name": "Apex II", "scale": 1.36, "hp": 1.30, "dmg": 1.28, "spd": 1.06, "carry": 1.18, "dig": 1.22, "build": 1.22, "harvest": 1.18, "fungus": 1.25, "hatch_mult": 1.18, "upgrade_cost": {"food": 44, "stone": 20, "resin": 10}},
		3: {"name": "Apex III", "scale": 1.44, "hp": 1.66, "dmg": 1.62, "spd": 1.12, "carry": 1.40, "dig": 1.48, "build": 1.48, "harvest": 1.38, "fungus": 1.44, "hatch_mult": 1.40, "upgrade_cost": {"food": 86, "stone": 44, "resin": 22}},
		4: {"name": "Apex IV", "scale": 1.53, "hp": 2.10, "dmg": 2.06, "spd": 1.18, "carry": 1.66, "dig": 1.80, "build": 1.80, "harvest": 1.62, "fungus": 1.66, "hatch_mult": 1.68, "upgrade_cost": {"food": 152, "stone": 86, "resin": 42}},
		5: {"name": "Apex V", "scale": 1.62, "hp": 2.68, "dmg": 2.62, "spd": 1.24, "carry": 1.96, "dig": 2.18, "build": 2.18, "harvest": 1.90, "fungus": 1.92, "hatch_mult": 2.00, "upgrade_cost": {"food": 250, "stone": 155, "resin": 74}},
	},
}

enum PreyType {
	GRUB = 0,
	BEETLE = 1,
	TERMITE = 2,
	SPIDER = 3,
	CRICKET = 4,
	LADYBUG = 5,
	MANTIS = 6,
	SCORPION = 7,
	LIZARD = 8,
	TOAD = 9,
	CENTIPEDE = 10,
}

static func is_prey_titan(ptype: int) -> bool:
	return ptype == PreyType.LIZARD or ptype == PreyType.TOAD or ptype == PreyType.CENTIPEDE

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
	RoomType.HALL_A: {
		"name": "Specialty Hall",
		"short": "Hall A",
		"desc": "Race-specific building unlocking +2 unique specialist ant cap/tile.",
		"cost": {"soil": 5, "resin": 4},
		"color": Color(0.46, 0.72, 0.62),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
		"unit_a_bonus": 2,
		"unit_b_bonus": 0,
	},
	RoomType.HALL_B: {
		"name": "Apex Hall",
		"short": "Hall B",
		"desc": "Race-specific building unlocking +1 unique apex ant cap/tile.",
		"cost": {"soil": 7, "stone": 5, "resin": 3},
		"color": Color(0.68, 0.52, 0.36),
		"storage_food": 0,
		"storage_soil": 0,
		"storage_stone": 0,
		"storage_leaves": 0,
		"storage_resin": 0,
		"storage_meat": 0,
		"pop_bonus": 0,
		"soldier_bonus": 0,
		"unit_a_bonus": 0,
		"unit_b_bonus": 1,
	},
}

const BUILDABLE_ROOMS: Array[int] = [
	RoomType.FOOD_STORAGE,
	RoomType.RESOURCE_DEPOT,
	RoomType.FUNGUS_GARDEN,
	RoomType.NURSERY,
	RoomType.BARRACKS,
	RoomType.HALL_A,
	RoomType.HALL_B,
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
	if rtype == RoomType.HALL_A and RACE_HALL_A_INFO.has(race_id):
		return RACE_HALL_A_INFO[race_id] as Dictionary
	if rtype == RoomType.HALL_B and RACE_HALL_B_INFO.has(race_id):
		return RACE_HALL_B_INFO[race_id] as Dictionary
	return ROOM_INFO.get(rtype, {}) as Dictionary

static func get_race_caste_info(race_id: int, caste: int) -> Dictionary:
	var r_tbl: Dictionary = RACE_EXTRA_CASTES.get(race_id, RACE_EXTRA_CASTES[AntRace.BLACK]) as Dictionary
	return r_tbl.get(caste, {}) as Dictionary

static func get_room_name(rtype: int, race_id: int = -1) -> String:
	var info: Dictionary = get_room_info_for_race(rtype, race_id) if race_id >= 0 else (ROOM_INFO.get(rtype, {}) as Dictionary)
	return str(info.get("name", "Room"))

const MAX_RIVAL_COLONIES: int = 5
const DEFAULT_RIVAL_COUNT: int = 3
const TRUCE_DURATION: float = 120.0

enum DiplomaticStance {
	ALLY = 0,
	NEUTRAL = 1,
	TRUCE = 2,
	WAR = 3,
}

enum RivalMix {
	MIXED = 0,
	ALL_FOES = 1,
	ALL_FRIENDS = 2,
}

const STANCE_NAMES: Dictionary = {
	DiplomaticStance.ALLY: "Friend (Ally)",
	DiplomaticStance.NEUTRAL: "Neutral",
	DiplomaticStance.TRUCE: "Truce",
	DiplomaticStance.WAR: "Foe (War)",
}

const STANCE_COLORS: Dictionary = {
	DiplomaticStance.ALLY: Color(0.32, 0.88, 0.46),
	DiplomaticStance.NEUTRAL: Color(0.82, 0.76, 0.62),
	DiplomaticStance.TRUCE: Color(0.34, 0.82, 0.94),
	DiplomaticStance.WAR: Color(0.94, 0.30, 0.28),
}

const RACE_TRADE_PROFILE: Dictionary = {
	AntRace.MUSHROOM: {
		"wants": ["leaves", "meat"],
		"offers": ["food", "soil"],
		"names": ["Spore-Root Collective", "Mossveil Mound", "Mycelium Kin", "Lichen Warren", "Fernshadow Nest"],
	},
	AntRace.NECTAR: {
		"wants": ["leaves", "stone"],
		"offers": ["food", "resin"],
		"names": ["Amberdrop Hive", "Sunpetal Spire", "Honeydew Court", "Gilded Comb", "Dawnnectar Nest"],
	},
	AntRace.VAMPIRE: {
		"wants": ["meat", "leaves"],
		"offers": ["stone", "resin"],
		"names": ["Bloodfang Crypt", "Duskmaw Colony", "Crimson Hollow", "Nightvein Mound", "Sanguine Warren"],
	},
	AntRace.RED: {
		"wants": ["meat", "resin"],
		"offers": ["food", "stone"],
		"names": ["Cinderclaw Legion", "Emberridge Pack", "Ironmandible Clan", "Scorchhill Nest", "Ashflare Hive"],
	},
	AntRace.BLACK: {
		"wants": ["food", "resin"],
		"offers": ["soil", "stone"],
		"names": ["Stonewall Guild", "Ironback Bastion", "Obsidian Mound", "Deeprock Colony", "Shaleheart Nest"],
	},
}

static func in_bounds(c: Vector3i) -> bool:
	return c.y >= 0 and c.y < WORLD_Y

static func is_valid_cell(c: Vector3i) -> bool:
	return c.y >= 0 and c.y < WORLD_Y

static func cell_to_chunk_axis(v: int) -> int:
	return v >> 3

static func cell_to_local_axis(v: int) -> int:
	return v & 7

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

static func get_caste_role_name(caste: int, race_id: int = -1) -> String:
	match caste:
		AntCaste.QUEEN: return "Queen"
		AntCaste.WORKER: return "Worker"
		AntCaste.SPECIALIST: return "Farmer"
		AntCaste.SOLDIER: return "Warrior"
		AntCaste.UTILITY:
			if race_id >= 0:
				return str(get_race_caste_info(race_id, AntCaste.UTILITY).get("name", "Specialist"))
			return "Specialist"
		AntCaste.APEX:
			if race_id >= 0:
				return str(get_race_caste_info(race_id, AntCaste.APEX).get("name", "Apex"))
			return "Apex"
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
