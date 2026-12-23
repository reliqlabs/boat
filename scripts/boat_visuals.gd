class_name BoatVisuals extends Node3D

const PLANKS := [Color(0.47, 0.32, 0.19), Color(0.52, 0.37, 0.23), Color(0.42, 0.29, 0.18), Color(0.56, 0.43, 0.29), Color(0.45, 0.34, 0.25)]
const PAINTED := [Color(0.42, 0.52, 0.56), Color(0.66, 0.62, 0.52), Color(0.55, 0.28, 0.22)]  # salvaged from other boats
const SPAR := Color(0.55, 0.42, 0.26)
const CLOTH := [Color(0.86, 0.82, 0.70), Color(0.86, 0.82, 0.70), Color(0.80, 0.75, 0.62), Color(0.90, 0.87, 0.78), Color(0.72, 0.62, 0.46), Color(0.68, 0.36, 0.28), Color(0.42, 0.52, 0.60)]
const CHAR := Color(0.07, 0.06, 0.06)
const POST_COLORS := {
	"tiller": Color(0.80, 0.25, 0.18),
	"board": Color(0.55, 0.30, 0.65),
	"moor": Color(0.92, 0.92, 0.92),
	"halyard": Color(0.92, 0.50, 0.10),
	"sheet": Color(0.20, 0.45, 0.80),
	"port": Color(0.85, 0.75, 0.20),
	"starboard": Color(0.25, 0.65, 0.30),
}

const STUMP := 1.9  # m of a broken mast left above the deck; it still carries the lantern
const BREAK := 0.55  # of the foot, where a boom snaps

var boat: Boat
var swings: Array[Node3D] = []  # one per sail, turning on its mast or stay
var cloths: Array[MeshInstance3D] = []
var rolls: Array[MeshInstance3D] = []
var tops: Array[MeshInstance3D] = []  # one per mast, all above its stump
var tips := {}  # boom sail -> the outer part of its boom
var holes: MeshInstance3D
var gaps := PackedFloat32Array()  # as last drawn
var parted := PackedInt32Array()
var rudder := Node3D.new()
var vane := Node3D.new()
var board: MeshInstance3D
var bilge: MeshInstance3D
var flames := Flames.new(90, 90, 16.0)
var sail_flames := {}  # sail -> Flames, once it has caught
var paints: Array[ShaderMaterial] = []  # of the hull and spars
var rigging: Rigging


