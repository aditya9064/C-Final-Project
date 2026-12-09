shader_type spatial;
render_mode vertex_lighting, specular_disabled;
uniform sampler2D photograph : source_color, repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tiles = 0.4;
void vertex() {
	vec3 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = MODEL_NORMAL_MATRIX * NORMAL;
	vec3 a = abs(n);
	// Project the original tiling photograph once per vertex on these hard-edged yard fittings.
	if (a.y > max(a.x, a.z)) UV = vec2(p.x, p.z * sign(n.y)) * tiles;
	else if (a.x > a.z) UV = vec2(-p.z * sign(n.x), -p.y) * tiles;
	else UV = vec2(p.x * sign(n.z), -p.y) * tiles;
}
void fragment() {
	ALBEDO = texture(photograph, UV).rgb * tint.rgb;
	ROUGHNESS = 0.85;
}
