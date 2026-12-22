class_name Greybox

static func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	# Per pixel, or a lantern would not light the middle of a large box.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.metallic_specular = 0.0
	m.albedo_color = color
	return m


static func add(parent: Node, mesh: Mesh, color: Color, at := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material(color)
	node.position = at
	parent.add_child(node)
	return node


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cylinder(radius: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 8
	m.rings = 1
	return m


static func sphere(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 8
	m.rings = 4
	return m
