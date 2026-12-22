class_name Boat extends RigidBody3D

const HULL_MASS := 110.0
const MAX_RUDDER := deg_to_rad(35.0)
const SWING := deg_to_rad(240.0)  # rad/s, how fast the boom and jib cross the boat in a full breeze
const SWING_WIND := 5.0  # m/s of apparent wind for full swing speed; light air must not flog the boom
const JIB_MIN := deg_to_rad(10.0)
const JIB_MAX := deg_to_rad(80.0)
const RUDDER_AT := Vector3(0, -0.5, 1.95)
const BOW_CLEAT := Vector3(0, 0.2, -1.8)
const MOORING_SCOPE := 3.0
const MOORING_REACH := 6.0
const STATIONS := {  # boat-local (x, z)
	"tiller": Vector2(0, 1.45),
	"main": Vector2(0, 0.7),
	"jib_p": Vector2(-0.5, -0.4),
	"jib_s": Vector2(0.5, -0.4),
	"board": Vector2(0, -0.2),
	"moor": Vector2(0, -1.5),
}
const HELD := ["tiller", "main", "jib_p", "jib_s"]
const REACH := 1.5
const SCOOP := 4.0  # kg
const FISH_REACH := 1.6
const MAX_FISH := 24  # keeps the sync packet under one MTU
const KNOCK_SPEED := 6.0
const BY_THE_LEE := deg_to_rad(165.0)  # the boom keeps its side until the wind is past this on the other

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
var knocked_at := {}  # peer id -> Sea.time
var bailed_at := {}  # peer id -> Sea.time
var next_fish_id := 1
var fish_vel := {}  # fish id -> boat-local (x, z) velocity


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
	center_of_mass = Vector3(0, -0.2, 0)
	inertia = Vector3(210, 160, 100)
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = 0.0
	var visuals := BoatVisuals.new()
	visuals.name = "Visuals"
	add_child(visuals)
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
	# Reach the physics server now; from an input event it would first overwrite this with the old position.
	force_update_transform()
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
	knocked_at = {}
	bailed_at = {}
	fish_vel = {}
	sunk = false
	sink_t = 0.0
	bollard = tie_to
	moored = true


