class_name GolferModel
extends RefCounted
# Loads the golfer model (assets/golfer.glb, built by tools/build_golfer.py)
# and gives it its materials. The model has three surfaces, each coloured by
# vertex colours: skin, cloth and eyes.

const MODEL := "res://assets/golfer.glb"


static func instantiate() -> Node3D:
	var scene: PackedScene = load(MODEL)
	var node: Node3D = scene.instantiate()
	var mi := find_mesh(node)
	if mi:
		for s in mi.mesh.get_surface_count():
			var name := ""
			var m := mi.mesh.surface_get_material(s)
			if m:
				name = m.resource_name
			mi.set_surface_override_material(s, material_for(name))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return node


static func find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var r := find_mesh(c)
		if r:
			return r
	return null


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r := find_skeleton(c)
		if r:
			return r
	return null


static func material_for(name: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match name:
		"Skin":
			m.roughness = 0.55
			m.metallic_specular = 0.4
			# A little light bleeds through skin (ears, fingers) and gives it a
			# softer, less plastic look.
			m.subsurf_scatter_enabled = true
			m.subsurf_scatter_strength = 0.25
			m.rim_enabled = true
			m.rim = 0.15
			m.rim_tint = 0.6
		"Eyes":
			m.roughness = 0.08
			m.clearcoat_enabled = true
			m.clearcoat = 1.0
		_:
			m.roughness = 0.88
			m.metallic_specular = 0.25
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			# Soft fabric sheen at grazing angles.
			m.rim_enabled = true
			m.rim = 0.25
			m.rim_tint = 0.8
	return m
