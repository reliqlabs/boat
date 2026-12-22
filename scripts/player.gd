class_name Player extends Node3D

enum { WORLD, ABOARD, CLIMB, DEAD }
const MASS := 75.0
const WALK := 2.5
const CREEP := 1.2  # crouching and walking on the bottom
const STEP_UP := 5.0  # m/s
const JUMP := 3.2  # m/s, about half a metre up
const WADE_DEPTH := 1.2
const FLOAT_DEPTH := 1.35  # feet below the surface on falling in
const SINK_SPEED := 0.35
const GRAB_TIME := 3.0  # how long after falling in the gunwale is still in reach
const CLIMB_REACH := 0.7
const CLIMB_TIME := 1.5
const CLIMB_DROP := 0.8  # feet below the gunwale while hanging on it
const DROWN_TIME := 8.0
const RESPAWN_TIME := 15.0
const LOOK_SPEED := 0.0022
const AIM_RANGE := 2.2
const AIM_CONE := deg_to_rad(30.0)
const BAIL_COOLDOWN := 0.8

static var mine: Player
static var all := {}  # peer id -> Player

var state := WORLD
var boat_id := 0  # index in Boat.fleet; only meaningful when ABOARD or CLIMB
var pos := Vector3.ZERO  # feet; boat-local when ABOARD or CLIMB, world otherwise
var yaw := 0.0  # relative to the boat when ABOARD or CLIMB, world otherwise
var pitch := 0.0
var crouch := false
var bobber := Vector3.INF  # world; INF means no line out
var tension := 0.0  # N
var display_name := ""

var peer := 0
var boat: Boat:
	get:
		return Boat.fleet[boat_id]

# Owner only from here on.
var paused := false
var prompt := ""
var slide_vel := Vector2.ZERO
var stun := 0.0
var vy := 0.0  # m/s up; relative to the boat when ABOARD
var jumped := false  # in the air from a jump, so a landing hits with full force
var in_water := false
var sink_t := 0.0
var dead_t := 0.0
var climb_t := 0.0
var bail_t := 0.0
var aim := ""  # station name E would use
var aim_item := 0  # item id E would pick up
var aim_hook := -1  # hook E would hang a lantern on
var note := ""  # short HUD message
var note_t := 0.0
var fishing := Fishing.new(self)
var aiming := false  # G is down; letting go throws
var arc: ThrowArc

var body: Figure
var label := Label3D.new()
var float_mesh: MeshInstance3D  # the bobber
var line_mesh: MeshInstance3D
var camera: Camera3D
var shown_pos := Vector3.ZERO
var shown_frame := [-1, -1]  # [state, boat_id] that shown_pos is relative to


func _init() -> void:
	add_child(Sync.make("Sync", 0.05, ["state", "boat_id", "pos", "yaw", "pitch", "crouch", "bobber", "tension", "display_name"]))


func _enter_tree() -> void:
	peer = name.to_int()
	set_multiplayer_authority(peer)
	all[peer] = self


func _exit_tree() -> void:
	all.erase(peer)
	if mine == self:
		mine = null


# The player behind the current RPC. Null off the host, so no peer can drive another's copy.
static func caller(node: Node) -> Player:
	if not node.multiplayer.is_server():
		return null
	var id := node.multiplayer.get_remote_sender_id()
	return all.get(id if id != 0 else node.multiplayer.get_unique_id())


func _ready() -> void:
	body = Figure.new(peer)
	add_child(body)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)
	var cork := Blocks.new()
	cork.lay(Vector3(0.17, 0.18, 0.17), Vector3(0, 0.02, 0), Color(0.95, 0.95, 0.90))
	cork.lay(Vector3(0.18, 0.18, 0.18), Vector3(0, 0.19, 0), Color(0.90, 0.16, 0.10))
	float_mesh = cork.build(self)
	float_mesh.top_level = true
	line_mesh = Greybox.add(self, Greybox.box(Vector3.ONE), Color(0.92, 0.92, 0.88))
	line_mesh.top_level = true
	if not is_multiplayer_authority():
		return
	mine = self
	body.visible = false
	label.visible = false
	camera = Camera3D.new()
	camera.far = 3000.0
	add_child(camera)
	camera.make_current()
	arc = ThrowArc.new()
	add_child(arc)
	display_name = Net.steam.getPersonaName() if Net.steam else "player %s" % name
	respawn()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# On the starting dock, facing the boats.
