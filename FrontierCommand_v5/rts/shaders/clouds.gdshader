shader_type spatial;
// Translucent cloud layer high above the map.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/atmosphere.gdshaderinc"

uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(64.0);
uniform vec4 color : source_color = vec4(1.0);
// Where this layer sits relative to the shadow it casts (follows the sun).
uniform vec2 slant = vec2(0.0);
uniform float opacity = 0.3;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 ground = world_pos.xz - slant;
	float d = cloud_density(ground);
	float wisp = texture(atmo_noise, (ground + atmo_cloud.xy * 1.35) * 0.09).r;
	float puff = d * smoothstep(0.15, 0.85, wisp + d * 0.35);
	float seen = texture(fog_tex, clamp(ground / map_size, 0.0, 1.0)).r;
	// Fade out near the camera so zooming in is never blocked.
	float near_fade = smoothstep(5.0, 20.0, -VERTEX.z);
	ALBEDO = color.rgb;
	ALPHA = puff * opacity * near_fade * mix(0.2, 1.0, seen);
}
