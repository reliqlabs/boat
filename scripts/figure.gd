class_name Figure extends Node3D

# Each sailor has a blank slab of a head and far too much leg, or far too much of everything but leg.

const TALL := 1.95  # m, to the top of the head
const SHORT := 1.25  # and of a stocky one, who is nearly as wide
const BOOT := 0.09
const HEAD := 0.42  # a slab: tall, narrow and flat
const STEP := 1.2  # leg lengths a stocky sailor covers per half stride
const NOD := 0.24  # rad the head leans the way it looks; with no face, that is what shows it
const FACE := [Color(0.90, 0.80, 0.70), Color(0.76, 0.62, 0.52), Color(0.52, 0.40, 0.33), Color(0.84, 0.71, 0.60)]
const LINEN := Color("fff2d5")
const LEATHER := Color("432a24")
const BRASS := Color("ffbf43")
const STRIPES := [Color("182545"), Color("ac2333"), Color("104e55"), Color("241e29")]

var stocky: bool
var tall := TALL
var girth := 0.0  # m of extra depth
var doll: Ragdoll
var belly: MeshInstance3D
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
var sink := 0.0  # m the name label follows the head down
var squat := 0.0
var sink_v := 0.0
var last_trim := 0.0
var haul := 0.0  # how hard a sheet is being worked, 0..1
var haul_t := 0.0


func _init(peer: int, is_stocky := false) -> void:
	stocky = is_stocky
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(peer)
	clock = rng.randf() * 100.0
	var coat := Color.from_hsv(fmod(peer * 0.618034, 1.0), 0.55, 0.78)
	var dark := Color(0.17, 0.18, 0.22)
	if stocky:
		tall = SHORT
		girth = 0.24
	var wide := rng.randf_range(0.84, 0.96) if stocky else rng.randf_range(0.24, 0.38)
	var slab := Vector3(0.66, 0.20, 0.17) if stocky else Vector3(0.23, HEAD, 0.11)
	var body := tall - slab.y - 0.06 - BOOT
	if stocky:
		leg = rng.randf_range(0.16, 0.20)
		chest = (body - leg) / 2.0
		arm = rng.randf_range(0.62, 0.68)
	else:
		chest = rng.randf_range(0.24, 0.36)
		leg = body - chest
		arm = rng.randf_range(0.95, 1.15)
	var skin: Color = FACE[rng.randi_range(0, FACE.size() - 1)]
	var stripe: Color = STRIPES[peer % STRIPES.size()]
	var vest := peer % 3 != 0
	var sash := coat
	if vest:
		sash = Color("bc2436") if coat.g > coat.b else BRASS
		if stripe.r > stripe.b:
			sash = Color("17658a")

	add_child(hips)
	hips.add_child(torso)
	var shirt := Blocks.new(peer)
	stripes(shirt, wide, stripe)
	dress(shirt, wide, coat, vest, sash)
	if stocky:
		var lower := Blocks.new(peer + 2)
		stripes(lower, wide, stripe)
		tie(lower, wide, sash, peer % 2 == 0)
		belly = lower.build(hips)
		torso.position.y = chest
	else:
		tie(shirt, wide, sash, peer % 2 == 0)
	shirt.build(torso)

	torso.add_child(head)
	head.position.y = chest
	var b := Blocks.new(peer + 1)
	b.lay(Vector3(0.09, 0.10, 0.09), Vector3(0, 0.02, 0), dark, Basis.IDENTITY, 0.0)
	b.lay(slab, Vector3(0, 0.06 + slab.y / 2.0, 0), skin, Basis.IDENTITY, 0.0)
	b.build(head)

	sleeves(peer, wide, skin, coat.darkened(0.1))
	breeches(peer, wide, dark if peer % 2 else LEATHER)


# Limbs are plain, one colour each; on something this long and thin a pattern is only noise.
func sleeves(peer: int, wide: float, skin: Color, cloth: Color) -> void:
	for side in [-1.0, 1.0]:
		var shoulder := joint(torso, Vector3(side * (wide / 2.0 + (0.07 if stocky else 0.03)), chest * 0.92, 0))
		bone(shoulder, arm / 2.0, 0.19 if stocky else 0.075, cloth, peer + 3)
		var elbow := joint(shoulder, Vector3.DOWN * arm / 2.0)
		bone(elbow, arm / 2.0, 0.17 if stocky else 0.065, cloth, peer + 4)
		var b := Blocks.new(peer + 5)
		b.lay(Vector3(0.21, 0.17, 0.19) if stocky else Vector3(0.10, 0.15, 0.09), Vector3.DOWN * (arm / 2.0 + 0.04), skin)
		b.build(elbow)
		shoulders.append(shoulder)
		elbows.append(elbow)


