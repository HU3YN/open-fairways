class_name CourseCatalog
extends RefCounted
## All course data lives here: four original courses, 18 holes each.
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
##   w  also "gside": water along one whole side of the green
##   ws = which side "front"/"gside" water sits on (-1 left, +1 right)
##   s  = sea (coastal course): "" | "left" | "right" | "carry" | "inlet"
##        ("inlet": cliff-top par 3 carrying an ocean inlet to a far headland)
##   e  = elevation change from tee to green in metres (+ = uphill)
##   g  = green template: redan | biarritz | punchbowl | stamp | island
##   f  = hole feature: blind | cape | drivable
##   cl = centre-line fairway bunker    x = cross bunkers at the par 5 lay-up
## Hints for the scenery code (no effect on play):
##   sea_wall       = true: the hole hugs the cliff edge; a low old stone wall
##                    runs along it (HoleLayout.sea_wall_pts)
##   flowers_behind = true: a bank of flowering shrubs behind the green
##                    (HoleLayout.flower_bank)
##
## Theme keys are read by hole_layout.gd, hole_world.gd, landscape.gd and
## world_env.gd. "peaks" (optional) adds snow-capped mountains on the horizon.
## "mow" is the fairway mowing pattern: stripes | diagonal | checker | chevron.


static func courses() -> Array:
	return [_halcyon(), _cedar(), _sunstone(), _ironwood()]


static func course_count() -> int:
	return 4


static func get_course(i: int) -> Dictionary:
	return courses()[clampi(i, 0, course_count() - 1)]


# ---------------------------------------------------------------------------
# Course 1: clifftop links by the ocean.
# ---------------------------------------------------------------------------
static func _halcyon() -> Dictionary:
	return {
		"name": "Halcyon Bluffs",
		"tagline": "Firm clifftop links: pot bunkers, blind shots, wind",
		"seed": 1201,
		"theme": {
			"pots": true, "rough_sev": 1.1, "kind": "coastal", "mow": "stripes",
			"green_speed": 1.05, "firm": 1.25,
			"base_h": 22.0, "amp": 2.0, "amp2": 0.6, "freq": 0.011, "valley": 2.0,
			"hw": 17.0, "oob": 95.0, "waste": false,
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
			{"n": "Harbor Light", "p": 4, "y": 405, "d": 0.15, "w": "", "s": "left", "e": -3.0},
			{"n": "Sea Glass", "p": 4, "y": 432, "d": -0.2, "w": "", "s": "left", "e": 2.0, "f": "blind"},
			{"n": "Gull Rock", "p": 3, "y": 178, "d": 0.0, "w": "", "s": "carry", "e": -2.0, "g": "redan"},
			{"n": "Long Reach", "p": 5, "y": 560, "d": -0.3, "d2": 0.2, "w": "", "s": "left", "e": 4.0},
			{"n": "Driftwood", "p": 4, "y": 365, "d": 0.35, "w": "", "s": "", "e": 0.0, "g": "punchbowl", "f": "blind"},
			{"n": "The Cove", "p": 3, "y": 214, "d": 0.0, "w": "", "s": "", "e": 3.0, "g": "biarritz"},
			{"n": "Kelp Bed", "p": 4, "y": 448, "d": 0.0, "w": "", "s": "right", "e": -6.0},
			{"n": "Lantern Hill", "p": 3, "y": 126, "d": 0.0, "w": "", "s": "", "e": 4.0, "g": "stamp"},
			{"n": "Homeward", "p": 4, "y": 420, "d": 0.25, "w": "creek", "s": "", "e": -4.0},
			{"n": "Breakers", "p": 4, "y": 395, "d": -0.3, "w": "", "s": "left", "e": -8.0},
			{"n": "Tidewater", "p": 4, "y": 318, "d": 0.2, "w": "", "s": "", "e": 0.0, "f": "drivable"},
			{"n": "Spindrift", "p": 5, "y": 575, "d": 0.3, "d2": -0.25, "w": "", "s": "right", "e": 2.0},
			{"n": "Osprey", "p": 4, "y": 458, "d": 0.35, "w": "", "s": "", "e": 3.0, "f": "blind"},
			{"n": "Saltgrass", "p": 5, "y": 540, "d": 0.0, "w": "", "s": "left", "e": -5.0},
			{"n": "Low Tide", "p": 3, "y": 198, "d": 0.0, "w": "", "s": "inlet", "e": -6.0},
			{"n": "Shipwreck", "p": 4, "y": 425, "d": -0.25, "w": "", "s": "right", "e": 2.0},
			{"n": "Cliff Walk", "p": 4, "y": 472, "d": -0.3, "w": "", "s": "left", "e": 4.0, "sea_wall": true},
			{"n": "Last Light", "p": 4, "y": 412, "d": -0.15, "w": "creek", "s": "", "e": 0.0},
		],
	}


