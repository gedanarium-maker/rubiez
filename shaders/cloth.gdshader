// Tkanina na postaci: tekstura z UV siatki, opcjonalne pikowanie (przeszywanica).
// W trybie iluminacji: malowana tekstura postaci (tools/paint_figures.py), wspólna mapa UV ciała.
shader_type spatial;
stencil_mode write, compare_always, 2;  // dla filtra iluminacji: to jest postać

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float uv_scale = 6.0;
uniform float quilt_lines = 0.0;  // liczba szwów pikowania na szerokość UV, 0 = brak
uniform float dirt = 0.25;
uniform float rivets = 0.0;  // gęstość nitów brygantyny na szerokość UV, 0 = brak
// iluminacja: malowany atlas; alfa mówi, czy ta warstwa stroju tu jest (brzegi dekoltu, pach, poł)
uniform sampler2D ilu_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable, hint_default_white;
uniform float ilu_cut = 0.0;  // 0,75 brygantyna, 0,25 przeszywanica, 0 reszta
global uniform float illum_mode;

void fragment() {
	if (illum_mode > 0.5) {
		vec4 p = texture(ilu_tex, UV);
		if (p.a < ilu_cut) {
			discard;
		}
		ALBEDO = p.rgb;
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	} else {
	vec2 uv = UV * uv_scale;
	vec3 col = texture(albedo_tex, uv).rgb * tint.rgb;
	float r = texture(rough_tex, uv).r;
	vec3 n = texture(normal_tex, uv).rgb;
	if (quilt_lines > 0.0) {
		float x = fract(UV.x * quilt_lines);
		float seam = smoothstep(0.0, 0.08, x) * smoothstep(1.0, 0.92, x);
		col *= mix(0.55, 1.0, seam);
		// wypukłość między szwami
		float bulge = sin(x * 3.14159);
		n = normalize(n + vec3(cos(x * 6.28318) * 0.35, 0.0, 0.0));
		col *= mix(0.9, 1.04, bulge);
	}
	if (rivets > 0.0) {
		// główki nitów trzymających płytki pod suknem, w rzędach przesuniętych co drugi
		vec2 g = UV * vec2(rivets, rivets * 1.4);
		g.x += step(1.0, mod(floor(g.y), 2.0)) * 0.5;
		vec2 c = fract(g) - 0.5;
		float d = length(c);
		float head = 1.0 - smoothstep(0.07, 0.12, d);
		col = mix(col, vec3(0.62, 0.6, 0.55), head);
		r = mix(r, 0.25, head);
		n = normalize(mix(n, vec3(0.5 + c.x * 1.5, 0.5 + c.y * 1.5, 1.0), head));
		METALLIC = head * 0.9;
		// lekkie przegięcia sukna na krawędziach płytek
		col *= mix(0.8, 1.0, smoothstep(0.0, 0.12, abs(fract(g.y) - 0.5) * 2.0 - 0.75 + 0.12));
	}
	// brud ciemniejszy ku dołowi ubrania (UV MakeHuman: dół postaci niżej na mapie)
	col *= 1.0 - dirt * smoothstep(0.6, 0.0, UV.y) * 0.5;
	ALBEDO = col;
	ROUGHNESS = clamp(r + 0.15, 0.0, 1.0);
	NORMAL_MAP = n;
	}
}
