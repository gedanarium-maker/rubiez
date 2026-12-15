// Kontur tuszem jako efekt na całym ekranie: linia pojawia się tam,
// gdzie skacze głębokość albo zmienia się kierunek powierzchni.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
uniform vec4 ink : source_color = vec4(0.08, 0.06, 0.045, 0.75);
uniform float thickness = 1.3;
uniform float depth_threshold = 0.4;
uniform float normal_threshold = 2.5; // powyżej 2 linie tylko z głębi

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float view_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

vec3 view_normal(vec2 uv) {
	return texture(normal_tex, uv).xyz * 2.0 - 1.0;
}

void fragment() {
	vec2 px = thickness / VIEWPORT_SIZE;
	float d = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 n = view_normal(SCREEN_UV);
	vec2 offs[4] = { vec2(px.x, 0.0), vec2(-px.x, 0.0), vec2(0.0, px.y), vec2(0.0, -px.y) };
	float ed = 0.0;
	float en = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 uv = SCREEN_UV + offs[i];
		ed = max(ed, abs(view_depth(uv, INV_PROJECTION_MATRIX) - d));
		en = max(en, 1.0 - dot(n, view_normal(uv)));
	}
	float edge = max(step(depth_threshold, ed), step(normal_threshold, en));
	ALBEDO = ink.rgb;
	ALPHA = edge * ink.a;
}
