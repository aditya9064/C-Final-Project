shader_type spatial;

uniform sampler2D workshop : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D dirt : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 world_pos;
varying vec3 world_normal;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec2 wall = vec2(abs(world_normal.x) > 0.5 ? world_pos.z : world_pos.x, world_pos.y);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 reflected = reflect(-eye, normalize(world_normal));
	float mottling = texture(dirt, wall * vec2(0.31, 0.23)).r;
	float run = texture(dirt, wall * vec2(1.7, 0.065)).r;
	// Small variations in each old pane and grime collecting on the wire glass.
	float pane = fract(sin(dot(floor(wall * vec2(1.25, 1.1)), vec2(19.17, 73.21))) * 3948.4);
	float film = smoothstep(0.45, 0.79, 0.58 * run + 0.42 * mottling);
	float horizon = smoothstep(-0.03, 0.34, reflected.y + (mottling - 0.5) * 0.065);
	// Project a view through the panes onto a photographed workshop. Parallel
	// sight lines shift across the room as the player walks along the facade.
	vec3 inward = -eye;
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), normalize(world_normal)) + vec3(0.0001, 0.0, 0.0));
	vec3 room = vec3(dot(inward, right), inward.y, -dot(inward, normalize(world_normal)));
	room.x += (fract((wall.x + 2.0) / 8.5) - 0.5) * 0.82;
	room.y += (wall.y - 3.0) * 0.065;
	room = normalize(room);
	vec2 pano = vec2(0.54 + atan(room.x, room.z) / TAU, acos(clamp(room.y, -1.0, 1.0)) / PI);
	vec3 interior = texture(workshop, pano).rgb * vec3(0.54, 0.63, 0.62) * (0.78 + 0.34 * pane);
	ALBEDO = mix(interior, vec3(0.12, 0.135, 0.125), film * 0.64);
	EMISSION = interior * 0.25;
	ROUGHNESS = mix(0.35, 0.68, film);
	METALLIC = 0.06;
	SPECULAR = 0.24 + 0.10 * horizon;
}
