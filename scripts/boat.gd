class_name Boat extends RigidBody3D

const MAX_RUDDER := deg_to_rad(35.0)
const SWING := deg_to_rad(240.0)  # rad/s, how fast the boom and jib cross the boat in a full breeze
const SWING_WIND := 5.0  # m/s of apparent wind for full swing speed; light air must not flog the boom
const BY_THE_LEE := deg_to_rad(165.0)  # the boom keeps its side until the wind is past this on the other
const JIB_MIN := deg_to_rad(10.0)
const JIB_MAX := deg_to_rad(80.0)
const SHROUDS := deg_to_rad(85.0)  # as far out as they let a boom go
const HOIST_TIME := 2.0
const REEF := 0.6
const STOCKY_RATE := 1.7
const LINE_REACH := 4.0  # m from a cleat to the pier
const ANCHOR_DEEP := 15.0  # m of water an anchor still finds the ground in
const SHOVE := 0.6  # m/s
const AIR := 1.225  # kg/m3
const CE_UP := 0.36  # where a sail's force acts, as a share of its height and foot
const CE_AFT := 0.39
const REACH := 1.5
const SCOOP := 4.0  # kg
const KNOCK_SPEED := 6.0
const MAX_KICK := 900.0  # N s, a person landing at 12 m/s
const JOLT := 2.5  # m/s lost at a stroke that throws loose gear and standing crew
const GRIP := 5.0  # and that tears people off their posts
const HEAD_HEIGHT := 1.7  # a boom higher than this above the deck clears everyone
const FIRE_GROWTH := 1.0 / 25.0  # per s
const BURN_RATE := 1.0 / 60.0  # per s, fully ablaze
const SAIL_GROWTH := 1.0 / 6.0  # cloth goes up much faster
const SAIL_BURN := 1.0 / 14.0
const SET := 0.3  # hoisted this far, a sail can catch fire; lower, it smothers
const DOUSE := 0.12  # fire put out by one bucket
const SAIL_DOUSE := 0.3
const SLOSH := 0.004  # by each kg of sea that comes in over the side
const SOAK := 0.35  # and per s in a breaking crest
const DRENCH := 1.0 / 22.0  # and per s by heavy rain, just more than a fire grows
const STRUCK := 0.5  # fire set by lightning
const CLOUDBURST := 0.1  # kg/s of heavy rain on each m2 of boat
const RAINED_IN := 0.15  # rain alone fills this share of the bilge
const HOOK_UP := 1.6  # m above the deck
const HOOK_OUT := 0.22  # m ahead of the mast, clear of the boom
# In parted. A boom sail's only sheet counts as the port one.
const SHEET_GONE := 1
const STARBOARD_GONE := 2
const BOOM_GONE := 4

static var fleet: Array[Boat] = []

var id := 0  # index in fleet, the same on every peer
var spec: Dictionary
var deck: Deck
var hydro: Hydro
var damage: Damage
var size: float  # length relative to the 3.8 m dinghy the rig is drawn for
var hull_inertia: Vector3
var wind_points := PackedVector3Array()  # hull, then each mast
var drag_areas := PackedVector3Array()  # projected area times drag coefficient on each axis
# Post name -> boat-local (x, z). "tiller", "board", "moor", "halyard:<mast>", "sheet:<sail>", and for
# headsails "port:<sail>" and "starboard:<sail>".
var places := {}
var hooks: Array[Vector3] = []  # boat-local, one on each mast, for lanterns

