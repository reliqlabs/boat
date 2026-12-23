extends Stage


func action() -> void:
	weather(6.0, 17.76 - 30.0 * 24.0 / DayCycle.DAY)
	var b := put_boat(SCHOONER, open_water(), Vector3.FORWARD, 1.6)
	var skipper := crew(b, Vector2.ZERO)
	post(skipper, b, "tiller")
	course(b, Vector3.FORWARD)
	b.ignite(Vector3(0, b.deck.floor_y, 2.8))
	await secs(29.6)
	# The sails have only just caught, or there would be nothing left of them to see.
	b.sail_burnt.fill(0.12)
	b.sail_fires.fill(0.75)
	var jumper := crew(b, Vector2(0.25, 2.65), -PI / 2)
	var diver := crew(b, Vector2(0.32, -1.14), PI)
	var runner := crew(b, Vector2(0.35, -3.1), PI)
	diver.keys[KEY_CTRL] = true
	diver.walk = Vector2.RIGHT
	face(diver, jumper.eye())
	diver.keys[KEY_F] = true
	me.to_boat(b, Player.ABOARD, Vector3(0.71, b.deck.floor_y, -1.74))
	me.slide_vel = Vector2.ZERO
	me.body.visible = true
	me.paused = false
	give(me, Items.BUCKET)
	face(me, b.to_global(Vector3(0.7, b.deck.floor_y, -2.84)))
	runner.walk = Vector2(-0.22, 1.0)
	await secs(0.2)
	jumper.walk = Vector2.RIGHT
	press(KEY_CTRL, true)
	look_from(b.global_position + Vector3(6.1, 1.9, 4.6), b.global_position + Vector3(0.82, 1.3, 1.5), 52)
	await secs(0.2)
	roll("burn_close")
	for i in 204:
		match i:
			4: jumper.jump()
			14:
				diver.walk = Vector2.DOWN
				diver.keys.clear()
				press(KEY_CTRL, false)
			42: click(true)
			48:
				click(false)
				press(KEY_CTRL, true)
			60:
				diver.yaw = -PI / 2
				diver.walk = Vector2.RIGHT
			70: diver.jump()
			83: press(KEY_CTRL, false)
			90: runner.jump()
			108: click(true)
			114: click(false)
		face(skipper, runner.eye())
		face(me, b.to_global(Vector3(0.71 + 0.8 * sin(i / 11.0), b.deck.floor_y, -2.84)))
		me.body.animate(me, me.pos, 1.0 / 60)
		var t := i / 150.0
		var from := b.global_position + Vector3(6.1 - t * 1.3, 1.9 - t * 0.65, 4.6 - t * 8.4)
		look_from(from, b.global_position + Vector3(0.82, 1.3, 1.5 - t * 2.35), 52)
		await secs(1.0 / 60)
	cut()
	assert(b.bailed_at.has(me.peer) and b.fire > 0.0)
	assert(jumper.state == Player.WORLD and diver.state == Player.WORLD)

	# Start a fresh fire clear of the first take's smoke.
	weather(7.5, 17.76 - 15.5 * 24.0 / DayCycle.DAY)
	b = put_boat(SCHOONER, open_water() + Vector3.BACK * 255, Vector3.FORWARD, 3.4)
	post(skipper, b, "tiller")
	b.ignite(Vector3(0, b.deck.floor_y, 2.8))
	await secs(15.4)
	var eye := b.global_position + Vector3(35.0, 3.1, -21.0)
	var aim := b.global_position + Vector3(0.0, 17.0, 1.0)
	look_from(eye, aim, 63.0)
	await secs(0.1)
	assert(b.fire > 0.75)
	roll("burn_wide")
	for i in 150:
		face(skipper, me.eye())
		face(me, b.to_global(b.fire_at))
		me.body.animate(me, me.pos, 1.0 / 60)
		look_from(eye + Vector3.BACK * i / 30.0, aim, 63.0)
		await secs(1.0 / 60)
