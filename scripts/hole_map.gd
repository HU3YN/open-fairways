class_name HoleMap
extends RefCounted
## A top-down picture of one hole, drawn like a yardage-book page: the tee
## at the bottom, the green at the top, fairway with mowing bands, bunkers,
## water, trees and soft hill shading. Used by the hole intro card
## (hole_intro_card.gd) and on the tee sign (course_furniture.gd).
##
## Everything comes from the hole's own data: the ground type of each spot
## (Terrain.surface_cell, which is built from the layout's fairway, green,
## bunker and water shapes), the ground height for shading and the tree list.
## So when the holes change, the maps follow.
##
##     var m := HoleMap.make(layout, terrain, 180, 360)
##     texture_rect.texture = m.texture
##     var px := m.to_map(layout.pin)   # where the pin is on the picture

const MARGIN := 14.0             # pixels kept clear round the hole

## Map colours (sRGB): soft, slightly lighter than the real turf so the
## picture reads well small.
const COLORS := {
	HoleLayout.Surf.ROUGH: Color(0.24, 0.40, 0.20),
	HoleLayout.Surf.FAIRWAY: Color(0.43, 0.64, 0.29),
	HoleLayout.Surf.GREEN: Color(0.55, 0.79, 0.37),
	HoleLayout.Surf.FRINGE: Color(0.49, 0.72, 0.33),
	HoleLayout.Surf.SAND: Color(0.93, 0.87, 0.69),
	HoleLayout.Surf.TEE: Color(0.47, 0.68, 0.31),
	HoleLayout.Surf.WATER: Color(0.19, 0.44, 0.64),
	HoleLayout.Surf.WASTE: Color(0.76, 0.64, 0.47),
	HoleLayout.Surf.OOB: Color(0.17, 0.29, 0.16),
}
const TREE := Color(0.10, 0.22, 0.11)

var image: Image
var texture: ImageTexture
var width := 0
var height := 0
var origin := Vector2.ZERO   # world point at the bottom centre of the picture
var up := Vector2(0, 1)      # world direction that points up the picture
var right := Vector2(-1, 0)
var scale_m := 1.0           # metres per pixel
var offset_x := 0.0          # sideways shift so a dogleg is centred

static var _cache := {}


## Map of the hole in a w x h picture (cached per course, hole and size).
static func make(layout: HoleLayout, terrain: Terrain, w: int, h: int) -> HoleMap:
	var key := "%d|%d|%d|%d|%d" % [layout.course_index, layout.hole_index, w, h, layout.bunker_e.size() * 1000 + layout.pond_e.size()]
	if _cache.has(key):
		return _cache[key]
	var m := HoleMap.new()
	m._build(layout, terrain, w, h)
	if _cache.size() > 24:
		_cache.clear()
	_cache[key] = m
	return m


func to_map(wp: Vector2) -> Vector2:
	var d := wp - origin
	return Vector2(width * 0.5 + d.dot(right) / scale_m - offset_x, height - MARGIN - d.dot(up) / scale_m)


func to_world(px: Vector2) -> Vector2:
	var along := (height - MARGIN - px.y) * scale_m
	var lat := (px.x - width * 0.5 + offset_x) * scale_m
	return origin + up * along + right * lat


func _build(layout: HoleLayout, terrain: Terrain, w: int, h: int) -> void:
	width = w
	height = h
	var tee := layout.tee_pos
	up = (layout.green_c - tee).normalized()
	right = HoleLayout.right_of(up)
	# Fit the route and the green, with room for the green's far side.
	var lo := 0.0
	var hi := 0.0
	var far := 0.0
	var pts: Array[Vector2] = []
	for p in layout.route:
		pts.append(p)
	for e in layout.green_e:
		var r := maxf(e.z, e.w)
		for k in 8:
			pts.append(Vector2(e.x, e.y) + Vector2.from_angle(TAU * k / 8.0) * r)
	for p in pts:
		var lat := (p - tee).dot(right)
		lo = minf(lo, lat)
		hi = maxf(hi, lat)
		far = maxf(far, (p - tee).dot(up))
	var length := far + 18.0          # tee box behind, a little past the green
	var span := hi - lo + 50.0
	scale_m = maxf(length / (h - MARGIN * 2.0), span / (w - MARGIN * 2.0))
	origin = tee - up * 12.0
	offset_x = (lo + hi) * 0.5 / scale_m
	image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var e := maxf(scale_m, 1.5)
	var sun := Vector2(-0.6, -0.8)     # light from the top left of the picture
	for y in h:
		for x in w:
			var wp := to_world(Vector2(x + 0.5, y + 0.5))
			var s := terrain.surface_cell(wp.x, wp.y)
			var c: Color = COLORS.get(s, COLORS[HoleLayout.Surf.ROUGH])
			if s == HoleLayout.Surf.FAIRWAY:
				# Mowing bands across the hole.
				var along := (wp - tee).dot(up)
				c = c.lightened(0.05) if int(floor(along / 9.0)) % 2 == 0 else c.darkened(0.04)
			if s != HoleLayout.Surf.WATER:
				# Hill shading: brighter on slopes that face the light.
				var hx := terrain.height(wp.x + right.x * e, wp.y + right.y * e) - terrain.height(wp.x - right.x * e, wp.y - right.y * e)
				var hy := terrain.height(wp.x + up.x * e, wp.y + up.y * e) - terrain.height(wp.x - up.x * e, wp.y - up.y * e)
				var g := Vector2(hx, -hy) / (2.0 * e)
				var shade := clampf(-g.dot(sun) * 2.2, -0.35, 0.35)
				c = c.lightened(shade) if shade > 0.0 else c.darkened(-shade)
			c.a = 1.0
			image.set_pixel(x, y, c)
	# Trees: soft dark dots with a lighter top-left edge.
	for t in layout.trees:
		var tp: Vector2 = t["pos"]
		var q := to_map(tp)
		if q.x < -6 or q.y < -6 or q.x > w + 6 or q.y > h + 6:
			continue
		var r := clampf(3.2 * float(t.get("scale", 1.0)) / scale_m, 1.2, 6.0)
		_dot(q, r, TREE)
	texture = ImageTexture.create_from_image(image)


func _dot(c: Vector2, r: float, col: Color) -> void:
	var x0 := maxi(int(c.x - r - 1), 0)
	var x1 := mini(int(c.x + r + 1), width - 1)
	var y0 := maxi(int(c.y - r - 1), 0)
	var y1 := mini(int(c.y + r + 1), height - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(r - d + 0.5, 0.0, 1.0) * 0.85
			if a <= 0.0:
				continue
			var k := col
			# A highlight on the side the light comes from.
			var dd := (Vector2(x + 0.5, y + 0.5) - c) / maxf(r, 0.1)
			if dd.dot(Vector2(-0.7, -0.7)) > 0.35:
				k = col.lightened(0.18)
			image.set_pixel(x, y, image.get_pixel(x, y).lerp(k, a))
