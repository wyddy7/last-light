// Everything over the sea as one function: the sky shader draws it, the sea mirrors it. One night and one weather from the
// first second to the last; what changes is the thing in the sky, and it is the only light there is. The star is a ball of
// matter one unit away, the clouds are a layer that is walked through, the hole bends the rays. main.gd directs it.
uniform vec3 sun_dir = vec3(0.0, 0.2, -1.0);
uniform vec3 lamp = vec3(1.0);    // the light that falls on the clouds: its colour and strength,
uniform float lamp_r = 0.5;       // where its edge is, rad,
uniform float ringed = 0.0;       // 1 = only the edge shines (the hole)
uniform float heavy = 0.0;        // how much cloud there is
uniform float draw = 0.0;         // how far the clouds have been moved toward the thing in the sky, m
uniform float clear_r = 0.0;      // the star and the blast burn the clouds away in front of them, this far out, rad
uniform float strain = 1.0;       // and pulled into threads
uniform float size = 0.5;         // the star's radius, the distance to it being 1; 0 = no star
uniform float age = 0.0;          // 0 orange, 1 the last red
uniform float dark = 0.0;         // the sky's own light goes out
uniform float heat = 0.0;         // 0 the star's own red, 1 the blue of the crushed core
uniform float glare = 1.0;        // how hard it shines
uniform float boom = -1.0;        // seconds since the blast, < 0 = there is none
uniform float dying = 0.0;        // 1 = the blast burns out
uniform float sink = 0.0;         // how far the blast has run back into the hole, rad
uniform float wall = 0.0;         // how high the wave of light stands over the horizon, rad
uniform float far = 1e4;          // the eye's distance to the hole in its own radii: 1e4 = no hole; it grows as this falls
uniform float laid = 0.0;         // how far out its disc goes, in the same radii
uniform float flicker = 1.0;      // its light is never still
uniform sampler3D puffs : repeat_enable, filter_linear;

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 x) {
	vec3 i = floor(x), f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float speck(vec3 d) {   // one value per pixel-sized cell of the sky, with no rows in it
	vec3 q = fract(floor(d * 1700.0) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float fbm(vec3 p, int n) {
	float s = 0.0, a = 0.5;
	for (int i = 0; i < n; i++) { s += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; }
	return s;
}
float ridges(vec3 p, int n) {
	float s = 0.0, a = 0.5;
	for (int i = 0; i < n; i++) { float r = 1.0 - abs(noise(p) * 2.0 - 1.0); s += a * r * r; p = p * 2.1 + 3.7; a *= 0.5; }
	return s;
}

// The colour of a glowing body at T kelvin (Tanner Helland's fit), linear light.
vec3 blackbody(float T) {
	float k = clamp(T, 1000.0, 40000.0) / 100.0;
	vec3 c = k <= 66.0
		? vec3(1.0, 0.3900816 * log(k) - 0.6318414, k <= 19.0 ? 0.0 : 0.5432068 * log(k - 10.0) - 1.1962541)
		: vec3(1.2929362 * pow(k - 60.0, -0.1332048), 1.1298909 * pow(k - 60.0, -0.0755148), 1.0);
	return pow(clamp(c, 0.0, 1.0), vec3(2.2));
}

// The blast: a net of light over dark cells, crimson tongues, a torn white edge. The depth is in the cells: the next
// shells in.
vec3 blast(vec3 col, vec3 d, int oct) {
	float ang = acos(clamp(dot(d, sun_dir), -1.0, 1.0));
	vec3 side = normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)));
	vec3 top = cross(side, sun_dir);
	float here = ang;
	if (sink > 0.0) {
		// it drains: what is seen here now was farther out before, and the nearer to the hole the faster it goes, so the
		// net is drawn out into threads; behind the last of it there is empty sky
		ang = min(sqrt(here * here + sink * sink), 3.1);
		vec2 to = normalize(vec2(dot(d, side), dot(d, top)) + 1e-5);
		float turn = 0.055 * sink * sink / (here + 0.30);
		to = vec2(to.x * cos(turn) - to.y * sin(turn), to.x * sin(turn) + to.y * cos(turn));
		d = sun_dir * cos(ang) + (side * to.x + top * to.y) * sin(ang);
	}
	vec2 q = vec2(dot(d, side), dot(d, top));
	vec2 way = q / max(length(q), 1e-4);
	float edge = 3.6 * (1.0 - exp(-boom * 0.135)) + 0.01;
	float torn_ = ridges(vec3(way * 2.0, boom * 0.03) + d * 1.5, oct);
	float fine = ridges(d * 7.0 + vec3(way, 0.0) * boom * 0.06, oct);
	float shell = edge * (0.74 + 0.50 * torn_);
	float k = clamp(ang / max(shell, 0.001), 0.0, 1.0);
	float fed = smoothstep(0.0, 0.7, sink);
	float in_ = smoothstep(shell, shell * mix(0.90, 0.45, fed), ang);        // its torn edge goes soft: nothing hard is left to be drawn into lines
	vec3 gas = mix(vec3(0.95, 1.15, 1.7), vec3(0.07, 0.10, 0.42), smoothstep(0.0, 0.8, k)) * (0.12 + 2.1 * pow(fine, 2.0));
	gas += vec3(2.0, 0.24, 0.20) * pow(torn_, 2.0) * smoothstep(0.35, 1.0, k) * 1.4;
	if (oct > 4 && in_ > 0.01 && fine < 0.42) {
		float gap = smoothstep(0.42, 0.14, fine);           // only where the front net is open
		for (int i = 1; i <= 2; i++) {
			float deep = 1.0 + 0.45 * float(i);                // farther: smaller, slower, bluer, dimmer
			vec3 e = normalize(sun_dir + (d - sun_dir * dot(d, sun_dir)) * deep);
			float net = ridges(e * 7.0 + vec3(way, 0.0) * boom * 0.06 / deep + 13.7 * float(i), 4);
			gas += gap * pow(net, 3.0) * vec3(0.20, 0.30, 0.62) * 1.5 / (deep * deep);
			gap *= 1.0 - 0.7 * smoothstep(0.35, 0.7, net);
		}
	}
	float ash = smoothstep(2.9, 6.2, boom) * dying;                       // it cools: white, ember, nothing
	vec3 cool = mix(vec3(1.0), vec3(0.62, 0.075, 0.020), smoothstep(0.0, 0.55, ash)) * (1.0 - smoothstep(0.35, 1.0, ash));
	cool = mix(cool, vec3(2.6, 0.95, 0.34), fed * exp(-here * 3.2));             // squeezed at the mouth it heats up again
	gas *= cool * 0.66;                                                    // the same picture in the film's own colours
	col = mix(col, gas, in_ * 0.97);
	col += exp(-pow((ang - shell * 0.965) / (0.030 * shell + 0.004), 2.0)) * vec3(1.6, 1.7, 2.3) * cool * (1.0 - fed) * (0.3 + 2.2 * fine);
	col += vec3(4.5, 5.0, 6.2) * exp(-ang / (0.030 + 0.06 * exp(-boom))) * exp(-boom * 0.16) * cool * (1.0 - ash) * (1.0 - fed) * (1.0 - dying * smoothstep(3.2, 4.2, boom));
	col += vec3(9.0, 9.5, 11.0) * smoothstep(0.0, 0.16, boom) * exp(-boom * 4.2) * exp(-ang * 1.0);
	if (wall > 0.0) {   // the front that crosses the sea
		vec2 az = d.xz / max(length(d.xz), 1e-4) * 1.7;
		float up = max(d.y, 0.0);
		float lip = wall * (0.72 + 0.45 * fbm(vec3(az, boom * 0.5), oct));
		float body_ = smoothstep(lip, lip * 0.80, up) * smoothstep(0.0, 0.004, wall);
		col = mix(col, vec3(1.5, 1.6, 1.9) * (0.7 + 1.1 * ridges(vec3(az * 1.4, up / max(wall, 0.01) * 2.0 - boom), oct)), body_);
		col += vec3(1.6, 1.7, 2.1) * exp(-max(up - lip, 0.0) / (0.02 + wall * 0.25)) * smoothstep(0.0, 0.05, wall);
	}
	return col;
}

