# Plants

All plants are made by the scripts in this folder, from fixed numbers and seeds. Nothing is downloaded.

| Script | What it makes |
|---|---|
| `build_plants.py`, `bake_trees.gd` | `data/textures/noise_mix`, and the plants there were before, `alpine_plants*` and `alpine_trees*`: only drawn with `--grown-trees=off` |
| `build_trees.py` | The grown trees in `data/trees/`, and the twigs that the low plants are put together from. Used where `cover.trees.grown` in a `track.json` is `true`: all of Vršič |
| `build_trees.py --set=coast` | The trees and scrub of Cormorant Coast in `data/trees/coast/`. Used where `scenery.open_land.trees` in a `track.json` is `"coast"` |
| `build_trees.py --set=city` | The trees of Ljubljana in `data/trees/city/`. Used where `green.set` in a `track.json` is `"city"` |

## Grown trees

```powershell
python tools/plantbuilder/build_trees.py
```

Needs numpy, scipy and Pillow, and the engine from `tools/engine/get_engine.py` (or `--engine="<command>"`), which has to be able to draw; no window opens. It takes about fifteen minutes on an idle computer, most of them for the three checks at the end, and twice that beside other work. `--only=twigs,models,far,compare,follow,before` does some of the steps, in this order:

1. `twigs` (`trees_twigs.py`) draws sixteen twigs needle by needle and leaf by leaf, with their relief: `twigs.dds`, `twigs_relief.dds`. Four of spruce, four of beech, three of larch, and one each of dwarf pine, fern, a bush, bilberry and flowers. Their order is `Twig` in `scripts/track/low_plants.gd`.
2. `models` (`trees_grow.py`, `trees_mesh.py`) grows the trees: trunk, branches, and a card with a twig's picture for each twig. Every card and branch has a rank and knows where on its parent it is attached. All levels of detail are the first so many triangles of the same mesh. It stops if a tree is wider than `crown()` in `scripts/track/forest.gd` allows, for the road is kept clear by that.
3. `far` takes pictures of the full trees from eight sides at three heights: colour in `far.dds`, facing, openness and depth in `far_relief.dds`.
4. `compare` (`trees_compare.py`) draws every level at the size at which it takes over, next to the full tree and to the level before it, with the sun behind the viewer, with the sun ahead and in a storm. It prints how much of the outline they share and how far coverage, brightness and colour differ, and ends with code 1 if one is outside `LIMITS`. `compare.png` in the work folder (`build/trees`) shows them side by side.
5. `follow` (`trees_follow.py`) goes away from one tree, from 1.2 to 3.3 heights in steps of 3 %, with the shadow it has in the game, on the highest, the middle and the lowest preset and in eight kinds of light, with the tone curve of the game and a lamp that throws no shadow, as the car's. All is compared with the first picture: brightness, contrast, coverage and the shadow on the ground, and how much each changes from one step to the next. A tree that turns pale, loses its shading or has holes while it changes to the picture fails here. `follow_*.png` show it.
6. `before` (`trees_before.py`, `tree_look.gd`) looks at 25 trees where they stand on Vršič, in the game at noon, with a low sun and when it is overcast, from 1.2, 2.2 and 3 heights, and once in their own colours without light. It compares each kind with the trees that stood there before: its colour, how light the crown is and how light the darkest tenth of it. What those were like is kept in `trees_before.json`.

`--only=values` only writes the values of `TREES` that the game reads as they are (colours, light, when levels change, wind) into `trees.json`: enough after changing one of them.

