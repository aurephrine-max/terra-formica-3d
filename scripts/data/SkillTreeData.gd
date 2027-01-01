class_name SkillTreeData
extends RefCounted

const BRANCHES: Array[Dictionary] = [
	{"id": "excavation", "name": "Excavation & Architecture", "color": Color(0.86, 0.56, 0.24)},
	{"id": "economy", "name": "Agriculture & Metabolism", "color": Color(0.36, 0.84, 0.52)},
	{"id": "warfare", "name": "Swarm & Predation", "color": Color(0.90, 0.30, 0.28)},
]

const SKILLS: Dictionary = {
	# Branch 1: Excavation & Architecture
	"exc_1": {
		"id": "exc_1",
		"branch": "excavation",
		"tier": 1,
		"name": "Reinforced Mandibles",
		"desc": "+20% dig & build speed for all ants.",
		"prereq": "",
		"cost": {"soil": 28, "food": 18},
		"effects": {"dig_mult": 1.20, "build_mult": 1.20},
	},
	"exc_2": {
		"id": "exc_2",
		"branch": "excavation",
		"tier": 2,
		"name": "Deep Veins",
		"desc": "+25% yield when mining Clay, Stone & Resin veins.",
		"prereq": "exc_1",
		"cost": {"soil": 55, "stone": 24, "resin": 10},
		"effects": {"mine_yield_mult": 1.25},
	},
	"exc_3": {
		"id": "exc_3",
		"branch": "excavation",
		"tier": 3,
		"name": "Master Masonry",
		"desc": "+25% built room storage capacity & -15% room costs.",
		"prereq": "exc_2",
		"cost": {"soil": 95, "stone": 48, "resin": 22},
		"effects": {"storage_mult": 1.25, "room_cost_mult": 0.85},
	},
	"exc_4": {
		"id": "exc_4",
		"branch": "excavation",
		"tier": 4,
		"name": "Megacolony Blueprints",
		"desc": "+2 Max Rooms, +6 Max Room Size & +20% carry capacity.",
		"prereq": "exc_3",
		"cost": {"soil": 160, "stone": 90, "resin": 44, "food": 80},
		"effects": {"extra_max_rooms": 2, "extra_max_room_size": 6, "carry_mult": 1.20},
	},

	# Branch 2: Agriculture & Metabolism
	"eco_1": {
		"id": "eco_1",
		"branch": "economy",
		"tier": 1,
		"name": "Pheromone Trails",
		"desc": "+12% movement speed for all ants.",
		"prereq": "",
		"cost": {"food": 24, "resin": 8},
		"effects": {"speed_mult": 1.12},
	},
	"eco_2": {
		"id": "eco_2",
		"branch": "economy",
		"tier": 2,
		"name": "Efficient Digestion",
		"desc": "-22% ant hunger buildup & meal food costs.",
		"prereq": "eco_1",
		"cost": {"food": 48, "soil": 32, "resin": 14},
		"effects": {"hunger_mult": 0.78},
	},
	"eco_3": {
		"id": "eco_3",
		"branch": "economy",
		"tier": 3,
		"name": "Abundant Harvest",
		"desc": "+30% surface foraging & +35% specialty farm output.",
		"prereq": "eco_2",
		"cost": {"food": 85, "soil": 55, "resin": 26},
		"effects": {"harvest_mult": 1.30, "farm_mult": 1.35},
	},
	"eco_4": {
		"id": "eco_4",
		"branch": "economy",
		"tier": 4,
		"name": "Royal Incubation",
		"desc": "+30% brood maturation speed, +25% egg rate & +1 Pop/Nursery tile.",
		"prereq": "eco_3",
		"cost": {"food": 150, "soil": 90, "stone": 55, "resin": 45},
		"effects": {"brood_speed_mult": 1.30, "egg_rate_mult": 1.25, "extra_nursery_pop": 1},
	},

	# Branch 3: Swarm & Predation
	"war_1": {
		"id": "war_1",
		"branch": "warfare",
		"tier": 1,
		"name": "Chitin Plating",
		"desc": "+20% Max HP for all ants.",
		"prereq": "",
		"cost": {"food": 26, "stone": 12},
		"effects": {"hp_mult": 1.20},
	},
	"war_2": {
		"id": "war_2",
		"branch": "warfare",
		"tier": 2,
		"name": "Serrated Jaws",
		"desc": "+25% combat damage & 15% faster attack speed.",
		"prereq": "war_1",
		"cost": {"food": 54, "stone": 28, "resin": 12},
		"effects": {"dmg_mult": 1.25, "attack_cd_mult": 0.85},
	},
	"war_3": {
		"id": "war_3",
		"branch": "warfare",
		"tier": 3,
		"name": "Trophy Butchers",
		"desc": "+35% hunted prey Food/Meat yield & +10% combat lifesteal.",
		"prereq": "war_2",
		"cost": {"food": 92, "stone": 52, "resin": 24},
		"effects": {"prey_yield_mult": 1.35, "bonus_lifesteal": 0.10},
	},
	"war_4": {
		"id": "war_4",
		"branch": "warfare",
		"tier": 4,
		"name": "Apex Legion",
		"desc": "+2 base Guard cap, +2/Barracks tile & +20% Warrior HP/DMG.",
		"prereq": "war_3",
		"cost": {"food": 165, "stone": 96, "resin": 46},
		"effects": {"extra_base_soldier": 2, "extra_barracks_soldier": 2, "warrior_bonus_mult": 1.20},
	},
}

