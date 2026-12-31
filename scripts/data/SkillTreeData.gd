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
