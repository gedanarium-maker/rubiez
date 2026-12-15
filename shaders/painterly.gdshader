// Filtr malarski (Kuwahara): wygładza szczegół w plamy farby, zachowując krawędzie.
// Z ziarnem tekstur daje wrażenie ręcznie malowanej ilustracji.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform int radius = 2;
uniform float strength = 0.65;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec3 mean[4];
	vec3 sq[4];
	for (int k = 0; k < 4; k++) { mean[k] = vec3(0.0); sq[k] = vec3(0.0); }
	float n = float((radius + 1) * (radius + 1));
	for (int y = -radius; y <= radius; y++) {
		for (int x = -radius; x <= radius; x++) {
			vec3 c = textureLod(screen, SCREEN_UV + vec2(float(x), float(y)) * px, 0.0).rgb;
			if (x <= 0 && y <= 0) { mean[0] += c; sq[0] += c * c; }
			if (x >= 0 && y <= 0) { mean[1] += c; sq[1] += c * c; }
			if (x <= 0 && y >= 0) { mean[2] += c; sq[2] += c * c; }
			if (x >= 0 && y >= 0) { mean[3] += c; sq[3] += c * c; }
		}
	}
	vec3 best = mean[0] / n;
	float best_var = 1e9;
	for (int k = 0; k < 4; k++) {
		vec3 m = mean[k] / n;
		vec3 v = abs(sq[k] / n - m * m);
		float s = v.r + v.g + v.b;
		if (s < best_var) { best_var = s; best = m; }
	}
	vec3 orig = textureLod(screen, SCREEN_UV, 0.0).rgb;
	ALBEDO = mix(orig, best, strength);
}
