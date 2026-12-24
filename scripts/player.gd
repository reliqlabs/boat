class_name Player extends Node3D

enum { WORLD, ABOARD, CLIMB, DEAD }
enum Click { UP, TOOL, USE, POINT }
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
const PAD_LOOK := 3.2  # rad/s with the stick right over
const AIM_RANGE := 2.2
const AIM_CONE := deg_to_rad(30.0)
const BAIL_COOLDOWN := 0.8
const HAIL_RANGE := 40.0
const SAY_MAX := 120
const SAY_TIME := 8.0  # s it can be read
const TUMBLE := 4.0  # m/s
const GET_UP := 0.5

static var calls: Array[AudioStream] = []
static var mine: Player
static var all := {}  # peer id -> Player

var state := WORLD
var boat_id := 0  # index in Boat.fleet; only meaningful when ABOARD or CLIMB
var pos := Vector3.ZERO  # underfoot or under the limp pelvis; boat-local when ABOARD or CLIMB
var yaw := 0.0  # relative to the boat when ABOARD or CLIMB, world otherwise
var pitch := 0.0
var crouch := false
var stocky := false
var limp := false
var launch := Vector3.ZERO
var rising := 0.0
var pointing := false
var bobber := Vector3.INF  # world; INF means no line out
var tension := 0.0  # N
var bite_t := 0.0
var hooked := -1  # species
var hooked_kg := 0.0
var snagged := 0  # peer id of whoever is on the line
var run_time := -1.0  # seconds into a run, negative at rest
var display_name := ""
var said := ""
var said_t := 0.0
var said_count := 0

var peer := 0
var boat: Boat:
	get:
		return Boat.fleet[boat_id]

# Owner only from here on.
var paused := false
var prompt := ""
var slide_vel := Vector2.ZERO
var stun := 0.0
var down_t := 0.0
var still_t := 0.0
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
var click_mode := Click.UP
var greeted := {}  # peer ids, cleared when the arm comes down
var hail_t := 0.0
var take := 0

var body: Figure
var voice := AudioStreamPlayer3D.new()
var label := Label3D.new()
var line: Hooked
var camera: Camera3D
var shown_pos := Vector3.ZERO
var shown_frame := [-1, -1]  # [state, boat_id] that shown_pos is relative to


func _init() -> void:
	add_child(Sync.make("Sync", 0.05, ["state", "boat_id", "pos", "yaw", "pitch", "crouch", "stocky", "pointing", "bobber", "tension",
		"bite_t", "hooked", "hooked_kg", "snagged", "run_time", "display_name", "limp", "launch", "rising"]))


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


func build_body() -> void:
	var old := body
	body = Figure.new(peer, stocky)
	add_child(body)
	if old:
		body.visible = old.visible
		if not camera:
			voice.reparent(body.head, false)
		old.free()


func _ready() -> void:
	build_body()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = 400.0
	add_child(label)
	if calls.is_empty():
		for i in 3:
			calls.append(load("res://assets/ahoy_%d.wav" % i))
	voice.max_distance = HAIL_RANGE + 5.0
	voice.unit_size = 12.0
	if not is_multiplayer_authority():
		body.head.add_child(voice)
		return
	mine = self
	body.visible = false
	label.visible = false
	camera = Camera3D.new()
	camera.far = 3000.0
	add_child(camera)
	camera.make_current()
	camera.add_child(voice)
	take = hash(peer) % calls.size()
	add_child(Highlight.new())
	arc = ThrowArc.new()
	add_child(arc)
	display_name = Net.steam.getPersonaName() if Net.steam else "player %s" % name
	respawn()
	Pad.grab_mouse()


# On the starting dock, facing the boats.
func respawn() -> void:
	fishing.stop()
	state = WORLD
	pos = World.instance.landing()
	var out: Vector2 = World.instance.islands[0].out
	yaw = atan2(-out.x, -out.y)
	slide_vel = Vector2.ZERO
	stun = 0.0
	limp = false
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
	if stocky:
		return 0.7 if crouch else 1.02
	return 0.9 if crouch else 1.6


# Where a hook sits, up from the feet.
func chest() -> float:
	return 0.25 if limp else 0.7 * eye_height()


