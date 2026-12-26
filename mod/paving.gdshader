shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
// paint: R asphalt, B driveways, A water, each a distance to its edge (+-8 m); G how pale the paving is in the aerial photo
// lanes: R sidewalks (+-8 m), G offset from the middle of the road or aisle (+-10 m), B distance along it, A kind*32 + lanes*4
uniform sampler2D paint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D lanes : filter_linear, repeat_disable;
uniform sampler2D worn_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float worn_mean = 0.198;
uniform float crack_mean = 0.027;
uniform float dark = 0.030;
uniform float light = 0.110;
uniform float ext = 1240.0;
varying vec3 wp;
// the game's own list of craters, handed to us as to its ground: see crater_field.gd
uniform float crater_half = 1118.8;
uniform float crater_active = 0.0;
uniform float crater_cell_n = 256.0;
uniform sampler2D crater_cells : hint_default_black, filter_nearest, repeat_disable;
uniform sampler2D crater_list : hint_default_black, filter_nearest, repeat_disable;
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ns(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}
// x: how far the ground shows, y: how scorched the paving is, z: how far it is torn up to bare earth
vec3 holes(vec2 at) {
	vec2 cell = (at / (crater_half * 2.0) + 0.5) * crater_cell_n;
	if (any(lessThan(cell, vec2(0.0))) || any(greaterThanEqual(cell, vec2(crater_cell_n)))) { return vec3(0.0); }
	vec4 head = texelFetch(crater_cells, ivec2(cell), 0);
	int n = min(int(head.b * 255.0 + 0.5), 24);
	int off = int(head.r * 255.0 + 0.5) + int(head.g * 255.0 + 0.5) * 256;
	vec3 o = vec3(0.0);
	for (int i = 0; i < n; i++) {
		vec4 c = texelFetch(crater_list, ivec2((off + i) % 256, (off + i) / 256), 0);
		vec2 d = at - c.xy;
		float r = max(c.z, 0.1);
		float q = length(d) / r;
		if (q > 1.6) { continue; }
		float seed = fract(c.w) * 40.0;
		q += (ns(d / r * 3.0 + seed) - 0.5) * 0.34 + (ns(d * 2.6 + seed) - 0.5) * 0.22;
		o.x = max(o.x, 1.0 - smoothstep(0.58, 0.72, q));
		o.z = max(o.z, 1.0 - smoothstep(0.92, 0.98, q));
		o.y = max(o.y, 1.0 - smoothstep(0.9, 1.45, q));
	}
	return o;
}
// how much of a pixel a painted line covers; d from its middle, w half its width
float ln(float d, float w, float px) { return clamp((d + w) / px + 0.5, 0.0, 1.0) - clamp((d - w) / px + 0.5, 0.0, 1.0); }
float grid(vec2 p, float cell, float w, float px) {
	vec2 g = abs(fract(p / cell + 0.5) - 0.5) * cell;
	return max(ln(g.x, w, px), ln(g.y, w, px));
}
// long cracks sealed with tar: they run one way, wander a little, and stop
float seam(vec2 p, float gap, float seed, float px) {
	float u = p.x + (ns(vec2(p.y * 0.16, seed)) - 0.5) * 2.6 + (ns(vec2(p.y * 0.9, seed + p.x * 0.05)) - 0.5) * 0.7 + (ns(p * 3.1 + seed) - 0.5) * 0.12;
	float i = floor(u / gap);
	float d = (fract(u / gap) - 0.5) * gap + (h2(vec2(i, seed)) - 0.5) * gap * 0.7;
	float on = smoothstep(0.50, 0.56, ns(vec2(p.y * 0.075, i * 7.3 + seed)));
	return ln(d, 0.025 + 0.025 * ns(vec2(p.y * 0.7, i)), px) * on;
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wp.xz;
	vec2 uv = p / (2.0 * ext) + 0.5;
	float px = max(length(fwidth(p)) * 0.7, 0.01);
	vec4 t = texture(paint, uv);
	vec4 l = textureLod(lanes, uv, 0.0);
	float as = (t.r - 0.5) * 16.0;
	float dr = (t.b - 0.5) * 16.0;
	float wk = (l.r - 0.5) * 16.0;
	float wat = (t.a - 0.5) * 16.0;
	if (max(max(as, dr), max(wk, wat)) < -1.2 - px) { discard; }
	float n = ns(p * 0.35) * 0.6 + ns(p * 2.3) * 0.4;
	float near = 1.0 - smoothstep(0.12, 0.5, px);
	float mid = 1.0 - smoothstep(0.5, 1.6, px);
	float sp = max(px, 0.05);
	float aw = smoothstep(-0.8, 0.3, wat + (n - 0.5) * 0.8);
	// a kerb runs along the asphalt, and lies flush where a drive comes in
	float flush = smoothstep(-0.9, -0.2, dr);
	float kerb_w = 0.17 * (1.0 - flush);
	float ar = clamp((as + kerb_w) / sp + 0.5, 0.0, 1.0);
	float ad = clamp((dr + (n - 0.5) * 0.12) / sp + 0.5, 0.0, 1.0);
	float ak = clamp(wk / sp + 0.5, 0.0, 1.0);

	// --- the surface, from two photographs of asphalt
	float pale = smoothstep(0.33, 0.80, t.g);
	vec2 q = p + vec2(ns(p * 0.05), ns(p * 0.05 + 9.0)) * 3.0;
	vec3 ta = texture(worn_a, p / 2.6).rgb / worn_mean;
	vec3 tb = texture(worn_a, mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80)) * p / 7.1).rgb / worn_mean;
	vec3 tex = mix(ta, tb, 0.45);
	vec3 tn = texture(worn_n, p / 2.6).rgb * 2.0 - 1.0;
	vec3 ca = texture(crack_a, q / 4.3).rgb / crack_mean;
	vec3 cn = texture(crack_n, q / 4.3).rgb * 2.0 - 1.0;
	float broken = smoothstep(0.56, 0.74, ns(p * 0.07 + 31.0) * 0.7 + ns(p * 0.4) * 0.3) * (0.35 + 0.65 * pale);
	tex = mix(tex, ca, broken * 0.85);
	tn = mix(tn, cn, broken);
	tex = mix(vec3(1.0), tex, mix(0.35, 1.0, mid));
	float body = mix(dark, light, pale) * (0.86 + 0.28 * n);
	vec3 tint = mix(vec3(0.97, 0.99, 1.04), vec3(1.03, 1.0, 0.95), pale);
	vec3 asph = body * tint * tex;
	vec3 drv = asph;
	// squares cut out and filled again, darker than what is round them
	vec2 cell = floor(p / 11.0);
	float r0 = h2(cell + 3.7);
	vec2 at = (fract(p / 11.0) - 0.5) * 11.0 - (vec2(h2(cell + 1.3), h2(cell + 8.1)) - 0.5) * 5.0;
	vec2 sz = vec2(0.6 + 1.9 * h2(cell + 5.5), 0.5 + 1.1 * h2(cell + 2.2));
	float sq = max(abs(at.x) - sz.x, abs(at.y) - sz.y) + (ns(p * 3.0) - 0.5) * 0.12;
	float patch_ = clamp(-sq / sp + 0.5, 0.0, 1.0) * step(0.86, r0) * step(0.25, as);
	asph = mix(asph, dark * 1.15 * tex, patch_ * 0.75);
	// tar run into the long cracks
	float tar = max(max(seam(p, 7.5, 0.0, sp), seam(p.yx, 12.0, 40.0, sp)), seam(mat2(vec2(0.93, 0.37), vec2(-0.37, 0.93)) * p, 23.0, 80.0, sp));
	tar *= smoothstep(0.30, 0.62, pale) * step(0.3, as) * mid;
	asph = mix(asph, vec3(0.013, 0.013, 0.014), tar * 0.7);

	// --- paint and wear by the lane
	int code = int(texelFetch(lanes, ivec2(uv * vec2(textureSize(lanes, 0))), 0).a * 255.0 + 0.5);
	int kind = code / 32;
	float cnt = float((code % 32) / 4);
	float off = (l.g - 0.5) * 20.0;
	const float LW = 3.35;
	float rub = 0.62 + 0.38 * smoothstep(0.25, 0.6, ns(p * 1.7) * 0.6 + ns(p * 7.0) * 0.4);
	vec3 white = vec3(0.42, 0.42, 0.40);
	vec3 yellow = vec3(0.46, 0.29, 0.035);
	if (kind == 1 || kind == 2) {
		float half_ = cnt * LW * 0.5;
		float x = (off + half_) / LW;
		float k = floor(x + 0.5);
		float d = (x - k) * LW;
		float in_lane = step(abs(off), half_);
		float wheel = exp(-pow((abs((fract(x) - 0.5) * LW) - 0.85) / 0.30, 2.0));
		float drip = exp(-pow((fract(x) - 0.5) * LW / 0.35, 2.0));
		asph *= 1.0 - in_lane * (0.16 * wheel + 0.10 * drip) * (0.5 + 0.5 * n);
		float yel = 0.0;
		float wht = 0.0;
		if (kind == 1 && abs(off) < 0.6) {
			yel = max(ln(off - 0.15, 0.055, sp), ln(off + 0.15, 0.055, sp));
		} else if (k > 0.5 && k < cnt - 0.5) {
			wht = ln(d, 0.06, sp) * clamp((l.b - 0.75) * 6.0 / sp + 0.5, 0.0, 1.0);
		} else {
			float e = ln(abs(off) - half_, 0.06, sp) * step(0.35, as);
			if (kind == 2 && off < 0.0) { yel = e; } else { wht = e; }
		}
		asph = mix(asph, white, wht * rub);
		asph = mix(asph, yellow, yel * rub);
	} else if (kind == 3) {
		float a = abs(off);
		float bay = smoothstep(3.35, 3.45, a) * (1.0 - smoothstep(8.6, 8.7, a));
		float along = abs(l.b - 0.5) * 2.7;
		asph = mix(asph, white, ln(along, 0.05, sp) * bay * step(0.45, as) * rub * 0.9);
		float oil = exp(-dot(vec2(1.35 - along, a - 6.4), vec2(1.35 - along, a - 6.4)) / 0.5) * smoothstep(0.35, 0.7, n);
		asph = mix(asph, vec3(0.010), oil * 0.55);
	}
	// leaves and grit gather along the edge
	float grit = (1.0 - smoothstep(0.2, 1.5, as)) * smoothstep(0.35, 0.75, n);
	asph = mix(asph, vec3(0.070, 0.055, 0.036), grit * 0.35);

	// --- concrete: kerb and gutter, sidewalks, the paler drives
	float speck = 0.90 + 0.20 * ns(p * 14.0);
	vec3 conc = vec3(0.205, 0.198, 0.180) * (0.78 + 0.36 * n) * mix(1.0, speck, mid);
	vec3 walk = conc * (1.0 - 0.55 * grid(p, 1.5, 0.012, sp) * near);
	float is_conc = smoothstep(0.62, 0.70, t.g);
	vec3 cdrv = conc * mix(0.85, 1.1, smoothstep(0.65, 0.85, t.g)) * (1.0 - 0.5 * grid(p + 0.7, 3.0, 0.014, sp) * near);
	float stain = smoothstep(0.62, 0.80, ns(p * 0.6 + 12.0)) * 0.25;
	drv = mix(drv, cdrv * (1.0 - stain), is_conc);
	float gutter = (1.0 - smoothstep(0.42, 0.42 + sp, as)) * (1.0 - flush);
	float top = (1.0 - smoothstep(0.0, sp, as)) * (1.0 - flush);
	vec3 edge = conc * (0.72 + 0.38 * top);
	edge *= 1.0 - 0.55 * ln(as - 0.03, 0.035, sp) * (1.0 - flush);
	asph = mix(asph, edge, gutter * mix(0.55, 0.95, mid));

	vec3 c = walk;
	float al = ak;
	c = mix(c, drv, ad); al = max(al, ad);
	c = mix(c, vec3(0.05, 0.075, 0.07), aw * (1.0 - ak)); al = max(al, aw);
	c = mix(c, asph, ar); al = max(al, ar);
	float bump = max(ar * (1.0 - gutter), ad * (1.0 - is_conc)) * (0.35 + 0.65 * broken) * mid;
	vec3 push = vec3(tn.x, 0.0, -tn.y) * bump * 0.8;
	// the face of the kerb leans to the road
	if (near > 0.01 && abs(as) < 0.5) {
		float e = 0.7 / ext * 0.5;
		vec2 g = vec2(texture(paint, uv + vec2(e, 0.0)).r - texture(paint, uv - vec2(e, 0.0)).r, texture(paint, uv + vec2(0.0, e)).r - texture(paint, uv - vec2(0.0, e)).r);
		g /= max(length(g), 0.0001);
		push += vec3(g.x, 0.0, g.y) * ln(as - 0.03, 0.05, sp) * 1.1 * (1.0 - flush) * near;
	}
	if (crater_active > 0.0 && al > 0.01) {
		vec3 hole = holes(p) * (1.0 - aw * (1.0 - ar));
		// under the road is its bed of earth and broken stone, not the turf the ground has here
		float lump = ns(p * 5.0);
		vec3 bed = mix(vec3(0.012, 0.009, 0.006), vec3(0.034, 0.027, 0.020), lump * lump);
		bed = mix(bed, c * 0.6, step(0.66, ns(p * 3.1 + 7.0)) * 0.75);
		c *= 1.0 - 0.55 * hole.y;
		c = mix(c, bed, hole.z);
		push *= 1.0 - hole.z;
		al *= 1.0 - hole.x;
	}
	ALBEDO = c;
	ALPHA = al;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(push, 0.0)).xyz);
	float w = aw * (1.0 - max(ar, ad));
	ROUGHNESS = mix(mix(0.92, 0.6, tar * ar), 0.12, w);
	SPECULAR = mix(0.12, 0.5, w);
}
