class_name Stage extends Node

# Base of every filmed shot. The game runs as it always does; a shot only sets the scene, tells the crew what
# to do and points the camera. Override action(). Film with demo/record.sh.

const PRAM := 0  # indices in Boat.fleet
const DINGHY := 1
const SCHOONER := 2
const PRAM_2 := 3
const DINGHY_2 := 4
const KETCH := 5

var game: Game
var me: Player  # the real local player; me.camera is the true first-person view
var cam := Camera3D.new()
var courses := {}  # Boat -> heading (rad) its autopilot steers
var trimmed := {}  # Boat -> true while its sails are trimmed for it
var hand := 0.004  # rad of camera sway

var _ride: Boat
var _offset := Vector3.ZERO
var _look := Vector3.ZERO
var _level := 1.0
var _ease := 6.0
var _base := Transform3D.IDENTITY
var _shake := 0.0
var _next := 2
var _clip := ""


func action() -> void:
	pass


func _ready() -> void:
	process_priority = 50
	while not Player.mine:
		await get_tree().process_frame
	game = get_tree().current_scene
	me = Player.mine
	me.paused = true
	hud(false)
	cam.far = 3000.0
	add_child(cam)
	cam.make_current()
	await secs(0.2)
	await action()
	cut()
	get_tree().quit()


# --- Time and film ---

func secs(t: float) -> void:
	for i in roundi(t * 60.0):
		await get_tree().physics_frame


# Starts and ends a named clip. One shot script may film several.
func roll(clip: String) -> void:
	cut()
	_clip = clip
	print("ROLL %s %d" % [clip, Engine.get_process_frames()])


func cut() -> void:
	if _clip != "":
		print("CUT %s %d" % [_clip, Engine.get_process_frames()])
	_clip = ""


func hud(shown: bool) -> void:
	(game.get_node("HUD") as CanvasLayer).visible = shown
	# The outline of what I could use is screen help too.
	for c in me.get_children():
		if c is Highlight:
			c.visible = false
			c.set_process(shown)


# --- Sea and sky ---

# speed in m/s: 4 gentle, 8 fresh with whitecaps, 13 near gale, 17 gale. Waves follow it.
func weather(speed: float, hour: float) -> void:
	Sea.forced = speed
	Sea.storm_override = 0.0
	Sea.time = fposmod(hour - DayCycle.START_HOUR, 24.0) / 24.0 * DayCycle.DAY


# Level unit vector the wind blows toward.
func downwind() -> Vector3:
	return Vector3(cos(Sea.prevailing), 0.0, sin(Sea.prevailing))


# Somewhere at least this far from every island's shore.
func open_water(clear := 300.0) -> Vector3:
	for ring in range(0, 40):
		for k in 16:
			var at := Vector2.from_angle(TAU * k / 16.0) * ring * 60.0
			if World.instance.islands.all(func(i: Dictionary) -> bool: return at.distance_to(i.pos) > i.r * 1.6 + clear):
				return Vector3(at.x, 0.0, at.y)
	return Vector3.ZERO


# --- Boats ---

