extends Stage


func action() -> void:
	game.start_run(16, 2)
	await secs(0.3)
	weather(11.2, 9.25)
	look_from(World.instance.dock_point(23.0, 7.0) + Vector3.UP, Boat.fleet[KETCH].global_position)
	var world := World.instance
	var b := Boat.fleet[KETCH]
	var berth := world.berth(1, 25.5, b.spec.beam)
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
	var jumper := ashore(world.dock_point(24.42, 0.32), heading(side))
	jumper.walk = Vector2(side.x, side.z)
	await secs(0.2)
	var start := b.global_position
	roll("cast_off")
	for i in 120:
		if i == 11:
			jumper.jump()
		if i == 19:
			b.cast_off()
		if jumper.state == Player.ABOARD:
			if jumper.walk != Vector2.ZERO:
				print("boarded ", i, " ", jumper.pos)
			jumper.walk = Vector2.ZERO
			if i < 78:
				jumper.keys[KEY_CTRL] = true
			else:
				jumper.keys.clear()
			face(jumper, lookout.eye())
		var t := smoothstep(-10.0, 100.0, i)
		var eye := berth.origin + side * (4.48 + 3.7 * t) + bow * (-2.6 + 5.6 * t) + Vector3.UP * (3.5 - 1.3 * t)
		look_from(eye, b.global_position + Vector3.UP * (1.05 + t * 2.1), 61.0)
		if i == 95:
			assert(jumper.state == Player.ABOARD and jumper.boat_id == b.id)
			assert(b.hoists[0] == 1.0 and b.hoists[1] == 1.0)
			assert(not b.moored and b.linear_velocity.dot(bow) > 0.8 and (b.global_position - start).dot(bow) > 0.4)
		await get_tree().physics_frame
