// Teren: trzy warstwy tekstur (trawa, błoto, ściółka) mieszane maską drogi i lasu,
// do tego pola: zaorana ziemia w skibach, ściernisko po życie i ugór (kanały B i A maski).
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

	vec3 gn = texture(grass_normal, uv).rgb;
	vec3 fn = texture(forest_normal, uv).rgb;
	vec3 dn = texture(mud_normal, uv * 0.8).rgb;
	vec3 nbase = mix(gn, fn, forest);

	// pola: skiby biegną wzdłuż pasa (oś x), co ok. 0,45 m
	float field = m.b;
	float ftype = m.a;
	float furrow = sin(wpos.z * 6.2831 / 0.45 + var_n * 2.0);
	vec3 plowed = d * vec3(0.62, 0.52, 0.42) * (0.78 + 0.22 * furrow);
	vec3 stubble = mix(g, texture(grass_albedo, uv * 2.0).rgb, 0.5) * vec3(1.55, 1.2, 0.55) * (0.9 + 0.1 * sin(wpos.z * 6.2831 / 0.25));
	vec3 fallow = g * vec3(0.95, 0.9, 0.8);
	float w_plow = 1.0 - smoothstep(0.2, 0.3, ftype);
	float w_fallow = smoothstep(0.7, 0.8, ftype);
	vec3 fcol = mix(mix(stubble, plowed, w_plow), fallow, w_fallow);
	vec3 fn_field = mix(gn, normalize(dn + vec3(0.0, furrow * 0.45, 0.0)), w_plow);
	base = mix(base, fcol, field);
	nbase = mix(nbase, fn_field, field);

	ALBEDO = mix(base, d * vec3(0.85, 0.8, 0.75), mud);
	NORMAL_MAP = mix(nbase, dn, mud);
	NORMAL_MAP_DEPTH = 1.2;
	float gr = mix(texture(grass_rough, uv).r, texture(forest_rough, uv).r, forest);
	ROUGHNESS = mix(gr, texture(mud_rough, uv * 0.8).r * 0.75, mud);
}
