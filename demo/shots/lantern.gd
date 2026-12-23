extends Stage


func action() -> void:
	weather(4.0, 17.76)
	var sea := open_water()
	var turn := Basis(Vector3.UP, 0.65)
	var bow := turn * Vector3.FORWARD
	var us := put_boat(SCHOONER, sea, bow, 2.8)
	var them := put_boat(DINGHY, sea + turn * Vector3(-7.7, 0, 1.7), bow, 2.5)
	var helm := crew(them, Vector2.ZERO)
	post(helm, them, "tiller")
	post(crew(us, Vector2.ZERO), us, "tiller")
	course(them, bow)
	course(us, bow)
	var pirate := crew(them, Vector2(0.1, 0.33), -PI / 2)
	pirate.keys[KEY_CTRL] = true
	var id := give(pirate, Items.LANTERN)
	var mate := crew(us, Vector2(-0.18, 1.35), PI / 2)
	mate.stocky = true
	var aft := crew(us, Vector2(-0.22, 3.58), PI / 2)
	mate.keys[KEY_CTRL] = true
	aft.keys[KEY_CTRL] = true
	var spot := Vector3(-0.8, us.deck.floor_y, 2.15)
	var seat := Vector3(1.38, us.deck.floor_y, 2.42)
	await secs(0.8)
	mate.keys.erase(KEY_CTRL)
	mate.keys[KEY_F] = true
	face(pirate, us.to_global(spot))
	pirate.yaw -= 0.6
	pirate.keys.clear()
	pirate.walk = Vector2(0.35, 0.0)
	look_from(us.to_global(seat) + Vector3.UP * 1.6, pirate.feet() + Vector3.UP * 1.05, 19.0)
	await secs(0.05)
	roll("lantern")
	for i in 204:
		match i:
			18:
				pirate.walk = Vector2.ZERO
				aim_throw(pirate, us, spot)
				pirate.pitch = 0.875
				throw(pirate)
				pirate.keys[KEY_F] = true
			42: aft.keys.clear()
			69: mate.keys[KEY_CTRL] = true
			92: aft.keys[KEY_CTRL] = true
			110:
				mate.keys.clear()
				mate.walk = Vector2.UP
			126:
				aft.keys.clear()
				aft.jump()
		var eye := us.to_global(seat) + Vector3.UP * 1.6
		var at := pirate.feet() + Vector3.UP * 1.05
		if i >= 18 and Items.instance.all.has(id):
			var lamp: Dictionary = Items.instance.all[id]
			at = at.lerp(lamp.pos + lamp.vel / 60 + Vector3.UP * 0.12, smoothstep(17, 32, i))
		elif i >= 18:
			at = us.to_global(us.fire_at + Vector3.UP * (0.18 + 0.54 * smoothstep(100, 150, i)))
			if us.fire == 0.15:
				print("smash ", i)
				assert(i >= 96 and i <= 105)
				shake(0.05)
		face(helm, at)
		if i < 18:
			pirate.yaw += 0.6 / 18.0
		elif i > 18:
			face(pirate, at)
		face(mate, at)
		face(aft, at)
		look_from(eye, at, 19.0 + 28.0 * smoothstep(40, 95, i) + 12.0 * smoothstep(97, 126, i))
		await secs(1.0 / 60)
	assert(us.fire > 0.0)
