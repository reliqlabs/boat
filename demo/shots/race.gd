extends Stage


func racer(which: int, at: Vector3, bow: Vector3, speed: float) -> Boat:
	var b := put_boat(which, at, bow, speed)
	var helm := crew(b, b.places.tiller)
	post(helm, b, "tiller")
	var trimmer := crew(b, b.places["sheet:0"], -0.7)
	trimmer.stocky = which == KETCH
	post(trimmer, b, "sheet:0")
	trimmer.keys[KEY_W] = true
	course(b, bow)
	return b


func action() -> void:
	weather(10.0, 14.3)
	var bow := downwind().rotated(Vector3.UP, deg_to_rad(91))
	var side := bow.cross(Vector3.UP)
	var start := open_water() + side * 14.0 - bow * 2.0
	var left := racer(DINGHY, start - side * 3.4 - bow * 1.6, bow, 3.75)
	var middle := racer(DINGHY_2, start, bow, 3.0)
	var right := racer(KETCH, start + side * 2.05 - bow * 4.5, bow, 7.6)
	var runner := crew(middle, Vector2(-0.28, -0.35), 1.5)
	var spotter := crew(right, Vector2(-0.72, 1.65), 1.2)
	spotter.stocky = true
	var lookout := crew(left, Vector2(-0.3, -0.2), -1.2)
	spotter.keys[KEY_F] = true
	lookout.keys[KEY_F] = true
	runner.keys[KEY_CTRL] = true
	await secs(0.4)
	spotter.walk = Vector2(-0.1, -0.75)
	lookout.walk = Vector2(0.45, 0.0)
	runner.walk = Vector2(0.16, 0.5)
	await secs(0.2)
	roll("race_wide")
	for i in 296:
		face(spotter, middle.to_global(Vector3(0, 1.2, 1.45)))
		face(lookout, right.to_global(Vector3(0, 1.1, 2.5)))
		face(runner, right.to_global(Vector3(-0.7, 2.5, -0.3)) if i >= 180 else left.to_global(Vector3(0, 1.1, 1.45)))
		match i:
			10:
				lookout.walk = Vector2.ZERO
				spotter.walk = Vector2.ZERO
			29:
				runner.walk = Vector2.ZERO
				runner.keys = {KEY_F: true}
				lookout.keys = {KEY_CTRL: true}
				lookout.walk = Vector2(-0.6, 0.2)
			47:
				spotter.keys.clear()
				spotter.jump()
			63:
				lookout.walk = Vector2(-0.53, 0.0)
				lookout.keys = {KEY_F: true}
			88:
				lookout.walk = Vector2.ZERO
			94:
				spotter.keys[KEY_CTRL] = true
				spotter.walk = Vector2(0.4, 0.75)
				runner.keys.clear()
				runner.jump()
			139:
				spotter.walk = Vector2.ZERO
				spotter.keys = {KEY_F: true}
				runner.keys[KEY_CTRL] = true
				lookout.keys[KEY_CTRL] = true
			159:
				spotter.keys = {KEY_CTRL: true}
				spotter.walk = Vector2(1.0, 0.0)
				trimmed[right] = false
				right.trims.fill(deg_to_rad(34.0))
				course(right, bow - side * 0.15)
			180:
				runner.walk = Vector2(-0.05, -0.2)
			186:
				runner.keys = {KEY_F: true}
			193:
				roll("race_aboard")
				ride(right, Vector3(-0.55, 1.55, 3.57), Vector3(-3.4, 1.7, 1.1), 88.0, 0.9, 22.0)
			200:
				runner.walk = Vector2.ZERO
			217:
				spotter.walk = Vector2.ZERO
			221:
				runner.keys[KEY_CTRL] = true
				runner.walk = Vector2(0.72, 0.15)
			242:
				runner.walk = Vector2.ZERO
				runner.keys.erase(KEY_CTRL)
		if i < 193:
			var pass_by := smoothstep(55.0, 117.0, i)
			var from := middle.global_position - side * (6.2 - 0.028 * i) - bow * (6.9 + 0.007 * i)
			from.y = Sea.height(from.x, from.z) + 1.5 - pass_by * 0.77
			var target := middle.global_position + side * (0.6 - 1.7 * pass_by) + Vector3.UP * 2.1
			target.y = lerpf(target.y, right.global_position.y + 3.0, 0.42)
			look_from(from, target, 60.5 + pass_by * 10.0)
		else:
			_look = (middle.global_position - right.global_position).rotated(Vector3.UP, -right.global_rotation.y)
			_look.y += 1.85 + 0.18 * smoothstep(218.0, 258.0, i)
		await get_tree().physics_frame
