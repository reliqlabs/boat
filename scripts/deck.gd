class_name Deck extends RefCounted

# Outline every hull shares, bow to stern: (z, half-beam) as fractions of half-length and half-width.
const PROFILE := [Vector2(-1.0, 0.0), Vector2(-0.684, 0.507), Vector2(-0.316, 0.84), Vector2(0.053, 1.0), Vector2(0.526, 1.0), Vector2(1.0, 0.867)]

var half_length: float
var half_width: float
var floor_y: float
var gunwale_y: float
var keel_y: float
var half: Array[Vector2] = []  # PROFILE in metres


func _init(length: float, beam: float, depth: float) -> void:
	half_length = length / 2.0
	half_width = beam / 2.0
	floor_y = -0.15 * depth
	gunwale_y = 0.20 * depth
	keel_y = -0.25 * depth
	for p: Vector2 in PROFILE:
		half.append(p * Vector2(half_length, half_width))


func half_beam(z: float) -> float:
	if absf(z) > half_length:
		return 0.0
	for i in range(1, half.size()):
		if z <= half[i].x:
			return remap(z, half[i - 1].x, half[i].x, half[i - 1].y, half[i].y)
	return half[-1].y


func contains(x: float, z: float) -> bool:
	return absf(z) <= half_length and absf(x) <= half_beam(z)


# Closed (x, z) polygon: starboard bow to stern, then port stern to bow.
func outline() -> PackedVector2Array:
	var points := PackedVector2Array()
	for h in half:
		points.append(Vector2(h.y, h.x))
	for i in range(half.size() - 1, 0, -1):
		points.append(Vector2(-half[i].y, half[i].x))
	return points


# [point: Vector2, outward_normal: Vector2], both (x, z)
func nearest_edge(x: float, z: float) -> Array:
	var at := Vector2(x, z)
	var zc := clampf(z, -half_length, half_length)
	var sx := -1.0 if x < 0.0 else 1.0
	var side := Vector2(sx * half_beam(zc), zc)
	var transom := Vector2(clampf(x, -half[-1].y, half[-1].y), half_length)
	if at.distance_squared_to(transom) < at.distance_squared_to(side):
		return [transom, Vector2(0.0, 1.0)]
	return [side, Vector2(sx, 0.0)]


# Moves anything resting on a deck. p, v and pull are boat-local (x, z). Returns [p, v].
static func slide_step(p: Vector2, v: Vector2, b: Basis, dt: float, pull := Vector2.ZERO) -> Array:
	var g := b.inverse() * Vector3(0.0, -9.8, 0.0)
	var gp := Vector2(g.x, g.z) + pull
	var gn := maxf(-g.y, 0.0)
	if v.length() < 0.05 and gp.length() <= 0.35 * gn:
		return [p, Vector2.ZERO]
	var dir := v.normalized() if v.length() >= 0.05 else gp.normalized()
	v += (gp - dir * 0.3 * gn - v * 3.0) * dt
	return [p + v * dt, v]
