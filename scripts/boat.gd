class_name Boat extends RigidBody3D

const HULL_MASS := 110.0
const MAX_RUDDER := deg_to_rad(35.0)
const SWING := deg_to_rad(240.0)  # rad/s, how fast the boom and jib cross the boat
const JIB_MIN := deg_to_rad(10.0)
const JIB_MAX := deg_to_rad(80.0)
const RUDDER_AT := Vector3(0, -0.5, 1.95)
const BOW_CLEAT := Vector3(0, 0.2, -1.8)
const MOORING_SCOPE := 3.0

static var instance: Boat

var net_pos := Vector3.ZERO
var net_rot := Quaternion.IDENTITY
var sea_time := 0.0:
	set(value):
		sea_time = value
		if not is_multiplayer_authority() and absf(Sea.time - value) > 0.25:
			Sea.time = value
var rudder := 0.0  # blade angle, rad
var main_trim := deg_to_rad(40.0)  # sheet limit
var boom := 0.0
var jib_side := 0  # -1 port sheet cleated, +1 starboard, 0 released
var jib_trim := JIB_MAX
var jib_angle := 0.0
var board := 1.0  # 0 up .. 1 down
var bilge := 0.0  # kg of water aboard
var moored := false
var bollard := Vector3.ZERO
var stations := {}  # station name -> peer id
var fish := []  # [id, species, mass, pos (boat-local), carrier peer id or 0]
var best := []  # [species, mass] of the heaviest fish landed this run
var aw_angle := 0.0  # apparent wind flag angle at the mast
var sunk := false

# Host only from here on.
var axis := {}  # station name -> input in [-1, 1]
var board_target := 1.0
var extra_loads := []  # [local_point, mass]; tests and debugging
var sink_t := 0.0


func _init() -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.4, 0.45, 3.6)
	var hull := CollisionShape3D.new()
	hull.name = "Hull"
	hull.shape = shape
	hull.position.y = -0.02
	add_child(hull)
	mass = HULL_MASS
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.1, 0)
	inertia = Vector3(210, 160, 100)
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = 0.0
	add_child(Sync.make("SyncFast", 0.05, ["net_pos", "net_rot", "sea_time", "rudder", "main_trim", "boom", "jib_trim", "jib_angle", "bilge", "aw_angle"]))
	add_child(Sync.make("SyncSlow", 0.2, ["jib_side", "board", "moored", "bollard", "stations", "fish", "best", "sunk"]))


func _enter_tree() -> void:
	instance = self


# Clients call this once their peer is open: the body becomes a puppet of net_pos and net_rot.
func follow_host() -> void:
	freeze_mode = FREEZE_MODE_KINEMATIC
	freeze = true


# shortcut: no physics interpolation, enable it and read get_global_transform_interpolated() if motion judders above 60 fps
func _process(delta: float) -> void:
	if is_multiplayer_authority():
		return
	var target := Transform3D(Basis(net_rot), net_pos)
	if global_position.distance_to(net_pos) > 10.0:
		global_transform = target
	else:
		global_transform = global_transform.interpolate_with(target, 1.0 - exp(-12.0 * delta))


# Host only: puts a fresh boat at the start of a run.
func reset(at: Transform3D, tie_to: Vector3) -> void:
	freeze = false
	global_transform = at
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	rudder = 0.0
	main_trim = deg_to_rad(40.0)
	boom = 0.0
	jib_side = 0
	jib_trim = JIB_MAX
	jib_angle = 0.0
	board = 1.0
	board_target = 1.0
	bilge = 0.0
	stations = {}
	fish = []
	best = []
	axis = {}
	sunk = false
	sink_t = 0.0
	bollard = tie_to
	moored = true