# The heading (rad about Y) of a boat whose bow points along dir.
func heading(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


# A fresh, whole boat at a spot, sails up unless told otherwise, already making way.
func put_boat(which: int, at: Vector3, bow: Vector3, speed := 0.0, sails := 1.0) -> Boat:
	var b := Boat.fleet[which]
	at.y = Sea.height(at.x, at.z) + 0.1
	b.reset(Transform3D(Basis(Vector3.UP, heading(bow)), at))
	b.lines = []
	b.moored = false
	b.hoists.fill(sails)
	b.hoist_targets.fill(sails)
	b.linear_velocity = bow.normalized() * speed
	b.way = b.linear_velocity
	b.was = b.linear_velocity
	trimmed[b] = true
	return b


# Steers toward a heading, if somebody holds the tiller. Call again to turn; courses.erase(b) lets go.
func course(b: Boat, dir: Vector3) -> void:
	courses[b] = heading(dir)


func _physics_process(dt: float) -> void:
	for b: Boat in courses:
		var off := wrapf(courses[b] - b.global_rotation.y, -PI, PI)
		var blade := clampf(-1.6 * off + 0.9 * b.angular_velocity.y, -Boat.MAX_RUDDER, Boat.MAX_RUDDER)
		b.axis["tiller"] = clampf((b.rudder - blade) / (deg_to_rad(50.0) * dt), -1.0, 1.0)
	for b: Boat in trimmed:
		if not trimmed[b]:
			continue
		for i in b.trims.size():
			var trim := clampf(absf(b.aw_angle) - deg_to_rad(22.0), deg_to_rad(10.0), deg_to_rad(80.0))
			b.trims[i] = trim
			if b.is_headsail(i):
				b.sides[i] = 1 if b.aw_angle > 0.0 else -1


# --- Crew ---

# A new crew member on a boat, at boat-local (x, z). yaw is relative to the boat; 0 faces the bow.
func crew(b: Boat, at: Vector2, yaw := 0.0) -> Actor:
	var a := ashore(Vector3.ZERO)
	a.to_boat(b, Player.ABOARD, Vector3(at.x, b.deck.floor_y, at.y))
	a.slide_vel = Vector2.ZERO  # at home on a moving boat
	a.yaw = yaw
	return a


# A new crew member standing in the world. The ground, or the sea, takes it from there.
func ashore(at: Vector3, yaw := 0.0) -> Actor:
	var a := Actor.new()
	a.name = str(_next)
	_next += 1
	game.players.add_child(a)
	# Simulated here, like the host's own player.
	a.set_multiplayer_authority(1)
	a.label.visible = false
	a.pos = at
	a.yaw = yaw
	return a


# Puts someone at a post: "tiller", "sheet:0", "halyard:0"... They stay until it is erased from b.stations.
func post(a: Player, b: Boat, station: String) -> void:
	if a.state != Player.ABOARD or a.boat_id != b.id:
		a.to_boat(b, Player.ABOARD, Vector3(b.places[station].x, b.deck.floor_y, b.places[station].y))
		a.slide_vel = Vector2.ZERO
	b.stations[station] = a.peer


func give(a: Player, kind: int, kg := 0.0) -> int:
	var items := Items.instance
	var id := items.next_id
	items.spawn(kind, kg if kg > 0.0 else Items.GEAR[kind][1], -1, a.feet())
	items.move(id, a.peer, -1, a.feet())
	return id


# Turns someone to look at a point in the world.
func face(a: Player, at: Vector3) -> void:
	var to := at - a.eye()
	a.yaw = wrapf(atan2(-to.x, -to.z) - (a.boat.global_rotation.y if a.is_on_boat() else 0.0), -PI, PI)
	a.pitch = atan2(to.y, Vector2(to.x, to.z).length())


# Aims a throw so it comes down as near as it can to a boat-local spot on a (moving) boat. Returns the miss in m.
func aim_throw(a: Player, b: Boat, spot: Vector3) -> float:
	var kg: float = Items.instance.held_by(a.peer).kg
	face(a, b.to_global(spot))
	var yaw := a.yaw
	var best := [INF, a.yaw, a.pitch]
	for i in range(-12, 13):
		for j in range(-4, 16):
			a.yaw = yaw + i * 0.03
			a.pitch = j * 0.06
			var path := Items.instance.flight(a, kg)
			var miss := path[-1].distance_to(b.to_global(spot))
			if miss < best[0]:
				best = [miss, a.yaw, a.pitch]
	a.yaw = best[1]
	a.pitch = best[2]
	return best[0]


# The game's own throw.
func throw(a: Player) -> void:
	var items := Items.instance
	var id := items.held_id(a)
	var from := items.launch(a, items.all[id].kg, a.look_dir())
	items.move(id, 0, -1, from[0], from[1])


# Real input for me; unpause me first.
func click(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	Input.parse_input_event(e)


func press(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)


# --- Camera ---

func look_from(from: Vector3, to: Vector3, fov := 60.0) -> void:
	_ride = null
	cam.fov = fov
	cam.make_current()
	_base = Transform3D(Basis.looking_at(to - from), from)


# Rides along with a boat: offset and look are in the boat's axes (x starboard, y up, z aft). level 1 keeps the
# horizon flat, 0 leans with the hull. ease is how tightly it follows; higher is stiffer.
func ride(b: Boat, offset: Vector3, look: Vector3, fov := 60.0, level := 1.0, ease := 6.0) -> void:
	_ride = b
	_offset = offset
	_look = look
	_level = level
	_ease = ease
	cam.fov = fov
	cam.make_current()
	_base = _seat()


# Through a crew member's eyes. For me use me.camera.make_current() instead.
func pov(a: Player, fov := 75.0) -> void:
	_ride = null
	cam.fov = fov
	cam.make_current()
	a.body.visible = false
	_base = Transform3D(Basis.looking_at(a.look_dir()), a.eye())


func shake(strength: float) -> void:
	_shake = strength


func _seat() -> Transform3D:
	var flat := Basis(Vector3.UP, _ride.global_rotation.y)
	var frame := Basis(_ride.global_basis.get_rotation_quaternion().slerp(flat.get_rotation_quaternion(), _level))
	var from := _ride.global_position + frame * _offset
	var to := _ride.global_position + frame * _look
	return Transform3D(Basis.looking_at(to - from, frame.y), from)


func _process(delta: float) -> void:
	if not cam.current:
		return
	if _ride:
		var goal := _seat()
		var k := 1.0 - exp(-_ease * delta)
		# Keeps pace with the boat and eases only the difference.
		_base.origin += _ride.linear_velocity * delta
		_base = Transform3D(Basis(_base.basis.get_rotation_quaternion().slerp(goal.basis.get_rotation_quaternion(), k)), _base.origin.lerp(goal.origin, k))
	_shake = move_toward(_shake, 0.0, _shake * 4.0 * delta + 0.0005)
	var t := Engine.get_process_frames() / 60.0
	var sway := Vector3(sin(t * 1.9) + 0.6 * sin(t * 4.3), sin(t * 1.4 + 2.0) + 0.6 * sin(t * 5.1), 0.5 * sin(t * 1.1)) * hand
	var jolt := Vector3(sin(t * 61.0), sin(t * 73.0 + 1.0), sin(t * 47.0)) * _shake
	cam.global_transform = Transform3D(_base.basis * Basis.from_euler(sway + jolt), _base.origin)
