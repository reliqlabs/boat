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
	await empty_boat_floats_level()
	await centred_crew_is_stable()
	await crew_on_one_side_sinks()
	await reaches_under_sail()
	await stalls_head_to_wind()
	crouching_lowers_weight()
	print("test_boat: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func launch(wind: Vector3) -> void:
	if boat:
		boat.free()
	Sea.wind_override = wind
	boat = Boat.new()
	boat.position.y = 0.3
	add_child(boat)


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
	boat.main_trim = deg_to_rad(45)
	boat.jib_side = 1
	boat.jib_trim = deg_to_rad(40)
	boat.stations["tiller"] = 1
	for z in [0.3, 0.9]:
		boat.extra_loads.append([Vector3(-0.45, 0.3, z), CREW])
	var top := [-INF]
	await run(25.0, func() -> bool:
		top[0] = maxf(top[0], forward_speed())
		return false)
	check(top[0] > 1.5, "beam reach tops out at %f m/s" % top[0])
	check(not boat.sunk, "beam reach stays afloat, bilge %f" % boat.bilge)


func stalls_head_to_wind() -> void:
	launch(Vector3(0, 0, 6))
	boat.main_trim = deg_to_rad(5)
	boat.jib_side = 1
	boat.jib_trim = deg_to_rad(10)
	boat.stations["tiller"] = 1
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
