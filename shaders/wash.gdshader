shader_type spatial;
render_mode skip_vertex_transform;
#include "res://shaders/sea.gdshaderinc"

// White water in flight and afloat. Wash.put() packs how each block starts into its transform: its speed; its size,
// how long it flies and how long it floats; when; and from where.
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
		// The sea is kept out of a boat, so what floats on it must be too.
		for (int n = 0; n < boat_count; n++) {
			size *= aboard(n, at) ? 0.0 : 1.0;
		}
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
