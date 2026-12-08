class_name CourseCatalog
extends RefCounted
## All course data lives here: three original courses, 18 holes each.
##
## A hole is described by a small "spec" dictionary. The HoleLayout class
## turns a spec into an actual hole (fairway, green, bunkers, water, trees)
## using a seeded random generator, so the same spec always builds the
## same hole.
##
## Spec keys:
##   n  = hole name            p = par            y = length in yards
##   d  = dogleg (-1 left .. +1 right, 0 straight)
##   d2 = second dogleg for S-shaped par 5s
##   w  = water: "" | "carry" | "front" | "side_l" | "side_r" | "creek"
##   s  = sea (coastal course): "" | "left" | "right" | "carry"
##   e  = elevation change from tee to green in metres (+ = uphill)


static func courses() -> Array:
	return [_halcyon(), _cedar(), _sunstone()]


static func course_count() -> int:
	return 3


static func get_course(i: int) -> Dictionary:
	return courses()[clampi(i, 0, course_count() - 1)]


# ---------------------------------------------------------------------------
# Course 1: clifftop links by the ocean.
# ---------------------------------------------------------------------------
static func _halcyon() -> Dictionary:
	return {
		"name": "Halcyon Bluffs",
		"tagline": "Clifftop links on the Pacific",
		"seed": 1201,
		"theme": {
			"kind": "coastal",
			"base_h": 22.0, "amp": 2.0, "amp2": 0.6, "freq": 0.011, "valley": 2.0,
			"hw": 15.5, "oob": 95.0, "waste": false,
			"tree_types": ["cypress", "cypress", "shrub"], "tree_density": 0.22,
			"outer_trees": 0.15, "grass": 1.0,
			"rough": Color(0.30, 0.42, 0.16), "rough2": Color(0.40, 0.46, 0.20),
			"fairway": Color(0.37, 0.56, 0.17), "green": Color(0.30, 0.56, 0.18),
			"sand": Color(0.86, 0.80, 0.66), "rock": Color(0.47, 0.44, 0.40),
			"waste_col": Color(0.78, 0.70, 0.55),
			"grass_base": Color(0.20, 0.30, 0.10), "grass_tip": Color(0.55, 0.60, 0.28),
			"leaf": Color(0.16, 0.27, 0.12), "bark": Color(0.30, 0.24, 0.19),
			"pond_deep": Color(0.05, 0.16, 0.18), "pond_shallow": Color(0.16, 0.34, 0.30),
			"zenith": Color(0.20, 0.42, 0.78), "horizon": Color(0.70, 0.82, 0.92),
			"sun_elev": 42.0, "sun_az": 215.0, "sun_energy": 2.2, "sun_col": Color(1.0, 0.95, 0.86),
			"fog": Color(0.70, 0.80, 0.90), "fog_density": 0.0007, "clouds": 0.42,
			"wind_min": 4.0, "wind_max": 15.0, "ambience": "coast", "flag": Color(0.92, 0.85, 0.55),
		},
		"holes": [
			{"n": "Harbor Light", "p": 4, "y": 385, "d": 0.25, "w": "", "s": "left", "e": -3.0},
			{"n": "Sea Glass", "p": 4, "y": 410, "d": -0.2, "w": "", "s": "left", "e": 2.0},
			{"n": "Gull Rock", "p": 3, "y": 172, "d": 0.0, "w": "", "s": "carry", "e": -2.0},
			{"n": "Long Reach", "p": 5, "y": 548, "d": -0.3, "d2": 0.2, "w": "", "s": "left", "e": 4.0},
			{"n": "Driftwood", "p": 4, "y": 362, "d": 0.4, "w": "front", "s": "", "e": 0.0},
			{"n": "The Cove", "p": 3, "y": 205, "d": 0.0, "w": "", "s": "carry", "e": 3.0},
			{"n": "Kelp Bed", "p": 4, "y": 428, "d": 0.0, "w": "", "s": "right", "e": -6.0},
			{"n": "Lantern Hill", "p": 4, "y": 395, "d": -0.35, "w": "", "s": "", "e": 10.0},
			{"n": "Homeward", "p": 5, "y": 520, "d": 0.25, "w": "creek", "s": "", "e": -4.0},
			{"n": "Breakers", "p": 4, "y": 402, "d": -0.3, "w": "", "s": "left", "e": -8.0},
			{"n": "Tidewater", "p": 3, "y": 155, "d": 0.0, "w": "carry", "s": "", "e": 0.0},
			{"n": "Spindrift", "p": 5, "y": 562, "d": 0.3, "d2": -0.25, "w": "", "s": "right", "e": 2.0},
			{"n": "Osprey", "p": 4, "y": 377, "d": 0.45, "w": "side_r", "s": "", "e": 3.0},
			{"n": "Saltgrass", "p": 4, "y": 440, "d": 0.0, "w": "", "s": "left", "e": -5.0},
			{"n": "Low Tide", "p": 3, "y": 188, "d": 0.0, "w": "", "s": "carry", "e": -6.0},
			{"n": "Shipwreck", "p": 4, "y": 418, "d": -0.25, "w": "", "s": "right", "e": 2.0},
			{"n": "Cliff Walk", "p": 4, "y": 400, "d": 0.2, "w": "", "s": "left", "e": 4.0},
			{"n": "Last Light", "p": 5, "y": 535, "d": -0.3, "w": "front", "s": "left", "e": 0.0},
		],
	}


