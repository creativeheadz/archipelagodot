shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Archipelago Lantern Diorama Terrain Shader
// Seamless height, slope, forest-floor, geological deposit, yard wear & road blending.
// ZERO visible tile grid — painted warm earthy palette (Design Bible Section 5 & 11).

uniform sampler2D splat_tex : filter_linear, repeat_disable;      // R=dirt_road, G=cobble_road, B=yard_wear, A=forest_floor
uniform sampler2D deposit_tex : filter_linear, repeat_disable;    // R=stone, G=iron, B=salt, A=explored
uniform vec2 map_size = vec2(72.0, 56.0);

vec3 srgb(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

// Exact Design Bible Palette (sRGB values converted via srgb() in fragment)
const vec3 COL_WET_SAND     = vec3(0.725, 0.651, 0.486); // #B9A67C
const vec3 COL_SAND         = vec3(0.851, 0.780, 0.604); // #D9C79A
const vec3 COL_MEADOW       = vec3(0.486, 0.604, 0.306); // #7C9A4E
const vec3 COL_SUN_MEADOW   = vec3(0.639, 0.659, 0.384); // #A3A862
const vec3 COL_PASTURE      = vec3(0.369, 0.498, 0.247); // #5E7F3F
const vec3 COL_FOREST_FLOOR = vec3(0.294, 0.369, 0.212); // #4B5E36
const vec3 COL_LOAM         = vec3(0.541, 0.420, 0.290); // #8A6B4A
const vec3 COL_DRY_PATH     = vec3(0.651, 0.541, 0.388); // #A68A63
const vec3 COL_COBBLE       = vec3(0.490, 0.478, 0.451); // #7D7A73
const vec3 COL_FIELDSTONE   = vec3(0.557, 0.541, 0.502); // #8E8A80
const vec3 COL_CLIFF_SLATE  = vec3(0.435, 0.451, 0.467); // #6F7377
const vec3 COL_IRON_RUST    = vec3(0.560, 0.330, 0.220); // Geological iron vein
const vec3 COL_SALT_FLAT    = vec3(0.840, 0.855, 0.840); // Weathered salt pan

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p *= 2.07;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv_map = clamp(v_world_pos.xz / map_size, vec2(0.001), vec2(0.999));
	vec4 splat = texture(splat_tex, uv_map);
	vec4 dep = texture(deposit_tex, uv_map);

	float h = v_world_pos.y;
	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);

	// Soft painterly macro & micro variation (stays within ~15% tonal band)
	float macro_n = fbm(v_world_pos.xz * 0.16);
	float med_n = fbm(v_world_pos.xz * 0.65);
	float detail_n = vnoise(v_world_pos.xz * 3.8);

	// Base coastal sand -> lush pasture -> warm meadow -> high dry meadow
	vec3 grass_col = mix(COL_PASTURE, COL_MEADOW, smoothstep(0.25, 0.72, macro_n));
	grass_col = mix(grass_col, COL_SUN_MEADOW, smoothstep(0.95, 1.85, h) * 0.65 + smoothstep(0.62, 0.9, macro_n) * 0.35);

	// Forest floor shade under woods
	grass_col = mix(grass_col, COL_FOREST_FLOOR, clamp(splat.a * 0.82, 0.0, 0.85));

	// Beach band near sea level
	vec3 beach_col = mix(COL_WET_SAND, COL_SAND, smoothstep(-0.08, 0.14, h));
	float sand_mask = 1.0 - smoothstep(0.16, 0.42 + (med_n - 0.5) * 0.14, h);
	vec3 col = mix(grass_col, beach_col, sand_mask);

	// Underwater seabed darkening so water depth reads naturally
	if (h < 0.0) {
		col = mix(COL_WET_SAND * 0.72, vec3(0.16, 0.25, 0.28), clamp(-h * 0.85, 0.0, 1.0));
	}

	// Steep rock slopes & high ridge stone (mountains are terrain, never cones!)
	float rock_mask = smoothstep(0.20, 0.44, slope + max(0.0, h - 1.95) * 0.28 + (med_n - 0.5) * 0.12);
	vec3 rock_col = mix(COL_CLIFF_SLATE, COL_FIELDSTONE, med_n * 0.6 + detail_n * 0.2);
	// Subtle highland cap on tallest peaks
	rock_col = mix(rock_col, vec3(0.76, 0.78, 0.79), smoothstep(2.95, 3.65, h) * (1.0 - slope * 1.4));
	col = mix(col, rock_col, clamp(rock_mask, 0.0, 1.0));

	// Geological resource veins (stone outcrops, rusty iron ore, white salt flats)
	col = mix(col, mix(COL_FIELDSTONE, COL_CLIFF_SLATE, detail_n * 0.5), clamp(dep.r * 0.85, 0.0, 0.85));
	col = mix(col, mix(COL_CLIFF_SLATE, COL_IRON_RUST, 0.45 + med_n * 0.4), clamp(dep.g * 0.88, 0.0, 0.88));
	col = mix(col, mix(COL_SAND, COL_SALT_FLAT, 0.65 + detail_n * 0.25), clamp(dep.b * 0.85, 0.0, 0.85));

	// Organic building yards & trodden earth (replaces grey paving plinth slabs!)
	float yard_noise = (med_n - 0.5) * 0.20;
	float yard_mask = smoothstep(0.24, 0.78, splat.b + yard_noise);
	vec3 yard_col = mix(COL_LOAM * 0.92, COL_DRY_PATH, 0.55 + med_n * 0.30);
	col = mix(col, yard_col, yard_mask * 0.62);

	// Crisp, warm trodden Dirt Roads (rich dark-loam border + compacted earthen crown + micro gravel;
	// reads clearly on meadow grass, sunlit hills, yards, AND cream coastal sand!)
	float dirt_n = splat.r + (med_n - 0.5) * 0.11;
	float dirt_verge = smoothstep(0.16, 0.42, dirt_n);
	float dirt_core = smoothstep(0.38, 0.72, dirt_n);
	float pebble = smoothstep(0.70, 0.94, vnoise(v_world_pos.xz * 11.0));
	float rut = smoothstep(0.30, 0.55, splat.r) * (1.0 - smoothstep(0.55, 0.80, splat.r));
	vec3 dirt_verge_col = COL_LOAM * 0.64; // rich damp earth border stands out against beach sand & grass
	vec3 dirt_center_col = mix(COL_LOAM * 0.82, COL_DRY_PATH * 0.94, 0.38 + detail_n * 0.36);
	dirt_center_col = mix(dirt_center_col, COL_LOAM * 0.60, rut * 0.48);
	dirt_center_col = mix(dirt_center_col, COL_FIELDSTONE * 0.95, pebble * 0.24);
	vec3 dirt_col = mix(dirt_verge_col, dirt_center_col, dirt_core);
	col = mix(col, dirt_col, dirt_verge * 0.96);

	// Interlocking Cobbled Roads with procedural cobble pattern & dressed curb edge
	float cobble_n = splat.g + (detail_n - 0.5) * 0.06;
	float cobble_curb = smoothstep(0.20, 0.42, cobble_n);
	float cobble_mask = smoothstep(0.36, 0.66, cobble_n);
	vec2 cp = v_world_pos.xz * 4.5;
	vec2 ci = floor(cp);
	vec2 cf = fract(cp + vec2(mod(ci.y, 2.0) * 0.5, 0.0));
	float stone_edge = smoothstep(0.06, 0.16, cf.x) * smoothstep(0.06, 0.16, 1.0 - cf.x)
		* smoothstep(0.08, 0.18, cf.y) * smoothstep(0.08, 0.18, 1.0 - cf.y);
	float stone_tone = 0.88 + 0.22 * hash21(ci);
	vec3 cobble_col = mix(COL_LOAM * 0.68, COL_COBBLE * stone_tone, stone_edge);
	col = mix(col, COL_FIELDSTONE * 0.72, cobble_curb * 0.92);
	col = mix(col, cobble_col, cobble_mask * 0.96);

	// Gentle painterly tonal modulation & micro roughness
	col *= 0.94 + 0.12 * med_n;

	// Soft coastal chart fog tint for unexplored outer archipelago edges
	float fog_unexplored = 1.0 - smoothstep(0.15, 0.85, dep.a);
	col = mix(col, col * 0.62 + vec3(0.10, 0.13, 0.16), fog_unexplored * 0.55);

	// Convert sRGB palette mix to Godot 4 linear PBR ALBEDO!
	ALBEDO = srgb(col);
	ROUGHNESS = mix(0.92, 0.42, smoothstep(0.06, -0.05, h)); // wet sand near waterline gets soft sheen
	ROUGHNESS = mix(ROUGHNESS, 0.84, cobble_mask);
	METALLIC = 0.0;
	SPECULAR = 0.22;
}