var net_pos := Vector3.ZERO
var net_rot := Quaternion.IDENTITY
var rudder := 0.0  # blade angle, rad
var trims := PackedFloat32Array()  # per sail: how far out its sheet lets it swing, rad
var angles := PackedFloat32Array()  # per sail: where it is, rad
var pulls := PackedFloat32Array()  # per sail: the wind's force on it, N
var sides := PackedInt32Array()  # per sail, headsails only: -1 port sheet cleated, +1 starboard, 0 released
var hoists := PackedFloat32Array()  # per mast: 0 sails down .. 1 up
var board := 1.0  # 0 up .. 1 down
var bilge := 0.0  # kg of water aboard
var moored := false
var stations := {}  # station name -> peer id
var aw_angle := 0.0  # apparent wind flag angle at the mast
var aw_speed := 0.0  # and its speed, m/s
var fire := 0.0  # 0 out .. 1 fully ablaze
var fire_at := Vector3.ZERO  # boat-local
var burnt := 0.0  # 0 sound .. 1 burnt through
var sail_fires := PackedFloat32Array()  # per sail, as fire
var sail_burnt := PackedFloat32Array()  # 0 whole .. 1 gone
var gaps := PackedFloat32Array()  # per point of hydro.gunwales: m of planks stove in below it
var downed := PackedInt32Array()  # per mast: 1 once it has gone overboard
var parted := PackedInt32Array()  # per sail: what holds it no more, see SHEET_GONE
var lines := []  # moorings: [cleat (boat-local), tie (world), scope]. An anchor's tie lies on the sea bed.
var sunk := false

# Host only from here on.
var axis := {}  # station name -> input in [-1, 1]
var board_target := 1.0
var hoist_targets := PackedFloat32Array()
var hoist_rates := PackedFloat32Array()  # set by the last person to pull each halyard
var extra_loads := []  # [local_point, mass]; tests and debugging
var sink_t := 0.0
var knocked_at := {}  # peer id -> Sea.time
var way := Vector3.ZERO  # its velocity a moment ago
var was := Vector3.ZERO  # and one tick ago
var bailed_at := {}  # peer id -> Sea.time


func _init(kind := Fleet.DINGHY) -> void:
	spec = Fleet.KINDS[kind]
	deck = Deck.new(spec.length, spec.beam, spec.depth)
	hydro = Hydro.new(deck, spec.depth, spec.mass)
	size = spec.length / 3.8
	places = {
		"tiller": Vector2(0, 1.45 * size),
		"board": Vector2(0, spec.board + 0.15),
		"moor": Vector2(0, -1.5 * size),
	}
	var freeboard: float = 0.35 * spec.depth
	wind_points.append(Vector3(0, deck.gunwale_y, 0))
	drag_areas.append(Vector3(spec.length, 0, 0.6 * spec.beam) * freeboard)
	var thick := 0.07 + 0.03 * size  # Match the spars in BoatVisuals.
	for i in spec.masts.size():
		var mast: Vector2 = spec.masts[i]
		wind_points.append(Vector3(0, mast.y * 0.5, mast.x))
		drag_areas.append(Vector3(1.1, 0, 1.1) * (mast.y * thick))
		places["halyard:%d" % i] = Vector2(-0.3 * deck.half_width, mast.x)
		hooks.append(Vector3(0, deck.floor_y + HOOK_UP, mast.x - HOOK_OUT))
	for i in spec.sails.size():
		var s: Dictionary = spec.sails[i]
		if s.has("tack"):
			var z: float = s.tack + 0.97 * s.foot
			places["port:%d" % i] = Vector2(-0.67 * deck.half_beam(z), z)
			places["starboard:%d" % i] = Vector2(0.67 * deck.half_beam(z), z)
		else:
			places["sheet:%d" % i] = Vector2(0, spec.masts[s.mast].x + 0.64 * s.foot)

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
	contact_monitor = true
	max_contacts_reported = 8
	damage = Damage.new(self)
	clear_state()
	var visuals := BoatVisuals.new()
	visuals.name = "Visuals"
	add_child(visuals)
	add_child(Sync.make("SyncFast", 0.05, ["net_pos", "net_rot", "rudder", "trims", "angles", "pulls", "hoists", "downed", "bilge", "aw_angle", "aw_speed"]))
	add_child(Sync.make("SyncSlow", 0.2, ["sides", "board", "moored", "stations", "fire", "fire_at", "burnt", "sail_fires", "sail_burnt", "gaps", "parted", "lines", "sunk"]))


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
	var count: int = spec.sails.size()
	trims.resize(count)
	angles.resize(count)
	pulls.resize(count)
	sides.resize(count)
	sail_fires.resize(count)
	sail_burnt.resize(count)
	sail_fires.fill(0.0)
	sail_burnt.fill(0.0)
	for i in count:
		trims[i] = JIB_MAX if is_headsail(i) else deg_to_rad(40.0)
	angles.fill(0.0)
	pulls.fill(0.0)
	sides.fill(0)
	hoists.resize(spec.masts.size())
	hoist_targets.resize(spec.masts.size())
	hoist_rates.resize(spec.masts.size())
	hoist_rates.fill(1.0)
	hoists.fill(0.0)
	hoist_targets.fill(0.0)
	gaps.resize(hydro.gunwales.size())
	gaps.fill(0.0)
	downed.resize(spec.masts.size())
	downed.fill(0)
	parted.resize(count)
	parted.fill(0)
	damage.reset()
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
	way = Vector3.ZERO
	was = Vector3.ZERO
	clear_state()
	tie_up()


