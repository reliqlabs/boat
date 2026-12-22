shader_type spatial;
render_mode cull_disabled;

// Same sum of sines as Sea.height(), so the drawn surface matches the physics.
uniform float sea_time;
uniform float wave_scale;
uniform vec4 wave_a[4]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[4]; // omega, phase
uniform vec3 albedo : source_color;

// The hull is cut out of the surface, or the sea would show inside the cockpit.
uniform mat4 boat_inverse;
uniform vec2 half_beams[6]; // z, half-beam; mirrors Deck.HALF
uniform float gunwale;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float height = 0.0;
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 4; i++) {
		float at = wave_a[i].z * dot(wave_a[i].xy, world.xz) - wave_b[i].x * sea_time + wave_b[i].y;
		height += wave_a[i].w * sin(at);
		slope += wave_a[i].w * wave_a[i].z * cos(at) * wave_a[i].xy;
	}
	VERTEX.y = height * wave_scale;
	world.y = VERTEX.y;
	NORMAL = normalize(vec3(-slope.x * wave_scale, 1.0, -slope.y * wave_scale));
}

void fragment() {
	vec3 p = (boat_inverse * vec4(world, 1.0)).xyz;
	if (abs(p.z) < 1.88 && p.y < gunwale && p.y > -1.0) {
		for (int i = 1; i < 6; i++) {
			if (p.z <= half_beams[i].x) {
				float t = (p.z - half_beams[i - 1].x) / (half_beams[i].x - half_beams[i - 1].x);
				if (abs(p.x) < 0.97 * mix(half_beams[i - 1].y, half_beams[i].y, t)) {
					discard;
				}
				break;
			}
		}
	}
	ALBEDO = albedo;
	ROUGHNESS = 0.3;
}
