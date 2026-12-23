extends Stage


func action() -> void:
	weather(2.65, 4.98)
	var at := open_water() + Vector3(1000, 0, 220)
	var near := put_boat(DINGHY, at + Vector3(1.0, 0.0, 4.25), Vector3.FORWARD, 0.42, 0.7)
	var far := put_boat(KETCH, at + Vector3(-1.5, 0.0, -3.65), Vector3.BACK, 0.4, 0.52)
	trimmed.clear()
	near.trims.fill(deg_to_rad(33.0))
	far.trims.fill(deg_to_rad(34.0))
	near.sides[1] = -1
	far.sides[2] = 1
	var angler := crew(near, Vector2(0.17, -1.19), -0.84)
	give(angler, Items.ROD)
	angler.mouse = true
	var bearer := crew(near, Vector2(0.05, 1.18), -0.15)
	bearer.keys[KEY_CTRL] = true
	give(bearer, Items.LANTERN)
	var lookout := crew(far, Vector2(-0.25, -1.82))
	face(lookout, angler.eye())
	lookout.keys[KEY_F] = true
	var trimmer := crew(far, far.places["sheet:0"])
	trimmer.stocky = true
	post(trimmer, far, "sheet:0")
	far.axis["sheet:0"] = 0.35
	post(crew(far, far.places.tiller), far, "tiller")
	course(far, Vector3.BACK)
	look_from(at + Vector3(12, 1, 1), at)
	await secs(0.22)
	angler.mouse = false
	await secs(0.18)
	roll("night")
	for i in 150:
		var t := i / 150.0
		face(lookout, angler.eye())
		bearer.yaw = -0.2 + 0.48 * sin(t * TAU)
		if i == 22:
			assert(angler.fishing.state == Fishing.WAITING)
		if i == 18:
			bearer.keys.clear()
			bearer.walk = Vector2(0, -0.65)
		if i == 36:
			bearer.walk = Vector2.ZERO
		angler.pitch = lerpf(0.3, -0.2, smoothstep(0.0, 0.3, t))
		if i == 54:
			lookout.keys[KEY_CTRL] = true
			far.axis["sheet:0"] = -0.28
		if i == 107:
			lookout.keys.erase(KEY_CTRL)
			far.axis["sheet:0"] = 0.0
		var eye := at + Vector3(12.55 - t * 1.4, 1.35 - t * 0.5, -1.85 + t * 1.65)
		look_from(eye, at + Vector3(0, 1.8, -0.15), 38.0)
		if i == 0:
			assert(angler.fishing.state == Fishing.CASTING)
		if i == 126:
			assert(angler.fishing.state == Fishing.WAITING and angler.bobber.is_finite())
			assert(near.crew(bearer.peer) and Items.instance.held_kind(bearer.peer) == Items.LANTERN)
			assert(far.crew(lookout.peer) and lookout.pointing)
		await get_tree().physics_frame
