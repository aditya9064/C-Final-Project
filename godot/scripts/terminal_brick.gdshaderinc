#ifdef LAPTOP
#define YARD_FILTER filter_linear_mipmap
#else
#define YARD_FILTER filter_linear_mipmap_anisotropic
#endif
uniform sampler2D masonry : source_color, repeat_enable, YARD_FILTER;
uniform sampler2D mortar_normal : hint_normal, repeat_enable, YARD_FILTER;
uniform sampler2D roughness_map : repeat_enable, YARD_FILTER;
uniform sampler2D grime : repeat_enable, filter_linear_mipmap;
varying vec3 position_world;
varying vec3 normal_world;

void vertex() {
	position_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = abs(normal_world);
	float horizontal = n.x > n.z ? -position_world.z * sign(normal_world.x) : position_world.x * sign(normal_world.z);
	vec2 face = n.y > 0.8 ? position_world.xz : vec2(horizontal, -position_world.y);
	vec2 tile = face * 0.57;
	float runoff = texture(grime, vec2(horizontal * 0.21, position_world.y * 0.032)).r;
	float variation = texture(grime, face * 0.053).r;
	float damp = (1.0 - smoothstep(0.12, 1.5 + 1.4 * variation, position_world.y)) * smoothstep(0.34, 0.65, runoff);
	float streak = smoothstep(0.48, 0.72, runoff) * (0.18 + 0.13 * variation);
	vec3 brick = texture(masonry, tile).rgb * vec3(0.91, 0.9, 0.86);
	ALBEDO = brick * (1.0 - streak) * mix(vec3(1), vec3(0.51, 0.57, 0.49), damp);
#ifdef LAPTOP
	ROUGHNESS = 0.83;
#else
	ROUGHNESS = clamp(texture(roughness_map, tile).r + 0.13 - 0.17 * damp, 0.40, 1.0);
	NORMAL_MAP = texture(mortar_normal, tile).rgb;
	NORMAL_MAP_DEPTH = 0.68;
#endif
	SPECULAR = 0.16;
}