func point_velocity(p: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(p - to_global(center_of_mass))


# Height goes along the boat's up axis, so standing crew lean outboard as the boat heels.
func crew_point(local_pos: Vector3, h: float) -> Vector3:
	return to_global(local_pos + Vector3.UP * h)


# The station a peer holds, or "".
func station_of(id: int) -> String:
	var held = stations.find_key(id)
	return held if held else ""


# The peer's player if it is standing on the boat, else null.
func crew(id: int) -> Player:
	for p: Player in get_tree().get_nodes_in_group("players"):
		if p.name.to_int() == id and p.state == Player.ABOARD:
			return p
	return null


# The crew member behind the current RPC. Null off the host, so no peer can drive another's copy.
func caller() -> Player:
	if not multiplayer.is_server():
		return null
	var id := multiplayer.get_remote_sender_id()
	return crew(id if id != 0 else multiplayer.get_unique_id())


func bollard_in_reach() -> Vector3:
	return World.instance.nearest_bollard(to_global(BOW_CLEAT), MOORING_REACH)


@rpc("any_peer", "call_local", "reliable")
func req_station(station: String) -> void:
	var p := caller()
	if not p or not STATIONS.has(station) or STATIONS[station].distance_to(Vector2(p.pos.x, p.pos.z)) > REACH:
		return
	var id := p.name.to_int()
	if station == "board":
		board_target = 1.0 - board_target
	elif station == "moor":
		var tie := bollard_in_reach()
		if moored:
			moored = false
		elif tie.is_finite():
			bollard = tie
			moored = true
	elif stations.get(station) == id:
		release_station(station)
	elif not stations.has(station) and station_of(id) == "":
		stations[station] = id


@rpc("any_peer", "call_local", "unreliable_ordered")
func station_axis_in(station: String, v: float) -> void:
	var p := caller()
	if p and stations.get(station) == p.name.to_int():
		axis[station] = clampf(v, -1.0, 1.0)


func release_station(station: String) -> void:
	stations.erase(station)
	axis.erase(station)


# The fish a peer carries, or [].
func carried_by(id: int) -> Array:
	for f in fish:
		if f[4] == id:
			return f
	return []


@rpc("any_peer", "call_local", "reliable")
func land_fish(species: int, kg: float) -> void:
	var p := caller()
	if not p or species < 0 or species >= Fish.KINDS.size() or not is_finite(kg):
		return
	kg = clampf(kg, Fish.KINDS[species].min, Fish.KINDS[species].max)
	if fish.size() >= MAX_FISH:
		var loose := fish.filter(func(f: Array) -> bool: return f[4] == 0)
		if loose.is_empty():
			return
		fish.erase(loose.reduce(func(a: Array, f: Array) -> Array: return f if f[2] < a[2] else a))
	fish.append([next_fish_id, species, kg, Vector3(p.pos.x * 0.6, Deck.FLOOR_Y, p.pos.z), 0])
	next_fish_id += 1
	if best.is_empty() or kg > best[1]:
		best = [species, kg]


@rpc("any_peer", "call_local", "reliable")
func pick_fish(id: int) -> void:
	var p := caller()
	if not p or carried_by(p.name.to_int()):
		return
	for f in fish:
		if f[0] == id and f[4] == 0 and p.pos.distance_to(f[3]) <= FISH_REACH:
			f[4] = p.name.to_int()


# Dropping one over the side throws it back.
@rpc("any_peer", "call_local", "reliable")
func drop_fish() -> void:
	var p := caller()
	var f := carried_by(p.name.to_int()) if p else []
	if f:
		f[3] = p.pos + Vector3.FORWARD.rotated(Vector3.UP, p.yaw) * 0.8
		f[4] = 0
		fish_vel.erase(f[0])


# Loose fish slide with the deck and go over the edge. Carried fish are lost with their carrier.
func step_fish(dt: float) -> void:
	for i in range(fish.size() - 1, -1, -1):
		var f: Array = fish[i]
		if f[4] != 0:
			var p := crew(f[4])
			if p:
				f[3] = p.pos
			else:
				fish.remove_at(i)
			continue
		var res := Deck.slide_step(Vector2(f[3].x, f[3].z), fish_vel.get(f[0], Vector2.ZERO), global_basis, dt)
		f[3] = Vector3(res[0].x, Deck.FLOOR_Y, res[0].y)
		fish_vel[f[0]] = res[1]
		if not Deck.contains(f[3].x, f[3].z):
			fish.remove_at(i)
			fish_vel.erase(f[0])


# Host only: a crew member who disconnects leaves their fish on deck.
func release_fish(id: int) -> void:
	var f := carried_by(id)
	if f:
		f[4] = 0


# Host only: frees stations whose holder left or went overboard.
func drop_absent_crew() -> void:
	for station: String in stations.keys():
		if not crew(stations[station]):
			release_station(station)


@rpc("any_peer", "call_local", "reliable")
func bail() -> void:
	var p := caller()
	if not p or Sea.time - bailed_at.get(p.name, -INF) < 0.7:
		return
	bailed_at[p.name] = Sea.time
	bilge = maxf(0.0, bilge - SCOOP)


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority() or freeze:
		return
	step_controls(dt)
	step_fish(dt)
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
		var low := p.crouch or p.state == Player.CLIMB or station_of(id) != ""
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


# Applies the sail's force at its centre of effort and returns the apparent wind there, in boat-local axes.
func sail(pivot: Vector3, ce_height: float, ce_dist: float, angle: float, area: float) -> Vector3:
	var p := to_global(pivot + Vector3(sin(angle) * ce_dist, ce_height, cos(angle) * ce_dist))
	var flow: Vector3 = global_basis.inverse() * (Sea.wind(p) - point_velocity(p))
	apply_force(global_basis * Rig.plate_force(flow, angle, area, 1.225, Rig.SAIL), p - global_position)
	return flow


func step_sails(dt: float) -> void:
	# Sails are down while moored, or the boat sails around its own bollard and capsizes.
	var hoisted := 0.0 if moored else 1.0
	var flow := sail(Vector3(0, 0, -0.7), 2.3, 0.85, boom, 6.0 * hoisted)
	aw_angle = Rig.flag_angle(flow)
	var swing := SWING * minf(flow.length() / SWING_WIND, 1.0) * dt
	var prev_boom := boom
	var push := absf(aw_angle) * signf(boom) if absf(aw_angle) > BY_THE_LEE and boom != 0.0 else aw_angle
	boom = move_toward(boom, clampf(push, -main_trim, main_trim) * hoisted, swing)
	if absf(boom - prev_boom) / dt > deg_to_rad(120):
		knock_crew(prev_boom)

	flow = sail(Vector3(0, 0, -1.85), 1.7, 0.6, jib_angle, 2.0 * hoisted)
	swing = SWING * minf(flow.length() / SWING_WIND, 1.0) * dt
	var target := Rig.flag_angle(flow)
	if jib_side > 0:
		target = clampf(target, JIB_MIN, jib_trim)
	elif jib_side < 0:
		target = clampf(target, -jib_trim, -JIB_MIN)
	jib_angle = wrapf(jib_angle + clampf(wrapf(target - jib_angle, -PI, PI), -swing, swing), -PI, PI)


# Throws standing crew caught by the boom as it swept from one angle to the current one.
func knock_crew(from: float) -> void:
	for p: Player in get_tree().get_nodes_in_group("players"):
		var id := p.name.to_int()
		if p.state != Player.ABOARD or p.crouch or station_of(id) != "" or Sea.time - knocked_at.get(p.name, -INF) < 1.5:
			continue
		var rel := Vector2(p.pos.x, p.pos.z + 0.7)
		var ang := atan2(rel.x, rel.y)
		if rel.length() > 0.3 and rel.length() < 2.2 and ang >= minf(from, boom) and ang <= maxf(from, boom):
			knocked_at[p.name] = Sea.time
			p.knock.rpc_id(id, Vector2(cos(ang), -sin(ang)) * signf(boom - from) * KNOCK_SPEED)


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
