class_name Leaves extends CPUParticles3D

# Loose leaves blowing past anyone near land, from force 4 up.

const FROM_SPEED := 5.5
const AREA := Vector3(22, 3, 22)


func _ready() -> void:
	var leaf := QuadMesh.new()
	leaf.size = Vector2(0.13, 0.09)
	var paint := Greybox.material(Color(0.55, 0.50, 0.20))
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf.material = paint
	mesh = leaf
	amount = 120
	lifetime = 4.0
	local_coords = false
	emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	emission_box_extents = AREA
	spread = 14.0
	particle_flag_rotate_y = true
	angle_max = 360.0
	angular_velocity_min = -400.0
	angular_velocity_max = 400.0
	gravity = Vector3(0, -0.5, 0)
	emitting = false


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var at := camera.global_position
	var wind: Vector3 = Sea.wind(at)
	var speed := wind.length()
	emitting = speed > FROM_SPEED and World.instance.near_land(at.x, at.z)
	if not emitting:
		return
	global_position = at - wind.normalized() * 12.0 + Vector3.UP
	direction = wind.normalized()
	initial_velocity_min = speed * 0.5
	initial_velocity_max = speed * 0.8
