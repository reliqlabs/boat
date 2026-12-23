class_name Highlight extends MeshInstance3D

# Measure the rim in pixels so a thin rod and a big fish get the same bright edge and dark keyline.
const RIM := """
shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled;
varying vec3 face;

void vertex() {
	face = VERTEX * (1.0 - abs(NORMAL));
}

void fragment() {
	vec3 gap = (0.5 - abs(face)) / max(fwidth(face), vec3(0.00001));
	float edge = min(gap.x, min(gap.y, gap.z));
	float width = 3.3 + 0.45 * sin(TIME * 4.0);
	float band = smoothstep(0.6, 1.3, edge) * (1.0 - smoothstep(width, width + 0.7, edge));
	ALBEDO = mix(vec3(0.005, 0.015, 0.02), vec3(0.18, 1.0, 0.8), band);
	ALPHA = 1.0 - smoothstep(width + 0.9, width + 1.6, edge);
}
"""

var player: Player
var item := 0
var bounds: AABB


func _ready() -> void:
	player = get_parent()
	process_priority = 2  # after Items moves the lanterns
	top_level = true
	visible = false
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	mesh = BoxMesh.new()
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = RIM
	material_override = mat


func _process(_delta: float) -> void:
	if not player.can_target():
		visible = false
		return
	if player.aim_item != 0 and Items.instance.nodes.has(player.aim_item) and Items.instance.all[player.aim_item].holder == 0:
		var node: Node3D = Items.instance.nodes[player.aim_item]
		if item != player.aim_item:
			item = player.aim_item
			bounds = AABB()
			for child in node.get_children():
				if child is MeshInstance3D:
					bounds = bounds.merge(child.transform * child.get_aabb())
		frame(node.global_transform, bounds.get_center(), bounds.size)
	elif player.aim_hook >= 0:
		var hook := player.boat.to_global(player.boat.hooks[player.aim_hook])
		frame(Transform3D(Basis(Vector3.UP, player.boat.global_rotation.y), hook), Vector3.DOWN * Items.CORD * 0.5, Vector3(0.17, Items.CORD, 0.17))
	elif player.aim != "":
		var at: Vector2 = player.boat.places[player.aim]
		frame(player.boat.global_transform, Vector3(at.x, player.boat.deck.floor_y + 0.225, at.y), Vector3(0.1, 0.45, 0.1))
	else:
		visible = false


func frame(at: Transform3D, center: Vector3, size: Vector3) -> void:
	global_transform = at * Transform3D(Basis.from_scale(size + Vector3.ONE * 0.04), center)
	visible = true
