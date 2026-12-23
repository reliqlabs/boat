class_name Hydro extends RefCounted

const STATIONS := 9
const STRIPS := [-5.0 / 6.0, -0.5, -1.0 / 6.0, 1.0 / 6.0, 0.5, 5.0 / 6.0]
const MAX_RISE := 6.0  # m/s; faster is a boat that was put somewhere else
const FILL_TIME := 12.0  # s to fill a hull that is fully under

var dz: float
var columns := []  # [bottom: Vector3, height, area]
var gunwales: Array[Vector3] = []
var levels := PackedFloat32Array()  # of the sea at each column a tick ago
var max_bilge: float  # kg; more than the hull can float, so a swamped boat goes down
var heave: float
var surge: float


func _init(deck: Deck, depth: float, hull_mass: float) -> void:
	dz = 2.0 * deck.half_length / STATIONS
	var volume := 0.0
	for j in STATIONS:
		var z := -deck.half_length + (j + 0.5) * dz
		var beam := deck.half_beam(z)
		for f: float in STRIPS:
			var bottom := deck.keel_y + 0.1 * depth * absf(f)
			var area := beam / 3.0 * dz
			columns.append([Vector3(f * beam, bottom, z), deck.gunwale_y - bottom, area])
			volume += area * (deck.gunwale_y - bottom)
		for s in [-1.0, 1.0]:
			gunwales.append(Vector3(s * beam, deck.gunwale_y, z))
	max_bilge = 1080.0 * volume - hull_mass
	heave = 1200.0 * sqrt(depth)
	surge = 418.0 / (2.0 * deck.half_length)


# Buoyancy and drag on vertical water columns, then weir flow over the gunwales.
func step(boat: Boat, dt: float) -> void:
	var xf := boat.global_transform
	var inv := xf.basis.inverse()
	if levels.is_empty():
		levels.resize(columns.size())
		levels.fill(INF)
	for i in columns.size():
		var c: Array = columns[i]
		var p: Vector3 = xf * c[0]
		var level: float = Sea.height(p.x, p.z)
		var rise := clampf((level - levels[i]) / dt, -MAX_RISE, MAX_RISE) if is_finite(levels[i]) else 0.0
		levels[i] = level
		var d := clampf(level - p.y, 0.0, c[1])
		if d <= 0.0:
			continue
		var area: float = c[2]
		# Against the water, which a sea lifts and drops under the hull.
		var v := inv * (boat.point_velocity(p) - Sea.current(p) - Vector3(0.0, rise, 0.0))
		var drag := Vector3(-600.0 * area * d * absf(v.x) * v.x, -heave * area * v.y, -surge * area * d * absf(v.z) * v.z)
		boat.apply_force(Vector3.UP * (1000.0 * 9.8 * area * d), p + xf.basis.y * (d * 0.5) - xf.origin)
		boat.apply_force(xf.basis * drag, p - xf.origin)
	var inflow := 0.0
	for g_local in gunwales:
		var g := xf * g_local
		var over: float = Sea.height(g.x, g.z) - g.y
		if over > 0.0:
			inflow += 1.7 * dz * pow(over, 1.5) * 1000.0
	inflow = minf(inflow, max_bilge / FILL_TIME) * dt
	boat.bilge = minf(boat.bilge + inflow, max_bilge)
	boat.fire = maxf(0.0, boat.fire - inflow * Boat.SLOSH)
