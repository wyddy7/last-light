shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// A sea with no wind: a red-black mirror, a breath of swell, the rings of whoever walks on it.
#include "heavens.gdshaderinc"

uniform float t = 0.0;
uniform float front = 1e6;        // the wave of light has eaten the sea beyond this distance, m
uniform float rough = 1.0;
uniform vec3 shine = vec3(1.0);   // the light that falls on the water
uniform float tone = 0.0;         // 0 a black mirror, 1 it takes all the light of the blast
uniform float hush = 0.55;        // how much less it mirrors close to you
uniform vec4 rings[12];           // x, z, born, strength
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;

vec2 bump(vec2 uv) { return texture(ripples, uv).xy - 0.5; }

void fragment() {
	// the point of the water under this pixel, from the pixel's own ray: on the last row the interpolated one lies past the
	// horizon, behind the eye, and the line flashes
	vec4 ray = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	vec3 view = normalize((INV_VIEW_MATRIX * vec4(ray.xyz / ray.w, 0.0)).xyz);
	view = normalize(vec3(view.x, min(view.y, -0.00006), view.z));
	float high = max(CAMERA_POSITION_WORLD.y, 0.1);
	float dist = high / -view.y;
	vec3 w = CAMERA_POSITION_WORLD + view * dist;
	float px = 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	px = abs(px);
	vec2 along = normalize(view.xz);
	float deep = dist * dist * px / high;      // how much water one pixel covers, away from the eye
	float near = exp(-dist / 26.0);

	// long to short waves in every direction; where a wave is finer than a pixel it is not drawn (it would
	// flicker, a thin row at a time) but blurs what the water mirrors
	vec2 slope = vec2(0.0);
	float len = 71.0, lost = 0.0;
	for (int i = 0; i < 15; i++) {
		float a = float(i) * 2.39996 + 0.4;
		vec2 dir = vec2(cos(a), sin(a));
		float k = 6.2831853 / len;
		float ph = k * dot(dir, w.xz) + 1.7 * sin(k * 0.31 * dot(vec2(-dir.y, dir.x), w.xz) + float(i)) - sqrt(9.8 * k) * t * 0.55;
		float step_ = k * (abs(dot(dir, along)) * deep + dist * px);
		float seen = exp(-0.35 * step_ * step_);
		slope += dir * cos(ph) * 0.0135 * seen;
		lost += 0.5 * 0.0135 * 0.0135 * (1.0 - seen * seen);
		len *= 0.72;
	}
	slope += bump(w.zx * 0.43 + vec2(0.020, -0.027) * t) * 0.016 * near;
	slope *= rough;
	for (int i = 0; i < 12; i++) {
		float born = t - rings[i].z;
		vec2 off = w.xz - rings[i].xy;
		float r = length(off);
		float lead = 0.10 + born * 0.85;
		float s = (r - lead) * 24.0;
		slope += off / max(r, 0.001) * cos(s) * exp(-s * s * 0.028) * rings[i].w * 0.21 * exp(-born * 0.85) / (1.0 + r * 0.55)
			* smoothstep(0.0, 0.05, r);
	}
	vec3 n = normalize(vec3(-slope.x, 1.0, -slope.y));
	vec3 r = reflect(view, n);
	r.y = sqrt(r.y * r.y + 4.0 * lost * rough * rough) + 0.0008;
	r.y = mix(0.0008, r.y, smoothstep(0.0, 0.065, -view.y));      // the last of the water goes into the same murk as the sky: no line between them
	r = normalize(r);
	float c = clamp(dot(-view, n), 0.0, 1.0);
	float mirror = 0.035 + 0.965 * pow(1.0 - c, 5.0);
	mirror = mix(mirror, 1.0, 0.10);

	vec3 sky_ = heavens(r, TIME, 4, 0.0);
	// the red is the water's own colour: it needs a light to show it (shine, from main.gd)
	vec3 blood = vec3(0.105, 0.0065, 0.010) * shine;
	blood *= 0.55 + 0.9 * pow(max(0.0, dot(normalize(view * vec3(1.0, 0.0, 1.0)), normalize(sun_dir * vec3(1.0, 0.0, 1.0)))) , 2.0);
	vec3 col = mix(blood, sky_ * mix(vec3(0.56, 0.46, 0.48), vec3(0.86, 0.80, 0.84), tone) * (1.0 - hush * near), mirror);  // the water keeps a third: there is a waterline

	// what tilts toward the star catches it: this is how a step shows on the dark side
	float tilt = dot(-slope, normalize(sun_dir.xz));
	vec3 glow = 0.5 * lamp * shine;
	col += glow * (max(tilt, 0.0) * 2.6 - max(-tilt, 0.0) * 0.25) * (1.0 - mirror) * (0.15 + near);
	col = max(col, vec3(0.0));

	col = mix(vec3(1.7, 1.8, 2.1), col, smoothstep(front, front * 0.8, dist));
	ALBEDO = col;
}
