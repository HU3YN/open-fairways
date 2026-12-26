extends SceneTree
## Round 69: walks the gallery's followers and passers for 2 minutes of game
## time on every hole and counts samples inside a tree trunk, and followers
## standing on top of each other (closer than 0.3 m). place_audit.gd only
## sees one moment; this catches people who walk into trouble later.
## Needs a real renderer (MultiMesh data isn't kept headless):
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 64x64 --windowed --script tools/crowd_walk_audit.gd -- <course> [quality]
## SIM_EX=1 prints details, SIM_ONE=1 one hole only, SIM_H=k starts at hole k (0-based).
var c := 0
var q := 1
var h := 0
var frames := 0
var world: HoleWorld
var gal: Node3D
var tot_trunk := 0
var tot_stack := 0
var tot_samples := 0

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	c = int(a[0]) if a.size() > 0 else 0
	q = int(a[1]) if a.size() > 1 else 1

func _initialize() -> void:
	_build()

func _build() -> void:
	if OS.has_environment("SIM_H"):
		h = int(OS.get_environment("SIM_H"))
	var lay := HoleLayout.new(c, h)
	world = HoleWorld.create(lay, q)
	root.add_child(world)
	gal = load("res://scripts/gallery.gd").new()
	root.add_child(gal)
	gal.setup(world, q, null, 1.0)
	var tee := Vector3(lay.tee_pos.x, world.terrain.height(lay.tee_pos.x, lay.tee_pos.y), lay.tee_pos.y)
	var pin := Vector3(lay.pin.x, world.terrain.height(lay.pin.x, lay.pin.y), lay.pin.y)
	gal.on_new_shot(tee, tee + Vector3(0.6, 0, 0), pin)
	frames = 0

func _process(_dt: float) -> bool:
	frames += 1
	if frames < 3:
		return false
	var trunk := 0
	var stack := 0
	for step in 600:
		gal._process(0.2)
		if step % 5 != 0:
			continue
		var pts: Array = []
		for f in gal._followers:
			var mm: MultiMesh = f["mm"]
			var xf := mm.get_instance_transform(f["index"])
			if xf.basis.get_scale().length_squared() < 1e-4 or xf.origin.y < -400.0:
				continue
			var p := Vector2(xf.origin.x, xf.origin.z)
			tot_samples += 1
			for t in world.trunks:
				var t4: Vector4 = t
				if Vector2(t4.x, t4.z).distance_to(p) < t4.w + 0.2 and absf(t4.y - xf.origin.y) < 3.0:
					trunk += 1
					if OS.has_environment("SIM_EX"):
						print("TRUNK step=", step, " passer=", f.get("passer", false), " f=", [f["line"], snappedf(f["u"], 0.01), snappedf(f["d"], 0.01), f["target"], f["walking"]], " p=", p, " t=", t4)
					break
			if not f["walking"] and not f.get("passer", false):
				for o in pts:
					if (o[0] as Vector2).distance_to(p) < 0.3:
						stack += 1
						if OS.has_environment("SIM_EX") and stack < 6:
							var g: Dictionary = o[1]
							print("PAIR step=", step, " a=", [f["line"], snappedf(f["u"], 0.01), snappedf(f["d"], 0.01), f["target"], f["walking"]], " b=", [g["line"], snappedf(g["u"], 0.01), snappedf(g["d"], 0.01), g["target"], g["walking"]], " p=", p)
						break
				pts.append([p, f])
	if trunk > 0 or stack > 0:
		print("SIM c%d h%d in_trunk=%d stacked=%d" % [c, h + 1, trunk, stack])
	tot_trunk += trunk
	tot_stack += stack
	world.queue_free()
	gal.queue_free()
	h += 1
	if h >= 18 or OS.has_environment("SIM_ONE"):
		print("SIM_DONE c%d samples=%d in_trunk=%d stacked=%d" % [c, tot_samples, tot_trunk, tot_stack])
		return true
	_build()
	return false
