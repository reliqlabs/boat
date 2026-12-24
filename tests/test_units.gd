extends Node

var failures := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", msg)


func _ready() -> void:
	test_rig()
	test_deck()
	test_sea()
	test_waves_grow_with_the_wind()
	test_storms()
	test_great_seas()
	test_lightning()
	test_world()
	test_islands_shelter()
	test_day()
	test_no_free_jump_from_a_post()
	test_click_and_ahoy()
	test_wide_body()
	test_the_dock_burns()
	test_throws_land_where_the_arc_says()
	test_fish_can_be_caught()
	test_fishing_under_way()
	test_every_sea_has_its_own_fish()
	test_a_cast_hooks_whoever_it_hits()
	test_bluesky_bucket()
	test_lanterns_hang_slide_and_break()
	test_momentum()
	test_tumble()
	test_rigging()
	test_two_ways_in()
	test_gamepad()
	test_second_window_finds_this_game()
	print("test_units: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func test_rig() -> void:
	var f := Rig.plate_force(Vector3(6, 0, 0), deg_to_rad(45), 6.0, 1.225, Rig.SAIL)
	check(f.z < 0.0 and f.x > 0.0, "beam wind drives forward and to leeward, got %s" % f)
	f = Rig.plate_force(Vector3(0, 0, 3), deg_to_rad(20), 0.1, 1000.0, Rig.FOIL)
	check(f.x < 0.0, "rudder angled to starboard pushes the stern to port, got %s" % f)
	var flow := Vector3(6, 0, 0)
	var flag := Rig.flag_angle(flow)
	var luffing := Rig.plate_force(flow, flag, 6.0, 1.225, Rig.SAIL).length()
	var full := Rig.plate_force(flow, flag - deg_to_rad(20), 6.0, 1.225, Rig.SAIL).length()
	check(luffing < 0.1 * full, "luffing sail %f against full sail %f" % [luffing, full])


func test_deck() -> void:
	var deck := Deck.new(3.8, 1.5, 1.0)
	check(deck.contains(0, 0), "deck centre is aboard")
	check(not deck.contains(0.8, 0), "past the gunwale is overboard")
	check(not deck.contains(0, -2.0), "past the bow is overboard")
	check(slide_distance(30.0) > 0.5, "things slide at 30 degrees")
	check(slide_distance(10.0) == 0.0, "things stay put at 10 degrees")


func slide_distance(heel_deg: float) -> float:
	var b := Basis(Vector3.BACK, deg_to_rad(heel_deg))
	var p := Vector2.ZERO
	var v := Vector2.ZERO
	for i in 120:
		var res := Deck.slide_step(p, v, b, 1.0 / 60.0)
		p = res[0]
		v = res[1]
	return p.length()


func test_sea() -> void:
	Sea.configure(7)
	for t in [0.0, 100.0, 1000.0]:
		Sea.time = t
		var h: float = Sea.height(10, 20)
		check(h == Sea.height(10, 20), "height is deterministic")
		check(absf(h) <= Sea.WAVE_SUM * Sea.MAX_WAVES + 1.3 * Sea.SWELL_SIZE, "height %f in range" % h)
		var speed: float = Sea.wind(Vector3.ZERO).length()
		check(speed >= 0.5 and speed <= 25.0, "wind speed %f in range" % speed)


func test_waves_grow_with_the_wind() -> void:
	var beaufort := {44: 0.6, 67: 1.0, 93: 2.0}  # wind in tenths of m/s, significant height in m
	var last := 0.0
	var light_length := 0.0
	for step in 161:
		var breeze := step / 10.0
		var amps := Sea.wave_heights(breeze)
		var energy := 0.0
		var weighted := 0.0
		for i in amps.size():
			var power := amps[i] * amps[i]
			energy += power
			weighted += power * Sea.WAVE_TABLE[i][1]
		var height := 4.0 * sqrt(energy / 2.0)
		check(is_finite(height) and height >= last, "wave height fell from %.3f to %.3f m at %.1f m/s" % [last, height, breeze])
		last = height
		if beaufort.has(step):
			var target: float = beaufort[step]
			check(absf(height - target) <= 0.3 * target, "at %.1f m/s expected about %.1f m, got %.2f m" % [breeze, target, height])
		if step == 30:
			light_length = weighted / energy
		elif step == 93:
			check(weighted / energy >= 2.0 * light_length, "mean wavelength doubles between 3 and 9.3 m/s")


func test_world() -> void:
	var a := World.new()
	var b := World.new()
	a.generate(42)
	b.generate(42)
	var centres := a.islands.map(func(i: Dictionary) -> Vector2: return i.pos)
	check(centres == b.islands.map(func(i: Dictionary) -> Vector2: return i.pos), "same seed gives the same islands")
	check(centres.size() > 1, "sea has %d islands" % centres.size())
	for i in centres.size():
		for j in i:
			check(centres[i].distance_to(centres[j]) >= 600.0, "islands %d and %d keep their distance" % [i, j])
	var first: Dictionary = a.islands[0]
	check(a.ground_height(first.pos.x, first.pos.y) > 0.0, "island centre is above water")
	var mid: Vector2 = (first.pier_start + first.pier_end) / 2.0
	check(a.ground_height(mid.x, mid.y) >= 1.0, "pier is walkable")
	check(a.ground_height(99999, 99999) == -100.0, "no ground in open sea")
	var dock := a.dock_point(20.0, 0.0)
	check(Sea.shelter(Vector2(dock.x, dock.z)) < 0.35 and Sea.shelter(Vector2(dock.x, dock.z) + Vector2(500, 0)) == 1.0, "the dock is sheltered, the open sea is not")
	check(a.ground_height(dock.x, dock.z) == dock.y, "the starting dock is walkable where players spawn")
	for berth: Array in Fleet.BERTHS:
		var spec: Dictionary = Fleet.KINDS[berth[0]]
		var at := a.berth(berth[1], berth[2], spec.beam)
		check(a.ground_height(at.origin.x, at.origin.z) < -0.25 * spec.depth, "the %s floats at its berth" % spec.name)
		check(a.nearest_tie(at.origin, 4.0).is_finite(), "the %s can tie up at its berth" % spec.name)
	a.free()
	b.free()


func test_islands_shelter() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var tallest: Dictionary = world.islands[0]
	for isl: Dictionary in world.islands:
		if isl.h > tallest.h:
			tallest = isl
	var centre: Vector2 = tallest.pos
	var radius: float = tallest.r
	var hill := Vector4(centre.x, centre.y, radius, tallest.h)
	var hills := Sea.hills
	check(hills.size() == world.islands.size() and hills.has(hill), "the wind sees the islands of this sea")
	Sea.hills = PackedVector4Array([hill])
	var down := Sea.run()
	var shore := centre + down * radius
	var at := shore + down * 40.0
	var left := Sea.lee(at)
	check(left > 0.3 and left < 0.8, "40 m off the lee shore, %.2f of the wind remains" % left)
	check(Sea.lee(centre - down * (2.0 * radius)) == 1.0, "full wind upwind of the island")
	check(Sea.lee(centre + down.orthogonal() * (2.0 * radius)) == 1.0, "full wind beside the island")
	check(Sea.lee(shore + down * 1500.0) > 0.97, "the wind recovers far downwind")
	var p := Vector3(at.x, 0.0, at.y)
	var sheltered := Sea.wind(p)
	Sea.hills.clear()
	check(sheltered.is_equal_approx(Sea.wind(p) * left), "the lee reduces the local wind without turning it")
	Sea.hills = hills
	world.free()
	check(Sea.hills.is_empty(), "the islands no longer shelter the sea after the world exits")


func test_day() -> void:
	check(DayCycle.sun_height(12.0) > 0.8 and DayCycle.sun_height(0.0) < -0.8, "sun is up at noon and down at midnight")
	check(absf(DayCycle.sun_height(6.0)) < 0.01 and absf(DayCycle.sun_height(18.0)) < 0.01, "sun crosses the horizon at 6 and 18")


# Grabbing a post in mid-air, or being given one late by the host, must not leave a stored jump behind.
func test_no_free_jump_from_a_post() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new()
	add_child(boat)
	add_child(Items.new())
	var player := Player.new()
	player.name = "1"
	add_child(player)
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.2))
	player.jump()
	for i in 5:
		player.tick_aboard(1.0 / 60.0)
	check(player.is_airborne(), "the player is in the air")
	player.aim = "tiller"
	player.interact()
	check(boat.stations.is_empty(), "no taking a post in mid-air")
	boat.stations["tiller"] = 1
	for i in 60:
		player.tick_aboard(1.0 / 60.0)
	check(player.vy == 0.0 and not player.is_airborne(), "a late grant still ends in a landing, vy %.2f" % player.vy)
	boat.stations.clear()
	var top := 0.0
	for i in 60:
		player.tick_aboard(1.0 / 60.0)
		top = maxf(top, player.pos.y - boat.deck.floor_y)
	check(top < 0.01, "letting go does not jump, rose %.2f m" % top)
	for node in get_children():
		node.free()