func breeches(peer: int, wide: float, cloth: Color) -> void:
	for side in [-1.0, 1.0]:
		var thigh := joint(hips, Vector3(side * wide * 0.28, 0, 0))
		bone(thigh, leg / 2.0, 0.24 if stocky else 0.10, cloth, peer + 6)
		var knee := joint(thigh, Vector3.DOWN * leg / 2.0)
		bone(knee, leg / 2.0, 0.22 if stocky else 0.085, cloth, peer + 7)
		var ankle := joint(knee, Vector3.DOWN * leg / 2.0)
		var b := Blocks.new(peer + 8)
		var shoe := Vector3(0.28, BOOT, 0.42) if stocky else Vector3(0.12, BOOT, 0.30)
		b.lay(shoe, Vector3(0, -BOOT / 2.0, -0.07), LEATHER.darkened(0.4), Basis(Vector3.UP, side * -0.15))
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


func stripes(b: Blocks, wide: float, stripe: Color) -> void:
	for i in 2:
		var w := wide * (0.9 if i == 0 else 1.0)
		var d := (0.19 if i == 0 else 0.21) + girth
		b.lay(Vector3(w, chest * 0.55, d), Vector3(0, chest * (0.25 + i * 0.5), 0), LINEN, Basis.IDENTITY, 0.2)
		b.lay(Vector3(w + 0.012, chest * 0.23, d + 0.012), Vector3(0, chest * (0.34 + i * 0.5), 0), stripe, Basis.IDENTITY, 0.1)


func dress(b: Blocks, wide: float, coat: Color, vest: bool, sash: Color) -> void:
	var z := 0.113 + girth / 2.0
	if vest:
		b.lay(Vector3(wide, chest, 0.04), Vector3(0, chest * 0.5, z), coat)
		for side in [-1.0, 1.0]:
			b.lay(Vector3(wide * 0.31, chest, 0.05), Vector3(wide * 0.35 * side, chest * 0.5, -z), coat, Basis(Vector3.BACK, -side * 0.15), 0.4)
			if stocky:
				for i in 3:
					b.lay(Vector3(0.04, 0.04, 0.02), Vector3(side * wide * 0.32, chest * (0.23 + i * 0.2), -z - 0.03), BRASS, Basis.IDENTITY, 0.25)
			else:
				b.lay(Vector3(wide * 0.46, 0.18, 0.04), Vector3(wide * 0.26 * side, -0.08, 0.12), coat, Basis(Vector3.BACK, side * 0.15))
	else:
		b.lay(Vector3(0.05, chest * 1.15, 0.025), Vector3(0, chest * 0.55, -z - 0.007), LEATHER, Basis(Vector3.BACK, 0.48 if stocky else 0.66), 0.25)
	b.lay(Vector3(wide * 0.62, 0.065, z * 1.9), Vector3(0, chest, -0.02), sash, Basis.IDENTITY, 0.3)
	b.lay(Vector3(0.06, 0.095, 0.05), Vector3(0.02, chest - 0.03, -z - 0.012), sash, Basis(Vector3.BACK, -0.4), 0.3)


func tie(b: Blocks, wide: float, sash: Color, left: bool) -> void:
	var y := chest - 0.10 if stocky else 0.0
	var z := 0.16 + girth / 2.0
	var length := 0.40 if stocky else 0.31
	b.lay(Vector3(wide + 0.02, 0.17 if stocky else 0.13, z * 2 - 0.025), Vector3(0, y + 0.035, 0), sash, Basis(Vector3.BACK, 0.12), 0.4)
	b.lay(Vector3(wide + 0.035, 0.044, z * 2 - 0.01), Vector3(0, y, 0), LEATHER, Basis.IDENTITY, 0.25)
	b.lay(Vector3(0.085, 0.07, 0.03), Vector3(0, y, -z), BRASS, Basis.IDENTITY, 0.25)
	b.lay(Vector3(0.045, 0.032, 0.02), Vector3(0, y, -z - 0.015), LEATHER, Basis.IDENTITY, 0.25)
	var knot := Vector3(wide * (-0.46 if left else 0.46), y + 0.02, -z)
	b.lay(Vector3(0.095, 0.10, 0.085), knot, sash)
	b.lay(Vector3(0.07, length, 0.035), knot + Vector3(-0.035, -length * 0.5, 0.0), sash, Basis(Vector3.BACK, -0.07 / length))
	b.lay(Vector3(0.06, length * 0.7, 0.035), knot + Vector3(0.035, -length * 0.35, -0.02), sash.darkened(0.15), Basis(Vector3.BACK, 0.1 / length))


