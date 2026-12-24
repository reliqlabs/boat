extends Stage


func action() -> void:
	weather(13.0, 15.84)
	var angle := deg_to_rad(356.0)
	var isl: Dictionary = World.instance.islands[1]
	var edge: Vector2 = isl.pos + Vector2.from_angle(angle) * World.shore_radius(isl.r, isl.noise, angle)
	var dir := -Vector3(cos(angle), 0, sin(angle))
	var along := Vector3.UP.cross(dir)
	# Catch the first dry sand step as the wave recedes.
	var hit := Vector3(edge.x, 0, edge.y) + dir
	var b := put_boat(PRAM, hit - dir * 4.86, dir, 8.8, Boat.REEF)
	b.linear_velocity += Vector3.UP * 2.45
	b.way = b.linear_velocity
	b.was = b.linear_velocity
	var side := signf(Sea.wind(b.global_position).dot(b.global_basis.x))
	b.angles.fill(side * deg_to_rad(72))
	b.aw_angle = side * deg_to_rad(125)
	var mate := crew(b, Vector2(-0.16, 0.22))
	mate.stocky = true
	var lookout := crew(b, Vector2(0.33, 0.04))
	lookout.keys[KEY_F] = true
	var skipper := crew(b, Vector2(-0.17, -0.55))

	for k in 189:
		var frame := k - 3
		if frame == 0:
			roll("island")
		var t := frame / 60.0
		var pan := smoothstep(-0.25, 0.83, t)
		var push := smoothstep(0.5, 1.55, t)
		var from := hit + along * (4.0 - 0.55 * pan + 0.55 * push) + dir * (-7.8 + 6.1 * pan + 3.25 * push)
		from.y = 1.6 - 0.7 * pan + 1.35 * push
		var to := hit + dir * (-5.55 + 6.05 * pan + 4.1 * push) + Vector3.UP * (1.44 - 0.65 * pan + 0.37 * push)
		# Up with the survivors as they stand.
		to.y += 0.62 * smoothstep(2.0, 2.7, t)
		look_from(from, to, 43.0 + 6.0 * pan - 13.0 * push + 5.0 * smoothstep(2.0, 2.7, t))
		if k < 25:
			face(lookout, hit + Vector3.UP * 1.55 - along * 1.2)
			face(mate, b.to_global(Vector3(-1.4, 0.9, 0.6)).lerp(skipper.eye(), k / 24.0))
			face(skipper, hit + Vector3.UP * 0.35)
		if frame == 22:
			assert(b.gaps.count(0.0) == b.gaps.size() and b.linear_velocity.dot(dir) > 8.0)
		if frame == 23:
			assert(b.gaps[0] > 0.0 and b.linear_velocity.dot(dir) < 1.0)
			shake(0.05)
		if frame == 24:
			assert(mate.limp and skipper.limp and lookout.limp)
		await get_tree().physics_frame
	for sailor in [mate, skipper, lookout]:
		assert(sailor.state == Player.WORLD and (sailor.feet() - hit).dot(dir) > 3.0 and sailor.feet().y >= 0.5)
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
