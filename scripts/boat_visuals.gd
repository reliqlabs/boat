class_name BoatVisuals extends Node3D

const WOOD := Color(0.45, 0.30, 0.18)
const HULL := Color(0.70, 0.68, 0.62)
const SPAR := Color(0.55, 0.45, 0.30)
const CLOTH := Color(0.85, 0.82, 0.72)
const CHAR := Color(0.05, 0.04, 0.04)
const STATION_COLORS := {
	"tiller": Color(0.8, 0.3, 0.2),
	"main": Color(0.2, 0.5, 0.8),
	"jib_p": Color(0.8, 0.7, 0.2),
	"jib_s": Color(0.3, 0.7, 0.3),
	"board": Color(0.6, 0.3, 0.7),
	"halyard": Color(0.9, 0.5, 0.1),
	"moor": Color(0.9, 0.9, 0.9),
}

var boat: Boat
var boom := Node3D.new()
var jib := Node3D.new()
var rudder := Node3D.new()
var vane := Node3D.new()
var mainsail: MeshInstance3D
var headsail: MeshInstance3D
var board: MeshInstance3D
var bilge: MeshInstance3D
var flames := CPUParticles3D.new()
var glow := OmniLight3D.new()
var charring := []  # [material, its unburnt colour]


func _ready() -> void:
	boat = get_parent()
	var size := boat.size
	var deck := boat.deck
	var mast_z := -0.7 * size
	var boom_y: float = boat.spec.boom
	var mast_y: float = boat.spec.mast
	build_hull(deck)
	Greybox.add(self, Greybox.cylinder(0.04 * size, mast_y - deck.floor_y), SPAR, Vector3(0, (mast_y + deck.floor_y) / 2.0, mast_z))

	pivot(boom, Vector3(0, boom_y, mast_z))
	Greybox.add(boom, Greybox.box(Vector3(0.06, 0.06, 2.2) * size), SPAR, Vector3(0, 0, 1.1 * size))
	mainsail = add_sail(boom, Vector3.ZERO, Vector3(0, 0, 2.2 * size), Vector3(0, mast_y - boom_y, 0))

	pivot(jib, Vector3(0, deck.gunwale_y + 0.05, -1.85 * size))
	headsail = add_sail(jib, Vector3.ZERO, Vector3(0, 0.3, 1.5) * size, Vector3(0, 0.84 * mast_y, 1.1 * size))

	pivot(rudder, Vector3(0, 0, 1.95 * size))
	Greybox.add(rudder, Greybox.box(Vector3(0.04, 0.9, 0.3) * size), WOOD, Vector3(0, -0.35, 0.15) * size)
	Greybox.add(rudder, Greybox.box(Vector3(0.05, 0.05, 0.8 * size)), WOOD, Vector3(0, deck.gunwale_y + 0.1, -0.4 * size))

	pivot(vane, Vector3(0, mast_y + 0.1, mast_z))
	Greybox.add(vane, Greybox.box(Vector3(0.03, 0.12, 0.5)), Color(0.9, 0.2, 0.1), Vector3(0, 0, 0.25))

	board = Greybox.add(self, Greybox.box(Vector3(0.04, 0.9, 0.35) * size), WOOD, Vector3(0, 0, -0.35 * size))
	bilge = Greybox.add(self, deck_sheet(0.9), Color(0.10, 0.30, 0.45))
	for station: String in boat.places:
		var at: Vector2 = boat.places[station]
		Greybox.add(self, Greybox.box(Vector3(0.1, 0.45, 0.1)), STATION_COLORS[station], Vector3(at.x, deck.floor_y + 0.225, at.y))
	build_flames()
	for node in find_children("*", "GeometryInstance3D", true, false):
		var paint: Material = node.material if node is CSGPolygon3D else node.material_override
		if paint is StandardMaterial3D and node != flames and node != bilge:
			charring.append([paint, paint.albedo_color])


func pivot(node: Node3D, at: Vector3) -> void:
	node.position = at
	add_child(node)