func respawn() -> void:
	fishing.stop()
	state = WORLD
	pos = World.instance.landing()
	var out: Vector2 = World.instance.islands[0].out
	yaw = atan2(-out.x, -out.y)
	slide_vel = Vector2.ZERO
	stun = 0.0
	vy = 0.0
	jumped = false
	in_water = false
	sink_t = 0.0
	dead_t = 0.0
	climb_t = 0.0


func is_on_boat() -> bool:
	return state == ABOARD or state == CLIMB


func feet() -> Vector3:
	return boat.to_global(pos) if is_on_boat() else pos


func eye_height() -> float:
	return 0.9 if crouch else 1.6


# Where the player looks from and to. Taken from the simulated state, because the camera only moves once per
# drawn frame and the outcome must not depend on the frame rate.
func eye() -> Vector3:
	return feet() + Vector3.UP * eye_height()


func look_dir() -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading())


func heading() -> float:
	return yaw + (boat.global_rotation.y if is_on_boat() else 0.0)


func _process(delta: float) -> void:
	# Smooth remote players, but not across a change of coordinate frame.
	var frame := [state, boat_id]
	if is_multiplayer_authority() or frame != shown_frame:
		shown_pos = pos
	else:
		shown_pos = shown_pos.lerp(pos, 1.0 - exp(-12.0 * delta))
	shown_frame = frame
	global_transform = Transform3D(Basis(Vector3.UP, heading()), boat.to_global(shown_pos) if is_on_boat() else shown_pos)
	draw_line()
	if camera:
		camera.position.y = eye_height()
		camera.rotation.x = pitch
		var held := Items.instance.held_by(peer)
		aiming = aiming and not paused and not held.is_empty()
		var casting := fishing.state == Fishing.CHARGING
		arc.visible = aiming or casting
		if casting:
			arc.trace(fishing.arc(), camera.global_position)
		elif aiming:
			arc.trace(Items.instance.flight(self, held.kg), camera.global_position)
		return
	body.animate(self, shown_pos, delta)
	body.visible = state != DEAD
	label.position.y = Figure.TALL - body.sink + 0.3
	label.text = display_name


func draw_line() -> void:
	float_mesh.visible = bobber.is_finite()
	line_mesh.visible = false
	if not float_mesh.visible:
		return
	float_mesh.global_position = bobber
	var tip := Items.instance.tip(self)
	var run := bobber + Vector3.UP * 0.25 - tip
	if run.length() > 0.1:
		var side := Vector3.RIGHT if absf(run.normalized().y) > 0.99 else Vector3.UP
		line_mesh.visible = true
		line_mesh.global_transform = Transform3D(Basis.looking_at(run, side) * Basis.from_scale(Vector3(0.014, 0.014, run.length())), tip + run / 2.0)


# shortcut: hardcoded keys, move to InputMap when adding rebinding or controller support
func key(code: Key) -> bool:
	return not paused and Input.is_physical_key_pressed(code)


func clicking() -> bool:
	return not paused and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


func cancelling() -> bool:
	return not paused and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)


# WASD in the current frame's (x, z), at most length 1.
func move_dir() -> Vector2:
	var v := Vector2(float(key(KEY_D)) - float(key(KEY_A)), float(key(KEY_S)) - float(key(KEY_W)))
	return v.limit_length().rotated(-yaw)


# Heavy items slow their carrier down.
func burden() -> float:
	var haul := Items.instance.held_by(peer)
	return clampf(1.0 - haul.kg / 120.0, 0.15, 1.0) if haul else 1.0


func walk_speed() -> float:
	return (CREEP if crouch or in_water else WALK) * burden()


func is_airborne() -> bool:
	return state == ABOARD and pos.y > boat.deck.floor_y + 0.01


