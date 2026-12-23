extends Stage


func action() -> void:
	seed(200)
	weather(6.0, 11.6)
	var bow := downwind().rotated(Vector3.UP, 0.85)
	var b := put_boat(KETCH, open_water(), bow, 2.8)
	b.hoists[1] = 0.0
	b.hoist_targets[1] = 0.0
	course(b, bow)
	var helm := crew(b, b.places.tiller)
	post(helm, b, "tiller")
	var trimmer := crew(b, b.places["sheet:0"])
	post(trimmer, b, "sheet:0")
	trimmer.keys[KEY_W] = true
	var mate := crew(b, Vector2(0.55, 0.72), PI)
	mate.stocky = true
	mate.keys[KEY_F] = true
	me.to_boat(b, Player.ABOARD, Vector3(0.6, b.deck.floor_y, 2.0))
	me.slide_vel = Vector2.ZERO
	me.yaw = PI
	me.pitch = -0.15
	me.paused = false
	me.body.visible = true
	give(me, Items.ROD)
	await secs(0.3)
	click(true)
	await secs(0.03)
	click(false)
	var f := me.fishing
	for i in 900:
		if f.state == Fishing.WAITING and f.wait_t <= 0.63:
			break
		await get_tree().physics_frame
	assert(f.state == Fishing.WAITING and b.linear_velocity.length() > 1.5)
	var start := Vector3(6.6, 2.6, 7.6)
	var aim := Vector3(0.55, 0.6, 4.25)
	ride(b, start, aim, 48.0)
	roll("troll")
	var plunge := -1
	var high := 0.0
	var launch := -1
	for i in 216:
		var widen := smoothstep(40, 87, i)
		var chase := smoothstep(102, 132, i)
		var leave := smoothstep(139, 201, i)
		_offset = start.lerp(Vector3(7.5, 1.2, 8.3), widen).lerp(Vector3(4.25, 1.2, 6.6), chase).lerp(Vector3(7.7, 1.7, 9.5), leave)
		_look = aim.lerp(Vector3(0.55, 0.85, 6.9), widen).lerp(Vector3(0.55, 0.5, 5.45), chase).lerp(Vector3(0.55, 0.85, 5.9), leave)
		if i == 58:
			mate.jump()
		if i == 76:
			assert(f.state == Fishing.BITE)
			seed(536)  # 409 kg oarfish
			click(true)
		if me.bobber.is_finite():
			face(me, me.bobber)
			face(mate, me.bobber)
		else:
			face(mate, me.feet())
			face(helm, me.feet())
			helm.keys[KEY_F] = true
		await get_tree().physics_frame
		if me.hooked == 4:
			high = maxf(high, me.bobber.y - Sea.height(me.bobber.x, me.bobber.z))
		if launch < 0 and me.limp:
			launch = i
			assert(me.state == Player.WORLD and b.to_local(me.feet()).z > b.deck.half_length)
		if plunge < 0 and Wash.instance.wet.has(me.get_instance_id()):
			plunge = i
	cut()
	click(false)
	print("leap %.2f m, launch %d, splash %d" % [high, launch, plunge])
	assert(high > 1.2 and launch > 0 and plunge == 150)


func _process(delta: float) -> void:
	if me and me.body.visible and not me.limp and not me.body.doll:
		me.body.animate(me, me.pos, delta)
	super._process(delta)