static func get_skill(skill_id: String) -> Dictionary:
	return SKILLS.get(skill_id, {}) as Dictionary

static func get_branch_skills(branch_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in SKILLS.keys():
		var sd: Dictionary = SKILLS[k] as Dictionary
		if str(sd.get("branch", "")) == branch_id:
			out.append(sd)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("tier", 0)) < int(b.get("tier", 0))
	)
	return out

static func get_skill_cost(skill_id: String, race_id: int) -> Dictionary:
	var sd: Dictionary = get_skill(skill_id)
	if sd.is_empty():
		return {}
	return AntRaceData.get_adjusted_cost(sd.get("cost", {}) as Dictionary, race_id, true)

static func is_prereq_met(skill_id: String, unlocked: Dictionary) -> bool:
	var sd: Dictionary = get_skill(skill_id)
	if sd.is_empty():
		return false
	var pre: String = str(sd.get("prereq", ""))
	if pre == "":
		return true
	return bool(unlocked.get(pre, false))

static func compute_bonuses(unlocked: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"dig_mult": 1.0,
		"build_mult": 1.0,
		"mine_yield_mult": 1.0,
		"storage_mult": 1.0,
		"room_cost_mult": 1.0,
		"extra_max_rooms": 0,
		"extra_max_room_size": 0,
		"carry_mult": 1.0,
		"speed_mult": 1.0,
		"hunger_mult": 1.0,
		"harvest_mult": 1.0,
		"farm_mult": 1.0,
		"brood_speed_mult": 1.0,
		"egg_rate_mult": 1.0,
		"extra_nursery_pop": 0,
		"hp_mult": 1.0,
		"dmg_mult": 1.0,
		"attack_cd_mult": 1.0,
		"prey_yield_mult": 1.0,
		"bonus_lifesteal": 0.0,
		"extra_base_soldier": 0,
		"extra_barracks_soldier": 0,
		"warrior_bonus_mult": 1.0,
	}
	for sid in unlocked.keys():
		if not bool(unlocked[sid]):
			continue
		var sd: Dictionary = get_skill(str(sid))
		if sd.is_empty():
			continue
		var effs: Dictionary = sd.get("effects", {}) as Dictionary
		for ek in effs.keys():
			var eks: String = str(ek)
			if eks.ends_with("_mult"):
				out[eks] = float(out.get(eks, 1.0)) * float(effs[ek])
			elif eks.begins_with("extra_"):
				out[eks] = int(out.get(eks, 0)) + int(effs[ek])
			else:
				out[eks] = float(out.get(eks, 0.0)) + float(effs[ek])
	return out

# --- Per-Room Skill Trees (Feeding Room, Brood Nursery, Storage Rooms) ---
const ROOM_BRANCHES: Array[Dictionary] = [
	{"id": "room_feed", "name": "Feeding Room", "room_type": GameConstants.RoomType.FUNGUS_GARDEN, "color": Color(0.32, 0.84, 0.50)},
	{"id": "room_nurs", "name": "Brood Nursery", "room_type": GameConstants.RoomType.NURSERY, "color": Color(0.94, 0.52, 0.68)},
	{"id": "room_stor", "name": "Storage Rooms", "room_type": GameConstants.RoomType.FOOD_STORAGE, "color": Color(0.94, 0.72, 0.24)},
]

