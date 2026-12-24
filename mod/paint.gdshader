shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D paint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float ext = 1240.0;
varying vec3 wp;
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ns(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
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
	ALBEDO = c;
	ALPHA = al;
	float w = aw * (1.0 - ar);
	ROUGHNESS = mix(1.0, 0.12, w);
	SPECULAR = mix(0.08, 0.5, w);
}