// The hole and its disc. One ray, bent by the hole (Schwarzschild, radius 1), is walked past it and through the disc.
vec4 fall(inout vec3 d, float t, int steps, int oct) {
	vec3 side = normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)));
	vec3 top = cross(side, sun_dir);
	vec3 v = vec3(dot(d, side), dot(d, top), dot(d, sun_dir));
	vec3 p = vec3(0.0, 0.0, -far);
	vec3 n = normalize(vec3(0.11, 1.0, -mix(0.035, 0.13, smoothstep(5.0, 18.0, far))));   // small, a line one pixel thin would break into dashes
	vec3 e1 = normalize(cross(n, vec3(0.0, 0.0, 1.0))), e2 = cross(n, e1);
	const float R = 17.0;
	float along = far * v.z, miss = far * length(v.xy);
	if (far > R) {
		if (along < 0.0 || miss > R) {
			v = normalize(v + normalize(vec3(0.0, 0.0, 1.0) - v * v.z + vec3(1e-5)) * 2.0 / max(miss, 3.0) * smoothstep(-0.2, 0.3, v.z));
			d = side * v.x + top * v.y + sun_dir * v.z;
			return vec4(0.0, 0.0, 0.0, 1.0);
		}
		p += v * (along - sqrt(max(0.0, R * R - miss * miss)));
	}
	vec3 v0 = v;
	vec3 h = cross(p, v);
	float h2 = dot(h, h);
	vec3 light = vec3(0.0);
	float open = 1.0;
	float pace = 9.0 / float(steps);
	int seen = 0, most = 1;    // images of the disc: the front and the first bend; the next is a hair that breaks up
	for (int i = 0; i < steps && open > 0.02; i++) {
		float r2 = dot(p, p), r = sqrt(r2);
		if (r < 1.0) { open = 0.0; break; }
		if (r > R * 1.02 && dot(p, v) > 0.0) { break; }
		float over = dot(p, n);
		float ds = min(r * pace, 0.085 * R);
		v += -1.5 * h2 * p / (r2 * r2 * r) * ds;
		vec3 q = p + v * ds;
		float a = dot(p, n), b = dot(q, n);
		if (laid > 3.0 && a * b < 0.0 && seen < most) {
			seen++;
			if (seen == 1 && p.z < 0.0) { most = 2; }
			vec3 c = mix(p, q, a / (a - b));
			float rr = length(c);
			vec3 u = c / rr;
			float phi = atan(dot(u, e2), dot(u, e1));
			float out_ = laid * (0.72 + 0.55 * noise(vec3(vec2(cos(phi), sin(phi)) * 2.6, t * 0.05)));   // where the strands end
			if (rr > 2.7 && rr < out_) {
				float turn = phi - t * 1.6 / pow(rr, 1.5);  // Kepler: the inside laps the outside
				vec2 f = vec2(cos(turn), sin(turn));
				float bent = rr + 0.55 * (noise(vec3(f * 2.3 + 11.0, rr * 0.8)) - 0.5) + 0.16 * (noise(vec3(f * 3.4, rr * 1.6 + t * 0.2)) - 0.5);
				float lanes = 0.42 * noise(vec3(f * 1.6 + 7.0, bent * 2.2)) + 0.40 * noise(vec3(f * 2.4, bent * 4.6)) + 0.18 * noise(vec3(f * 3.0, bent * 9.5));
				float gust = 0.10 + 2.1 * pow(noise(vec3(f * 2.1 + 3.0, t * 0.25)), 1.7);            // along the arc it is not even either
				float beta = inversesqrt(2.0 * (rr - 1.0));                               // orbital speed, in c
				float mu = dot(normalize(cross(n, u)), -normalize(v));                     // toward the eye or away
				float g = sqrt(1.0 - 1.0 / rr) * sqrt(1.0 - beta * beta) / (1.0 - beta * mu);
				float near_ = smoothstep(2.7, 3.2, rr);
				float strand = pow(smoothstep(0.30, 0.74, lanes), 2.2) * gust;
				float fray = pow(smoothstep(out_, out_ * 0.42, rr), 1.4);
				float body_ = near_ * fray * (steps > 50 ? mix(0.035 + 2.1 * strand, 0.75, smoothstep(9.0, 20.0, far)) : 0.55 * gust);
				light += open * blackbody(7600.0 * pow(3.2 / rr, 0.45) * mix(1.0, g, 0.35)) * pow(3.4 / rr, 1.5) * pow(g, 2.0) * body_ * 5.2 * flicker * mix(1.0, 2.6 * pow(noise(vec3(cos(phi) * 1.3, sin(phi) * 1.3, 4.0 + t * 0.12)), 3.0), smoothstep(34.0, 60.0, far));
				open *= 1.0 - clamp(body_ * 0.8, 0.0, 0.92);
			}
		}
		p = q;
	}
	if (far > R) {   // the bend it gets before and after the stretch that was walked: without it there is a seam in the sky
		float u = sqrt(max(0.0, 1.0 - miss * miss / (R * R)));
		v = normalize(v) + normalize(vec3(0.0, 0.0, 1.0) - v0 * v0.z + vec3(1e-5)) * 2.0 / max(miss, 3.0) * (1.0 - 1.5 * u + 0.5 * u * u * u);
	}
	v = normalize(v);
	d = side * v.x + top * v.y + sun_dir * v.z;
	return vec4(light, open);
}

