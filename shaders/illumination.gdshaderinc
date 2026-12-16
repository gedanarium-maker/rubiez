// Wspólny kod filtra iluminacji (rękopis z XV wieku). MODE: 0 teren, 1 budynki, 2 postacie.
// Każdy wariant rysuje tylko piksele ze swoją wartością w buforze szablonu (stencil).
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
uniform float line = 2.0;
uniform float frame = 0.035;  // szerokość ramy jako część krótszego boku

const int N = 11;
// pigmenty iluminatorów: cynober, ultramaryna, grynszpan, zieleń ziemna, ochra, siena,
// umbra, biel ołowiana na pergaminie, czerwień kraplakowa, atrament, szarość azurytowa
const vec3 PAL[N] = vec3[](
	vec3(0.78, 0.22, 0.13), vec3(0.16, 0.27, 0.62), vec3(0.24, 0.52, 0.40), vec3(0.47, 0.55, 0.27),
	vec3(0.84, 0.64, 0.28), vec3(0.62, 0.36, 0.18), vec3(0.36, 0.24, 0.15), vec3(0.93, 0.87, 0.73),
	vec3(0.55, 0.12, 0.16), vec3(0.12, 0.09, 0.07), vec3(0.58, 0.6, 0.62)
);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

// Barwa przedmiotu → pigment z palety iluminatora, według odcienia i nasycenia
vec3 pigment(vec3 lin) {
	vec3 c = pow(clamp(lin, 0.0, 1.0), vec3(1.0 / 2.2));
	vec3 h = rgb2hsv(c);
	vec3 p;
	if (h.z < 0.1) {
		p = PAL[9];  // atrament
	} else if (h.y < 0.16) {
		p = h.z > 0.55 ? PAL[7] : PAL[10];  // biel ołowiana albo szarość
	} else if (h.x < 0.025 || h.x > 0.93) {
		p = h.z > 0.45 ? PAL[0] : PAL[8];  // cynober albo kraplak
	} else if (h.x < 0.06) {
		p = h.z > 0.3 ? PAL[5] : PAL[6];  // siena, umbra
	} else if (h.x < 0.105) {
		p = h.z > 0.34 ? PAL[4] : PAL[5];  // ochra, siena
	} else if (h.x < 0.3) {
		p = PAL[3];  // zieleń ziemna
	} else if (h.x < 0.5) {
		p = PAL[2];  // grynszpan
	} else {
		p = PAL[1];  // ultramaryna
	}
	// lekki laserunek: jaśniej na płaszczyznach od światła, bez cieni rzucanych
	return p * mix(0.88, 1.04, smoothstep(0.25, 0.6, h.z));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 vs = VIEWPORT_SIZE;
	float aspect = vs.x / vs.y;
	// rama: złoto, cynobrowa i ultramarynowa listwa, margines pergaminu
	vec2 fr = vec2(frame / aspect, frame);
	vec2 dmin = min(uv, 1.0 - uv) / fr;
	float m = min(dmin.x, dmin.y);
	vec2 fp = uv * vs;
	float paper = fbm(fp * 0.012) * 0.6 + fbm(fp * 0.09) * 0.4;
	if (m < 1.0) {
		vec3 col;
		if (m < 0.35) {
			col = vec3(0.93, 0.87, 0.72) * (0.9 + 0.12 * paper);
		} else if (m < 0.48) {
			col = PAL[1];
		} else if (m < 0.86) {
			// złoto płatkowe: jasne i ciemne plamy, punca w kropki
			float g = fbm(fp * 0.05);
			col = mix(vec3(0.62, 0.45, 0.14), vec3(1.0, 0.84, 0.42), smoothstep(0.35, 0.7, g));
			vec2 cell = fract(fp / 7.0) - 0.5;
			col *= 1.0 - 0.25 * (1.0 - smoothstep(0.12, 0.2, length(cell)));
		} else {
			col = PAL[0];
		}
		ALBEDO = pow(col, vec3(2.2));
	} else {
#if MODE == 0
	// teren: rozmycie 5x5, farba kładziona płasko, bez drobnego szczegółu tekstur
	vec3 c = vec3(0.0);
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			c += textureLod(screen, uv + vec2(float(x), float(y)) * 2.2 / vs, 0.0).rgb;
		}
	}
	c /= 25.0;
	vec3 col = pigment(c);
#else
	// budynki i postacie są już malowane: bierzemy je ostro, tylko z konturem i pergaminem
	vec3 col = pow(clamp(texture(screen, uv).rgb, 0.0, 1.0), vec3(1.0 / 2.2));
#endif
	// kontur atramentem z głębi i z ostrych załamań powierzchni
	vec2 px = line / vs;
	float d = view_depth(uv, INV_PROJECTION_MATRIX);
	vec3 n = texture(normal_tex, uv).xyz * 2.0 - 1.0;
	float ed = 0.0;
	float en = 0.0;
	vec2 offs[4] = { vec2(px.x, 0.0), vec2(-px.x, 0.0), vec2(0.0, px.y), vec2(0.0, -px.y) };
	for (int i = 0; i < 4; i++) {
		vec2 o = uv + offs[i];
		ed = max(ed, abs(view_depth(o, INV_PROJECTION_MATRIX) - d));
		en = max(en, 1.0 - dot(n, texture(normal_tex, o).xyz * 2.0 - 1.0));
	}
#if MODE == 0
	float edge = step(0.3, ed);  // tylko z głębi: normalne z map nierówności dawały piegi
#elif MODE == 1
	float edge = max(step(0.25, ed), step(0.3, en));  // bale, krawędzie dachów i desek
#else
	float edge = step(0.12, ed) * 0.85;  // sylwetka postaci
#endif
	// pergamin prześwituje przez farbę, a pociągnięcia pędzla dają lekką nierówność
	col *= 0.88 + 0.2 * paper;
	col = mix(col, vec3(0.93, 0.87, 0.73), 0.08 * smoothstep(0.5, 0.9, paper));
	col = mix(col, PAL[9], edge * 0.92);
	ALBEDO = pow(col, vec3(2.2));
	}
}