# ---------------------------------------------------------------------------
# Course 2: tree-lined parkland with ponds and a creek.
# ---------------------------------------------------------------------------
static func _cedar() -> Dictionary:
	return {
		"name": "Cedar Hollow",
		"tagline": "Tree-lined parkland, ponds and a creek",
		"seed": 3407,
		"theme": {
			"kind": "parkland",
			"base_h": 30.0, "amp": 3.2, "amp2": 0.5, "freq": 0.007, "valley": 7.0,
			"hw": 15.0, "oob": 70.0, "waste": false,
			"tree_types": ["pine", "oak", "pine", "shrub"], "tree_density": 0.9,
			"outer_trees": 1.0, "grass": 1.0,
			"rough": Color(0.24, 0.40, 0.13), "rough2": Color(0.30, 0.45, 0.15),
			"fairway": Color(0.33, 0.56, 0.16), "green": Color(0.27, 0.55, 0.17),
			"sand": Color(0.90, 0.85, 0.72), "rock": Color(0.42, 0.40, 0.37),
			"waste_col": Color(0.70, 0.62, 0.48),
			"grass_base": Color(0.15, 0.28, 0.08), "grass_tip": Color(0.45, 0.60, 0.22),
			"leaf": Color(0.12, 0.26, 0.10), "bark": Color(0.28, 0.21, 0.16),
			"pond_deep": Color(0.04, 0.12, 0.10), "pond_shallow": Color(0.14, 0.28, 0.20),
			"zenith": Color(0.22, 0.45, 0.80), "horizon": Color(0.74, 0.84, 0.92),
			"sun_elev": 38.0, "sun_az": 205.0, "sun_energy": 2.1, "sun_col": Color(1.0, 0.93, 0.82),
			"fog": Color(0.72, 0.80, 0.86), "fog_density": 0.0009, "clouds": 0.5,
			"wind_min": 0.0, "wind_max": 10.0, "ambience": "forest", "flag": Color(0.85, 0.16, 0.14),
		},
		"holes": [
			{"n": "First Light", "p": 4, "y": 380, "d": 0.2, "w": "", "s": "", "e": 0.0},
			{"n": "Millstream", "p": 5, "y": 530, "d": -0.25, "w": "creek", "s": "", "e": 3.0},
			{"n": "Heron's Rest", "p": 3, "y": 165, "d": 0.0, "w": "carry", "s": "", "e": -3.0},
			{"n": "Old Orchard", "p": 4, "y": 415, "d": -0.4, "w": "", "s": "", "e": 6.0},
			{"n": "Foxglove", "p": 4, "y": 352, "d": 0.35, "w": "front", "s": "", "e": -2.0},
			{"n": "Timber", "p": 5, "y": 556, "d": 0.25, "d2": -0.3, "w": "", "s": "", "e": -5.0},
			{"n": "Stillwater", "p": 3, "y": 192, "d": 0.0, "w": "front", "s": "", "e": 0.0},
			{"n": "Long Shadow", "p": 4, "y": 438, "d": 0.0, "w": "side_l", "s": "", "e": -6.0},
			{"n": "Mill Pond", "p": 4, "y": 405, "d": -0.2, "w": "front", "s": "", "e": 4.0},
			{"n": "Cedar Gate", "p": 4, "y": 395, "d": 0.3, "w": "", "s": "", "e": -4.0},
			{"n": "Kingfisher", "p": 3, "y": 178, "d": 0.0, "w": "carry", "s": "", "e": 2.0},
			{"n": "Bramble", "p": 4, "y": 364, "d": -0.45, "w": "", "s": "", "e": 5.0},
			{"n": "Hollow Run", "p": 5, "y": 545, "d": 0.3, "w": "creek", "s": "", "e": -6.0},
			{"n": "Copper Beech", "p": 4, "y": 420, "d": 0.0, "w": "side_r", "s": "", "e": 0.0},
			{"n": "Willow Bend", "p": 4, "y": 388, "d": -0.35, "w": "front", "s": "", "e": -3.0},
			{"n": "Lookout", "p": 3, "y": 212, "d": 0.0, "w": "", "s": "", "e": -10.0},
			{"n": "The Narrows", "p": 4, "y": 445, "d": 0.15, "w": "side_l", "s": "", "e": 2.0},
			{"n": "Homestead", "p": 5, "y": 528, "d": -0.25, "w": "front", "s": "", "e": 3.0},
		],
	}


