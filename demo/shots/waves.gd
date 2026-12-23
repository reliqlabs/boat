extends Stage


func action() -> void:
	weather(16.0, 15.8)
	var bow := -downwind().rotated(Vector3.UP, deg_to_rad(-8))
	# All four swells crest together just ahead of the bow.
	var b := put_boat(DINGHY, Vector3(-60, 0, -78), bow, 8.5, 0.72)
	course(b, bow)
	post(crew(b, b.places.tiller), b, "tiller")
	var trimmer := crew(b, b.places["sheet:0"])
	post(trimmer, b, "sheet:0")
	trimmer.keys[KEY_W] = true
	var lookout := crew(b, Vector2(-0.35, -0.83), 0.25)
	lookout.keys[KEY_CTRL] = true
	lookout.keys[KEY_F] = true
	var side := b.global_basis.x
	await secs(0.9)
	trimmed[b] = false
	b.trims[0] = deg_to_rad(23)
	lookout.walk = Vector2(0.12, -0.48)
	for i in range(-2, 150):
		var at := b.position - side * (5.6 - 0.009 * i) + bow * (1.86 - i * 0.044)
		at.y = Sea.height(at.x, at.z) + 1.02 - 0.004 * i
		look_from(at, b.position + Vector3.UP * 1.08 + bow * (0.66 - i * 0.0085), 50.0)
		if i == 0: roll("waves_wide")
		if i == 9: lookout.keys.erase(KEY_CTRL)
		if i == 23: lookout.walk = Vector2.ZERO
		if i == 45: trimmed[b] = true
		if i == 57: lookout.keys[KEY_CTRL] = true
		if i == 91: lookout.keys.clear()
		if lookout.is_on_boat(): face(lookout, b.position + bow * 5 - side * 2 + Vector3.UP * (2.6 - i * 0.035))
		await get_tree().physics_frame
	cut()

	weather(16.0, 15.8)
	bow = -downwind().rotated(Vector3.UP, deg_to_rad(-24))
	b = put_boat(KETCH, Vector3(-3, 0, 42), bow, 8.0, 0.61)
	course(b, bow)
	post(crew(b, b.places.tiller), b, "tiller")
	var mate := crew(b, Vector2(0.79, 0.03), 2.4)
	mate.stocky = true
	var deckhand := crew(b, Vector2(-0.58, -1.09), -2.6)
	mate.keys[KEY_CTRL] = true
	deckhand.keys[KEY_CTRL] = true
	give(deckhand, Items.BUCKET)
	deckhand.mouse = true
	ride(b, Vector3(-1.0, 1.38, 1.94), Vector3(0.38, 0.42, -0.45), 70.0, 0.12, 30.0)
	await secs(0.77)
	mate.keys[KEY_F] = true
	mate.walk = Vector2(0.04, 0.67)
	deckhand.walk = Vector2(-0.18, 0.7)
	for i in range(-6, 150):
		if i == 0: roll("waves_deck")
		if i == 4: deckhand.keys.clear()
		if i == 12: deckhand.walk = Vector2.ZERO
		if i == 20: mate.walk = Vector2.ZERO
		if i == 32:
			mate.keys.erase(KEY_F)
			mate.walk = Vector2(0.18, 0)
		if i == 47: deckhand.keys[KEY_CTRL] = true
		if i == 50: mate.walk = Vector2.ZERO
		if i == 56: mate.keys.clear()
		if i == 73: deckhand.keys.clear()
		if mate.is_on_boat(): face(mate, b.to_global(Vector3(4, 0.46, 1.5)))
		if deckhand.is_on_boat(): face(deckhand, b.to_global(Vector3(0.54, 0.0, -0.15 + 0.02 * i)))
		_look.x = 0.38 + 0.68 * smoothstep(38.0, 94.0, i)
		assert(not Sea.covers(cam.position))
		await get_tree().physics_frame
