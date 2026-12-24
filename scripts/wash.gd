class_name Wash extends Node3D

# White water: bow waves, wakes, seas breaking over a side, and splashes from whoever and whatever falls in.
# Only for show, worked out by every peer for itself from what it sees moving. This throws the blocks;
# shaders/wash.gdshader moves them.

const MOST := 1600
const SEEN := 160.0  # m from the camera
# Which side of a boat's planks a flying block keeps to.
enum { OUT, IN, EITHER }

static var instance: Wash

var rng := RandomNumberGenerator.new()  # its own, so it never touches the simulation's
var multi := MultiMesh.new()
var paint := ShaderMaterial.new()
var next := 0

var were := {}  # instance id of a boat or player -> its transform when last looked at
var wet := {}  # instance id of a player -> true while in the water


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	# After everything that moves.
	process_physics_priority = 2
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = Greybox.box(Vector3.ONE)
	multi.instance_count = MOST
	for i in MOST:
		multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	paint.shader = preload("res://shaders/wash.gdshader")
	node.material_override = paint
	Water.join(paint)
	node.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	add_child(node)


# A burst at the surface. size 0.2 is a pebble, 1 a person, 3 a boat.
static func splash(at: Vector3, size: float) -> void:
	if not instance:
		return
	var rng := instance.rng
	at.y = Sea.height(at.x, at.z)
	var force := sqrt(size)
	for i in mini(6 + int(size * 22.0), 70):
		var out := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		instance.toss(at + out * rng.randf() * 0.35 * force, out * rng.randf_range(0.2, 1.7) * force + Vector3.UP * rng.randf_range(1.2, 4.6) * force, rng.randf_range(0.07, 0.2) * force)
	for i in 5 + int(size * 5.0):
		var out := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		instance.foam(at + out * 0.4 * force, out * rng.randf_range(0.3, 1.0) * force, rng.randf_range(0.15, 0.35) * force)


# A bucketful, thrown.
static func pour(at: Vector3, dir: Vector3) -> void:
	if not instance:
		return
	var rng := instance.rng
	for i in 26:
		var spread := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.55
		instance.toss(at + spread * 0.15, dir * rng.randf_range(3.0, 5.5) + Vector3.UP * 1.6 + spread, rng.randf_range(0.05, 0.15), EITHER)


func toss(at: Vector3, speed: Vector3, size: float, side := OUT) -> void:
	var up := speed.y * speed.y + 19.6 * (at.y - Sea.height(at.x, at.z))
	put(at, speed, size, (speed.y + sqrt(maxf(up, 0.0))) / 9.8, rng.randf_range(0.4, 1.3), side)


func foam(at: Vector3, speed: Vector3, size: float) -> void:
	put(at, speed, size, 0.0, rng.randf_range(0.8, 2.4))


func put(at: Vector3, speed: Vector3, size: float, flight: float, life: float, side := OUT) -> void:
	multi.set_instance_transform(next, Transform3D(Basis(speed, Vector3(size, flight, life), Vector3(Sea.time, side, 0.0)), at))
	next = (next + 1) % MOST


# How many of something that happens this often fall in this frame.
func count(per_second: float, dt: float) -> int:
	var n := per_second * dt
	return mini(int(n) + int(rng.randf() < n - int(n)), 4)