func _ready() -> void:
	boat = get_parent()
	var size := boat.size
	var deck := boat.deck
	var from_seed: int = hash(boat.spec.name) + boat.id
	var hull := Blocks.new(from_seed, true)
	plank_hull(hull, deck)
	for mast: Vector2 in boat.spec.masts:
		var thick := 0.07 + 0.03 * size
		var snap := deck.floor_y + STUMP
		hull.lay(Vector3(thick, STUMP, thick), Vector3(0, deck.floor_y + STUMP / 2.0, mast.x), SPAR, Basis.IDENTITY, 0.0)
		for k in 3:
			hull.lay(Vector3(0.28, 1.0 + k, 0.28) * thick, Vector3((k - 1) * 0.3 * thick, snap, mast.x + (k % 2 - 0.5) * 0.4 * thick), SPAR.lightened(0.25), Basis.IDENTITY, 0.0)
		var top := Blocks.new(from_seed + 300 + tops.size(), true)
		top.lay(Vector3(thick, mast.y - snap, thick), Vector3(0, (mast.y - snap) / 2.0, 0), SPAR, Basis.IDENTITY, 0.0)
		tops.append(top.build(self, Vector3(0, snap, mast.x)))
	for post: String in boat.places:
		var at: Vector2 = boat.places[post]
		hull.lay(Vector3(0.1, 0.45, 0.1), Vector3(at.x, deck.floor_y + 0.225, at.y), POST_COLORS[post.get_slice(":", 0)])
	for hook in boat.hooks:
		hull.lay(Vector3(0.035, 0.035, Boat.HOOK_OUT + 0.03), hook + Vector3(0, 0.02, Boat.HOOK_OUT / 2.0), CHAR, Basis.IDENTITY, 0.0)
		hull.lay(Vector3(0.035, 0.07, 0.035), hook + Vector3(0, 0.045, -0.03), CHAR, Basis.IDENTITY, 0.0)
	hull.build(self)

	for i in boat.spec.sails.size():
		build_sail(i, from_seed + 10 + i)

	var blade := Blocks.new(from_seed + 1, true)
	blade.lay(Vector3(0.05, 0.9 * size, 0.16 * size), Vector3(0, -0.35, 0.08) * size, blade.pick(PLANKS))
	blade.lay(Vector3(0.05, 0.8 * size, 0.16 * size), Vector3(0, -0.32, 0.24) * size, blade.pick(PLANKS))
	blade.lay(Vector3(0.06, 0.06, 0.8 * size), Vector3(0, deck.gunwale_y + 0.1, -0.4 * size), SPAR)
	pivot(rudder, Vector3(0, 0, 1.95 * size))
	blade.build(rudder)

	pivot(vane, Vector3(0, boat.spec.masts[0].y + 0.1, boat.spec.masts[0].x))
	var pennant := Blocks.new(from_seed + 4, true)
	pennant.lay(Vector3(0.03, 0.16, 0.5), Vector3(0, 0, 0.27), Color(0.85, 0.2, 0.12))
	pennant.build(vane)

	var keel := Blocks.new(from_seed + 2, true)
	for k in 2:
		keel.lay(Vector3(0.05, 0.9 * size, 0.19 * size), Vector3(0, 0, (k - 0.5) * 0.18 * size), keel.pick(PLANKS))
	board = keel.build(self, Vector3(0, 0, boat.spec.board))

	var pool := Blocks.new(from_seed + 3)
	lanes(pool, deck, 0.0, [Color(0.10, 0.30, 0.42), Color(0.12, 0.34, 0.46)], 0.92)
	bilge = pool.build(self)
	gaps = boat.gaps.duplicate()
	parted = boat.parted.duplicate()
	add_child(flames)
	rigging = Rigging.new(boat)
	add_child(rigging)
	for node in find_children("*", "MeshInstance3D", true, false):
		if node != bilge and not node in cloths:
			paints.append(node.material_override)
			node.material_override.set_shader_parameter("reach", boat.spec.length)


func pivot(node: Node3D, at: Vector3) -> void:
	node.position = at
	add_child(node)


# Overlapping planks along the sides, across the stern, and lengthwise for deck and bottom.
func plank_hull(b: Blocks, deck: Deck) -> void:
	var tall := deck.gunwale_y - deck.keel_y
	var rows := maxi(2, roundi(tall / 0.16))
	var thick := 0.03 + 0.012 * boat.size
	for row in rows:
		var y := deck.keel_y + tall * (row + 0.5) / rows
		var tuck := lerpf(0.90, 1.0, float(row) / (rows - 1))
		for side in [-1.0, 1.0]:
			for i in range(1, deck.half.size()):
				var from := Vector2(deck.half[i - 1].y * side * tuck, deck.half[i - 1].x)
				var run := Vector2(deck.half[i].y * side * tuck, deck.half[i].x) - from
				var pieces := maxi(1, roundi(run.length() / 1.2))
				for k in pieces:
					var mid := from + run * (k + 0.5) / pieces
					b.lay(Vector3(thick, tall / rows * 1.22, run.length() / pieces * 1.1), Vector3(mid.x, y, mid.y), wood(b), Basis(Vector3.UP, atan2(run.x, run.y)))
		b.lay(Vector3(deck.half[-1].y * 2.0 * tuck, tall / rows * 1.22, thick), Vector3(0, y, deck.half_length), wood(b))
	lanes(b, deck, deck.floor_y - thick / 2.0, PLANKS, 0.97)
	lanes(b, deck, deck.keel_y, PLANKS, 0.88)


func wood(b: Blocks) -> Color:
	return b.pick(PAINTED) if b.rng.randf() < 0.13 else b.pick(PLANKS)


