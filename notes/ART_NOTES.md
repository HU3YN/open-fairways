# Art integration

## Existing game assets

The golfer and caddie share the rig. Keep the per-surface overrides and the eye texture. The crowd still uses UV region and joint IDs. All prop node names and attachment origins are unchanged. Gallery prop LOD generation is enabled. The older generators under tools produce the previous designs, so keep the revised GLBs when rebuilding other assets.

## Round 14 terrain integration

SurfaceArt loads seven ground layers into texture arrays at runtime. The laptop path samples colour only. Each directory under `res://assets/terrain/` contains a standalone `material.tres` for look development plus `albedo.png` (sRGB), `normal.png` (OpenGL +Y) and `roughness.png` (linear red). All repeat, use mipmaps and are 1024 square.

| Surface | Initial repeat in metres |
| --- | ---: |
| green | 0.65 |
| fairway | 1.1 |
| fringe | 1.1 |
| rough | 1.4 |
| bunker | 1.6 |
| dirt | 1.5 |
| bark | 1.0 |
| rock | 2.4 |

The table gives the base scales. The course shader multiplies the four turf UV scales by 0.54 to keep the grain visible at address. The colour treatment uses the existing surface masks and runs before the cup and putting grid. Bark is a separate material. Its maps would need cylindrical trunk UVs or a projection in the foliage shader.

## Vegetation integration

Round 14 uses `res://assets/botany.glb` as a mesh library for oaks and shrubs. All six children have local origins at ground level. Select one mesh per batch instead of placing the entire library. Keep procedural placement, clearances and collision unchanged.

| Nodes | Material override | Suggested use |
| --- | --- | --- |
| RidgeOak_near / RidgeOak_far | Existing foliage material with leaf_tex | Broadleaf trees about 11 m tall. Switch to far around 45 m. |
| Myrtle_near / Myrtle_far | Same foliage material | Edge shrubs about 1.6 m tall. Switch around 20 m. |
| BentFescue | Existing grass material | Close accents only. Replace a few existing clumps within 10 m. |
| FieldDaisy | Existing flower material | Sparse clusters along rough edges within 15 m. |

The foliage shader expects the game's existing leaf texture on the cards. Negative UVs mark solid geometry. Vertex alpha separates wood and leaves or stems and petals. Grass uses V for height and U for blade width. Keep the lighter procedural clumps at distance and use the existing MultiMesh culling. Profile these starting distances on target hardware.

The updates in foliage.gdshader, grass.gdshader and flowers.gdshader also apply to existing vegetation. BentFescue and FieldDaisy remain optional replacements for the procedural clumps.

## Visual QA

On the first parkland tee, grass grows through the cart path on the left. Claude can suppress procedural grass within the cart path ribbon when placing clumps. The grass shader has no path mask. Also check the caddie’s raised hand beside the bag in the standing pose.

The tee, gallery and approach were compared against 5bface4 on Godot 4.7.2 Compatibility at quality 0. The tournament bag, golfer, tee markers, cloud shapes and course shading load through existing paths. Check Forward+ and laptop GPU frame times before release.

## Matte finishes | runtime handoff for Claude

Godot replaces the golfer's imported finishes in `scripts/golfer_model.gd`. The baked colour and seam shading survive. The bright stripe on the shoe and the white trouser edges come from the replacement materials. These values were tested on a separate Godot instance under the same light. They are pending integration in `material_for`. Leave absent zero parameters at their defaults.

Surface | roughness_base | specular_amount | rim_amount | clearcoat_amount | shine_amount
---|---:|---:|---:|---:|---:
Skin | 0.73 | 0.17 | 0.012 | 0 | 0.05
Hair | 0.77 | 0.17 | 0.018 | 0 | 0
Eyes | 0.27 | 0.38 | 0 | 0.12 | 0
Shirt | 0.94 | 0.105 | 0.015 | 0 | 0
Trousers | 0.93 | 0.095 | 0.012 | 0 | 0
Cap | 0.92 | 0.12 | 0.014 | 0 | 0
Shoes | 0.8 | 0.15 | 0 | 0 | 0
Belt | 0.76 | 0.16 | 0 | 0 | 0
Glove | 0.84 | 0.14 | 0.01 | 0 | 0
Metal | 0.52 | 0.36 | 0 | 0 | 0

For TeeMarker paint in `scripts/props.gd`, disable clearcoat and use roughness 0.76 and metallic_specular 0.16. Include roughness and specular in the paint cache key so other props with the same colour retain their finish. Check the white marker under the noon sun. Its paint still clips in the test and may need a darker base colour.

## Round 16 integration (Claude)

Wired in from art/matte-finishes (f5ab514, which includes art/club-championship):

- `scripts/golfer_model.gd`: the matte table above is in `MATTE`, applied in `material_for`. Zero values are skipped where the surface has no such parameter, so absent ones keep their defaults.
- `scripts/props.gd`: TeeMarker paint has no clearcoat, roughness 0.76, metallic_specular 0.16, and the paint cache key includes roughness and specular. A marker colour brighter than 0.85 luminance is darkened by 12% so the white marker no longer clips at noon.
- Cart path grass: `HoleWorld.clear_grass_along()` removes procedural grass clumps within 1.85 m of the path centre line (ribbon half width 1.25 m plus 0.6 m). `CourseFurniture` calls it once the path is laid. No shader change.
- `shaders/foliage.gdshader`: the canopy core leaf lookups are skipped once `detail_fade` reaches 0, which gives the same image. The fade distances are now the uniform `core_detail` (default 52 to 155 m, unchanged). The laptop renderer sets it to 25 to 70 m. Astra's crown shading cost about 10% in the laptop frame-time test; after this change it costs about 5% compared with round 15.

Still open for art:

- The coloured squares (red, blue, purple, black) in far tree lines on Forward+ Ultra are still there in this branch. The cause is a NaN normal reaching screen-space lighting. A candidate fix is on the unmerged branch round15-art-wip; it was not merged.
- BentFescue and FieldDaisy are not placed yet. The procedural clumps stay in use.