func test_the_dock_burns() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var berth: Array = Fleet.BERTHS[0]
	var boat := Boat.new(berth[0])
	add_child(boat)
	boat.reset(world.berth(berth[1], berth[2], boat.spec.beam))
	var items := Items.new()
	add_child(items)
	var fire := PierFire.new()
	add_child(fire)
	fire.reset()
	var player := Player.new()
	player.name = "1"
	add_child(player)
	var at := world.dock_point(berth[2], 0.0)
	var burn := func(seconds: float) -> void:
		for i in int(seconds * 60.0):
			fire.step(1.0 / 60.0)

	items.spawn(Items.LANTERN, 2.0, -1, at + Vector3.UP)
	items.move(1, 0, -1, at + Vector3.UP, Vector3.DOWN * 5.0)
	for i in 30:
		items._physics_process(1.0 / 60.0)
	check(items.all.is_empty() and fire.lit, "a lantern smashed on the dock sets it alight")
	items.spawn(Items.BUCKET, 1.5, -1, at)
	items.move(2, 1, -1, at)
	player.pos = at
	fire.douse()
	check(fire.fires[world.section_at(at)] == 0.0, "a bucket puts out a young fire")

	items.move(2, 0, -1, at)
	fire.light_at(at)
	burn.call(20.0)
	check(boat.moored and world.ground_height(at.x, at.z) == at.y, "the dock holds for a while")
	check(boat.fire > 0.0, "the fire leaps to the boat alongside")
	burn.call(100.0)
	check(world.ground_height(at.x, at.z) < 0.0, "a burnt dock carries nobody")
	check(not boat.moored and not world.nearest_tie(boat.global_position, 4.0).is_finite(), "nothing is left to tie up to")
	check(items.all[2].vel != Vector3.ZERO, "what lay on the dock falls in")
	var beach := world.landing()
	check(beach.y > 0.0 and beach.y == world.ground_height(beach.x, beach.z), "players then start on the beach, at %.2f m" % beach.y)
	for node in get_children():
		node.free()