# A sheet of lengthwise planks that fills the hull's outline.
func lanes(b: Blocks, deck: Deck, y: float, colors: Array, fill: float) -> void:
	var count := maxi(4, roundi(deck.half_width * 2.0 / 0.2))
	var wide := deck.half_width * 2.0 * fill / count
	for n in count:
		var x := (n + 0.5 - count / 2.0) * wide
		var z := -deck.half_length
		while deck.half_beam(z) * fill < absf(x) + wide * 0.3 and z < deck.half_length:
			z += 0.05
		while z < deck.half_length * fill - 0.05:
			var long := minf(b.rng.randf_range(0.6, 1.7), deck.half_length * fill - z)
			b.lay(Vector3(wide * 1.06, 0.035, long * 1.02), Vector3(x, y, z + long / 2.0), b.pick(colors), Basis.IDENTITY, 0.35)
			z += long


# A boom sail hangs aft of its mast; a headsail runs from its tack up to the mast.
func build_sail(i: int, from_seed: int) -> void:
	var s: Dictionary = boat.spec.sails[i]
	var mast: Vector2 = boat.spec.masts[s.mast]
	var z: float = s.get("tack", mast.x)
	var high: float = s.get("high", mast.y) - s.low
	var swing := Node3D.new()
	pivot(swing, Vector3(0, s.low, z))
	swings.append(swing)
	if not boat.is_headsail(i):
		var spar := Blocks.new(from_seed, true)
		var thick := 0.045 + 0.02 * boat.size
		spar.lay(Vector3(thick, thick, s.foot * BREAK), Vector3(0, 0, s.foot * BREAK / 2.0), SPAR, Basis.IDENTITY, 0.0)
		spar.build(swing)
		var tip := Blocks.new(from_seed + 1, true)
		var rest: float = s.foot * (1.03 - BREAK)
		tip.lay(Vector3(thick, thick, rest), Vector3(0, 0, rest / 2.0), SPAR, Basis.IDENTITY, 0.0)
		tips[i] = tip.build(swing, Vector3(0, 0, s.foot * BREAK))
		var roll := Blocks.new(from_seed + 200, true)
		var piece: float = s.foot / 6.0
		var width := thick * 3.0
		for k in 6:
			var at := Vector3(0, width / 2.0, (k + 0.5) * piece)
			roll.lay(Vector3(width, width, piece * 1.04), at, roll.pick(CLOTH))
			if k == 1 or k == 4:
				roll.lay(Vector3(width * 1.12, width * 1.12, 0.03), at, Rigging.WIRE)
		rolls.append(roll.build(swing, Vector3.UP * thick / 2.0))
	else:
		rolls.append(null)
	var cloth := Blocks.new(from_seed + 100, true)
	patchwork(cloth, s.foot, high, mast.x - z - 0.1 if boat.is_headsail(i) else 0.0)
	cloths.append(cloth.build(swing))
	# A sail burns from the foot up.
	cloths[-1].material_override.set_shader_parameter("cloth", true)
	cloths[-1].material_override.set_shader_parameter("fire_at", Vector3(0.0, 0.0, s.foot * 0.4))
	cloths[-1].material_override.set_shader_parameter("reach", high)


# Mismatched rectangles stitched into rows that narrow to a point.
func patchwork(b: Blocks, foot: float, high: float, head_z: float) -> void:
	var rows := clampi(roundi(high / 0.5), 5, 18)
	for r in rows:
		var t := (r + 0.5) / rows
		var z := head_z * t
		var end := maxf(lerpf(foot, head_z, t), z + 0.14)
		while z < end - 0.04:
			var wide := minf(b.rng.randf_range(0.35, 1.0), end - z)
			if end - z - wide < 0.2:
				wide = end - z
			var tilt := Basis(Vector3.RIGHT, b.rng.randfn() * 0.045)
			b.lay(Vector3(0.022, high / rows * 1.2, wide * 1.12), Vector3(b.rng.randf_range(-0.022, 0.022), high * t, z + wide / 2.0), b.pick(CLOTH), tilt)
			z += wide


