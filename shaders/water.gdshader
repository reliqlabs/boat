shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
#include "res://shaders/sea.gdshaderinc"

// The sea is a field of blocks. Each rides the same sum of sines as Sea.height() at its centre and
// tips with the slope there. The foam version draws the small white blocks of breaking crests.
uniform bool foam = false;
uniform float block = 1.0; // m
uniform vec4 finer = vec4(0.0); // centre x, z and half-width of the finer patch inside this one
uniform float rain;
uniform float breeze; // mean wind speed, m/s
uniform vec3 albedo : source_color;
uniform bool under = false; // the camera is below the surface
uniform vec3 skylight : source_color; // what filters down through the surface

varying vec3 world;
varying flat vec3 tint;
varying flat float rough;
varying flat float shine;
varying flat vec3 white;
varying flat float whiteness; // of the top; the sides show a quarter of it
varying flat vec3 crown; // normal of the top
varying flat float by_hull; // 1 near enough to a boat to need cutting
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

// How hard the sea breaks at a point, 0 to 1: a few crests at force 3, many at 5, most at 7.
float breaking(vec2 at, float crest, float open, float local) {
	vec2 down = wave_a[0].xy; // never turns, so the pattern can drift along it
	vec2 p = vec2(dot(at, down) - 4.0 * wind.w, dot(at, vec2(-down.y, down.x)));
	float steep = crest / 0.58 + 0.9 * (noise(p * vec2(0.8, 0.33)) - 0.5) + 0.5 * (noise(p * vec2(2.2, 1.1)) - 0.5);
	float limit = 2.15 * exp(-local / 9.7) + 0.7 * (1.0 - open);
	// From force 6, foam also blows into streaks along the wind.
	float streak = smoothstep(0.72, 0.86, noise(p * vec2(0.07, 1.1))) * smoothstep(10.5, 16.0, local) * 0.7;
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
	vec3 corner = VERTEX - origin;
	if (foam) {
		float id = float(INSTANCE_ID % 2);
		centre += (vec2(hash(cell + 17.0 * id), hash(cell.yx + 31.0 + 11.0 * id)) - 0.5) * block;
	}
	float here = 1.0;
	if (block <= 16.0) {
		here = mix(wind_here(centre), 1.0, smoothstep(8.0, 24.0, block));
	}
	float local = breeze * here;
	float open = open_sea(centre);
	vec3 wave = waves(centre, block);
	float scale = wave_scale * open;
	float ground = block <= 4.0 ? bed_at(origin.xz) : -8.0;
	vec2 size = vec2(textureSize(bed, 0));
	float grid = size.y - size.x;
	vec2 offset = origin.xz - coast.xy;
	float shoal = shoaling(ground);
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
	white = vec3(0.80, 0.86, 0.88) * mix(0.88, 1.08, fleck);
	float froth = 0.0;
	if (ground > -2.0 && ground < 2.0 && scale > 0.0) {
		float fade = 1.0 - smoothstep(20.0, 62.0, distance(origin.xz, CAMERA_POSITION_WORLD.xz));
		vec2 column = floor(offset / coast.w) + size.x * 0.5;
		if (fade > 0.0 && all(greaterThanEqual(column, vec2(0.0))) && all(lessThan(column, size.xx))) {
			float sand = texelFetch(bed, ivec2(column + vec2(0.0, grid)), 0).r;
			froth = swash(offset, ground, sand, scale, fade, fleck, lift, slope, corner) * open;
		}
	}
	if (foam) {
		float cap = max(breaking(centre, wave.x, open, local) * shoal, froth * mix(0.55, 1.0, fleck));
		cap = max(cap, wake * step(0.45, noise(centre * 0.7)) * 0.9);
		// Rain knocks up a speck here and there.
		float own = hash(cell + 21.0 + float(INSTANCE_ID % 2));
		float drop = rain * step(block, 1.0) * step(0.86, hash(cell + 40.0 * own + floor(wind.w * 8.0 + own * 9.0)));
		corner *= max(cap * mix(0.6, 1.2, hash(cell + 5.0)), drop * 0.16 / block);
		lift += block * 0.05 * cap;
		if (roll > 0.0) {
			// The toppling crest: blocks drawn together into one long roller that turns over down the front of the sea.
			float turn = own * TAU - wind.w * 3.4;
			float reach = roll * great * 0.62 * sqrt(hash(cell + 33.0 + own));
			vec3 down = vec3(swell_run.x, 0.0, swell_run.y);
			float along = dot(corner, down);
			vec3 side = corner - down * along - vec3(0.0, corner.y, 0.0);
			corner = side + down * (along * cos(turn) - corner.y * sin(turn)) + vec3(0.0, along * sin(turn) + corner.y * cos(turn), 0.0);
			corner *= 0.8 + 0.9 * roll;
			float gather = (0.22 - ahead) / swell_run.z * 0.65;
			float was = swell(centre, ahead).x;
			centre += down.xz * gather;
			lift += (swell(centre, ahead).x - was) * great;
			centre += down.xz * reach * cos(turn);
			lift += great * 0.22 * roll + reach * sin(turn);
			white *= mix(1.0, mix(0.8, 1.6, own), roll);
		}
		tint = white;
		rough = 1.0;
		shine = 0.3;
		whiteness = 0.0;
	} else {
		float seen = smoothstep(1.0, 3.0, breeze);
		float gust = smoothstep(0.0, 0.15, here - 1.0) * seen;
		float lull = smoothstep(0.0, 0.15, 1.0 - here) * seen;
		// A little chop of its own keeps every block distinct from force 1 up.
		float chop = smoothstep(0.5, 7.0, local) * smoothstep(9.0, 1.0, block) * shoal * (1.0 + gust);
		float own = hash(cell) * TAU;
		slope += vec2(sin(wind.w * 1.9 + own), cos(wind.w * 1.6 + own * 1.7)) * 0.09 * chop;
		lift += sin(wind.w * 1.4 + own * 2.3) * 0.02 * chop;
		float light = mix(0.82, 1.22, hash(cell + 3.0)) + 0.35 * wave.x * wave_scale * open;
		light += 0.10 * lift * step(0.01, swell_run.w);
		froth = max(froth, max(roll, wake * smoothstep(0.35, 0.65, noise(centre * 0.5)) * 0.7));
		tint = albedo * light * (1.0 - 0.55 * gust + 0.15 * lull);
		rough = mix(0.08, 0.34, smoothstep(0.5, 5.0, local));
		// Ruffled water mirrors less of the sky. From a deck, that is what shows a gust.
		shine = 0.3 * (1.0 - 0.8 * gust + 0.35 * lull);
		whiteness = froth * mix(0.28, 0.9, fleck);
		// Overlapping blocks at one height would flicker.
		lift += (hash(cell + 13.0) - 0.5) * 0.03;
	}
	below = foam ? 0.0 : -origin.y - corner.y;
	VERTEX = vec3(centre.x, origin.y + lift, centre.y) + corner;
	VERTEX.y += dot(corner.xz, slope) * 0.8;
	crown = normalize(vec3(-slope.x, 1.0, -slope.y));
	by_hull = 0.0;
	for (int n = 0; n < boat_count; n++) {
		vec3 p = abs((boat_inverse[n] * vec4(centre.x, lift, centre.y, 1.0)).xyz);
		float room = 0.8 * block + 1.5;
		by_hull = max(by_hull, step(p.x, hull[n].y + room) * step(p.z, hull[n].x + room));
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
	for (int n = 0; n < boat_count && by_hull > 0.0; n++) {
		if (aboard(n, world)) {
			discard;
		}
	}
	// The corners are shared between faces, so each face works out for itself which way it looks.
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face *= sign(dot(face, VIEW));
	float up = (INV_VIEW_MATRIX * vec4(face, 0.0)).y;
	bool top = abs(up) > 0.5;
	NORMAL = top ? (VIEW_MATRIX * vec4(crown * sign(up), 0.0)).xyz : face;
	ALBEDO = mix(tint, white, whiteness * (top ? 1.0 : 0.25));
	if (under) {
		EMISSION = (ALBEDO * 0.8 + 0.12) * skylight;
	}
	SPECULAR = shine; // kept low, or glare on a tipped block passes for foam
	ROUGHNESS = rough;
}
