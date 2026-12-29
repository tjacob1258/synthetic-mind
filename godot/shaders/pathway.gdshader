shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
// A link between two nodes. A pulse runs from source to target, leaving a trail
// that fades. INSTANCE_CUSTOM: weight, pulse strength, pulse start time, bow.

uniform float clock = 0.0;
uniform float idle = 0.12;
uniform float travel_time = 0.35;
uniform float trail_time = 1.5;

const float PULSE_WIDTH = 0.18;

varying vec4 state;
varying vec3 tint;

void vertex() {
	state = INSTANCE_CUSTOM;
	tint = COLOR.rgb;
	// Bend sideways, so links in opposite directions do not overlap.
	VERTEX.x += sin(UV.y * PI) * state.w;
}

void fragment() {
	float age = clock - state.z;
	float head = age / travel_time;
	float pulse = clamp(1.0 - abs(UV.y - head) / PULSE_WIDTH, 0.0, 1.0);
	float trail = step(0.0, age) * step(UV.y, head) * exp(-max(age, 0.0) / trail_time);
	ALBEDO = tint * (idle * state.x + state.y * (3.0 * pulse * pulse + 0.5 * trail));
}
