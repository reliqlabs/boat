class_name Boat extends RigidBody3D

const MAX_RUDDER := deg_to_rad(35.0)
const SWING := deg_to_rad(240.0)  # rad/s, how fast the boom and jib cross the boat in a full breeze
const SWING_WIND := 5.0  # m/s of apparent wind for full swing speed; light air must not flog the boom
const BY_THE_LEE := deg_to_rad(165.0)  # the boom keeps its side until the wind is past this on the other
const JIB_MIN := deg_to_rad(10.0)
const JIB_MAX := deg_to_rad(80.0)
const HOIST_TIME := 2.0
const LINE_REACH := 4.0  # m from a cleat to the pier
const SHOVE := 0.6  # m/s
const HELD := ["tiller", "main", "jib_p", "jib_s"]
const REACH := 1.5
const SCOOP := 4.0  # kg
const KNOCK_SPEED := 6.0
const MAX_KICK := 900.0  # N s, a person landing at 12 m/s
const HEAD_HEIGHT := 1.7  # a boom higher than this above the deck clears everyone
const FIRE_GROWTH := 1.0 / 25.0  # per s
const BURN_RATE := 1.0 / 60.0  # per s, fully ablaze
const DOUSE := 0.12  # fire put out by one bucket

static var fleet: Array[Boat] = []

var id := 0  # index in fleet, the same on every peer
var spec: Dictionary
var deck: Deck
var hydro: Hydro
var size: float  # length relative to the 3.8 m dinghy the rig is drawn for
var hull_inertia: Vector3
var places := {}  # station name -> boat-local (x, z)

var net_pos := Vector3.ZERO
var net_rot := Quaternion.IDENTITY
var rudder := 0.0  # blade angle, rad
var main_trim := 0.0  # sheet limit
var boom := 0.0
var hoist := 0.0  # sails: 0 down .. 1 up
var jib_side := 0  # -1 port sheet cleated, +1 starboard, 0 released
var jib_trim := 0.0
var jib_angle := 0.0
var board := 1.0  # 0 up .. 1 down
var bilge := 0.0  # kg of water aboard
var moored := false
var stations := {}  # station name -> peer id
var aw_angle := 0.0  # apparent wind flag angle at the mast
var fire := 0.0  # 0 out .. 1 fully ablaze
var fire_at := Vector3.ZERO  # boat-local
var burnt := 0.0  # 0 sound .. 1 burnt through
var sunk := false

# Host only from here on.
var axis := {}  # station name -> input in [-1, 1]
var board_target := 1.0
var hoist_target := 0.0
var lines := []  # mooring lines: [cleat (boat-local), tie (world), scope]
var extra_loads := []  # [local_point, mass]; tests and debugging
var sink_t := 0.0
var knocked_at := {}  # peer id -> Sea.time
var bailed_at := {}  # peer id -> Sea.time


func _init(kind := Fleet.DINGHY) -> void:
	spec = Fleet.KINDS[kind]
	deck = Deck.new(spec.length, spec.beam, spec.depth)
	hydro = Hydro.new(deck, spec.depth, spec.mass)
	size = spec.length / 3.8
	places = {
		"tiller": Vector2(0, 1.45) * size,
		"main": Vector2(0, 0.7) * size,
		"board": Vector2(0, -0.2) * size,
		"halyard": Vector2(0, -0.7) * size,
		"moor": Vector2(0, -1.5) * size,
	}
	if spec.jib > 0.0:
		places["jib_p"] = Vector2(-0.67 * deck.half_width, -0.4 * size)
		places["jib_s"] = Vector2(0.67 * deck.half_width, -0.4 * size)

	var shape := BoxShape3D.new()
	shape.size = Vector3(spec.beam * 0.93, deck.gunwale_y - deck.keel_y, spec.length * 0.95)
	var hull := CollisionShape3D.new()
	hull.name = "Hull"
	hull.shape = shape
	hull.position.y = (deck.gunwale_y + deck.keel_y) / 2.0
	add_child(hull)
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.2 * spec.depth, 0)
	hull_inertia = Vector3(0.132 * spec.length ** 2, 0.1 * spec.length ** 2, 0.404 * spec.beam ** 2) * spec.mass
	mass = spec.mass
	inertia = hull_inertia
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = DAMP_MODE_REPLACE
	angular_damp = 0.0
	clear_state()
	var visuals := BoatVisuals.new()
	visuals.name = "Visuals"
	add_child(visuals)
	add_child(Sync.make("SyncFast", 0.05, ["net_pos", "net_rot", "rudder", "main_trim", "boom", "hoist", "jib_trim", "jib_angle", "bilge", "aw_angle"]))
	add_child(Sync.make("SyncSlow", 0.2, ["jib_side", "board", "moored", "stations", "fire", "fire_at", "burnt", "sunk"]))