# Metres to another player over the ground.
func apart(p: Player) -> float:
	return ((p.feet() - feet()) * Vector3(1, 0, 1)).length()


# Everyone whose fishing line this player is on.
func captors() -> Array:
	return all.values().filter(func(p: Player) -> bool: return p.snagged == peer)


# Acceleration toward the far end of a line, in the (x, z) of whatever they stand on.
func tug(at: Vector3, force: float, hold: float) -> Vector2:
	var toward := (boat.to_local(at) if is_on_boat() else at) - pos
	return Vector2(toward.x, toward.z).normalized() * maxf(0.0, force - hold * (1.6 if stocky else 1.0)) / MASS


# The same from their own line and every one they are hooked on.
func drag() -> Vector2:
	var sum := Vector2.ZERO
	if fishing.state == Fishing.FIGHT:
		sum = tug(bobber, tension, Fishing.HOLD_CROUCHED if crouch else Fishing.HOLD_STANDING)
	for p: Player in captors():
		if p.tension > 0.0:
			sum += tug(p.feet(), minf(p.tension, 1500.0), Fishing.HOLD_CROUCHED if crouch else 0.0)
	return sum


# The hand that holds things, from the feet.
func grip() -> Vector3:
	return Vector3(0.3, eye_height() - (0.45 if stocky else 0.65), -0.6)


# Where the player looks from and to. Taken from the simulated state, because the camera only moves once per
# drawn frame and the outcome must not depend on the frame rate.
func eye() -> Vector3:
	return feet() + Vector3.UP * eye_height()


func look_dir() -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading())


func heading() -> float:
	return yaw + (boat.global_rotation.y if is_on_boat() else 0.0)


func _process(delta: float) -> void:
	said_t = maxf(0.0, said_t - delta)
	if body.stocky != stocky:
		build_body()
	# Smooth remote players, but not across a change of coordinate frame.
	var frame := [state, boat_id]
	if is_multiplayer_authority() or frame != shown_frame:
		shown_pos = pos
	else:
		shown_pos = shown_pos.lerp(pos, 1.0 - exp(-12.0 * delta))
	shown_frame = frame
	global_transform = Transform3D(Basis(Vector3.UP, heading()), boat.to_global(shown_pos) if is_on_boat() else shown_pos)
	if bobber.is_finite():
		if not line:
			line = Hooked.new()
			add_child(line)
		line.draw(self, delta)
	elif line:
		line.queue_free()
		line = null
	if not camera or limp or body.doll:
		body.animate(self, shown_pos, delta)
	if camera:
		if limp:
			tumble_view(delta)
			arc.visible = false
			return
		camera.position = Vector3.UP * eye_height()
		camera.rotation = Vector3(pitch, 0, 0)
		var held := Items.instance.held_by(peer)
		aiming = aiming and not paused and not held.is_empty()
		var casting := fishing.state == Fishing.CHARGING
		arc.visible = aiming or casting
		if casting:
			arc.trace(fishing.arc(), camera.global_position)
		elif aiming:
			arc.trace(Items.instance.flight(self, held.kg), camera.global_position)
		return
	body.visible = state != DEAD
	label.position.y = body.tall - body.sink + 0.3
	label.text = "%s\n%s" % [said, display_name] if said_t > 0.0 else display_name


func tumble_view(delta: float) -> void:
	var head := body.head.global_transform
	var eye_at := head.origin + head.basis.y * body.doll.skull * 0.5
	var weight := 1.0 - rising
	var target := eye().lerp(eye_at, weight)
	var k := lerpf(1.0 - exp(-12.0 * delta), 1.0, rising)
	var view := camera.global_position.lerp(target, k)
	view.y = maxf(view.y, body.doll.floor_at(view) + 0.12)
	camera.global_position = view
	var normal := Basis(Vector3.RIGHT, pitch)
	var rotated := global_basis.transposed() * head.basis
	# Ease through level when the shortest way round changes at half a turn.
	var angle := normal.get_rotation_quaternion().angle_to(rotated.get_rotation_quaternion())
	var tilt := normal.slerp(rotated, 0.55 * weight * (1.0 - smoothstep(1.9, PI, angle)))
	camera.basis = camera.basis.slerp(tilt, k)


