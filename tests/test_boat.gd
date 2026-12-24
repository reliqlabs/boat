extends Node

const CREW := 75.0

var failures := 0
var boat: Boat


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", msg)


func _ready() -> void:
	Sea.waves_enabled = false
	Sea.storm_override = 0.0
	await empty_boat_floats_level()
	await bare_masts_drift_downwind()
	await centred_crew_is_stable()
	await crew_on_one_side_sinks()
	await reaches_under_sail()
	await stalls_head_to_wind()
	crouching_lowers_weight()
	await four_always_capsize_the_pram()
	await crowd_at_the_rail_only_heels_the_schooner()
	await sails_raised_at_the_mooring_capsize()
	await fire_sinks_the_boat()
	await jumping_rocks_small_boats()
	await crew_to_windward_flattens_every_rig()
	halyard_sets_one_mast()
	await reefing_tames_a_blow()
	await a_crash_pitches_a_crowded_pram()
	await fire_climbs_into_the_sails()
	await water_puts_fire_out()
	await a_whale_lands_on_it()
	await hard_hits_hole_hulls()
	await heeling_lifts_a_hole_out()
	await a_loose_gybe_breaks_the_rig()
	await a_gale_breaks_one_thing_at_a_time()
	await an_anchor_holds()
	await a_line_between_two_aboard_goes_nowhere()
	print("test_boat: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func launch(wind: Vector3, kind := Fleet.DINGHY) -> void:
	if boat:
		boat.free()
	Sea.wind_override = wind
	boat = Boat.new(kind)
	boat.position.y = 0.3
	add_child(boat)


func hoist_all(up := 1.0) -> void:
	boat.hoists.fill(up)
	boat.hoist_targets.fill(up)


# Steps the simulation, stopping early once done() is true.
func run(seconds: float, done := func() -> bool: return false) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if done.call():
			return


func roll_deg() -> float:
	return rad_to_deg(absf(atan2(boat.global_basis.x.y, boat.global_basis.y.y)))


func forward_speed() -> float:
	return -boat.global_basis.z.dot(boat.linear_velocity)


func empty_boat_floats_level() -> void:
	launch(Vector3.ZERO)
	await run(15.0)
	var y := boat.global_position.y
	check(roll_deg() < 3.0, "empty boat rolls %f deg" % roll_deg())
	check(y > 0.05 and y < 0.35, "empty boat floats at y %f" % y)
	check(boat.bilge == 0.0 and not boat.sunk, "empty boat is dry, bilge %f" % boat.bilge)


func bare_masts_drift_downwind() -> void:
	for kind: int in [Fleet.DINGHY, Fleet.SCHOONER]:
		launch(Vector3(10, 0, 0), kind)
		await run(20.0, func() -> bool: return roll_deg() >= 20.0)
		var drift := boat.linear_velocity.x
		check(drift > 0.1 and drift < 1.5, "bare %s drifts downwind at %.2f m/s" % [boat.spec.name, drift])
		check(roll_deg() < 20.0 and not boat.sunk, "bare %s heels %.1f deg" % [boat.spec.name, roll_deg()])
		launch(Vector3.ZERO, kind)
		await run(20.0)
		var speed := boat.linear_velocity.length()
		check(speed < 0.05, "bare %s moves at %.2f m/s in a calm" % [boat.spec.name, speed])


func centred_crew_is_stable() -> void:
	launch(Vector3.ZERO)
	var side := 1.0
	for z in [-0.6, 0.0, 0.6, 1.2]:
		boat.extra_loads.append([Vector3(0.2 * side, 0.75, z), CREW])
		side = -side
	await run(20.0)
	check(roll_deg() < 8.0, "centred crew rolls %f deg" % roll_deg())
	check(boat.bilge == 0.0, "centred crew stays dry, bilge %f" % boat.bilge)


func crew_on_one_side_sinks() -> void:
	launch(Vector3.ZERO)
	for z in [-0.3, 0.2, 0.7, 1.2]:
		boat.extra_loads.append([Vector3(0.7, 0.75, z), CREW])
	await run(30.0, func() -> bool: return boat.bilge > 50.0)
	check(boat.bilge > 50.0, "crew on one side floods, bilge %f" % boat.bilge)
	await run(150.0, func() -> bool: return boat.sunk)
	check(boat.sunk, "crew on one side sinks, y %f bilge %f" % [boat.global_position.y, boat.bilge])


func reaches_under_sail() -> void:
	launch(Vector3(6, 0, 0))
	boat.trims[0] = deg_to_rad(45)
	boat.sides[1] = 1
	boat.trims[1] = deg_to_rad(40)
	boat.stations["tiller"] = 1
	hoist_all()
	for z in [0.3, 0.9]:
		boat.extra_loads.append([Vector3(-0.6, 0.3, z), CREW])
	var top := [-INF]
	await run(25.0, func() -> bool:
		top[0] = maxf(top[0], forward_speed())
		return false)
	check(top[0] > 1.5, "beam reach tops out at %f m/s" % top[0])
	check(not boat.sunk, "beam reach stays afloat, bilge %f" % boat.bilge)


func stalls_head_to_wind() -> void:
	launch(Vector3(0, 0, 6))
	boat.trims[0] = deg_to_rad(5)
	boat.sides[1] = 1
	boat.trims[1] = deg_to_rad(10)
	boat.stations["tiller"] = 1
	hoist_all()
	var top := [-INF]
	await run(8.0, func() -> bool:
		top[0] = maxf(top[0], forward_speed())
		return false)
	check(top[0] < 0.5, "head to wind makes %f m/s" % top[0])


func crouching_lowers_weight() -> void:
	launch(Vector3.ZERO)
	boat.freeze = true
	boat.global_basis = Basis(Vector3.BACK, deg_to_rad(20))
	var shift := boat.crew_point(Vector3.ZERO, 0.9) - boat.crew_point(Vector3.ZERO, 0.45)
	check(Vector2(shift.x, shift.z).length() > 0.1, "standing moves weight outboard, got %s" % shift)


# People in two balanced rows, h metres of weight above the deck.
func seat(n: int, h: float, x: float) -> void:
	for i in n:
		boat.extra_loads.append([Vector3(-x if i % 2 else x, boat.deck.floor_y + h, 0.4 * (floori(i / 2.0) - 0.5)), CREW])


func capsized() -> bool:
	return boat.global_basis.y.y < 0.0


func four_always_capsize_the_pram() -> void:
	for h in [0.9, 0.45]:
		launch(Vector3.ZERO, Fleet.PRAM)
		seat(4, h, 0.15)
		# Perfectly still water would let perfect balance stand; any ripple is enough.
		boat.angular_velocity.z = 0.05
		await run(20.0, capsized)
		check(capsized() or boat.sunk, "four balanced people, weight at %.2f m, capsize the pram" % h)
	launch(Vector3.ZERO, Fleet.PRAM)
	seat(2, 0.45, 0.15)
	boat.angular_velocity.z = 0.05
	await run(20.0)
	check(roll_deg() < 5.0 and boat.bilge < 20.0, "two crouching people are fine in the pram, roll %.1f bilge %.1f" % [roll_deg(), boat.bilge])


func crowd_at_the_rail_only_heels_the_schooner() -> void:
	launch(Vector3.ZERO, Fleet.SCHOONER)
	for i in 12:
		boat.extra_loads.append([Vector3(1.4, boat.deck.floor_y + 0.9, -2.0 + 0.4 * i), CREW])
	await run(20.0)
	check(roll_deg() > 2.0 and roll_deg() < 15.0 and boat.bilge == 0.0, "twelve at the rail heel the schooner %.1f deg" % roll_deg())


func sails_raised_at_the_mooring_capsize() -> void:
	for hoist in [0.0, 1.0]:
		launch(Vector3(9, 0, 0), Fleet.PRAM)
		boat.moored = true
		for z in [-1.1, 1.1]:
			boat.lines.append([Vector3(0, boat.deck.gunwale_y, z), Vector3(-1.2, 1.0, z), 1.7])
		if hoist > 0.0:
			boat.hoist_targets.fill(1.0)
		await run(20.0, capsized)
		if hoist == 0.0:
			check(roll_deg() < 5.0 and boat.bilge == 0.0, "sails down, the moored boat lies quiet, roll %.1f" % roll_deg())
		else:
			# Its lines may hold it on its side, full of water, short of turning turtle.
			check(roll_deg() > 60.0 or boat.sunk, "sails up in a blow, the moored boat goes over, roll %.1f bilge %.0f" % [roll_deg(), boat.bilge])


func fire_sinks_the_boat() -> void:
	launch(Vector3.ZERO)
	boat.ignite(Vector3(0, boat.deck.floor_y, 0))
	await run(20.0)
	check(boat.fire > 0.5 and not boat.sunk, "the fire grows, %.2f" % boat.fire)
	await run(120.0, func() -> bool: return boat.sunk)
	check(boat.sunk, "the burnt boat sinks, burnt %.2f bilge %.0f" % [boat.burnt, boat.bilge])


# A person landing 0.3 m off centre after a jump off the dock.
func jumping_rocks_small_boats() -> void:
	var rolls := {}
	for kind in [Fleet.PRAM, Fleet.DINGHY, Fleet.SCHOONER]:
		launch(Vector3.ZERO, kind)
		await run(5.0)
		boat.extra_loads.append([Vector3(0.3, boat.deck.floor_y + 0.9, 0.0), CREW])
		boat.take_kick(Vector3(0.3, boat.deck.floor_y, 0.0), CREW * 5.0)
		var worst := [0.0]
		await run(6.0, func() -> bool:
			worst[0] = maxf(worst[0], roll_deg())
			return false)
		rolls[kind] = worst[0]
	check(rolls[Fleet.PRAM] > 60.0, "a hard landing rolls the pram over, %.0f deg" % rolls[Fleet.PRAM])
	check(rolls[Fleet.DINGHY] > 8.0 and rolls[Fleet.DINGHY] < 60.0, "the dinghy lurches but stays up, %.0f deg" % rolls[Fleet.DINGHY])
	check(rolls[Fleet.SCHOONER] < 3.0, "the schooner hardly notices, %.1f deg" % rolls[Fleet.SCHOONER])


func mean_heel(kind: int, side: float, seconds: float) -> float:
	for i in boat.trims.size():
		boat.trims[i] = deg_to_rad(45)
		if boat.is_headsail(i):
			boat.sides[i] = 1
	for i in [2, 6, 10][kind - 1]:
		boat.extra_loads.append([Vector3(side * boat.deck.half_width, boat.deck.floor_y + 0.45, 0.3 * i - 0.5), CREW])
	var sum := [0.0, 0]
	await run(seconds, func() -> bool:
		# A steady helmsman.
		var f := -boat.global_basis.z
		boat.stations["tiller"] = 1
		boat.rudder = clampf(Vector2(f.x, f.z).angle_to(Vector2(0, -1)) * 1.5, -0.6, 0.6)
		sum[0] += rad_to_deg(atan2(-boat.global_basis.x.y, boat.global_basis.y.y))
		sum[1] += 1
		return boat.sunk)
	return sum[0] / sum[1]


# On a beam reach under full sail, weight to windward must stand every boat up straighter.
func crew_to_windward_flattens_every_rig() -> void:
	for kind in [Fleet.DINGHY, Fleet.KETCH, Fleet.SCHOONER]:
		var heel := []
		for side in [0.0, -0.5]:
			launch(Vector3(6, 0, 0), kind)
			hoist_all()
			heel.append(await mean_heel(kind, side, 20.0))
			check(not boat.sunk, "the %s stays up in force 4" % boat.spec.name)
		check(heel[0] > 1.0 and heel[1] < heel[0] - 1.0, "%s: heel %.1f centred, %.1f hiked out" % [boat.spec.name, heel[0], heel[1]])
		print("%s heel in 6 m/s: %.1f centred, %.1f hiked out" % [boat.spec.name, heel[0], heel[1]])


func halyard_sets_one_mast() -> void:
	launch(Vector3.ZERO, Fleet.KETCH)
	var world := World.new()
	add_child(world)
	world.generate(42)
	var player := Player.new()
	player.name = "1"
	add_child(player)
	player.to_boat(boat, Player.ABOARD, Vector3(0, boat.deck.floor_y, boat.spec.masts[0].x))
	boat.req_reef("halyard:1")
	boat.req_reef("halyard:0")
	check(is_equal_approx(boat.hoist_targets[0], Boat.REEF) and boat.hoist_targets[1] == 0.0, "r raises only the mast in reach to a reef")
	boat.req_reef("halyard:0")
	check(boat.hoist_targets[0] == 1.0, "r shakes out the reef")
	boat.req_reef("halyard:0")
	check(is_equal_approx(boat.hoist_targets[0], Boat.REEF), "r reefs a full sail")
	boat.req_station("halyard:0")
	check(boat.hoist_targets[0] == 0.0, "e lowers a reefed sail")
	boat.req_station("halyard:0")
	check(boat.hoist_targets[0] == 1.0, "e raises full sail")
	player.free()
	world.free()


func reefing_tames_a_blow() -> void:
	for kind in [Fleet.DINGHY, Fleet.KETCH]:
		var heel := []
		for up: float in [1.0, Boat.REEF]:
			launch(Vector3(11, 0, 0), kind)
			boat.hoist_targets.fill(up)
			heel.append(await mean_heel(kind, -0.5, 15.0))
		check(not boat.sunk and not capsized(), "the reefed %s stays up in 11 m/s" % boat.spec.name)
		check(heel[1] <= heel[0] - 3.0, "%s: heel %.1f full, %.1f reefed" % [boat.spec.name, heel[0], heel[1]])


# Stopped dead at the keel, a hull with people standing in it goes over its bow; an empty one does not.
func a_crash_pitches_a_crowded_pram() -> void:
	for heads in [0, 2]:
		launch(Vector3.ZERO, Fleet.PRAM)
		await run(1.0)
		for i in heads:
			boat.extra_loads.append([Vector3(0.0, 0.9, 0.2 * i), CREW])
		var wall := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(6.0, 1.0, 1.0)
		wall.add_child(shape)
		wall.position = Vector3(0.0, boat.global_position.y + boat.deck.keel_y - 0.44, -3.0)
		add_child(wall)
		boat.linear_velocity = Vector3(0.0, 0.0, -8.0)
		boat.was = boat.linear_velocity
		var over := [0.0]
		await run(2.0, func() -> bool:
			over[0] = maxf(over[0], rad_to_deg(boat.global_basis.y.angle_to(Vector3.UP)))
			return false)
		check(over[0] > 60.0 if heads else over[0] < 45.0, "%d aboard, the crash tips it %.0f degrees" % [heads, over[0]])
		wall.free()


func fire_climbs_into_the_sails() -> void:
	launch(Vector3.ZERO)
	hoist_all()
	boat.ignite(Vector3(0.0, boat.deck.floor_y, 0.0), 0.5)
	await run(4.0)
	check(boat.sail_fires[0] > 0.0, "a fire on deck catches the sail above it")
	await run(30.0)
	check(boat.sail_burnt[0] == 1.0 and boat.sail_fires[0] == 0.0, "the sail burns away, %.2f" % boat.sail_burnt[0])
	launch(Vector3.ZERO)
	hoist_all()
	boat.sail_fires[0] = 0.5
	boat.hoist_targets.fill(0.0)
	await run(3.0)
	check(boat.sail_fires[0] == 0.0 and boat.sail_burnt[0] < 0.5, "a lowered sail smothers")


func water_puts_fire_out() -> void:
	launch(Vector3.ZERO)
	hoist_all()
	boat.ignite(Vector3.ZERO, 0.5)
	boat.sail_fires[0] = 0.6
	var buckets := 0
	while boat.douse():
		buckets += 1
	check(not boat.ablaze() and buckets >= 5, "enough buckets put out hull and sails, %d" % buckets)
	boat.ignite(Vector3.ZERO, 0.5)
	boat.extra_loads.append([Vector3(boat.deck.half_width, 0.3, 0.0), 260.0])
	await run(6.0, func() -> bool: return boat.fire == 0.0)
	check(boat.fire == 0.0, "so does a sea that comes in over the side, %.2f with %.0f kg aboard" % [boat.fire, boat.bilge])
	Sea.storm_override = 0.7
	launch(Vector3.ZERO)
	boat.ignite(Vector3.ZERO, 0.5)
	await run(10.0)
	check(boat.fire < 0.5, "heavy rain holds a fire down, %.2f" % boat.fire)
	check(boat.bilge > 1.0, "and has to be bailed, %.1f kg" % boat.bilge)
	Sea.storm_override = 0.0


func a_whale_lands_on_it() -> void:
	for kind: int in [Fleet.PRAM, Fleet.DINGHY, Fleet.KETCH, Fleet.SCHOONER]:
		launch(Vector3.ZERO, kind)
		await run(1.0)
		Sea.time = 0.0  # too early for a leap of its own
		var whale := Whale.new()
		add_child(whale)
		whale.breach(whale.ambush(boat, PI / 2.0), PI / 2.0)
		var worst := [0.0, 0.0]
		await run(Whale.BOIL + Whale.GONE, func() -> bool:
			worst[0] = maxf(worst[0], rad_to_deg(boat.global_basis.y.angle_to(Vector3.UP)))
			worst[1] = maxf(worst[1], boat.linear_velocity.length())
			return false)
		check(worst[0] > 80.0 and worst[1] < 15.0, "a whale rolls the %s over: %.0f degrees, %.1f m/s" % [boat.spec.name, worst[0], worst[1]])
		check(holes(boat) > 0.0, "and stoves her in")
		# It comes down between the ketch's masts.
		var gone := Array(boat.downed).count(1)
		check((gone == 0) == (kind == Fleet.KETCH), "and takes the masts it lands on, %d of the %s's" % [gone, boat.spec.name])
		whale.free()


func holes(b: Boat) -> float:
	return Array(b.gaps).reduce(func(sum: float, gap: float) -> float: return sum + gap)


# The boat runs into something at this speed, turned this far (deg) from straight at it.
func ram(kind: int, speed: float, target: PhysicsBody3D, off := 0.0) -> void:
	launch(Vector3.ZERO, kind)
	boat.rotation.y = deg_to_rad(off)
	add_child(target)
	target.position = Vector3(0, target.position.y, 0) + Vector3.FORWARD * (boat.deck.half_length + 1.5)
	await run(0.5)
	boat.linear_velocity = Vector3.FORWARD * speed
	boat.was = boat.linear_velocity
	await run(3.0)


func quay() -> StaticBody3D:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(40.0, 4.0, 1.0)
	wall.add_child(shape)
	return wall


func hard_hits_hole_hulls() -> void:
	for speed: float in [1.0, 3.5]:
		var other := Boat.new(Fleet.DINGHY)
		other.rotation.y = PI / 2.0
		other.position.y = 0.3
		await ram(Fleet.SCHOONER, speed, other)
		check((holes(other) > 0.0) == (speed > 2.0) and holes(boat) == 0.0, "a schooner at %.1f m/s: %.2f m of holes in the dinghy, %.2f in her" % [speed, holes(other), holes(boat)])
		other.free()
	for turn: Array in [[0.0, true], [70.0, false]]:
		var wall := quay()
		await ram(Fleet.DINGHY, 3.0, wall, turn[0])
		check((holes(boat) > 0.0) == turn[1], "a dinghy hits a quay at 3 m/s, %.0f degrees off: %.2f m of holes" % [turn[0], holes(boat)])
		wall.free()


func heeling_lifts_a_hole_out() -> void:
	var water := []
	for side: float in [0.0, 0.6]:
		launch(Vector3.ZERO)
		for z in [-0.2, 0.4]:
			boat.extra_loads.append([Vector3(side * boat.deck.half_width, 0.3, z), CREW])
		await run(3.0)
		boat.damage.stave(Vector3(-0.1, 0.0, -0.5), Vector3.BACK, 2.5)
		await run(20.0)
		water.append(boat.bilge)
	check(water[0] > 100.0 and water[1] < 5.0, "a holed dinghy takes %.0f kg level, %.0f kg with the crew across from the hole" % water)


# Running before the wind, the helm goes over and the stern through the wind.
func a_loose_gybe_breaks_the_rig() -> void:
	for out: float in [80.0, 12.0]:
		launch(Vector3(0, 0, -11.5), Fleet.KETCH)
		boat.rotation.y = 0.25
		for z in [-0.5, 0.0, 0.5, 1.0]:
			boat.extra_loads.append([Vector3(0, 0.3, z), CREW])
		boat.hoist_targets.fill(1.0)
		boat.trims.fill(deg_to_rad(80.0))
		boat.stations["sheet:0"] = 5
		var course := [0.25]
		var steer := func() -> bool:
			boat.stations["tiller"] = 1
			boat.rudder = clampf(-1.6 * wrapf(course[0] - boat.global_rotation.y, -PI, PI) + 0.9 * boat.angular_velocity.y, -0.6, 0.6)
			return false
		await run(8.0, steer)
		boat.trims[0] = deg_to_rad(out)
		boat.trims[1] = deg_to_rad(out)
		await run(1.0, steer)
		check(boat.lost("sheet:0") == "" and boat.lost("sheet:1") == "", "she runs before a fresh wind unharmed")
		course[0] = -0.5
		await run(6.0, steer)
		var gone := boat.lost("sheet:0") + boat.lost("sheet:1")
		check((gone != "") == (out > 45.0), "a gybe with the sheets at %.0f degrees: %s" % [out, gone])
		if out > 45.0:
			check(not boat.stations.has("sheet:0"), "whoever held the sheet has nothing left to hold")


func a_gale_breaks_one_thing_at_a_time() -> void:
	launch(Vector3.ZERO, Fleet.SCHOONER)
	hoist_all()
	boat.sides.fill(1)
	var blow := func(seconds: float) -> int:
		for n in ceili(seconds * 60.0):
			for i in boat.pulls.size():
				boat.pulls[i] = 0.0 if boat.parted[i] or boat.downed[boat.spec.sails[i].mast] else boat.spec.sails[i].area * Damage.SHEET * 1.1
			boat.damage.strain(1.0 / 60.0)
		return Array(boat.downed).count(1) + boat.parted.size() - Array(boat.parted).count(0)
	check(blow.call(0.01) == 1, "a wind too strong for all of her rig breaks one thing first")
	check(blow.call(Damage.RESPITE * 0.8) == 1, "the crew gets a moment to save the rest")
	check(blow.call(Damage.RESPITE * 0.5) == 2, "and loses more if it does nothing")
	launch(Vector3.ZERO)
	hoist_all(Boat.REEF)
	boat.pulls[0] = boat.spec.sails[0].area * Boat.REEF * Damage.MAST * 1.3
	boat.damage.strain(1.0 / 60.0)
	check(boat.lost("halyard:0") == "", "a reefed mast stands what a full sail would not")
	boat.damage.fell(0)
	check(boat.hoists[0] == 0.0 and boat.post_prompt("halyard:0") == "the mast is gone.", "a mast that is gone sets no sail")


# Reeling in someone aboard the same boat must not sail her; someone ashore does tow her.
func a_line_between_two_aboard_goes_nowhere() -> void:
	var way := []
	for aboard: bool in [true, false]:
		launch(Vector3.ZERO, Fleet.KETCH)
		var crew: Array[Player] = []
		for i in 2:
			var p := Player.new()
			p.name = str(50 + i)
			p.process_mode = Node.PROCESS_MODE_DISABLED
			add_child(p)
			p.to_boat(boat, Player.ABOARD, Vector3(0.0, boat.deck.floor_y, 2.0 - 4.0 * i))
			crew.append(p)
		await run(3.0)
		var start := boat.global_position
		if not aboard:
			crew[1].state = Player.WORLD
			crew[1].pos = start + Vector3(0, 1, -30)
		crew[0].snagged = crew[1].peer
		crew[0].tension = 500.0
		crew[0].bobber = crew[1].feet() + Vector3.UP * crew[1].chest()
		await run(3.0, func() -> bool:
			crew[0].bobber = crew[1].feet() + Vector3.UP * crew[1].chest()
			return false)
		way.append((boat.global_position - start).length())
		for p in crew:
			p.free()
	check(way[0] < 0.1 and way[1] > 0.5, "she moves %.2f m with both aboard, %.2f m toward one ashore" % way)


func an_anchor_holds() -> void:
	launch(Vector3(8, 0, 0), Fleet.DINGHY)
	var world := World.new()
	add_child(world)
	world.generate(42)
	boat.global_position = Vector3(5000, 0.3, 5000)
	boat.force_update_transform()
	boat.tie_up()
	check(not boat.moored, "no anchor finds the ground in the open sea")
	var isl: Dictionary = world.islands[1]
	var at: Vector2 = isl.pos - isl.out * isl.r * 1.5
	boat.global_position = Vector3(at.x, 0.3, at.y)
	boat.force_update_transform()
	boat.tie_up()
	check(boat.moored and boat.anchored() and boat.post_prompt("moor") == "e  raise anchor", "near an island one does")
	await run(40.0)
	var gone := Vector2(boat.global_position.x, boat.global_position.z).distance_to(at)
	check(boat.anchored() and gone > 2.0 and gone < 16.0, "she swings to it in 8 m/s, %.1f m off" % gone)
	boat.linear_velocity = Vector3(12, 0, 0)
	await run(3.0)
	check(not boat.moored and boat.lines.is_empty(), "a hard enough pull parts the line")
	world.free()
