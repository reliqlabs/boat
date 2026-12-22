shader_type sky;

// A gradient with a square sun, a square moon and square stars.
uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 sunlight : source_color;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Half-width of a direction from a centre, measured square, or a large number behind it.
float square(vec3 dir, vec3 centre) {
	vec3 side = normalize(cross(centre, vec3(0.0, 0.31, 0.95)));
	vec3 top = cross(side, centre);
	float ahead = dot(dir, centre);
	return ahead <= 0.0 ? 9.0 : max(abs(dot(dir, side)), abs(dot(dir, top))) / ahead;
}

void sky() {
	float up = max(EYEDIR.y, 0.0);
	vec3 color = mix(horizon, zenith, pow(up, 0.55));
	color += sunlight * 0.35 * pow(max(dot(EYEDIR, to_sun), 0.0), 12.0) * (1.0 - night);
	// One star in some of the cells of a cube grid.
	vec3 grid = EYEDIR / max(max(abs(EYEDIR.x), abs(EYEDIR.y)), abs(EYEDIR.z)) * 46.0;
	vec3 cell = floor(grid + 0.001);
	vec3 in_cell = abs(fract(grid + 0.001) - 0.5);
	float lit = step(0.962, hash(cell + 7.0)) * step(max(in_cell.x * step(abs(grid.x), 45.9), max(in_cell.y * step(abs(grid.y), 45.9), in_cell.z * step(abs(grid.z), 45.9))), 0.07);
	color += vec3(0.85, 0.88, 1.0) * lit * night * smoothstep(0.02, 0.25, EYEDIR.y) * mix(0.35, 1.0, hash(cell));
	color = mix(color, vec3(0.80, 0.84, 0.95), step(square(EYEDIR, -to_sun), 0.028) * night);
	color = mix(color, sunlight * 1.6 + 0.15, step(square(EYEDIR, to_sun), 0.045) * step(0.01, sunlight.r));
	COLOR = EYEDIR.y < 0.0 ? horizon * mix(1.0, 0.4, min(-EYEDIR.y * 3.0, 1.0)) : color;
}
