class_name Rigging extends MultiMeshInstance3D

# The ropes of one boat. A rope with more length than it needs hangs in a bight, so a straight one is tight.
# Running rope has the colour of the post that works it, and pales as it takes the strain.

const LINKS := 8  # blocks in a rope that hangs
const WIRE := Color(0.16, 0.14, 0.13)
const STIFF := 12.0  # N on each m2 of sail that takes most of the give out of its ropes
const FAR := 120.0  # m, beyond which they are too thin to see
const HOUNDS := 0.92  # of the mast's height, where the shrouds meet it
const LEAD := 0.8  # of the foot, where the sheet takes the boom

var boat: Boat
var stayed := false  # a boat with no headsail is too small to need stays
var thick := 0.03
var pull := Vector3.DOWN  # boat-local, the way slack hangs and blows
var phase := 0
var used := 0


func _init(on: Boat) -> void:
	boat = on
	var ropes := 0
	for i in boat.spec.sails.size():
		stayed = stayed or boat.is_headsail(i)
		ropes += 4 if boat.is_headsail(i) else 2
	ropes += 2  # moorings
	var long: float = boat.spec.length
	var high := 0.0
	for mast: Vector2 in boat.spec.masts:
		ropes += 3
		high = maxf(high, mast.y)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-long, -long, -long), Vector3(2.0 * long, high + 2.0 * long, 2.0 * long)).grow(Boat.LINE_REACH)
	material_override = Blocks.paint()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = Greybox.box(Vector3.ONE)
	multimesh.instance_count = ropes * LINKS


# shown is the angle each sail is drawn at.
func draw(shown: PackedFloat32Array) -> void:
	var eye := get_viewport().get_camera_3d()
	var away := eye.global_position.distance_to(global_position) if eye else 0.0
	visible = away < FAR
	# Nobody can tell a far rope that moves less often.
	if not visible or (away > 40.0 and (Engine.get_process_frames() + boat.id) % 4):
		return
	# Never much thinner than a pixel, or it breaks up into dots.
	thick = maxf(0.02 + 0.005 * boat.size, away * 0.0011)
	pull = global_basis.inverse() * Vector3.DOWN + Vector3(sin(boat.aw_angle), 0.0, cos(boat.aw_angle)) * 0.3
	phase = 0
	used = 0
	var lean := PackedFloat32Array()
	lean.resize(boat.hoists.size())
	for i in shown.size():
		var s: Dictionary = boat.spec.sails[i]
		lean[s.mast] += strain(i) * signf(shown[i])
		if boat.downed[s.mast]:
			continue
		if boat.is_headsail(i):
			headsail_ropes(i, shown[i])
		elif boat.parted[i]:
			tail(clew(i, shown[i]), BoatVisuals.POST_COLORS.sheet)
			hoist(i, 0.05)
		else:
			rope(clew(i, shown[i]), post("sheet:%d" % i), sheet_sag(i, shown[i]), BoatVisuals.POST_COLORS.sheet, strain(i))
			hoist(i, 0.05)
	for m in lean.size():
		if not boat.downed[m]:
			mast_ropes(m, lean[m])
	for line: Array in boat.lines:
		mooring(line)
	multimesh.visible_instance_count = used


# N of wind on each m2 of a sail.
func strain(i: int) -> float:
	var s: Dictionary = boat.spec.sails[i]
	var area: float = s.area * boat.hoists[s.mast]
	return boat.pulls[i] / area if area > 0.0 else 0.0


func post(station: String) -> Vector3:
	var at: Vector2 = boat.places[station]
	return Vector3(at.x, boat.deck.floor_y + 0.45, at.y)


# Where the sheet takes hold of a sail that stands at an angle.
func clew(i: int, angle: float) -> Vector3:
	var s: Dictionary = boat.spec.sails[i]
	var out: float = s.foot if boat.is_headsail(i) else s.foot * LEAD
	return Vector3(sin(angle) * out, s.low, s.get("tack", boat.spec.masts[s.mast].x) + cos(angle) * out)


# How deep a sheet hangs: the rope paid out but not needed, and a little give until the wind takes it up.
func sheet_sag(i: int, angle: float) -> float:
	var station := "sheet:%d" % i
	if boat.is_headsail(i):
		station = ("port:%d" if boat.sides[i] < 0 else "starboard:%d") % i
	var to := post(station)
	var span := clew(i, angle).distance_to(to)
	var out := clew(i, boat.trims[i] * (signf(angle) if angle != 0.0 else 1.0)).distance_to(to)
	return 0.5 * sqrt(maxf(out * out - span * span, 0.0)) + 0.14 * span * exp(-strain(i) / STIFF)


