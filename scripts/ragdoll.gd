class_name Ragdoll extends RefCounted

# The player simulates the pelvis. Everything else is a free point on a stick, in world space.
enum { HIP, NECK, HEAD, ELBOW, HAND, KNEE, FOOT }
const SIDE := 4
const COUNT := FOOT + SIDE + 1
const STEP := 1.0 / 60.0
const REST := 0.20  # height of the pelvis when lying on the ground

var points := PackedVector3Array()
var prev := PackedVector3Array()
var spine: Basis
var trunk: float
var skull: float
var elapsed := 0.0
var deck: Boat
var deck_normal := Vector3.UP


func _init(f: Figure, at: Vector3, velocity: Vector3) -> void:
	points.resize(COUNT)
	prev.resize(COUNT)
	spine = f.global_basis
	trunk = f.chest * (2.0 if f.stocky else 1.0)
	skull = f.tall - Figure.BOOT - f.leg - trunk
	points[HIP] = at
	points[NECK] = at + spine.y * trunk
	points[HEAD] = points[NECK] + spine.y * skull
	for i in 2:
		var k := i * SIDE
		var arm := spine * f.shoulders[i].basis
		var leg := spine * f.thighs[i].basis
		points[k + ELBOW] = shoulder(f, i) - arm.y * f.arm * 0.5
		points[k + HAND] = points[k + ELBOW] - (arm * f.elbows[i].basis).y * f.arm * 0.5
		points[k + KNEE] = at + spine * f.thighs[i].position - leg.y * f.leg * 0.5
		points[k + FOOT] = points[k + KNEE] - (leg * f.knees[i].basis).y * f.leg * 0.5
	var spin := Vector3.UP.cross(velocity).limit_length(9.0)
	for j in COUNT:
		prev[j] = points[j] - (velocity + spin.cross(points[j] - at)) * STEP


func shoulder(f: Figure, i: int) -> Vector3:
	return points[NECK] + spine * (f.shoulders[i].position - Vector3.UP * f.chest)


# Interpolate the pin at substeps so a slow draw frame does not kick the whole puppet.
func advance(f: Figure, at: Vector3, delta: float) -> void:
	elapsed += minf(delta, 0.1)
	var ticks := int(elapsed / STEP)
	elapsed -= ticks * STEP
	if ticks == 0:
		return
	deck = null
	for b in Boat.fleet:
		if b.sunk or b.global_basis.y.y < 0.35:
			continue
		var local := b.to_local(at)
		if local.y < b.deck.floor_y - 0.1 or absf(local.x) > b.deck.half_width + 2.0 or absf(local.z) > b.deck.half_length + 2.0:
			continue
		deck = b
		deck_normal = b.global_basis.transposed().y
		if b.deck.contains(local.x, local.z):
			break
	var from := points[HIP]
	for n in ticks:
		points[HIP] = from.lerp(at, float(n + 1) / ticks)
		step(f)


func floor_at(at: Vector3) -> float:
	var ground := World.instance.ground_height(at.x, at.z)
	if deck:
		var local := deck.to_local(at)
		var dy := (deck.deck.floor_y - local.y) / deck_normal.y
		local += deck_normal * dy
		if deck.deck.contains(local.x, local.z):
			ground = maxf(ground, at.y + dy)
	return ground


