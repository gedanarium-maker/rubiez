// Tkanina na postaci: tekstura z UV siatki, opcjonalne pikowanie (przeszywanica).
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float uv_scale = 6.0;
uniform float quilt_lines = 0.0;  // liczba szwów pikowania na szerokość UV, 0 = brak
uniform float dirt = 0.25;

void fragment() {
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
	// brud ciemniejszy ku dołowi ubrania (UV MakeHuman: dół postaci niżej na mapie)
	col *= 1.0 - dirt * smoothstep(0.6, 0.0, UV.y) * 0.5;
	ALBEDO = col;
	ROUGHNESS = clamp(r + 0.15, 0.0, 1.0);
	NORMAL_MAP = n;
}
