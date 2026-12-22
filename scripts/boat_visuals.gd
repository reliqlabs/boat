class_name BoatVisuals extends Node3D

const WOOD := Color(0.45, 0.30, 0.18)
const HULL := Color(0.70, 0.68, 0.62)
const SPAR := Color(0.55, 0.45, 0.30)
const CLOTH := Color(0.85, 0.82, 0.72)
const MAST_Z := -0.7
const STATION_COLORS := {
	"tiller": Color(0.8, 0.3, 0.2),
	"main": Color(0.2, 0.5, 0.8),
	"jib_p": Color(0.8, 0.7, 0.2),
	"jib_s": Color(0.3, 0.7, 0.3),
	"board": Color(0.6, 0.3, 0.7),
	"moor": Color(0.9, 0.9, 0.9),
}
const FISH_COLORS := [Color(0.65, 0.70, 0.75), Color(0.25, 0.45, 0.50), Color(0.50, 0.45, 0.30), Color(0.15, 0.20, 0.40), Color(0.75, 0.75, 0.80)]

var boat: Boat
var boom := Node3D.new()
var jib := Node3D.new()
var rudder := Node3D.new()
var vane := Node3D.new()
var mainsail: MeshInstance3D
var headsail: MeshInstance3D
var board: MeshInstance3D
var bilge: MeshInstance3D
var fish := {}  # fish id -> MeshInstance3D


func _ready() -> void:
	boat = get_parent()
	build_hull()
	Greybox.add(self, Greybox.cylinder(0.04, 4.8), SPAR, Vector3(0, 2.6, MAST_Z))

	pivot(boom, Vector3(0, 0.75, MAST_Z))
	Greybox.add(boom, Greybox.box(Vector3(0.06, 0.06, 2.2)), SPAR, Vector3(0, 0, 1.1))
	mainsail = add_sail(boom, Vector3.ZERO, Vector3(0, 0, 2.2), Vector3(0, 4.25, 0))

	pivot(jib, Vector3(0, 0.25, -1.85))
	headsail = add_sail(jib, Vector3.ZERO, Vector3(0, 0.3, 1.5), Vector3(0, 4.2, 1.1))

	pivot(rudder, Vector3(0, 0, 1.95))
	Greybox.add(rudder, Greybox.box(Vector3(0.04, 0.9, 0.3)), WOOD, Vector3(0, -0.35, 0.15))
	Greybox.add(rudder, Greybox.box(Vector3(0.05, 0.05, 0.8)), WOOD, Vector3(0, 0.3, -0.4))

	pivot(vane, Vector3(0, 5.1, MAST_Z))
	Greybox.add(vane, Greybox.box(Vector3(0.03, 0.12, 0.5)), Color(0.9, 0.2, 0.1), Vector3(0, 0, 0.25))

	board = Greybox.add(self, Greybox.box(Vector3(0.04, 0.9, 0.35)), WOOD, Vector3(0, 0, -0.35))
	bilge = Greybox.add(self, deck_sheet(0.9), Color(0.10, 0.30, 0.45))
	for station: String in Boat.STATIONS:
		var at: Vector2 = Boat.STATIONS[station]
		Greybox.add(self, Greybox.box(Vector3(0.1, 0.45, 0.1)), STATION_COLORS[station], Vector3(at.x, 0.075, at.y))


func pivot(node: Node3D, at: Vector3) -> void:
	node.position = at
	add_child(node)


func build_hull() -> void:
	var hull := CSGPolygon3D.new()
	hull.polygon = Deck.outline()
	hull.depth = Deck.GUNWALE_Y - Deck.KEEL_Y
	hull.material = Greybox.material(HULL)
	# The polygon lies in XY and extrudes along -Z; this turns it to (x, z) extruding up.
	hull.rotation.x = PI / 2.0
	hull.position.y = Deck.KEEL_Y
	var cockpit := CSGPolygon3D.new()
	cockpit.operation = CSGShape3D.OPERATION_SUBTRACTION
	cockpit.polygon = Transform2D.IDENTITY.scaled(Vector2.ONE * 0.92) * Deck.outline()
	cockpit.depth = 1.0
	cockpit.material = Greybox.material(WOOD)
	cockpit.position.z = Deck.KEEL_Y - Deck.FLOOR_Y
	hull.add_child(cockpit)
	add_child(hull)


func add_sail(parent: Node3D, tack: Vector3, clew: Vector3, head: Vector3) -> MeshInstance3D:
	var node := Greybox.add(parent, sheet([tack, clew, head]), CLOTH)
	node.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	return node


func deck_sheet(size: float) -> ArrayMesh:
	var points := []
	for p in Deck.outline():
		points.append(Vector3(p.x, 0, p.y) * size)
	return sheet(points)


# A flat convex polygon as a triangle fan.
func sheet(points: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, points.size() - 1):
		for p: Vector3 in [points[0], points[i], points[i + 1]]:
			st.add_vertex(p)
	st.generate_normals()
	return st.commit()


# A sail that carries no wind shakes. With the vane, that is how the crew reads the wind.
func luff(angle: float) -> float:
	if absf(angle_difference(angle, boat.aw_angle)) < deg_to_rad(3.0):
		return angle + sin(Sea.time * 30.0) * 0.05
	return angle


func _process(delta: float) -> void:
	mainsail.visible = not boat.moored
	headsail.visible = not boat.moored
	boom.rotation.y = luff(boat.boom)
	jib.rotation.y = luff(boat.jib_angle)
	rudder.rotation.y = boat.rudder
	vane.rotation.y = boat.aw_angle
	board.position.y = -0.7 + 0.8 * (1.0 - boat.board)
	bilge.visible = boat.bilge > 1.0
	bilge.position.y = Deck.FLOOR_Y + 0.35 * boat.bilge / Hydro.MAX_BILGE
	draw_fish(1.0 - exp(-12.0 * delta))


func draw_fish(blend: float) -> void:
	var gone := fish.duplicate()
	for f in boat.fish:
		var id: int = f[0]
		var size := Fish.length(f[2])
		var at: Vector3 = f[3] + Vector3.UP * size * 0.1
		var carrier := boat.crew(f[4]) if f[4] != 0 else null
		if carrier:
			at = carrier.pos + Vector3(0, carrier.eye_height() * 0.6, 0) + Vector3.FORWARD.rotated(Vector3.UP, carrier.yaw) * 0.5
		if fish.has(id):
			fish[id].position = fish[id].position.lerp(at, blend)
		else:
			fish[id] = Greybox.add(self, Greybox.box(Vector3(size, size * 0.2, size * 0.2)), FISH_COLORS[f[1]], at)
		gone.erase(id)
	for id in gone:
		fish[id].queue_free()
		fish.erase(id)
