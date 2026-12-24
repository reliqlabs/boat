extends Stage


func action() -> void:
	Weather.instance.set_physics_process(false)
	weather(0.0, 13.0)
	Sea.storm_override = 1.0
	var bow := -downwind().rotated(Vector3.UP, deg_to_rad(8))
	var b := put_boat(KETCH, Vector3(71.8, 0, 19), bow, 1.6, 0.26)
	b.bilge = 0.1 * b.hydro.max_bilge
	post(crew(b, b.places.tiller), b, "tiller")
	course(b, bow)
	var mate := crew(b, b.places["sheet:0"])
	post(mate, b, "sheet:0")
	mate.keys[KEY_W] = true
	var watch := crew(b, Vector2(-0.46, -0.34))
	watch.stocky = true
	watch.keys = {KEY_CTRL: true, KEY_F: true}
	me.to_boat(b, Player.ABOARD, Vector3(-0.49, b.deck.floor_y, 1.64))
	me.slide_vel = Vector2.ZERO
	me.paused = false
	press(KEY_CTRL, false)
	give(me, Items.BUCKET)
	me.camera.make_current()
	await secs(0.25)
	# Frame, yaw, pitch. Follow each bucketful, then look up at the breaker.
	var moves: Array[Vector3] = [
		Vector3(-8, 0.95, 0.04), Vector3(5, 0.98, -0.3),
		Vector3(12, 0.92, -0.32), Vector3(22, 0.23, -0.04),
		Vector3(28, 0.1, 0.05), Vector3(35, 0.27, -0.6),
		Vector3(44, 1.06, 0.36), Vector3(55, 1.2, -0.5),
		Vector3(59, 1.09, -0.59), Vector3(73, 0.54, 0.32),
		Vector3(80, 0.48, 0.38), Vector3(94, 0.08, 0.26),
		Vector3(110, -0.04, 0.21)
	]
	var n := 0
	for i in range(-8, 110):
		if i == 0: roll("bail")
		if i in [-7, 43]: click(true)
		if i in [3, 54]: click(false)
		if i == 13: watch.keys.erase(KEY_CTRL)
		if i == 39: mate.keys = {KEY_S: true}
		if i == 51: watch.walk = Vector2(0, -0.52)
		if i == 79:
			watch.keys[KEY_CTRL] = true
			watch.walk = Vector2(0, -1)
		if i > moves[n + 1].x: n += 1
		var a: Vector3 = moves[n]
		var c: Vector3 = moves[n + 1]
		var gaze := a.lerp(c, smoothstep(a.x, c.x, i))
		me.yaw = gaze.y
		me.pitch = gaze.z
		face(watch, b.position + bow * 1.6 - b.global_basis.x * 6.0 + Vector3.UP * 3.4)
		assert(me.state == Player.ABOARD and b.global_basis.y.y > 0.5 and not Sea.covers(me.eye()))
		if i == 0 or i == 50:
			assert(Sea.time - b.bailed_at.get(me.peer, -INF) < 0.15)
		if i == 90:
			assert(Sea.swell(Vector2(b.position.x, b.position.z)).y > 0.8)
		await get_tree().physics_frame
	assert(b.downed.count(1) == 0 and b.parted.count(0) == b.parted.size())
