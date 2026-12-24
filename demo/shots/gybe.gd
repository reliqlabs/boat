extends Stage


func action() -> void:
	Weather.instance.set_physics_process(false)
	weather(14.8, 16.4)
	Sea.storm_override = 0.42
	var at := open_water()
	var run := Sea.wind(at).normalized()
	var bow := run.rotated(Vector3.UP, -0.05)
	var b := put_boat(SCHOONER, at, bow, 6.5)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(80.0))
	b.angles.fill(deg_to_rad(80.0))
	b.sides.fill(0)
	var helm := crew(b, b.places.tiller)
	helm.stocky = true
	post(helm, b, "tiller")
	var hand := crew(b, b.places["sheet:2"])
	post(hand, b, "sheet:2")
	var trimmer := crew(b, b.places["sheet:1"])
	post(trimmer, b, "sheet:1")
	var idler := crew(b, Vector2(0.7, 2.2), -1.2)
	var lookout := crew(b, Vector2(-0.3, -3.6))
	lookout.keys[KEY_F] = true
	face(lookout, at + run * 80.0 + Vector3.UP * 6.0)
	course(b, bow)
	await secs(0.6)
	var gone := 0
	var falls := []
	for i in range(0, 240):
		if i == 0:
			roll("gybe")
		if i == 16:
			course(b, run.rotated(Vector3.UP, -1.2))
		if i == 80:
			lookout.keys = {KEY_CTRL: true}
		if b.downed.count(1) > gone:
			gone = b.downed.count(1)
			falls.append(i)
			shake(0.045)
		var close := smoothstep(20.0, 118.0, i)
		var down := smoothstep(128.0, 205.0, i)
		var frame := Basis(Vector3.UP, b.global_rotation.y)
		var eye := b.global_position + frame * Vector3(-12.0 + 2.0 * close, 0.0, 11.5 - 5.5 * close - 5.0 * down)
		eye.y = Sea.height(eye.x, eye.z) + 4.4 - 0.6 * close + 1.2 * down
		var aim := b.global_position + frame * Vector3(0.0, 0.0, 0.3 - down) + Vector3.UP * (4.4 - 3.4 * down)
		look_from(eye, aim, 62.0)
		await get_tree().physics_frame
	assert(falls == [123, 147, 184])
