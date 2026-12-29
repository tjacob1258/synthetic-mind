shader_type spatial;
// A glowing node. All timing happens here, so scripts only run when something
// changes. INSTANCE_CUSTOM holds two (level, start time) pairs: the glow that
// is ending and the one that replaces it, which may start in the future.

uniform float clock = 0.0;
uniform float brightness = 1.6;
uniform float idle = 0.1;
// Seconds for a glow to fade to 37%. 0 keeps it until it is replaced.
uniform float fade_time = 0.0;

varying float level;
varying vec3 tint;

float glow(vec2 pulse) {
	float age = clock - pulse.y;
	float fade = fade_time > 0.0 ? exp(-max(age, 0.0) / fade_time) : 1.0;
	return pulse.x * smoothstep(0.0, 0.12, age) * fade;
}

void vertex() {
	float before = glow(INSTANCE_CUSTOM.xy);
	float after = glow(INSTANCE_CUSTOM.zw);
	level = fade_time > 0.0
			? max(before, after)
			: mix(before, after, smoothstep(0.0, 0.12, clock - INSTANCE_CUSTOM.w));
	tint = COLOR.rgb;
	VERTEX *= 1.0 + 0.25 * level;
}

void fragment() {
	ALBEDO = tint * 0.3;
	ROUGHNESS = 0.45;
	METALLIC = 0.1;
	EMISSION = tint * (idle + brightness * level);
}
