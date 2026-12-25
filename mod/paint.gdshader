shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D paint : filter_linear_mipmap_anisotropic, repeat_disable;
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
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec4 t = texture(paint, wp.xz / (2.0 * ext) + 0.5);
	float px = max(length(fwidth(wp.xz)), 0.05);
	float n = ns(wp.xz * 0.35) * 0.6 + ns(wp.xz * 2.3) * 0.4;
	float road = (t.r - 0.5) * 16.0 + (n - 0.5) * 0.5;
	float path = (t.b - 0.5) * 16.0 + (n - 0.5) * 0.3;
	float wat = (t.a - 0.5) * 16.0 + (n - 0.5) * 0.8;
	float ar = smoothstep(-px, px, road);
	float ap = smoothstep(-px, px, path) * 0.85;
	float aw = smoothstep(-0.8, 0.3, wat);
	float grain = ns(wp.xz * 9.0);
	vec3 asph = mix(vec3(0.030, 0.031, 0.034), vec3(0.055, 0.054, 0.052), n) * (0.85 + 0.3 * grain);
	float mid = t.g * 8.0;
	float line = 1.0 - smoothstep(0.07, 0.07 + px, abs(mid - 0.2));
	asph = mix(asph, vec3(0.42, 0.30, 0.05), line * step(mid, 1.5) * step(px, 0.6) * 0.8);
	float kerb = smoothstep(0.35, 0.2, abs(road - 0.15)) * step(px, 0.8);
	asph = mix(asph, vec3(0.13, 0.125, 0.115), kerb * 0.5);
	vec3 conc = vec3(0.13, 0.123, 0.105) * (0.8 + 0.3 * n);
	vec3 c = conc; float al = ap;
	c = mix(c, vec3(0.05, 0.075, 0.07), aw); al = max(al, aw);
	c = mix(c, asph, ar); al = max(al, ar);
	if (crater_active > 0.0 && al > 0.01) {
		vec3 hole = holes(wp.xz) * (1.0 - aw * (1.0 - ar));
		// under the road is its bed of earth and broken stone, not the turf the ground has here
		float lump = ns(wp.xz * 5.0);
		vec3 bed = mix(vec3(0.012, 0.009, 0.006), vec3(0.034, 0.027, 0.020), lump * lump);
		bed = mix(bed, asph * 0.8, step(0.66, ns(wp.xz * 3.1 + 7.0)) * 0.75);
		c *= 1.0 - 0.55 * hole.y;
		c = mix(c, bed, hole.z);
		al *= 1.0 - hole.x;
	}
	ALBEDO = c;
	ALPHA = al;
	float w = aw * (1.0 - ar);
	ROUGHNESS = mix(1.0, 0.12, w);
	SPECULAR = mix(0.08, 0.5, w);
}
