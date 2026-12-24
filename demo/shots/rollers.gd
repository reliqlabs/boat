extends Stage


func action() -> void:
	Weather.instance.set_physics_process(false)
	weather(0.0, 13.0)
	Sea.storm_override = 1.0
	var down := downwind()
	var flank := down.cross(Vector3.UP)
	# Here the short chop breaks along the same line as the storm swell.
	var peak := Vector3(-329.7, 0, -114.1)
	var bow := -down.rotated(Vector3.UP, deg_to_rad(15))
	var b := put_boat(DINGHY, peak + down * 5.0, bow, 4.5, 0.52)
	b.angles.fill(Rig.flag_angle(b.global_basis.inverse() * (Sea.wind(b.position) - b.linear_velocity)))
	course(b, bow)
	post(crew(b, b.places.tiller), b, "tiller")
	var mate := crew(b, b.places["sheet:0"])
	mate.stocky = true
	post(mate, b, "sheet:0")
	var watcher := crew(b, Vector2(-0.12, -1.03))
	watcher.keys[KEY_F] = true
	await secs(0.38)
	for i in range(182):
		if i == 14: roll("rollers")
		if i == 49: watcher.walk = Vector2(0.13, -0.26)
		if i == 72:
			watcher.keys[KEY_CTRL] = true
			watcher.walk = Vector2(0.08, -0.6)
		if i == 96:
			var at := Vector2(b.position.x, b.position.z)
			assert(Sea.swell(at).y > 0.95 and b.rotation.x > deg_to_rad(20.0))
		if i == 119:
			watcher.keys.clear()
			watcher.walk = Vector2.ZERO
		face(watcher, b.position - down * 7.0 + Vector3.UP * 3.0)
		var rise := smoothstep(40, 107, i)
		var eye := b.position + flank * (6.85 - 0.012 * i) + down * (2.4 - 1.2 * rise)
		eye.y = Sea.height(eye.x, eye.z) + 0.89 + 2.62 * rise - 2.62 * smoothstep(114, 160, i)
		var aim := b.position - down * (1.97 - 2.7 * smoothstep(35, 127, i)) + Vector3.UP * 1.1
		look_from(eye, aim, 49.0)
		if i >= 14: assert(not Sea.covers(cam.global_position) and watcher.state == Player.ABOARD)
		await get_tree().physics_frame
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
