class_name Whale extends Node3D

# Now and then a whale throws itself out of deep water beside a boat that is being sailed, and some of those
# times it comes down on it. The host picks the moment; every peer draws the leap for itself. Only the host's
# whale is solid.

const EVERY := 240.0  # s, with at most one leap in each
const CHANCE := 0.6
const ON_TARGET := 0.4  # of the leaps
const DEEP := -12.0  # ground below this leaves it room
const BOIL := 2.0  # s of white water before it comes
const BELOW := 5.0  # m under the surface it sets off
const RISE := 13.0  # m/s
const ALONG := 3.5  # m/s
const AIR := 2.1  # s from setting off to lying on the sea
const BRAKE := 2.2  # per s, by the water
const GONE := 7.0  # s
const GIRTH := 1.0
const NOSE := Vector3(0, 0, -3.6)
const TAIL := Vector3(0, 0, 4.6)
const FLING := 7.0  # m/s

static var instance: Whale

var fluke: MeshInstance3D
var body := AnimatableBody3D.new()
var solid := CollisionShape3D.new()
var from := Vector3.ZERO  # at the surface, above where it sets off
var course := 0.0  # rad about Y
var t := INF  # s since it set off; negative while the water boils
var flung := {}  # peer id -> true, everyone it has thrown this time; host only
var spell := -1
var due := INF  # Sea.time


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	visible = false
	fluke = build(self)
	var shape := CapsuleShape3D.new()
	shape.radius = GIRTH
	shape.height = TAIL.z - NOSE.z + 2.0 * GIRTH
	solid.shape = shape
	solid.disabled = true
	solid.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0), (NOSE + TAIL) / 2.0)
	body.sync_to_physics = false
	body.add_child(solid)
	add_child(body)


# Nose along -Z. Returns the tail fin, which moves.
static func build(parent: Node3D) -> MeshInstance3D:
	var hide := Color(0.13, 0.19, 0.24)
	var b := Blocks.new(40)
	b.lay(Vector3(2.0, 1.9, 3.2), Vector3(0, 0, -2.6), hide)
	b.lay(Vector3(2.2, 2.1, 2.8), Vector3(0, 0.05, 0), hide)
	b.lay(Vector3(1.6, 1.5, 2.4), Vector3(0, 0.1, 2.3), hide)
	b.lay(Vector3(0.9, 0.9, 2.2), Vector3(0, 0.15, 4.3), hide)
	b.lay(Vector3(1.8, 0.5, 4.6), Vector3(0, -0.95, -1.8), Color(0.46, 0.52, 0.54))
	b.lay(Vector3(0.3, 0.6, 0.9), Vector3(0, 1.2, 2.2), hide)
	for side in [-1.0, 1.0]:
		b.lay(Vector3(1.9, 0.2, 0.8), Vector3(side * 1.7, -0.6, -1.3), hide, Basis(Vector3.BACK, side * -0.35))
		b.lay(Vector3(0.08, 0.16, 0.16), Vector3(side * 1.02, 0.0, -3.4), Color(0.9, 0.9, 0.85))
	b.build(parent)
	var tail := Blocks.new(41)
	for side in [-1.0, 1.0]:
		tail.lay(Vector3(1.7, 0.16, 0.9), Vector3(side * 0.8, 0, 0.5), hide, Basis(Vector3.UP, side * -0.35))
	return tail.build(parent, Vector3(0, 0.15, 5.3))


@rpc("authority", "call_local", "reliable")
func breach(at: Vector3, heading: float) -> void:
	from = at
	course = heading
	t = -BOIL
	flung.clear()


# Where to breach so as to come down on a boat that holds its way.
func ambush(b: Boat, heading: float) -> Vector3:
	var at := b.global_position + b.linear_velocity * (BOIL + AIR) - ahead(heading) * ALONG * AIR
	at.y = Sea.height(at.x, at.z)
	return at


static func ahead(heading: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, heading)


# Up nose first, over on its back, and down flat.
func pose(at_t: float) -> Transform3D:
	var at := from + ahead(course) * ALONG * at_t + Vector3.DOWN * BELOW
	var up := minf(at_t, AIR)
	at.y += RISE * up - 4.9 * up * up
	var after := maxf(at_t - AIR, 0.0)
	at.y -= (9.8 * AIR - RISE) / BRAKE * (1.0 - exp(-BRAKE * after)) + 0.8 * after
	var pitch := lerpf(1.15, -0.05, smoothstep(0.35, AIR, at_t)) - 0.5 * smoothstep(AIR + 0.6, AIR + 3.0, at_t)
	var roll := 2.2 * smoothstep(0.5, AIR, at_t)
	return Transform3D(Basis(Vector3.UP, course) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll), at)