# shortcut: hardcoded keys and buttons, move to InputMap when adding rebinding
func key(code: Key) -> bool:
	return not paused and (Input.is_physical_key_pressed(code) or Pad.held(code))


func clicking() -> bool:
	return not paused and (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Pad.pulled(JOY_AXIS_TRIGGER_RIGHT))


func cancelling() -> bool:
	return not paused and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Pad.pulled(JOY_AXIS_TRIGGER_LEFT))


# WASD or the left stick as (right, back), each -1 to 1.
func push() -> Vector2:
	var keys := Vector2(float(key(KEY_D)) - float(key(KEY_A)), float(key(KEY_S)) - float(key(KEY_W)))
	return keys if keys != Vector2.ZERO or paused else Pad.stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)


# The same in the current frame's (x, z), at most length 1.
func move_dir() -> Vector2:
	return push().limit_length().rotated(-yaw)


func look(turn: Vector2) -> void:
	yaw = wrapf(yaw - turn.x, -PI, PI)
	pitch = clampf(pitch - turn.y, -deg_to_rad(85), deg_to_rad(85))


# Heavy items slow their carrier down.
func burden() -> float:
	var haul := Items.instance.held_by(peer)
	if not haul:
		return 1.0
	var penalty := clampf(haul.kg / 120.0, 0.0, 0.85)
	return 1.0 - penalty * (0.5 if stocky else 1.0)


func walk_speed() -> float:
	return (CREEP if crouch or in_water else WALK) * burden() * (2.0 / 3.0 if stocky else 1.0)


func is_airborne() -> bool:
	return state == ABOARD and pos.y > boat.deck.floor_y + 0.01


# Owner only: from pushing off until the landing has been dealt with, even a hair above the deck.
func is_flying() -> bool:
	return is_airborne() or vy != 0.0


# Pushing off shoves the boat down just as hard.
func jump() -> void:
	if limp:
		return
	var speed := JUMP * burden()
	if state == ABOARD and not is_flying() and stun == 0.0 and boat.station_of(peer) == "":
		vy = speed
		boat.thump.rpc_id(1, pos, MASS * speed)
	elif state == WORLD and not in_water and vy == 0.0:
		vy = speed
		jumped = true


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or paused or limp:
		return
	var code := Pad.key_of(event)
	if event is InputEventMouseMotion:
		look(event.screen_relative * LOOK_SPEED)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		read_click(event.pressed)
	elif code == KEY_G and not event.is_pressed() and aiming:
		aiming = false
		Items.instance.throw_held.rpc_id(1, look_dir())
	elif code != KEY_NONE and event.is_pressed() and state != DEAD:
		match code:
			KEY_E:
				interact()
			KEY_R:
				if aim.begins_with("halyard:") and not is_flying():
					boat.req_reef.rpc_id(1, aim)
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
	crouch = not limp and key(KEY_CTRL) and not in_water
	stun = maxf(0.0, stun - dt)
	if not paused and not limp:
		var turn := Pad.stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		look(turn * turn.length() * PAD_LOOK * dt)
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
	if limp:
		recover(dt)
		return
	if can_target():
		pick_target()
	read_click(clicking())
	pointing = state != DEAD and (key(KEY_F) or click_mode == Click.POINT)
	hail_t = maxf(0.0, hail_t - dt)
	if not pointing:
		greeted.clear()
	elif hail_t == 0.0:
		greet()


# A press keeps its job until release, even if it puts a tool in the player's hand.
func read_click(down: bool) -> void:
	if not down or state == DEAD or limp:
		click_mode = Click.UP
	elif click_mode == Click.UP:
		if state == ABOARD and boat.station_of(peer) != "":
			click_mode = Click.POINT
		elif Items.instance.held_kind(peer) in [Items.ROD, Items.BUCKET]:
			click_mode = Click.TOOL
		elif aim != "" or aim_item != 0 or aim_hook >= 0:
			click_mode = Click.USE
			interact()
		else:
			click_mode = Click.POINT