# ---------------------------------------------------------------------------
# Course 2: tree-lined parkland with ponds and a creek.
# ---------------------------------------------------------------------------
static func _cedar() -> Dictionary:
	return {
		"name": "Cedar Hollow",
		"tagline": "Tree-lined doglegs, quick sloping greens, water late",
		"seed": 3407,
		"theme": {
			"green_tilt": 1.35, "kind": "parkland", "mow": "checker",
			"green_speed": 1.08, "firm": 0.85,
			"base_h": 30.0, "amp": 3.2, "amp2": 0.5, "freq": 0.007, "valley": 7.0,
			"hw": 14.0, "oob": 70.0, "waste": false,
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
			{"n": "First Light", "p": 4, "y": 445, "d": 0.2, "w": "", "s": "", "e": 0.0},
			{"n": "Millstream", "p": 5, "y": 575, "d": -0.35, "w": "", "s": "", "e": 3.0},
			{"n": "Heron's Rest", "p": 4, "y": 350, "d": 0.0, "w": "", "s": "", "e": -3.0},
			{"n": "Old Orchard", "p": 3, "y": 240, "d": 0.0, "w": "", "s": "", "e": 2.0},
			{"n": "Foxglove", "p": 4, "y": 495, "d": -0.3, "w": "", "s": "", "e": 6.0},
			{"n": "Timber", "p": 3, "y": 180, "d": 0.0, "w": "", "s": "", "e": -10.0},
			{"n": "Stillwater", "p": 4, "y": 450, "d": 0.0, "w": "", "s": "", "e": 0.0},
			{"n": "Long Shadow", "p": 5, "y": 570, "d": 0.2, "w": "", "s": "", "e": 8.0},
			{"n": "Mill Pond", "p": 4, "y": 460, "d": -0.4, "w": "", "s": "", "e": -4.0},
			{"n": "Cedar Gate", "p": 4, "y": 495, "d": -0.45, "w": "", "s": "", "e": -12.0},
			{"n": "Bramble", "p": 4, "y": 505, "d": -0.2, "w": "front", "s": "", "e": -6.0},
			{"n": "Kingfisher", "p": 3, "y": 155, "d": 0.0, "w": "creek", "s": "", "e": -2.0, "flowers_behind": true},
			{"n": "Hollow Run", "p": 5, "y": 510, "d": -0.45, "w": "front", "ws": 1, "s": "", "e": -4.0},
			{"n": "Copper Beech", "p": 4, "y": 440, "d": 0.15, "w": "", "s": "", "e": 3.0},
			{"n": "Willow Bend", "p": 5, "y": 540, "d": 0.1, "w": "front", "s": "", "e": -3.0},
			{"n": "Lookout", "p": 3, "y": 170, "d": 0.0, "w": "carry", "s": "", "e": -8.0},
			{"n": "The Narrows", "p": 4, "y": 440, "d": 0.1, "w": "", "s": "", "e": 2.0},
			{"n": "Homestead", "p": 4, "y": 465, "d": 0.3, "w": "", "s": "", "e": 8.0},
		],
	}


