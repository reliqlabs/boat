// The sea as Sea.height() has it, for every shader that floats something on it. Water.gd sets the uniforms.

uniform float wave_scale;
uniform vec4 wave_a[4]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[4]; // omega, phase
uniform vec4 swell_run; // direction x, z, wave number and height of the great seas
uniform vec2 swell_beat; // their omega, and how high a stretch of crest must stand to topple
uniform vec2 harbour;
uniform vec3 shelter; // Sea.HARBOUR
uniform sampler2D bed : filter_linear, repeat_disable;
uniform vec4 coast; // island centre x, z, sea bed cell, land block
uniform sampler2D gust_map : filter_linear, repeat_disable;
uniform vec4 gust_area; // first texel centre x, z, span in m, sample time
uniform int hill_count = 0;
uniform vec4 hills[12]; // centre x, z, radius and height
uniform vec2 lee_run;
global uniform vec4 wind; // direction x, z, speed at the camera, time

// The inside of each floating hull is cut out of the sea, or it would show in the cockpit.
const int MAX_BOATS = 8;
uniform int boat_count = 0;
uniform int hull_count = 0; // with the rolled and the swamped, which come last and are not cut out
uniform mat4 boat_inverse[MAX_BOATS];
uniform vec4 hull[MAX_BOATS]; // half-length, half-width, gunwale and keel height
uniform vec2 profile[6]; // Deck.PROFILE

float lee(vec2 at) {
	float left = 1.0;
	for (int i = 0; i < hill_count; i++) {
		vec4 hill = hills[i];
		vec2 off = at - hill.xy;
		float along = dot(off, lee_run);
		float aside = abs(off.x * lee_run.y - off.y * lee_run.x);
		float width = hill.z + 0.1 * max(along, 0.0);
		if (along <= -hill.z || aside >= 1.1 * width) {
			continue;
		}
		float behind = max(along - hill.z, 0.0);
		float front = smoothstep(-hill.z, 0.3 * hill.z, along);
		float side = 1.0 - smoothstep(0.6, 1.1, aside / width);
		float tail = exp(-behind / (9.0 * hill.w));
		left *= 1.0 - 0.7 * hill.w / (hill.w + 10.0) * front * side * tail;
	}
	return left;
}

// Gusts shimmer on coarse blocks. An island's lee is wide enough to keep.
float wind_here(vec2 at, float block) {
	float left = lee(at);
	if (block >= 24.0) {
		return left;
	}
	vec2 drift = wave_a[0].xy * (6.0 * (wind.w - gust_area.w));
	vec2 uv = (at - gust_area.xy - drift) / gust_area.z + 0.5 / vec2(textureSize(gust_map, 0));
	vec2 edge = abs(uv - 0.5);
	float fade = 1.0 - smoothstep(0.4, 0.5, max(edge.x, edge.y));
	fade *= 1.0 - smoothstep(8.0, 24.0, block);
	return left * (1.0 + 0.35 * fade * (textureLod(gust_map, uv, 0.0).r * 2.0 - 1.0));
}

// Share of the open sea's waves that reach a point, as in Sea.shelter().
float open_sea(vec2 at) {
	return mix(shelter.z, 1.0, smoothstep(shelter.x, shelter.y, distance(at, harbour)));
}

// Height, then slope along x and z, before wave_scale. Blocks too big to show a wave leave it out.
vec3 waves(vec2 at, float block) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		float phase = wave_a[i].z * dot(wave_a[i].xy, at) - wave_b[i].x * wind.w + wave_b[i].y;
		float seen = 1.0 - smoothstep(0.35, 0.8, block * wave_a[i].z / TAU);
		sum.x += seen * wave_a[i].w * sin(phase);
		sum.yz += seen * wave_a[i].w * wave_a[i].z * cos(phase) * wave_a[i].xy;
	}
	return sum;
}

// As Sea.swell(): height, slope along its run, how hard it breaks, and the foam it leaves behind, for a size of 1.
vec4 swell(vec2 at, out float ahead) {
	float phase = swell_run.z * dot(swell_run.xy, at) - swell_beat.x * wind.w;
	float crest = floor(phase / TAU + 0.5);
	ahead = phase - crest * TAU;
	float along = swell_run.x * at.y - swell_run.y * at.x;
	float stretch = 0.5 + 0.5 * sin(along * 0.031 + crest * 2.4 + wind.w * 0.2) * cos(along * 0.013 - crest * 1.3);
	float lean = ahead + 0.35 * sin(ahead) + 0.4 * sin(ahead) * sin(ahead);
	float tall = 0.55 + 0.45 * stretch;
	float slope = -tall * sin(lean) * (1.0 + 0.35 * cos(ahead) + 0.4 * sin(2.0 * ahead)) * swell_run.z;
	float topples = smoothstep(swell_beat.y, swell_beat.y + 0.2, stretch);
	float roll = topples * smoothstep(-0.2, 0.05, ahead) * (1.0 - smoothstep(0.4, 0.75, ahead));
	float wake = topples * smoothstep(-2.6, 0.0, ahead) * (1.0 - step(0.05, ahead));
	return vec4(tall * (1.0 + cos(lean)) - 0.75, slope, roll, wake);
}

// The smooth sea bed near an island, or deep.
float bed_at(vec2 at) {
	vec2 size = vec2(textureSize(bed, 0));
	float grid = size.y - size.x;
	vec2 offset = at - coast.xy;
	if (coast.z > 0.0 && max(abs(offset.x), abs(offset.y)) < coast.z * (grid - 1.0) * 0.5) {
		return textureLod(bed, (offset / coast.z + grid * 0.5) / size, 0.0).r;
	}
	return -8.0;
}

float shoaling(float ground) {
	return mix(0.3, 1.0, smoothstep(0.0, 4.0, -ground));
}

float sea_height(vec2 at) {
	float open = open_sea(at);
	float shoal = shoaling(bed_at(at));
	float lift = waves(at, 0.0).x * wave_scale;
	if (swell_run.w > 0.0) {
		float ahead;
		lift += swell_run.w * open * swell(at, ahead).x;
	}
	return lift * open * shoal;
}

// Whether a point is inside boat n, below its gunwale.
bool aboard(int n, vec3 world) {
	vec3 p = (boat_inverse[n] * vec4(world, 1.0)).xyz;
	float z = p.z / hull[n].x;
	float x = abs(p.x) / hull[n].y;
	if (abs(z) > 0.99 || x > 1.0 || p.y > hull[n].z || p.y < hull[n].w) {
		return false;
	}
	for (int i = 1; i < 6; i++) {
		if (z <= profile[i].x) {
			float t = (z - profile[i - 1].x) / (profile[i].x - profile[i - 1].x);
			return x < 0.97 * mix(profile[i - 1].y, profile[i].y, t);
		}
	}
	return false;
}
