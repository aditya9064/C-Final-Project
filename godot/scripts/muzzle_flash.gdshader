shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float petals = 0.53 + 0.24 * cos(5.0 * atan(p.y, p.x) + 0.7);
	float flame = 1.0 - smoothstep(petals * 0.35, petals, r);
	float core = 1.0 - smoothstep(0.02, 0.29, r);
	ALBEDO = mix(vec3(1.0, 0.36, 0.06), vec3(1.0, 0.95, 0.70), core) * 2.2;
	ALPHA = flame;
}
