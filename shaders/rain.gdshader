shader_type spatial;
render_mode world_vertex_coords, unshaded, cull_disabled, shadows_disabled;

// Streaks that fall through a box around the camera and come in again at the top.
uniform float amount : hint_range(0.0, 1.0);
uniform vec3 light : source_color;
uniform float count;
global uniform vec4 wind; // direction x, z, speed at the camera, time

const vec3 BOX = vec3(26.0, 16.0, 26.0);
const float FALL = 11.0; // m/s

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	float id = float(INSTANCE_ID);
	vec3 local = VERTEX - MODEL_MATRIX[3].xyz;
	vec2 slant = wind.xy * wind.z * 0.55 / FALL;
	float speed = FALL * mix(0.85, 1.15, hash(id + 0.7));
	vec3 at = vec3(hash(id), hash(id + 0.31), hash(id + 0.62)) * BOX;
	at.y -= fract(wind.w * speed / BOX.y) * BOX.y;
	// Blown along as it falls, so a streak lies on its own path.
	at.xz -= slant * at.y;
	vec3 eye = CAMERA_POSITION_WORLD;
	at = mod(at - eye, BOX) - BOX * 0.5;
	float far = length(at);
	local.xz *= 1.0 + far * 0.12;
	local.xz -= slant * local.y;
	local *= step(id / count, amount) * step(1.2, far);
	VERTEX = eye + at + local;
}

void fragment() {
	ALBEDO = light;
	ALPHA = 0.27;
}
