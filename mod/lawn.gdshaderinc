// Lawns and woodland floor after the aerial view. Set into the game's own ground shader by the mod, just before
// the game lays its grass, so that craters, trenches, tracks and weather still fall on top as they always did.
uniform sampler2D ht_lawn : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D ht_turf : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D ht_grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ht_grass_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ht_leaf_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ht_leaf_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float ht_ext = 1240.0;
uniform vec3 ht_green = vec3(0.078, 0.108, 0.030);
uniform float ht_on = 1.0;
float ht_h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ht_ns(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(ht_h(i), ht_h(i + vec2(1, 0)), f.x), mix(ht_h(i + vec2(0, 1)), ht_h(i + vec2(1, 1)), f.x), f.y);
}
void ht_ground(vec2 p, inout vec3 c, inout vec2 g) {
	if (ht_on < 0.5) { return; }
	vec2 uv = p / (2.0 * ht_ext) + 0.5;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float px = max(max(length(dx), length(dy)), 0.002);
	vec3 tone = texture(ht_lawn, uv).rgb * 2.0;
	vec4 k = texture(ht_turf, uv);
	float fine = 1.0 - smoothstep(0.15, 0.9, px);
	float n1 = ht_ns(p * 0.13);
	float n2 = ht_ns(p * 0.9 + 17.0);
	float n3 = ht_ns(p * 4.1 + 5.0);
	// grass: the photograph at two sizes and turns, so that it does not repeat
	const mat2 R = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	vec2 q1 = p / 1.9;
	vec2 q2 = R * p / 5.3;
	vec3 a1 = textureGrad(ht_grass_a, q1, dx / 1.9, dy / 1.9).rgb;
	vec3 a2 = textureGrad(ht_grass_a, q2, R * dx / 5.3, R * dy / 5.3).rgb;
	const vec3 M = vec3(0.1356, 0.2398, 0.0225);
	vec3 blade = mix(a1, a2, 0.4) / M;
	blade = mix(vec3(dot(blade, vec3(0.35, 0.55, 0.10))), blade, 0.45);
	vec3 bn = textureGrad(ht_grass_n, q1, dx / 1.9, dy / 1.9).rgb * 2.0 - 1.0;
	float turf = k.g;
	float rough_ = 1.0 - smoothstep(0.35, 0.85, turf);
	vec3 lawn = ht_green * tone * mix(vec3(1.0), blade, 0.85);
	lawn *= 1.0 + rough_ * ((n1 - 0.5) * 0.30 + (n2 - 0.5) * 0.22 + (n3 - 0.5) * 0.16 * fine);
	// clover and thirsty patches in the yards
	lawn = mix(lawn, lawn * vec3(1.45, 1.08, 0.95), rough_ * smoothstep(0.60, 0.82, ht_ns(p * 0.21 + 41.0) * 0.7 + n2 * 0.3) * 0.55);
	lawn = mix(lawn, lawn * vec3(0.70, 0.92, 0.85), rough_ * smoothstep(0.66, 0.80, ht_ns(p * 0.55 + 71.0)) * 0.6);
	lawn *= mix(vec3(1.0), vec3(1.06, 1.16, 1.02), smoothstep(0.45, 1.0, turf));
	// the mower's stripes: narrow on a lawn, broad on a pitch and a fairway
	float wide = turf < 0.45 ? 1.1 : (turf < 0.68 ? 4.5 : (turf < 0.80 ? 5.0 : 1.8));
	float an = texelFetch(ht_turf, ivec2(uv * vec2(textureSize(ht_turf, 0))), 0).a * 3.14159265;
	if (turf < 0.45) { an = ht_h(floor(p / 34.0)) > 0.5 ? 0.0 : 1.5707963; }
	vec2 across = vec2(-sin(an), cos(an));
	float w = dot(p, across) / wide;
	float soft = clamp(px / wide * 1.5, 0.04, 0.5);
	float saw = abs(fract(w * 0.5) - 0.5) * 2.0;
	float stripe = (smoothstep(0.5 - soft, 0.5 + soft, saw) - 0.5) * (1.0 - smoothstep(0.25, 0.8, px / wide));
	lawn *= 1.0 + stripe * mix(0.075 * smoothstep(0.40, 0.70, n1), 0.22, smoothstep(0.45, 0.6, turf));
	vec2 lg = bn.xy / max(bn.z, 0.3) * 0.75 * fine + vec2(across.x, -across.y) * stripe * 0.10;

	// leaves: a scatter under a lone tree, a floor of them in the woods
	vec2 q3 = (p + vec2(n1, n2) * 1.5) / 2.3;
	vec3 lf = textureGrad(ht_leaf_a, q3, dx / 2.3, dy / 2.3).rgb;
	vec3 ln_ = textureGrad(ht_leaf_n, q3, dx / 2.3, dy / 2.3).rgb * 2.0 - 1.0;
	float lum = dot(lf, vec3(0.3, 0.5, 0.2));
	float amt = clamp(k.r + (n2 - 0.5) * 0.45 * k.r + (n3 - 0.5) * 0.25 * k.r, 0.0, 1.0);
	float single = mix(0.62, smoothstep(0.11, 0.19, lum), fine);
	vec3 autumn = mix(vec3(1.40, 0.92, 0.26), vec3(1.15, 1.02, 0.28), smoothstep(0.35, 0.65, n1));
	vec3 fallen = lf * mix(vec3(1.0), autumn, 0.9) * 0.95;
	lawn = mix(lawn, fallen, single * smoothstep(0.05, 0.50, amt) * 0.85);
	float floor_ = smoothstep(0.52, 0.80, amt);
	vec3 wood = lf * mix(vec3(1.0), autumn, 0.75) * (0.55 + 0.4 * n2);
	wood = mix(wood, ht_green * vec3(0.55, 0.75, 0.6) * blade, smoothstep(0.58, 0.75, ht_ns(p * 0.35 + 90.0)) * 0.5);
	lawn = mix(lawn, wood, floor_);
	lg = mix(lg, ln_.xy / max(ln_.z, 0.3) * 0.9 * fine, max(floor_, single * smoothstep(0.1, 0.5, amt) * 0.6));

	// worn through to the earth; and the sand of a bunker
	float b = k.b + (n2 - 0.5) * 0.35 * step(0.02, k.b) + (n3 - 0.5) * 0.30 * step(0.02, k.b);
	float worn = smoothstep(0.30, 0.62, b);
	vec3 earth = vec3(0.105, 0.078, 0.050) * (0.75 + 0.5 * n3) * mix(1.0, lum / 0.115, 0.35 * fine);
	vec3 bunker = vec3(0.40, 0.34, 0.24) * (0.92 + 0.16 * n3);
	earth = mix(earth, bunker, smoothstep(0.7, 0.9, k.b) * smoothstep(0.8, 0.95, turf));
	c = mix(lawn, earth, worn * 0.85);
	g = lg * (1.0 - 0.6 * worn);
}
