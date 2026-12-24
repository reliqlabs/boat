extends Stage


func action() -> void:
	game.start_run(16, 2)
	await secs(0.3)
	weather(14.5, 9.25)
	var world := World.instance
	var b := Boat.fleet[KETCH]
	var berth := world.berth(1.0, 34.0, b.spec.beam)
	look_from(world.dock_point(31.5, 7.0) + Vector3.UP, b.global_position)
	var bow := -berth.basis.z
	var side := berth.basis.x
	var other := Boat.fleet[SCHOONER]
	post(crew(other, other.places.tiller), other, "tiller")
	post(crew(other, other.places["sheet:0"]), other, "sheet:0")
	other.hoist_targets[0] = 1.0
	trimmed[other] = true
	var skiff := Boat.fleet[DINGHY_2]
	post(crew(skiff, skiff.places.tiller), skiff, "tiller")
	skiff.hoist_targets.fill(1.0)
	trimmed[skiff] = true
	post(crew(b, b.places.tiller), b, "tiller")
	course(b, bow + side * 0.4)
	var lookout := crew(b, Vector2(0.28, -1.92))
	face(lookout, lookout.eye() + bow * 9.0 + Vector3.UP * 2.2)
	lookout.keys[KEY_F] = true
	for station in ["halyard:0", "halyard:1"]:
		post(crew(b, b.places[station], 0.2), b, station)
	# Both halyards are in reach from the middle of the deck.
	game.get_node("HUD").set_process(false)
	me.camera = null
	me.stocky = true
	me.to_boat(b, Player.ABOARD, Vector3(b.places["halyard:0"].x, b.deck.floor_y, 0.5))
	me.yaw = 0.0
	b.req_station("halyard:0")
	b.req_station("halyard:1")
	post(me, b, "sheet:0")
	b.axis["sheet:0"] = -0.42
	b.axis["sheet:1"] = -0.65
	b.sides[2] = -1
	b.trims[2] = deg_to_rad(50.0)
	var jumper := ashore(world.dock_point(32.92, 0.32), heading(side))
	jumper.walk = Vector2(side.x, side.z)
	await secs(0.2)
	var start := b.global_position
	roll("cast_off")
	for i in 120:
		if i == 11:
			jumper.jump()
		if i == 19:
			assert(b.moored and b.lines.size() == 2)
			b.cast_off()
			assert(b.lines.is_empty())
		if jumper.state == Player.ABOARD:
			if jumper.walk != Vector2.ZERO:
				print("boarded ", i, " ", jumper.pos)
			jumper.walk = Vector2.ZERO
			if i < 78:
				jumper.keys[KEY_CTRL] = true
			else:
				jumper.keys.clear()
			face(jumper, lookout.eye())
		var t := smoothstep(-5.0, 100.0, i)
		var eye := berth.origin + side * (1.25 + 6.95 * t) + bow * (2.25 - 5.45 * t) + Vector3.UP * (7.2 - 4.5 * t)
		look_from(eye, b.global_position - side * (1.1 - 1.1 * t) + Vector3.UP * (1.15 + t * 2.0), 61.0)
		if i == 95:
			assert(jumper.state == Player.ABOARD and jumper.boat_id == b.id)
			assert(b.hoists[0] == 1.0 and b.hoists[1] == 1.0)
			assert(not b.moored and b.linear_velocity.dot(bow) > 0.8 and (b.global_position - start).dot(bow) > 0.4)
		await get_tree().physics_frame
	for boat in [b, other, skiff]:
		assert(boat.downed.count(1) == 0 and boat.parted.count(0) == boat.parted.size())
		assert(boat.gaps.count(0.0) == boat.gaps.size())
