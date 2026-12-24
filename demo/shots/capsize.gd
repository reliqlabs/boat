extends Stage


func action() -> void:
	await underwater()
	cut()
	weather(0.0, 10.0)
	Sea.storm_override = 1.0
	var surge := downwind()
	var across := surge.cross(Vector3.UP)
	# Start 16 m ahead of the breaking stretch of the 10:00 swell.
	var at := surge * 7.91 - across * 18.0
	var bow := Sea.wind(at).normalized().rotated(Vector3.UP, deg_to_rad(-12.0))
	var b := put_boat(DINGHY_2, at, bow, 8.5, 0.9)
	trimmed[b] = false
	b.trims.fill(deg_to_rad(30.0))
	b.angles.fill(-deg_to_rad(30.0))
	var helm := crew(b, b.places.tiller, -0.2)
	helm.stocky = true
	post(helm, b, "tiller")
	var lookout := crew(b, Vector2(-0.2, -1.1), 1.4)
	lookout.keys[KEY_CTRL] = true
	var mate := crew(b, b.places["starboard:1"], 0.4)
	post(mate, b, "starboard:1")
	mate.keys[KEY_W] = true
	var skipper := crew(b, Vector2(-0.08, 0.54), -0.3)
	skipper.keys[KEY_F] = true
	course(b, bow.rotated(Vector3.UP, 2.2))
	for i in range(-12, 252):
		if i == 0:
			roll("capsize")
		if i == 38:
			lookout.keys.clear()
			lookout.keys[KEY_F] = true
		if i < 95:
			face(lookout, b.global_position - surge * 4.0 + Vector3.UP * 3.0)
			helm.yaw = -0.5 + sin(i * 0.08) * 0.3
			skipper.pitch = 0.1 + 0.22 * sin(i * 0.09)
		if i == 65:
			b.release_station("starboard:1")
			mate.keys.clear()
		if i == 120:
			b.release_station("tiller")
			courses.erase(b)
		var here := b.global_position
		if i == 40:
			assert(b.global_basis.y.y > 0.90 and skipper.is_on_boat())
		if i == 110:
			assert(Sea.current(here).length() > 4.0 and skipper.limp)
			assert(bow.angle_to(-b.global_basis.z) > deg_to_rad(45))
		if i == 130 or i == 230:
			print("Roll at frame %d: %.1f degrees" % [i, rad_to_deg(atan2(-b.global_basis.x.y, b.global_basis.y.y))])
			assert(b.global_basis.y.y < 0.0)
		if i == 230:
			assert(helm.in_water and mate.in_water and lookout.in_water and skipper.in_water)
		var k := smoothstep(44, 132, i)
		var chase := smoothstep(133, 235, i)
		var leap := smoothstep(48, 86, i) * (1.0 - smoothstep(90, 130, i))
		var eye := here + surge * (3.2 - 4.8 * k - 1.1 * chase) + across * (3.8 + 1.9 * k - 1.6 * chase)
		eye.y = maxf(here.y + 1.65 + 2.5 * k + 1.6 * leap - 2.05 * chase, Sea.height(eye.x, eye.z) + 1.4)
		var focus := here + Vector3.UP * (1.2 - 0.95 * k + 0.45 * leap) + surge * (0.65 * k - 2.95 * chase)
		look_from(eye, focus, 53.0)
		await get_tree().physics_frame


func underwater() -> void:
	weather(17.0, 14.0)
	var at := open_water()
	# Sea life gathers where the camera first goes under.
	look_from(at + Vector3(0, 6, 1), at)
	var bow := Sea.wind(at).normalized().rotated(Vector3.UP, deg_to_rad(-20.0))
	var b := put_boat(DINGHY, at, bow, 8.5, 0.5)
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
		await get_tree().physics_frame
	await secs(2.6)
	for i in range(-36, 156):
		if i == 0:
			assert(me.in_water and Sea.covers(cam.global_position))
			roll("under")
		var t := i / 60.0
		var focus := me.feet() + Vector3(0.15, 1.34, 0.46)
		focus.y = lerpf(focus.y, -2.9, 0.09)
		look_from(focus + Vector3(-0.35 - t * 0.52, -0.55, -3.45 + t * 0.12), focus, 60.0)
		await secs(1.0 / 60.0)
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
	assert(b.gaps.count(0.0) == b.gaps.size())


# The host receives the boom hit. Show the same body animation its peers see.
func _process(dt: float) -> void:
	super(dt)
	if me and me.body.visible and not me.limp and not me.body.doll:
		me.body.animate(me, me.shown_pos, dt)
