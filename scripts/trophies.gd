class_name Trophies
extends RefCounted
## The four championship trophies, modelled in Blender by
## tools/blender_trophies.py (assets/trophies.glb). All original designs.
##
##   var t := Trophies.make("FoundersBowl")   # a new Node3D, base on y = 0
##   add_child(t)
##
## Each trophy stands upright with its base centred on the origin and its
## front facing +Z. They are 0.5 - 0.7 m tall; scale the node for a bigger
## or smaller display.

const SCENE := "res://assets/trophies.glb"

## Trophy name -> the championship it is awarded at.
const EVENTS := {
	"FoundersBowl": "The Founders Invitational",
	"SummitShield": "The Summit Championship",
	"LighthouseTrophy": "The Seaboard Open",
	"ContinentalSpire": "The Continental Championship",
}

static var _meshes := {}


## All trophy names, in the order of EVENTS.
static func names() -> PackedStringArray:
	return PackedStringArray(EVENTS.keys())


## A new instance of one trophy: a Node3D named after it, holding one
## MeshInstance3D, centred with its base on y = 0. Returns an empty Node3D
## (and reports an error) for an unknown name.
static func make(trophy_name: String) -> Node3D:
	_load()
	var root := Node3D.new()
	root.name = trophy_name
	var mesh: Mesh = _meshes.get(trophy_name)
	if mesh == null:
		push_error("Trophies: no trophy named '%s'" % trophy_name)
		return root
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	# Centre it on x/z and stand it on y = 0, whatever the model's origin.
	var box := mesh.get_aabb()
	var c := box.get_center()
	mi.position = Vector3(-c.x, -box.position.y, -c.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
	return root


static func _load() -> void:
	if not _meshes.is_empty():
		return
	var scene: PackedScene = load(SCENE)
	if scene == null:
		push_error("Trophies: could not load " + SCENE)
		return
	var inst := scene.instantiate()
	for c in inst.find_children("*", "MeshInstance3D", true, false):
		_meshes[str(c.name)] = (c as MeshInstance3D).mesh
	inst.free()
