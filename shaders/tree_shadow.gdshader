shader_type spatial;
render_mode cull_disabled;
// What throws a tree's shadow near by: a fixed share of its twigs, so that the shadow stays as it is while the tree's
// own detail changes. Further off the tree's picture throws it (tree_far.gdshader), and here it ends in dots that are
// far smaller than the soft edge of a shadow.
uniform bool has_leaves = true;       // or the bark of trunk and boughs
#include "res://shaders/tree_leaves.gdshaderinc"

void fragment() {
	if (has_leaves && texture(twigs, UV).a < 0.5) {
		discard;
	}
	if (model_share < 1.0 && dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
}
