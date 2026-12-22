shader_type spatial;
render_mode cull_disabled;

// The same sum of sines as Sea.height(), so the drawn surface matches the physics.
uniform float wave_scale;
uniform vec4 wave_a[4]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[4]; // omega, phase
uniform float breeze; // mean wind speed, m/s
uniform vec2 harbour;
uniform vec3 shelter; // Sea.HARBOUR
uniform vec3 albedo : source_color;
uniform bool distant = false; // the flat sheet that carries the sea to the horizon
global uniform vec4 wind; // direction x, z, speed at the camera, time

// Hulls are cut out of the surface, or the sea would show inside their cockpits.
const int MAX_BOATS = 8;
uniform int boat_count = 0;
uniform mat4 boat_inverse[MAX_BOATS];
uniform vec4 hull[MAX_BOATS]; // half-length, half-width, gunwale height
uniform vec2 profile[6]; // Deck.PROFILE

varying vec3 world;

// Share of the open sea's waves that reach a point, as in Sea.shelter().
float open_sea(vec2 at) {
	return mix(shelter.z, 1.0, smoothstep(shelter.x, shelter.y, distance(at, harbour)));
}

// Height, then slope along x and z, all before wave_scale.
vec3 waves(vec2 at) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		float phase = wave_a[i].z * dot(wave_a[i].xy, at) - wave_b[i].x * wind.w + wave_b[i].y;
		sum.x += wave_a[i].w * sin(phase);
		sum.yz += wave_a[i].w * wave_a[i].z * cos(phase) * wave_a[i].xy;
	}
	return sum;
}

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (!distant) {
		world.y = waves(world.xz).x * wave_scale * open_sea(world.xz);
		VERTEX.y = world.y;
	}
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

	vec3 wave = waves(world.xz);
	float open = open_sea(world.xz);
	float away = distance(world, CAMERA_POSITION_WORLD);
	// Foam and ripples drift downwind. The prevailing direction never turns, so neither do they.
	vec2 down = wave_a[0].xy;
	vec2 at = vec2(dot(world.xz, down) - 4.0 * wind.w, dot(world.xz, vec2(-down.y, down.x)));

	// Glassy in a calm, rippled from force 1 up.
	float chop = smoothstep(0.5, 7.0, breeze) * 0.5 * (1.0 - smoothstep(15.0, 90.0, away));
	vec2 r = at * vec2(2.2, 1.1);
	vec2 ripple = vec2(noise(r + vec2(0.3, 0.0)) - noise(r - vec2(0.3, 0.0)), noise(r + vec2(0.0, 0.3)) - noise(r - vec2(0.0, 0.3))) * chop;
	vec2 slope = wave.yz * wave_scale * open + ripple;
	vec3 up = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz) * (FRONT_FACING ? 1.0 : -1.0);

	// Whitecaps: crests break first and more of them break as it blows harder. A few at force 3,
	// many at 5, foam everywhere at 7.
	float steep = wave.x / 0.58 + 0.9 * (noise(at * vec2(0.8, 0.33)) - 0.5) + 0.5 * (noise(at * vec2(2.2, 1.1)) - 0.5);
	float limit = 2.15 * exp(-breeze / 9.7) + 0.7 * (1.0 - open);
	float foam = smoothstep(limit, limit + 0.08, steep) * (1.0 - smoothstep(300.0, 900.0, away));
	// Foam blows into streaks along the wind from force 6.
	float streak = smoothstep(0.70, 0.85, noise(at * vec2(0.07, 1.5))) * smoothstep(10.5, 16.0, breeze) * 0.6 * (1.0 - smoothstep(60.0, 250.0, away));
	foam = max(foam, streak);
	// Up close, foam is lace, not paint.
	float lace = smoothstep(0.30, 0.62, noise(at * vec2(4.5, 2.6)) * 0.6 + noise(at * vec2(11.0, 7.0)) * 0.4);
	foam *= mix(lace, 1.0, smoothstep(12.0, 70.0, away));

	ALBEDO = mix(albedo, vec3(0.80, 0.86, 0.88), foam);
	ROUGHNESS = mix(mix(0.05, 0.32, smoothstep(0.5, 5.0, breeze)), 1.0, foam);
}
