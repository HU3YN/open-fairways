class_name Clubs
extends RefCounted
## The bag: 14 clubs. Each club has a ball speed, launch angle and backspin
## for a full, centred swing. The ball physics turns those into a carry
## distance, so these numbers are what make each club fly the way it does.
##
## speed  = ball speed off the face in m/s
## launch = launch angle in degrees
## spin   = backspin in rpm
## carry  = rough carry in yards with no wind (shown in the HUD, and
##          checked by the automatic test)

## Round 73: speeds and launch angles re-fitted to the air model below so
## each club keeps its carry and lands about as steeply as on a real
## launch monitor (driver ~38 deg, mid irons ~50, wedges 52-56).
const BAG := [
	{"name": "Driver", "short": "DR", "speed": 72.2, "launch": 11.1, "spin": 2500.0, "carry": 252, "kind": "wood"},
	{"name": "3 Wood", "short": "3W", "speed": 66.5, "launch": 12.1, "spin": 3300.0, "carry": 235, "kind": "wood"},
	{"name": "5 Wood", "short": "5W", "speed": 62.6, "launch": 12.7, "spin": 4000.0, "carry": 218, "kind": "wood"},
	{"name": "4 Iron", "short": "4i", "speed": 58.9, "launch": 13.4, "spin": 4600.0, "carry": 201, "kind": "iron"},
	{"name": "5 Iron", "short": "5i", "speed": 56.5, "launch": 14.3, "spin": 5200.0, "carry": 189, "kind": "iron"},
	{"name": "6 Iron", "short": "6i", "speed": 54.3, "launch": 15.7, "spin": 6000.0, "carry": 177, "kind": "iron"},
	{"name": "7 Iron", "short": "7i", "speed": 52.1, "launch": 17.7, "spin": 6800.0, "carry": 165, "kind": "iron"},
	{"name": "8 Iron", "short": "8i", "speed": 49.7, "launch": 19.5, "spin": 7600.0, "carry": 153, "kind": "iron"},
	{"name": "9 Iron", "short": "9i", "speed": 47.1, "launch": 21.6, "spin": 8300.0, "carry": 140, "kind": "iron"},
	{"name": "Pitching Wedge", "short": "PW", "speed": 44.7, "launch": 23.9, "spin": 9000.0, "carry": 128, "kind": "wedge"},
	{"name": "Gap Wedge", "short": "GW", "speed": 41.9, "launch": 27.2, "spin": 9400.0, "carry": 115, "kind": "wedge"},
	{"name": "Sand Wedge", "short": "SW", "speed": 38.7, "launch": 31.0, "spin": 9800.0, "carry": 100, "kind": "wedge"},
	{"name": "Lob Wedge", "short": "LW", "speed": 34.7, "launch": 35.9, "spin": 10000.0, "carry": 82, "kind": "wedge"},
	{"name": "Putter", "short": "PT", "speed": 0.0, "launch": 0.0, "spin": 0.0, "carry": 0, "kind": "putter"},
]

const PUTTER := 13
const DRIVER := 0

# Lie effects: how much of the club's power and spin you keep, and how
# much a mishit is magnified. Wedges cope better with sand.
## How punishing the rough is on the current course (theme "rough_sev").
static var rough_severity := 1.0

const LIE := {
	HoleLayout.Surf.TEE: {"power": 1.0, "spin": 1.0, "error": 1.0},
	HoleLayout.Surf.FAIRWAY: {"power": 1.0, "spin": 1.0, "error": 1.0},
	HoleLayout.Surf.FRINGE: {"power": 0.98, "spin": 0.95, "error": 1.0},
	HoleLayout.Surf.GREEN: {"power": 1.0, "spin": 1.0, "error": 1.0},
	HoleLayout.Surf.ROUGH: {"power": 0.86, "spin": 0.62, "error": 1.3},
	HoleLayout.Surf.WASTE: {"power": 0.88, "spin": 0.7, "error": 1.25},
	HoleLayout.Surf.SAND: {"power": 0.66, "spin": 0.45, "error": 1.6},
	HoleLayout.Surf.FIRST_CUT: {"power": 0.96, "spin": 0.8, "error": 1.08},
	HoleLayout.Surf.COLLECTION: {"power": 1.0, "spin": 1.0, "error": 1.0},
}


static func count() -> int:
	return BAG.size()


static func get_club(i: int) -> Dictionary:
	return BAG[i]


## Power and spin you keep from this lie with this club (0..1).
static func lie_factor(lie: int, club: int) -> Dictionary:
	var f: Dictionary = LIE.get(lie, LIE[HoleLayout.Surf.FAIRWAY]).duplicate()
	var kind: String = BAG[club]["kind"]
	if lie == HoleLayout.Surf.SAND and kind == "wedge":
		f["power"] = 0.88
		f["spin"] = 0.7
		f["error"] = 1.15
	if lie == HoleLayout.Surf.SAND and kind == "wood":
		f["power"] = 0.5
	if lie == HoleLayout.Surf.ROUGH and kind == "wood":
		f["power"] = 0.78
	if lie == HoleLayout.Surf.ROUGH and rough_severity != 1.0:
		# Championship-style long rough costs more distance and control.
		f["power"] = 1.0 - (1.0 - float(f["power"])) * rough_severity
		f["spin"] = clampf(1.0 - (1.0 - float(f["spin"])) * rough_severity, 0.2, 1.0)
		f["error"] = 1.0 + (float(f["error"]) - 1.0) * rough_severity
	return f


## Which clubs make sense from this lie (no driver off the deck).
static func allowed(lie: int, club: int) -> bool:
	if club == DRIVER and lie != HoleLayout.Surf.TEE:
		return false
	if lie == HoleLayout.Surf.GREEN and club != PUTTER:
		return false
	return true


## Putter range: the strongest putt reaches about this far (metres).
const PUTT_RANGES := [4.0, 8.0, 15.0, 25.0, 40.0]


static func best_putt_range(dist_m: float) -> int:
	for i in PUTT_RANGES.size():
		if PUTT_RANGES[i] >= dist_m * 1.25:
			return i
	return PUTT_RANGES.size() - 1