func build_flames() -> void:
	var tongue := Greybox.box(Vector3.ONE * 0.16)
	var paint := Greybox.material(Color.WHITE)
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	tongue.material = paint
	var ramp := Gradient.new()
	ramp.offsets = [0.0, 0.35, 0.6, 1.0]
	ramp.colors = [Color(1.0, 0.85, 0.35), Color(1.0, 0.40, 0.08), Color(0.25, 0.10, 0.08), Color(0.10, 0.10, 0.10)]
	flames.mesh = tongue
	flames.color_ramp = ramp
	flames.amount = 90
	flames.lifetime = 1.6
	flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	flames.direction = Vector3.UP
	flames.spread = 12.0
	flames.gravity = Vector3(0, 1.5, 0)
	flames.initial_velocity_min = 0.6
	flames.initial_velocity_max = 1.6
	flames.emitting = false
	add_child(flames)
	glow.light_color = Color(1.0, 0.45, 0.12)
	glow.omni_range = 16.0
	add_child(glow)


func build_hull(deck: Deck) -> void:
	var hull := CSGPolygon3D.new()
	hull.polygon = deck.outline()
	hull.depth = deck.gunwale_y - deck.keel_y
	hull.material = Greybox.material(HULL)
	# The polygon lies in XY and extrudes along -Z; this turns it to (x, z) extruding up.
	hull.rotation.x = PI / 2.0
	hull.position.y = deck.keel_y
	var cockpit := CSGPolygon3D.new()
	cockpit.operation = CSGShape3D.OPERATION_SUBTRACTION
	cockpit.polygon = Transform2D.IDENTITY.scaled(Vector2.ONE * 0.92) * deck.outline()
	cockpit.depth = 4.0
	cockpit.material = Greybox.material(WOOD)
	cockpit.position.z = deck.keel_y - deck.floor_y
	hull.add_child(cockpit)
	add_child(hull)


func add_sail(parent: Node3D, tack: Vector3, clew: Vector3, head: Vector3) -> MeshInstance3D:
	var node := Greybox.add(parent, sheet([tack, clew, head]), CLOTH)
	node.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	return node


func deck_sheet(fraction: float) -> ArrayMesh:
	var points := []
	for p in boat.deck.outline():
		points.append(Vector3(p.x, 0, p.y) * fraction)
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


func _process(_delta: float) -> void:
	for sail: MeshInstance3D in [mainsail, headsail]:
		sail.visible = boat.hoist > 0.02 and boat.burnt < 0.6
		sail.scale.y = maxf(boat.hoist, 0.02)
	headsail.visible = headsail.visible and boat.spec.jib > 0.0
	boom.rotation.y = luff(boat.boom)
	jib.rotation.y = luff(boat.jib_angle)
	rudder.rotation.y = boat.rudder
	# The pennant hangs in a calm and flies straight out from force 3.
	var breeze: float = Sea.wind(boat.global_position).length()
	vane.rotation = Vector3(deg_to_rad(80.0) * (1.0 - smoothstep(0.5, 5.0, breeze)), boat.aw_angle, 0.0)
	board.position.y = (-0.7 + 0.8 * (1.0 - boat.board)) * boat.size
	bilge.visible = boat.bilge > 1.0
	bilge.position.y = lerpf(boat.deck.floor_y, boat.deck.gunwale_y, boat.bilge / boat.hydro.max_bilge)
	for c in charring:
		c[0].albedo_color = c[1].lerp(CHAR, minf(1.0, boat.burnt * 1.4))
	burn()


# The flames start where the lantern broke and spread to the whole hull.
func burn() -> void:
	flames.emitting = boat.fire > 0.0
	glow.visible = boat.fire > 0.0
	if boat.fire == 0.0:
		return
	var deck := boat.deck
	var wind: Vector3 = Sea.wind(boat.global_position)
	flames.gravity = Vector3(0, 1.5, 0) + wind * 0.4
	flames.position = boat.fire_at.lerp(Vector3(0, deck.floor_y, 0), boat.fire)
	flames.emission_box_extents = Vector3(deck.half_width * 0.8, 0.05, deck.half_length * 0.85) * lerpf(0.1, 1.0, boat.fire)
	flames.scale_amount_min = 0.5 + boat.fire * boat.size
	flames.scale_amount_max = 1.0 + boat.fire * boat.size * 2.0
	glow.position = flames.position + Vector3.UP
	glow.light_energy = (1.0 + 5.0 * boat.fire) * (0.85 + 0.15 * sin(Sea.time * 23.0) * sin(Sea.time * 9.0))