func is_headsail(sail: int) -> bool:
	return spec.sails[sail].has("tack")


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


# [cleat, tie, scope] for the bow and the stern, wherever the pier is in reach, or else for the anchor.
func find_ties() -> Array:
	var found := []
	for z in [-0.9, 0.9]:
		var cleat := Vector3(0, deck.gunwale_y, z * deck.half_length)
		var tie := World.instance.nearest_tie(to_global(cleat), LINE_REACH)
		if tie.is_finite():
			found.append([cleat, tie, clampf(to_global(cleat).distance_to(tie), 1.0, 2.2) + 0.3])
	if found.is_empty():
		var bow := Vector3(0, deck.gunwale_y, -0.9 * deck.half_length)
		var at := to_global(bow)
		at.y = World.instance.ground_height(at.x, at.z)
		if at.y < 0.0 and at.y > -ANCHOR_DEEP:
			found.append([bow, at, 2.0 - 1.6 * at.y])
	return found


func anchored() -> bool:
	return moored and not lines.is_empty() and lines[0][1].y < 0.0


# Why a post is of no more use, or "".
func lost(station: String) -> String:
	var part := station.get_slice(":", 0)
	if part in ["tiller", "board", "moor"]:
		return ""
	var index := station.get_slice(":", 1).to_int()
	if downed[index if part == "halyard" else spec.sails[index].mast]:
		return "the mast is gone."
	if part == "halyard":
		return ""
	if parted[index] & BOOM_GONE:
		return "the %s boom is broken." % spec.sails[index].name
	return "the %s sheet has parted." % spec.sails[index].name if parted[index] & (STARBOARD_GONE if part == "starboard" else SHEET_GONE) else ""


func tie_up() -> void:
	lines = find_ties()
	moored = not lines.is_empty()


# Lets go and shoves the boat off the pier, bow first, so it can gather way before it swings back in.
func cast_off() -> void:
	for l in lines:
		if anchored():
			break
		var cleat := to_global(l[0])
		var off: Vector3 = (cleat - l[1]) * Vector3(1, 0, 1)
		apply_impulse(off.normalized() * mass * (SHOVE if l[0].z < 0.0 else SHOVE / 3.0), cleat - global_position)
	lines = []
	moored = false


@rpc("any_peer", "call_local", "reliable")
func req_station(station: String) -> void:
	work_post(station, false)


@rpc("any_peer", "call_local", "reliable")
func req_reef(station: String) -> void:
	if station.begins_with("halyard:"):
		work_post(station, true)


