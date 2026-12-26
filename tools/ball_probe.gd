extends SceneTree
## Round 73: ball flight and roll numbers on perfectly flat ground, for
## checking against real-world launch-monitor figures.
## Run: godot --headless --path . --script tools/ball_probe.gd
##
## Prints, for each club at full power from the fairway (no wind):
## ball speed, launch, spin, carry, the HUD's listed carry, the aiming
## preview's carry, apex height, landing angle, flight time and the run
## after landing on a medium fairway, then: wedges and irons landing on a
## green (do they check?), a driver onto a firm fairway, chips from the
## fringe and the rough, putts and the stimpmeter roll, a 150-yard iron in
## wind, and bunker landings.


## Flat ground at height 0 everywhere.
class FlatTerrain extends Terrain:
	func height(_x: float, _z: float) -> float:
		return 0.0

	func normal(_x: float, _z: float) -> Vector3:
		return Vector3.UP


## A ball whose ground is one surface everywhere (or a green beyond a
## given distance, for chips).
class FlatBall extends BallPhysics:
	var surf := HoleLayout.Surf.FAIRWAY
	var surf_far := -1
	var far_from := 0.0
	var origin := Vector3.ZERO

	func surface_at(p: Vector3) -> int:
		if surf_far >= 0 and Vector2(p.x - origin.x, p.z - origin.z).length() >= far_from:
			return surf_far
		return surf


var w: HoleWorld
const DIR := Vector2(1.0, 0.0)
const FROM := Vector3(0.0, BallPhysics.RADIUS, 0.0)


