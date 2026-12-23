extends Stage


func action() -> void:
	var sky := Weather.instance
	sky.set_physics_process(false)
	weather(0.0, 17.35)
	Sea.storm_override = 1.0
	var a := sky.tallest_tree(Vector3(-327.0784, 0, -523.9147))
	var b := sky.tallest_tree(Vector3(-325.5891, 0, -523.038))
	if not a.is_finite() or not b.is_finite():
		push_error("The shot needs a renderer that supplies tree transforms.")
		return
	assert(a != b)
	var mid := (a + b) / 2.0
	mid.y = 0.0
	var across := ((a - b) * Vector3(1, 0, 1)).normalized()
	var sea := across.cross(Vector3.UP)
	var caller := ashore(on_sand(mid - sea * 3.85 - across * 2.05))
	var short := ashore(on_sand(mid - sea * 3.3 + across * 2.65))
	short.stocky = true
	caller.keys[KEY_F] = true
	caller.walk = Vector2(across.x, across.z) * 0.86
	short.walk = -Vector2(across.x, across.z) * 0.97

	for k in range(-22, 120):
		var slide := smoothstep(4, 54, k)
		var follow := smoothstep(51, 99, k)
		var dive := smoothstep(8, 29, k) - smoothstep(29, 48, k)
		var from := mid - sea * (6.2 + 2.8 * slide) + across * (8.1 - 5.6 * slide + 1.8 * follow)
		from.y = 4.85 + 0.7 * slide - 0.9 * follow
		var to := mid + across * (0.35 - 1.65 * slide + 1.1 * follow)
		to.y = 6.08 - 0.52 * slide - 1.64 * follow - 1.36 * dive
		look_from(from, to, 64.0 - 11.0 * slide + 6.0 * follow)
		if k == 0:
			roll("strike_island")
			strike(sky, a, [short, caller])
			assert(sky.trees.size() == 1 and short.limp and not caller.limp)
		if k == 50:
			strike(sky, b, [short, caller])
			assert(sky.trees.size() == 2 and caller.limp)
		if k < 0:
			face(short, a)
		if k < 50:
			face(caller, a if k < 43 else b)
		match k:
			8:
				caller.keys[KEY_CTRL] = true
				caller.walk = Vector2(across.x, across.z)
			26:
				caller.keys.erase(KEY_CTRL)
		await get_tree().physics_frame


func on_sand(p: Vector3) -> Vector3:
	p.y = World.instance.ground_height(p.x, p.z)
	return p


func strike(sky: Weather, at: Vector3, actors: Array) -> void:
	sky.strike.rpc(at)
	# The game applies shock to each local player on their own machine.
	for actor: Actor in actors:
		if sky.flat_distance(actor.feet(), at) < Weather.SHOCK and actor.feet().y > at.y - 16.0:
			actor.shock(at)
	assert(sky.bolt.visible)
	assert(get_viewport().get_visible_rect().has_point(cam.unproject_position(at)))