# A sail that carries no wind shakes. With the pennant, that is how the crew reads the wind.
func luff(angle: float) -> float:
	if absf(angle_difference(angle, boat.aw_angle)) < deg_to_rad(3.0):
		return angle + sin(Sea.time * 30.0) * 0.05
	return angle


# Before the sails are drawn, so that a mast takes them along as they stood.
func show_damage() -> void:
	for m in tops.size():
		if tops[m].visible == bool(boat.downed[m]):
			tops[m].visible = not boat.downed[m]
			if boat.downed[m]:
				topple(m)
	if parted != boat.parted:
		for i in parted.size():
			var fresh := boat.parted[i] & ~parted[i]
			var s: Dictionary = boat.spec.sails[i]
			if fresh & Boat.BOOM_GONE:
				Wreck.splinters(self, swings[i].to_global(Vector3(0, 0, s.foot * BREAK)), 9, boat.linear_velocity, sqrt(boat.size))
			if fresh:
				Wreck.crack(self, swings[i].global_position, 1.0 if fresh & Boat.BOOM_GONE else 1.7)
			if tips.has(i):
				tips[i].rotation.x = 1.15 if boat.parted[i] & Boat.BOOM_GONE else 0.0
		parted = boat.parted.duplicate()
	if gaps != boat.gaps:
		for k in gaps.size():
			if boat.gaps[k] > gaps[k]:
				var at := boat.to_global(boat.hydro.gunwales[k] - Vector3.UP * 0.4 * boat.hydro.tall)
				Wreck.splinters(self, at, 6 + int(20.0 * (boat.gaps[k] - gaps[k])), boat.linear_velocity * 0.5, sqrt(boat.size))
				Wreck.crack(self, at, 0.75)
		gaps = boat.gaps.duplicate()
		draw_holes()


# All that stood above the break goes over the lee side in one piece.
func topple(m: int) -> void:
	var mast: Vector2 = boat.spec.masts[m]
	var at := tops[m].transform * Vector3(0, (mast.y - tops[m].position.y) / 2.0, 0)
	var wreck := Wreck.new()
	var lee := 1.0
	var parts: Array[Node3D] = [tops[m]]
	for i in swings.size():
		if boat.spec.sails[i].mast == m:
			parts.append(swings[i])
			lee = signf(swings[i].rotation.y) if swings[i].rotation.y != 0.0 else lee
	for part in parts:
		var copy := part.duplicate(0) as Node3D
		for child in copy.get_children():
			if child is Flames:
				child.free()
		copy.visible = true
		copy.position -= at
		wreck.add_child(copy)
	wreck.speed = boat.linear_velocity + global_basis * Vector3(lee * 2.6, 1.2, 0.0)
	wreck.spin = global_basis.z * -lee * 1.7
	wreck.size = 1.0 + boat.size
	wreck.afloat = 20.0
	wreck.launch(self, global_transform * Transform3D(Basis.IDENTITY, at))
	Wreck.splinters(self, tops[m].global_position, 16, boat.linear_velocity, sqrt(boat.size) * 1.2)
	Wreck.crack(self, tops[m].global_position, 0.85)


# A dark gash from the keel up, with the ends of the planks still sticking out of its edges.
func draw_holes() -> void:
	if holes:
		holes.free()
		holes = null
	var b := Blocks.new(boat.id + 500)
	var deck := boat.deck
	var tall := boat.hydro.tall
	var any := false
	for k in gaps.size():
		if gaps[k] < 0.01:
			continue
		any = true
		var edge := boat.hydro.gunwales[k]
		var side := signf(edge.x) if edge.x != 0.0 else 1.0
		var half := boat.hydro.dz / 2.0
		var turn := Basis(Vector3.UP, atan2(side * (deck.half_beam(edge.z + half) - deck.half_beam(edge.z - half)), 2.0 * half))
		var wide := maxf(1.5 * gaps[k], 0.24)
		var deep := 0.12 * absf(edge.x) + 0.07 + 0.03 * boat.size
		var mid := Vector3(edge.x * 0.955, deck.keel_y + 0.40 * tall, edge.z)
		b.lay(Vector3(deep, 0.8 * tall, wide), mid, CHAR, turn, 0.3)
		for row in 4:
			for end: float in [-1.0, 1.0]:
				var long := b.rng.randf_range(0.25, 0.6) * wide
				var bent := turn * Basis.from_euler(Vector3(b.rng.randf_range(-0.5, 0.5), end * side * b.rng.randf_range(0.1, 0.7), 0.0))
				var place := mid + turn * Vector3(side * deep * 0.35, (row - 1.5) * 0.2 * tall, end * (wide / 2.0 - long * 0.2))
				b.lay(Vector3(0.03 + 0.012 * boat.size, 0.17 * tall, long), place, b.pick(PLANKS), bent)
	if any:
		holes = b.build(self)