## Course naturalism

The existing oak and shrub paths load the revised near and far models. Keep the same foliage material and leaf texture. The shader bends the upper crown slightly per instance. Ground positions and collision shapes stay unchanged.

## Highlands

The sky draws three distant ridges behind the existing hill meshes. Only the visible sky changes. The ambient cubemap stays as before. On the four current courses the rough colour ratio distinguishes the cool alpine, parkland, coastal and dry palettes. This is independent of the time of day. If those colours change or another course is added, Claude should pass the course kind to the sky shader explicitly from WorldEnv. The generated ranges have no collision or near-field parallax.

The near grass fan uses HoleWorld._grass_clump's unindexed nine-corner layout and constant U. Keep the four-segment fescue's upward normals distinct. Revisit the width calculation if the mesh becomes indexed. The fan collapses to the existing stalk by 24 m, before the distance batches switch. The turf root sample fades away by 14 m.

Check hardware frame times and the Forward+ colour response before release. Compatibility captures here use software rendering.

## Field Study

The existing SurfaceArt array loads the new 1K green, fairway, fringe and rough textures. Keep the current layer order and mipmaps. A second rotated albedo sample blends in between 1.6 m and 11 m for grass layers only, ending with the normal art distance fade. This adds texture bandwidth. Check laptop GPU timings before release. No Terrain3D plugin or external library is needed at runtime.

The oak and myrtle have higher detail nearby. The far versions retain the leaf cards while simplifying the solid parts. Keep existing switch distances. The golfer now wears stone twill so folds remain visible when the trousers are in shadow. The rig, material order, indices, joint weights and UVs are unchanged.

Matched views were captured with Godot 4.7.2 Compatibility on Cedar Hollow hole 1 at quality 0. See the cart path update below for the new aggregate material.

## Tournament Grounds

[Compare the previous and updated clubhouse and tee in Godot](tournament-grounds.jpg)

Keep the external 512 px maps in assets/architecture alongside life.glb. Their import settings provide mipmaps for the roof and façade at distance. Use the existing Godot mesh LOD imports. The golfer retains all 163 joints, skin weights and ten surfaces.

The visual changes in scripts/world_env.gd balance sunlight, ambient fill, contact shading, shadow softness, colour and fog. scripts/landscape.gd now assigns shaders/foothills.gdshader to the hill rings and reads the active haze when the mesh enters the tree. Rebuild the landscape if switching environments in place. shaders/water.gdshader softens glints. scripts/hole_world.gd and scripts/landscape.gd increase grass, fescue and flower density outside laptop mode. Check Forward+ and laptop frame times on hardware.

## Finish Study

Round 24 includes Claude's head correction f842ecb. This branch includes that correction and the art from Tournament Grounds. The polo has a softer dye, sculpted waist and sleeve folds, and unchanged skin weights. The existing 163 joints and ten material surfaces are intact.

### Torso correction in Round 26

The [old front and rear driver views](clearance/driver.jpg) document the regression before a595791. Keep the current trail arm solver when integrating the revised polo. The central chest and back tests detected contact on the old driver and 7-iron swings. With the Round 26 correction the production golfer passed head, cap, chest and back checks for all 14 clubs at full power, 361 poses per club. These are sampled at 60 Hz and cover the base mesh only.

### Reproduce from the imported project root

Run with Godot 4 and Blender 4.3. The default clubs are 0, 6 and 13. Set ALL_CLUBS=1 before capture to test the full bag. The first Blender command tests head and cap. The second adds front and back checks for the selected clubs.

```sh
export POSE_DIR="$(mktemp -d)"
godot --headless --script notes/clearance/capture.gd
blender -b --python-exit-code 1 -P notes/clearance/overlap.py
CHECK_TORSO=1 blender -b --python-exit-code 1 -P notes/clearance/overlap.py
```

A clean result prints 361 samples and an empty dictionary for each club. Each failing pair reports the number of affected frames, then first, last and peak samples as (frame, intersecting triangle pairs). The script skins the current base mesh using Godot bone poses. The torso test restricts the shirt to the central panels and the skin to the distal arms to avoid the sleeve seams. The checks cover selected triangles at sampled times. Recheck these selections after changing the rest pose or mesh.

## Round 25 integration (Claude)

Merged art/tournament-grounds (99e82fc) into main with these code-side answers to the notes above:

