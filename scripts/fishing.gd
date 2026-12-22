class_name Fishing extends RefCounted

# Works from a boat, a pier or the beach. The angler's own client runs the whole fight; the host only hears
# about a landed fish.

enum { IDLE, CHARGING, CASTING, WAITING, BITE, FIGHT }
const CHARGE_TIME := 1.2
const CAST_MIN := 4.0
const CAST_MAX := 18.0
const LEASH := 30.0  # m, a waiting line is dropped beyond this
const SPOOL := 40.0  # m of line
const LAND_AT := 2.0
const STRIKE_TIME := 1.5  # s to click once it bites
const LINE_LIMIT := 600.0  # N
const SNAP_TIME := 0.6
const HOLD_STANDING := 250.0  # N an angler resists before being dragged
const HOLD_CROUCHED := 500.0

var angler: Player
var state := IDLE
var charge := 0.0
var mark := Vector3.ZERO  # where the float is flying to
var cast_t := 0.0  # 0 at the rod .. 1 in the water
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
		CASTING:
			cast_t = minf(1.0, cast_t + dt / (0.25 + 0.04 * angler.feet().distance_to(mark)))
			angler.bobber = lob(mark, cast_t)
			if cast_t == 1.0:
				wait_for_bite()
		WAITING:
			wait_t -= dt
			float_bobber(0.0)
			if angler.eye().distance_to(angler.bobber) > LEASH:
				stop("out of line.")
			elif wait_t <= 0.0:
				state = BITE
				bite_t = STRIKE_TIME
		BITE:
			bite_t -= dt
			float_bobber(-0.3)
			if pressed:
				hook()
			elif bite_t <= 0.0:
				angler.say("it got away.")
				wait_for_bite()
		FIGHT:
			fight(dt, down)


func cast_line() -> void:
	mark = aim()
	var in_boat := func(b: Boat) -> bool:
		var l := b.to_local(mark)
		return not b.sunk and b.deck.contains(l.x, l.z)
	if World.instance.ground_height(mark.x, mark.z) > mark.y - 0.3 or Boat.fleet.any(in_boat):
		stop("no water there.")
		return
	state = CASTING
	cast_t = 0.0


# Where the float would land if it were cast now.
func aim() -> Vector3:
	var at := angler.eye() + Vector3.FORWARD.rotated(Vector3.UP, angler.heading()) * lerpf(CAST_MIN, CAST_MAX, charge)
	at.y = Sea.height(at.x, at.z)
	return at


func lob(to: Vector3, t: float) -> Vector3:
	var from := Items.instance.tip(angler)
	return from.lerp(to, t) + Vector3.UP * from.distance_to(to) * 0.7 * t * (1.0 - t)


# The way of a cast, for drawing.
func arc() -> PackedVector3Array:
	var path := PackedVector3Array()
	var to := aim()
	for i in 25:
		path.append(lob(to, i / 24.0))
	return path


# What to do now, for the screen.
func hint() -> String:
	match state:
		CHARGING:
			return "let go to cast."
		CASTING, WAITING:
			return "wait. right click gives up."
		BITE:
			return "click."
		FIGHT:
			var strong := running and pull * 1.5 > LINE_LIMIT
			return "%s %d m." % ["it's running. let go." if strong else "hold to reel.", ceili(dist)]
	return "hold to cast."


func wait_for_bite() -> void:
	state = WAITING
	wait_t = randf_range(3.0, 12.0)


func float_bobber(offset: float) -> void:
	angler.bobber.y = Sea.height(angler.bobber.x, angler.bobber.z) + offset


func hook() -> void:
	species = Fish.roll()
	var kind: Dictionary = Fish.KINDS[species]
	mass = lerpf(kind.min, kind.max, randf() * randf())
	pull = kind.pull * lerpf(0.6, 1.0, inverse_lerp(kind.min, kind.max, mass))
	stamina = kind.stamina * randf_range(0.7, 1.3)
	var line := angler.bobber - angler.feet()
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
	angler.bobber = angler.feet() + Vector3(dir.x, 0.0, dir.y) * dist
	float_bobber(0.0)

	over_t = maxf(0.0, over_t + (dt if angler.tension > LINE_LIMIT else -dt))
	if over_t > SNAP_TIME:
		stop("the line snapped.")
	elif dist > SPOOL:
		stop("out of line.")
	elif dist <= LAND_AT:
		Items.instance.land_fish.rpc_id(1, species, mass)
		stop("%s, %.1f kg." % [Fish.KINDS[species].name, mass])


# Acceleration on the angler toward the fish, in the (x, z) of whatever they stand on.
func drag() -> Vector2:
	if state != FIGHT:
		return Vector2.ZERO
	var spare := angler.tension - (HOLD_CROUCHED if angler.crouch else HOLD_STANDING)
	var toward := (angler.boat.to_local(angler.bobber) if angler.is_on_boat() else angler.bobber) - angler.pos
	return Vector2(toward.x, toward.z).normalized() * maxf(0.0, spare) / Player.MASS