func headsail_ropes(i: int, angle: float) -> void:
	var s: Dictionary = boat.spec.sails[i]
	var mast: Vector2 = boat.spec.masts[s.mast]
	rope(Vector3(0, boat.deck.gunwale_y, s.tack), Vector3(0, s.high, mast.x), 0.0, WIRE, strain(i))
	if boat.hoists[s.mast] <= 0.02 or boat.sail_burnt[i] >= 1.0:
		return
	hoist(i, -0.1)
	var from := clew(i, angle)
	for side: int in [-1, 1]:
		var station := "port" if side < 0 else "starboard"
		if boat.parted[i] & (Boat.SHEET_GONE if side < 0 else Boat.STARBOARD_GONE):
			tail(from, BoatVisuals.POST_COLORS[station])
			continue
		var to := post("%s:%d" % [station, i])
		# The one that is not cleated just trails.
		var held := boat.sides[i] == side
		var sag := sheet_sag(i, angle) if held else 0.18 * from.distance_to(to)
		rope(from, to, sag, BoatVisuals.POST_COLORS[station], strain(i) if held else 0.0)


# The part of a halyard between the mast and the head of a sail on its way up.
func hoist(i: int, aft: float) -> void:
	var s: Dictionary = boat.spec.sails[i]
	var mast: Vector2 = boat.spec.masts[s.mast]
	var high: float = s.get("high", mast.y)
	var up := boat.hoists[s.mast]
	if up < 1.0:
		rope(Vector3(0, high, mast.x + aft), Vector3(0, lerpf(s.low, high, up), mast.x + aft), 0.0, BoatVisuals.POST_COLORS.halyard)


# The wind leans on a mast: the shroud on its windward side holds it up, the other goes slack.
func mast_ropes(m: int, lean: float) -> void:
	var mast: Vector2 = boat.spec.masts[m]
	var edge := boat.deck.half_beam(mast.x)
	var top := Vector3(-0.06 - 0.02 * boat.size, mast.y - 0.05, mast.x)
	var foot := post("halyard:%d" % m)
	rope(top, foot, 0.02 * (1.0 - boat.hoists[m]) * top.distance_to(foot), BoatVisuals.POST_COLORS.halyard, absf(lean))
	if not stayed:
		return
	for side: float in [-1.0, 1.0]:
		var low := Vector3(side * edge, boat.deck.gunwale_y, mast.x)
		var high := Vector3(side * 0.04, mast.y * HOUNDS, mast.x)
		var lee := clampf(lean * side / (8.0 * STIFF), 0.0, 1.0)
		rope(high, low, 0.035 * lee * high.distance_to(low), WIRE, maxf(0.0, -lean * side))


# What is left of a sheet that has parted flies from the sail.
func tail(from: Vector3, color: Color) -> void:
	rope(from, from + pull.normalized() * 0.9, 0.12 * sin(Sea.time * 11.0 + phase), color)


# To a pier, or down to an anchor. The scope it does not need hangs in the water.
func mooring(line: Array) -> void:
	var to := boat.to_local(line[1])
	var span: float = line[0].distance_to(to)
	var spare: float = line[2] ** 2 - span ** 2
	rope(line[0], to, 0.4 * sqrt(maxf(spare, 0.0)), BoatVisuals.POST_COLORS.moor, maxf(span - line[2], 0.0) * 20.0 * STIFF, -INF)


# load is in N per m2 of the sail it holds. A hard-pressed rope hums.
func rope(from: Vector3, to: Vector3, sag: float, color: Color, load := 0.0, lowest := boat.deck.floor_y + 0.02) -> void:
	phase += 1
	var run := to - from
	var span := run.length()
	if span < 0.05:
		return
	var along := run / span
	var fall := pull.slide(along).normalized()
	var hum := 0.012 * boat.size * smoothstep(5.0 * STIFF, 18.0 * STIFF, load) * sin(Sea.time * 50.0 + phase)
	var bend := fall * sag + fall.cross(along) * (0.2 * sag * sin(Sea.time * 1.9 + phase) + hum)
	var links := LINKS if bend.length_squared() > 0.00001 else 1
	var last := from
	var wide := thick
	if color != WIRE:
		wide *= 1.5
		color = color.lerp(Color.WHITE, 0.55 * (1.0 - exp(-load / (5.0 * STIFF)) if sag < 0.05 * span else 0.0))
	for k in range(1, links + 1):
		var t := float(k) / links
		var at := from + run * t + bend * 4.0 * t * (1.0 - t)
		# Slack lies on the deck.
		at.y = maxf(at.y, lowest)
		link(last, at, wide, color)
		last = at


func link(from: Vector3, to: Vector3, wide: float, color: Color) -> void:
	var run := to - from
	var long := run.length()
	if long < 0.001:
		return
	var up := Vector3.RIGHT if absf(run.y) > 0.9 * long else Vector3.UP
	var turn := Basis.looking_at(run, up) * Basis.from_scale(Vector3(wide, wide, long + wide * 0.5))
	multimesh.set_instance_transform(used, Transform3D(turn, (from + to) / 2.0))
	multimesh.set_instance_color(used, color)
	used += 1
