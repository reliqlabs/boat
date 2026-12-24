extends Stage

const LEAD := 57


func action() -> void:
	weather(8.0, 10.0)
	var sea := open_water()
	var bow := Sea.wind(sea).normalized().rotated(Vector3.UP, deg_to_rad(-10.0))
	var boat := put_boat(DINGHY, sea, bow, 4.0)
	trimmed[boat] = false
	boat.trims.fill(deg_to_rad(48.0))
	boat.angles.fill(-deg_to_rad(48.0))
	var helm := crew(boat, boat.places.tiller, -0.3)
	helm.stocky = true
	post(helm, boat, "tiller")
	var pirate := crew(boat, Vector2(0.45, 0.8), -0.45)
	pirate.keys[KEY_F] = true
	var lookout := crew(boat, Vector2(-0.35, 0.02), 2.6)
	var bowman := crew(boat, Vector2(0.18, -0.42), -2.6)
	course(boat, bow.rotated(Vector3.UP, 0.86))
	var hit := -1
	var splash := -1
	for i in range(-LEAD, 168):
		if i == 0:
			roll("boom")
		if hit < 0:
			helm.yaw = -0.23 - 0.16 * sin(i * 0.06)
			pirate.pitch = 0.31 + 0.09 * sin(0.08 * i)
			pirate.yaw = -0.12 - 0.46 * smoothstep(16, 52, i)
			face(lookout, boat.to_global(Vector3(-1.7, 1.0, 0.4)))
			face(bowman, pirate.eye())
		if i == 6:
			lookout.keys[KEY_CTRL] = true
		if i == 16:
			bowman.keys[KEY_CTRL] = true
		if i == 65:
			bowman.keys.clear()
			lookout.keys.clear()
			lookout.walk = Vector2(0.36, 0.38)
		if i == 79:
			lookout.jump()
		if i == 91:
			lookout.walk = Vector2.ZERO
			lookout.keys[KEY_F] = true
		if hit >= 0:
			face(lookout, pirate.feet())
			face(bowman, pirate.feet())
			helm.yaw = -0.25 - 0.6 * sin(PI * smoothstep(50, 147, i))
		var out := smoothstep(46, 94, i)
		var pan := smoothstep(10, 56, i)
		var chase := smoothstep(94, 157, i)
		var aft := Basis(Vector3.UP, boat.global_rotation.y)
		var focus := boat.global_position + aft * Vector3(0.3, 0.97, 0.55)
		var target := pirate.feet() + Vector3.UP * 1.23
		focus = focus.lerp(target, out * (0.61 + chase * 0.2))
		var angle := lerpf(1.51, 0.06, pan) + out * 0.19 + chase * 0.53
		var offset := Vector3(sin(angle), 0.10 + pan * 0.42 - out * 0.22 - chase * 0.1, cos(angle))
		var eye := focus + aft * offset * (3.1 + 2.15 * out - chase * 0.95)
		look_from(eye, focus, 48.0 + 9 * out)
		await get_tree().physics_frame
		if hit < 0 and boat.knocked_at.has(pirate.peer):
			hit = i
			print("Boom hit at frame ", hit)
			assert(hit == 50 and pirate.limp)
			shake(0.014)
			pirate.keys.clear()
		if pirate.in_water and splash < 0:
			splash = i
			print("In water at frame ", splash)
	assert(hit == 50 and pirate.in_water and splash < 150)
	assert(boat.knocked_at.size() == 1 and helm.is_on_boat() and lookout.is_on_boat() and bowman.is_on_boat())
	assert(boat.downed.count(1) == 0 and boat.parted.count(0) == boat.parted.size())
	assert(boat.gaps.count(0.0) == boat.gaps.size())
