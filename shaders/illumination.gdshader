// Tryb "iluminacja", teren i wszystko bez malowanego materiału: płaskie plamy barw z palety
// pigmentów, kontur atramentem, pergamin i złocona rama.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;
stencil_mode read, compare_equal, 0;
#define MODE 0
#include "res://shaders/illumination.gdshaderinc"