# at is the player's place on whatever they stand on, so a rolling boat does not make them run.
func animate(p: Player, at: Vector3, delta: float) -> void:
	if p.limp:
		var pelvis := global_position + Vector3.UP * Ragdoll.REST
		if not doll:
			doll = Ragdoll.new(self, pelvis, p.launch)
		doll.advance(self, pelvis, delta)
		last = at
		if p.rising == 0.0:
			doll.pose(self, 1.0)
			return
	if doll:
		hips.basis = Basis.IDENTITY
		for i in 2:
			knees[i].basis = Basis.IDENTITY
			ankles[i].basis = Basis.IDENTITY
			elbows[i].basis = Basis.IDENTITY
		if not p.limp:
			doll = null
	clock += delta
	var v := (at - last) / maxf(delta, 0.001)
	last = at
	if v.length() > 20.0:
		v = Vector3.ZERO
	var speed := Vector2(v.x, v.z).length()
	pace = lerpf(pace, speed, 1.0 - exp(-10.0 * delta))
	stride += delta * (speed * PI / (leg * STEP) if stocky else pace * 3.3)
	var go := clampf(pace / Player.WALK, 0.0, 1.0)
	var scared: bool = p.state == Player.CLIMB or absf(v.y) > 1.2 or Sea.covers(p.global_position + Vector3.UP * tall * 0.46)
	panic = move_toward(panic, float(scared), 6.0 * delta)

	var station := p.boat.station_of(p.peer) if p.state == Player.ABOARD else ""
	var low := 0.7 if p.crouch else 0.5 if station != "" else 0.0
	if stocky:
		low = 0.30 if p.crouch else 0.18 if station != "" else 0.0
	# The knees fold to crouch or work a post, and give on landing.
	if fall < -1.0 and v.y > fall:
		sink_v += (v.y - fall) * 0.5
	fall = v.y
	var dt := minf(delta, 0.03)
	sink_v += ((low - squat) * 130.0 - sink_v * 14.0) * dt
	squat = clampf(squat + sink_v * dt, 0.0, 0.36 if stocky else 0.8)
	var drop := squat
	var lean := squat * 0.5
	var bob := 0.09 * go * absf(sin(stride))
	if stocky:
		drop = squat * 0.4
		lean = acos(1.0 - (squat - drop) / (2.0 * chest))
		bob = leg * 0.11 * minf(1.0, pace * 4.0)
	hips.position.y = BOOT + leg - drop - bob + 0.01 * sin(clock * 1.7)
	torso.rotation = Vector3(-0.16 * go - lean, 0, sin(stride) * 0.08 * go)
	if stocky:
		belly.basis = torso.basis
		torso.position = belly.basis.y * chest
	var marching := stocky and panic == 0.0
	var fold := 0.0 if marching else acos(1.0 - minf(drop / leg, 0.95))
	for i in 2:
		var side := i * 2.0 - 1.0
		var beat := stride + i * PI
		var splay := side * (0.04 + 0.25 * squat)
		if marching:
			step(i, beat, splay)
		else:
			var kick := sin(clock * 11.0 + i * PI) * panic
			thighs[i].rotation = Vector3(fold + sin(beat) * 0.52 * go + 0.4 * panic + kick * 0.5, 0, splay)
			knees[i].rotation.x = -2.0 * fold - maxf(0.0, cos(beat)) * 0.9 * go - (0.8 + kick * 0.5) * panic
		ankles[i].rotation.x = -(thighs[i].rotation.x + knees[i].rotation.x)
		var swing := -sin(beat) * 0.55 * go
		var upper := Vector3(swing - torso.rotation.x, 0, side * (0.10 + 0.5 * squat))
		var lower := 0.12 + maxf(0.0, -sin(beat - 0.6)) * 0.7 * go
		upper = upper.lerp(Vector3(2.7 + sin(clock * 13.0 + i * 2.0) * 0.6, 0, side * 0.35), panic)
		lower = lerpf(lower, 0.7 + sin(clock * 17.0 + i) * 0.7, panic)
		shoulders[i].rotation = upper
		elbows[i].rotation.x = lower
	var held := Items.instance.held_by(p.peer)
	if held:
		var grip := p.grip() + Vector3.UP * (0.05 + (Items.CORD if held.kind == Items.LANTERN else 0.0))
		if stocky:
			var free_arm := torso.basis * shoulders[0].basis
			bow(Vector3(0, grip.y + 0.35, -0.28))
			shoulders[0].basis = torso.basis.transposed() * free_arm
		reach(1, grip)
		if p.tension > 0.0 or (held.kind < Items.ROD and held.kg > 5.0):
			reach(0, Vector3(-0.05, grip.y, -0.55))
	elif station != "":
		work(p, station, delta)
	if p.pointing:
		var hand := 0 if held or station == "tiller" else 1
		var from := hips.position + torso.transform * shoulders[hand].position
		reach(hand, from + Vector3(0, sin(p.pitch), -cos(p.pitch)) * arm)
	var tilt := Vector3(p.pitch * 0.7 - NOD, 0, 0.06 * sin(clock * 0.6))
	if stocky:
		head.basis = torso.basis.transposed() * Basis.from_euler(tilt)
		sink = drop + 2.0 * chest - torso.position.y - torso.basis.y.y * chest
	else:
		sink = squat
		tilt.x -= torso.rotation.x
		head.rotation = tilt
	if doll:
		doll.pose(self, 1.0 - smoothstep(0.0, 1.0, p.rising))


