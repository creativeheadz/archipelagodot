shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Archipelago Lantern Diorama Ocean & Coastline Shader (Design Bible Section 12)
// Depth color ramp: Shallows -> Shelf -> Sea -> Deep + animated shoreline foam + wind waves.

uniform sampler2D depth_tex : filter_linear, repeat_disable; // R = normalized island elevation (-2.5..3.5 mapped 0..1)
uniform vec2 map_size = vec2(72.0, 56.0);
uniform vec2 wind_dir = vec2(0.76, 0.65);
uniform float wind_strength = 1.0;

vec3 srgb(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

const vec3 COL_SHALLOWS = vec3(0.310, 0.639, 0.631); // #4FA3A1
const vec3 COL_SHELF    = vec3(0.184, 0.498, 0.557); // #2F7F8E
const vec3 COL_SEA      = vec3(0.122, 0.337, 0.451); // #1F5673
const vec3 COL_DEEP     = vec3(0.090, 0.239, 0.341); // #173D57
const vec3 COL_FOAM     = vec3(0.918, 0.949, 0.925); // #EAF2EC

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float wave_height(vec2 p, float t) {
	vec2 d1 = normalize(wind_dir);
	vec2 d2 = vec2(-d1.y, d1.x) * 0.6 + d1 * 0.8;
	float w = sin(dot(p, d1) * 0.95 + t * 1.45) * 0.032;
	w += sin(dot(p, d2) * 1.55 - t * 1.15) * 0.018;
	w += (vnoise(p * 0.45 + d1 * t * 0.35) - 0.5) * 0.025;
	return w * wind_strength;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME;
	float h = wave_height(wp.xz, t);
	VERTEX.y += h;
	// Finite difference wave normal for sunlit specular ripples
	float eps = 0.25;
	float hx = wave_height(wp.xz + vec2(eps, 0.0), t);
	float hz = wave_height(wp.xz + vec2(0.0, eps), t);
	NORMAL = normalize(vec3(h - hx, eps * 1.6, h - hz));
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv_map = clamp(v_world_pos.xz / map_size, vec2(0.001), vec2(0.999));
	// Decode terrain elevation encoded as (elev + 2.6) / 6.6
	float enc = texture(depth_tex, uv_map).r;
	float seabed_y = enc * 6.6 - 2.6;
	float water_depth = max(0.0, -seabed_y);

	// Color ramp by real depth
	vec3 col = mix(COL_SHALLOWS, COL_SHELF, smoothstep(0.05, 0.55, water_depth));
	col = mix(col, COL_SEA, smoothstep(0.45, 1.35, water_depth));
	col = mix(col, COL_DEEP, smoothstep(1.25, 2.35, water_depth));

	// Subtle animated surface caustics/shimmer in shallows
	vec2 drift = normalize(wind_dir) * TIME * 0.28;
	float rip1 = vnoise(v_world_pos.xz * 1.4 + drift);
	float rip2 = vnoise(v_world_pos.xz * 2.6 - drift * 0.7);
	float shimmer = (rip1 + rip2) * 0.5;
	col += vec3(0.03, 0.05, 0.04) * (shimmer - 0.5) * (1.0 - smoothstep(0.2, 1.2, water_depth));

	// Animated shoreline foam lapping gently onto beaches & rocks
	float swell = sin(water_depth * 14.0 - TIME * 2.1 + rip1 * 3.2) * 0.5 + 0.5;
	float edge_foam = smoothstep(0.26, 0.02, water_depth) * (0.58 + 0.42 * swell);
	float secondary_line = smoothstep(0.46, 0.24, water_depth) * smoothstep(0.06, 0.22, water_depth) * smoothstep(0.62, 0.88, swell) * 0.55;
	float foam = clamp(edge_foam + secondary_line, 0.0, 0.92);
	col = mix(col, COL_FOAM, foam);

	// Fresnel gentle sky glaze at glancing angles
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 3.5);
	col = mix(col, vec3(0.58, 0.70, 0.82), fresnel * 0.24 * (1.0 - foam));

	ALBEDO = srgb(col);
	ALPHA = clamp(smoothstep(0.0, 0.12, water_depth) * 0.90 + foam * 0.82 + 0.10, 0.0, 0.97);
	ROUGHNESS = mix(0.16, 0.68, foam);
	SPECULAR = mix(0.58, 0.14, foam);
	METALLIC = 0.04;
}