// The body. xyz = its light, a = how much of what is behind still shows.
vec4 body(vec3 d, float t, int steps, int oct) {
	vec3 side = normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)));
	vec3 top = cross(side, sun_dir);
	vec3 v = vec3(dot(d, side), dot(d, top), dot(d, sun_dir));
	vec3 o = vec3(0.0, 0.0, -1.0) / size;
	v /= size;
	float a = dot(v, v), b = dot(o, v), edge = 1.30;
	float h = b * b - a * (dot(o, o) - edge * edge);
	if (h <= 0.0) { return vec4(0.0, 0.0, 0.0, 1.0); }
	h = sqrt(h);
	float from = max((-b - h) / a, 0.0), to = (-b + h) / a;
	if (to <= 0.0) { return vec4(0.0, 0.0, 0.0, 1.0); }
	float solid = b * b - a * (dot(o, o) - 1.0);     // the ball itself: the walk ends on its surface
	bool lands = solid > 0.0 && b < 0.0;
	if (lands) { to = (-b - sqrt(solid)) / a; }
	vec3 light = vec3(0.0);
	float open = 1.0;
	float ds = (to - from) / float(steps);
	float shake = speck(d);
	vec3 red = mix(vec3(1.0, 0.20, 0.035), vec3(1.0, 0.030, 0.008), age);
	for (int i = 0; i < steps && open > 0.02; i++) {
		float s = from + (float(i) + shake) * ds;
		vec3 p = o + v * s;
		float r = length(p);
		float w = t * 0.022;
		vec3 x = vec3(p.x * cos(w) - p.z * sin(w), p.y, p.x * sin(w) + p.z * cos(w));
		// arcs of fire over the limb and over the face
		float up = r - 1.0;
		float arc = ridges(x * 3.1 + vec3(0.0, t * 0.02, 0.0), 3);
		float fire = smoothstep(0.62, 0.92, arc) * exp(-up * 15.0) * smoothstep(0.30, 0.12, up) * smoothstep(0.0, 0.015, up + 0.01);
		light += open * mix(red * 3.0, vec3(1.0, 2.4, 5.0), heat) * fire * length(v) * ds * 7.0;
		open *= exp(-fire * length(v) * ds * 1.5);
	}
	if (lands && open > 0.0) {
		vec3 p = o + v * to;
		float w = t * 0.022;
		vec3 x = vec3(p.x * cos(w) - p.z * sin(w), p.y, p.x * sin(w) + p.z * cos(w));
		float mu = max(-dot(normalize(p), normalize(v)), 0.0);
		// a net of fire over cold gaps, grain in it, a few dark holes
		vec3 flow = vec3(fbm(x * 2.3 + t * 0.012, 3), fbm(x * 2.3 + 9.0 - t * 0.010, 3), fbm(x * 2.3 + 17.0, 3)) * 1.3;
		float veins = ridges(x * 6.3 + flow * 1.6 + vec3(5.3, 1.7, t * 0.010), oct);
		float grain = fbm(x * 38.0 + flow * 2.0 + vec3(0.0, 0.0, t * 0.05), oct);
		float spots = smoothstep(0.60, 0.74, fbm(x * 4.1 + flow * 0.8 + vec3(47.3, 12.9, 3.1), 4));
		float fire = clamp(0.02 + 1.55 * pow(veins, 2.3) + 0.42 * grain - 0.55 * spots, 0.0, 1.4);
		vec3 cold = mix(vec3(0.26, 0.018, 0.006), vec3(0.17, 0.005, 0.003), age);
		vec3 hot = mix(vec3(1.75, 0.40, 0.065), vec3(1.60, 0.135, 0.022), age);
		vec3 skin = mix(cold, hot, fire) * (0.30 + 0.80 * pow(mu, 0.55));
		skin += red * 0.75 * pow(1.0 - mu, 4.0);
		skin = mix(skin, vec3(0.55, 1.7, 3.4) * (0.35 + fire), heat);
		skin *= 1.25;
		float there = smoothstep(0.0, 0.22, mu);       // the edge is gas too: it melts into the glow, no outline
		light += open * skin * there;
		open *= 1.0 - there;
	}
	return vec4(light * glare, open);
}