const ROOM_SKILLS: Dictionary = {
	# Feeding Room (FUNGUS_GARDEN / Mite Pasture / Brood Feeding Pit / Beetle Pen / Compost Pit)
	"room_feed_1": {
		"id": "room_feed_1",
		"branch": "room_feed",
		"tier": 1,
		"name": "Rich Substrate",
		"desc": "+30% Feeding Room growth speed & -15% mulch consumption.",
		"prereq": "",
		"cost": {"soil": 22, "food": 16},
		"effects": {"feed_growth_mult": 1.30, "feed_decay_mult": 0.85},
	},
	"room_feed_2": {
		"id": "room_feed_2",
		"branch": "room_feed",
		"tier": 2,
		"name": "Bountiful Cultures",
		"desc": "+35% Feeding Room harvest yield & +1 max ready harvest stack.",
		"prereq": "room_feed_1",
		"cost": {"soil": 42, "food": 32, "resin": 10},
		"effects": {"feed_yield_mult": 1.35, "feed_max_ready": 1},
	},
	"room_feed_3": {
		"id": "room_feed_3",
		"branch": "room_feed",
		"tier": 3,
		"name": "Deep Symbiosis",
		"desc": "+15 specialty cap per Feeding Room tile & passive +0.5 Food/tile every 15s.",
		"prereq": "room_feed_2",
		"cost": {"soil": 75, "stone": 30, "resin": 20},
		"effects": {"feed_cap_bonus": 15, "feed_passive_food": 0.5},
	},
	"room_feed_4": {
		"id": "room_feed_4",
		"branch": "room_feed",
		"tier": 4,
		"name": "Apex Harvest Chamber",
		"desc": "+50% growth, +40% harvest yield & -15% ant meal cost.",
		"prereq": "room_feed_3",
		"cost": {"soil": 130, "stone": 65, "food": 75, "resin": 36},
		"effects": {"feed_growth_mult": 1.50, "feed_yield_mult": 1.40, "feed_meal_mult": 0.85},
	},

	# Brood Nursery
	"room_nurs_1": {
		"id": "room_nurs_1",
		"branch": "room_nurs",
		"tier": 1,
		"name": "Warm Incubators",
		"desc": "+25% brood maturation speed & stronger Nursery tending (+75% boost).",
		"prereq": "",
		"cost": {"food": 24, "soil": 22, "resin": 8},
		"effects": {"nurs_brood_speed_mult": 1.25, "nurs_tend_bonus": 0.25},
	},
	"room_nurs_2": {
		"id": "room_nurs_2",
		"branch": "room_nurs",
		"tier": 2,
		"name": "Expanded Chambers",
		"desc": "+1 Pop Cap per Nursery tile & +20% Queen egg laying rate.",
		"prereq": "room_nurs_1",
		"cost": {"food": 46, "soil": 44, "resin": 14},
		"effects": {"nurs_extra_pop": 1, "nurs_egg_rate_mult": 1.20},
	},
	"room_nurs_3": {
		"id": "room_nurs_3",
		"branch": "room_nurs",
		"tier": 3,
		"name": "Royal Jelly Feeders",
		"desc": "+15% Max HP, +10% speed for colony ants & -15% hatch Food cost.",
		"prereq": "room_nurs_2",
		"cost": {"food": 82, "stone": 34, "resin": 22},
		"effects": {"nurs_hp_mult": 1.15, "nurs_speed_mult": 1.10, "nurs_hatch_cost_mult": 0.85},
	},
	"room_nurs_4": {
		"id": "room_nurs_4",
		"branch": "room_nurs",
		"tier": 4,
		"name": "Sovereign Hatchery",
		"desc": "+2 Pop Cap per Nursery tile, +40% brood speed & -15% hatch Food cost.",
		"prereq": "room_nurs_3",
		"cost": {"food": 145, "soil": 95, "stone": 64, "resin": 40},
		"effects": {"nurs_extra_pop": 2, "nurs_brood_speed_mult": 1.40, "nurs_hatch_cost_mult": 0.85},
	},

	# Storage Rooms (Food Storage & Resource Depot)
	"room_stor_1": {
		"id": "room_stor_1",
		"branch": "room_stor",
		"tier": 1,
		"name": "Stacked Granaries",
		"desc": "+25% storage capacity in Food Storage & Resource Depots.",
		"prereq": "",
		"cost": {"soil": 24, "food": 18},
		"effects": {"stor_cap_mult": 1.25},
	},
	"room_stor_2": {
		"id": "room_stor_2",
		"branch": "room_stor",
		"tier": 2,
		"name": "Preserved Pantries",
		"desc": "-20% ant meal food cost & +20% carry capacity.",
		"prereq": "room_stor_1",
		"cost": {"soil": 46, "food": 34, "resin": 12},
		"effects": {"stor_meal_mult": 0.80, "stor_carry_mult": 1.20},
	},
	"room_stor_3": {
		"id": "room_stor_3",
		"branch": "room_stor",
		"tier": 3,
		"name": "Reinforced Vaults",
		"desc": "+35% storage capacity & +25% Nectar/Hall refining & conversion yields.",
		"prereq": "room_stor_2",
		"cost": {"soil": 82, "stone": 36, "resin": 22},
		"effects": {"stor_cap_mult": 1.35, "stor_refine_mult": 1.25},
	},
	"room_stor_4": {
		"id": "room_stor_4",
		"branch": "room_stor",
		"tier": 4,
		"name": "Grand Treasury",
		"desc": "+50% storage cap, +2 Max Rooms, +8 Max Size & passive Food preservation.",
		"prereq": "room_stor_3",
		"cost": {"soil": 145, "stone": 72, "food": 80, "resin": 40},
		"effects": {"stor_cap_mult": 1.50, "stor_extra_rooms": 2, "stor_extra_size": 8, "stor_passive_food": 0.4},
	},
}

