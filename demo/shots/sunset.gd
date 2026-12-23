extends Stage


func action() -> void:
	weather(11.4, 17.67)
	var at := open_water()
	var bow := Vector3(-0.2, 0.0, -0.98)
	var b := put_boat(KETCH, at, bow, 11.7)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(33.0))
	b.sides[2] = -1
	course(b, bow)
	post(crew(b, b.places.tiller), b, "tiller")
	var lookout := crew(b, Vector2(0.04, -1.75))
	face(lookout, at + bow * 40.0 + Vector3.UP * 19.0)
	lookout.keys[KEY_F] = true
	post(crew(b, b.places["sheet:0"]), b, "sheet:0")
	b.axis["sheet:0"] = -0.27
	var mate := crew(b, Vector2(0.55, 1.95))
	mate.stocky = true
	await secs(0.3)
	mate.walk = Vector2(0.0, -0.93)
	await secs(0.15)
	var eye := b.global_position + Vector3(16.0, 1.8, -9.2)
	roll("sunset")
	for i in 150:
		match i:
			12:
				b.axis["sheet:0"] = 0.6
			44:
				mate.keys[KEY_CTRL] = true
			58:
				mate.walk = Vector2.ZERO
				b.axis["sheet:0"] = -0.42
			70:
				mate.keys.clear()
			90:
				b.axis["sheet:0"] = 0.0
		face(mate, lookout.eye())
		lookout.pitch = 0.4 + 0.11 * sin(i * 0.06)
		eye += Vector3(-1.5, 0.0, 3.5 - 5.0 * smoothstep(90.0, 125.0, i)) / 60.0
		eye.y = 1.8 + Sea.height(eye.x, eye.z) * 0.4
		var aim := b.global_position + Vector3(0.0, 2.8, lerpf(-3.7, 3.2, smoothstep(0.0, 110.0, i)))
		look_from(eye, aim, 33.0)
		await get_tree().physics_frame
