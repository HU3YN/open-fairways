extends SceneTree
func _init():
	call_deferred("capture")
func capture():
	if not DirAccess.dir_exists_absolute(OS.get_environment("POSE_DIR")):
		push_error("Set POSE_DIR to a temporary directory")
		quit(1)
		return
	var clubs := range(14) if OS.get_environment("ALL_CLUBS") == "1" else [0, 6, 13]
	for club in clubs:
		var golfer=Golfer.new()
		root.add_child(golfer)
		golfer.set_club(club)
		golfer.frozen=true
		golfer.address()
		var sk=golfer.sk
		var f=FileAccess.open(OS.get_environment("POSE_DIR")+"/swing"+str(club)+".bin",FileAccess.WRITE)
		var names=[]
		var rests=[]
		for i in sk.get_bone_count():
			names.append(sk.get_bone_name(i))
			rests.append(sk.get_bone_global_rest(i).affine_inverse())
		var o=FileAccess.open(OS.get_environment("POSE_DIR")+"/names.json",FileAccess.WRITE)
		o.store_string(JSON.stringify(names))
		o.close()
		var power=0.0
		for frame in range(720):
			if frame==360:golfer.begin_backswing()
			if frame==444:golfer.begin_downswing(1.0)
			if golfer.phase==Golfer.Phase.BACKSWING:
				power=minf(power+1.0/66,1.0)
				golfer.set_backswing(power)
			golfer.debug_advance(1.0/60.0)
			if frame<359:continue
			var row=PackedFloat32Array()
			for i in sk.get_bone_count():
				var t=sk.global_transform*sk.get_bone_global_pose(i)*rests[i]
				for v in [t.basis.x,t.basis.y,t.basis.z,t.origin]:
					row.append(v.x)
					row.append(v.y)
					row.append(v.z)
			f.store_buffer(row.to_byte_array())
		f.close()
		golfer.free()
		print("captured ",club)
	quit()