func _enter_tree() -> void:
	id = fleet.size()
	fleet.append(self)


func _exit_tree() -> void:
	fleet.erase(self)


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


func clear_state() -> void:
	rudder = 0.0
	main_trim = deg_to_rad(40.0)
	boom = 0.0
	hoist = 0.0
	hoist_target = 0.0
	jib_side = 0
	jib_trim = JIB_MAX
	jib_angle = 0.0
	board = 1.0
	board_target = 1.0
	bilge = 0.0
	moored = false
	lines = []
	stations = {}
	axis = {}
	knocked_at = {}
	bailed_at = {}
	fire = 0.0
	burnt = 0.0
	sunk = false
	sink_t = 0.0


# Host only: puts a fresh boat at its berth at the start of a run.
func reset(at: Transform3D) -> void:
	freeze = false
	global_transform = at
	# Reach the physics server now; from an input event it would first overwrite this with the old position.
	force_update_transform()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	clear_state()
	tie_up()


func point_velocity(p: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(p - to_global(center_of_mass))


# Height goes along the boat's up axis, so standing crew lean outboard as the boat heels.
func crew_point(local_pos: Vector3, h: float) -> Vector3:
	return to_global(local_pos + Vector3.UP * h)


# The station a peer holds, or "".
func station_of(peer: int) -> String:
	var held = stations.find_key(peer)
	return held if held else ""


# The peer's player if it is standing on this boat, else null.
func crew(peer: int) -> Player:
	var p: Player = Player.all.get(peer)
	return p if p and p.state == Player.ABOARD and p.boat_id == id else null


func caller() -> Player:
	var p := Player.caller(self)
	return crew(p.peer) if p else null


# [cleat, tie, scope] for the bow and the stern, wherever the pier is in reach.
func find_ties() -> Array:
	var found := []
	for z in [-0.9, 0.9]:
		var cleat := Vector3(0, deck.gunwale_y, z * deck.half_length)
		var tie := World.instance.nearest_tie(to_global(cleat), LINE_REACH)
		if tie.is_finite():
			found.append([cleat, tie, clampf(to_global(cleat).distance_to(tie), 1.0, 2.2) + 0.3])
	return found


func tie_up() -> void:
	lines = find_ties()
	moored = not lines.is_empty()


# Lets go and shoves the boat off the pier, bow first, so it can gather way before it swings back in.
func cast_off() -> void:
	for l in lines:
		var cleat := to_global(l[0])
		var off: Vector3 = (cleat - l[1]) * Vector3(1, 0, 1)
		apply_impulse(off.normalized() * mass * (SHOVE if l[0].z < 0.0 else SHOVE / 3.0), cleat - global_position)
	lines = []
	moored = false


@rpc("any_peer", "call_local", "reliable")
func req_station(station: String) -> void:
	var p := caller()
	if not p or not places.has(station) or places[station].distance_to(Vector2(p.pos.x, p.pos.z)) > REACH:
		return
	match station:
		"board":
			board_target = 1.0 - board_target
		"halyard":
			hoist_target = 1.0 - hoist_target
		"moor":
			if moored:
				cast_off()
			else:
				tie_up()
		_:
			if stations.get(station) == p.peer:
				release_station(station)
			elif not stations.has(station) and station_of(p.peer) == "":
				stations[station] = p.peer


@rpc("any_peer", "call_local", "unreliable_ordered")
func station_axis_in(station: String, v: float) -> void:
	var p := caller()
	if p and stations.get(station) == p.peer:
		axis[station] = clampf(v, -1.0, 1.0)


func release_station(station: String) -> void:
	stations.erase(station)
	axis.erase(station)


# Host only: frees stations whose holder left or went overboard.
func drop_absent_crew() -> void:
	for station: String in stations.keys():
		if not crew(stations[station]):
			release_station(station)


# Someone jumping off the deck or landing on it.
@rpc("any_peer", "call_local", "reliable")
func thump(at: Vector3, kick: float) -> void:
	if Player.caller(self) and at.is_finite() and is_finite(kick):
		take_kick(at, clampf(kick, 0.0, MAX_KICK))


func take_kick(at: Vector3, kick: float) -> void:
	apply_impulse(Vector3.DOWN * kick, to_global(at) - global_position)


# One bucket: over the fire if there is one, else out of the bilge.
@rpc("any_peer", "call_local", "reliable")
func bail() -> void:
	var p := caller()
	if not p or Items.instance.held_kind(p.peer) != Items.BUCKET or Sea.time - bailed_at.get(p.peer, -INF) < 0.7:
		return
	bailed_at[p.peer] = Sea.time
	if fire > 0.0:
		fire = maxf(0.0, fire - DOUSE)
	else:
		bilge = maxf(0.0, bilge - SCOOP)


func ignite(at: Vector3) -> void:
	if fire == 0.0:
		fire_at = at
	fire = maxf(fire, 0.15)


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority() or freeze:
		return
	step_controls(dt)
	step_fire(dt)
	step_loads()
	hydro.step(self, dt)
	step_lines()
	foil(Vector3(0, -0.7, -0.35) * size, 0.0, (0.03 + 0.27 * board) * size * size)
	foil(rudder_at(), rudder, 0.1 * size * size)
	step_sails(dt)
	step_mooring()
	step_sinking(dt)
	net_pos = global_position
	net_rot = global_basis.get_rotation_quaternion()


func rudder_at() -> Vector3:
	return Vector3(0, -0.5, 1.95) * size


func step_controls(dt: float) -> void:
	if stations.has("tiller"):
		# A real tiller: pushed to starboard, the boat turns to port.
		rudder = clampf(rudder - axis.get("tiller", 0.0) * deg_to_rad(50) * dt, -MAX_RUDDER, MAX_RUDDER)
	else:
		var flow := water_flow(to_global(rudder_at()))
		if flow.length() > 0.1:
			rudder = move_toward(rudder, clampf(Rig.flag_angle(flow), -MAX_RUDDER, MAX_RUDDER), deg_to_rad(90) * dt)

	var a: float = axis.get("main", 0.0)
	main_trim = clampf(main_trim - a * deg_to_rad(25 if a > 0.0 else 45) * dt, deg_to_rad(5), deg_to_rad(85))

	step_jib_sheet(axis.get("jib_p", 0.0), -1, dt)
	step_jib_sheet(axis.get("jib_s", 0.0), 1, dt)

	board = move_toward(board, board_target, dt)
	hoist = move_toward(hoist, hoist_target, dt / HOIST_TIME)


func step_jib_sheet(a: float, side: int, dt: float) -> void:
	if a > 0.0 and jib_side != -side:
		jib_side = side
		jib_trim = maxf(JIB_MIN, jib_trim - deg_to_rad(25) * dt)
	elif a < 0.0 and jib_side == side:
		jib_trim += deg_to_rad(45) * dt
		if jib_trim >= JIB_MAX:
			jib_trim = JIB_MAX
			jib_side = 0


# Fire eats the hull. Past a third burnt, it leaks faster than anyone can bail.
func step_fire(dt: float) -> void:
	if bilge > 0.5 * hydro.max_bilge:
		fire = 0.0
	if fire > 0.0:
		fire = minf(1.0, fire + FIRE_GROWTH * dt)
		burnt = minf(1.0, burnt + fire * BURN_RATE * dt)
	bilge = minf(bilge + maxf(0.0, burnt - 0.33) * hydro.max_bilge / 20.0 * dt, hydro.max_bilge)


# [world_point, mass] of everything aboard.
func gather_loads() -> Array:
	var loads := []
	var crew_points := {}
	for p: Player in Player.all.values():
		if not p.is_on_boat() or p.boat_id != id or p.is_airborne():
			continue
		var low := p.crouch or p.state == Player.CLIMB or station_of(p.peer) != ""
		crew_points[p.peer] = crew_point(p.pos, 0.45 if low else 0.9)
		loads.append([crew_points[p.peer], Player.MASS])
	if Items.instance:
		for it: Dictionary in Items.instance.all.values():
			if crew_points.has(it.holder):
				loads.append([crew_points[it.holder], it.kg])
			elif it.holder == 0 and it.boat == id:
				loads.append([crew_point(it.pos, 0.1), it.kg])
	# Bilge water runs to the low side.
	var reach := Vector2(0.8 * deck.half_width, 0.63 * deck.half_length)
	var low_side := Vector3(clampf(-global_basis.x.y * 3.0 * size, -reach.x, reach.x), deck.floor_y + 0.1, clampf(-global_basis.z.y * 4.0 * size, -reach.y, reach.y))
	loads.append([to_global(low_side), bilge])
	for e in extra_loads:
		loads.append([to_global(e[0]), e[1]])
	return loads


func step_loads() -> void:
	var total: float = spec.mass
	var spin := hull_inertia
	var com := to_global(center_of_mass)
	var inv := global_basis.inverse()
	for l in gather_loads():
		var arm: Vector3 = l[0] - com
		var r := inv * arm
		r *= r
		total += l[1]
		spin += Vector3(r.y + r.z, r.x + r.z, r.x + r.y) * l[1]
		apply_torque(arm.cross(Vector3.DOWN * l[1] * 9.8))
	mass = total
	inertia = spin


# Fishing lines pull on the boat through the angler.
func step_lines() -> void:
	for p: Player in Player.all.values():
		if crew(p.peer) and p.tension > 0.0 and p.bobber.is_finite():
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
func sail(pivot_z: float, ce_height: float, ce_dist: float, angle: float, area: float) -> Vector3:
	var p := to_global(Vector3(sin(angle) * ce_dist, ce_height, pivot_z + cos(angle) * ce_dist))
	var flow: Vector3 = global_basis.inverse() * (Sea.wind(p) - point_velocity(p))
	apply_force(global_basis * Rig.plate_force(flow, angle, area, 1.225, Rig.SAIL), p - global_position)
	return flow


func step_sails(dt: float) -> void:
	var cloth := hoist * (1.0 - burnt)
	var flow := sail(-0.7 * size, 0.46 * spec.mast, 0.85 * size, boom, spec.main * cloth)
	aw_angle = Rig.flag_angle(flow)
	var swing := SWING * minf(flow.length() / SWING_WIND, 1.0) * dt
	var prev_boom := boom
	var push := absf(aw_angle) * signf(boom) if absf(aw_angle) > BY_THE_LEE and boom != 0.0 else aw_angle
	# With the sail down the boom is stowed amidships.
	boom = move_toward(boom, clampf(push, -main_trim, main_trim) if hoist > 0.0 else 0.0, swing)
	if absf(boom - prev_boom) / dt > deg_to_rad(120) and spec.boom - deck.floor_y < HEAD_HEIGHT:
		knock_crew(prev_boom)

	if spec.jib == 0.0:
		return
	flow = sail(-1.85 * size, 0.34 * spec.mast, 0.6 * size, jib_angle, spec.jib * cloth)
	swing = SWING * minf(flow.length() / SWING_WIND, 1.0) * dt
	var target := Rig.flag_angle(flow)
	if jib_side > 0:
		target = clampf(target, JIB_MIN, jib_trim)
	elif jib_side < 0:
		target = clampf(target, -jib_trim, -JIB_MIN)
	jib_angle = wrapf(jib_angle + clampf(wrapf(target - jib_angle, -PI, PI), -swing, swing), -PI, PI)


# Throws standing crew caught by the boom as it swept from one angle to the current one.
func knock_crew(from: float) -> void:
	for p: Player in Player.all.values():
		if not crew(p.peer) or p.crouch or station_of(p.peer) != "" or Sea.time - knocked_at.get(p.peer, -INF) < 1.5:
			continue
		var rel := Vector2(p.pos.x, p.pos.z + 0.7 * size)
		var ang := atan2(rel.x, rel.y)
		if rel.length() > 0.3 and rel.length() < 2.2 * size and ang >= minf(from, boom) and ang <= maxf(from, boom):
			knocked_at[p.peer] = Sea.time
			p.knock.rpc_id(p.peer, Vector2(cos(ang), -sin(ang)) * signf(boom - from) * KNOCK_SPEED)


func step_mooring() -> void:
	for l in lines:
		var cleat := to_global(l[0])
		var d: Vector3 = l[1] - cleat
		var stretch: float = d.length() - l[2]
		if stretch > 0.0:
			var n := d.normalized()
			apply_force(n * mass * (18.0 * stretch - 3.6 * point_velocity(cleat).dot(n)), cleat - global_position)


func step_sinking(dt: float) -> void:
	var under: bool = global_position.y < Sea.height(global_position.x, global_position.z) - 1.5
	sink_t = sink_t + dt if under or bilge >= hydro.max_bilge else 0.0
	if sink_t > 3.0 and not sunk:
		sunk = true
		# The lines part, or they would hold the wreck up.
		moored = false
		lines = []
	if sunk and global_position.y < -30.0:
		freeze = true
