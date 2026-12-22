class_name Hydro

const STATIONS := 9
const STRIPS := [-5.0 / 6.0, -0.5, -1.0 / 6.0, 1.0 / 6.0, 0.5, 5.0 / 6.0]
const MAX_INFLOW := 150.0  # kg/s
const MAX_BILGE := 1650.0  # kg; an empty swamped hull still floats, one person more sinks it

static var _dz := 2.0 * Deck.HALF_LENGTH / STATIONS
static var _columns := _build_columns()  # [bottom: Vector3, height, area]
static var _gunwales := _build_gunwales()


static func _station_z(j: int) -> float:
	return -Deck.HALF_LENGTH + (j + 0.5) * _dz


static func _build_columns() -> Array:
	var out := []
	for j in STATIONS:
		var z := _station_z(j)
		var beam := Deck.half_beam(z)
		for f: float in STRIPS:
			var bottom := Deck.KEEL_Y + 0.1 * absf(f)
			out.append([Vector3(f * beam, bottom, z), Deck.GUNWALE_Y - bottom, beam / 3.0 * _dz])
	return out


static func _build_gunwales() -> Array:
	var out := []
	for j in STATIONS:
		var z := _station_z(j)
		for s in [-1.0, 1.0]:
			out.append(Vector3(s * Deck.half_beam(z), Deck.GUNWALE_Y, z))
	return out


# Buoyancy and drag on vertical water columns, then weir flow over the gunwales.
static func step(boat: Boat, dt: float) -> void:
	var xf := boat.global_transform
	var inv := xf.basis.inverse()
	for c in _columns:
		var p: Vector3 = xf * c[0]
		var d := clampf(Sea.height(p.x, p.z) - p.y, 0.0, c[1])
		if d <= 0.0:
			continue
		var area: float = c[2]
		var v := inv * boat.point_velocity(p)
		var drag := Vector3(-600.0 * area * d * absf(v.x) * v.x, -1200.0 * area * v.y, -110.0 * area * d * absf(v.z) * v.z)
		boat.apply_force(Vector3.UP * (1000.0 * 9.8 * area * d), p + xf.basis.y * (d * 0.5) - xf.origin)
		boat.apply_force(xf.basis * drag, p - xf.origin)
	var inflow := 0.0
	for g_local: Vector3 in _gunwales:
		var g := xf * g_local
		var over: float = Sea.height(g.x, g.z) - g.y
		if over > 0.0:
			inflow += 1.7 * _dz * pow(over, 1.5) * 1000.0
	boat.bilge = minf(boat.bilge + minf(inflow, MAX_INFLOW) * dt, MAX_BILGE)
