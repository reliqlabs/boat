extends Stage


func action() -> void:
	weather(13.8, 9.1)
	var at := open_water() + Vector3(12.0, 0.0, 4.0)
	var bow := downwind().rotated(Vector3.UP, deg_to_rad(85.0))
	var side := bow.cross(Vector3.UP)
	var b := put_boat(KETCH, at, bow, 11.4)
	course(b, bow)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(25.0))
	b.sides[2] = 1
	post(crew(b, b.places.tiller), b, "tiller")
	var lookout := crew(b, Vector2(0.0, -1.65))
	face(lookout, at + bow * 60.0 - side * 10.0 + Vector3.UP * 12.0)
	lookout.keys[KEY_F] = true
	post(crew(b, b.places["sheet:0"]), b, "sheet:0")
	b.axis["sheet:0"] = 0.45
	var runner := crew(b, Vector2(-0.47, 2.35))
	runner.stocky = true
	var bailer := crew(b, Vector2(-0.25, -0.28), 0.6)
	give(bailer, Items.BUCKET)
	bailer.keys[KEY_CTRL] = true
	bailer.mouse = true
	await secs(0.52)
	runner.walk = Vector2(0.0, -0.8)
	await secs(0.15)
	var eye := b.global_position - side * 6.4 + bow * 2.5
	roll("wind")
	for i in 150:
		match i:
			3, 60:
				bailer.keys.clear()
			12:
				b.axis["sheet:0"] = -0.9
			26:
				runner.walk = Vector2.ZERO
				runner.keys[KEY_CTRL] = true
				lookout.jump()
			35, 93:
				bailer.keys[KEY_CTRL] = true
				b.axis["sheet:0"] = 0.8
			56:
				runner.keys.clear()
				runner.walk = Vector2(0.0, 0.65)
			80:
				runner.walk = Vector2.ZERO
				b.axis["sheet:0"] = -1.0
			110:
				bailer.keys.clear()
				b.axis["sheet:0"] = 0.0
		bailer.yaw = 1.1 - 0.55 * cos(i * 0.11)
		face(runner, lookout.eye())
		runner.yaw += PI * smoothstep(46.0, 61.0, i)
		var pass_by := smoothstep(0.0, 100.0, i)
		eye += (side * (0.85 - pass_by) - bow * 0.4) / 60.0
		eye.y = lerpf(Sea.height(eye.x, eye.z) + 1.35, b.global_position.y + 2.8, smoothstep(75.0, 145.0, i))
		var aim := b.global_position + Vector3.UP * lerpf(2.45, 2.15, pass_by) + bow * lerpf(1.0, -0.8, pass_by)
		look_from(eye, aim, lerpf(66.0, 61.0, smoothstep(0.0, 45.0, i)))
		await get_tree().physics_frame
