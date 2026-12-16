// Tryb "iluminacja", budynki (stencil 1): malowane tekstury zostają ostre, dochodzi kontur i pergamin.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;
stencil_mode read, compare_equal, 1;
#define MODE 1
#include "res://shaders/illumination.gdshaderinc"
