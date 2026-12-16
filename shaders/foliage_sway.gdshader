shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Gentle wind sway for trees, bushes, reeds, sails, flags, and clotheslines.
uniform vec4 base_color : source_color = vec4(0.333, 0.478, 0.227, 1.0);
uniform vec4 top_color : source_color = vec4(0.498, 0.608, 0.282, 1.0);
uniform float sway_strength = 0.07;
uniform float sway_speed = 1.65;
uniform vec2 wind_dir = vec2(0.76, 0.65);
uniform float roughness_val = 0.88;

varying float v_height_t;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h_factor = clamp(VERTEX.y * 0.65, 0.0, 1.6);
	v_height_t = clamp(VERTEX.y * 0.55, 0.0, 1.0);
	float phase = dot(wp.xz, vec2(0.7, 0.5)) + TIME * sway_speed;
	float gust = sin(phase) * 0.7 + sin(phase * 1.7 + 1.3) * 0.3;
	vec2 w = normalize(wind_dir) * gust * sway_strength * h_factor;
	VERTEX.x += w.x;
	VERTEX.z += w.y;
}

void fragment() {
	vec3 vc = COLOR.rgb;
	vec3 col = mix(base_color.rgb, top_color.rgb, v_height_t) * vc;
	ALBEDO = col;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
	SPECULAR = 0.15;
}
