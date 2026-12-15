// Teren: trzy warstwy tekstur (trawa, błoto, ściółka) mieszane maską drogi i lasu.
shader_type spatial;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D mask : filter_linear;
uniform float world_size = 64.0;
uniform float tile = 0.28;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * tile;
	vec2 uv_far = wpos.xz * tile * 0.23;  // druga skala rozbija powtarzalność
	vec4 m = texture(mask, wpos.xz / world_size + 0.5);
	float var_n = texture(mud_rough, uv_far).r;
	float mud = smoothstep(0.15, 0.6, m.r + (var_n - 0.5) * 0.35);
	float forest = m.g;

	vec3 g = mix(texture(grass_albedo, uv).rgb, texture(grass_albedo, uv_far).rgb, 0.35) * vec3(0.82, 1.0, 0.7);
	vec3 f = texture(forest_albedo, uv).rgb;
	vec3 d = texture(mud_albedo, uv * 0.8).rgb;
	vec3 base = mix(g, f, forest);
	ALBEDO = mix(base, d * vec3(0.85, 0.8, 0.75), mud);

	vec3 gn = texture(grass_normal, uv).rgb;
	vec3 fn = texture(forest_normal, uv).rgb;
	vec3 dn = texture(mud_normal, uv * 0.8).rgb;
	NORMAL_MAP = mix(mix(gn, fn, forest), dn, mud);
	NORMAL_MAP_DEPTH = 1.2;
	float gr = mix(texture(grass_rough, uv).r, texture(forest_rough, uv).r, forest);
	ROUGHNESS = mix(gr, texture(mud_rough, uv * 0.8).r * 0.75, mud);
}
