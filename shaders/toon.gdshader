// Cieniowanie komiksowe: światło w kilku pasmach zamiast gładkiego przejścia
// oraz lekkie ziarno, które łamie płaskie powierzchnie jak faktura farby.
shader_type spatial;
render_mode specular_disabled;

uniform vec4 albedo : source_color = vec4(0.55, 0.5, 0.44, 1.0);
uniform float bands = 3.0;
uniform float grain = 0.07;
uniform float grain_scale = 9.0;

varying vec3 world_pos;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = hash(floor(world_pos * grain_scale));
	ALBEDO = albedo.rgb * (1.0 - grain + n * grain * 2.0);
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float q = floor(ndl * bands + 0.35) / bands;
	DIFFUSE_LIGHT += q * LIGHT_COLOR / PI;
}