func greet() -> void:
	var from := eye()
	var dir := look_dir()
	var best := INF
	var target := 0
	for id: int in all:
		var other: Player = all[id]
		if other == self or other.state == DEAD:
			continue
		# At their horizontal distance, aim anywhere from boots to head.
		var to := other.feet() - from
		var along := (to.x * dir.x + to.z * dir.z) / (dir.x * dir.x + dir.z * dir.z)
		to.y = clampf(dir.y * along, to.y, to.y + other.eye_height() + 0.2)
		var distance := to.length()
		if distance > HAIL_RANGE or dir.dot(to) <= 0.0:
			continue
		var angle := dir.angle_to(to)
		if angle < best and angle <= deg_to_rad(4.0) + atan2(0.28, distance):
			best = angle
			target = id
	if target != 0 and not greeted.has(target):
		greeted[target] = true
		hail_t = 0.8
		ahoy.rpc(take)
		take = (take + 1) % calls.size()


@rpc("authority", "call_local", "reliable")
func ahoy(index: int) -> void:
	if index < 0 or index >= calls.size():
		return
	voice.stream = calls[index]
	voice.pitch_scale = 0.92 + (hash(peer) % 13) * 0.01 + index * 0.02
	voice.play()


@rpc("authority", "call_local", "reliable")
func speak(text: String) -> void:
	said = text.strip_edges().replace("\n", " ").left(SAY_MAX)
	said_t = SAY_TIME
	said_count += 1


func interact() -> void:
	if limp:
		return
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
	if multiplayer.get_remote_sender_id() > 1 or state != ABOARD or limp:
		return
	slide_vel = v
	if v.length() < TUMBLE:
		stun = 1.0
		return
	vy = maxf(vy, 2.5)
	to_world(true)


# Lightning came down beside me.
func shock(at: Vector3) -> void:
	if limp or in_water or not state in [WORLD, ABOARD]:
		return
	var away := (feet() - at) * Vector3(1, 0, 1)
	away = away.normalized() * 5.0
	vy = 4.0
	if state == ABOARD:
		away = boat.global_basis.inverse() * away
		slide_vel = Vector2(away.x, away.z)
		to_world(true)
	else:
		fishing.stop()
		slide_vel = Vector2(away.x, away.z)
		tumble()


func tumble() -> void:
	limp = true
	jumped = true
	down_t = 0.0
	still_t = 0.0
	rising = 0.0
	pointing = false
	aiming = false
	click_mode = Click.UP
	greeted.clear()
	launch = Vector3(slide_vel.x, vy, slide_vel.y)
	lose_grip.rpc_id(1, launch)
	# pos now tracks the bottom of the pelvis instead of the soles of the boots.
	var lift := Figure.BOOT + body.leg - Ragdoll.REST - (0.12 if stocky else 0.7) * float(crouch)
	pos.y += lift
	if camera:
		camera.position.y -= lift


@rpc("authority", "call_local", "reliable")
func lose_grip(velocity: Vector3) -> void:
	if not multiplayer.is_server() or state == DEAD or not velocity.is_finite():
		return
	var items := Items.instance
	var id := items.held_id(self)
	if id:
		var hand := feet() + grip().rotated(Vector3.UP, heading())
		items.move(id, 0, -1, hand, velocity.limit_length(40.0))


func recover(dt: float) -> void:
	down_t += dt
	if in_water or (vy == 0.0 and slide_vel.length() < 0.35):
		still_t += dt
	else:
		still_t = 0.0
	if rising > 0.0 or down_t >= 5.0 - GET_UP or still_t >= (0.15 if in_water else 0.7):
		rising = minf(1.0, rising + dt / GET_UP)
		if is_equal_approx(rising, 1.0) or down_t >= 5.0:
			limp = false


# A second, smaller bounce dies on contact.
func rebound(fall: float) -> void:
	if limp and fall > 1.6:
		vy = fall * 0.25
		jumped = true
		slide_vel *= 0.8


# Smallest angle from the view direction wins. INF if out of range or out of view.
func aim_angle(target: Vector3) -> float:
	var to := target - eye()
	var angle := to.angle_to(look_dir())
	return angle if to.length() <= AIM_RANGE and angle <= AIM_CONE else INF


