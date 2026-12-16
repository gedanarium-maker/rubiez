// Budynki: tekstury PBR rzutowane trójpłaszczyznowo w przestrzeni świata, jak w StandardMaterial3D,
// plus wycięcie: gdy dach albo ściana zasłania gracza, w okręgu wokół niego robi się prześwit
// (z ditheringiem na brzegu), żeby postać była zawsze widoczna, jak w klasycznych grach izometrycznych.
shader_type spatial;
stencil_mode write, compare_always, 1;  // dla filtra iluminacji: to jest budynek

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float scale = 1.0;
uniform float normal_strength = 1.0;
uniform float cut_radius = 2.6;
// tryb iluminacji: malowana tekstura z tools/paint_textures.py
uniform sampler2D ilu_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float ilu_scale = 0.5;
uniform vec4 ilu_tint : source_color = vec4(1.0);
uniform int mapping = 0;  // 0 trójpłaszczyznowo w świecie, 1 dach: wzdłuż kalenicy i w dół połaci

global uniform vec3 player_pos;
global uniform float illum_mode;

varying vec3 wpos;
varying vec3 wnorm;
varying vec3 lpos;
varying vec3 lnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lpos = VERTEX;
	lnorm = NORMAL;
}


void fragment() {
	// prześwit nad graczem: tylko to, co stoi między kamerą a postacią
	vec3 vdir = -normalize(INV_VIEW_MATRIX[2].xyz);
	vec3 rel = wpos - (player_pos + vec3(0.0, 0.9, 0.0));
	float along = dot(rel, vdir);
	float across = length(rel - along * vdir);
	if (along < -0.4 && across < cut_radius) {
		float edge = smoothstep(cut_radius * 0.6, cut_radius, across);
		float pattern = fract(dot(floor(FRAGCOORD.xy), vec2(0.5, 0.25)));
		// w iluminacji czysty okrąg, bez kratki (filtr obwiedzie go atramentem jak medalion)
		if (illum_mode > 0.5 || pattern >= edge * 0.75) {
			discard;
		}
	}
	if (illum_mode > 0.5) {
		vec3 ilu;
		if (mapping == 1) {
			// połacie: rzędy wzdłuż kalenicy; szczyty (ściana trójkątna) rzutowane wprost
			vec2 ruv = abs(lnorm.z) > 0.7 ? vec2(lpos.x, -lpos.y) : vec2(lpos.z, -lpos.y);
			ilu = texture(ilu_tex, ruv * ilu_scale).rgb;
		} else {
			vec3 b3 = pow(abs(wnorm), vec3(4.0));
			b3 /= (b3.x + b3.y + b3.z);
			vec3 q = wpos * ilu_scale;
			ilu = texture(ilu_tex, q.zy).rgb * b3.x + texture(ilu_tex, q.xz).rgb * b3.y + texture(ilu_tex, q.xy).rgb * b3.z;
		}
		ALBEDO = ilu * ilu_tint.rgb;
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
	} else {
	vec3 w = wpos * scale;
	vec3 bl = pow(abs(wnorm), vec3(4.0));
	bl /= (bl.x + bl.y + bl.z);
	vec3 alb = texture(albedo_tex, w.zy).rgb * bl.x + texture(albedo_tex, w.xz).rgb * bl.y + texture(albedo_tex, w.xy).rgb * bl.z;
	float rgh = texture(rough_tex, w.zy).r * bl.x + texture(rough_tex, w.xz).r * bl.y + texture(rough_tex, w.xy).r * bl.z;
	vec3 nrm = texture(normal_tex, w.zy).rgb * bl.x + texture(normal_tex, w.xz).rgb * bl.y + texture(normal_tex, w.xy).rgb * bl.z;
	ALBEDO = alb * tint.rgb;
	ROUGHNESS = rgh;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = normal_strength;
	}
}