# Owner only: from pushing off until the landing has been dealt with, even a hair above the deck.
func is_flying() -> bool:
	return is_airborne() or vy != 0.0


# Pushing off shoves the boat down just as hard.
func jump() -> void:
	var speed := JUMP * burden()
	if state == ABOARD and not is_flying() and stun == 0.0 and boat.station_of(peer) == "":
		vy = speed
		boat.thump.rpc_id(1, pos, MASS * speed)
	elif state == WORLD and not in_water and vy == 0.0:
		vy = speed
		jumped = true


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or paused:
		return
	if event is InputEventMouseMotion:
		yaw = wrapf(yaw - event.screen_relative.x * LOOK_SPEED, -PI, PI)
		pitch = clampf(pitch - event.screen_relative.y * LOOK_SPEED, -deg_to_rad(85), deg_to_rad(85))
	elif event is InputEventKey and not event.pressed and event.physical_keycode == KEY_G and aiming:
		aiming = false
		Items.instance.throw_held.rpc_id(1, look_dir())
	elif event is InputEventKey and event.pressed and not event.echo and state != DEAD:
		match event.physical_keycode:
			KEY_E:
				interact()
			KEY_SPACE:
				jump()
			KEY_G:
				aiming = true
			KEY_Q:
				Items.instance.put_down.rpc_id(1)


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority():
		return
	prompt = ""
	aim = ""
	aim_item = 0
	aim_hook = -1
	note_t = maxf(0.0, note_t - dt)
	bail_t = maxf(0.0, bail_t - dt)
	crouch = key(KEY_CTRL) and not in_water
	stun = maxf(0.0, stun - dt)
	match state:
		ABOARD:
			tick_aboard(dt)
		WORLD:
			tick_world(dt)
		CLIMB:
			tick_climb(dt)
		DEAD:
			dead_t -= dt
			if dead_t <= 0.0:
				respawn()


func interact() -> void:
	var held := boat.station_of(peer) if state == ABOARD else ""
	var station := held if held != "" else aim
	if station != "" and is_flying():
		return
	if station != "":
		boat.req_station.rpc_id(1, station)
	elif aim_item != 0:
		Items.instance.take.rpc_id(1, aim_item)
	elif aim_hook >= 0:
		Items.instance.hang.rpc_id(1, aim_hook)


func say(text: String) -> void:
	note = text
	note_t = 3.0


@rpc("any_peer", "call_local", "reliable")
func knock(v: Vector2) -> void:
	if multiplayer.get_remote_sender_id() > 1 or state != ABOARD:
		return
	slide_vel = v
	stun = 1.0


# Smallest angle from the view direction wins. INF if out of range or out of view.
func aim_angle(target: Vector3) -> float:
	var to := target - eye()
	var angle := to.angle_to(look_dir())
	return angle if to.length() <= AIM_RANGE and angle <= AIM_CONE else INF


func pick_target() -> void:
	var nearest := INF
	if state == ABOARD:
		for station: String in boat.places:
			var at: Vector2 = boat.places[station]
			if boat.stations.has(station) or at.distance_to(Vector2(pos.x, pos.z)) > Boat.REACH:
				continue
			if station == "moor" and not boat.moored and boat.find_ties().is_empty():
				continue
			var angle := aim_angle(boat.to_global(Vector3(at.x, boat.deck.floor_y + 0.45, at.y)))
			if angle < nearest:
				nearest = angle
				aim = station
				prompt = boat.post_prompt(station)
	var held := Items.instance.held_kind(peer)
	if held == Items.LANTERN and state == ABOARD:
		for i in boat.hooks.size():
			var angle := aim_angle(boat.to_global(boat.hooks[i] + Vector3.DOWN * 0.15))
			if angle < nearest and Items.instance.hook_free(boat, i):
				nearest = angle
				aim = ""
				aim_hook = i
				prompt = "e  hang lantern"
	if held >= 0:
		return
	var here := feet()
	for id: int in Items.instance.all:
		var it: Dictionary = Items.instance.all[id]
		var at := Items.instance.world_pos(it)
		if it.holder != 0 or at.distance_to(here) > Items.REACH:
			continue
		var angle := aim_angle(at)
		if angle < nearest:
			nearest = angle
			aim = ""
			aim_item = id
			prompt = "e  take %s" % Items.title(it)


