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