func can_target() -> bool:
	if paused or limp:
		return false
	if state == ABOARD:
		return not boat.sunk and boat.station_of(peer) == ""
	return state == WORLD and not in_water


func pick_target() -> void:
	var nearest := INF
	if state == ABOARD and not is_flying():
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
			if (boat.hooks[i] + Vector3.DOWN * Items.CORD).distance_to(pos) > Items.REACH:
				continue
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
	var v := -push().y
	prompt = "w  in   s  out   e  let go"
	if station == "tiller":
		v = push().x
		prompt = "a d  steer   e  let go"
	else:
		var index := station.get_slice(":", 1).to_int()
		if v > 0.0 and boat.is_headsail(index) and boat.sides[index] == (1 if station.begins_with("port") else -1):
			prompt = "the other %s sheet is cleated." % boat.spec.sails[index].name
	boat.station_axis_in.rpc_id(1, station, v)


func use_item(dt: float) -> void:
	if click_mode == Click.USE or click_mode == Click.POINT:
		return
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
	pour.rpc(look_dir())
	return true


@rpc("authority", "call_local", "unreliable")
func pour(dir: Vector3) -> void:
	Wash.pour(feet() + Vector3.UP * (grip().y + 0.15) + dir * 0.5, dir)


func tick_aboard(dt: float) -> void:
	var station := boat.station_of(peer)
	var flying := is_flying()
	# The host may grant a post after its taker has jumped; let them land on it first.
	if station != "" and not boat.sunk and not flying and not limp:
		fishing.stop()
		work_station(station)
		return
	if not limp:
		use_item(dt)
	var walk := Vector2.ZERO if limp or stun > 0.0 else move_dir()
	var p := Vector2(pos.x, pos.z)
	var floor_y := boat.deck.floor_y
	if flying:
		p += slide_vel * dt
		vy -= 9.8 * dt
		pos.y += vy * dt
		if pos.y <= floor_y:
			boat.thump.rpc_id(1, pos, MASS * -vy)
			pos.y = floor_y
			rebound(-vy)
			flying = vy > 0.0
	else:
		var res := Deck.slide_step(p, slide_vel, boat.global_basis, dt, drag())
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
		to_world()
		jumped = true
	else:
		leave_boat(walk)


# A long step carries you onto a pier or the next boat. Otherwise you go in.
func leave_boat(walk: Vector2) -> void:
	# The other end of the line won.
	if drag() != Vector2.ZERO:
		vy = 2.0
		to_world(true)
		return
	var step := walk.normalized().rotated(-boat.global_rotation.y) * 0.8
	var ashore := feet() + Vector3(step.x, 0.0, step.y)
	to_world(false, ashore)
	if limp:
		return
	if walk != Vector2.ZERO and board_at(ashore):
		return
	var ground := World.instance.ground_height(ashore.x, ashore.z)
	if ground > Sea.height(ashore.x, ashore.z) + 0.3:
		pos = Vector3(ashore.x, ground, ashore.z)


func to_world(knocked := false, ashore := Vector3.INF) -> void:
	fishing.stop()
	# Whoever leaves a moving boat keeps its speed.
	var way := boat.point_velocity(feet()) + boat.global_basis * Vector3(slide_vel.x, 0.0, slide_vel.y)
	pos = boat.to_global(pos)
	yaw = wrapf(yaw + boat.global_rotation.y, -PI, PI)
	state = WORLD
	slide_vel = Vector2(way.x, way.z)
	var relative := way
	if not knocked and not limp:
		var destination := ashore if ashore.is_finite() else pos
		var other := deck_at(destination, false)
		if other and other != boat:
			relative -= other.point_velocity(destination)
	if not limp and (knocked or relative.length() >= TUMBLE):
		vy += way.y
		tumble()


func to_boat(b: Boat, new_state: int, local: Vector3) -> void:
	boat_id = b.id
	pos = local
	yaw = wrapf(yaw - b.global_rotation.y, -PI, PI)
	var way := b.global_basis.inverse() * (Vector3(slide_vel.x, 0.0, slide_vel.y) - b.point_velocity(b.to_global(local)))
	slide_vel = Vector2(way.x, way.z) if state == WORLD and new_state == ABOARD else Vector2.ZERO
	state = new_state
	vy = 0.0
	jumped = false
	in_water = false