func test_throws_land_where_the_arc_says() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new(Fleet.BERTHS[4][0])
	add_child(boat)
	boat.reset(world.berth(Fleet.BERTHS[4][1], Fleet.BERTHS[4][2], boat.spec.beam))
	boat.linear_velocity = Vector3.ZERO
	var items := Items.new()
	add_child(items)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	var from := world.dock_point(Fleet.BERTHS[4][2], 0.0)
	var aboard := boat.global_position - from
	var out: Vector2 = world.islands[0].out
	for aim: Array in [["dock", Vector3(out.x, 0, out.y), 0.3], ["boat", aboard, -0.6]]:
		player.pos = from
		player.yaw = atan2(-aim[1].x, -aim[1].z)
		player.pitch = aim[2]
		var id := items.next_id
		items.spawn(Items.BUCKET, 1.5, -1, from)
		items.move(id, 1, -1, from)
		var path := items.flight(player, 1.5)
		items.throw_held(player.look_dir())
		var ticks := 0
		while items.all[id].boat == -1 and items.all[id].vel != Vector3.ZERO and ticks < 300:
			items.fly(id, items.all[id], 1.0 / 60.0)
			ticks += 1
		var end := items.world_pos(items.all[id])
		check((items.all[id].boat >= 0) == (aim[0] == "boat"), "the throw at the %s lands on it" % aim[0])
		check(end.distance_to(path[-1]) < 0.35, "it lands %.2f m from the end of the arc" % end.distance_to(path[-1]))
	for node in get_children():
		node.free()


func click(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func test_click_and_ahoy() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new()
	add_child(boat)
	add_child(Items.new())
	var player := Player.new()
	player.name = "1"
	add_child(player)
	var dt := 1.0 / 60.0
	player.to_boat(boat, Player.ABOARD, Vector3(0, boat.deck.floor_y, 0.3))
	player.yaw = PI
	player.pitch = -PI / 4.0
	player._physics_process(dt)
	click(true)
	player._physics_process(dt)
	check(boat.station_of(1) == "tiller", "click takes the tiller")
	player.pitch = 0.0
	player._physics_process(dt)
	check(not player.pointing, "taking the tiller does not turn into pointing")
	click(false)
	player._physics_process(dt)
	click(true)
	player._physics_process(dt)
	check(player.pointing and boat.station_of(1) == "tiller", "click at the tiller points without letting go")
	click(false)
	player.interact()
	player._physics_process(dt)
	check(not player.pointing, "releasing the button lowers the arm")

	var mate := Player.new()
	mate.name = "2"
	add_child(mate)
	mate.pos = player.feet() + Vector3.BACK * 4.0
	click(true)
	player._physics_process(dt)
	check(player.pointing and player.voice.stream != null, "pointing at a crewmate calls out")
	player.voice.stream = null
	for i in 60:
		player._physics_process(dt)
	check(player.voice.stream == null, "holding the point does not repeat the call")
	click(false)
	player._physics_process(dt)
	mate.pos = player.feet() + Vector3.FORWARD * 4.0
	click(true)
	player._physics_process(dt)
	check(player.pointing and player.voice.stream == null, "no greeting behind the player")
	mate.pos = player.feet() + Vector3.BACK * 4.0
	mate.state = Player.DEAD
	player._physics_process(dt)
	check(player.voice.stream == null, "no greeting for a dead crewmate")
	mate.state = Player.WORLD
	player._physics_process(dt)
	check(player.voice.stream != null, "a new gesture can greet the same crewmate")
	click(false)
	for node in get_children():
		node.free()


func test_wide_body() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new()
	add_child(boat)
	add_child(Items.new())
	var player := Player.new()
	player.name = "1"
	add_child(player)
	var step := InputEventKey.new()
	step.keycode = KEY_W
	step.physical_keycode = KEY_W
	step.pressed = true
	Input.parse_input_event(step)
	Input.flush_buffered_events()
	var walked := []
	var sheet := []
	var hoisted := []
	var height := []
	for stocky: bool in [false, true]:
		boat.clear_state()
		player.stocky = stocky
		player.crouch = false
		player.to_boat(boat, Player.ABOARD, Vector3(0, boat.deck.floor_y, 0.5))
		player.yaw = 0.0
		for i in 15:
			player.tick_aboard(1.0 / 60.0)
		walked.append(0.5 - player.pos.z)
		height.append(boat.gather_loads()[0][0].y - player.feet().y)
		player.crouch = true
		boat.req_station("halyard:0")
		boat.req_station("sheet:0")
		boat.station_axis_in("sheet:0", 1.0)
		var start := boat.trims[0]
		boat.step_controls(0.25)
		sheet.append(start - boat.trims[0])
		var ticks := 15
		while boat.hoists[0] < 1.0 and ticks < 180:
			boat.step_controls(1.0 / 60.0)
			ticks += 1
		hoisted.append(ticks)
	step.pressed = false
	Input.parse_input_event(step)
	Input.flush_buffered_events()
	check(walked[1] > 0.0 and is_equal_approx(walked[1], walked[0] * 2.0 / 3.0), "short legs walk less far: %s m" % [walked])
	check(sheet[0] > 0.0 and is_equal_approx(sheet[1], sheet[0] * 1.7), "the wide body sheets in faster: %s rad" % [sheet])
	check(hoisted[0] < 180 and absi(hoisted[0] - roundi(hoisted[1] * 1.7)) <= 2, "the wide body hoists faster: %s ticks" % [hoisted])
	check(is_equal_approx(height[0] - height[1], 0.35), "the wide body carries its weight lower: %s m" % [height])
	for node in get_children():
		node.free()


# With the real mouse button, from the dock and from a boat: cast, wait, strike, and reel while the line holds.
func test_fish_can_be_caught() -> void:
	seed(3)
	var world := World.new()
	add_child(world)
	world.generate(42)
	var berth: Array = Fleet.BERTHS[4]
	var boat := Boat.new(berth[0])
	add_child(boat)
	boat.reset(world.berth(berth[1], berth[2], boat.spec.beam))
	var items := Items.new()
	add_child(items)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	# Low, or a big one has him off the dock.
	var duck := InputEventKey.new()
	duck.physical_keycode = KEY_CTRL
	duck.pressed = true
	Input.parse_input_event(duck)
	Input.flush_buffered_events()
	for place: String in ["dock", "boat"]:
		player.respawn()
		player.pos = world.dock_point(42.0, 0.0)
		if place == "boat":
			player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 0.2))
			player.yaw = PI / 2.0 if boat.to_local(world.dock_point(berth[2], 0.0)).x > 0.0 else -PI / 2.0
		items.clear()
		var id := items.next_id
		items.spawn(Items.ROD, 1.0, -1, player.feet())
		items.move(id, 1, -1, player.feet())
		var fishing := player.fishing
		var ticks := 0
		while items.best.is_empty() and ticks < 60 * 300:
			match fishing.state:
				Fishing.IDLE, Fishing.BITE:
					click(ticks % 2 == 0)
				Fishing.CHARGING:
					click(fishing.charge < 0.5)
				Fishing.FIGHT:
					click(player.tension < 450.0)
				_:
					click(false)
			player._physics_process(1.0 / 60.0)
			ticks += 1
		click(false)
		check(not items.best.is_empty(), "a fish can be caught from the %s" % place)
		var catch_kind := items.held_kind(player.peer)
		check(catch_kind >= 0 and catch_kind < Items.ROD, "the angler holds the fish on the %s" % place)
		var rod: Dictionary = items.all[id]
		check(rod.holder == 0 and rod.boat == (boat.id if place == "boat" else -1) and rod.pos.is_equal_approx(player.pos), "the rod lies at the angler's feet on the %s" % place)
		var count := items.all.size()
		items.land_fish(0, 0.1)
		check(items.all.size() == count, "the angler needs the rod to land another fish")
	duck.pressed = false
	Input.parse_input_event(duck)
	Input.flush_buffered_events()
	for node in get_children():
		node.free()


