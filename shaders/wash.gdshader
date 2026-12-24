shader_type spatial;
render_mode skip_vertex_transform;
#include "res://shaders/sea.gdshaderinc"

// How far a point in boat n's axes is outside its planks, level; negative inside.
float beside(int n, vec3 p) {
	float z = clamp(p.z / hull[n].x, -1.0, 1.0);
	float wide = 0.0;
	for (int i = 1; i < 6; i++) {
		if (z <= profile[i].x) {
			wide = mix(profile[i - 1].y, profile[i].y, (z - profile[i - 1].x) / (profile[i].x - profile[i - 1].x));
			break;
		}
	}
	return max(abs(p.x) - wide * hull[n].y, abs(p.z) - hull[n].x);
}

// The size a block can have here without sticking through a hull. What comes from the sea stays outside, and what
// has come aboard stays in the boat it is nearest to, unless they clear the gunwale.
float room(vec3 at, bool inside) {
	float most = 100.0;
	float nearest = 2.0;
	for (int n = 0; n < hull_count; n++) {
		vec3 p = (boat_inverse[n] * vec4(at, 1.0)).xyz;
		if (dot(p, p) > (hull[n].x + 3.0) * (hull[n].x + 3.0)) {
			continue;
		}
		float off = beside(n, p);
		float above = p.y - hull[n].z;
		if (!inside) {
			most = min(most, max(off, max(above, hull[n].w - p.y)));
		} else if (off < nearest) {
			nearest = off;
			most = max(-off, above);
		}
	}
	return 1.5 * max(most, 0.0);
}

// White water in flight and afloat. Wash.put() packs how each block starts into its transform: its speed; its size,
// how long it flies and how long it floats; when, and which side of the planks it keeps to; and from where.
void vertex() {
	vec3 speed = MODEL_MATRIX[0].xyz;
	float size = MODEL_MATRIX[1].x;
	float flight = MODEL_MATRIX[1].y;
	float life = MODEL_MATRIX[1].z;
	float age = wind.w - MODEL_MATRIX[2].x;
	vec3 at = MODEL_MATRIX[3].xyz;
	float air = min(age, flight);
	float afloat = max(age - flight, 0.0);
	at += speed * air;
	at.y -= 4.9 * air * air;
	// What falls in keeps a quarter of its speed, and the water slows it.
	at.xz += speed.xz * (flight > 0.0 ? 0.25 : 1.0) * (1.0 - exp(-0.9 * afloat)) / 0.9;
	at.y = max(at.y, sea_height(at.xz) + 0.03);
	if (afloat > 0.0) {
		at.y = sea_height(at.xz) + 0.03;
	}
	float side = MODEL_MATRIX[2].y;
	if (side < 1.5 || afloat > 0.0) {
		size = min(size, room(at, side > 0.5 && afloat == 0.0));
	}
	// Nothing right in front of the eyes, where a block would fill the view.
	float seen = clamp((life - afloat) / 0.7, 0.0, 1.0) * smoothstep(0.8, 2.0 + 8.0 * size, distance(at, CAMERA_POSITION_WORLD));
	vec3 block = size * seen * step(0.0, age) * vec3(1.0, afloat > 0.0 ? 0.45 : 1.0, 1.0);
	VERTEX = (VIEW_MATRIX * vec4(at + VERTEX * block, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	ALBEDO = vec3(0.85, 0.91, 0.93);
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
}