# Short legs plant a boot for half a beat. Move it back as fast as the sailor goes forward.
func step(i: int, beat: float, splay: float) -> void:
	var moving := minf(pace * 4.0, 1.0)
	var forward := asin(sin(beat)) * leg * STEP / PI * moving
	var down := hips.position.y - BOOT - maxf(cos(beat), 0.0) * leg * 0.18 * moving
	var fold := acos(minf(Vector2(forward, down).length() / leg, 1.0))
	thighs[i].rotation = Vector3(fold + atan2(forward, down), 0, splay)
	knees[i].rotation.x = -2.0 * fold


# Fold the long trunk at the sash, putting the shoulders within arm's reach of the work.
func bow(to: Vector3) -> void:
	var offset := to - hips.position
	var upper := shoulders[0].position.y
	var span := clampf(offset.length(), chest - upper, chest + upper)
	var along := (span * span + chest * chest - upper * upper) / (2.0 * span)
	var up := offset.normalized()
	var back := Vector3.BACK.slide(up).normalized()
	torso.position = up * along + back * sqrt(maxf(0.0, chest * chest - along * along))
	belly.basis = Basis(Quaternion(Vector3.UP, torso.position.normalized()))
	torso.basis = Basis(Quaternion(Vector3.UP, (up * span - torso.position).normalized()))


# Both hands on the tiller, or hand over hand on a sheet, faster while it runs.
func work(p: Player, station: String, delta: float) -> void:
	var b := p.boat
	var here := p.global_transform.affine_inverse() * b.global_transform
	if station == "tiller":
		var bar := Transform3D(Basis(Vector3.UP, b.rudder), Vector3(0, b.deck.gunwale_y + 0.12, 1.95 * b.size))
		if stocky:
			var spread := shoulders[1].position.x + 0.06 * b.size
			var lift := sqrt(maxf(arm * arm - spread * spread, 0.04))
			bow(here * (bar * Vector3(0, 0, -0.66 * b.size)) + Vector3.UP * lift)
		for i in 2:
			reach(i, here * (bar * Vector3(0, 0, (-0.72 + 0.12 * i) * b.size)))
		return
	var trim := b.trims[station.get_slice(":", 1).to_int()]
	var pull := clampf(absf(trim - last_trim) / maxf(delta, 0.001) * 4.0, 0.12, 1.0)
	last_trim = trim
	haul = lerpf(haul, pull, 1.0 - exp(-6.0 * delta))
	haul_t += delta * (2.0 + 9.0 * haul)
	var post := here * Vector3(p.pos.x, b.deck.floor_y + 0.45, p.pos.z)
	if stocky:
		bow(post + Vector3(0, 0.36, -0.24))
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