func step(f: Figure) -> void:
	for j in range(1, COUNT):
		var p := points[j]
		points[j] += (p - prev[j]) * 0.987 + Vector3.DOWN * (9.8 * STEP * STEP)
		prev[j] = p
	var up := link(NECK, points[HIP], trunk, 0.19)
	spine = (Basis(Quaternion(spine.y, up)) * spine).orthonormalized()
	# Someone this wide does not stay on his side.
	if f.stocky and points[HIP].y - floor_at(points[HIP]) < 0.7:
		spine = spine.rotated(up, 0.2 * spine.x.y * (1.0 if spine.z.y >= 0.0 else -1.0))
	link(HEAD, points[NECK], skull, 0.13, up, 0.45)
	for i in 2:
		var k := i * SIDE
		var out := spine.x * (i * 2.0 - 1.0)
		var arm := link(k + ELBOW, shoulder(f, i), f.arm * 0.5, 0.08, out, -0.15)
		link(k + HAND, points[k + ELBOW], f.arm * 0.5, 0.09, arm, -0.65, spine.x)
		var hip := points[HIP] + spine * f.thighs[i].position
		var leg := link(k + KNEE, hip, f.leg * 0.5, 0.08, -up, 0.15)
		link(k + FOOT, points[k + KNEE], f.leg * 0.5, 0.10, leg, -0.55, -spine.x)


# Project onto the cone of allowed bends, then onto the floor's circle on the length sphere.
func link(j: int, root: Vector3, length: float, radius: float, axis := Vector3.ZERO, limit := -1.0, hinge := Vector3.ZERO) -> Vector3:
	var dir := (points[j] - root).normalized()
	if dir.is_zero_approx():
		dir = spine.y if j == NECK else axis
	if hinge != Vector3.ZERO:
		var bend := hinge.cross(axis)
		var reverse := bend.dot(dir)
		if reverse < -0.15:
			dir = (dir - bend * (reverse + 0.15)).normalized()
	if dir.dot(axis) < limit:
		var tangent := dir.slide(axis)
		if tangent.is_zero_approx():
			tangent = spine.z.slide(axis)
			if tangent.is_zero_approx():
				tangent = spine.y.slide(axis)
		dir = axis * limit + tangent.normalized() * sqrt(1.0 - limit * limit)
	var p := root + dir * length
	var floor_y := floor_at(p) + radius
	if p.y < floor_y:
		var y := minf(1.0, (floor_y - root.y) / length)
		var across := Vector3(dir.x, 0, dir.z)
		if across.is_zero_approx():
			across = Vector3.FORWARD
		dir = across.normalized() * sqrt(1.0 - y * y) + Vector3.UP * y
		p = root + dir * length
		prev[j] = prev[j].lerp(p, 0.36)
		prev[j].y = p.y
	points[j] = p
	return dir


func pose(f: Figure, weight: float) -> void:
	var frame := f.global_basis.transposed() * spine
	f.hips.position = f.hips.position.lerp(Vector3.UP * REST, weight)
	f.hips.basis = Basis.IDENTITY.slerp(frame, weight)
	f.torso.basis = f.torso.basis.slerp(Basis.IDENTITY, weight)
	if f.stocky:
		f.belly.basis = f.belly.basis.slerp(Basis.IDENTITY, weight)
		f.torso.position = f.belly.basis.y * f.chest
	var up := spine.transposed() * (points[HEAD] - points[NECK]).normalized()
	f.head.basis = f.head.basis.slerp(Basis(Quaternion(Vector3.UP, up)), weight)
	for i in 2:
		var k := i * SIDE
		bend(f.shoulders[i], f.elbows[i], shoulder(f, i), k + ELBOW, weight)
		var hip := points[HIP] + spine * f.thighs[i].position
		bend(f.thighs[i], f.knees[i], hip, k + KNEE, weight)
		f.ankles[i].basis = f.ankles[i].basis.slerp(f.knees[i].global_basis.transposed() * f.global_basis, weight)
	f.sink = lerpf(f.sink, f.tall - (points[HEAD].y - f.global_position.y), weight)


func bend(upper: Node3D, lower: Node3D, root: Vector3, j: int, weight: float) -> void:
	var a := (points[j] - root).normalized()
	var b := (points[j + 1] - points[j]).normalized()
	var basis := Basis(Quaternion(Vector3.DOWN, spine.transposed() * a))
	upper.basis = upper.basis.slerp(basis, weight)
	lower.basis = lower.basis.slerp(Basis(Quaternion(Vector3.DOWN, (spine * basis).transposed() * b)), weight)
