shader_type spatial;
render_mode cull_disabled;
// What throws a tree's shadow near by: a fixed share of its twigs, so that the shadow stays as it is while the tree's
// own detail changes. Further off the tree's picture throws it (tree_far.gdshader), and here it ends in dots that are
// far smaller than the soft edge of a shadow.
//KIND
#include "res://shaders/tree_leaves.gdshaderinc"

void fragment() {
#ifndef BARK
	if (texture(twigs, UV).a < 0.5) {
		discard;
	}
#endif
	if (dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
}
