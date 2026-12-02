shader_type spatial;
render_mode blend_mix;
#include "res://shaders/atmosphere.gdshaderinc"

uniform vec4 deep : source_color = vec4(0.10, 0.30, 0.46, 1.0);
uniform vec4 light : source_color = vec4(0.22, 0.52, 0.66, 1.0);
uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(64.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Expanding rings where raindrops land.
float ripples(vec2 p) {
	float out_value = 0.0;
	for (int i = 0; i < 2; i++) {
		vec2 q = p * 1.6 + vec2(float(i) * 0.5);
		vec2 cell = floor(q);
		float seed = fract(sin(dot(cell, vec2(12.9898, 78.233)) + float(i)) * 43758.5453);
		float age = fract(TIME * 1.1 + seed);
		float d = length(fract(q) - 0.5);
		out_value += smoothstep(0.05, 0.0, abs(d - age * 0.45)) * (1.0 - age);
	}
	return out_value;
}

void fragment() {
	float f = texture(fog_tex, world_pos.xz / map_size).r;
	vec2 p = world_pos.xz;
	float w = sin(p.x * 1.9 + p.y * 0.8 + TIME * 1.2)
		+ sin(p.x * -0.7 + p.y * 2.6 - TIME * 0.9)
		+ sin(p.x * 3.7 - p.y * 1.3 + sin(p.y * 0.9) * 2.0 + TIME * 1.7);
	vec3 color = mix(deep.rgb, light.rgb, smoothstep(0.4, 2.6, w));
	color += vec3(0.35) * ripples(p) * atmo_ground.x;
	color = mix(color, vec3(0.62, 0.72, 0.82), atmo_ground.y * 0.55);
	color *= cloud_shade(p);
	float veil = mist_amount(p);
	ALBEDO = color * f * (1.0 - veil);
	EMISSION = atmo_mist_color.rgb * veil * f;
	ROUGHNESS = 0.25;
	SPECULAR = 0.4 * f * (1.0 - veil);
	ALPHA = 0.88;
}