# ---------------------------------------------------------------------------
# Course 3: desert target golf with sandy waste areas.
# ---------------------------------------------------------------------------
static func _sunstone() -> Dictionary:
	return {
		"name": "Sunstone Canyon",
		"tagline": "Narrow fairways and punishing rough among red rock",
		"seed": 5813,
		"theme": {
			"rough_sev": 1.45, "kind": "desert", "mow": "diagonal",
			"green_speed": 1.0, "firm": 1.15,
			"base_h": 25.0, "amp": 2.4, "amp2": 0.7, "freq": 0.009, "valley": 3.0,
			"hw": 12.5, "oob": 75.0, "waste": true,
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
			{"n": "Dry Wash", "p": 4, "y": 455, "d": 0.2, "w": "", "s": "", "e": -2.0},
			{"n": "Mesa View", "p": 4, "y": 470, "d": -0.3, "w": "", "s": "", "e": 8.0},
			{"n": "Mirage", "p": 3, "y": 195, "d": 0.0, "w": "carry", "s": "", "e": 0.0},
			{"n": "Red Rock", "p": 5, "y": 600, "d": 0.3, "w": "", "s": "", "e": -6.0},
			{"n": "Sidewinder", "p": 4, "y": 310, "d": -0.2, "w": "", "s": "", "e": 2.0, "f": "drivable"},
			{"n": "Oasis", "p": 4, "y": 480, "d": 0.15, "w": "front", "s": "", "e": -3.0},
			{"n": "Coyote", "p": 3, "y": 245, "d": 0.0, "w": "", "s": "", "e": -12.0},
			{"n": "Arroyo", "p": 4, "y": 495, "d": -0.25, "w": "creek", "s": "", "e": 4.0},
			{"n": "Sundial", "p": 4, "y": 465, "d": 0.3, "w": "side_l", "s": "", "e": 0.0},
			{"n": "Thunderhead", "p": 4, "y": 505, "d": -0.25, "w": "", "s": "", "e": -8.0},
			{"n": "Ocotillo", "p": 3, "y": 165, "d": 0.0, "w": "", "s": "", "e": 6.0, "g": "redan"},
			{"n": "Long Mile", "p": 5, "y": 610, "d": 0.2, "w": "", "s": "", "e": 3.0},
			{"n": "Rattler", "p": 4, "y": 440, "d": 0.45, "w": "", "s": "", "e": -2.0, "f": "cape"},
			{"n": "Canyon Rim", "p": 4, "y": 485, "d": 0.0, "w": "", "s": "", "e": -10.0},
			{"n": "Quail", "p": 3, "y": 215, "d": 0.0, "w": "carry", "s": "", "e": 0.0},
			{"n": "Dust Devil", "p": 4, "y": 470, "d": -0.35, "w": "", "s": "", "e": 4.0},
			{"n": "Painted Wall", "p": 4, "y": 430, "d": 0.3, "w": "", "s": "", "e": -6.0},
			{"n": "Sunset", "p": 4, "y": 495, "d": 0.3, "w": "front", "s": "", "e": 2.0},
		],
	}


