extends Stage


func action() -> void:
	weather(13.0, 15.82)
	var angle := deg_to_rad(356.0)
	var isl: Dictionary = World.instance.islands[1]
	var edge: Vector2 = isl.pos + Vector2.from_angle(angle) * World.instance.shore_radius(isl, angle)
	var dir := -Vector3(cos(angle), 0, sin(angle))
	var along := Vector3.UP.cross(dir)
	# The first sand step lies three metres outside the nominal shoreline here.
	var hit := Vector3(edge.x, 0, edge.y) - dir * 3.0
	var b := put_boat(PRAM, hit - dir * 4.91, dir, 8.8)
	# Start on the upswing of the breaker. Keep the two impact detectors in sync.
	b.linear_velocity += Vector3.UP * 1.88
	b.way = b.linear_velocity
	b.was = b.linear_velocity
	var side := signf(Sea.wind(b.global_position).dot(b.global_basis.x))
	b.angles.fill(side * deg_to_rad(72))
	b.aw_angle = side * deg_to_rad(125)
	var mate := crew(b, Vector2(-0.21, 0.04))
	mate.stocky = true
	var lookout := crew(b, Vector2(0.21, 0.04))
	lookout.keys[KEY_F] = true
	var skipper := crew(b, Vector2(0.0, -0.41))

	var trace := DisplayServer.get_name() == "headless"
	for k in 189:
		var frame := k - 3
		if frame == 0:
			roll("island")
		var t := frame / 60.0
		var pan := smoothstep(-0.25, 1.10, t)
		var push := smoothstep(1.05, 2.85, t)
		var from := hit - along * (3.45 + 2.30 * pan - 2.15 * push) - dir * (8.1 - 5.2 * pan - 7.05 * push)
		from.y = 1.61 + 0.48 * pan - 0.69 * push
		var to := hit + dir * (-3.98 + 5.53 * pan + 3.9 * push) + Vector3.UP * (1.28 - 0.59 * pan)
		# Up with the survivors as they stand.
		to.y += 0.62 * smoothstep(2.0, 2.7, t)
		look_from(from, to, 42.0 - 3.0 * pan + 4.0 * push + 8.0 * smoothstep(2.0, 2.7, t))
		if frame == 23:
			shake(0.05)
		if k < 25:
			face(lookout, hit + Vector3.UP * 1.55 - along * 1.2)
			face(mate, b.to_global(Vector3(-1.4, 0.9, 0.6)).lerp(skipper.eye(), k / 24.0))
			face(skipper, hit + Vector3.UP * 0.35)
		if trace and (frame % 3 == 0 or frame in [22, 23, 76, 77]):
			var rate := -(b.global_basis.inverse() * b.angular_velocity).x
			var pitch := rad_to_deg(atan2(b.global_basis.z.y, b.global_basis.y.y))
			print("frame %d speed %.2f y %.2f pitch %.1f rate %.2f limp %d stocky rise %.2f" % [
				frame, b.linear_velocity.dot(dir), b.global_position.y, pitch, rate,
				int(lookout.limp) + int(mate.limp) + int(skipper.limp), mate.rising])
		await get_tree().physics_frame
