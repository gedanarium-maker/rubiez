// Płomień: jasny, bez cieniowania, lekko faluje.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 color_low : source_color = vec4(0.91, 0.45, 0.16, 1.0);
uniform vec4 color_high : source_color = vec4(1.0, 0.78, 0.39, 1.0);
uniform float speed = 7.0;

void vertex() {
	float h = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	VERTEX.x += sin(TIME * speed + VERTEX.y * 6.0) * 0.06 * h;
	VERTEX.z += cos(TIME * speed * 0.8 + VERTEX.y * 5.0) * 0.05 * h;
}

void fragment() {
	ALBEDO = mix(color_low.rgb, color_high.rgb, clamp(UV.y, 0.0, 1.0));
}