# ---------------------------------------------------------------------------
# Course 4: mountain pine parkland, big elevation changes and cold creeks.
# ---------------------------------------------------------------------------
static func _ironwood() -> Dictionary:
	return {
		"name": "Ironwood Ridge",
		"tagline": "Long par 4s, mountain pines and an island par 3",
		"seed": 7741,
		"theme": {
			"rough_sev": 1.2, "kind": "parkland", "peaks": true, "mow": "chevron",
			"green_speed": 1.08, "firm": 1.0,
			"base_h": 34.0, "amp": 4.2, "amp2": 0.7, "freq": 0.0075, "valley": 10.0,
			"hw": 15.0, "oob": 72.0, "waste": false,
			"tree_types": ["pine", "pine", "oak", "pine", "shrub"], "tree_density": 0.95,
			"outer_trees": 1.1, "grass": 1.0,
			"rough": Color(0.21, 0.37, 0.15), "rough2": Color(0.27, 0.42, 0.18),
			"fairway": Color(0.30, 0.54, 0.19), "green": Color(0.24, 0.52, 0.21),
			"sand": Color(0.88, 0.86, 0.80), "rock": Color(0.46, 0.46, 0.47),
			"waste_col": Color(0.62, 0.58, 0.50),
			"grass_base": Color(0.13, 0.26, 0.10), "grass_tip": Color(0.40, 0.57, 0.26),
			"leaf": Color(0.09, 0.22, 0.12), "bark": Color(0.30, 0.22, 0.17),
			"pond_deep": Color(0.03, 0.12, 0.16), "pond_shallow": Color(0.12, 0.30, 0.32),
			"zenith": Color(0.16, 0.38, 0.82), "horizon": Color(0.70, 0.82, 0.94),
			"sun_elev": 40.0, "sun_az": 200.0, "sun_energy": 2.3, "sun_col": Color(1.0, 0.96, 0.90),
			"fog": Color(0.72, 0.81, 0.90), "fog_density": 0.0006, "clouds": 0.3,
			"wind_min": 2.0, "wind_max": 12.0, "ambience": "forest", "flag": Color(0.95, 0.62, 0.12),
		},
		"holes": [
			{"n": "Trailhead", "p": 4, "y": 445, "d": 0.15, "w": "", "s": "", "e": -4.0},
			{"n": "Switchback", "p": 4, "y": 480, "d": -0.35, "w": "", "s": "", "e": 9.0},
			{"n": "Bear Creek", "p": 5, "y": 590, "d": 0.25, "d2": -0.3, "w": "creek", "s": "", "e": -6.0},
			{"n": "Larkspur", "p": 3, "y": 215, "d": 0.0, "w": "carry", "s": "", "e": -12.0},
			{"n": "Granite Knob", "p": 4, "y": 470, "d": 0.3, "w": "", "s": "", "e": 11.0},
			{"n": "Snowmelt", "p": 4, "y": 310, "d": -0.25, "w": "gside", "ws": 1, "s": "", "e": -3.0, "f": "drivable"},
			{"n": "High Meadow", "p": 3, "y": 245, "d": 0.0, "w": "", "s": "", "e": -16.0},
			{"n": "Elk Run", "p": 5, "y": 600, "d": -0.3, "w": "", "s": "", "e": 6.0},
			{"n": "Lodgepole", "p": 4, "y": 490, "d": 0.2, "w": "", "s": "", "e": -8.0},
			{"n": "Tamarack", "p": 4, "y": 495, "d": -0.2, "w": "", "s": "", "e": -10.0},
			{"n": "Aspen Glade", "p": 4, "y": 455, "d": 0.45, "w": "", "s": "", "e": 4.0, "f": "cape"},
			{"n": "Cold Spring", "p": 3, "y": 155, "d": 0.0, "w": "", "s": "", "e": -2.0, "g": "island"},
			{"n": "The Ascent", "p": 5, "y": 575, "d": 0.2, "d2": 0.25, "w": "", "s": "", "e": 14.0},
			{"n": "Ridgeline", "p": 4, "y": 505, "d": 0.0, "w": "", "s": "", "e": -5.0},
			{"n": "Alpenglow", "p": 4, "y": 400, "d": -0.45, "w": "creek", "s": "", "e": 2.0},
			{"n": "Hawk's Perch", "p": 3, "y": 225, "d": 0.0, "w": "carry", "s": "", "e": -14.0},
			{"n": "Black Pine", "p": 5, "y": 585, "d": -0.25, "w": "side_l", "s": "", "e": -4.0},
			{"n": "Summit Home", "p": 4, "y": 490, "d": 0.25, "w": "front", "s": "", "e": 6.0},
		],
	}


## Round 19: sets the course's playing conditions (rough, green speed,
## fairway firmness) for the shot maths and the ball physics.
## Round 98: weather (WorldEnv.WEATHERS) wets the course in light rain:
## slower greens and softer fairways (WorldEnv.WEATHER_GREEN, WEATHER_FIRM).
static func apply_conditions(theme: Dictionary, weather: int = 0) -> void:
	var w := clampi(weather, 0, WorldEnv.WEATHERS.size() - 1)
	Clubs.rough_severity = float(theme.get("rough_sev", 1.0))
	BallPhysics.green_speed = float(theme.get("green_speed", 1.0)) * float(WorldEnv.WEATHER_GREEN[w])
	BallPhysics.firmness = float(theme.get("firm", 1.0)) * float(WorldEnv.WEATHER_FIRM[w])


## Words for the conditions, for the loading screen ("Greens 11 · firm";
## round 98: "· Light rain" after them in any weather but clear).
static func conditions_text(theme: Dictionary, weather: int = 0) -> String:
	var w := clampi(weather, 0, WorldEnv.WEATHERS.size() - 1)
	var stimp := roundi(10.0 * float(theme.get("green_speed", 1.0)) * float(WorldEnv.WEATHER_GREEN[w]))
	var f := float(theme.get("firm", 1.0)) * float(WorldEnv.WEATHER_FIRM[w])
	var firm := "firm and running" if f >= 1.2 else ("firm" if f >= 1.08 else ("soft" if f <= 0.9 else "medium"))
	if w > 0:
		return "Greens %d  ·  Fairways %s  ·  %s" % [stimp, firm, WorldEnv.WEATHERS[w]]
	return "Greens %d  ·  Fairways %s" % [stimp, firm]
