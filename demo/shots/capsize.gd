extends Stage


func action() -> void:
	weather(17.0, 14.0)
	var at := open_water()
	var bow := Sea.wind(at).normalized().rotated(Vector3.UP, deg_to_rad(-20.0))
	var b := put_boat(DINGHY, at, bow, 8.5)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(30.0))
	b.angles.fill(-deg_to_rad(30.0))
	var helm := crew(b, b.places.tiller, -0.4)
	helm.stocky = true
	post(helm, b, "tiller")
	var bowman := crew(b, Vector2(-0.2, -1.1), -1.6)
	give(bowman, Items.BUCKET)
	bowman.keys[KEY_CTRL] = true
	bowman.mouse = true
	var mate := crew(b, b.places["starboard:1"], -1.1)
	post(mate, b, "starboard:1")
	mate.keys[KEY_W] = true
	me.to_boat(b, Player.ABOARD, Vector3(-0.08, b.deck.floor_y, 0.54))
	me.slide_vel = Vector2.ZERO
	me.yaw = -0.1
	me.pitch = 0.12
	me.paused = false
	press(KEY_F, true)
	me.body.visible = true
	course(b, bow.rotated(Vector3.UP, 2.2))
	await secs(0.1)
	for i in range(-6, 252):
		var t := i / 60.0
		if i == 0:
			roll("capsize")
		if i < 52:
			me.yaw = -0.15 - t
			me.pitch = 0.13 + 0.11 * sin(6.0 * t)
			helm.yaw = -0.45 - t * 0.8
			bowman.pitch = -0.45 + 0.5 * cos(9.0 * t)
			bowman.yaw = -1.6 + 0.6 * sin(5.0 * t)
		if i == 15:
			bowman.keys.clear()
		if i == 35:
			bowman.keys[KEY_CTRL] = true
		if i == 49:
			press(KEY_F, false)
			bowman.keys.clear()
			bowman.walk = Vector2(0.4, -0.2)
		if i == 65:
			bowman.walk = Vector2.ZERO
			b.release_station("starboard:1")
			mate.keys.clear()
		if i == 126:
			b.release_station("tiller")
			courses.erase(b)
		if i == 115:
			shake(0.021)
		var k := smoothstep(0.2, 2.5, t)
		var eye := b.global_position + Vector3(-3.0 - 0.75 * k, 1.15 + 0.55 * k, -1.7 - 2.35 * k)
		var focus := b.global_position + Vector3(-0.35 * k, 1.0 - 0.68 * k, -1.85 * smoothstep(1.0, 3.5, t))
		look_from(eye, focus, 50.0)
		await secs(1.0 / 60.0)
	cut()
	await secs(2.6)
	for i in range(-36, 156):
		if i == 0:
			roll("under")
		var t := i / 60.0
		var focus := me.feet() + Vector3(-0.08, 1.08, 0.46)
		focus.y = lerpf(focus.y, -2.9, 0.23)
		look_from(focus + Vector3(1.67 - t * 0.63, -0.55, -2.93 + t * 0.12), focus, 58.0)
		await secs(1.0 / 60.0)


# The host receives the boom hit. Show the same body animation its peers see.
func _process(dt: float) -> void:
	super(dt)
	if me and me.body.visible:
		me.body.animate(me, me.shown_pos, dt)