func work_post(station: String, reef: bool) -> void:
	var p := caller()
	if not p or not places.has(station) or places[station].distance_to(Vector2(p.pos.x, p.pos.z)) > REACH or lost(station):
		return
	var part := station.get_slice(":", 0)
	match part:
		"board":
			board_target = 1.0 - board_target
		"halyard":
			var mast := station.get_slice(":", 1).to_int()
			var target := hoist_targets[mast]
			if reef:
				hoist_targets[mast] = 1.0 if is_equal_approx(target, REEF) else REEF
			else:
				hoist_targets[mast] = 0.0 if target > 0.0 else 1.0
			hoist_rates[mast] = STOCKY_RATE if p.stocky else 1.0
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


func post_prompt(station: String) -> String:
	if lost(station):
		return lost(station)
	var part := station.get_slice(":", 0)
	var index := station.get_slice(":", 1).to_int()
	match part:
		"tiller":
			return "e  tiller"
		"board":
			return "e  raise board" if board > 0.5 else "e  lower board"
		"moor":
			if moored:
				return "e  raise anchor" if anchored() else "e  cast off"
			var ties := find_ties()
			return "e  drop anchor" if ties and ties[0][1].y < 0.0 else "e  moor"
		"halyard":
			var here: Array = spec.sails.filter(func(s: Dictionary) -> bool: return s.mast == index).map(func(s: Dictionary) -> String: return s.name)
			var up := hoist_targets[index] if is_multiplayer_authority() else hoists[index]
			if up <= 0.05:
				return "e  raise %s   r  reefed" % ", ".join(here)
			return "e  lower %s   r  %s" % [", ".join(here), "full sail" if absf(up - REEF) <= 0.05 else "reef"]
		"sheet":
			return "e  %s sheet" % spec.sails[index].name
		_:
			return "e  %s %s sheet" % [part, spec.sails[index].name]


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
	if not douse() and not PierFire.instance.douse_near(p.feet()):
		bilge = maxf(0.0, bilge - SCOOP)


func ablaze() -> bool:
	return fire > 0.0 or sail_worst() >= 0


# The sail that burns hardest, or -1.
func sail_worst() -> int:
	var worst := -1
	for i in sail_fires.size():
		if sail_fires[i] > (sail_fires[worst] if worst >= 0 else 0.0):
			worst = i
	return worst


# One bucket on the worst of it. False if nothing burns.
func douse() -> bool:
	var worst := sail_worst()
	if worst >= 0 and sail_fires[worst] >= fire:
		sail_fires[worst] = maxf(0.0, sail_fires[worst] - SAIL_DOUSE)
	elif fire > 0.0:
		fire = maxf(0.0, fire - DOUSE)
	else:
		return false
	return true


func ignite(at: Vector3, fierce := 0.15) -> void:
	if fire == 0.0:
		fire_at = at
	fire = maxf(fire, fierce)


# Lightning runs down a mast and sets fire to all it carries.
func strike(mast: int) -> void:
	ignite(Vector3(0.0, deck.floor_y, spec.masts[mast].x + 0.4), STRUCK)
	for i in sail_fires.size():
		if spec.sails[i].mast == mast and hoists[mast] > SET and sail_burnt[i] < 1.0:
			sail_fires[i] = maxf(sail_fires[i], STRUCK)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if state.get_contact_count() > 0 and is_multiplayer_authority() and not freeze:
		damage.collide(state)


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority() or freeze:
		return
	step_controls(dt)
	step_fire(dt)
	step_loads(dt)
	hydro.step(self, dt)
	step_lines()
	foil(Vector3(0, -0.7 * size, spec.board), 0.0, (0.03 + 0.27 * board) * size * size)
	foil(rudder_at(), rudder, 0.1 * size * size)
	push_hull()
	step_sails(dt)
	step_mooring()
	step_sinking(dt)
	step_jolt(dt)
	net_pos = global_position
	net_rot = global_basis.get_rotation_quaternion()


func rudder_at() -> Vector3:
	return Vector3(0, -0.5, 1.95) * size


