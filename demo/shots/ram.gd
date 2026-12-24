extends Stage

const HIT := 50  # on the beat


func action() -> void:
	weather(7.5, 14.6)
	var at := open_water()
	var bow := downwind().rotated(Vector3.UP, deg_to_rad(80.0))
	var side := bow.cross(Vector3.UP)
	var big := put_boat(SCHOONER, at - bow * 13.8, bow, 9.5)
	post(crew(big, big.places.tiller), big, "tiller")
	course(big, bow)
	var lookout := crew(big, Vector2(0.2, -3.9))
	var small := put_boat(DINGHY, at, side, 0.0, 0.0)
	var angler := crew(small, Vector2(0.2, -0.75), PI / 2.0)
	give(angler, Items.ROD)
	face(angler, at + bow * 12.0 - side * 3.0)
	angler.mouse = true
	var mate := crew(small, Vector2(0.15, 0.75), PI / 2.0)
	mate.stocky = true
	face(mate, at + bow * 14.0 - side * 1.0)
	look_from(at + bow * 6.0 + Vector3.UP * 2.0, at)
	await secs(0.25)
	angler.mouse = false
	await secs(0.25)
	var hit := -1
	for i in range(0, 175):
		if i == 0:
			roll("ram")
		if hit < 0:
			face(lookout, mate.eye())
		if i == 12:
			lookout.keys[KEY_F] = true
		if i > 26 and hit < 0:
			face(mate, lookout.eye())
		if hit < 0 and Array(small.gaps).max() > 0.0:
			hit = i
			shake(0.05)
		if i < 34:
			var eye := small.global_position + bow * (5.6 - 0.018 * i) - side * 2.2
			eye.y = Sea.height(eye.x, eye.z) + 1.5
			look_from(eye, small.global_position - bow + Vector3.UP * (2.1 - 0.02 * i), 64.0)
		else:
			# Round to the side that takes the blow.
			var after := smoothstep(60.0, 150.0, i)
			var eye := small.global_position - bow * (2.3 + 1.2 * after) - side * (4.6 + 0.8 * after)
			eye.y = Sea.height(eye.x, eye.z) + 1.35 + 1.5 * after
			look_from(eye, small.global_position - bow * 0.7 - side * 0.2 + Vector3.UP * (0.75 - 0.4 * after), 62.0)
		await get_tree().physics_frame
	assert(hit == HIT and Array(small.gaps).max() > 0.1)