func _physics_process(dt: float) -> void:
	if multiplayer.is_server():
		watch()
	if t >= GONE:
		return
	var before := t
	t += dt
	visible = t > 0.0 and t < GONE
	if t > 0.0:
		global_transform = pose(t)
		fluke.rotation.x = sin(t * 5.0) * 0.4
	foam(before)
	if multiplayer.is_server():
		solid.disabled = t < 0.2 or t > AIR + 0.45
		if not solid.disabled:
			snap()
		if t > AIR - 0.6 and t < AIR + 0.4:
			fling()


func watch() -> void:
	var now := floori(Sea.time / EVERY)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Sea.run_seed, "whale", now])
	if now != spell:
		spell = now
		due = (now + rng.randf_range(0.1, 0.9)) * EVERY if rng.randf() < CHANCE else INF
		if Sea.time > due:
			due = INF
	if Sea.time < due:
		return
	due = INF
	var sailed := Boat.fleet.filter(func(b: Boat) -> bool:
		return not b.sunk and World.instance.ground_height(b.global_position.x, b.global_position.z) < DEEP \
			and Player.all.keys().any(func(peer: int) -> bool: return b.crew(peer) != null))
	if sailed.is_empty():
		return
	var b: Boat = sailed[rng.randi() % sailed.size()]
	var across := b.global_rotation.y + (PI / 2.0 if rng.randf() < 0.5 else -PI / 2.0) + rng.randf_range(-0.4, 0.4)
	var wide := Vector3.ZERO if rng.randf() < ON_TARGET else Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * rng.randf_range(14.0, 30.0)
	breach.rpc(ambush(b, across) + wide, across)


# It takes along any mast in its way.
func snap() -> void:
	var nose := to_global(NOSE)
	var tail := to_global(TAIL)
	for b: Boat in Boat.fleet:
		for m in b.downed.size():
			var mast: Vector2 = b.spec.masts[m]
			var met := Geometry3D.get_closest_points_between_segments(nose, tail,
				b.to_global(Vector3(0, b.deck.gunwale_y, mast.x)), b.to_global(Vector3(0, mast.y, mast.x)))
			if not b.downed[m] and met[0].distance_to(met[1]) < GIRTH:
				b.damage.fell(m)


# Whoever it lands on or beside goes flying.
func fling() -> void:
	var nose := to_global(NOSE)
	var tail := to_global(TAIL)
	for p: Player in Player.all.values():
		if p.state != Player.ABOARD or p.limp or flung.has(p.peer):
			continue
		var chest := p.feet() + Vector3.UP * 0.6
		var away := chest - Geometry3D.get_closest_point_to_segment(chest, nose, tail)
		if away.length() > GIRTH + 1.2:
			continue
		flung[p.peer] = true
		away = (away * Vector3(1, 0, 1)).normalized() + ahead(course) * 0.4
		var on := p.boat.global_basis.inverse() * away.normalized() * FLING
		p.knock.rpc_id(p.get_multiplayer_authority(), Vector2(on.x, on.z))


func foam(before: float) -> void:
	var wash := Wash.instance
	if not wash:
		return
	var rng := wash.rng
	if t < 0.3:
		# The warning.
		if rng.randf() < 0.25:
			Wash.splash(from + Vector3(rng.randfn(), 0, rng.randfn()), rng.randf_range(0.3, 0.9))
	elif t < AIR:
		if before < 0.45 and t >= 0.45:
			for k in 3:
				Wash.splash(from + Vector3(rng.randfn(), 0, rng.randfn()), 6.0)
		for n in 5:
			var skin := to_global(NOSE.lerp(TAIL, rng.randf()) + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0))
			if skin.y > from.y:
				wash.toss(skin, Vector3(rng.randfn(), rng.randf_range(0.0, 2.0), rng.randfn()), rng.randf_range(0.08, 0.3))
	elif before < AIR:
		for k in 6:
			Wash.splash(to_global(NOSE.lerp(TAIL, k / 5.0)), 9.0)
