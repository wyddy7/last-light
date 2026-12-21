shader_type sky;
render_mode use_debanding;
#include "heavens.gdshaderinc"
void sky() {
	COLOR = AT_CUBEMAP_PASS ? heavens(EYEDIR, TIME, 2, 0.0) : heavens(EYEDIR, TIME, 6, 1.0);
}
