extends Stage


func action() -> void:
	weather(5.8, 18.09 - 39.6 * 24.0 / DayCycle.DAY)
	var w := World.instance
	var fire := PierFire.instance
	var n := w.section_at(w.dock_point(8.0, 0))
	var source: Vector3 = w.sections[n].centre
	var along := w.dock_point(1, 0) - w.dock_point(0, 0)
	var side := w.dock_point(0, 1) - w.dock_point(0, 0)
	me.pos = source + along * 3.71 - side * 1.17
	look_from(source - along * 4.1 - side * 7.3 + Vector3.UP * 2.6, source + along + Vector3.UP * 0.6, 49)
	fire.light_at(source)
	await secs(39.2)
	var run := Vector2(along.x, along.z)
	var last := ashore(source - along * 4.81 - side * 1.07, heading(along))
	var diver := ashore(source - along * 2.19 - side * 1.15, heading(along))
	var lead := ashore(source + along * 0.43 + side * 0.62, heading(along))
	lead.stocky = true
	for a: Actor in [last, diver, lead]:
		a.walk = run
	me.body.visible = true
	me.paused = false
	give(me, Items.BUCKET)
	face(me, source + along * 1.5)
	await secs(0.4)
	assert(fire.fires[n + 3] > 0.0 and fire.fires[n - 3] > 0.0)
	assert(Boat.fleet[PRAM].moored and Boat.fleet[PRAM].ablaze())
	var collapse := -1
	roll("pier")
	for i in 174:
		match i:
			4:
				diver.walk = -Vector2(side.x, side.z)
				diver.yaw = heading(-side)
			8: diver.jump()
			12: click(true)
			16: click(false)
			37: press(KEY_CTRL, true)
			53: press(KEY_CTRL, false)
			65: click(true)
			70: click(false)
			89: last.walk = Vector2.ZERO
			123: press(KEY_CTRL, true)
		face(me, source + along * 1.68 - side + Vector3.UP * (1.4 - smoothstep(92, 123, i) * 2.0))
		me.body.animate(me, me.pos, 1.0 / 60)
		var t := i / 150.0
		var eye := source - along * (4.1 - 4.8 * t) - side * (7.3 - 1.65 * t) + Vector3.UP * (2.6 - 1.15 * t)
		look_from(eye, source + along * (1.0 - 0.7 * t) + Vector3.UP * (0.6 - smoothstep(84, 145, i)), 49)
		if collapse == -1 and fire.burnt[n] >= 1:
			collapse = i
			assert(w.section_at(last.pos) == n and not w.sections[n].planks.visible)
			shake(0.024)
		await secs(1.0 / 60)
	assert(collapse == 89 and fire.doused_at.has(me.peer))
	assert(last.in_water and diver.in_water)
