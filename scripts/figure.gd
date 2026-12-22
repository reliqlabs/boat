class_name Figure extends Node3D

# What others see of a player: a blank slab of a head on a tiny body with far too much arm and leg. Everyone's
# proportions differ, but only for show; all players weigh, reach and see the same.

const TALL := 1.95  # m, to the top of the head
const BOOT := 0.09
const HEAD := 0.42  # a slab: tall, narrow and flat
const NOD := 0.24  # rad the head leans the way it looks; with no face, that is what shows it
const FACE := [Color(0.90, 0.80, 0.70), Color(0.76, 0.62, 0.52), Color(0.52, 0.40, 0.33), Color(0.84, 0.71, 0.60)]

var leg: float
var arm: float
var chest: float
var hips := Node3D.new()  # carries everything
var torso := Node3D.new()
var head := Node3D.new()
var shoulders: Array[Node3D] = []
var elbows: Array[Node3D] = []
var thighs: Array[Node3D] = []
var knees: Array[Node3D] = []
var ankles: Array[Node3D] = []

var clock := 0.0
var last := Vector3.ZERO  # where the player was, in the frame of what they stand on
var fall := 0.0  # m/s up, a frame ago
var pace := 0.0  # m/s
var stride := 0.0
var panic := 0.0
var sink := 0.0  # m the hips are lowered by bent knees
var sink_v := 0.0
var last_trim := 0.0
var haul := 0.0  # how hard a sheet is being worked, 0..1
var haul_t := 0.0