func test_fishing_under_way() -> void:
	seed(5)
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new()
	add_child(boat)
	boat.reset(Transform3D(Basis.IDENTITY, Vector3(5000, 0.2, 5000)))
	var items := Items.new()
	add_child(items)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.2))
	items.spawn(Items.ROD, 1.0, -1, player.feet(), -1, player.peer)
	var fishing := player.fishing
	fishing.mark = player.feet() + Vector3(0, 0, 8)
	fishing.state = Fishing.CASTING
	fishing.cast_t = 0.999
	player._physics_process(1.0 / 60.0)
	fishing.wait_t = 100.0
	boat.global_position += Vector3(0, 0, -50)
	player._physics_process(1.0 / 60.0)
	var line := player.bobber - player.feet()
	check(fishing.state == Fishing.WAITING and absf(Vector2(line.x, line.z).length() - 8.0) < 0.05 and line.z > 7.9, "the boat tows the float: %s" % line)
	for low: bool in [true, false]:
		player.crouch = low
		player.pos = Vector3(0.0, boat.deck.floor_y, 1.4)
		fishing.hook()
		player.hooked = 3
		fishing.pull = Fish.KINDS[3].pull
		fishing.phase_t = 100.0
		for i in 60:
			if player.state == Player.WORLD:
				break
			player.tick_aboard(1.0 / 60.0)
		if low:
			check(player.state == Player.ABOARD and fishing.state == Fishing.FIGHT, "a crouching angler holds a big tuna")
	check(player.state == Player.WORLD and player.limp and fishing.state == Fishing.IDLE, "a standing one goes in after it")
	for node in get_children():
		node.free()


func test_every_sea_has_its_own_fish() -> void:
	var here := Fish.names_in(7)
	check(here == Fish.names_in(7) and here != Fish.names_in(8), "a sea always has the same fish, and another sea has others")
	var common := {}
	var latin := {}
	for pair: Array in here:
		common[pair[0]] = true
		latin[pair[1]] = true
		check(pair[0].length() > 3 and pair[1].split(" ").size() == 2, "a fish has a common and a scientific name: %s" % [pair])
	check(common.size() == Fish.COUNT and latin.size() == Fish.COUNT, "no two species share a name")
	seed(1)
	var sizes := [0, 0, 0, 0, 0]
	var seen := {}
	for i in 10000:
		var species := Fish.roll()
		sizes[Fish.KINDS.find(Fish.kind(species))] += 1
		seen[species] = true
	for i in 5:
		check(absf(sizes[i] / 100.0 - Fish.KINDS[i].weight) < 2.0, "names leave the sizes as they were: %s" % [sizes])
	check(seen.size() == Fish.COUNT, "every species bites, %d did" % seen.size())


