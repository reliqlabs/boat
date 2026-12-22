class_name Player extends Node3D

enum { WORLD, ABOARD, CLIMB, DEAD }
const MASS := 75.0
const WALK := 2.5
const CREEP := 1.2  # crouching and walking on the bottom
const WADE_DEPTH := 1.2
const FLOAT_DEPTH := 1.35  # feet below the surface on falling in
const SINK_SPEED := 0.35
const GRAB_TIME := 3.0  # how long after falling in the gunwale is still in reach
const CLIMB_REACH := 0.7
const CLIMB_TIME := 1.5
const CLIMB_FEET := -0.6  # boat-local y while hanging on the gunwale
const DROWN_TIME := 8.0
const RESPAWN_TIME := 15.0
const LOOK_SPEED := 0.0022
const AIM_RANGE := 2.2
const AIM_CONE := deg_to_rad(30.0)
const ROD := 1
const BUCKET := 2
const BAIL_COOLDOWN := 0.8

static var mine: Player

var state := ABOARD
var pos := Vector3.ZERO  # feet; boat-local when ABOARD or CLIMB, world otherwise
var yaw := 0.0  # relative to the boat when ABOARD or CLIMB, world otherwise
var pitch := 0.0
var crouch := false
var tool := 0  # 0 hands, 1 rod, 2 bucket
var bobber := Vector3.INF  # world; INF means no line out
var tension := 0.0  # N
var display_name := ""

# Owner only from here on.
var paused := false
var prompt := ""
var slide_vel := Vector2.ZERO
var stun := 0.0
var vy := 0.0
var in_water := false
var sink_t := 0.0
var dead_t := 0.0
var climb_t := 0.0
var bail_t := 0.0
var aim := ""  # station name E would use
var aim_fish := 0  # fish id E would pick up
var note := ""  # short HUD message
var note_t := 0.0
var fishing := Fishing.new(self)

var body: MeshInstance3D
var capsule := CapsuleMesh.new()
var label := Label3D.new()
var float_mesh: MeshInstance3D  # the bobber
var camera: Camera3D
var shown_pos := Vector3.ZERO
var shown_state := -1


func _init() -> void:
	add_child(Sync.make("Sync", 0.05, ["state", "pos", "yaw", "pitch", "crouch", "tool", "bobber", "tension", "display_name"]))


func _enter_tree() -> void:
	set_multiplayer_authority(name.to_int())
	add_to_group("players")


func _exit_tree() -> void:
	if mine == self:
		mine = null


func _ready() -> void:
	capsule.radius = 0.25
	body = Greybox.add(self, capsule, Color.from_hsv(fmod(name.to_int() * 0.618034, 1.0), 0.6, 0.8))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)
	float_mesh = Greybox.add(self, Greybox.sphere(0.12), Color(0.9, 0.2, 0.1))
	float_mesh.top_level = true
	if not is_multiplayer_authority():
		return
	mine = self
	body.visible = false
	label.visible = false
	camera = Camera3D.new()
	camera.far = 3000.0
	add_child(camera)
	camera.make_current()
	display_name = Net.steam.getPersonaName() if Net.steam else "Player %s" % name
	respawn_aboard()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func respawn_aboard() -> void:
	state = ABOARD
	pos = Vector3(randf_range(-0.3, 0.3), Deck.FLOOR_Y, randf_range(-1.0, 1.3))
	yaw = 0.0
	slide_vel = Vector2.ZERO
	stun = 0.0
	vy = 0.0
	in_water = false
	sink_t = 0.0
	dead_t = 0.0
	climb_t = 0.0
	fishing.stop()


func is_on_boat() -> bool:
	return state == ABOARD or state == CLIMB


func eye_height() -> float:
	return 0.9 if crouch else 1.6


func heading() -> float:
	return yaw + (Boat.instance.global_rotation.y if is_on_boat() else 0.0)


func _process(delta: float) -> void:
	# Smooth remote players, but not across a change of coordinate frame.
	if is_multiplayer_authority() or state != shown_state:
		shown_pos = pos
	else:
		shown_pos = shown_pos.lerp(pos, 1.0 - exp(-12.0 * delta))
	shown_state = state
	var feet := Boat.instance.to_global(shown_pos) if is_on_boat() else shown_pos
	global_transform = Transform3D(Basis(Vector3.UP, heading()), feet)
	float_mesh.visible = bobber.is_finite()
	if float_mesh.visible:
		float_mesh.global_position = bobber
	if camera:
		camera.position.y = eye_height()
		camera.rotation.x = pitch
		return
	var height := 1.0 if crouch else 1.7
	if capsule.height != height:
		capsule.height = height
	body.position.y = height / 2.0
	body.visible = state != DEAD
	label.position.y = height + 0.3
	label.text = display_name