# Gets onto whichever boat's deck is under a world point: a careful step down, or a jump that has to land.
func board_at(p: Vector3, landing := false) -> bool:
	var b := deck_at(p, landing)
	if not b:
		return false
	var l := b.to_local(p)
	to_boat(b, ABOARD, Vector3(l.x, b.deck.floor_y, l.z))
	return true


func deck_at(p: Vector3, landing: bool) -> Boat:
	for b in Boat.fleet:
		if b.sunk or (limp and b.global_basis.y.y <= 0.35):
			continue
		var l := b.to_local(p)
		if l.y > -1.5 and l.y < (b.deck.floor_y if landing else 1.6) and b.deck.contains(l.x, l.z):
			return b
	return null


func tick_world(dt: float) -> void:
	# Nobody can swim: in deep water only feet on the bottom get you anywhere.
	if not limp and (not in_water or pos.y < World.instance.ground_height(pos.x, pos.z) + 0.01):
		var step := move_dir() * walk_speed() * dt
		pos += Vector3(step.x, 0.0, step.y)
	if in_water or vy != 0.0 or jumped:
		if in_water:
			slide_vel += drag() * dt
		pos += Vector3(slide_vel.x, 0.0, slide_vel.y) * dt
	else:
		# A big enough fish drags its angler off the pier.
		var res := Deck.slide_step(Vector2(pos.x, pos.z), slide_vel, Basis.IDENTITY, dt, drag())
		pos = Vector3(res[0].x, pos.y, res[0].y)
		slide_vel = res[1]
	vy -= 9.8 * dt
	pos.y += vy * dt
	var ground := World.instance.ground_height(pos.x, pos.z)
	var water: float = Sea.height(pos.x, pos.z)
	if pos.y <= ground:
		# Up a step without a jolt.
		var impact := -vy
		pos.y = move_toward(pos.y, ground, STEP_UP * dt) if not limp and ground - pos.y < 1.5 else ground
		vy = 0.0
		jumped = false
		rebound(impact)
	# The slack keeps a sinking player in the water while a wave drops away.
	var slack := 0.3 if in_water else 0.0
	# A stocky sailor's feet are that much nearer the surface.
	var up := Figure.TALL - Figure.SHORT - 0.2 if stocky else 0.0
	in_water = ground < water - WADE_DEPTH + up and pos.y <= water - FLOAT_DEPTH + up + slack
	if not in_water:
		sink_t = 0.0
		if not limp:
			use_item(dt)
		var fall := -vy
		if not jumped and not limp:
			board_at(pos)
		elif fall > 0.0 and board_at(pos, true):
			boat.thump.rpc_id(1, pos, MASS * fall)
			rebound(fall)
		return
	if fishing.state != Fishing.IDLE:
		fishing.stop()
	pos += Sea.current(pos) * dt
	slide_vel *= exp(-2.5 * dt)
	jumped = false
	var lines := captors()
	if lines.is_empty():
		sink_t += dt
	pos.y = maxf(ground, water - FLOAT_DEPTH + up - SINK_SPEED * sink_t)
	vy = 0.0
	for p: Player in lines:
		if apart(p) <= Fishing.LAND_AT:
			land_beside(p)
			return
	if sink_t > DROWN_TIME:
		state = DEAD
		dead_t = RESPAWN_TIME
		in_water = false
	elif not limp and sink_t < GRAB_TIME:
		for b in Boat.fleet:
			if not b.sunk and flail_by_hull(b, b.to_local(Vector3(pos.x, water, pos.z))):
				return


# Reeled right in, someone in the water comes out of it like any other fish.
func land_beside(p: Player) -> void:
	slide_vel = Vector2.ZERO
	in_water = false
	if p.state == ABOARD:
		to_boat(p.boat, ABOARD, p.pos)
		slide_vel = Vector2.ZERO
	else:
		pos = p.pos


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
