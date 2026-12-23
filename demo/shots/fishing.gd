extends Stage


func action() -> void:
	seed(200)
	weather(4.0, 15.5)
	var b := put_boat(DINGHY, open_water(), downwind(), 0.0, 0.0)
	var mate := crew(b, Vector2(-0.51, 1.42), -1.8)
	mate.stocky = true
	mate.keys[KEY_CTRL] = true
	me.to_boat(b, Player.ABOARD, Vector3(0.07, b.deck.floor_y, 0.42))
	me.slide_vel = Vector2.ZERO
	me.yaw = -PI / 2.0
	me.pitch = -0.18
	me.paused = false
	me.body.visible = true
	var items := Items.instance
	var rod := 0
	for id: int in items.all:
		if items.all[id].boat == b.id and items.all[id].kind == Items.ROD:
			rod = id
	items.take(rod)
	await secs(0.3)
	click(true)
	await secs(0.05)
	click(false)
	var f := me.fishing
	for i in 900:
		if f.state == Fishing.WAITING and f.wait_t <= 1.1:
			break
		await get_tree().physics_frame
	assert(f.state == Fishing.WAITING)
	var at := me.bobber
	look_from(at + b.global_basis * Vector3(-0.8, 0.7, 1.3), at + Vector3.UP * 0.12, 40)
	roll("fish_bite")
	await secs(1.9)
	cut()
	mate.keys[KEY_F] = true
	seed(674)  # A 127 kg tuna that tires after a short run.
	click(true)
	await secs(0.13)
	assert(me.hooked == 3)
	var start := Vector3(4.4, 1.65, 5.7)
	var aim := Vector3(3.0, 0.7, 0.9)
	ride(b, start, aim, 49.0)
	roll("fishing")
	for i in 210:
		if me.bobber.is_finite():
			face(mate, me.bobber)
			face(me, me.bobber)
		var dolly := smoothstep(25.0, 170.0, i)
		_offset = start.lerp(Vector3(2.45, 1.45, 3.8), dolly)
		_look = aim.lerp(Vector3(0.85, 0.52, 0.7), dolly)
		if i == 40:
			press(KEY_CTRL, true)
		if i == 75:
			mate.keys.erase(KEY_CTRL)
		if i == 108:
			press(KEY_CTRL, false)
		await get_tree().physics_frame
	cut()
	click(false)
	assert(items.held_kind(me.peer) == 3 and items.all[rod].boat == b.id)
	face(mate, items.hand(me).origin)
	mate.keys.erase(KEY_F)
	await secs(0.8)
	ride(b, Vector3(2.9, 1.7, 2.0), Vector3(0.26, 1.27, 0.55), 49.0)
	mate.jump()
	roll("fish_landed")
	for i in 102:
		me.yaw += 0.018 * cos(i * 0.058)
		_offset.z += 0.009
		_offset.y += 0.009
		if i == 35:
			mate.keys[KEY_CTRL] = true
		face(mate, items.hand(me).origin)
		await get_tree().physics_frame


func _process(delta: float) -> void:
	if me and me.body.visible:
		me.body.animate(me, me.pos, delta)
	super._process(delta)
