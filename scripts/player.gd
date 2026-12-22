class_name Player extends Node3D

enum { WORLD, ABOARD, CLIMB, DEAD }
const MASS := 75.0
const WALK := 2.5
const CREEP := 1.2  # crouching and swimming
const FLOAT_DEPTH := 1.35  # feet below the surface when swimming
const CLIMB_REACH := 0.7
const CLIMB_TIME := 1.5
const CLIMB_FEET := -0.6  # boat-local y while hanging on the gunwale
const DROWN_TIME := 45.0
const RESPAWN_TIME := 15.0
const LOOK_SPEED := 0.0022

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
var swimming := false
var swim_t := 0.0
var dead_t := 0.0
var climb_t := 0.0

var body: MeshInstance3D
var capsule := CapsuleMesh.new()
var label := Label3D.new()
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
	swimming = false
	swim_t = 0.0
	dead_t = 0.0
	climb_t = 0.0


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


func _physics_process(dt: float) -> void:
	if not is_multiplayer_authority():
		return
	prompt = ""
	crouch = key(KEY_CTRL) and not swimming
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


func tick_aboard(dt: float) -> void:
	var walk := Vector2.ZERO if stun > 0.0 else move_dir()
	var speed := CREEP if crouch else WALK
	var res := Deck.slide_step(Vector2(pos.x, pos.z), slide_vel, Boat.instance.global_basis, dt)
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
	swimming = false


func tick_world(dt: float) -> void:
	var step := move_dir() * (CREEP if crouch or swimming else WALK) * dt
	pos += Vector3(step.x, 0.0, step.y)
	vy -= 9.8 * dt
	pos.y += vy * dt
	var ground := World.instance.ground_height(pos.x, pos.z)
	var water: float = Sea.height(pos.x, pos.z)
	if pos.y <= ground:
		pos.y = ground
		vy = 0.0
	# The slack keeps a swimmer swimming while a wave drops away under them.
	var slack := 0.3 if swimming else 0.0
	swimming = ground < water - 1.2 and pos.y <= water - FLOAT_DEPTH + slack
	if not swimming:
		swim_t = 0.0
		var l := Boat.instance.to_local(pos)
		if not Boat.instance.sunk and l.y > -1.5 and l.y < 1.6 and Deck.contains(l.x, l.z):
			to_boat(ABOARD, Vector3(l.x, Deck.FLOOR_Y, l.z))
		return
	pos.y = water - FLOAT_DEPTH
	vy = 0.0
	swim_t += dt
	if swim_t > DROWN_TIME:
		state = DEAD
		dead_t = RESPAWN_TIME
		swimming = false
		return
	if not Boat.instance.sunk:
		swim_by_hull()


# The hull blocks swimmers, and its edge can be climbed.
func swim_by_hull() -> void:
	var boat := Boat.instance
	var l := boat.to_local(pos + Vector3.UP * FLOAT_DEPTH)
	if absf(l.y) > 1.5:
		return
	var edge := Deck.nearest_edge(l.x, l.z)
	var at: Vector2 = edge[0]
	if Deck.contains(l.x, l.z):
		var out: Vector2 = at + edge[1] * 0.15
		var pushed := boat.to_global(Vector3(out.x, l.y, out.y))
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
