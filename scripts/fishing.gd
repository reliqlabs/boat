class_name Fishing extends RefCounted

# Works from a boat, a pier or the beach. The angler's own client runs the whole fight; the host only hears
# about a landed fish. A float that flies into someone hooks them instead; their own client moves them.

enum { IDLE, CHARGING, CASTING, WAITING, BITE, FIGHT }
const CHARGE_TIME := 1.2
const CAST_MIN := 4.0
const CAST_MAX := 18.0
const SPOOL := 40.0  # m of line
const LAND_AT := 2.0
const STRIKE_TIME := 1.5  # s to click once it bites
const LINE_LIMIT := 600.0  # N
const SNAP_TIME := 0.6
const JERK_TIME := 0.28  # s, and then a run's first jerk is over; too short to snap the line
const JERK := 2.6  # times its pull
const HOLD_STANDING := 250.0  # N an angler resists before being dragged
const HOLD_CROUCHED := 500.0
const HIT := 0.4  # m from the middle of someone that a float still catches on them
const REEL := 1.5  # m/s
const STRETCH := 300.0  # N for each m a line with a person on it is too short
const SLIP := 3.0  # 1/s at which that eases off while nobody reels

var angler: Player
var state := IDLE
var charge := 0.0
var mark := Vector3.ZERO  # where the float is flying to
var cast_t := 0.0  # 0 at the rod .. 1 in the water
var wait_t := 0.0
var pull := 0.0
var stamina := 0.0
var dist := 0.0  # m of line out
var dir := Vector2.ZERO
var running: bool:
	get:
		return angler.run_time >= 0.0
var phase_t := 0.0
var over_t := 0.0
var was_down := false


func _init(owner: Player) -> void:
	angler = owner


func stop(note := "") -> void:
	state = IDLE
	angler.bobber = Vector3.INF
	angler.tension = 0.0
	angler.bite_t = 0.0
	angler.hooked = -1
	angler.hooked_kg = 0.0
	angler.snagged = 0
	angler.run_time = -1.0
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
				mark = aim()
				state = CASTING
				cast_t = 0.0
		CASTING:
			var from := lob(mark, cast_t)
			cast_t = minf(1.0, cast_t + dt / (0.25 + 0.04 * angler.feet().distance_to(mark)))
			angler.bobber = lob(mark, cast_t)
			var hit := struck(from, angler.bobber)
			if hit:
				snag(hit)
			elif cast_t == 1.0 and is_dry(mark):
				stop("no water there.")
			elif cast_t == 1.0:
				var line := mark - angler.feet()
				dist = Vector2(line.x, line.z).length()
				wait_for_bite()
		WAITING:
			wait_t -= dt
			var nibble := maxf(0.0, 1.0 - absf(wait_t - 0.9) * 7.0) + maxf(0.0, 1.0 - absf(wait_t - 0.4) * 7.0)
			float_bobber(-0.14 * nibble)
			if wait_t <= 0.0:
				state = BITE
				angler.bite_t = STRIKE_TIME
			tow()
		BITE:
			angler.bite_t -= dt
			var cycle := fposmod(STRIKE_TIME - angler.bite_t, 0.5)
			float_bobber(-0.6 + 0.68 * smoothstep(0.19, 0.36, cycle) - 0.68 * smoothstep(0.4, 0.5, cycle))
			if pressed:
				hook()
			elif angler.bite_t <= 0.0:
				angler.say("it got away.")
				wait_for_bite()
			else:
				tow()
		FIGHT:
			if angler.snagged != 0:
				haul(dt, down)
			else:
				fight(dt, down)


# Where the float would come down if it were cast now: on the water, the ground or a deck.
func aim() -> Vector3:
	var at := angler.eye() + Vector3.FORWARD.rotated(Vector3.UP, angler.heading()) * lerpf(CAST_MIN, CAST_MAX, charge)
	at.y = maxf(Sea.height(at.x, at.z), World.instance.ground_height(at.x, at.z))
	var b := angler.deck_at(at, false)
	if b:
		var l := b.to_local(at)
		at.y = b.to_global(Vector3(l.x, b.deck.floor_y, l.z)).y
	return at


func is_dry(at: Vector3) -> bool:
	return World.instance.ground_height(at.x, at.z) > Sea.height(at.x, at.z) - 0.3 or angler.deck_at(at, false) != null


# Whoever the float has just flown into.
func struck(from: Vector3, to: Vector3) -> Player:
	for p: Player in Player.all.values():
		if p == angler or p.state == Player.DEAD:
			continue
		var top := p.feet() + Vector3.UP * (0.3 if p.limp else p.eye_height())
		# The hook hangs under its float, so it still finds someone going down.
		if p.state == Player.WORLD:
			top.y = maxf(top.y, Sea.height(top.x, top.z))
		var near := Geometry3D.get_closest_points_between_segments(from, to, p.feet(), top)
		if near[0].distance_to(near[1]) < HIT:
			return p
	return null