func test_a_cast_hooks_whoever_it_hits() -> void:
	seed(3)
	var world := World.new()
	add_child(world)
	world.generate(42)
	var items := Items.new()
	add_child(items)
	var crew: Array[Player] = []
	for i in 2:
		var p := Player.new()
		p.name = str(i + 1)
		add_child(p)
		p.display_name = ["ann", "bob"][i]
		crew.append(p)
	var ann := crew[0]
	var bob := crew[1]
	var duck := InputEventKey.new()
	duck.physical_keycode = KEY_CTRL
	duck.pressed = true
	Input.parse_input_event(duck)
	Input.flush_buffered_events()
	items.spawn(Items.ROD, 1.0, -1, Vector3.ZERO, -1, ann.peer)
	# [where bob is, along the dock and to the side, does he crouch, what comes of it]
	for act: Array in [[Vector2(28, 0), false, "bob, 75.0 kg."], [Vector2(28, 0), true, "the line snapped."],
			[Vector2(28, 1), false, "no water there."], [Vector2(36, 9), false, "bob, 75.0 kg."]]:
		var swims: bool = act[0].y > 5.0
		ann.respawn()
		bob.respawn()
		ann.note = ""
		ann.pos = world.dock_point(36.0, 0.0)
		bob.pos = world.dock_point(act[0].x, act[0].y)
		if swims:
			bob.sink_t = 5.0
			bob.pos.y = Sea.height(bob.pos.x, bob.pos.z) - Player.FLOAT_DEPTH - Player.SINK_SPEED * bob.sink_t
		bob.crouch = act[1]
		var start := bob.pos
		var to := (bob.pos if act[0].y != 1.0 else world.dock_point(28.0, 0.0)) - ann.pos
		ann.yaw = atan2(-to.x, -to.z)
		var far := inverse_lerp(Fishing.CAST_MIN, Fishing.CAST_MAX, 8.4 if not swims else 9.0)
		var hooked := false
		for i in 60 * 30:
			click(ann.fishing.state == Fishing.IDLE or ann.fishing.charge < far or (ann.fishing.state == Fishing.FIGHT and ann.tension < 550.0) or act[1])
			if act[1] and ann.fishing.state == Fishing.CHARGING and ann.fishing.charge >= far:
				click(false)
			ann._physics_process(1.0 / 60.0)
			if ann.note != "":
				break
			hooked = hooked or bob.captors() == [ann]
			if hooked or not swims:
				bob.tick_world(1.0 / 60.0)
		click(false)
		ann._physics_process(1.0 / 60.0)
		check(ann.note == act[2], "bob at %s, crouching %s: '%s' and not '%s'" % [act[0], act[1], ann.note, act[2]])
		check(hooked == (act[0].y != 1.0) and bob.captors().is_empty(), "only a direct hit hooks him, and in the end he is off the line")
		var moved := (bob.pos - start) * Vector3(1, 0, 1)
		if act[1] or not hooked:
			check(moved.length() < 0.1, "he stays where he is: %s" % moved)
		else:
			check(bob.apart(ann) <= Fishing.LAND_AT and bob.state == Player.WORLD, "he is reeled in: %.1f m away" % bob.apart(ann))
		if swims:
			bob.tick_world(1.0 / 60.0)
			check(not bob.in_water and bob.pos.y > World.PIER_TOP - 0.1, "out of the water, onto the dock: %s" % bob.pos)
	duck.pressed = false
	Input.parse_input_event(duck)
	Input.flush_buffered_events()
	for node in get_children():
		node.free()


func test_bluesky_bucket() -> void:
	var items := Items.new()
	add_child(items)
	items.spawn(Items.BUCKET, 1.5, -1, Vector3.ZERO)
	items.spawn(Items.ROD, 1.0, -1, Vector3.ZERO)
	var plain := items.nodes.duplicate()
	items.set_bluesky(true)
	items.spawn(Items.BUCKET, 1.5, -1, Vector3.ZERO)
	check(items.nodes[1] != plain[1] and items.nodes[2] == plain[2], "the option swaps every bucket and nothing else")
	var sizes := [1, 3].map(func(id: int) -> Vector3: return items.nodes[id].get_child(0).get_aabb().size)
	check(sizes[0] == sizes[1] and sizes[0] != plain[1].get_child(0).get_aabb().size, "old and new buckets look the same: %s" % [sizes])
	items.set_bluesky(false)
	for node in get_children():
		node.free()


func test_lanterns_hang_slide_and_break() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new(Fleet.KETCH)
	add_child(boat)
	var items := Items.new()
	add_child(items)
	items.stock()
	var player := Player.new()
	player.name = "1"
	add_child(player)
	var lanterns := func() -> Array: return items.all.keys().filter(func(id: int) -> bool: return items.all[id].kind == Items.LANTERN)
	var run := func(seconds: float) -> void:
		for i in int(seconds * 60.0):
			items._physics_process(1.0 / 60.0)
	check(lanterns.call().size() == boat.hooks.size() and lanterns.call().all(func(id: int) -> bool: return items.all[id].hook >= 0), "every lantern starts on a hook")

	var id: int = lanterns.call()[0]
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, boat.hooks[0].z - 0.5))
	items.take(id)
	check(items.held_by(1) == items.all[id] and items.hook_free(boat, 0), "a lantern comes off its hook")
	items.hang(1)
	check(items.all[id].holder == 1, "no hanging it on a hook that is taken or out of reach")
	items.hang(0)
	check(items.all[id].hook == 0 and items.all[id].holder == 0, "and goes back on")

	boat.global_basis = Basis(Vector3.BACK, deg_to_rad(45.0))
	run.call(3.0)
	check(items.all[id].hook == 0 and boat.fire == 0.0, "a hung lantern rides out a heel")
	boat.global_basis = Basis.IDENTITY
	items.take(id)
	items.put_down()
	boat.global_basis = Basis(Vector3.BACK, deg_to_rad(23.0))
	run.call(6.0)
	check(items.all.has(id) and boat.fire == 0.0 and absf(absf(items.all[id].pos.x) - boat.deck.half_beam(items.all[id].pos.z)) < 0.05, "a slow slide leaves it against the side")
	items.move(id, 0, boat.id, Vector3(0.0, boat.deck.floor_y, 0.0))
	boat.global_basis = Basis(Vector3.BACK, deg_to_rad(42.0))
	run.call(3.0)
	check(not items.all.has(id) and boat.fire > 0.0, "a hard one breaks it and starts a fire")
	boat.global_basis = Basis(Vector3.BACK, deg_to_rad(120.0))
	boat.global_position = Vector3(3000.0, 0.5, 3000.0)
	run.call(3.0)
	check(lanterns.call().is_empty(), "a capsized boat loses its lanterns")
	for node in get_children():
		node.free()