// Weather between the eye and the hole: a layer of cloud 600 to 3000 m up, walked through step by step. The hole lights
// it from behind and from inside, the billows shade each other, and the whole layer is being dragged in.
float cloud_at(vec3 p, float fine) {
	float h = (p.y - 600.0) / 2400.0;
	if (h < 0.0 || h > 1.0) { return 0.0; }
	float D = length(p.xz);
	
	// it drifts away from the eye toward what is in the sky, and is drawn out into threads as the pull grows
	vec3 u = vec3(p.x / 8800.0, p.y / 5200.0, (p.z / strain + draw) / 8800.0);
	float base = texture(puffs, u).r;
	float cover = mix(0.76, 0.44, smoothstep(2400.0, 6400.0, D + 1500.0 * (base - 0.5) + p.x * 0.35)) - 0.075 * heavy;
	float shape = base - 0.20 * smoothstep(0.25, 1.0, h) - 0.25 * smoothstep(0.14, 0.0, h);
	float dens = smoothstep(cover, cover + 0.23, shape + 0.03);
	if (fine > 0.0 && dens > 0.0) {
		float bits = texture(puffs, u * 6.3 + vec3(0.3, 0.0, 0.0)).r * 0.65 + texture(puffs, u * 17.0).r * 0.35;
		dens = clamp(dens - (1.0 - dens) * bits * 1.25 - 0.10 * bits, 0.0, 1.0);
	}
	return dens;
}
vec3 clouded(vec3 col, vec3 d, float t, int oct, float ang) {
	// lamp = the colour and strength of what is in the sky, lamp_r = its edge, ringed = 1 when only its edge shines
	float off = mix(max(ang - lamp_r, 0.0), sqrt((ang - lamp_r) * (ang - lamp_r) + 0.0016) - 0.02, ringed) / (0.09 + 0.75 * lamp_r);
	float behind_ = 0.008 * exp(-ang * 0.9) + 1.30 * exp(-off * 3.4);               // looking toward the light: it comes through
	float power = max(lamp.r, max(lamp.g, lamp.b));
	vec3 tint = lamp / max(power, 1e-4);
	behind_ *= power;
	vec3 haze = tint * mix(vec3(0.0065, 0.0040, 0.0050) * power, mix(vec3(0.20, 0.115, 0.105), vec3(0.15, 0.16, 0.21), smoothstep(0.80, 1.0, tint.b)), (1.0 - exp(-behind_ * 1.1)) * mix(1.0, 0.42, ringed));
	haze *= 0.45 + 0.55 * smoothstep(0.0, 0.05, d.y);                                  // darkest on the line itself: no band there
	col += tint * power * vec3(0.013, 0.008, 0.011) * exp(-ang * 1.3) * ringed;       // inside the ring it is not quite black
	if (d.y < 0.004) { return haze; }
	float low = 1.0 - smoothstep(0.0, 0.22, clear_r);                                    // 1 = the clouds have closed: down there it is only murk
	float clearing = mix(1.0, smoothstep(clear_r * 0.92, clear_r * 1.22 + 0.05, ang + 0.16 * (texture(puffs, vec3(d.xy * 1.7, 0.2 + draw * 0.00001)).r - 0.5)), smoothstep(0.0, 0.08, clear_r));
	float bank = smoothstep(0.0, 0.30, clearing);                                        // far off even a thin cloud is seen through its whole length
	float mist = max(pow(smoothstep(0.125, 0.004, d.y), 1.35), max(low * smoothstep(0.21, 0.08, d.y), bank * smoothstep(0.12, 0.05, d.y)));   // it goes down into the sea, and the far clouds stand on the line as one bank: no slit of light under them
	if (clearing < 0.004) { return mix(col, haze, mist); }   // open sky: nothing to walk through
	float from = 600.0 / d.y, to = min(3000.0 / d.y, 21000.0);
	if (from > 20000.0) { return mix(col, haze, max(bank, mist)); }
	int walk = oct > 5 ? 50 : 8;
	float ds = (to - from) / float(walk);
	float s = from + ds * (oct > 5 ? 0.10 + 0.80 * speck(d) : 0.5);
	vec3 toward = normalize(sun_dir + vec3(0.0, 0.10, 0.0));
	vec3 body_tone = mix(vec3(0.42, 0.16, 0.13), vec3(0.20, 0.21, 0.30), smoothstep(0.80, 1.0, tint.b));   // by a white light a cloud is grey
	vec3 light = vec3(0.0);
	float open = 1.0;
	for (int i = 0; i < walk && open > 0.03; i++) {
		vec3 p = d * s;
		float dens = cloud_at(p, oct > 4 ? 1.0 : 0.0) * clearing;
		if (dens > 0.004) {
			float shade = 1.6 * cloud_at(p + toward * 380.0, 0.0) + 2.3 * cloud_at(p + toward * 1200.0, 0.0);
			float sun = exp(-shade * 1.9);
			float edge_ = exp(-dens * 2.2);                                              // thin rims burn
			vec3 c = tint * mix(body_tone, vec3(1.10, 0.90, 0.84), sun) * (0.012 * power * exp(-ang * 0.7) + behind_ * (mix(0.055, 0.016, ringed) + 0.95 * sun + 1.5 * edge_ * sun));
			c += vec3(0.0022, 0.0012, 0.0018);
			c = mix(haze, c, exp(-s / 15000.0));
			float a = 1.0 - exp(-dens * min(ds, 900.0) * 0.0060);
			light += open * a * c;
			open *= 1.0 - a;
		}
		s += ds;
	}
	open = max(open - 0.05, 0.0) / 0.95;                                                 // a thick cloud is thick: nothing burns through
	open *= mix(1.0, smoothstep(0.18, 0.28, d.y), low);                                  // what burns behind them does not reach the line
	return mix(col * open + light, haze, mist);
}