# shortcut: hardcoded keys, move to InputMap when adding rebinding or controller support
func key(code: Key) -> bool:
	return not paused and Input.is_physical_key_pressed(code)


# WASD in the current frame's (x, z), at most length 1.
func move_dir() -> Vector2:
	var v := Vector2(float(key(KEY_D)) - float(key(KEY_A)), float(key(KEY_S)) - float(key(KEY_W)))
	return v.limit_length().rotated(-yaw)


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or paused:
		return
	if event is InputEventMouseMotion:
		yaw = wrapf(yaw - event.screen_relative.x * LOOK_SPEED, -PI, PI)
		pitch = clampf(pitch - event.screen_relative.y * LOOK_SPEED, -deg_to_rad(85), deg_to_rad(85))


	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_E:
				interact()
			KEY_G:
				Boat.instance.drop_fish.rpc_id(1)
			KEY_1, KEY_2, KEY_3:
				tool = event.physical_keycode - KEY_1


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority():
		return
	prompt = ""
	aim = ""
	aim_fish = 0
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
			if dead_t <= 0.0 and not Boat.instance.sunk:
				respawn_aboard()


func interact() -> void:
	if state != ABOARD:
		return
	var held := Boat.instance.station_of(name.to_int())
	var station := held if held != "" else aim
	if station != "":
		Boat.instance.req_station.rpc_id(1, station)
	elif aim_fish != 0:
		Boat.instance.pick_fish.rpc_id(1, aim_fish)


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
func aim_angle(local_target: Vector3) -> float:
	var to := Boat.instance.to_global(local_target) - camera.global_position
	var angle := to.angle_to(-camera.global_basis.z)
	return angle if to.length() <= AIM_RANGE and angle <= AIM_CONE else INF


func pick_target() -> void:
	var boat := Boat.instance
	var nearest := INF
	for station: String in Boat.STATIONS:
		var at: Vector2 = Boat.STATIONS[station]
		if boat.stations.has(station) or at.distance_to(Vector2(pos.x, pos.z)) > Boat.REACH:
			continue
		if station == "moor" and not boat.moored and not boat.bollard_in_reach().is_finite():
			continue
		var angle := aim_angle(Vector3(at.x, 0.3, at.y))
		if angle < nearest:
			nearest = angle
			aim = station
			prompt = station_prompt(station)
	if boat.carried_by(name.to_int()):
		return
	for f in boat.fish:
		if f[4] != 0 or pos.distance_to(f[3]) > Boat.FISH_REACH:
			continue
		var angle := aim_angle(f[3])
		if angle < nearest:
			nearest = angle
			aim = ""
			aim_fish = f[0]
			prompt = "E: carry %s (%.1f kg)" % [Fish.KINDS[f[1]].name, f[2]]


func station_prompt(station: String) -> String:
	match station:
		"tiller":
			return "E: take the tiller"
		"main":
			return "E: take the mainsheet"
		"jib_p":
			return "E: take the port jib sheet"
		"jib_s":
			return "E: take the starboard jib sheet"
		"board":
			return "E: raise centerboard" if Boat.instance.board > 0.5 else "E: lower centerboard"
		_:
			return "E: cast off" if Boat.instance.moored else "E: moor"


func work_station(station: String) -> void:
	var at: Vector2 = Boat.STATIONS[station]
	pos = Vector3(at.x, Deck.FLOOR_Y, at.y)
	slide_vel = Vector2.ZERO
	var v := float(key(KEY_W)) - float(key(KEY_S))
	prompt = "W: sheet in  S: ease  E: let go"
	if station == "tiller":
		v = float(key(KEY_D)) - float(key(KEY_A))
		prompt = "A/D: tiller  E: let go"
	elif v > 0.0 and Boat.instance.jib_side == {"jib_p": 1, "jib_s": -1}.get(station, 2):
		prompt = "The other jib sheet is still cleated"
	Boat.instance.station_axis_in.rpc_id(1, station, v)


func use_tool(dt: float, haul: Array) -> void:
	if tool == ROD and not haul:
		fishing.tick(dt)
	elif fishing.state != Fishing.IDLE:
		fishing.stop()
	if tool == BUCKET and bail_t == 0.0 and clicking():
		bail_t = BAIL_COOLDOWN
		Boat.instance.bail.rpc_id(1)


func clicking() -> bool:
	return not paused and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


func cancelling() -> bool:
	return not paused and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)


