shader_type spatial;
render_mode world_vertex_coords, unshaded, fog_disabled;

// A ceiling of blocks that drifts with the weather. Each grows out of a flat base as far as the noise there allows.
uniform float block = 40.0; // m
uniform vec2 drift; // m
uniform float gloom : hint_range(0.0, 1.0); // 0 a few white ones .. 1 a dark ceiling
uniform float rain : hint_range(0.0, 1.0);
uniform float flash = 0.0;
// It has its own light and haze: the fog that hides a ship would hide the whole sky.
uniform vec3 skylight : source_color;
uniform vec3 sunlight : source_color;
uniform vec3 horizon : source_color;
uniform vec3 to_sun;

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
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec2 cell = floor((origin.xz - drift) / block);
	float n = 0.55 * noise(cell * 0.13) + 0.33 * noise(cell * 0.37 + 9.0) + 0.12 * hash(cell);
	float least = mix(0.57, 0.0, gloom);
	float thick = smoothstep(least, least + mix(0.17, 0.75, gloom), n);
	vec3 local = VERTEX - origin;
	float tall = 5.0 + thick * mix(38.0, 55.0, gloom);
	float base = mix(170.0, 125.0, gloom) - gloom * 26.0 * thick + 6.0 * hash(cell + 3.0);
	local = vec3(local.x * block * 1.04, (local.y + 0.5) * tall, local.z * block * 1.04);
	VERTEX = vec3(origin.x, base, origin.z) + local * step(0.001, thick);
	float tone = mix(0.93, 1.05, hash(cell + 5.0)) * mix(1.0, 1.15 - 0.55 * thick, gloom);
	vec3 white = mix(vec3(0.95), vec3(0.50, 0.53, 0.58), gloom);
	vec3 light = skylight * (0.86 + 0.14 * NORMAL.y) + sunlight * 0.75 * max(dot(NORMAL, to_sun), 0.0) + vec3(0.55, 0.60, 0.80) * flash * 0.5;
	float far = distance(origin.xz, CAMERA_POSITION_WORLD.xz);
	COLOR.rgb = mix(white * tone * light, horizon, smoothstep(mix(300.0, 120.0, rain), mix(2300.0, 1300.0, rain), far));
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