vec3 heavens(vec3 d, float t, int oct, float fine_stars) {
	float ang = acos(clamp(dot(d, sun_dir), -1.0, 1.0));
	float up = max(d.y, 0.0);
	float lit = 1.0 - dark;
	vec3 warm = mix(vec3(1.0, 0.30, 0.10), vec3(0.95, 0.05, 0.02), age);
	float beyond = max(ang - asin(min(size, 1.0)), 0.0);
	bool holed = far < 9e3;
	bool blown = boom >= 0.0;

	vec3 col = lit * mix(vec3(0.020, 0.0035, 0.0055), vec3(0.0022, 0.0018, 0.0042), pow(smoothstep(0.0, 0.7, up), 0.5));
	vec3 behind = d;
	vec4 lens = vec4(0.0, 0.0, 0.0, 1.0);
	if (holed && oct > 2) { lens = fall(behind, t, oct > 5 ? 80 : 30, oct); }
	if (fine_stars > 0.0) {
		vec3 g = behind * 210.0;
		vec3 id = floor(g);
		float r = hash(id);
		float star = step(0.9935, r) * smoothstep(0.40, 0.0, length(fract(g) - 0.5)) * (0.65 + 0.35 * sin(t * (1.0 + r * 3.0) + r * 900.0));
		col += fine_stars * star * mix(vec3(1.0, 0.75, 0.6), vec3(0.75, 0.85, 1.0), hash(id + 4.0)) * smoothstep(0.04, 0.5, up) * mix(smoothstep(0.05, 0.9, beyond), 0.8, dark);
	}
	if (size > 0.0 && !holed) {
		// its glow in the air: tight and red round the star, wide and even round the core
		vec3 halo = mix(warm * (0.80 * exp(-beyond * 15.0) + 0.17 * (1.0 - 0.6 * dark) * exp(-beyond * 4.5)),
			vec3(0.030, 0.17, 0.80) * (0.85 * exp(-pow(ang / (0.15 + 0.75 * min(size, 0.35)), 2.0)) + 0.05 * exp(-ang * 5.0)), heat);
		col += halo * glare;
		vec4 it = oct > 2 ? body(d, t, oct > 5 ? 16 : 6, oct) : vec4(warm * glare * smoothstep(0.1, 0.0, beyond), 0.0);
		if (oct < 5) { it.rgb = min(it.rgb, vec3(1.1)); }      // in the water the core is a glow, not a cut-out
		col = col * it.a + it.rgb;
	}
	if (blown) { col = blast(col, d, oct); }      // the matter is round the hole, not behind it like the stars: it drains, it is not lensed
	if (oct < 5) { lens.rgb = min(lens.rgb, vec3(0.55)); }     // on the water it is a glow, not lines
	col = col * lens.a + lens.rgb;
	if (holed) {
		float ring = asin(min(2.598 * sqrt(max(1.0 - 1.0 / far, 0.0)) / far, 1.0));    // the last light that still gets away
		float thick_ = 0.0011 + ring * 0.0030;
		float dirn = atan(d.y - sun_dir.y, d.x - sun_dir.x);
		float bits = pow(noise(vec3(cos(dirn) * 1.9, sin(dirn) * 1.9, t * 0.35)) * 1.35, 3.0);   // a hair, bright here and gone there
		col += laid / 7.0 * flicker * smoothstep(64.0, 24.0, far) * bits * vec3(1.9, 1.75, 1.8) * exp(-pow((ang - ring * 1.012) / thick_, 2.0)) * (oct > 4 ? 1.0 : 0.0);
		col += laid / 7.0 * flicker * smoothstep(64.0, 24.0, far) * vec3(0.115, 0.075, 0.085) * exp(-max(ang - ring, 0.0) / (ring * 0.45 + 0.03)) * step(ring, ang);
	}
	return clouded(col, d, t, oct, ang);
}
