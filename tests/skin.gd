extends SceneTree

## Round-trip the local mesh through GLB to test both animation adapters.
func _initialize():
	call_deferred("run")
func run():
	var bird = load("res://scenes/Bird.tscn").instantiate()
	var animator = AnimationPlayer.new()
	animator.name="AnimationPlayer"
	bird.add_child(animator)
	var library = AnimationLibrary.new()
	animator.add_animation_library("",library)
	var clips = load("res://scripts/pigeon.gd").CLIPS
	for clip in clips:
		var anim = Animation.new()
		var track = anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(track, "Head")
		anim.position_track_insert_key(track,0,Vector3(0,.478,-.251))
		anim.position_track_insert_key(track,.25,Vector3(0,.44,-.251))
		library.add_animation(clip,anim)
	var doc = GLTFDocument.new()
	var state = GLTFState.new()
	assert(doc.append_from_scene(bird,state) == OK)
	var data: PackedByteArray = doc.generate_buffer(state)
	bird.free()
	for use_tree in [false,true]:
		var imported = GLTFState.new()
		assert(doc.append_from_buffer(data, "", imported) == OK)
		var glb = doc.generate_scene(imported)
		var v = load("res://scenes/PigeonVisual.tscn").instantiate()
		var skin = v.get_node("Skin")
		skin.add_child(glb)
		var ap = glb.find_child("AnimationPlayer",true,false)
		print(ap.get_animation_list())
		if use_tree:
			var tree = AnimationTree.new()
			tree.name = "AnimationTree"
			skin.add_child(tree)
			tree.anim_player=tree.get_path_to(ap)
			var graph = AnimationNodeStateMachine.new()
			for clip in clips:
				var a = AnimationNodeAnimation.new()
				a.animation = clip
				graph.add_node(clip,a)
			tree.tree_root = graph
		root.add_child(v)
		for clip in clips:
			v.animate(0.016,clip,0.4,false,clip=="WALK")
			await physics_frame
			await physics_frame
			var cur = v.playback.get_current_node() if use_tree else ap.current_animation
			assert(cur == clip)
			print("PASS ", "AnimationTree " if use_tree else "AnimationPlayer ", clip)
		v.queue_free()
		await process_frame
	quit()
