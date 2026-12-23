shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

// The sea is a field of blocks. Each rides the same sum of sines as Sea.height() at its centre and
// tips with the slope there. The foam version draws the small white blocks of breaking crests.
uniform bool foam = false;
uniform float block = 1.0; // m
uniform vec4 finer = vec4(0.0); // centre x, z and half-width of the finer patch inside this one
uniform float wave_scale;
uniform vec4 wave_a[4]; // dir.x, dir.z, k, amplitude
uniform vec4 wave_b[4]; // omega, phase
uniform vec4 swell_run; // direction x, z, wave number and height of the great seas
uniform vec2 swell_beat; // their omega, and how high a stretch of crest must stand to topple
uniform float rain;
uniform float breeze; // mean wind speed, m/s
uniform vec2 harbour;
uniform vec3 shelter; // Sea.HARBOUR
uniform sampler2D bed : filter_linear, repeat_disable;
uniform vec4 coast; // island centre x, z, sea bed cell, land block
uniform vec3 albedo : source_color;
uniform bool under = false; // the camera is below the surface
uniform vec3 skylight : source_color; // what filters down through the surface
global uniform vec4 wind; // direction x, z, speed at the camera, time

// The inside of each floating hull is cut out of the sea, or it would show in the cockpit.
const int MAX_BOATS = 8;
uniform int boat_count = 0;
uniform mat4 boat_inverse[MAX_BOATS];
uniform vec4 hull[MAX_BOATS]; // half-length, half-width, gunwale and keel height
uniform vec2 profile[6]; // Deck.PROFILE

varying vec3 world;
varying flat vec3 tint;
varying float below; // m under the top of the block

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

// Share of the open sea's waves that reach a point, as in Sea.shelter().
float open_sea(vec2 at) {
	return mix(shelter.z, 1.0, smoothstep(shelter.x, shelter.y, distance(at, harbour)));
}

