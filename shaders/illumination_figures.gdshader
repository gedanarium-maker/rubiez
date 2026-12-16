// Tryb "iluminacja", postacie (stencil 2): ostre barwy strojów i cienki kontur sylwetki.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;
stencil_mode read, compare_equal, 2;
#define MODE 2
#include "res://shaders/illumination.gdshaderinc"
