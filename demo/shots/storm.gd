extends Stage


func action() -> void:
	var w := Weather.instance
	w.set_physics_process(false)
	weather(0.0, 13.0)
	Sea.storm_override = 1.0
	var bow := -downwind().rotated(Vector3.UP, deg_to_rad(9.0))
	# The crest reaches the mainmast on the lightning beat.
	var b := put_boat(KETCH, Vector3(75, 0, 17.5), bow, 7.3)
	b.angles.fill(Rig.flag_angle(b.global_basis.inverse() * (Sea.wind(b.position) - b.linear_velocity)))
	var side := b.global_basis.x
	course(b, bow)
	post(crew(b, b.places.tiller), b, "tiller")
	var mate := crew(b, b.places["sheet:0"])
	mate.stocky = true
	post(mate, b, "sheet:0")
	post(crew(b, b.places["port:2"]), b, "port:2")
	var lookout := crew(b, Vector2(-0.81, 0.79))
	lookout.keys[KEY_F] = true
	await secs(0.54)
	b.axis["sheet:0"] = -0.52
	b.axis["port:2"] = 0.62
	for i in range(-3, 144):
		if i == 0: roll("storm")
		if i == 30:
			var hit := w.tallest(b.global_position)
			assert(hit.boat == b and hit.mast == 0)
			hit.boat.strike(hit.mast)
			w.strike.rpc(hit.at)
			shake(0.02)
		if i == 37: lookout.keys = {KEY_CTRL: true}
		if i == 58:
			lookout.keys.clear()
			b.axis["sheet:0"] = 0.7
			b.axis["port:2"] = -0.75
		face(lookout, b.to_global(Vector3(0, 5.5, -1.0)))
		var push := smoothstep(41.0, 88.0, i)
		var sky := smoothstep(7.0, 29.0, i) - smoothstep(37.0, 67.0, i)
		var eye := b.position - side * (7.2 - 2.0 * push - 1.4 * sky) - bow * (0.6 + i * 0.019)
		eye.y = Sea.height(eye.x, eye.z) + 0.88 + 2.94 * smoothstep(28.0, 55.0, i)
		var aim := b.position + Vector3.UP * (2.8 - 1.6 * push) - bow * (0.12 - 0.45 * push)
		aim.y = lerpf(aim.y, eye.y + 5.93, sky)
		look_from(eye, aim, 69.0 + 52.0 * sky - 10.0 * push)
		if i >= 30: assert(b.sail_fires[0] > 0.0 and b.sail_fires[2] > 0.0)
		await get_tree().physics_frame
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