func work_station(station: String) -> void:
	var at: Vector2 = boat.places[station]
	pos = Vector3(at.x, boat.deck.floor_y, at.y)
	slide_vel = Vector2.ZERO
	var v := float(key(KEY_W)) - float(key(KEY_S))
	prompt = "w  in   s  out   e  let go"
	if station == "tiller":
		v = float(key(KEY_D)) - float(key(KEY_A))
		prompt = "a d  steer   e  let go"
	else:
		var index := station.get_slice(":", 1).to_int()
		if v > 0.0 and boat.is_headsail(index) and boat.sides[index] == (1 if station.begins_with("port") else -1):
			prompt = "the other %s sheet is cleated." % boat.spec.sails[index].name
	boat.station_axis_in.rpc_id(1, station, v)


func use_item(dt: float) -> void:
	var kind := Items.instance.held_kind(peer)
	if kind == Items.ROD:
		fishing.tick(dt)
	elif fishing.state != Fishing.IDLE:
		fishing.stop()
	if throws_water():
		if state == ABOARD:
			boat.bail.rpc_id(1)
		else:
			PierFire.instance.douse.rpc_id(1)


func throws_water() -> bool:
	if bail_t > 0.0 or not clicking() or Items.instance.held_kind(peer) != Items.BUCKET:
		return false
	bail_t = BAIL_COOLDOWN
	return true


func tick_aboard(dt: float) -> void:
	var station := boat.station_of(peer)
	var flying := is_flying()
	# The host may grant a post after its taker has jumped; let them land on it first.
	if station != "" and not boat.sunk and not flying:
		fishing.stop()
		work_station(station)
		return
	pick_target()
	use_item(dt)
	var walk := Vector2.ZERO if stun > 0.0 else move_dir()
	var p := Vector2(pos.x, pos.z)
	var floor_y := boat.deck.floor_y
	if flying:
		p += slide_vel * dt
		vy -= 9.8 * dt
		pos.y += vy * dt
		if pos.y <= floor_y:
			boat.thump.rpc_id(1, pos, MASS * -vy)
			flying = false
	else:
		var res := Deck.slide_step(p, slide_vel, boat.global_basis, dt, fishing.drag())
		p = res[0]
		slide_vel = res[1]
	if not flying:
		vy = 0.0
		pos.y = floor_y
	p += walk * walk_speed() * dt
	pos = Vector3(p.x, pos.y, p.y)
	if not boat.sunk and boat.deck.contains(p.x, p.y):
		return
	if flying:
		var rise := vy
		to_world()
		vy = rise
		jumped = true
	else:
		leave_boat(walk)


# A long step carries you onto a pier or the next boat. Otherwise you go in.
func leave_boat(walk: Vector2) -> void:
	var step := walk.normalized().rotated(-boat.global_rotation.y) * 0.8
	to_world()
	var ashore := pos + Vector3(step.x, 0.0, step.y)
	if walk != Vector2.ZERO and board_at(ashore):
		return
	var ground := World.instance.ground_height(ashore.x, ashore.z)
	if ground > Sea.height(ashore.x, ashore.z) + 0.3:
		pos = Vector3(ashore.x, ground, ashore.z)


func to_world() -> void:
	fishing.stop()
	pos = boat.to_global(pos)
	yaw = wrapf(yaw + boat.global_rotation.y, -PI, PI)
	state = WORLD
	slide_vel = Vector2.ZERO
	vy = 0.0


func to_boat(b: Boat, new_state: int, local: Vector3) -> void:
	boat_id = b.id
	pos = local
	yaw = wrapf(yaw - b.global_rotation.y, -PI, PI)
	state = new_state
	slide_vel = Vector2.ZERO
	vy = 0.0
	jumped = false
	in_water = false