# Boats move once a tick, however often the screen is drawn. Each boat or player has every other tick.
func _physics_process(dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var turn := Engine.get_physics_frames()
	var gap := 2.0 * dt
	for b in Boat.fleet:
		if (turn + b.id) % 2:
			continue
		var before := step_from(b)
		if not b.sunk and before.origin.distance_to(b.global_position) < 2.0 and b.global_position.distance_to(camera.global_position) < SEEN:
			churn(b, before, gap)
	for p: Player in Player.all.values():
		if (turn + p.peer) % 2:
			continue
		var before := step_from(p)
		if p.global_position.distance_to(camera.global_position) < SEEN:
			paddle(p, (p.global_position - before.origin) / gap, gap)


func step_from(node: Node3D) -> Transform3D:
	var id := node.get_instance_id()
	var before: Transform3D = were.get(id, node.global_transform)
	were[id] = node.global_transform
	return before


# Looks at one random spot on every stretch of the hull's side.
func churn(b: Boat, before: Transform3D, dt: float) -> void:
	var now := b.global_transform
	var deck := b.deck
	var big := sqrt(b.size)
	for side: float in [-1.0, 1.0]:
		for i in range(1, deck.half.size()):
			var from := deck.half[i - 1]
			var run := deck.half[i] - from
			var spot := from + run * rng.randf()
			var edge := Vector3(side * spot.y, deck.gunwale_y, spot.x)
			var top := now * edge
			var foot := now * Vector3(edge.x, deck.keel_y, edge.z)
			var level: float = Sea.height(top.x, top.z)
			if level < minf(top.y, foot.y):
				continue
			var speed := (top - before * edge) / dt
			var out := now.basis * Vector3(side * run.x, 0.0, -run.y).normalized()
			var at := Vector3(top.x, level, top.z)
			var over := level - top.y
			if over > 0.0 and now.basis.y.y > 0.0:
				# The sea comes in over the side.
				for n in count(35.0 * minf(over * 5.0, 1.0) * run.length(), dt):
					toss(at, out * rng.randf_range(-2.4, -0.4) + Vector3.UP * rng.randf_range(0.4, 1.8) + speed * 0.5, rng.randf_range(0.08, 0.22) * big, IN)
			# How hard the hull shoves the water aside, or slaps down on it.
			var push := maxf(speed.dot(out), 0.0) + maxf(-speed.y - 0.7, 0.0) * 0.8
			if push > 0.45:
				for n in count(8.0 * push * push * run.length() / b.size, dt):
					toss(at + out * 0.05, out * push * rng.randf_range(0.2, 0.9) + Vector3.UP * (0.5 + push * rng.randf_range(0.3, 1.2)) + speed * 0.3, rng.randf_range(0.06, 0.17) * big)
			var way := Vector2(speed.x, speed.z).length()
			if way > 0.7:
				for n in count(1.6 * way * run.length() / b.size, dt):
					foam(at + out * 0.08, out * rng.randf_range(0.15, 0.6), rng.randf_range(0.08, 0.2) * big)
	for k in b.gaps.size():
		if b.gaps[k] > 0.0:
			# It spurts in through a hole.
			var hole := now * (b.hydro.gunwales[k] * Vector3(0.9, 0.0, 0.95) + Vector3.UP * (deck.floor_y + 0.05))
			var head: float = Sea.height(hole.x, hole.z) - (hole.y - 0.1 * b.spec.depth)
			for n in count(140.0 * b.gaps[k] * clampf(head * 4.0, 0.0, 1.0), dt):
				toss(hole, now.basis * Vector3(-signf(b.hydro.gunwales[k].x) * rng.randf_range(0.6, 2.0), rng.randf_range(0.3, 1.2), rng.randfn() * 0.4) + b.linear_velocity * Vector3(1, 0, 1), rng.randf_range(0.06, 0.15) * big, IN)
	# The wake left behind the transom.
	var wide := deck.half[-1].y
	var stern := now * Vector3(rng.randf_range(-wide, wide), 0.0, deck.half_length)
	var way := (now.origin - before.origin).length() / dt
	if way > 0.7 and absf(Sea.height(stern.x, stern.z) - stern.y) < 0.8 * b.spec.depth:
		for n in count(5.0 * way / big, dt):
			var across := now.basis.x * rng.randf_range(-wide, wide)
			foam(now * Vector3(0.0, 0.0, deck.half_length + 0.1) + across, across * 0.35, rng.randf_range(0.10, 0.28) * big)


func paddle(p: Player, speed: Vector3, dt: float) -> void:
	var at := p.global_position
	var level: float = Sea.height(at.x, at.z)
	var deep := level - at.y
	var id := p.get_instance_id()
	var now := p.state == Player.WORLD and deep > 0.1 and World.instance.ground_height(at.x, at.z) < level
	if now and not wet.has(id):
		splash(at, clampf(-speed.y * 0.3, 0.35, 1.8))
	if now:
		wet[id] = true
	else:
		wet.erase(id)
	# Under water there is nothing to splash.
	if not now or deep > 2.0:
		return
	var busy := 30.0 if deep > 1.2 else 9.0 * Vector2(speed.x, speed.z).length()
	for n in count(busy, dt):
		var out := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		toss(Vector3(at.x, level, at.z) + out * rng.randf_range(0.2, 0.8), out * 0.7 + Vector3.UP * rng.randf_range(0.8, 2.8), rng.randf_range(0.05, 0.16))
