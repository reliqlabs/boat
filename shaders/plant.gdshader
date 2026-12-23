shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

// Bends trees and grass by the land signs of the Beaufort scale.
// Trunks and blades bend with height. Leaf blocks move whole: UV.x is how much
// they rustle, UV.y their height and UV2 their place, so every corner of a block gets the same push.
uniform bool grass = false;
uniform bool submerged = false; // moved by the swell, not the wind
uniform float height = 5.0; // m, of the unscaled plant
global uniform vec4 wind; // direction x, z, speed at the camera, time
varying flat float ember; // a burning tree's blocks glow each in its own time

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float own = fract(sin(dot(UV2, vec2(12.9898, 78.233)) + UV.y * 37.7) * 43758.5453);
	ember = clamp((1.0 - COLOR.a) * 1.6 - 0.6 * own, 0.0, 1.0) * (0.55 + 0.45 * sin(wind.w * (3.0 + 4.0 * own) + own * 40.0));
	bool leaf = UV.x > 0.0;
	vec3 at = leaf ? (MODEL_MATRIX * vec4(UV2.x, UV.y * height, UV2.y, 1.0)).xyz : VERTEX;
	float reach = leaf ? UV.y : clamp((VERTEX.y - root.y) / (height * length(MODEL_MATRIX[1].xyz)), 0.0, 1.0);
	float phase = dot(root.xz, vec2(0.37, 0.53));
	float speed = wind.z;
	float t = wind.w;
	vec3 down = vec3(wind.x, 0.0, wind.y);
	vec3 across = vec3(-wind.y, 0.0, wind.x);
	float flex = reach * reach * height;
	vec3 push;
	if (submerged) {
		float curl = reach * 2.4;
		push = vec3(sin(t * 0.8 + phase - curl), 0.0, cos(t * 0.6 + phase * 1.3 - curl)) * pow(reach, 1.4) * height * 0.2;
	} else if (grass) {
		// Stirs in a light breeze, lies over in a strong one, with gusts running through it.
		float lean = smoothstep(1.0, 14.0, speed) * 1.1;
		float run = sin(dot(root.xz, wind.xy) * 0.5 - t * 3.5) * smoothstep(1.5, 8.0, speed) * 0.35;
		push = (down * (lean + run) + across * 0.12 * sin(t * 5.0 + phase * 7.0) * smoothstep(1.0, 6.0, speed)) * flex;
	} else {
		// Force 5 up: the trunk sways. Force 7: the whole tree leans.
		float sway = smoothstep(6.5, 17.0, speed) * (0.16 + 0.07 * sin(t * 1.3 + phase));
		push = down * sway * flex;
		// Force 4 up: branches move, each on its own beat.
		float limb = dot(at, vec3(1.1, 0.7, 1.3));
		push += (down * sin(t * 2.6 + limb) + across * sin(t * 2.1 + limb * 1.7)) * smoothstep(3.5, 12.0, speed) * 0.05 * flex;
		// Force 2 up: leaves rustle.
		vec3 quiver = vec3(sin(t * 11.0 + at.x * 9.0), sin(t * 13.0 + at.z * 8.0), sin(t * 9.0 + at.y * 10.0));
		push += quiver * UV.x * smoothstep(1.2, 9.0, speed) * 0.09;
	}
	VERTEX += push;
	// Bending shortens the reach upward.
	VERTEX.y -= dot(push.xz, push.xz) / max(height * 1.5, 0.1);
}

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	EMISSION = mix(vec3(0.42, 0.012, 0.0), vec3(1.5, 0.34, 0.03), ember * ember) * smoothstep(0.0, 0.25, ember);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
