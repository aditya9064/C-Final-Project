#ifdef LAPTOP
#define YARD_FILTER filter_linear_mipmap
#else
#define YARD_FILTER filter_linear_mipmap_anisotropic
#endif
uniform sampler2D grain : source_color, repeat_enable, YARD_FILTER;
uniform sampler2D surface_normal : hint_normal, repeat_enable, YARD_FILTER;
uniform sampler2D roughness_map : repeat_enable, YARD_FILTER;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 tile = ground * 0.33;
	vec3 aggregate = texture(grain, tile).rgb;
	float wear = texture(roughness_map, ground * 0.022 + vec2(0.24, 0.58)).r;
	float patch = smoothstep(0.38, 0.66, wear);
	float wheel_track = 1.0 - smoothstep(0.24, 0.62, abs(abs(ground.y - 1.25) - 0.81));
	// Flush bitumen repairs, with irregular sealant at the edges.
	vec2 repair_pos = mod(ground + vec2(3.1, 4.7), vec2(28.7, 16.3)) - vec2(14.35, 8.15);
	vec2 outline = abs(repair_pos) - vec2(3.6, 1.4);
	float border = max(outline.x, outline.y) + (wear - 0.5) * 0.36;
	float repaired = 1.0 - smoothstep(-0.07, 0.07, border);
	float tar = 1.0 - smoothstep(0.025, 0.095, abs(border));
	float value = dot(aggregate, vec3(0.27, 0.57, 0.16));
	ALBEDO = mix(vec3(value * 0.96, value, value * 1.02), aggregate, 0.13) * mix(0.54, 0.90, patch);
	ALBEDO *= (1.0 - 0.17 * wheel_track) * (1.0 - 0.33 * repaired) * (1.0 - 0.40 * tar);
#ifdef LAPTOP
	ROUGHNESS = 0.72;
#else
	ROUGHNESS = clamp(texture(roughness_map, tile).r * 0.65 + 0.23 + 0.09 * patch - 0.15 * tar, 0.36, 0.97);
	// World X/Z is the tiled road plane. Its top face U follows X, V follows Z.
	NORMAL_MAP = texture(surface_normal, tile).rgb;
	NORMAL_MAP_DEPTH = 0.54;
#endif
}