// Height, then slope along x and z, before wave_scale. Blocks too big to show a wave leave it out.
vec3 waves(vec2 at) {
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

// How hard the sea breaks at a point, 0 to 1: a few crests at force 3, many at 5, most at 7.
float breaking(vec2 at, float crest, float open) {
	vec2 down = wave_a[0].xy; // never turns, so the pattern can drift along it
	vec2 p = vec2(dot(at, down) - 4.0 * wind.w, dot(at, vec2(-down.y, down.x)));
	float steep = crest / 0.58 + 0.9 * (noise(p * vec2(0.8, 0.33)) - 0.5) + 0.5 * (noise(p * vec2(2.2, 1.1)) - 0.5);
	float limit = 2.15 * exp(-breeze / 9.7) + 0.7 * (1.0 - open);
	// From force 6, foam also blows into streaks along the wind.
	float streak = smoothstep(0.72, 0.86, noise(p * vec2(0.07, 1.1))) * smoothstep(10.5, 16.0, breeze) * 0.7;
	return max(smoothstep(limit, limit + 0.22, steep), streak);
}

// The break reaches the waterline at phase zero, then runs up in less than a third of a cycle.
float swash(vec2 offset, float ground, float sand, float scale, float fade, float fleck, inout float lift, inout vec2 slope, inout vec3 local) {
	float along = atan(offset.y, offset.x);
	float phase = fract(wind.w / 6.4 + 0.09 * sin(8.0 * along + wind.w * 0.22) + 0.045 * sin(22.0 * along - wind.w * 0.35));
	float run = min(phase / 0.27, (1.0 - phase) / 0.73);
	float level = scale * 0.45 * run;
	// Let the front cross a terrace a tile at a time, but keep the film on its real top.
	float edge = sand + (ground - sand) / (1.0 + 2.5 * abs(ground - sand));
	float behind = level - edge;
	float film = smoothstep(-0.05, 0.0, behind);
	float wash = smoothstep(-0.55, -0.15, sand) * fade;
	float top = sand + 0.05 + 0.035 * fleck;
	float crest = smoothstep(-0.12, 0.18, lift);
	lift = mix(lift, mix(min(lift, -0.06), max(lift, top), film), wash);
	slope *= 1.0 - wash;
	// The sand columns overlap and turn a little.
	if (!foam) {
		local.xz *= 1.0 + 0.48 * film * wash / block;
	}
	float front = film * (1.0 - smoothstep(0.045, 0.135, behind));
	float lace = smoothstep(0.55, 0.85, fleck + 0.26 * run - 0.32 * phase);
	float tail = film * lace * (1.0 - smoothstep(0.08, 0.58, behind));
	float arrival = abs(fract(phase - 0.22 * min(ground, 0.0) + 0.5) - 0.5);
	float breaker = 1.0 - smoothstep(0.015, 0.048 + 0.055 * crest, arrival);
	float zone = smoothstep(-1.9, -1.25, ground) * (1.0 - smoothstep(-0.2, 0.0, edge));
	float spray = zone * breaker * mix(0.2, 1.0, fleck);
	return fade * smoothstep(0.0, 0.7, scale) * max(max(front, tail), spray);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec2 cell = floor(origin.xz / block);
	vec2 centre = origin.xz;
	vec3 local = VERTEX - origin;
	if (foam) {
		float id = float(INSTANCE_ID % 2);
		centre += (vec2(hash(cell + 17.0 * id), hash(cell.yx + 31.0 + 11.0 * id)) - 0.5) * block;
	}
	float open = open_sea(centre);
	vec3 wave = waves(centre);
	vec3 up = NORMAL;
	float scale = wave_scale * open;
	float ground = -8.0;
	vec2 size = vec2(textureSize(bed, 0));
	float grid = size.y - size.x;
	vec2 offset = origin.xz - coast.xy;
	if (block <= 4.0 && coast.z > 0.0 && max(abs(offset.x), abs(offset.y)) < coast.z * (grid - 1.0) * 0.5) {
		ground = textureLod(bed, (offset / coast.z + grid * 0.5) / size, 0.0).r;
	}
	float shoal = mix(0.3, 1.0, smoothstep(0.0, 4.0, -ground));
	float lift = wave.x * scale * shoal;
	vec2 slope = wave.yz * scale * shoal;
	float roll = 0.0;
	float wake = 0.0;
	float ahead = 0.0;
	float great = 0.0;
	if (swell_run.w > 0.0) {
		vec4 big = swell(centre, ahead);
		great = swell_run.w * open * open * shoal * (1.0 - smoothstep(0.35, 0.8, block * swell_run.z / TAU));
		lift += big.x * great;
		slope += big.y * great * swell_run.xy;
		roll = big.z * open;
		wake = big.w * open;
	}
	float fleck = hash(cell + 9.0);
	vec3 white = vec3(0.80, 0.86, 0.88) * mix(0.88, 1.08, fleck);
	float froth = 0.0;
	if (ground > -2.0 && ground < 2.0 && scale > 0.0) {
		float fade = 1.0 - smoothstep(20.0, 62.0, distance(origin.xz, CAMERA_POSITION_WORLD.xz));
		vec2 column = floor(offset / coast.w) + size.x * 0.5;
		if (fade > 0.0 && all(greaterThanEqual(column, vec2(0.0))) && all(lessThan(column, size.xx))) {
			float sand = texelFetch(bed, ivec2(column + vec2(0.0, grid)), 0).r;
			froth = swash(offset, ground, sand, scale, fade, fleck, lift, slope, local) * open;
		}
	}
	if (foam) {
		float cap = max(breaking(centre, wave.x, open) * shoal, froth * mix(0.55, 1.0, fleck));
		cap = max(cap, wake * step(0.45, noise(centre * 0.7)) * 0.9);
		// Rain knocks up a speck here and there.
		float own = hash(cell + 21.0 + float(INSTANCE_ID % 2));
		float drop = rain * step(block, 1.0) * step(0.86, hash(cell + 40.0 * own + floor(wind.w * 8.0 + own * 9.0)));
		local *= max(cap * mix(0.6, 1.2, hash(cell + 5.0)), drop * 0.16 / block);
		lift += block * 0.05 * cap;
		if (roll > 0.0) {
			// The toppling crest: blocks drawn together into one long roller that turns over down the front of the sea.
			float turn = own * TAU - wind.w * 3.4;
			float reach = roll * great * 0.62 * sqrt(hash(cell + 33.0 + own));
			vec3 down = vec3(swell_run.x, 0.0, swell_run.y);
			vec3 front = down * dot(local, down);
			vec3 side = local - front - vec3(0.0, local.y, 0.0);
			float along = dot(local, down);
			local = side + down * (along * cos(turn) - local.y * sin(turn)) + vec3(0.0, along * sin(turn) + local.y * cos(turn), 0.0);
			local *= 0.8 + 0.9 * roll;
			float gather = (0.22 - ahead) / swell_run.z * 0.65;
			float was = swell(centre, ahead).x;
			centre += down.xz * gather;
			lift += (swell(centre, ahead).x - was) * great;
			centre += down.xz * reach * cos(turn);
			lift += great * 0.22 * roll + reach * sin(turn);
			white *= mix(1.0, mix(0.8, 1.6, own), roll);
		}
		tint = white;
	} else {
		// A little chop of its own keeps every block distinct from force 1 up.
		float chop = smoothstep(0.5, 7.0, breeze) * smoothstep(9.0, 1.0, block) * shoal;
		float own = hash(cell) * TAU;
		slope += vec2(sin(wind.w * 1.9 + own), cos(wind.w * 1.6 + own * 1.7)) * 0.09 * chop;
		lift += sin(wind.w * 1.4 + own * 2.3) * 0.02 * chop;
		float light = mix(0.82, 1.22, hash(cell + 3.0)) + 0.35 * wave.x * wave_scale * open;
		light += 0.10 * lift * step(0.01, swell_run.w);
		froth = max(froth, max(roll, wake * smoothstep(0.35, 0.65, noise(centre * 0.5)) * 0.7));
		tint = mix(albedo * light, white, froth * mix(0.28, 0.9, fleck) * (up.y > 0.5 ? 1.0 : 0.25));
		// Overlapping blocks at one height would flicker.
		lift += (hash(cell + 13.0) - 0.5) * 0.03;
	}
	below = foam ? 0.0 : -origin.y - local.y;
	VERTEX = vec3(centre.x, origin.y + lift, centre.y) + local;
	VERTEX.y += dot(local.xz, slope) * 0.8;
	if (up.y > 0.5) {
		NORMAL = normalize(vec3(-slope.x, 1.0, -slope.y));
	}
	bool covered = finer.z > 0.0 && max(abs(origin.x - finer.x), abs(origin.z - finer.y)) < finer.z;
	if (covered) {
		VERTEX = vec3(centre.x, -50.0, centre.y);
	}
	world = VERTEX;
}

void fragment() {
	if (under) {
		// From below, the sea is a thin skin of tiles you can partly see through, not a stack of blocks.
		if (below > 0.25) {
			discard;
		}
		vec2 dot4 = mod(floor(FRAGCOORD.xy), 4.0);
		float screen = fract(dot(dot4, vec2(0.5, 0.25)) + 0.5 * floor(dot4.x * 0.5) * 0.25 + 0.125 * floor(dot4.y * 0.5));
		if (screen > 0.5) {
			discard;
		}
	} else if (!FRONT_FACING) {
		discard;
	}
	for (int n = 0; n < boat_count; n++) {
		vec3 p = (boat_inverse[n] * vec4(world, 1.0)).xyz;
		float z = p.z / hull[n].x;
		float x = abs(p.x) / hull[n].y;
		if (abs(z) > 0.99 || x > 1.0 || p.y > hull[n].z || p.y < hull[n].w) {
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
	ALBEDO = tint;
	if (under) {
		EMISSION = (tint * 0.8 + 0.12) * skylight;
	}
	SPECULAR = 0.3; // or glare on a tipped block passes for foam
	ROUGHNESS = foam ? 1.0 : mix(0.08, 0.34, smoothstep(0.5, 5.0, breeze));
}