func lob(to: Vector3, t: float) -> Vector3:
	# Not from the rod as drawn, or whom it hits would depend on the frame rate.
	var from := Items.instance.tip(angler, Transform3D(Basis(Vector3.UP, angler.heading()), angler.feet()))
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
	angler.bite_t = 0.0
	wait_t = randf_range(3.0, 12.0)


# A moving boat drags the float along behind it.
func tow() -> void:
	var line := (angler.bobber - angler.feet()) * Vector3(1, 0, 1)
	var taut := line.length() - dist
	if taut <= 0.01:
		return
	angler.bobber -= line.normalized() * taut
	var at := angler.bobber
	if World.instance.ground_height(at.x, at.z) > Sea.height(at.x, at.z) - 0.3:
		stop("no water there.")


func float_bobber(offset: float) -> void:
	angler.bobber.y = Sea.height(angler.bobber.x, angler.bobber.z) + offset


func hook() -> void:
	angler.bite_t = 0.0
	angler.hooked = Fish.roll()
	var kind := Fish.kind(angler.hooked)
	angler.hooked_kg = lerpf(kind.min, kind.max, randf() * randf())
	pull = kind.pull * lerpf(0.6, 1.0, inverse_lerp(kind.min, kind.max, angler.hooked_kg))
	stamina = kind.stamina * randf_range(0.7, 1.3)
	var line := angler.bobber - angler.feet()
	dist = Vector2(line.x, line.z).length()
	dir = Vector2(line.x, line.z).normalized()
	angler.run_time = 0.0
	phase_t = randf_range(1.0, 3.0)
	over_t = 0.0
	state = FIGHT


func snag(catch: Player) -> void:
	angler.snagged = catch.peer
	dist = angler.apart(catch)
	over_t = 0.0
	state = FIGHT


# Someone on the line pulls as hard as they stretch it. It runs out while nobody reels.
func haul(dt: float, reeling: bool) -> void:
	var catch: Player = Player.all.get(angler.snagged)
	if not catch or catch.state == Player.DEAD:
		stop("it got away.")
		return
	angler.bobber = catch.feet() + Vector3.UP * catch.chest()
	var gap := angler.apart(catch)
	dist = minf(dist, gap)
	dist = maxf(0.0, dist - REEL * dt) if reeling else lerpf(gap, dist, exp(-SLIP * dt))
	angler.tension = (gap - dist) * STRETCH
	# One in the water stays on the line until they have come out of it.
	var wet := catch.state == Player.WORLD and catch.pos.y < Sea.height(catch.pos.x, catch.pos.z) - 0.5
	if holds(dt) and gap <= LAND_AT and not wet:
		stop("%s, %.1f kg." % [catch.display_name, Player.MASS])


# False once the line is lost.
func holds(dt: float) -> bool:
	over_t = maxf(0.0, over_t + (dt if angler.tension > LINE_LIMIT else -dt))
	if over_t > SNAP_TIME:
		stop("the line snapped.")
	elif dist > SPOOL:
		stop("out of line.")
	return state == FIGHT


func fight(dt: float, reeling: bool) -> void:
	phase_t -= dt
	if phase_t <= 0.0:
		angler.run_time = -1.0 if running else 0.0
		phase_t = randf_range(1.0, 3.0) if running else randf_range(1.0, 2.5)
	if stamina <= 0.0:
		angler.run_time = -1.0
	if running:
		angler.run_time += dt

	var target := pull * 0.1
	if running and reeling:
		target = pull * 1.5
	elif running:
		target = pull * 0.6
		dist += 2.0 * dt
	elif reeling:
		target = pull * 0.4
		dist -= REEL * dt
	if reeling:
		stamina -= dt
	elif running:
		stamina -= 0.5 * dt

	var jerk := running and angler.run_time < JERK_TIME
	if jerk:
		target = pull * JERK
	angler.tension = lerpf(angler.tension, target, 1.0 - exp((-20.0 if jerk else -6.0) * dt))
	dir = dir.rotated(randf_range(-1.0, 1.0) * deg_to_rad(20.0) * dt)
	var surge := sin(PI * clampf(angler.run_time, 0.0, 1.0))
	var across := Vector3(-dir.y, 0.0, dir.x)
	angler.bobber = angler.feet() + Vector3(dir.x, 0.0, dir.y) * (dist + 0.8 * surge) + across * sin(Sea.time * 5.0) * (0.12 + 0.4 * surge)
	var leap := clampf((angler.run_time - 0.1) / 0.8, 0.0, 1.0)
	float_bobber(4.0 * leap * (1.0 - leap) * (0.4 + 0.32 * Fish.length(angler.hooked_kg)))

	if holds(dt) and dist <= LAND_AT:
		Items.instance.land_fish.rpc_id(1, angler.hooked, angler.hooked_kg)
		stop("%s, %.1f kg." % [Fish.names[angler.hooked][0], angler.hooked_kg])