# A boat that stops dead throws its crew and gear forward, and whoever leaves a moving boat keeps its speed.
func test_momentum() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new(Fleet.SCHOONER)
	add_child(boat)
	boat.global_position = Vector3(3000.0, 1.0, 3000.0)
	var items := Items.new()
	add_child(items)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	boat.linear_velocity = Vector3(0.0, 0.0, -4.0)
	boat.way = boat.linear_velocity
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.0))
	player.slide_vel = Vector2.ZERO
	items.spawn(Items.BUCKET, 1.5, boat.id, Vector3(0.3, boat.deck.floor_y, 2.0))
	boat.linear_velocity = Vector3(0.0, 0.0, -3.8)
	boat.step_jolt(1.0 / 60.0)
	check(player.slide_vel == Vector2.ZERO, "nobody notices a gentle slowing")
	boat.stations["tiller"] = 1
	boat.linear_velocity = Vector3.ZERO
	boat.step_jolt(1.0 / 60.0)
	check(player.slide_vel == Vector2.ZERO and items.all[1].vel.z < -3.0, "a hard stop throws loose gear forward, but not who holds a post")
	boat.stations.clear()
	boat.way = Vector3(0.0, 0.0, -4.0)
	boat.step_jolt(1.0 / 60.0)
	check(player.slide_vel.y < -3.0, "standing crew go forward, %.1f m/s" % player.slide_vel.y)
	player.respawn()
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.0))
	boat.stations["tiller"] = 1
	boat.way = Vector3(0.0, 0.0, -9.0)
	boat.step_jolt(1.0 / 60.0)
	check(boat.stations.is_empty() and player.is_flying(), "a crash tears people off their posts")
	player.respawn()
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.0))

	boat.linear_velocity = Vector3(0.0, 0.0, -4.0)
	player.slide_vel = Vector2.ZERO
	player.to_world()
	check(player.limp and absf(player.slide_vel.y + 4.0) < 0.1, "whoever falls off at speed tumbles and keeps the boat's speed")
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 1.0))
	check(player.slide_vel.length() < 0.1, "and matches it on coming back")
	var next := Boat.new()
	add_child(next)
	next.global_position = boat.global_position + Vector3.RIGHT * 2.0
	next.linear_velocity = boat.linear_velocity
	player.respawn()
	player.to_boat(boat, Player.ABOARD, Vector3(1.6, boat.deck.floor_y, 0.0))
	player.slide_vel = Vector2.ZERO
	player.leave_boat(Vector2.RIGHT)
	check(not player.limp and player.boat == next and player.state == Player.ABOARD, "stepping across at matching speed is safe")
	for node in get_children():
		node.free()


func test_tumble() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new()
	add_child(boat)
	var items := Items.new()
	add_child(items)
	var p := Player.new()
	p.name = "1"
	add_child(p)
	var dt := 1.0 / 60.0
	var at := world.dock_point(7.0, 0.0)
	var along := (world.dock_point(8.0, 0.0) - at).normalized()
	boat.global_transform = Transform3D(Basis.looking_at(along), at + Vector3.UP * 0.5)
	boat.linear_velocity = along * 2.0
	for stocky: bool in [false, true]:
		p.stocky = stocky
		p.respawn()
		p.to_boat(boat, Player.ABOARD, Vector3(0, boat.deck.floor_y, -1.0))
		p._process(dt)
		p.knock(Vector2(0, -2))
		check(not p.limp and p.state == Player.ABOARD, "a soft knock leaves the sailor on deck")
		var id := items.next_id
		items.spawn(Items.BUCKET, 1.5, -1, p.feet(), -1, p.peer)
		p.knock(Vector2(0, -6))
		check(p.limp and p.state == Player.WORLD and p.jumped, "a hard knock throws the sailor free")
		check(absf(p.slide_vel.length() - 8.0) < 0.01, "the sailor keeps the boat's speed")
		check(items.all[id].holder == 0 and absf(items.all[id].vel.dot(along) - 8.0) < 0.01, "the bucket flies out of the sailor's hand")
		var settled := false
		var bounced := false
		for i in 300:
			var before := p.vy
			p._physics_process(dt)
			p._process(dt)
			if before < 0 and p.vy > 0:
				bounced = true
			if not p.limp:
				break
			if p.still_t > 0.5 and not settled:
				settled = true
				p.jump()
				check(p.vy == 0.0 and not p.can_target(), "the sailor cannot jump or interact while down")
				check(p.camera.global_position.y > at.y, "the rolling camera stays above the dock")
				check_doll(p.body, at.y)
		check(bounced and settled, "the sailor bounces and comes to rest before rising")
		check(not p.limp and absf(p.feet().y - at.y) < 0.01, "the sailor stands on the dock within five seconds")
	for node in get_children():
		node.free()


func check_doll(f: Figure, floor_y: float) -> void:
	var d := f.doll
	var points := d.points
	for p in points:
		check(p.y >= floor_y, "the dock supports the fallen sailor at %s" % p)
	check(absf(points[Ragdoll.HIP].distance_to(points[Ragdoll.NECK]) / d.trunk - 1.0) < 0.05, "the trunk keeps its length")
	check(absf(points[Ragdoll.NECK].distance_to(points[Ragdoll.HEAD]) / d.skull - 1.0) < 0.05, "the head stays on the neck")
	for i in 2:
		var k := i * Ragdoll.SIDE
		var elbow := points[k + Ragdoll.ELBOW]
		var knee := points[k + Ragdoll.KNEE]
		check(absf(elbow.distance_to(f.shoulders[i].global_position) / (f.arm / 2.0) - 1.0) < 0.05, "the upper arm keeps its length")
		check(absf(elbow.distance_to(points[k + Ragdoll.HAND]) / (f.arm / 2.0) - 1.0) < 0.05, "the forearm keeps its length")
		check(absf(knee.distance_to(f.thighs[i].global_position) / (f.leg / 2.0) - 1.0) < 0.05, "the thigh keeps its length")
		check(absf(knee.distance_to(points[k + Ragdoll.FOOT]) / (f.leg / 2.0) - 1.0) < 0.05, "the shin keeps its length")


func test_storms() -> void:
	Sea.configure(7)
	var worst := 0.0
	for spell in 12:
		var peak := 0.0
		for s in range(0, int(Sea.SPELL), 5):
			var bad: float = Sea.storm_at(spell * Sea.SPELL + s)
			check(bad >= 0.0 and bad <= 1.0, "storm %f in range" % bad)
			check(bad == 0.0 or s >= 150, "every spell starts fair")
			peak = maxf(peak, bad)
		check(peak >= 0.45, "every spell brings some weather, worst %.2f" % peak)
		worst = maxf(worst, peak)
	check(worst > 0.95, "and some bring a thunderstorm, worst %.2f" % worst)
	var before: float = Sea.storm_at(1234.0)
	Sea.configure(7)
	check(before == Sea.storm_at(1234.0), "the same seed brings the same weather")