func point_velocity(p: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(p - to_global(center_of_mass))


# Height goes along the boat's up axis, so standing crew lean outboard as the boat heels.
func crew_point(local_pos: Vector3, h: float) -> Vector3:
	return to_global(local_pos + Vector3.UP * h)


func holds_station(id: int) -> bool:
	return stations.values().has(id)


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority() or freeze:
		return
	step_controls(dt)
	step_loads()
	Hydro.step(self, dt)
	step_lines()
	foil(Vector3(0, -0.7, -0.35), 0.0, 0.03 + 0.27 * board)
	foil(RUDDER_AT, rudder, 0.1)
	step_sails(dt)
	step_mooring()
	step_sinking(dt)
	net_pos = global_position
	net_rot = global_basis.get_rotation_quaternion()
	sea_time = Sea.time


func step_controls(dt: float) -> void:
	if stations.has("tiller"):
		# A real tiller: pushed to starboard, the boat turns to port.
		rudder = clampf(rudder - axis.get("tiller", 0.0) * deg_to_rad(50) * dt, -MAX_RUDDER, MAX_RUDDER)
	else:
		var flow := water_flow(to_global(RUDDER_AT))
		if flow.length() > 0.1:
			rudder = move_toward(rudder, clampf(Rig.flag_angle(flow), -MAX_RUDDER, MAX_RUDDER), deg_to_rad(90) * dt)

	var a: float = axis.get("main", 0.0)
	main_trim = clampf(main_trim - a * deg_to_rad(25 if a > 0.0 else 45) * dt, deg_to_rad(5), deg_to_rad(85))

	step_jib_sheet(axis.get("jib_p", 0.0), -1, dt)
	step_jib_sheet(axis.get("jib_s", 0.0), 1, dt)

	board = move_toward(board, board_target, dt)


func step_jib_sheet(a: float, side: int, dt: float) -> void:
	if a > 0.0 and jib_side != -side:
		jib_side = side
		jib_trim = maxf(JIB_MIN, jib_trim - deg_to_rad(25) * dt)
	elif a < 0.0 and jib_side == side:
		jib_trim += deg_to_rad(45) * dt
		if jib_trim >= JIB_MAX:
			jib_trim = JIB_MAX
			jib_side = 0


# [world_point, mass] of everything aboard.
func gather_loads() -> Array:
	var loads := []
	var crew_points := {}
	for p: Player in get_tree().get_nodes_in_group("players"):
		if p.state != Player.ABOARD and p.state != Player.CLIMB:
			continue
		var id := p.name.to_int()
		var low := p.crouch or p.state == Player.CLIMB or holds_station(id)
		crew_points[id] = crew_point(p.pos, 0.45 if low else 0.9)
		loads.append([crew_points[id], Player.MASS])
	for f in fish:
		loads.append([crew_points.get(f[4], crew_point(f[3], 0.1)), f[2]])
	# Bilge water runs to the low side.
	var low_side := Vector3(clampf(-global_basis.x.y * 3.0, -0.6, 0.6), -0.05, clampf(-global_basis.z.y * 4.0, -1.2, 1.2))
	loads.append([to_global(low_side), bilge])
	for e in extra_loads:
		loads.append([to_global(e[0]), e[1]])
	return loads


func step_loads() -> void:
	var total := HULL_MASS
	var com := to_global(center_of_mass)
	for l in gather_loads():
		total += l[1]
		apply_torque((l[0] - com).cross(Vector3.DOWN * l[1] * 9.8))
	mass = total


func step_lines() -> void:
	for p: Player in get_tree().get_nodes_in_group("players"):
		if p.state == Player.ABOARD and p.tension > 0.0 and p.bobber.is_finite():
			var rod := crew_point(p.pos, 1.2)
			apply_force((p.bobber - rod).normalized() * clampf(p.tension, 0.0, 1500.0), rod - global_position)


# Water velocity relative to the boat at a world point, in boat-local axes.
func water_flow(p: Vector3) -> Vector3:
	return global_basis.inverse() * -point_velocity(p)


func foil(local_pt: Vector3, chord: float, area: float) -> void:
	var p := to_global(local_pt)
	var wet := clampf((Sea.height(p.x, p.z) - p.y) / 0.4, 0.0, 1.0)
	if wet == 0.0:
		return
	apply_force(global_basis * Rig.plate_force(water_flow(p), chord, area * wet, 1000.0, Rig.FOIL), p - global_position)


# Applies the sail's force at its centre of effort and returns the angle it would luff at.
func sail(pivot: Vector3, ce_height: float, ce_dist: float, angle: float, area: float) -> float:
	var p := to_global(pivot + Vector3(sin(angle) * ce_dist, ce_height, cos(angle) * ce_dist))
	var flow: Vector3 = global_basis.inverse() * (Sea.wind(p) - point_velocity(p))
	apply_force(global_basis * Rig.plate_force(flow, angle, area, 1.225, Rig.SAIL), p - global_position)
	return Rig.flag_angle(flow)


func step_sails(dt: float) -> void:
	aw_angle = sail(Vector3(0, 0, -0.7), 2.3, 0.85, boom, 6.0)
	boom = move_toward(boom, clampf(aw_angle, -main_trim, main_trim), SWING * dt)

	var target := sail(Vector3(0, 0, -1.85), 1.7, 0.6, jib_angle, 2.0)
	if jib_side > 0:
		target = clampf(target, JIB_MIN, jib_trim)
	elif jib_side < 0:
		target = clampf(target, -jib_trim, -JIB_MIN)
	jib_angle = wrapf(jib_angle + clampf(wrapf(target - jib_angle, -PI, PI), -SWING * dt, SWING * dt), -PI, PI)


func step_mooring() -> void:
	if not moored:
		return
	var cleat := to_global(BOW_CLEAT)
	var d := bollard - cleat
	var stretch := d.length() - MOORING_SCOPE
	if stretch > 0.0:
		var n := d.normalized()
		apply_force(n * (2000.0 * stretch - 400.0 * point_velocity(cleat).dot(n)), cleat - global_position)


func step_sinking(dt: float) -> void:
	var under: bool = global_position.y < Sea.height(global_position.x, global_position.z) - 1.5
	sink_t = sink_t + dt if under else 0.0
	sunk = sunk or sink_t > 3.0
	if sunk and global_position.y < -30.0:
		freeze = true
