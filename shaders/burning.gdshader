shader_type spatial;

// Whatever can burn. Each block knows its centre (UV, UV2.x), catches when the fire reaches it, and glows for as
// long as it is alight. Blocks of cloth burn up and are gone.
uniform float fire = 0.0; // 0 out .. 1 fully ablaze
uniform float burnt = 0.0; // 0 sound .. 1 burnt through
uniform vec3 fire_at; // where it started
uniform float reach = 1.0; // m from there to the last block
uniform bool cloth = false;
uniform float sea_level = -1000.0; // world y; nothing burns below it
global uniform vec4 wind; // w is the time

varying flat float ember;
varying flat float black;

void vertex() {
	vec3 centre = vec3(UV, UV2.x);
	float own = fract(sin(dot(centre, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	float order = 0.72 * clamp(distance(centre, fire_at) / reach, 0.0, 1.0) + 0.28 * own;
	float dry = step(sea_level, (MODEL_MATRIX * vec4(centre, 1.0)).y);
	float lit = step(0.001, fire) * dry;
	if (cloth) {
		lit *= step(order, burnt + 0.32 * fire);
		black = max(lit * 0.8, step(order, burnt + 0.05) * step(0.001, burnt));
		if (order < burnt) {
			VERTEX = centre;
		}
	} else {
		lit *= step(order, fire * 1.02);
		black = max(lit * 0.75, min(1.0, burnt * (1.0 + 0.8 * own)));
	}
	float t = wind.w;
	ember = lit * (0.42 + 0.38 * sin(t * (1.6 + 2.6 * own) + own * 40.0) + 0.20 * sin(t * 9.0 + own * 90.0));
}

void fragment() {
	ALBEDO = mix(pow(COLOR.rgb, vec3(2.2)), vec3(0.006, 0.005, 0.005), black);
	EMISSION = mix(vec3(0.42, 0.012, 0.0), vec3(1.5, 0.34, 0.03), ember * ember) * smoothstep(0.0, 0.25, ember);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
