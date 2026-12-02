shader_type spatial;
// Shared surface shader: flat colour multiplied by the fog-of-war map, plus
// cloud shadows, rain, snow, mist and (for plants) wind.
#include "res://shaders/atmosphere.gdshaderinc"

uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(64.0);
uniform float roughness_value = 0.9;
uniform float glow = 0.0;
// 0 switches weather off (used when photographing icons).
uniform float outdoor = 1.0;
// How far the top of a plant moves in the wind.
uniform float sway = 0.0;

varying vec3 world_pos;
varying float up_facing;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (sway > 0.0) {
		float lift = max(VERTEX.y, 0.0);
		float t = TIME * 1.8 + w.x * 0.45 + w.z * 0.35;
		vec2 push = vec2(sin(t), cos(t * 0.8 + 1.3)) + vec2(sin(t * 2.7), 0.0) * 0.35;
		vec3 shift = vec3(push.x, 0.0, push.y) * sway * lift * lift * (0.35 + atmo_ground.w);
		// Convert the world space push into the model's space.
		VERTEX += (inverse(mat3(MODEL_MATRIX)) * shift);
		w += shift;
	}
	world_pos = w;
	up_facing = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
}

void fragment() {
	float f = texture(fog_tex, world_pos.xz / map_size).r;
	vec3 base = tint.rgb * COLOR.rgb * texture(albedo_tex, UV).rgb;
	float rough = roughness_value;
	float gloss = 0.2;
	vec3 mist = vec3(0.0);
	float veil = 0.0;
	if (outdoor > 0.5) {
		float wet = atmo_ground.x * clamp(up_facing, 0.0, 1.0);
		base *= 1.0 - 0.28 * wet;
		rough = mix(rough, 0.35, wet);
		gloss += 0.15 * wet;
		float grain = texture(atmo_noise, world_pos.xz * 0.19).r;
		float snow = atmo_ground.y * smoothstep(0.45, 0.85, up_facing + (grain - 0.5) * 0.5);
		base = mix(base, vec3(0.78, 0.82, 0.9), snow);
		base *= cloud_shade(world_pos.xz);
		veil = mist_amount(world_pos.xz);
		mist = atmo_mist_color.rgb;
	}
	ALBEDO = base * f * (1.0 - veil);
	ROUGHNESS = rough;
	SPECULAR = gloss * f * (1.0 - veil);
	EMISSION = (base * glow * (1.0 - veil) + mist * veil) * f;
}