# Gets onto whichever boat's deck is under a world point: a careful step down, or a jump that has to land.
func board_at(p: Vector3, landing := false) -> bool:
	for b in Boat.fleet:
		var l := b.to_local(p)
		if not b.sunk and l.y > -1.5 and l.y < (b.deck.floor_y if landing else 1.6) and b.deck.contains(l.x, l.z):
			to_boat(b, ABOARD, Vector3(l.x, b.deck.floor_y, l.z))
			return true
	return false


func tick_world(dt: float) -> void:
	# Nobody can swim: in deep water only feet on the bottom get you anywhere.
	if not in_water or pos.y < World.instance.ground_height(pos.x, pos.z) + 0.01:
		var step := move_dir() * walk_speed() * dt
		pos += Vector3(step.x, 0.0, step.y)
	if not in_water and vy == 0.0:
		# A big enough fish drags its angler off the pier.
		var res := Deck.slide_step(Vector2(pos.x, pos.z), slide_vel, Basis.IDENTITY, dt, fishing.drag())
		pos = Vector3(res[0].x, pos.y, res[0].y)
		slide_vel = res[1]
	vy -= 9.8 * dt
	pos.y += vy * dt
	var ground := World.instance.ground_height(pos.x, pos.z)
	var water: float = Sea.height(pos.x, pos.z)
	if pos.y <= ground:
		# Up a step without a jolt.
		pos.y = move_toward(pos.y, ground, STEP_UP * dt) if ground - pos.y < 1.5 else ground
		vy = 0.0
		jumped = false
	# The slack keeps a sinking player in the water while a wave drops away.
	var slack := 0.3 if in_water else 0.0
	in_water = ground < water - WADE_DEPTH and pos.y <= water - FLOAT_DEPTH + slack
	if not in_water:
		sink_t = 0.0
		pick_target()
		use_item(dt)
		var fall := -vy
		if not jumped:
			board_at(pos)
		elif fall > 0.0 and board_at(pos, true):
			boat.thump.rpc_id(1, pos, MASS * fall)
		return
	if fishing.state != Fishing.IDLE:
		fishing.stop()
	slide_vel = Vector2.ZERO
	jumped = false
	sink_t += dt
	pos.y = maxf(ground, water - FLOAT_DEPTH - SINK_SPEED * sink_t)
	vy = 0.0
	if sink_t > DROWN_TIME:
		state = DEAD
		dead_t = RESPAWN_TIME
		in_water = false
	elif sink_t < GRAB_TIME:
		for b in Boat.fleet:
			if not b.sunk and flail_by_hull(b, b.to_local(Vector3(pos.x, water, pos.z))):
				return


# The hull pushes people in the water aside, and its edge can be grabbed. l is boat-local, at the surface.
func flail_by_hull(b: Boat, l: Vector3) -> bool:
	if absf(l.y) > 1.5:
		return false
	var edge := b.deck.nearest_edge(l.x, l.z)
	var at: Vector2 = edge[0]
	if b.deck.contains(l.x, l.z):
		var out: Vector2 = at + edge[1] * 0.15
		var pushed := b.to_global(Vector3(out.x, l.y, out.y))
		pos.x = pushed.x
		pos.z = pushed.z
	if at.distance_to(Vector2(l.x, l.z)) > CLIMB_REACH:
		return false
	prompt = "hold e to climb"
	if key(KEY_E):
		climb_t = 0.0
		to_boat(b, CLIMB, Vector3(at.x, b.deck.gunwale_y - CLIMB_DROP, at.y))
	return true


func tick_climb(dt: float) -> void:
	if not key(KEY_E) or boat.sunk:
		to_world()
		return
	prompt = "climbing"
	climb_t += dt
	if climb_t < CLIMB_TIME:
		return
	var normal: Vector2 = boat.deck.nearest_edge(pos.x, pos.z)[1]
	pos = Vector3(move_toward(pos.x, 0.0, 0.3 * absf(normal.x)), boat.deck.floor_y, pos.z - 0.3 * normal.y)
	state = ABOARD