What each tree is like stands in `all_trees()` at the end of `trees_grow.py`; when its levels change stands in `TREES` in `build_trees.py`. There too: `leaf`, the colour of its leaves times that of the twigs' pictures, so it is not baked into anything; `sky_deep` and `deep_far`, how much darker the light of the sky gets inside its crown, near by and in the picture; `bend` and `boughs`, how far its trunk leans and its boughs bob in the wind; `pale`, how much lighter its picture is drawn than it was taken, as fewer dots of a small picture lie in the sun; `lets`, how much light its crown lets through beyond the others' (near by, far off, both again for light from above, and both again for one who has the light behind); `thin_far`, how much of it comes through a leaf; `dense`, 1 for a crown that keeps deep shade between its boughs far off too, as a spruce's. A new tree needs its own, or `follow` finds it darker or lighter from 1.3 heights on. At most 12 trees fit into `far.dds`, in two columns, for a picture may be 16384 dots high and no more. In `bark`, `streaks`, `peel` (strips of old bark that hang on) and `moss` are for smooth trunks, and `foot` draws the foot wider than the trunk that a car meets.

Which tree stands where decides `_grown_row()` in `scripts/track/forest.gd`: by kind, height (under 13 m the young one; there are three young beeches) and a bit of the tree's number. Places, heights and trunks come from `trees.bin` and are the same as ever.

In the game a tree near by is a model that loses twigs as it gets smaller on the screen: they shrink into their branch while the others grow and cover for them. At 1.8 times its height away (on 1440 lines) the picture takes over, over 26 m, or less for a small tree; over 9 m where no upscaler melts the dots of that change together. The shadow of its twigs ends before that, at 1.4 heights. From there the crown works out its own shade from how open each spot is, how high up, how far the light has come through the crown, and where the sun stands (`crown_lets()` and `way_through()` in `tree_light.gdshaderinc`; a lamp throws no shadow, so it is left out there), and the picture's shadow falls on the ground. That shadow would put half of its own crown in the shade a second time, so each spot looks up its shadow just in front of it (`before_card()`; the game tells it where the sun stands in the shader global `light_from`). With Shadows at Low or off it does so at any distance. Trees whose shadow falls on the road or within 30 m of it at any hour throw it as far as the sun's shadows reach (400, 400, 650 and 800 m by the Shadows setting, the last fifth fading out), so that the road does not get dark in front of the car. `_fall_on_road()` in `forest.gd` finds them from the way of the sun in the sky, about 24,000 of Vršič's 284,000, and keeps them in `user://cache`. All others end at 140 m on the highest plants setting, and so do these under a closed sky. `--grown-trees=off` shows the plants there were before, and `--grown-without=near,shade,far,farshade,mirror` leaves parts out to measure what they cost; the names of `_models` in `forest.gd` do too, such as `grass`, `grass-` (the lighter one further off) or `bush0`.

The puddles' mirror (`scripts/world/mirror.gd`) shows the far pictures only, at any distance up to 300 m, on a render layer that no other camera sees. They are the same batches with the same wind, drawn by `tree_far.gdshader` with `MIRROR`: two pictures laid over each other instead of dots, no look at which bough shades which, and nothing below the water's surface.

### The trees of the coast

`coast_grow.py` grows them and `coast_twigs.py` draws their twigs and those of the scrub: three cypresses bent by the wind, two old ones, three pines and a young one, three oaks and three gums. They go through the same steps with `--set=coast`; their values are in `COAST` in `build_trees.py`, and what the trees before were like in `trees_before_coast.json`.

Many are two to almost four times as wide as they are tall. `wide` in `trees.json` says how much wider than tall one unit of the model is drawn. Those with `broad` have pictures twice as wide as they are high, four in a row instead of eight; all pictures are half as fine as on Vršič, as these trees stay models for longer: 10 heights away, pines and gums 9. `sway` and `shade_to` at the head of `trees.json` hold for the whole set: how fast these trees move, and how far away twigs throw shadows. With `metres` in `sway`, `bend` is how many metres the top leans in a gale and not an angle, so a large tree moves as far as a small one of its kind, as before.

`scripts/track/open_land.gd` draws them, and the scrub and grass. Which tree stands where, how tall and how thick, still comes from `Scatter`, with the same random numbers as ever, so what a car can hit has not changed; a model is put so that its trunk stands on the solid one. `lean_deg` in `open_land` is where the wind bends them to.

`deep_turn` lets the far pictures turn with the viewer: each spot is drawn where it would be seen from there, by the depth the picture holds. The city's have it too.

### The trees of the city

