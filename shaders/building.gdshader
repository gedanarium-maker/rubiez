// Budynki: tekstury PBR rzutowane trójpłaszczyznowo w przestrzeni świata, jak w StandardMaterial3D,
// plus wycięcie: gdy dach albo ściana zasłania gracza, w okręgu wokół niego robi się prześwit
// (z ditheringiem na brzegu), żeby postać była zawsze widoczna, jak w klasycznych grach izometrycznych.
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float scale = 1.0;
uniform float normal_strength = 1.0;
uniform float cut_radius = 2.6;

global uniform vec3 player_pos;

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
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
		if (pattern >= edge * 0.75) {
			discard;
		}
	}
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