func sheet_pull(station: String) -> float:
	var pull: float = axis.get(station, 0.0)
	if pull == 0.0:
		return 0.0
	var hand := crew(stations.get(station, 0))
	return pull * STOCKY_RATE if hand and hand.stocky else pull


func step_controls(dt: float) -> void:
	if stations.has("tiller"):
		# A real tiller: pushed to starboard, the boat turns to port.
		rudder = clampf(rudder - axis.get("tiller", 0.0) * deg_to_rad(50) * dt, -MAX_RUDDER, MAX_RUDDER)
	else:
		var flow := water_flow(to_global(rudder_at()))
		if flow.length() > 0.1:
			rudder = move_toward(rudder, clampf(Rig.flag_angle(flow), -MAX_RUDDER, MAX_RUDDER), deg_to_rad(90) * dt)

	for i in trims.size():
		if is_headsail(i):
			step_headsail_sheet(i, sheet_pull("port:%d" % i), -1, dt)
			step_headsail_sheet(i, sheet_pull("starboard:%d" % i), 1, dt)
		else:
			var a := sheet_pull("sheet:%d" % i)
			trims[i] = clampf(trims[i] - a * deg_to_rad(25 if a > 0.0 else 45) * dt, deg_to_rad(5), deg_to_rad(85))

	board = move_toward(board, board_target, dt)
	for i in hoists.size():
		hoists[i] = move_toward(hoists[i], hoist_targets[i], dt * hoist_rates[i] / HOIST_TIME)


func step_headsail_sheet(i: int, a: float, side: int, dt: float) -> void:
	if a > 0.0 and sides[i] != -side:
		sides[i] = side
		trims[i] = maxf(JIB_MIN, trims[i] - a * deg_to_rad(25) * dt)
	elif a < 0.0 and sides[i] == side:
		trims[i] -= a * deg_to_rad(45) * dt
		if trims[i] >= JIB_MAX:
			trims[i] = JIB_MAX
			sides[i] = 0


# Fire eats the hull. Past a third burnt, it leaks faster than anyone can bail.
func step_fire(dt: float) -> void:
	if bilge > 0.5 * hydro.max_bilge:
		fire = 0.0
	var rain: float = Sea.rain()
	var wet: float = rain * DRENCH + Sea.current(global_position).length() / 5.0 * SOAK
	if rain > 0.0 and bilge < RAINED_IN * hydro.max_bilge:
		bilge += rain * CLOUDBURST * spec.length * spec.beam * dt
	if fire > 0.0:
		fire = clampf(fire + (FIRE_GROWTH - wet) * dt, 0.0, 1.0)
		burnt = minf(1.0, burnt + fire * BURN_RATE * dt)
	bilge = minf(bilge + maxf(0.0, burnt - 0.33) * hydro.max_bilge / 20.0 * dt, hydro.max_bilge)
	for i in sail_fires.size():
		step_sail_fire(i, wet, dt)


# Flames on deck climb into the sails set nearest to them, and a burning sail drops embers on the deck.
func step_sail_fire(i: int, wet: float, dt: float) -> void:
	var s: Dictionary = spec.sails[i]
	var foot := Vector3(0.0, s.low, s.get("tack", spec.masts[s.mast].x) + 0.4 * s.foot)
	if hoists[s.mast] < SET or sail_burnt[i] >= 1.0:
		sail_fires[i] = 0.0
	elif sail_fires[i] > 0.0:
		sail_fires[i] = clampf(sail_fires[i] + (SAIL_GROWTH - wet * 2.0) * dt, 0.0, 1.0)
		sail_burnt[i] = minf(1.0, sail_burnt[i] + sail_fires[i] * SAIL_BURN * dt)
		if Sea.covers(to_global(foot + Vector3.UP)):
			sail_fires[i] = 0.0
		elif sail_fires[i] > 0.6:
			ignite(Vector3(0.0, deck.floor_y, foot.z))
	elif fire > 0.2 + 0.6 * absf(foot.z - fire_at.z) / spec.length:
		sail_fires[i] = 0.1