- Sky course kind: `scripts/world_env.gd` passes `course_kind` (arid, alpine, coast) to `shaders/sky.gdshader` from the course theme (`kind` desert or coastal, or `peaks` for alpine). The colour-ratio guess stays only as a fallback when `course_kind.x < 0`. All four courses get the same skyline as before.
- Cart path: `_path_material()` in `scripts/course_furniture.gd` now uses `res://assets/terrain/path/albedo.png`, `normal.png` and `roughness.png` if that folder exists (same format as the other ground layers, 1.2 m repeat, tinted by the course's path colour; the normal map is skipped in laptop mode). The shader falls back to fine aggregate grain if the maps are absent.
- Far-tree coloured squares on Ultra: the NaN-proof normal and colour checks from round15-art-wip are in `shaders/foliage.gdshader` (the needle texture from that branch is not).
- Grass through the cart path: already cleared since round 16 (`HoleWorld.clear_grass_along`); a check after the denser grass finds no grass, fescue or flower on the paving at Balanced or High.
- Caddie's raised hand: while carrying the bag his right hand now grips the strap low on the chest, and a strap is drawn from the shoulder to the hand (`scripts/caddy.gd`, `_place_strap`).
- Swing handoff: done on main (anim/finish-clearance); `tools/head_clearance.gd` has the head and cap checks (swing_metrics.gd lives only on the unmerged anim/swing-refine branch). The notes/clearance check is empty for clubs 0, 6 and 13.
- Not done: BentFescue and FieldDaisy are still unplaced, and bark maps still need trunk UVs or a projection.

## Cart path and finish verification

The 1K path maps tile every 1.2 metres. The colour map uses lossless import because the course tint amplifies small channel differences in compressed dark stones. The normal and roughness maps use VRAM compression. All three have mipmaps. Keep the existing laptop switch for the normal map.

[Compare the fallback and aggregate on the parkland path](clearance/path.jpg). The shader preserves the course tint by dividing the sampled colour by its mean. This limits light and dark variation on the stones, especially at a distance.

[Round 26 driver after the torso correction](clearance/driver-round26.jpg) uses the same camera angles and times as the earlier driver sheet. The upper row faces the chest and the lower row faces the back. Both the production mesh and the revised polo passed the full-power head and torso checks for clubs 0 through 13 using the Round 26 poses. The revised polo retains the same joints and weights.

## Lakeside

The course camera uses Godot ACES with an exposure of 0.96 and a white point of 6.0. Glow draws only from highlights above the HDR threshold. A zero glow_bloom keeps midtones out of the additive pass. The directional sun uses filtered shadows and a 0.53 degree angular diameter on Forward+.

| Surface or effect | Where to check |
| --- | --- |
| Procedural cloud noise, terrain normals and roughness | Existing terrain layers and cloud shadows on the fairway |
| Bark normal, colour, roughness and cavity shading | High and Ultra near trunks. Two vertical projections fade to vertex colour by 32 m |
| Fresnel rim and transmitted light | Grazing leaf edges and low-angle water |
| Ambient occlusion | High and Ultra on Forward+. Ultra also uses indirect lighting |
| Subsurface scattering | Existing golfer and caddie skin shader on Forward+ |
| Animated caustics | High and Ultra in sunlit shallow water, fading by 58 m |
| Volumetric fog and planar reflection | Ultra on Forward+ |

Laptop mode skips the mirror, bark maps, caustics, screen-space occlusion and volumetric fog. It keeps ordinary haze, wind ripples, procedural trunk grain and sky reflection.

The water pass reserves visual layer 20. Keep it visible on the main camera and excluded on the mirror. The terrain shader clips submerged ground for the mirror. Other props straddling the waterline may extend below it. One reduced resolution viewport tracks the nearest water mesh in the frustum within 180 m of its bounds. Other surfaces retain sky reflections. The cap is 640 pixels wide. Check GPU times on a discrete card before making Ultra the default.

### Repeatable pond check

Run after importing the project in Godot. The scene uses the first pond on course index 1. Each command writes a course capture and checks the active lighting options. Ultra also saves the separate reflection buffer. Use an existing directory for the second argument. The capture tool reduces the shadow atlas to 1024 and sky radiance to 64 on llvmpipe to limit software rendering cost. Those overrides apply only to this test.

```sh
mkdir -p /tmp/of-balanced /tmp/of-ultra
godot --windowed --resolution 800x450 --rendering-method gl_compatibility --script notes/lighting/pond.gd -- 0 /tmp/of-balanced
godot --windowed --resolution 800x450 --rendering-method forward_plus --script notes/lighting/pond.gd -- 2 /tmp/of-ultra
```

[Balanced and Ultra pond captures](lighting/lakeside.jpg) from Godot 4.7.2 on llvmpipe. The test reported zero mirror passes on Balanced and one on Ultra. The reflections include the opposite treeline and the yellow stake. These captures verify rendering only. Hardware frame times remain unmeasured.

## Meadow

[Matched flower and fescue close-ups](meadow/comparison.jpg) from Godot Compatibility show the parkland palette on a test patch. The camera, light, mesh seeds and plant positions are the same in both views. This is a material study. The course planting density is unchanged.

The flower shader reads Landscape._flower_mesh's five unindexed quads per stalk using constant U of 0.5. The clump still costs 70 triangles. Petal shapes and pollen detail simplify between 3.5 and 13 metres. The procedural fescue uses four six-corner segments per blade with an outward tilt of 0.3. Each tuft still costs 128 triangles. Seed heads and blade variation fade between 6 and 16 metres.

If changing either procedural mesh to indexed geometry, supply explicit UVs and part IDs first. Keep the imported FieldDaisy's negative UV sentinel. These changes require no new textures or placement code.

## Lakeside integration (Claude)

Tested art/lakeside (0172b35) on astra/lakeside-integration, on top of main at round 63. Code-side answers:

- Photo mode: the reflection node now runs with `PROCESS_MODE_ALWAYS` (set in `scripts/hole_world.gd`), so the mirror keeps following the free camera while the game is paused.
- Ground discard: the cut-out under the water in `shaders/terrain.gdshader` is now inside `#ifdef WATER_MIRROR`. `HoleWorld._terrain_shader()` compiles a copy of the ground shader with that define (cached once) only when the reflection will run (`_mirror_wanted()`: Ultra, not laptop, Forward+, a pond or sea on the hole). Every other setting keeps an opaque ground shader with no discard.
- Checks: `notes/lighting/pond.gd` passes on Balanced (0 reflections) and Ultra (1). `tools/head_clearance.gd` is clean for clubs 0, 6 and 13 with the revised polo. Full game tests pass; laptop frame times match main within noise in two runs, one in each order (llvmpipe only, so hardware GPU times are still unmeasured).

### Meadow integration and your checklist (Claude)

art/meadow (95916f4) is merged on astra/lakeside-integration with these code-side answers:

- BentFescue and FieldDaisy are placed. About one rough clump in seven becomes BentFescue within 12 m of the camera, and about half the white flower drifts on the parkland and links courses become FieldDaisy within 16 m. The swap is per plant: `shaders/grass.gdshader` and `shaders/flowers.gdshader` read `INSTANCE_CUSTOM.r` (1 = procedural stand-in, hidden inside `accent_near`; 2 = the model, hidden beyond it). Only the marked plants carry custom data, in their own batches (stand-ins in 80 m blocks, models in 10 m cells drawn near the camera); marking every grass batch cost about a fifth of the frame on the Compatibility renderer. FieldDaisy keeps its negative UV sentinel, so the meadow petal shapes leave it alone.
- Grass, fescue and flower batches sit on visual layer 19 (`HoleWorld.PLANT_LAYER`), which `shaders/planar.gd` leaves out of the mirror along with layer 20. The pond capture still shows the opposite treeline and the yellow stake.
- Checks: `notes/lighting/pond.gd` passes on Balanced (0 reflections) and Ultra (1). All 14 clubs at full power are clean in `tools/head_clearance.gd` (`ALL_CLUBS=1`) and in `notes/clearance/overlap.py` with and without `CHECK_TORSO`. `tools/reflection_test.gd` (Forward+, `--desktop`) covers play, photo mode while paused, the replay cameras, hole to hole and a new course from the menu.
- Frame times on llvmpipe, branch against main: Balanced and High even (Balanced 772 against 759 draw calls). Ultra runs at about half main's frame rate (1,818 against 844 draw calls) because the mirror renders the scene a second time; hardware GPU times are still unmeasured, as your Lakeside note says.


## Club Lounge

[Compare spectator faces, clothes, oak crowns and terrace windows](lounge/comparison.jpg) in a matched Godot lighting test. [See the lounge and the four clubhouse fronts](lounge/rooms.jpg). These captures use isolated game assets in Compatibility. The oak row deliberately repeats one mesh at a fixed rotation to show position-based variation.

The crowd keeps the original 27 meshes, palette and part UVs, vertex colours, indices and three detail levels per spectator. Face and cloth shading uses the rest pose and fades between 5 and 13 metres. Keep the seated body offset when reusing the gallery material. Branch spread and crown lobes use the instance origin so the near and distant versions share the same silhouette variation. Tree collision volumes are unchanged.

The front lounge occupies the ground floor behind the terrace windows. The four styles share a furniture layout with different finishes. The entrance remains closed. There is no player navigation or room simulation. The three added surfaces are Lounge, Glazing and Opal. The pendants are emissive meshes with no extra lights. Godot generated lighter lounge meshes on import. Retain LOD generation in life.glb.import and check transparency sorting if adding decals to the window glass.

### Club Lounge integration (Claude)

art/club-lounge (a47696a) is merged with one code-side change: the crown habit and lobes in `shaders/foliage.gdshader` (and the older lean) moved the leaves up to about 1 m from the ball's crown spheres. `TreeFactory.crown_bend` repeats the shader's crown bend on the CPU, and `HoleWorld._register_tree_collision` places and sizes the crown spheres with it. Keep the two in step if the foliage vertex bend changes.

Checks: all game tests pass; `notes/lighting/pond.gd` passes on Balanced and Ultra; all 14 clubs are clean in `tools/head_clearance.gd` and `notes/clearance/overlap.py` (head and torso); `tools/reflection_test.gd` passes. On llvmpipe, Balanced, High and Ultra frame times match main over paired runs (High two pairs about 2% apart). The clubhouse lounges render correctly on Balanced.


### Lounge finishes

[Matched Godot captures](lounge/finishes.jpg) show the previous interior, the revised interior and the current terrace view in Compatibility. The room uses one 1024 × 1024 mipmapped atlas shared by all four styles. The fabric seams, rug shadows and wood grain are baked into the colour texture. Moving the furniture would require moving the painted contact shadows too. The pendant diffusers remain emissive without adding lights.

The existing Lounge and Opal surfaces hold the new furniture and lighting geometry. Godot 4.7.2 generated three lighter levels for the Lounge surface of each building. Preserve the relative path from life.glb to architecture/lounge.png when moving assets.

### Lounge finishes integration (Claude)

art/lounge-finishes (f3c8e69) is merged with no code-side change: the commit touches only `assets/life.glb`, `assets/architecture/lounge.png`, notes and credits, so gameplay is untouched.

Checks: all game tests pass, including full rounds on the four courses and a championship round; `notes/lighting/pond.gd` passes on Balanced and Ultra; all 14 clubs are clean in `tools/head_clearance.gd` and `notes/clearance/overlap.py` (head and torso); `tools/reflection_test.gd` passes. On llvmpipe, frame times against main over paired runs: Balanced 1.39 against 1.35 s (775 draw calls each), High 1.93 against 1.92 s, Ultra 5.6 against 5.4 s (1,810 draw calls each), all within the usual spread. In-game captures on all four courses show the lounges, terrace seating, spectators and tree crowns correctly on Balanced.

Found during that check, older than this branch: on a sloped site the clubhouse could stand clear of the ground on its low side (seen on Ironwood Ridge), because the site test sampled a ring smaller than the footprint and allowed more fall than the 1.8 m plinth covers. Round 64 fixes the placement in `scripts/course_life.gd`; the models need no change.

## Round 70 lighting (Claude)

Balanced and High only; Ultra keeps its look.

- The turf "dye" in `shaders/terrain.gdshader` (from the turf commit 19f44c1) multiplied the rough by (0.568, 0.58, 1.17) and the first cut by (0.57, 0.68, 1.06). With the course's rough colours that gives an albedo of hue ~145 with very little red (about 0.12 in sRGB), and the filmic (ACES) curve crushes that low red further, so sunlit rough rendered teal (in-game hue 145-155) and its shade near-black teal. The two dyes are now uniforms (`rough_dye`, `fringe_dye`) with your values as defaults; HoleWorld sets `WorldEnv.TURF_DYE` on Balanced and High: rough (0.78, 0.74, 0.92), first cut (0.66, 0.72, 0.94). Sunlit rough now renders hue ~100-115 (olive to mid green). Fairway and green dyes are unchanged.
- If you rework the turf textures or dyes, please aim for an albedo whose red stays above ~0.2 (sRGB) for the rough: darker than that, ACES pushes it toward saturated blue-green whatever the light does. Ultra still uses the old dye; worth checking whether the new one looks better there too (with SSIL's bounce it may matter less).

## Round 74 water reflections (Claude)

Balanced and High only; Ultra keeps the planar mirror and render layer 20 stays reserved for water.

- Ponds and creeks now reflect the banks, trees and flags without the mirror: `shaders/water.gdshader` reflects the view ray off the gently rippled surface and walks it across the depth buffer (8 steps on Balanced, 12 on High, then three halvings), and where it passes behind something drawn on screen it reflects that colour, weighted by the existing Fresnel term. Misses keep the sky reflection your Lakeside table describes. The march only runs when `use_planar` is off and `ssr_steps` > 0, so Ultra with the mirror skips it; the sea keeps `ssr_steps` 0.
- Water also fades out over its last 14 cm of depth, so the waterline is a soft wet edge instead of a hard cut (foam on the sea is unaffected).
- Known limit: a screen-space reflection can only show what is on screen. Very close to a bank, where the reflected ray leaves the picture at the side, the reflection fades back to sky in visible steps. A terrain wetness band at the waterline, or reed/stone props at pond edges, would hide that edge well if you want to add them.

## Round 76 turf and ground detail (Claude)

Shader maths only (`shaders/terrain.gdshader`); no texture was edited, and Balanced gains no texture read (it loses one on far ground).

- Mowing stripes now behave like real ones: a pass looks light when its blades lie away from you and dark when they lie toward you, so the bands swap when you turn round, fade when you look across them and stand out more at low angles. Edges are crisp close up and fade out (instead of shimmering) once a band is a pixel or two wide. Greens are striped a greens mower's width (1.1 m) along the line of play.
- Fixed shadow acne on the ground: the turf shadowed itself in fine contour bands that read as rings and wood grain on every sunlit fairway and green (it disappeared with the sun's shadows off and stayed with flat albedo and no normal map). The ground is now drawn 0.3 m further from the sun in the sun's shadow map only (`shadow_push`), so trees, the golfer and props still shadow the turf exactly as before.
- The detail normal map is also faded by how much ground a pixel covers (and not read once gone), so its sub-pixel bumps no longer flicker at a distance.
- Rough: clumps with shaded hollows (from the noise already read); a darker band where the rough stands up beside the first cut.
- Bunkers: sand a little darker (it clipped to white), floor raked in straight strokes with tine furrows that tilt the normal, edge rakes round the slope, a narrower shaded soil face and a lit turf lip.
- Divots in the landing zones, on the approach and on the tee, and worn turf where golfers step off the cart path and walk off the tee, all procedural.

Requests, if you want to take the ground further:
- A tileable **divot / sand-and-seed patch** decal set (albedo + normal, 512 px, a few variants on one sheet). The shader draws flat ellipses today.
- A **raked sand** normal map (straight tine furrows, ~2.5 cm pitch, tileable across about 1 m) for `assets/terrain/bunker/`. The current bunker normal reads as grain only, so rake lines come from maths.
- A **macro variation** texture for turf (a 1024 px greyscale, tileable over ~40 m, soft patches and wear) would break up the medium-distance repeat better than the noise does. It could go in a spare channel of an existing texture so Balanced needs no extra read.

## Round 78 (Claude)

Ultra rough colour, and Morning and Golden hour on every level. Midday on Balanced and High is unchanged.

- Ultra now uses `WorldEnv.TURF_DYE` for the rough and first cut, like Balanced and High. With your original dye the Ultra rough rendered dark teal (shade hue ~148 at the tee and from above); SSIL's bounce light didn't rescue it. With TURF_DYE it reads olive to mid green (hue ~89 sunlit, ~112-123 in shade), close to Balanced. Ultra is still a little darker in the rough than Balanced because of SSAO and the denser grass blades, which looks right. The shader keeps your values as its defaults; HoleWorld overrides them on every level now.
- Golden hour: the low sun lights flat ground weakly (at 12 degrees it delivers about a fifth of its strength), so in a real evening photo the open sky fills the shade and the camera exposes the land brighter. Ours kept the midday exposure and lowered the fill, so shade went near-black green (Balanced shade about RGB 5-13, 15-34, 0-9). Exposure is now x1.3 for Golden hour and the fill 1.7 (was 0.8); shade sits around RGB 16-30, 38-59, 5-17 and sunlit turf reads golden yellow-green.
- Morning: the mist was a white wall over the far half of the course on Balanced, so the fog is x1.25 the course's (was x1.7). The sun is a touch warmer, the fill a little stronger and exposure x1.1.
- Matched captures are in the round's notes (/tmp/r78_compare on the build machine). If you rework the golden-hour sky or turf, a slightly cooler tint in deep shade would be more photographic, but keep the rough's red above about 0.2 (sRGB) or ACES turns it teal again.

## Round 88 (Claude)

Course life on a playing day, all in code (`scripts/course_life.gd`), using the existing crowd people, life.glb carts and the rake prop; no asset was edited.

- Birds are a procedural 40-odd-triangle silhouette (`CourseLife._bird_mesh()`, flapped by `shaders/life_birds.gdshader`): small dark birds on the parkland courses, pale gulls on the coast, bigger dark birds in the desert. They cross the sky in loose flocks and feed on the fairway ahead, flying off when a ball lands near them.
- The greenkeeper raking the neighbouring hole's bunker uses `Props.rake()`; his arms hang at his sides because the crowd meshes have no hold-a-tool pose.

Requests, if you want to take it further:
- A tiny **bird** mesh set in life.glb (perched with wings folded, wings up, wings down; under 150 triangles each, beak along +Z, about 0.4 m span for a songbird and 1 m for a gull). The code would swap them in for the procedural silhouette with no other change.
- A **hold a long tool** arm pose for one of the standing crowd meshes (both hands together at hip height, forward), for the greenkeeper's rake and a marshal's sign.

## Round 91 (Claude)

A photographic look for High and Ultra on the full renderer (`WorldEnv.photo_level()`); Balanced and laptop mode are unchanged.

- Sky (`shaders/sky.gdshader`, `photo_sky()`): the visible sky now darkens about 90 degrees from the sun, deepens toward the zenith, goes milky in a thin band on the horizon, has a tight bright aureole round the sun and, with a low sun, a faint rose band opposite it. The sun disk is smaller (about 0.47 degrees radius) with limb darkening. None of this reaches the radiance cubemap, so the scene's lighting and reflections are as before.
- Colour grade (`WorldEnv._grade()`): a 32x32x32 lookup table per time of day in the existing tone-mapping pass. Vivid greens turn slightly toward olive and lose a little saturation; split toning (midday near neutral, morning cool shade with pale warm highlights, golden hour warm highlights over cooler shade); the deepest shadows open slightly. If you repaint turf or foliage textures, judge them on High or Ultra: they now read about 5-10% less saturated there than on Balanced.
- Morning dew (`dew` uniform in terrain and grass shaders): a faint wet sheen on the mown turf toward the low sun.

## Round 95 (Claude)

Course dressing, all in code (`scripts/course_furniture.gd`); no asset was edited.

- Tee markers are now drawn as one MultiMesh from `TeeMarker` in props.glb (same matte enamel, colour per copy as sRGB). If you remodel the marker, keep its origin on the ground and it stays one draw call.
- A practice putting green on the clubhouse lawn (wherever there is a clubhouse): lobed oval of turf with a collar (`shaders/practice_green.gdshader` draws straight mowing stripes), four short practice flags with cups, a few balls and a `CartSign` reading PRACTICE GREEN. The flags, cups and balls are procedural (one mesh, vertex colours).

Requests, if you want to take it further:
- A **practice flag** prop in props.glb: a 0.5-0.6 m thin pole with a small pennant (about 17 x 11 cm), origin at the cup's lip, pole along +Y, pennant toward +X, a "Paint" surface for the pennant so the code can colour each copy. It would replace the procedural one.
- A small **free-standing sign** (post and plate, plate about 40 x 25 cm, face +Z) distinct from the cart-path sign, for the practice green and similar notices.

## Round 93 (Claude)

Balanced and laptop mode (the lighter renderer) only; High and Ultra are unchanged. No new passes, textures or draws.

- Turf colour (`shaders/terrain.gdshader`, the `green_dye` / `fair_dye` constants on the `OUTPUT_IS_SRGB` side, and `WorldEnv.TURF_DYE_LITE` for the rough): greens and mown fairways no longer lean blue, so they read olive to yellow-green in the sun instead of mint and teal; the rough is a little darker and less acid yellow-lime. If you judge turf or foliage textures, Balanced greens now sit closer to High and Ultra's graded greens.
- Sky (`shaders/sky.gdshader`, `sun_angle_k`, set from `WorldEnv.BALANCED_SKY_ANGLE`): the sky you see deepens about 90 degrees from the sun and stays paler toward it; the lighting cubemap is untouched.
- Golden hour (`WorldEnv._balanced_grade`): a little less saturation and a cooler fill in the shade.
- Note for anyone tuning Balanced: this renderer applies the environment's contrast before tone mapping, so raising `adjustment_contrast` crushes the shade; it was left at 1.025.

## Round 98 (Claude)

Weather, all in code; no asset was edited. A Weather row on the start menu: Clear (the default, the course's own look, unchanged), Scattered cloud, Overcast, Light rain and Random.

- Overcast and light rain only change values that are drawn anyway (`WorldEnv.theme_for_weather`): a weak cool sun, more sky light, faint soft shadows, a grey cloud deck in `shaders/sky.gdshader` (`overcast` uniform) with darker rolls on the cloud dome, less colour and a hazier distance.
- Light rain adds thin rain streaks round the camera (`shaders/rain.gdshader`, one mesh, one draw) and wets the ground through the global shader value `weather_wet` (terrain, grass blades, cart paths: darker, with a soft sheen; sand darkest). Sprinklers stay off in the rain.
- If you judge turf or path textures, check them on a wet day too: wet turf is about 15% darker, wet sand about 36%, wet paths about 36%, with lower roughness.

Requests, if you want to take it further:
- An **umbrella** for the caddie and some spectators (closed and open; open about 1.5 m across, handle along -Y, origin at the grip), so people can shelter in light rain.
- **Rain jackets** as a colour/material variant of the spectators' and golfers' tops (a slightly shiny nylon look).
- A small **puddle / standing-water** decal texture (albedo with alpha plus a roughness map, tiling 2 to 3 m) for low spots on paths and in bunkers.

## Round 102 (Claude)

Realism pass with Balanced first, all in code and shaders; no asset was edited. No new passes or textures; the tee peg is one tiny mesh seen only off a tee, and each sailboat's sails are a second surface (about five more draws on seaside holes).

- Off the tee the ball now sits on a **tee peg** (`ShotVisuals.peg`, a tapered white cylinder): a driver's ball about an inch up, fairway woods lower, irons and wedges barely off the grass. An iron's peg stays in the ground after the shot. A resting ball also sits **down into the grass** by lie (about a third hidden in the rough, less when it sits up, deeper when plugged). Only the drawn ball moves; the flight is unchanged.
- **Mountains** on Ironwood Ridge (`HoleWorld._build_peaks`, new `shaders/peaks.gdshader`): long ridged massifs with several summits, snow only on the high gentle faces, smooth shading, and the haze of the air added in the shader instead of the distance fog (which had bleached the old faceted cones into flat white tents).
- **Sea stacks** on the links (`HoleWorld._sea_stack_mesh`): rough, leaning, tapering rock columns with a grassy cap and a wet dark base, instead of squat dark mesa columns that read as huts on the horizon.
- **Sails** use a sailcloth material with backlight, so a sail seen from its shaded side glows grey-white instead of going dark.
- **Fairway stripes** are 6 m wide (were 9 m), and the crosscut course's checker is softer (`mow_gain` in `shaders/terrain.gdshader`).

Requests, if you want to take it further:
- A **tee peg** model (about 54 mm long, cupped head about 12 mm across, origin at the top of the head, shank along -Y), a couple of colours, to replace the code cylinder.
- A **sea stack** mesh or two (20 to 40 m tall, rough layered rock, origin at the waterline) with a rock texture; the code ones are faceted vertex colours.

## Round 105 (Claude)

- The player saw the **caddie's belt flashing**. Cause: in `assets/golfer.glb` the trousers' waistband sits within about 2 mm of the belt, and in places pokes up to about 7 mm out through it, so with a coarse depth buffer (laptops, or a few metres away) the light trousers and the dark belt took turns being drawn. Code now draws the Belt and Metal surfaces a quarter of a percent nearer the camera in depth only (`depth_pull` in the golfer and caddie shaders), which fixes it without touching the model.
- Request, if you rebuild the golfer: tuck the trousers' waistband (and the shirt hem) at least 4 to 5 mm inside the belt all the way round, so the belt never needs the nudge.

## Round 107 (Claude): realistic faces

All in code and shaders; no asset was edited. High and Ultra only (Forward+, not laptop mode: `GolferModel.faces_hq`). Balanced, laptop mode and the lighter renderer compile and draw exactly what they did before: the new shader code sits inside `#ifdef FACE_HQ`, which only the High/Ultra copies of the shaders define (`GolferModel.hq_code`).

### What the code now does on High and Ultra

| | Golfer | Caddie | Gallery |
|---|---|---|---|
| Skin scattering | Godot's skin profile (`sss_mode_skin`, red light spreads further than green and blue), strength 0.55 (was 0.32, generic profile) | same | skin profile, strength 0.4 (was none) |
| Skin finish | roughness 0.62, specular 0.3, glossier lips and T-zone from the vertex alpha (shine 0.2) instead of 0.73 / 0.17 / 0.05 | same (his extra-matte clamp is kept for cloth only) | roughness 0.64, specular 0.26 (was 0.73 / 0.16) |
| Light through thin skin | ears, nose edges and fingers glow red when the sun is behind (`SSS_TRANSMITTANCE_*`, thickness from the sun's shadow map) | same | no |
| Eyes | wet: roughness 0.1, clear coat 0.6 at 0.04 roughness, so they hold a sharp catchlight (was 0.27 and a dull 0.12 coat) | same, coat capped at 0.5 | painted eyes get a wet glint up close (roughness 0.14, specular 0.5) |
| Shade under the cap brim | the brim keeps most of the sky's light off the eyes and upper face (material AO, combined with SSAO by taking the darker) | same | no |

The brim shade is measured from the model when it loads (`GolferModel.brim_of`: the underside height, tip, half width and forehead of the **Cap** surface in the **head** bone's space) and follows the head through a matrix set once a frame (`GolferModel.FaceRig`, two people, a few multiplications each). A new cap or head just works as long as the surfaces stay named `Cap` and `Skin` and the bone `head`; with no cap there is no brim shade.

### Maps the code picks up by name (High and Ultra)

Put any of these next to the other golfer textures and they are used with no code change (golfer and caddie; the caddie's skin-tone tint still multiplies a base colour map). Any surface works, named in lower case: `skin_`, `eyes_`, `hair_`, `cap_`...

| File | Channel | What it does | Import settings |
|---|---|---|---|
| `assets/golfer/skin_albedo.png` | RGB | base colour; **replaces** the painted vertex colour on that surface (the vertex alpha still marks glossy lips and T-zone) | defaults (sRGB, VRAM compressed, mipmaps) |
| `assets/golfer/skin_normal.png` | RGB | tangent-space normal map, OpenGL / Y+ (Blender's convention); blended with the tiling pore detail (`skin_n.png`) | Compress > Normal Map: Enable (like `skin_n.png.import`), mipmaps on |
| `assets/golfer/skin_rough.png` | G (grey is fine) | roughness; replaces `roughness_base` | defaults (only green is read) |
| `assets/golfer/skin_ao.png` | R | cavity occlusion (nostrils, eye corners, ear folds, lip line) | defaults |
| `assets/golfer/skin_sss.png` | R | where light scatters and shines through: white = thin skin (ears, nostrils), black = none (stubble, lips' edge if you like) | defaults |

They are read in the surface's own UVs. The body's UVs are MakeHuman's own layout (with V flipped, `1 - v`, as `tools/build_golfer.py` writes it), so skin maps made for the MakeHuman base mesh line up as they are. Sensible sizes: 2048 for the head and body skin (1024 is enough if the head has its own UV island), 512 for the eyes. On Balanced these files are not loaded; tell Claude if you want the base colour map used there too (one texture read, cheap).

### What would make the faces more realistic (art)

The code side can only light the faces well; how real they look now depends mostly on the head mesh and its textures.

- **Head mesh**: the MakeHuman base head is low detail for close-ups. A head of about 8 to 15k triangles with clean edge loops round the eyes and mouth (so it bends well), real eyelids with thickness, a tear line and a defined lip edge. Keep the bone names (`head`, `neck01`, `eye.L`/`eye.R` if you add them) and the surface names.
- **Expressions and blinks**: shape keys (blend shapes) on the head: `blink_L`, `blink_R`, `squint`, `smile`, `frown`, `jaw_open`, `brow_up`. Tell Claude the names and the code will blink him every 3 to 6 seconds and use the others for reactions (a made putt, a miss). Shape keys export to glTF and Godot as blend shapes with no extra setup.
- **Skin textures**: base colour (no baked lighting or shadows: flat, even light), a normal map with pores and fine wrinkles, roughness (oilier nose and forehead, drier cheeks), a cavity/AO map and a scatter mask, as above. Subtle colour variation matters most: redder nose, ears, cheeks and knuckles, bluer-grey stubble area, darker round the eyes.
- **Eyes**: separate eyeball meshes: an iris/sclera ball (the current eye texture) inside a slightly larger clear **cornea** shell that bulges over the iris (name the surface `Cornea`; tell Claude and it gets a glassy, almost mirror-like material). A thin wet "tear line" strip along the lower lid and a soft shadow card at the top of the eye socket help a lot.
- **Eyelashes and eyebrows** as alpha cards (strips of hair texture with transparency, a few hundred triangles each) instead of painted vertex colours. Use alpha scissor (cut-out), not blended transparency, so they sort and shadow cheaply. Same for **stubble** if you want it as a short hair-card layer.
- **Hair** below the cap as hair cards (alpha cut-out strips with a strand texture and a flow direction), not a solid shell; the shader already has a strand highlight (anisotropy) for the `Hair` surface.
- **Gallery heads**: a better head for the near level of detail only (`*_hi` meshes, people within about 30 to 50 m), with a small face texture shared by all; `*_mid` and `*_far` can stay as they are. Keep the region/part UV coding that `shaders/crowd.gdshader` reads.
- **Sources** (CC0 or your own work only): MakeHuman / MPFB2 for Blender (the add-on makes CC0 heads, eyes, eyebrow and eyelash cards, and its skins fit the UVs above), Blender's own sculpting and texture painting, Poly Haven and ambientCG for skin-detail and cloth textures. Check each MPFB asset's licence in its library (most system assets are CC0).

### Performance budget per quality

- **Balanced** (the player's laptop): nothing new; keep it that way. Faces there are vertex colours plus one tiling normal map. A new head mesh should add at most about 5k triangles to the golfer and caddie each, and no new textures need to load there.
- **High**: per character about 30k triangles in all, up to 4 maps of 2048 for skin and 512 for the eyes, lashes and brows as alpha cut-out cards (no blended transparency), shape keys fine. Skin scattering is one screen-space pass that was already running for the golfer's skin.
- **Ultra**: the same assets as High; there is no separate Ultra face. If a 4096 skin map is ever wanted, it is Ultra only and Claude would load it there only.
- **Gallery**: hundreds of people are one mesh each drawn many times, so every triangle counts hundreds of times: keep `*_hi` under about 3k triangles, no per-person textures, one shared face map at most.

## Round 109 (Claude)

- The player still saw a **blinding, flashing belt**. Cause in `assets/golfer.glb`: the belt's six loops (keepers) have their UVs projected flat from above (`uv = (x, z)`), so on the loops' left and right side faces the UVs collapse to a line and Godot's import makes a tangent that points straight along the face normal (24 vertices, tangent = -normal, on the faces that look sideways). Godot's own vertex shader then takes `normalize(cross(normal, tangent))` for the third axis of the tangent frame, which is `normalize(0)`: undefined in GLSL, NaN on most real GPUs (llvmpipe here happens not to show it). Because the golfer/caddie shader uses a normal map and anisotropy, that NaN goes straight into the lighting of the loops: white or flickering pixels that the bloom then spreads. Same mesh, so the golfer's belt had it too; Balanced, Low, High and Ultra alike.
- Fixed in code (`GolferModel.frame_fixed`, once per run when the model loads): a tangent at right angles to the normal replaces each broken one; only that surface's vertex buffer is rewritten, nothing else changes. Nothing in `assets/` was edited.
- Request, if you rebuild the golfer: give the belt (and its loops and buckle) proper UVs, unwrapped along the strap, with no faces whose UVs collapse to a line or a point; and, as in round 105, tuck the trousers' waistband and the shirt hem 4 to 5 mm inside the belt. Then check in Godot that no vertex's tangent is parallel to its normal (Claude can run the check).

## Round 111 (Claude)

Cart rides to the ball are back in normal play (free play, match play and now championships). While the cart drives, the golfer and (in a championship) his caddie are shown by the course's seated people mesh (`SEATED_*` in life.glb), dressed in the golfer's teal shirt, stone trousers and navy cap and the caddie's white bib, khaki trousers and white cap (palette numbers in `Game.GOLFER_OUTFIT` and `Game.CADDIE_OUTFIT`). Nothing of the art was changed.

What would make the ride look better (art, optional):

- **A seated golfer**: the golfer model (or a copy with the same skeleton and surface names) posed sitting, hands on a wheel, as a separate mesh, about the size of the golfer's far level of detail. Tell Claude its name and the code will swap it in for the stand-in at the wheel. Same for the caddie (his colours come from `shaders/caddy.gdshader`, so the golfer's seated mesh would do for him too).
- **A steering wheel that turns** on the player's `GolfCart` (a separate `SteeringWheel` node with its pivot at the column), and front wheels as separate nodes with their pivots at the hubs, so the code can turn them with the steering.

## Round 112 (Claude)

### Driving range (new mode): optional art that would lift it

The range is built in code from simple shapes for now (`scripts/driving_range.gd`): coloured box mats, plain white ball spheres, box distance boards with a text label, a flat vertex-coloured disc for each target green and a generated net texture. All of it works without art; any of these would make it look better, and the code will swap them in if you push them (tell Claude the file and surface names):

- **Hitting mat**: a 1.5 m square artificial-turf mat with a rubber tee and a thin raised rubber edge (about 500 triangles), with a tiling turf texture (base colour, normal, roughness at 512). One mesh, drawn many times.
- **Range ball and basket**: a range ball (white with a coloured stripe, about 80 triangles) and a wire basket or a plastic bucket (under 1k triangles) that the pyramid can sit beside.
- **Distance board**: a painted wooden or metal board on two posts, about 3.4 m wide and 1.7 m tall, with a blank front face (the yardage is drawn on top as text), under 500 triangles.
- **Target green edge**: a 512 tiling texture of close-mown green turf with a soft circular mowing pattern, so the target discs match the course greens' look.
- **Net**: a 256 tileable net texture with alpha (knotted strands), used as alpha cut-out.
- **Performance**: all of it is drawn on Balanced on the player's laptop; keep each mesh small and use at most one 512 texture set per item.

## Round 117 (Claude)

The player still called the caddie's belt "blinding" after round 109's tangent fix. Measured on Balanced at golden hour, the clipped pixels round his waist were not the belt (it is black) but the pale things framing it: the white bib (it ends right at the belt line), the khaki trousers, the bag's cream top cuff, its chrome iron heads (metallic 1.0, roughness 0.48) and the crown of the tan head cover. Toned in code only, on the caddie alone (`scripts/caddy.gd`: `BAG_TONE`, and the bib and trouser colours in `_recolour`); the gallery's bags and every file in `assets/` are unchanged. Cart riders still use the white bib palette entry.

If you rework the caddie or his bag: keep the bag's chrome satin (roughness about 0.6 or more, albedo about 0.6 linear) and the cuff an off-white (about 0.35 linear) so they stay under white in low sun; the code overrides by material name (`Chrome`, `Shaft`, `BagTrim`, `Cover2`), so tell Claude if those names change.