func _process(_delta: float) -> void:
	show_damage()
	var shown := PackedFloat32Array()
	for i in swings.size():
		var up := boat.hoists[boat.spec.sails[i].mast]
		cloths[i].visible = up > 0.02 and boat.sail_burnt[i] < 1.0
		cloths[i].scale.y = maxf(up, 0.02)
		var roll := rolls[i]
		if roll:
			roll.visible = up < 1.0 and boat.sail_burnt[i] < 1.0
			if roll.visible:
				roll.scale = Vector3(1.0 - up, 1.0 - up, 1.0)
		shown.append(luff(boat.angles[i]))
		swings[i].rotation.y = shown[i]
		swings[i].visible = not boat.downed[boat.spec.sails[i].mast]
	rudder.rotation.y = boat.rudder
	# The pennant hangs in a calm and flies straight out from force 3, as the moving boat feels it.
	vane.rotation = Vector3(deg_to_rad(80.0) * (1.0 - smoothstep(0.5, 5.0, boat.aw_speed)), boat.aw_angle, 0.0)
	vane.visible = not boat.downed[0]
	board.position.y = (-0.7 + 0.8 * (1.0 - boat.board)) * boat.size
	bilge.visible = boat.bilge > 1.0
	bilge.position.y = lerpf(boat.deck.floor_y, boat.deck.gunwale_y, boat.bilge / boat.hydro.max_bilge)
	rigging.draw(shown)
	burn()


# The flames start where the lantern broke and spread to the whole hull.
func burn() -> void:
	var deck := boat.deck
	var level: float = Sea.height(boat.global_position.x, boat.global_position.z)
	for p in paints:
		p.set_shader_parameter("fire", boat.fire)
		p.set_shader_parameter("burnt", boat.burnt)
		p.set_shader_parameter("fire_at", boat.fire_at)
		p.set_shader_parameter("sea_level", level)
	for i in cloths.size():
		burn_sail(i, level)
	flames.position = boat.fire_at.lerp(Vector3(0, deck.floor_y, 0), boat.fire)
	flames.burn(boat.fire, Vector3(deck.half_width * 0.8, 0.05, deck.half_length * 0.85), boat.size)


func burn_sail(i: int, level: float) -> void:
	var s: Dictionary = boat.spec.sails[i]
	var fire := boat.sail_fires[i]
	var paint: ShaderMaterial = cloths[i].material_override
	paint.set_shader_parameter("fire", fire)
	paint.set_shader_parameter("burnt", boat.sail_burnt[i])
	paint.set_shader_parameter("sea_level", level)
	if fire > 0.0 and not sail_flames.has(i):
		sail_flames[i] = Flames.new(60, 20, 12.0)
		swings[i].add_child(sail_flames[i])
	if sail_flames.has(i):
		# The flames stand where the cloth is going.
		var high: float = (s.get("high", boat.spec.masts[s.mast].y) - s.low) * boat.hoists[s.mast]
		var front := lerpf(0.1, 0.8, boat.sail_burnt[i])
		sail_flames[i].position = Vector3(0.0, high * front, s.foot * 0.4 * (1.0 - front))
		sail_flames[i].burn(fire, Vector3(0.05, high * 0.16, s.foot * 0.45 * (1.0 - front)), 0.5 * boat.size)
