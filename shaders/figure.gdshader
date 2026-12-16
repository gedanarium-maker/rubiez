// Pozostałe części postaci: skóra, włosy, oczy, pas, żelazo, drewno, skóra wyprawiona.
// Styl główny: zwykłe PBR jak dawniej. Iluminacja: malowany atlas albo farba kładziona
// płasko z blaskiem bieli ołowianej na metalu, jak na miniaturach.
shader_type spatial;
stencil_mode write, compare_always, 2;  // dla filtra iluminacji: to jest postać

uniform int kind = 0;  // 0 atlas, 1 metal, 2 drewno, 3 płaska farba
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec2 uv_scale = vec2(1.0);
uniform float metallic = 0.0;
uniform float roughness = 0.8;
uniform float sss = 0.0;
uniform sampler2D ilu_tex : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec4 ilu_color : source_color = vec4(0.55, 0.58, 0.62, 1.0);
// hełmy (UV2 = kąt wokół głowy 0..1 z przodem w 0,5, wysokość w metrach od czubka czaszki):
// 1 kapalin: wieniec nitów nad rondem, grzbiet, zawinięty brzeg ronda; 2 salada: nity
// podszewki nad czołem i grzbiet
uniform int deco = 0;
global uniform float illum_mode;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	if (illum_mode > 0.5) {
		vec3 col;
		if (kind == 0) {
			col = texture(ilu_tex, UV).rgb;
		} else if (kind == 1) {
			// metal: szarość azurytowa, ciemniej od dołu, ostry refleks bieli ołowianej u góry
			float up = NORMAL.y;
			col = ilu_color.rgb * mix(0.62, 1.0, smoothstep(-0.5, 0.4, up));
			float glint = dot(NORMAL, normalize(vec3(-0.45, 0.75, 0.5)));
			col = mix(col, vec3(0.94, 0.9, 0.8), smoothstep(0.972, 0.982, glint));
			col = mix(col, vec3(0.12, 0.1, 0.08), smoothstep(-0.55, -0.75, up) * 0.6);
			if (deco > 0) {
				vec3 ink = vec3(0.13, 0.1, 0.06);
				float ang = UV2.x;
				float hz = 1.0 - UV2.y;  // glTF odwraca v
				float zc = deco == 1 ? -0.075 : -0.08;  // środek kopuły
				float rr = 0.125 * sqrt(max(1.0 - pow((hz - zc) / 0.13, 2.0), 0.02));  // promień poziomy
				// grzbiet kopuły od czoła do karku
				float dr = min(abs(ang - 0.5), min(ang, 1.0 - ang)) * 6.2832 * rr;
				float ridge = smoothstep(0.0022, 0.0012, dr) * step(zc + 0.02, hz);
				col = mix(col, ink, ridge * 0.9);
				col = mix(col, vec3(0.94, 0.9, 0.8), smoothstep(0.006, 0.0035, abs(dr - 0.005)) * step(zc + 0.03, hz) * 0.7);
				// wieniec nitów
				float rz = deco == 1 ? -0.068 : -0.088;
				float n = deco == 1 ? 20.0 : 16.0;
				vec2 d = vec2((fract(ang * n) - 0.5) * 6.2832 * rr / n, hz - rz);
				float r = length(d);
				col = mix(col, ink, smoothstep(0.0068, 0.0058, r));
				col = mix(col, vec3(0.82, 0.82, 0.78), smoothstep(0.0048, 0.0042, r));
				col = mix(col, vec3(1.0, 0.97, 0.9), smoothstep(0.0022, 0.0016, length(d + vec2(0.0016, -0.0016))));
				if (deco == 1) {
					// rondo: ciemniejsze, z atramentową linią zawiniętego brzegu i kuciem młotkiem
					float brim = step(hz, -0.079);
					col *= mix(1.0, 0.86, brim);
					col = mix(col, ink, smoothstep(0.0025, 0.0012, abs(hz + 0.0795)) * 0.9);
					col = mix(col, ink, smoothstep(0.0018, 0.0008, abs(hz + 0.127)) * 0.8);
					col = mix(col, col * 1.12, brim * step(0.55, fract(ang * 90.0)) * 0.6);
				} else {
					col = mix(col, ink, smoothstep(0.0018, 0.0009, abs(hz - rz - 0.012)) * 0.7);
				}
			}
		} else if (kind == 2) {
			// drewno: ochra z sieną, słoje wzdłuż drzewca
			float g = sin(UV.x * 60.0 + sin(UV.y * 9.0) * 2.0) * 0.5 + 0.5;
			col = mix(ilu_color.rgb, ilu_color.rgb * vec3(0.72, 0.6, 0.5), smoothstep(0.7, 0.95, g));
		} else {
			col = ilu_color.rgb * (0.92 + 0.12 * hash(floor(UV * 40.0)));
		}
		ALBEDO = col;
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	} else {
		ALBEDO = albedo.rgb * texture(albedo_tex, UV * uv_scale).rgb;
		METALLIC = metallic;
		ROUGHNESS = roughness;
		SSS_STRENGTH = sss;
	}
}