`city_grow.py` grows them and `city_twigs.py` draws their twigs: two limes, a plane, a horse chestnut, a maple, a birch, one that grows as a column, a young street tree, one with many stems for scrub, a tall broad-leaved tree for the woods and two spruces. Their values are in `CITY` in `build_trees.py`. The sheet of twigs keeps the order of `LowPlants.Twig`, so bushes, ferns and flowers find theirs in it; in the place of the bilberry is a hedge's twig, in that of the meadow herbs are daisies, dandelions and clover.

`scripts/track/city_green.gd` draws them. Which tree stands where, how tall and how wide, all comes from the track's files, see "What grows in the town" in `docs/TRACK_PIPELINE.md`.

## Low plants

`scripts/track/low_plants.gd` puts them together when the game starts: grass of single blades, flowers, ferns, bilberries, two bushes and a young spruce, and it draws the dwarf pines of `plant_models.gd` with the new needles. One shader does all of them, as each further one takes the driver a second or more on the very first start. `_low_grass()` and `_bushes()` in `forest.gd` say what grows where: ferns and bilberries under trees, bushes and young spruces where the forest ends, grass and flowers on meadow, three more tufts a square metre within 9 m of the road. None of it is solid.

A tuft takes the colour of the ground under it, and grows only where the ground is not drawn as rock. `GroundCover.looks()` works both out with the same sums as `alpine_ground()` in `alpine.gdshaderinc`: whoever changes one has to change the other.

A blade faces half up, like the meadow, and half to the side one sees. With up alone a lamp beside the viewer hardly lights it, and tufts stood black before a bank in the headlights.

On the coast `open_land.gd` plants coyote brush, sage and lupine in patches and hollows, buckwheat, poppies, ice plant near the edge, and dry grass that takes the colour of the ground. `look()` works out that colour, rock and sand with the same sums as `ground_grass()` in `terrain.gdshader`: whoever changes one has to change the other. The plants have random numbers of their own and none is solid.

### For snow

None is drawn yet. What it needs is there at every level: which way a spot faces, and how open it is to the sky, from 0 (deep in the crown) to 1 (nothing above it). All levels of a tree are the first triangles of one mesh, so a point has the same numbers at each of them.

| Shader | Facing in the world | Openness |
| --- | --- | --- |
| `tree_leaves.gdshader` | `crown_v`, which is in view space: `(INV_VIEW_MATRIX * vec4(crown_v, 0.0)).xyz`. Not `NORMAL`, which turns with each twig | `COLOR.a`, worked out from how dense the leaves are all round |
| `tree_bark.gdshader` | `NORMAL` in `fragment()`, turned into the world in the same way. The relief is only laid on it afterwards | `COLOR.a` |
| `tree_far.gdshader`, also as `MIRROR` | `normalize(to)` | `open`, the length of the facing in `far_relief.dds`. The smaller pictures of the sheet average it on its own, so it does not sink with distance |
| the shader in `low_plants.gd`: scrub, dwarf pines, ferns, herbs, grass | `NORMAL` in `vertex()`, times `MODEL_MATRIX`; for `puffs` it is in the world already. For grass `slope_w`, the way the ground below it faces. Not in `fragment()`, where it leans towards the viewer | `COLOR.a`: about 0.3 at the foot of a blade or a frond and 1 at its tip. The colour that comes with each plant has 1 in alpha and must keep it |

Snow lies where the facing points up and the spot is open: something like `smoothstep(0.3, 0.7, facing.y) * smoothstep(0.35, 0.8, open)`. On a far tree `COLOR.a` is not openness but which tree it is.

### Traps

In a shader, `dFdx`, `dFdy` and `texture()` belong above the first `discard`. Below it the neighbours of a dot may be gone, and with them its size: whole slabs of the far trees were missing. `follow` finds this.

A uniform must not have the name of a variable inside a function of a shared include: the engine then takes the uniform there too, without a word. A uniform called `pace` made the trunks near by stop rocking (`trunk_sway()` in `tree_sway.gdshaderinc` has a `pace`). The storm in `compare` finds this.
