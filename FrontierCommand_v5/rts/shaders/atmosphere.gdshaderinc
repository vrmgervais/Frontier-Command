// Weather shared by every outdoor surface. Values are set each frame by
// scripts/view/atmosphere.gd.
global uniform sampler2D atmo_noise : filter_linear_mipmap, repeat_enable;
global uniform vec4 atmo_cloud;  // xy drift in tiles, z cover, w shadow strength
global uniform vec4 atmo_ground; // x wet, y snow, z mist, w wind strength
global uniform vec4 atmo_mist_color : source_color;

// Cloud thickness above a point on the ground. The cloud layer and its shadows
// both use this, so they always match.
float cloud_density(vec2 p) {
	vec2 q = p + atmo_cloud.xy;
	float n = texture(atmo_noise, q * 0.011).r * 0.72 + texture(atmo_noise, q * 0.037 + vec2(0.37)).r * 0.28;
	float edge = mix(0.78, 0.22, atmo_cloud.z);
	return smoothstep(edge, edge + 0.22, n);
}

float cloud_shade(vec2 p) {
	return 1.0 - cloud_density(p) * atmo_cloud.w;
}

// Drifting patches of ground mist, 0 to 1.
float mist_amount(vec2 p) {
	float n = texture(atmo_noise, (p - atmo_cloud.xy * 0.6) * 0.031).r;
	return min(0.7, atmo_ground.z * smoothstep(0.25, 0.8, n));
}