# [world_point, mass] of everything aboard.
func gather_loads() -> Array:
	var loads := []
	var crew_points := {}
	for p: Player in Player.all.values():
		if not p.is_on_boat() or p.boat_id != id or p.is_airborne():
			continue
		var low := p.crouch or p.state == Player.CLIMB or station_of(p.peer) != ""
		var high := 0.55 if p.stocky else 0.9
		crew_points[p.peer] = crew_point(p.pos, 0.45 if low else high)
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


# Every load pulls at the hull from where it is: down, and on ahead when the boat is stopped under it.
func step_loads(dt: float) -> void:
	var pull := Vector3.DOWN * 9.8 - (linear_velocity - was) / dt
	was = linear_velocity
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
		apply_torque(arm.cross(pull * l[1]))
	mass = total
	inertia = spin


# Fishing lines pull on the boat through the angler, and through whoever is on the hook.
func step_lines() -> void:
	for p: Player in Player.all.values():
		if p.tension <= 0.0 or not p.bobber.is_finite():
			continue
		if crew(p.peer):
			pull_line(crew_point(p.pos, 1.2), p.bobber, p.tension)
		var catch := crew(p.snagged)
		if catch:
			pull_line(crew_point(catch.pos, catch.chest()), p.feet() + Vector3.UP * 1.2, p.tension)


func pull_line(from: Vector3, to: Vector3, force: float) -> void:
	apply_force((to - from).normalized() * clampf(force, 0.0, 1500.0), from - global_position)


# Water velocity relative to the boat at a world point, in boat-local axes.
func water_flow(p: Vector3) -> Vector3:
	return global_basis.inverse() * -point_velocity(p)


func foil(local_pt: Vector3, chord: float, area: float) -> void:
	var p := to_global(local_pt)
	var wet := clampf((Sea.height(p.x, p.z) - p.y) / 0.4, 0.0, 1.0)
	if wet == 0.0:
		return
	apply_force(global_basis * Rig.plate_force(water_flow(p), chord, area * wet, 1000.0, Rig.FOIL), p - global_position)


func push_hull() -> void:
	var wind := Sea.wind(global_position)
	for i in wind_points.size():
		var p := to_global(wind_points[i])
		if (i > 0 and downed[i - 1]) or Sea.covers(p):
			continue
		var flow := global_basis.inverse() * (wind - point_velocity(p))
		flow.y = 0.0
		var force := flow * drag_areas[i] * (0.5 * AIR * flow.length())
		apply_force(global_basis * force, p - global_position)


# How high a sail's force acts when it is hoisted this far.
func effort(i: int, up: float) -> float:
	var s: Dictionary = spec.sails[i]
	return lerpf(s.low, s.get("high", spec.masts[s.mast].y), CE_UP * up)


# Applies a sail's force at its centre of effort and returns the apparent wind there, in boat-local axes.
func push_sail(i: int) -> Vector3:
	var s: Dictionary = spec.sails[i]
	var mast: Vector2 = spec.masts[s.mast]
	var foot_z: float = s.get("tack", mast.x)
	var angle := angles[i]
	var out: float = CE_AFT * s.foot
	var up := hoists[s.mast]
	var p := to_global(Vector3(sin(angle) * out, effort(i, up), foot_z + cos(angle) * out))
	var flow: Vector3 = global_basis.inverse() * (Sea.wind(p) - point_velocity(p))
	var cloth: float = s.area * up * (1.0 - sail_burnt[i])
	var force := Rig.plate_force(flow, angle, cloth, AIR, Rig.SAIL)
	pulls[i] = force.length()
	apply_force(global_basis * force, p - global_position)
	return flow


func step_sails(dt: float) -> void:
	for i in angles.size():
		var flow := push_sail(i)
		var flag := Rig.flag_angle(flow)
		var swing := SWING * minf(flow.length() / SWING_WIND, 1.0) * dt
		if i == 0:
			aw_angle = flag
			aw_speed = flow.length()
		if is_headsail(i):
			swing_headsail(i, flag, swing)
		else:
			swing_boom(i, flag, swing, dt)
	damage.strain(dt)