# ---------------------------------------------------------------------------
# Course 3: desert target golf with sandy waste areas.
# ---------------------------------------------------------------------------
static func _sunstone() -> Dictionary:
	return {
		"name": "Sunstone Canyon",
		"tagline": "Desert target golf among red rock",
		"seed": 5813,
		"theme": {
			"kind": "desert",
			"base_h": 25.0, "amp": 2.4, "amp2": 0.7, "freq": 0.009, "valley": 3.0,
			"hw": 15.5, "oob": 75.0, "waste": true,
			"tree_types": ["desert_tree", "cactus", "dry_shrub", "dry_shrub"], "tree_density": 0.35,
			"outer_trees": 0.25, "grass": 0.35,
			"rough": Color(0.38, 0.44, 0.19), "rough2": Color(0.46, 0.46, 0.24),
			"fairway": Color(0.36, 0.56, 0.17), "green": Color(0.29, 0.55, 0.18),
			"sand": Color(0.92, 0.82, 0.64), "rock": Color(0.62, 0.38, 0.27),
			"waste_col": Color(0.80, 0.63, 0.46),
			"grass_base": Color(0.30, 0.32, 0.14), "grass_tip": Color(0.70, 0.66, 0.40),
			"leaf": Color(0.30, 0.38, 0.18), "bark": Color(0.36, 0.28, 0.21),
			"pond_deep": Color(0.04, 0.17, 0.22), "pond_shallow": Color(0.15, 0.38, 0.40),
			"zenith": Color(0.14, 0.36, 0.78), "horizon": Color(0.80, 0.84, 0.88),
			"sun_elev": 50.0, "sun_az": 220.0, "sun_energy": 2.5, "sun_col": Color(1.0, 0.94, 0.84),
			"fog": Color(0.82, 0.80, 0.78), "fog_density": 0.0006, "clouds": 0.18,
			"wind_min": 2.0, "wind_max": 12.0, "ambience": "desert", "flag": Color(0.96, 0.96, 0.94),
		},
		"holes": [
			{"n": "Dry Wash", "p": 4, "y": 392, "d": 0.25, "w": "", "s": "", "e": -2.0},
			{"n": "Mesa View", "p": 4, "y": 418, "d": -0.3, "w": "", "s": "", "e": 8.0},
			{"n": "Mirage", "p": 3, "y": 168, "d": 0.0, "w": "carry", "s": "", "e": 0.0},
			{"n": "Red Rock", "p": 5, "y": 540, "d": 0.3, "w": "", "s": "", "e": -6.0},
			{"n": "Sidewinder", "p": 4, "y": 375, "d": -0.4, "w": "", "s": "", "e": 2.0},
			{"n": "Oasis", "p": 3, "y": 195, "d": 0.0, "w": "front", "s": "", "e": -3.0},
			{"n": "Coyote", "p": 4, "y": 436, "d": 0.0, "w": "", "s": "", "e": -12.0},
			{"n": "Arroyo", "p": 5, "y": 552, "d": -0.25, "d2": 0.25, "w": "creek", "s": "", "e": 4.0},
			{"n": "Sundial", "p": 4, "y": 404, "d": 0.3, "w": "side_l", "s": "", "e": 0.0},
			{"n": "Thunderhead", "p": 4, "y": 425, "d": -0.25, "w": "", "s": "", "e": -8.0},
			{"n": "Ocotillo", "p": 3, "y": 182, "d": 0.0, "w": "", "s": "", "e": 6.0},
			{"n": "Long Mile", "p": 5, "y": 565, "d": 0.2, "w": "", "s": "", "e": 3.0},
			{"n": "Rattler", "p": 4, "y": 360, "d": 0.45, "w": "front", "s": "", "e": -2.0},
			{"n": "Canyon Rim", "p": 4, "y": 446, "d": 0.0, "w": "", "s": "", "e": -10.0},
			{"n": "Quail", "p": 3, "y": 158, "d": 0.0, "w": "carry", "s": "", "e": 0.0},
			{"n": "Dust Devil", "p": 4, "y": 398, "d": -0.35, "w": "", "s": "", "e": 4.0},
			{"n": "Painted Wall", "p": 3, "y": 220, "d": 0.0, "w": "", "s": "", "e": -14.0},
			{"n": "Sunset", "p": 5, "y": 535, "d": 0.3, "w": "front", "s": "", "e": 2.0},
		],
	}