func test_great_seas() -> void:
	Sea.time = 100.0
	Sea.storm_override = 0.0
	check(Sea.current(Vector3.ZERO) == Vector3.ZERO, "still water in fair weather")
	Sea.storm_override = 1.0
	check(Sea.wave_scale() > 1.0, "a storm raises the sea")
	var down: Vector2 = Sea.waves[0][0]
	var top := -INF
	var breaks := 0
	for across in 40:
		var last := INF
		for step in 400:
			var at := down * step * 0.5 + down.orthogonal() * across * 12.0
			var sea: Vector2 = Sea.swell(at)
			check(last == INF or absf(sea.x - last) < 0.12, "the great seas have no cliffs, a step of %.2f" % absf(sea.x - last))
			last = sea.x
			top = maxf(top, sea.x)
			breaks += int(sea.y > 0.5)
	check(top > 0.9, "they stand tall, %.2f" % top)
	check(breaks > 160 and breaks < 3200, "some of them break, %d of 16000 spots" % breaks)
	for step in 4000:
		var at := Vector3(down.x, 0.0, down.y) * step * 0.5
		if Sea.swell(Vector2(at.x, at.z)).y > 0.9:
			check(Sea.current(at).dot(Vector3(down.x, 0.0, down.y)) > 3.0, "a breaking crest carries all before it downwind")
			break
	Sea.storm_override = null


func test_lightning() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var fire := PierFire.new()
	add_child(fire)
	fire.reset()
	var boat := Boat.new(Fleet.KETCH)
	add_child(boat)
	boat.reset(Transform3D(Basis.IDENTITY, Vector3(5000, 0.2, 5000)))
	boat.hoists.fill(1.0)
	var weather := Weather.new()
	add_child(weather)
	var hit := weather.tallest(boat.global_position + Vector3(20, 0, 0))
	check(hit.boat == boat and hit.mast == 0, "lightning takes the tallest mast around")
	check(weather.tallest(boat.global_position + Vector3(60, 0, 0)).boat == null, "but not one far off")
	boat.strike(0)
	check(boat.fire >= Boat.STRUCK and boat.sail_fires[0] > 0.0 and boat.sail_fires[1] == 0.0, "it sets fire to the boat and the sails on that mast")
	for node in get_children():
		node.free()


func test_rigging() -> void:
	for kind in Fleet.KINDS.size():
		var boat := Boat.new(kind)
		add_child(boat)
		var ropes: Rigging = boat.get_node("Visuals").rigging
		boat.hoists.fill(1.0)
		boat.trims[0] = 0.7
		boat.pulls[0] = 60.0 * boat.spec.sails[0].area
		check(ropes.sheet_sag(0, 0.7) < 0.01 and ropes.sheet_sag(0, -0.7) < 0.01, "a sheet that holds a full sail is straight")
		boat.pulls[0] = 0.0
		check(ropes.sheet_sag(0, 0.1) > 0.2, "the sheet of a sail that shakes hangs slack")
		boat.hoists.fill(0.5)
		ropes.draw(boat.angles)
		check(ropes.used > 0 and ropes.used <= ropes.multimesh.instance_count, "every rope of a slack boat fits: %d" % ropes.used)
		boat.sides.fill(1)
		boat.lines = [[Vector3.ZERO, Vector3(3, 0, 0), 4.0], [Vector3.ZERO, Vector3(-3, 0, 0), 4.0]]
		boat.parted.fill(Boat.SHEET_GONE | Boat.STARBOARD_GONE)
		ropes.draw(boat.angles)
		check(ropes.used <= ropes.multimesh.instance_count, "with parted sheets and moorings too: %d" % ropes.used)
		boat.free()