static func get_room_skill(skill_id: String) -> Dictionary:
	return ROOM_SKILLS.get(skill_id, {}) as Dictionary

static func get_room_branch_skills(branch_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in ROOM_SKILLS.keys():
		var sd: Dictionary = ROOM_SKILLS[k] as Dictionary
		if str(sd.get("branch", "")) == branch_id:
			out.append(sd)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("tier", 0)) < int(b.get("tier", 0))
	)
	return out

static func get_room_skill_cost(skill_id: String, race_id: int) -> Dictionary:
	var sd: Dictionary = get_room_skill(skill_id)
	if sd.is_empty():
		return {}
	return AntRaceData.get_adjusted_cost(sd.get("cost", {}) as Dictionary, race_id, true)

static func is_room_prereq_met(skill_id: String, unlocked_room: Dictionary) -> bool:
	var sd: Dictionary = get_room_skill(skill_id)
	if sd.is_empty():
		return false
	var pre: String = str(sd.get("prereq", ""))
	if pre == "":
		return true
	return bool(unlocked_room.get(pre, false))

static func compute_room_bonuses(unlocked_room: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"feed_growth_mult": 1.0,
		"feed_decay_mult": 1.0,
		"feed_yield_mult": 1.0,
		"feed_max_ready": 0,
		"feed_cap_bonus": 0,
		"feed_passive_food": 0.0,
		"feed_meal_mult": 1.0,
		"nurs_brood_speed_mult": 1.0,
		"nurs_tend_bonus": 0.0,
		"nurs_extra_pop": 0,
		"nurs_egg_rate_mult": 1.0,
		"nurs_hp_mult": 1.0,
		"nurs_speed_mult": 1.0,
		"nurs_hatch_cost_mult": 1.0,
		"stor_cap_mult": 1.0,
		"stor_meal_mult": 1.0,
		"stor_carry_mult": 1.0,
		"stor_refine_mult": 1.0,
		"stor_extra_rooms": 0,
		"stor_extra_size": 0,
		"stor_passive_food": 0.0,
	}
	for sid in unlocked_room.keys():
		if not bool(unlocked_room[sid]):
			continue
		var sd: Dictionary = get_room_skill(str(sid))
		if sd.is_empty():
			continue
		var effs: Dictionary = sd.get("effects", {}) as Dictionary
		for ek in effs.keys():
			var eks: String = str(ek)
			if eks.ends_with("_mult"):
				out[eks] = float(out.get(eks, 1.0)) * float(effs[ek])
			elif eks == "feed_max_ready" or eks == "feed_cap_bonus" or eks == "nurs_extra_pop" or eks == "stor_extra_rooms" or eks == "stor_extra_size":
				out[eks] = int(out.get(eks, 0)) + int(effs[ek])
			else:
				out[eks] = float(out.get(eks, 0.0)) + float(effs[ek])
	return out