func swing_boom(i: int, flag: float, swing: float, dt: float) -> void:
	var from := angles[i]
	var push := absf(flag) * signf(from) if absf(flag) > BY_THE_LEE and from != 0.0 else flag
	# With the sail down the boom is stowed amidships.
	var target := clampf(push, -trims[i], trims[i]) if hoists[spec.sails[i].mast] > 0.0 else 0.0
	angles[i] = move_toward(from, target, swing)
	damage.swung(i, angles[i] - from, absf(angles[i]) >= trims[i], dt)
	if absf(angles[i] - from) / dt > deg_to_rad(120) and spec.sails[i].low - deck.floor_y < HEAD_HEIGHT:
		knock_crew(i, from)


func swing_headsail(i: int, flag: float, swing: float) -> void:
	if sides[i] > 0:
		flag = clampf(flag, JIB_MIN, trims[i])
	elif sides[i] < 0:
		flag = clampf(flag, -trims[i], -JIB_MIN)
	angles[i] = wrapf(angles[i] + clampf(wrapf(flag - angles[i], -PI, PI), -swing, swing), -PI, PI)


# Throws crew caught by the boom between its previous and current angles.
func knock_crew(i: int, from: float) -> void:
	var boom := angles[i]
	var mast_z: float = spec.masts[spec.sails[i].mast].x
	for p: Player in Player.all.values():
		if not crew(p.peer) or station_of(p.peer) != "" or Sea.time - knocked_at.get(p.peer, -INF) < 1.5:
			continue
		if p.crouch or (p.stocky and spec.sails[i].low - deck.floor_y >= Figure.SHORT):
			continue
		var rel := Vector2(p.pos.x, p.pos.z - mast_z)
		var ang := atan2(rel.x, rel.y)
		if rel.length() > 0.3 and rel.length() < spec.sails[i].foot and ang >= minf(from, boom) and ang <= maxf(from, boom):
			knocked_at[p.peer] = Sea.time
			p.knock.rpc_id(p.get_multiplayer_authority(), Vector2(cos(ang), -sin(ang)) * signf(boom - from) * KNOCK_SPEED)


func step_mooring() -> void:
	for l: Array in lines.duplicate():
		var cleat := to_global(l[0])
		var d: Vector3 = l[1] - cleat
		var stretch: float = d.length() - l[2]
		if stretch > 0.0:
			var n := d.normalized()
			# The longer a rope, the more it gives.
			var pull: float = stretch * minf(18.0, 45.0 / l[2])
			apply_force(n * mass * (pull - 3.6 * point_velocity(cleat).dot(n)), cleat - global_position)
			if pull > Damage.LINE:
				lines.erase(l)
				moored = not lines.is_empty()


# When the boat stops dead, whoever and whatever stands on it does not.
func step_jolt(dt: float) -> void:
	var lost := (way - linear_velocity) * Vector3(1, 0, 1)
	way = way.lerp(linear_velocity, 1.0 - exp(-12.0 * dt))
	if lost.length() < JOLT:
		return
	way = linear_velocity
	var on := global_basis.inverse() * lost
	var flung := Vector2(on.x, on.z)
	for p: Player in Player.all.values():
		if not crew(p.peer):
			continue
		var station := station_of(p.peer)
		if station != "" and flung.length() < GRIP:
			continue
		if station != "":
			release_station(station)
		p.knock.rpc_id(p.get_multiplayer_authority(), flung)
	if Items.instance:
		for item: int in Items.instance.all:
			var it: Dictionary = Items.instance.all[item]
			if it.holder == 0 and it.boat == id and it.hook < 0:
				Items.instance.move(item, 0, id, it.pos, Vector3(on.x, 0.0, on.z))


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