# Two direct servers stand in for Steam and the direct way in.
func test_two_ways_in() -> void:
	var both := MultiPeer.new()
	var host := SceneMultiplayer.new()
	var lines: Array[MultiplayerPeer] = [both]
	var crew: Array[SceneMultiplayer] = [host]
	for i in 2:
		var way := ENetMultiplayerPeer.new()
		check(way.create_server(Net.PORT + 1 + i) == OK, "way in %d opens" % i)
		both.add(way)
	host.multiplayer_peer = both
	for i in 2:
		var line := ENetMultiplayerPeer.new()
		line.create_client("127.0.0.1", Net.PORT + 1 + i)
		var guest := SceneMultiplayer.new()
		guest.multiplayer_peer = line
		lines.append(line)
		crew.append(guest)
	var heard: Array[Array] = [[], [], []]
	for i in 3:
		crew[i].root_path = ^"/root"
		crew[i].peer_packet.connect(func(from: int, bytes: PackedByteArray) -> void:
			heard[i].append([from, bytes.get_string_from_utf8()]))
	poll_until(crew, func() -> bool: return crew.all(func(api: SceneMultiplayer) -> bool: return api.get_peers().size() == 2))
	var a := crew[1].get_unique_id()
	var b := crew[2].get_unique_id()
	check(Array(host.get_peers()).has(a) and Array(host.get_peers()).has(b), "the host sees guests from both ways in")
	check(Array(crew[1].get_peers()).has(b) and Array(crew[2].get_peers()).has(a), "guests from different ways see each other")
	host.send_bytes("all".to_utf8_buffer())
	host.send_bytes("only b".to_utf8_buffer(), b)
	crew[1].send_bytes("a to b".to_utf8_buffer(), b)
	crew[2].send_bytes("b to host".to_utf8_buffer(), 1)
	poll_until(crew, func() -> bool: return heard[0].size() + heard[1].size() + heard[2].size() >= 5)
	check(heard[0] == [[b, "b to host"]], "the host hears a guest under its own id, got %s" % [heard[0]])
	check(heard[1] == [[1, "all"]], "the first guest hears only what is meant for it, got %s" % [heard[1]])
	check(heard[2].size() == 3 and heard[2].has([1, "all"]) and heard[2].has([1, "only b"]) and heard[2].has([a, "a to b"]),
		"the second guest hears the host and the other guest, got %s" % [heard[2]])
	lines[2].close()
	poll_until(crew.slice(0, 2), func() -> bool: return host.get_peers().size() == 1 and crew[1].get_peers().size() == 1)
	check(Array(host.get_peers()) == [a] and Array(crew[1].get_peers()) == [1], "everyone hears of a guest who left")

	# A stranger who comes in the other way under the first guest's id.
	var stranger := ENetConnection.new()
	stranger.create_host(1)
	var posing := stranger.connect_to_host("127.0.0.1", Net.PORT + 2, 3, a)
	var events := []
	poll_until(crew.slice(0, 2), func() -> bool:
		var event: int = stranger.service()[0]
		if event == ENetConnection.EVENT_CONNECT:
			posing.send(1, PackedByteArray([3]) + "fake".to_utf8_buffer(), ENetPacketPeer.FLAG_RELIABLE)
		if event != ENetConnection.EVENT_NONE:
			events.append(event)
		return event == ENetConnection.EVENT_DISCONNECT)
	host.send_bytes("still you".to_utf8_buffer(), a)
	poll_until(crew.slice(0, 2), func() -> bool: return heard[1].size() > 1)
	check(events == [ENetConnection.EVENT_CONNECT, ENetConnection.EVENT_DISCONNECT], "a stranger under a taken id is sent away, got %s" % [events])
	check(heard[0].size() == 1 and heard[1].back() == [1, "still you"] and Array(host.get_peers()) == [a], "the real guest keeps their place")

	both.full = true
	var late := ENetMultiplayerPeer.new()
	late.create_client("127.0.0.1", Net.PORT + 2)
	poll_until(crew.slice(0, 2), func() -> bool:
		if late.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
			late.poll()
		return late.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED)
	check(late.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED and Array(host.get_peers()) == [a], "a full boat sends the next guest away")
	host.multiplayer_peer.refuse_new_connections = true
	check(both.ways.all(func(way: MultiplayerPeer) -> bool: return way.refuse_new_connections), "a full boat closes both ways in")
	for line in lines:
		line.close()


func poll_until(crew: Array[SceneMultiplayer], done: Callable) -> void:
	var stop := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < stop and not done.call():
		for api in crew:
			api.poll()
		OS.delay_msec(2)


func test_gamepad() -> void:
	var world := World.new()
	add_child(world)
	world.generate(42)
	var boat := Boat.new(Fleet.DINGHY)
	add_child(boat)
	boat.global_position = Vector3(3000.0, 0.3, 3000.0)
	var items := Items.new()
	add_child(items)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	player.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 0.6))
	player.yaw = PI
	player.pitch = -0.9
	var tilt := func(axis: JoyAxis, to: float) -> void:
		var e := InputEventJoypadMotion.new()
		e.axis = axis
		e.axis_value = to
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	var press := func(button: JoyButton) -> void:
		for down: bool in [true, false]:
			var e := InputEventJoypadButton.new()
			e.button_index = button
			e.pressed = down
			Input.parse_input_event(e)
			Input.flush_buffered_events()
	var steps := func(n: int) -> void:
		for i in n:
			player._physics_process(1.0 / 60.0)

	tilt.call(JOY_AXIS_LEFT_Y, -1.0)
	steps.call(12)
	check(player.pos.z > 0.9, "the left stick walks where the player looks, z %.2f" % player.pos.z)
	tilt.call(JOY_AXIS_LEFT_Y, 0.1)
	var at := player.pos
	steps.call(5)
	check(player.pos == at, "a stick near its middle does nothing")
	press.call(JOY_BUTTON_X)
	check(boat.station_of(1) == "tiller", "x takes the post in view, got '%s'" % boat.station_of(1))
	tilt.call(JOY_AXIS_LEFT_X, 0.5)
	steps.call(1)
	check(boat.axis.get("tiller", 0.0) > 0.2 and boat.axis.tiller < 0.7, "the stick moves the tiller by degrees, %.2f" % boat.axis.get("tiller", 0.0))
	tilt.call(JOY_AXIS_LEFT_X, 0.0)
	var yaw := player.yaw
	tilt.call(JOY_AXIS_RIGHT_X, 1.0)
	steps.call(10)
	tilt.call(JOY_AXIS_RIGHT_X, 0.0)
	check(wrapf(player.yaw - yaw, -PI, PI) < -0.3, "the right stick turns the head")
	Pad.index = 1
	press.call(JOY_BUTTON_X)
	check(boat.station_of(1) == "tiller", "somebody else's pad does nothing here")
	Pad.index = 0
	press.call(JOY_BUTTON_X)
	check(boat.station_of(1) == "", "x lets go again")
	Pad.used = true
	check(Pad.words("e  raise main, jib   r  reefed") == "x  raise main, jib   y  reefed" and Pad.words("it's running. let go.") == "it's running. let go.", "advice names the buttons")
	Pad.used = false
	for node in get_children():
		node.free()


func test_second_window_finds_this_game() -> void:
	var other := ENetMultiplayerPeer.new()
	other.create_server(Net.PORT + 1)
	Net.direct = ENetMultiplayerPeer.new()
	Net.direct.create_server(Net.PORT + 1)
	check(Net.address_here() == "", "no second window while another game has the port")
	Net.add_window(0)
	check(Net.given.is_empty(), "and none opens")
	other.close()
	Net.direct.create_server(Net.PORT + 1)
	check(Net.address_here() == "127.0.0.1", "a host who listens can be joined from here")
	Net.direct.close()
	Net.direct = null