func _init() -> void:
	var lay := HoleLayout.new(1, 0)
	lay.pin = Vector2(5000.0, 5000.0)   # keep the cup out of the way
	w = HoleWorld.new()
	w.layout = lay
	w.theme = lay.theme
	w.terrain = FlatTerrain.new()
	w.terrain.layout = lay
	CourseCatalog.apply_conditions({})

	print("CLUB TABLE (full power, fairway lie, flat, no wind, medium firmness)")
	print("club  mph   launch  rpm    carry  HUD  prev  total  roll  apex_yd  apex_ft  land_deg  time_s")
	for ci in Clubs.count() - 1:
		var sp := ShotMaker.params(ci, 1.0, HoleLayout.Surf.TEE if ci == 0 else HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var r := fly(sp, HoleLayout.Surf.FAIRWAY)
		var pv := BallPhysics.predict(w, FROM, DIR, sp["speed"], sp["launch"], sp["spin"], sp["side"], Vector3.ZERO, 0.0)
		var prev := (pv["carry"] as Vector3).x * ShotMaker.YD
		print("%-4s %5.1f  %5.1f  %5d  %6.1f  %3d  %5.1f  %5.1f  %4.1f  %6.1f  %6.0f   %6.1f   %5.2f" % [
			Clubs.get_club(ci)["short"], sp["speed"] * 2.237, sp["launch"], roundi(sp["spin"]), r["carry"],
			ShotMaker.carry_yards(ci, HoleLayout.Surf.FAIRWAY), prev, r["total"], r["total"] - r["carry"],
			r["apex"] * ShotMaker.YD, r["apex"] * 3.281, r["land"], r["time"]])

	# Published tour-average launch-monitor figures (general knowledge,
	# widely quoted men's tour averages): ball mph, launch, spin -> carry
	# yd, apex yd, landing angle. Feeding these launches into the physics
	# checks the air model itself, apart from the game's own club numbers.
	print("\nAIR MODEL CHECK with tour-average launches (reference carry / apex / land angle in brackets)")
	for tr in [["DR", 167.0, 10.9, 2686.0, 275, 32, 38], ["3W", 158.0, 9.2, 3655.0, 243, 30, 43], ["5W", 152.0, 9.4, 4350.0, 230, 31, 47],
			["4i", 137.0, 11.0, 4836.0, 203, 28, 48], ["5i", 132.0, 12.1, 5361.0, 194, 31, 49], ["6i", 127.0, 14.1, 6231.0, 183, 30, 50],
			["7i", 120.0, 16.3, 7097.0, 172, 32, 50], ["8i", 115.0, 18.1, 7998.0, 160, 31, 50], ["9i", 109.0, 20.4, 8647.0, 148, 30, 51],
			["PW", 102.0, 24.2, 9304.0, 136, 29, 52]]:
		var spt := {"speed": tr[1] / 2.237, "launch": tr[2], "spin": tr[3], "side": 0.0}
		var rt := fly(spt, HoleLayout.Surf.FAIRWAY)
		print("%-3s carry %5.1f [%3d]  apex %4.1f [%2d]  land %4.1f [%2d]  time %.2f" % [tr[0], rt["carry"], tr[4], rt["apex"] * ShotMaker.YD, tr[5], rt["land"], tr[6], rt["time"]])

	print("\nLANDING ON A GREEN (full shot, green speed 1.0): roll after first touch, yards (negative = spun back)")
	for ci in [3, 6, 8, 9, 10, 11, 12]:
		var sp := ShotMaker.params(ci, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var r := fly(sp, HoleLayout.Surf.GREEN)
		var sp2 := ShotMaker.params(ci, 1.0, HoleLayout.Surf.ROUGH, 0, 0.0, 0)
		var r2 := fly(sp2, HoleLayout.Surf.GREEN)
		var sp3 := ShotMaker.params(ci, 1.0, HoleLayout.Surf.FAIRWAY, 1, 0.0, 0)
		var r3 := fly(sp3, HoleLayout.Surf.GREEN)
		print("%-4s fairway lie: carry %5.1f roll %+5.1f   | from rough: carry %5.1f roll %+5.1f   | extra spin: roll %+5.1f" % [
			Clubs.get_club(ci)["short"], r["carry"], r["total_signed"] - r["carry"], r2["carry"], r2["total_signed"] - r2["carry"], r3["total_signed"] - r3["carry"]])

	print("\nDRIVER ON FAIRWAYS OF EACH FIRMNESS")
	for fm in [0.85, 1.0, 1.15, 1.25]:
		BallPhysics.firmness = fm
		var sp := ShotMaker.params(0, 1.0, HoleLayout.Surf.TEE, 0, 0.0, 0)
		var r := fly(sp, HoleLayout.Surf.FAIRWAY)
		var sp7 := ShotMaker.params(6, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var r7 := fly(sp7, HoleLayout.Surf.FAIRWAY)
		print("firmness %.2f: driver carry %5.1f total %5.1f (roll %4.1f) bounces %d | 7i on fairway roll %4.1f" % [fm, r["carry"], r["total"], r["total"] - r["carry"], r["bounces"], r7["total"] - r7["carry"]])
	BallPhysics.firmness = 1.0

	print("\nLANDING IN THE ROUGH / FIRST CUT (medium): run after landing, yards")
	for ci in [0, 3, 6, 9]:
		var sp := ShotMaker.params(ci, 1.0, HoleLayout.Surf.TEE if ci == 0 else HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var rr := fly(sp, HoleLayout.Surf.ROUGH)
		var rc := fly(sp, HoleLayout.Surf.FIRST_CUT)
		var rf := fly(sp, HoleLayout.Surf.FRINGE)
		print("%-4s rough %4.1f   first cut %4.1f   fringe %4.1f" % [Clubs.get_club(ci)["short"], rr["total"] - rr["carry"], rc["total"] - rc["carry"], rf["total"] - rf["carry"]])

	print("\nCHIPS onto a green 3 m away (carry : roll)")
	for lie in [HoleLayout.Surf.FRINGE, HoleLayout.Surf.ROUGH]:
		for ci in [6, 8, 9, 11, 12]:
			for pw in [0.18, 0.25, 0.45]:
				var sp := ShotMaker.params(ci, pw, lie, 0, 0.0, 0)
				var r := fly(sp, lie, HoleLayout.Surf.GREEN, 3.0)
				var roll: float = r["total"] - r["carry"]
				print("%-6s %-4s power %.2f: carry %4.1f yd roll %4.1f yd  (air %2d%%)" % [HoleLayout.SURF_NAMES[lie], Clubs.get_club(ci)["short"], pw, r["carry"], roll, roundi(100.0 * r["carry"] / maxf(r["total"], 0.01))])

	print("\nPUTTS on a flat green")
	for gs in [1.0, 1.1]:
		BallPhysics.green_speed = gs
		var stimp := roll_putt(1.83)
		print("green_speed %.2f (HUD says stimp %d): stimpmeter ball (1.83 m/s) rolls %.2f m = %.1f ft" % [gs, roundi(10.0 * gs), stimp, stimp * 3.281])
		for d in [1.0, 3.0, 6.0, 10.0, 20.0]:
			var rng := Clubs.best_putt_range(d)
			var p := ShotMaker.power_for(w, FROM, DIR, Clubs.PUTTER, HoleLayout.Surf.GREEN, 0, d, rng)
			var sp := ShotMaker.params(Clubs.PUTTER, p, HoleLayout.Surf.GREEN, 0, 0.0, rng)
			print("    putt for %4.1f m: start %.2f m/s, rolls %.2f m, takes %.1f s" % [d, sp["speed"], roll_putt(sp["speed"]), _last_t])
	BallPhysics.green_speed = 1.0

	print("\nWIND: 8 iron (~150 yd) full, 10 mph wind")
	var sp8 := ShotMaker.params(7, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
	var calm := fly(sp8, HoleLayout.Surf.FAIRWAY)
	for wcase in [["head", Vector3(-4.47, 0, 0)], ["tail", Vector3(4.47, 0, 0)], ["cross (from left)", Vector3(0, 0, 4.47)]]:
		var r := fly(sp8, HoleLayout.Surf.FAIRWAY, -1, 0.0, wcase[1])
		print("%-18s carry %5.1f (calm %5.1f, %+5.1f yd)  lateral %+5.1f yd  apex %4.1f yd" % [wcase[0], r["carry"], calm["carry"], r["carry"] - calm["carry"], r["lat"], r["apex"] * ShotMaker.YD])

	print("\nBUNKER LANDINGS (into sand, full shots): plugs out of 40 spots")
	for ci in [0, 3, 6, 9, 11]:
		var sp := ShotMaker.params(ci, 1.0, HoleLayout.Surf.FAIRWAY, 0, 0.0, 0)
		var plugs := 0
		var roll_sum := 0.0
		var vimp := 0.0
		for k in 40:
			var b := FlatBall.new(w)
			b.use_trees = false
			b.surf = HoleLayout.Surf.SAND
			var o := Vector3(k * 3.17, BallPhysics.RADIUS, k * 1.31)
			b.launch(o, DIR, sp["speed"], sp["launch"], sp["spin"], sp["side"])
			var t := 0.0
			while b.is_moving() and t < 30.0:
				if not b.landed:
					vimp = b.vel.length()
				b.step(BallPhysics.DT)
				t += BallPhysics.DT
			if b.plugged:
				plugs += 1
			roll_sum += (b.pos - b.carry_point).length() * ShotMaker.YD
		print("%-4s lands at %4.1f m/s: plugged %2d/40, mean run in sand %.1f yd" % [Clubs.get_club(ci)["short"], vimp, plugs, roll_sum / 40.0])
	quit()


var _last_t := 0.0


func roll_putt(v: float) -> float:
	var b := FlatBall.new(w)
	b.use_trees = false
	b.surf = HoleLayout.Surf.GREEN
	b.launch(FROM, DIR, v, 0.0, 0.0, 0.0)
	var t := 0.0
	while b.is_moving() and t < 60.0:
		b.step(BallPhysics.DT)
		t += BallPhysics.DT
	_last_t = t
	return b.pos.x - FROM.x


## Fly one shot along +x and report carry, total, apex and landing angle.
func fly(sp: Dictionary, surf: int, surf_far := -1, far := 0.0, wind := Vector3.ZERO) -> Dictionary:
	var b := FlatBall.new(w)
	b.use_trees = false
	b.surf = surf
	b.surf_far = surf_far
	b.far_from = far
	b.origin = FROM
	b.wind = wind
	b.launch(FROM, DIR, sp["speed"], sp["launch"], sp["spin"], sp["side"])
	var t := 0.0
	var land := 0.0
	var bounces := 0
	var n_ev := 0
	var t_land := 0.0
	while b.is_moving() and t < 60.0:
		if not b.landed:
			land = rad_to_deg(atan2(-b.vel.y, Vector2(b.vel.x, b.vel.z).length()))
		b.step(BallPhysics.DT)
		t += BallPhysics.DT
		if t_land == 0.0 and b.landed:
			t_land = t
		while n_ev < b.events.size():
			if b.events[n_ev]["type"] == "bounce":
				bounces += 1
			n_ev += 1
	return {
		"carry": (b.carry_point.x - FROM.x) * ShotMaker.YD,
		"total": Vector2(b.pos.x - FROM.x, b.pos.z - FROM.z).length() * ShotMaker.YD,
		"total_signed": (b.pos.x - FROM.x) * ShotMaker.YD,
		"lat": (b.carry_point.z - FROM.z) * ShotMaker.YD,
		"apex": b.max_height - FROM.y,
		"land": land,
		"time": t_land,
		"bounces": bounces,
	}
