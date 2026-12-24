extends Stage

const IMPACT := 150


func action() -> void:
	weather(4.7, 17.55)
	var at := open_water()
	var bow := Vector3(-0.86, 0.0, 0.51).normalized()
	var b := put_boat(DINGHY, at, bow, 2.4)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(45.0))
	b.angles.fill(deg_to_rad(45.0))
	b.sides[1] = 1
	var skipper := crew(b, b.places.tiller)
	post(skipper, b, "tiller")
	course(b, bow)
	var lookout := crew(b, Vector2(-0.1, -1.12))
	face(lookout, at + Vector3(-25, 9, 25))
	lookout.keys[KEY_F] = true
	await secs(0.45)
	var mate := crew(b, Vector2(0.08, 0.28), 0.75)
	mate.stocky = true
	give(mate, Items.LANTERN)
	await secs(0.35)
	var whale := Whale.instance
	var across := 0.26
	var strike := at + Vector3(-7.52, 0.0, 3.9)
	var start := strike - Whale.ahead(across) * Whale.ALONG * Whale.AIR
	start.y = Sea.height(start.x, start.z)
	whale.breach(start, across)
	look_from(at + Vector3(8, 1.8, 8), b.global_position)
	await secs(Whale.BOIL + Whale.AIR - IMPACT / 60.0)
	var target := whale.pose(Whale.AIR).origin
	var opening := b.global_position + Vector3(11.0, 1.4, 5.4)
	roll("finale")
	for i in 270:
		var reveal := smoothstep(6.0, 68.0, i)
		var follow := smoothstep(140.0, 197.0, i)
		if i == 21:
			mate.keys[KEY_F] = true
		if i >= 21 and mate.state == Player.ABOARD:
			face(mate, start if whale.t < 0.35 else whale.global_position)
		if i == IMPACT:
			assert(is_equal_approx(whale.t, Whale.AIR))
			assert(whale.flung.size() >= 2 and whale.global_position.distance_to(b.global_position) < 2.0)
			shake(0.045)
		if i == 168:
			b.release_station("tiller")
		var aim := b.global_position + Vector3.BACK * 1.95
		aim = aim.lerp(target + Vector3.BACK * lerpf(2.9, 0.7, smoothstep(90, 155, i)), reveal).lerp(b.global_position, follow)
		aim.y = lerpf(2.15 + reveal * 1.0, 0.65 + b.global_position.y * 0.65, follow)
		var eye := opening + Vector3(-0.015, 0.0, -0.02) * i
		var circle := smoothstep(148.0, 229.0, i)
		eye = aim + (eye - aim).rotated(Vector3.UP, -2.56 * circle) * (1.0 - 0.52 * circle)
		eye.y = 1.4 + 4.4 * sin(PI * circle) + 0.9 * circle
		look_from(eye, aim, 31.0 + reveal * 10.0 + sin(PI * circle) * 7.0)
		if i == 249:
			assert(b.global_basis.y.y < -0.5)
		await get_tree().physics_frame
	assert(b.global_basis.y.y < -0.5)
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
