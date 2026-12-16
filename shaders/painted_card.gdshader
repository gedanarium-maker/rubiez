// Malowane drzewo jako płaska karta zwrócona do kamery (obrót tylko wokół osi pionowej).
// Rysowana po filtrze iluminacji (render_priority wyżej), więc zachowuje własne kreski i barwy;
// przezroczyste piksele odrzucane, głębia zapisywana, więc kolejność kart nie ma znaczenia.
shader_type spatial;
render_mode unshaded, depth_draw_always, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float frame = 0.035;  // jak w ramie filtra: tam karta nie wchodzi
global uniform vec3 player_pos;
varying vec3 wpos;

void vertex() {
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz));
	vec3 fwd = normalize(cross(right, vec3(0.0, 1.0, 0.0)));
	mat4 bb = mat4(vec4(right, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(fwd, 0.0), MODEL_MATRIX[3]);
	mat4 sc = mat4(vec4(length(MODEL_MATRIX[0].xyz), 0, 0, 0), vec4(0, length(MODEL_MATRIX[1].xyz), 0, 0),
		vec4(0, 0, length(MODEL_MATRIX[2].xyz), 0), vec4(0, 0, 0, 1));
	MODELVIEW_MATRIX = VIEW_MATRIX * bb * sc;
	wpos = (bb * sc * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 c = texture(tex, UV);
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 m = min(SCREEN_UV, 1.0 - SCREEN_UV) / vec2(frame / aspect, frame);
	if (c.a < 0.5 || min(m.x, m.y) < 1.0) {
		discard;
	}
	// drzewo przed postacią robi prześwit, jak dachy (kratka z ditheringu na brzegu)
	vec3 vdir = -normalize(INV_VIEW_MATRIX[2].xyz);
	vec3 rel = wpos - (player_pos + vec3(0.0, 0.9, 0.0));
	float along = dot(rel, vdir);
	float across = length(rel - along * vdir);
	if (along < -0.4 && across < 1.8) {
		float edge = smoothstep(1.1, 1.8, across);
		if (fract(dot(floor(FRAGCOORD.xy), vec2(0.5, 0.25))) >= edge * 0.75) {
			discard;
		}
	}
	// kolory z tekstury są w sRGB, a obraz po filtrze idzie bez tonemappingu
	ALBEDO = c.rgb;
	ALPHA = 1.0;
}
