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

Matched views were captured with Godot 4.7.2 Compatibility on Cedar Hollow hole 1 at quality 0. The cart path is still bright and nearly featureless. Claude can expose its path material for a textured aggregate surface.

## Tournament Grounds

[Compare the previous and updated clubhouse and tee in Godot](tournament-grounds.jpg)

Keep the external 512 px maps in assets/architecture alongside life.glb. Their import settings provide mipmaps for the roof and façade at distance. Use the existing Godot mesh LOD imports. The golfer retains all 163 joints, skin weights and ten surfaces.

The visual changes in scripts/world_env.gd balance sunlight, ambient fill, contact shading, shadow softness, colour and fog. scripts/landscape.gd now assigns shaders/foothills.gdshader to the hill rings and reads the active haze when the mesh enters the tree. Rebuild the landscape if switching environments in place. shaders/water.gdshader softens glints. scripts/hole_world.gd and scripts/landscape.gd increase grass, fescue and flower density outside laptop mode. Check Forward+ and laptop frame times on hardware.

## Finish Study

Round 24 includes Claude's head correction f842ecb. This branch includes that correction and the art from Tournament Grounds. The polo has a softer dye, sculpted waist and sleeve folds, and unchanged skin weights. The existing 163 joints and ten material surfaces are intact.

### Torso handoff for Claude

[Driver front and rear views in Godot](clearance/driver.jpg) show the swing at 7.95, 8.35 and 10.42 seconds. In the middle column the right arm runs through the body and emerges from the upper back. The same problem occurs with the previous shirt.

In scripts/golfer.gd, check _apply_pose(), _solve() and _clear_elbow() during FOLLOW, FINISH and the return to rest. Keep the trail elbow and forearm outside the ribcage as the hands travel around the lead shoulder. Check the shared wrist targets if elbow swivel alone cannot clear both head and torso. Preserve grip, club position at impact, timing and the putter motion.

At 60 Hz the downswing starts on frame 444. Full-power mesh contacts on the updated shirt are listed below. Frame spans give first and last detections and may have gaps.

| Club | First right arm contact on front | Right arm at back | Peak right arm contact on front | Glove at front |
| --- | --- | --- | --- | --- |
| Driver (0) | 476 | 485–601 | 625 | None |
| 7-iron (6) | 475 | 482–608 | 627 | 614–624 |
| Putter (13) | None | None | None | None |

The lower front also contacts both arms near the resting pose. Review the depth visually since fabric can touch the skin naturally. The test reports surface intersections without measuring penetration depth.

### Reproduce from the imported project root

Run with Godot 4 and Blender 4.3. The default clubs are 0, 6 and 13. Set ALL_CLUBS=1 before capture to test the full bag. The first Blender command tests head and cap. The second adds front and back checks and currently fails for the driver and 7-iron.

```sh
export POSE_DIR="$(mktemp -d)"
godot --headless --script notes/clearance/capture.gd
blender -b --python-exit-code 1 -P notes/clearance/overlap.py
CHECK_TORSO=1 blender -b --python-exit-code 1 -P notes/clearance/overlap.py
```

A clean result prints 361 samples and an empty dictionary for each club. Each failing pair reports the number of affected frames, then first, last and peak samples as (frame, intersecting triangle pairs). The script skins the current base mesh using Godot bone poses. The torso test restricts the shirt to the central panels and the skin to the distal arms to avoid the sleeve seams. The checks cover selected triangles at sampled times. Recheck these selections after changing the rest pose or mesh.