func tick_aboard(dt: float) -> void:
	var station := Boat.instance.station_of(name.to_int())
	if station != "" and not Boat.instance.sunk:
		fishing.stop()
		work_station(station)
		return
	pick_target()
	var haul := Boat.instance.carried_by(name.to_int())
	use_tool(dt, haul)
	var walk := Vector2.ZERO if stun > 0.0 else move_dir()
	var speed := CREEP if crouch else WALK
	if haul:
		speed *= clampf(1.0 - haul[2] / 120.0, 0.15, 1.0)
	var res := Deck.slide_step(Vector2(pos.x, pos.z), slide_vel, Boat.instance.global_basis, dt, fishing.drag())
	slide_vel = res[1]
	var p: Vector2 = res[0] + walk * speed * dt
	pos = Vector3(p.x, Deck.FLOOR_Y, p.y)
	if Boat.instance.sunk or not Deck.contains(p.x, p.y):
		leave_boat(walk)


func leave_boat(walk: Vector2) -> void:
	var step := walk.normalized().rotated(-Boat.instance.global_rotation.y) * 0.8
	to_world()
	var ashore := pos + Vector3(step.x, 0.0, step.y)
	var ground := World.instance.ground_height(ashore.x, ashore.z)
	if ground > Sea.height(ashore.x, ashore.z) + 0.3:
		pos = Vector3(ashore.x, ground, ashore.z)


func to_world() -> void:
	fishing.stop()
	pos = Boat.instance.to_global(pos)
	yaw = wrapf(yaw + Boat.instance.global_rotation.y, -PI, PI)
	state = WORLD
	slide_vel = Vector2.ZERO
	vy = 0.0


func to_boat(new_state: int, local: Vector3) -> void:
	pos = local
	yaw = wrapf(yaw - Boat.instance.global_rotation.y, -PI, PI)
	state = new_state
	slide_vel = Vector2.ZERO
	in_water = false


func tick_world(dt: float) -> void:
	# Nobody can swim: in deep water only feet on the bottom get you anywhere.
	if not in_water or pos.y < World.instance.ground_height(pos.x, pos.z) + 0.01:
		var step := move_dir() * (CREEP if crouch or in_water else WALK) * dt
		pos += Vector3(step.x, 0.0, step.y)
	vy -= 9.8 * dt
	pos.y += vy * dt
	var ground := World.instance.ground_height(pos.x, pos.z)
	var water: float = Sea.height(pos.x, pos.z)
	if pos.y <= ground:
		pos.y = ground
		vy = 0.0
	# The slack keeps a sinking player in the water while a wave drops away.
	var slack := 0.3 if in_water else 0.0
	in_water = ground < water - WADE_DEPTH and pos.y <= water - FLOAT_DEPTH + slack
	var boat := Boat.instance
	if not in_water:
		sink_t = 0.0
		var l := boat.to_local(pos)
		if not boat.sunk and l.y > -1.5 and l.y < 1.6 and Deck.contains(l.x, l.z):
			to_boat(ABOARD, Vector3(l.x, Deck.FLOOR_Y, l.z))
		return
	sink_t += dt
	pos.y = maxf(ground, water - FLOAT_DEPTH - SINK_SPEED * sink_t)
	vy = 0.0
	if sink_t > DROWN_TIME:
		state = DEAD
		dead_t = RESPAWN_TIME
		in_water = false
	elif sink_t < GRAB_TIME and not boat.sunk:
		flail_by_hull(boat.to_local(Vector3(pos.x, water, pos.z)))


# The hull pushes people in the water aside, and its edge can be grabbed. l is boat-local, at the surface.
func flail_by_hull(l: Vector3) -> void:
	if absf(l.y) > 1.5:
		return
	var edge := Deck.nearest_edge(l.x, l.z)
	var at: Vector2 = edge[0]
	if Deck.contains(l.x, l.z):
		var out: Vector2 = at + edge[1] * 0.15
		var pushed := Boat.instance.to_global(Vector3(out.x, l.y, out.y))
		pos.x = pushed.x
		pos.z = pushed.z
	if at.distance_to(Vector2(l.x, l.z)) > CLIMB_REACH:
		return
	prompt = "Hold E: climb aboard"
	if key(KEY_E):
		climb_t = 0.0
		to_boat(CLIMB, Vector3(at.x, CLIMB_FEET, at.y))


func tick_climb(dt: float) -> void:
	if not key(KEY_E) or Boat.instance.sunk:
		to_world()
		return
	prompt = "Climbing..."
	climb_t += dt
	if climb_t < CLIMB_TIME:
		return
	var normal: Vector2 = Deck.nearest_edge(pos.x, pos.z)[1]
	pos = Vector3(move_toward(pos.x, 0.0, 0.3 * absf(normal.x)), Deck.FLOOR_Y, pos.z - 0.3 * normal.y)
	state = ABOARD
