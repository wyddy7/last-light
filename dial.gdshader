shader_type spatial;
render_mode unshaded;
// The face of the watch: a ring that empties, sixty ticks, a second hand.
uniform float left = 1.0;      // 1 full, 0 out of time
uniform float second = 0.0;    // 0..1 of the turn
uniform vec3 ink : source_color = vec3(1.0, 0.6, 0.25);
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.x, -p.y) / 6.2831853;
	a = a < 0.0 ? a + 1.0 : a;
	if (r > 0.97) { discard; }
	float px = fwidth(r) * 1.2;
	vec3 col = mix(vec3(0.016, 0.018, 0.024), vec3(0.006), r);
	float ring = smoothstep(0.80 - px, 0.80, r) * smoothstep(0.93, 0.93 - px, r);
	float on = step(a, left);
	col = mix(col, mix(vec3(0.035, 0.03, 0.03), ink * 0.75, on), ring);
	float k = abs(fract(a * 60.0 + 0.5) - 0.5) / 60.0 * 6.2831853 * r;
	float five = step(abs(fract(a * 12.0 + 0.5) - 0.5), 0.06);
	float tick = smoothstep(0.007 + px, 0.007, k) * smoothstep(0.70 - 0.06 * five, 0.71 - 0.06 * five, r) * smoothstep(0.765, 0.755, r);
	col = mix(col, vec3(0.75, 0.70, 0.62) * (0.35 + 0.65 * five), tick);
	float s = second * 6.2831853;
	vec2 dir = vec2(sin(s), -cos(s));
	float along = dot(p, dir);
	float off = abs(p.x * dir.y - p.y * dir.x);
	float hand = smoothstep(0.012 + px, 0.012, off) * step(0.50, along) * step(along, 0.77);
	col = mix(col, vec3(1.6, 0.22, 0.10), hand);
	ALBEDO = col;
}
