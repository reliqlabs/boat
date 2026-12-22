class_name Deck

const FLOOR_Y := -0.15
const GUNWALE_Y := 0.20
const KEEL_Y := -0.25
const HALF_LENGTH := 1.9
# (z, half-beam), bow to stern
const HALF := [Vector2(-1.9, 0.0), Vector2(-1.3, 0.38), Vector2(-0.6, 0.63), Vector2(0.1, 0.75), Vector2(1.0, 0.75), Vector2(1.9, 0.65)]


static func half_beam(z: float) -> float:
	if absf(z) > HALF_LENGTH:
		return 0.0
	for i in range(1, HALF.size()):
		if z <= HALF[i].x:
			return remap(z, HALF[i - 1].x, HALF[i].x, HALF[i - 1].y, HALF[i].y)
	return HALF[-1].y


static func contains(x: float, z: float) -> bool:
	return absf(z) <= HALF_LENGTH and absf(x) <= half_beam(z)


# Closed (x, z) polygon: starboard bow to stern, then port stern to bow.
static func outline() -> PackedVector2Array:
	var points := PackedVector2Array()
	for h in HALF:
		points.append(Vector2(h.y, h.x))
	for i in range(HALF.size() - 1, 0, -1):
		points.append(Vector2(-HALF[i].y, HALF[i].x))
	return points


# [point: Vector2, outward_normal: Vector2], both (x, z)
static func nearest_edge(x: float, z: float) -> Array:
	var at := Vector2(x, z)
	var zc := clampf(z, -HALF_LENGTH, HALF_LENGTH)
	var sx := -1.0 if x < 0.0 else 1.0
	var side := Vector2(sx * half_beam(zc), zc)
	var transom := Vector2(clampf(x, -0.65, 0.65), HALF_LENGTH)
	if at.distance_squared_to(transom) < at.distance_squared_to(side):
		return [transom, Vector2(0.0, 1.0)]
	return [side, Vector2(sx, 0.0)]


# Moves anything resting on the deck. p, v and pull are boat-local (x, z). Returns [p, v].
static func slide_step(p: Vector2, v: Vector2, b: Basis, dt: float, pull := Vector2.ZERO) -> Array:
	var g := b.inverse() * Vector3(0.0, -9.8, 0.0)
	var gp := Vector2(g.x, g.z) + pull
	var gn := maxf(-g.y, 0.0)
	if v.length() < 0.05 and gp.length() <= 0.35 * gn:
		return [p, Vector2.ZERO]
	var dir := v.normalized() if v.length() >= 0.05 else gp.normalized()
	v += (gp - dir * 0.3 * gn - v * 3.0) * dt
	return [p + v * dt, v]