func _init(peer: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(peer)
	clock = rng.randf() * 100.0
	var coat := Color.from_hsv(fmod(peer * 0.618034, 1.0), 0.55, 0.78)
	var dark := Color(0.17, 0.18, 0.22)
	var wide := rng.randf_range(0.24, 0.38)
	chest = rng.randf_range(0.24, 0.36)
	leg = TALL - HEAD - 0.06 - chest - BOOT
	arm = rng.randf_range(0.95, 1.15)

	add_child(hips)
	hips.add_child(torso)
	var b := Blocks.new(peer)
	b.lay(Vector3(wide * 0.9, chest * 0.55, 0.19), Vector3(0, chest * 0.25, 0), coat, Basis.IDENTITY, 2.0)
	b.lay(Vector3(wide, chest * 0.55, 0.21), Vector3(0, chest * 0.75, 0), coat, Basis.IDENTITY, 2.0)
	b.build(torso)

	torso.add_child(head)
	head.position.y = chest
	b = Blocks.new(peer + 1)
	b.lay(Vector3(0.09, 0.10, 0.09), Vector3(0, 0.02, 0), dark, Basis.IDENTITY, 0.0)
	b.lay(Vector3(0.23, HEAD, 0.11), Vector3(0, 0.06 + HEAD / 2.0, 0), FACE[rng.randi_range(0, FACE.size() - 1)], Basis.IDENTITY, 0.0)
	b.build(head)

	for side in [-1.0, 1.0]:
		var shoulder := joint(torso, Vector3(side * (wide / 2.0 + 0.03), chest * 0.92, 0))
		bone(shoulder, arm / 2.0, 0.075, coat.darkened(0.1), peer + 3)
		var elbow := joint(shoulder, Vector3.DOWN * arm / 2.0)
		bone(elbow, arm / 2.0, 0.065, coat.darkened(0.1), peer + 4)
		b = Blocks.new(peer + 5)
		b.lay(Vector3(0.10, 0.15, 0.09), Vector3(0, -arm / 2.0 - 0.04, 0), dark)
		b.build(elbow)
		shoulders.append(shoulder)
		elbows.append(elbow)
		var thigh := joint(hips, Vector3(side * wide * 0.28, 0, 0))
		bone(thigh, leg / 2.0, 0.10, dark.lightened(0.1), peer + 6)
		var knee := joint(thigh, Vector3.DOWN * leg / 2.0)
		bone(knee, leg / 2.0, 0.085, dark.lightened(0.1), peer + 7)
		var ankle := joint(knee, Vector3.DOWN * leg / 2.0)
		b = Blocks.new(peer + 8)
		b.lay(Vector3(0.12, BOOT, 0.30), Vector3(0, -BOOT / 2.0, -0.07), dark.darkened(0.4), Basis(Vector3.UP, side * -0.15))
		b.build(ankle)
		thighs.append(thigh)
		knees.append(knee)
		ankles.append(ankle)


func joint(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	node.position = at
	return node


func bone(parent: Node3D, long: float, thick: float, color: Color, from_seed: int) -> void:
	var b := Blocks.new(from_seed)
	b.lay(Vector3(thick, long * 1.06, thick), Vector3.DOWN * long / 2.0, color)
	b.build(parent)


# at is the player's place on whatever they stand on, so a rolling boat does not make them run.
func animate(p: Player, at: Vector3, delta: float) -> void:
	clock += delta
	var v := (at - last) / maxf(delta, 0.001)
	last = at
	if v.length() > 20.0:
		v = Vector3.ZERO
	pace = lerpf(pace, Vector2(v.x, v.z).length(), 1.0 - exp(-10.0 * delta))
	stride += pace * delta * 3.3
	var go := clampf(pace / Player.WALK, 0.0, 1.0)
	var scared: bool = p.state == Player.CLIMB or absf(v.y) > 1.2 or Sea.covers(p.global_position + Vector3.UP * 0.9)
	panic = move_toward(panic, float(scared), 6.0 * delta)

	var station := p.boat.station_of(p.peer) if p.state == Player.ABOARD else ""
	var low := 0.7 if p.crouch else 0.5 if station != "" else 0.0
	# The knees fold to crouch or work a post, and give on landing.
	if fall < -1.0 and v.y > fall:
		sink_v += (v.y - fall) * 0.5
	fall = v.y
	var dt := minf(delta, 0.03)
	sink_v += ((low - sink) * 130.0 - sink_v * 14.0) * dt
	sink = clampf(sink + sink_v * dt, 0.0, 0.8)
	hips.position.y = BOOT + leg - sink - 0.09 * go * absf(sin(stride)) + 0.01 * sin(clock * 1.7)

	torso.rotation = Vector3(-0.16 * go - sink * 0.5, 0, sin(stride) * 0.08 * go)
	head.rotation = Vector3(p.pitch * 0.7 - NOD - torso.rotation.x, 0, 0.06 * sin(clock * 0.6))
	var fold := acos(1.0 - minf(sink / leg, 0.95))
	for i in 2:
		var side := i * 2.0 - 1.0
		var beat := stride + i * PI
		var kick := sin(clock * 11.0 + i * PI) * panic
		thighs[i].rotation = Vector3(fold + sin(beat) * 0.52 * go + 0.4 * panic + kick * 0.5, 0, side * (0.04 + 0.25 * sink))
		knees[i].rotation.x = -2.0 * fold - maxf(0.0, cos(beat)) * 0.9 * go - (0.8 + kick * 0.5) * panic
		ankles[i].rotation.x = -(thighs[i].rotation.x + knees[i].rotation.x)
		var swing := -sin(beat) * 0.55 * go
		var upper := Vector3(swing - torso.rotation.x, 0, side * (0.10 + 0.5 * sink))
		var lower := 0.12 + maxf(0.0, -sin(beat - 0.6)) * 0.7 * go
		upper = upper.lerp(Vector3(2.7 + sin(clock * 13.0 + i * 2.0) * 0.6, 0, side * 0.35), panic)
		lower = lerpf(lower, 0.7 + sin(clock * 17.0 + i) * 0.7, panic)
		shoulders[i].rotation = upper
		elbows[i].rotation.x = lower
	var held := Items.instance.held_by(p.peer)
	if held:
		var up := p.eye_height() - 0.6
		reach(1, Vector3(0.3, up + (Items.CORD if held.kind == Items.LANTERN else 0.0), -0.6))
		if p.tension > 0.0 or (held.kind < Items.ROD and held.kg > 5.0):
			reach(0, Vector3(-0.05, up, -0.55))
	elif station != "":
		work(p, station, delta)
	if p.pointing:
		var hand := 0 if held or station == "tiller" else 1
		var from := hips.position + torso.basis * shoulders[hand].position
		reach(hand, from + Vector3(0, sin(p.pitch), -cos(p.pitch)) * arm)


# Both hands on the tiller, or hand over hand on a sheet, faster while it runs.
func work(p: Player, station: String, delta: float) -> void:
	var b := p.boat
	var here := p.global_transform.affine_inverse() * b.global_transform
	if station == "tiller":
		var bar := Transform3D(Basis(Vector3.UP, b.rudder), Vector3(0, b.deck.gunwale_y + 0.12, 1.95 * b.size))
		for i in 2:
			reach(i, here * (bar * Vector3(0, 0, (-0.72 + 0.12 * i) * b.size)))
		return
	var trim := b.trims[station.get_slice(":", 1).to_int()]
	var pull := clampf(absf(trim - last_trim) / maxf(delta, 0.001) * 4.0, 0.12, 1.0)
	last_trim = trim
	haul = lerpf(haul, pull, 1.0 - exp(-6.0 * delta))
	haul_t += delta * (2.0 + 9.0 * haul)
	var post := here * Vector3(p.pos.x, b.deck.floor_y + 0.45, p.pos.z)
	for i in 2:
		var beat := sin(haul_t + i * PI) * haul
		reach(i, post + Vector3(0, 0.22 + 0.24 * beat, -0.30 - 0.14 * beat))


# Bends an arm (0 left, 1 right) so its hand is at a point, given from the player's feet.
func reach(i: int, to: Vector3) -> void:
	var away := torso.transform.affine_inverse() * (to - hips.position) - shoulders[i].position
	var dir := away.normalized()
	var stretch := acos(clampf(away.length() / arm, 0.0, 1.0))
	var hinge := (Vector3.RIGHT - dir * dir.x).normalized()
	shoulders[i].basis = Basis(hinge, -dir, hinge.cross(-dir)) * Basis(Vector3.RIGHT, -stretch)
	elbows[i].rotation.x = 2.0 * stretch
