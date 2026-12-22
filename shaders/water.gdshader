shader_type spatial;
render_mode cull_disabled;

// Same sum of sines as Sea.height(), so the drawn surface matches the physics.
uniform float sea_time;
uniform float wave_scale;
uniform vec4 wave_a[4]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[4]; // omega, phase
uniform vec3 albedo : source_color;

// Hulls are cut out of the surface, or the sea would show inside their cockpits.
const int MAX_BOATS = 8;
uniform int boat_count = 0;
uniform mat4 boat_inverse[MAX_BOATS];
uniform vec4 hull[MAX_BOATS]; // half-length, half-width, gunwale height
uniform vec2 profile[6]; // Deck.PROFILE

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
	for (int n = 0; n < boat_count; n++) {
		vec3 p = (boat_inverse[n] * vec4(world, 1.0)).xyz;
		float z = p.z / hull[n].x;
		float x = abs(p.x) / hull[n].y;
		if (abs(z) > 0.99 || x > 1.0 || p.y > hull[n].z || p.y < -1.5) {
			continue;
		}
		for (int i = 1; i < 6; i++) {
			if (z <= profile[i].x) {
				float t = (z - profile[i - 1].x) / (profile[i].x - profile[i - 1].x);
				if (x < 0.97 * mix(profile[i - 1].y, profile[i].y, t)) {
					discard;
				}
				break;
			}
		}
	}
	ALBEDO = albedo;
	ROUGHNESS = 0.3;
}
