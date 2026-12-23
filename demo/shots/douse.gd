extends Stage


func action() -> void:
	weather(3.4, 17.92)
	var b := put_boat(SCHOONER, open_water(), Vector3.FORWARD, 1.1, 0.0)
	b.hoists[1] = 0.53
	b.hoist_targets[1] = 0.53
	await secs(0.7)
	var left := crew(b, Vector2(0.82, 2.56))
	var far := crew(b, Vector2(-0.66, 2.15))
	var right := crew(b, Vector2(0.36, -1.52))
	var front := crew(b, Vector2(-0.72, -0.85))
	far.stocky = true
	right.stocky = true
	var brigade := [left, right, far, front]
	for a: Actor in brigade:
		give(a, Items.BUCKET)
		face(a, b.to_global(Vector3(0, 1.8, 1.24)))
	var panic := crew(b, Vector2(0.98, -0.69), PI)
	var scout := crew(b, Vector2(-0.61, 3.92))
	scout.keys[KEY_F] = true
	b.strike(1)
	await secs(1.0)
	panic.walk = Vector2.DOWN
	ride(b, Vector3(4.0, 1.84, -1.2), Vector3(0, 1.13, 0.96), 55.0)
	await secs(0.2)
	var throws: Array[int] = [1, 14, 28, 38, 52, 65, 80, 91, 105, 121]
	var count := 0
	var out := -1
	roll("douse")
	for i in 174:
		match i:
			31, 109:
				panic.walk = Vector2.UP
				panic.yaw = 0
			68:
				panic.walk = Vector2.DOWN
				panic.yaw = PI
			121:
				panic.walk = Vector2.ZERO
				panic.keys[KEY_F] = true
			126:
				panic.jump()
			130:
				left.jump()
			132:
				right.jump()
			136:
				front.jump()
		var sail := b.sail_fires[1]
		var hot := b.to_global(Vector3(-0.46, 2.15, 1.14) if sail > 0.0 and sail >= b.fire else Vector3(0, 0.22, 0.88))
		face(scout, hot if out == -1 else left.eye())
		if i >= 121:
			face(panic, b.to_global(Vector3(0, 2, 0.3)))
		for j in brigade.size():
			var a: Actor = brigade[j]
			if a.mouse:
				assert(a.bail_t > 0.78 and a.state == Player.ABOARD)
				# An offline actor's RPC identifies the host, so apply the game's bucket once per real pour.
				var hit := b.douse()
				assert(hit)
				if not b.ablaze():
					out = i
				a.mouse = false
			if count < throws.size() and i == throws[count] and count % 4 == j:
				a.mouse = true
				count += 1
			var pitch := a.pitch
			face(a, hot if out == -1 else scout.eye())
			if a.mouse:
				a.pitch += 0.27
			else:
				a.pitch = move_toward(pitch, a.pitch, 0.13)
			var phase := (i + 52 - throws[j]) % 52
			if i < 113 and phase >= 18 and phase <= 34:
				a.keys[KEY_CTRL] = true
			else:
				a.keys.clear()
		_offset = Vector3(4.0 - 0.3 * sin(i / 50.0), 1.84 + 0.49 * sin(i / 43.0), -1.2 + i / 45.0)
		_look.y = 1.13 - 0.36 * smoothstep(36, 102, i) + 0.24 * smoothstep(122, 146, i)
		if i == 143:
			assert(left.is_airborne() and panic.is_airborne() and right.is_airborne())
		await secs(1.0 / 60)
	assert(count == throws.size() and out == 122 and not b.ablaze())
