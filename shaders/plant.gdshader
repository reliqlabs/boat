shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

// Bends trees and grass by the land signs of the Beaufort scale.
// Vertex colour alpha is flexibility, 0 at the root to 1 at the tip. UV.x is 1 on leaves.
uniform bool grass = false;
uniform float height = 5.0; // m, of the unscaled plant
global uniform vec4 wind; // direction x, z, speed at the camera, time

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float phase = dot(root.xz, vec2(0.37, 0.53));
	float speed = wind.z;
	float t = wind.w;
	vec3 down = vec3(wind.x, 0.0, wind.y);
	vec3 across = vec3(-wind.y, 0.0, wind.x);
	float flex = COLOR.a * COLOR.a * height;
	vec3 push;
	if (grass) {
		// Stirs in a light breeze, lies over in a strong one, with gusts running through it.
		float lean = smoothstep(1.0, 14.0, speed) * 1.1;
		float run = sin(dot(root.xz, wind.xy) * 0.5 - t * 3.5) * smoothstep(1.5, 8.0, speed) * 0.35;
		push = (down * (lean + run) + across * 0.12 * sin(t * 5.0 + phase * 7.0) * smoothstep(1.0, 6.0, speed)) * flex;
	} else {
		// Force 5 up: the trunk sways. Force 7: the whole tree leans.
		float sway = smoothstep(6.5, 17.0, speed) * (0.16 + 0.07 * sin(t * 1.3 + phase));
		push = down * sway * flex;
		// Force 4 up: branches move, each on its own beat.
		float limb = dot(VERTEX, vec3(1.1, 0.7, 1.3));
		push += (down * sin(t * 2.6 + limb) + across * sin(t * 2.1 + limb * 1.7)) * smoothstep(3.5, 12.0, speed) * 0.05 * flex;
		// Force 2 up: leaves rustle.
		vec3 quiver = vec3(sin(t * 11.0 + VERTEX.x * 9.0), sin(t * 13.0 + VERTEX.z * 8.0), sin(t * 9.0 + VERTEX.y * 10.0));
		push += quiver * UV.x * smoothstep(1.2, 9.0, speed) * 0.09;
	}
	VERTEX += push;
	// Bending shortens the reach upward.
	VERTEX.y -= dot(push.xz, push.xz) / max(height * 1.5, 0.1);
}

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
