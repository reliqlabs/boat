class_name Fishing extends RefCounted

# The angler's own client runs the whole fight; the host only hears about a landed fish.

enum { IDLE, CHARGING, WAITING, BITE, FIGHT }
const CHARGE_TIME := 1.2
const CAST_MIN := 4.0
const CAST_MAX := 18.0
const LEASH := 30.0  # m, a waiting line is dropped beyond this
const SPOOL := 40.0  # m of line
const LAND_AT := 2.0
const LINE_LIMIT := 600.0  # N
const SNAP_TIME := 0.6
const HOLD_STANDING := 250.0  # N an angler resists before being dragged
const HOLD_CROUCHED := 500.0

var angler: Player
var state := IDLE
var charge := 0.0
var wait_t := 0.0
var bite_t := 0.0
var species := 0
var mass := 0.0
var pull := 0.0
var stamina := 0.0
var dist := 0.0
var dir := Vector2.ZERO
var running := false
var phase_t := 0.0
var over_t := 0.0
var was_down := false


func _init(owner: Player) -> void:
	angler = owner


func stop(note := "") -> void:
	state = IDLE
	angler.bobber = Vector3.INF
	angler.tension = 0.0
	if note != "":
		angler.say(note)


func tick(dt: float) -> void:
	var down := angler.clicking()
	var pressed := down and not was_down
	was_down = down
	if angler.cancelling():
		stop()
	match state:
		IDLE:
			if pressed:
				state = CHARGING
				charge = 0.0
		CHARGING:
			charge = minf(1.0, charge + dt / CHARGE_TIME)
			if not down:
				cast_line()
		WAITING:
			wait_t -= dt
			float_bobber(0.0)
			if angler.camera.global_position.distance_to(angler.bobber) > LEASH:
				stop()
			elif wait_t <= 0.0:
				state = BITE
				bite_t = 1.0
		BITE:
			bite_t -= dt
			float_bobber(-0.3)
			if pressed:
				hook()
			elif bite_t <= 0.0:
				wait_for_bite()
		FIGHT:
			fight(dt, down)


func cast_line() -> void:
	var at := angler.camera.global_position + Vector3.FORWARD.rotated(Vector3.UP, angler.heading()) * lerpf(CAST_MIN, CAST_MAX, charge)
	if World.instance.ground_height(at.x, at.z) > Sea.height(at.x, at.z) - 0.3:
		stop()
		return
	angler.bobber = at
	float_bobber(0.0)
	wait_for_bite()


func wait_for_bite() -> void:
	state = WAITING
	wait_t = randf_range(4.0, 25.0)


func float_bobber(offset: float) -> void:
	angler.bobber.y = Sea.height(angler.bobber.x, angler.bobber.z) + offset


func hook() -> void:
	species = Fish.roll()
	var kind: Dictionary = Fish.KINDS[species]
	mass = lerpf(kind.min, kind.max, randf() * randf())
	pull = kind.pull * lerpf(0.6, 1.0, inverse_lerp(kind.min, kind.max, mass))
	stamina = kind.stamina * randf_range(0.7, 1.3)
	var line := angler.bobber - angler.global_position
	dist = Vector2(line.x, line.z).length()
	dir = Vector2(line.x, line.z).normalized()
	running = true
	phase_t = randf_range(1.0, 3.0)
	over_t = 0.0
	state = FIGHT


func fight(dt: float, reeling: bool) -> void:
	phase_t -= dt
	if phase_t <= 0.0:
		running = not running
		phase_t = randf_range(1.0, 3.0) if running else randf_range(1.0, 2.5)
	if stamina <= 0.0:
		running = false

	var target := pull * 0.1
	if running and reeling:
		target = pull * 1.5
	elif running:
		target = pull * 0.6
		dist += 2.0 * dt
	elif reeling:
		target = pull * 0.4
		dist -= 1.5 * dt
	if reeling:
		stamina -= dt
	elif running:
		stamina -= 0.5 * dt

	angler.tension = lerpf(angler.tension, target, 1.0 - exp(-6.0 * dt))
	dir = dir.rotated(randf_range(-1.0, 1.0) * deg_to_rad(20.0) * dt)
	angler.bobber = angler.global_position + Vector3(dir.x, 0.0, dir.y) * dist
	float_bobber(0.0)

	over_t = maxf(0.0, over_t + (dt if angler.tension > LINE_LIMIT else -dt))
	if over_t > SNAP_TIME:
		stop("Line snapped")
	elif dist > SPOOL:
		stop("Spooled")
	elif dist <= LAND_AT:
		Boat.instance.land_fish.rpc_id(1, species, mass)
		stop()


# Acceleration on the angler toward the fish, in boat-local (x, z).
func drag() -> Vector2:
	if state != FIGHT:
		return Vector2.ZERO
	var spare := angler.tension - (HOLD_CROUCHED if angler.crouch else HOLD_STANDING)
	var toward := Boat.instance.to_local(angler.bobber) - angler.pos
	return Vector2(toward.x, toward.z).normalized() * maxf(0.0, spare) / Player.MASS
