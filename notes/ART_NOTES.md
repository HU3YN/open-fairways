# Art integration

## Existing game assets

The golfer and caddie share the rig. Keep the per-surface overrides and the eye texture. The crowd still uses UV region and joint IDs. All prop node names and attachment origins are unchanged. Gallery prop LOD generation is enabled. The older generators under tools produce the previous designs, so keep the revised GLBs when rebuilding other assets.

## Terrain hookup for Claude

The game currently generates terrain materials at runtime. Each directory under `res://assets/terrain/` contains a standalone `material.tres` for look development plus `albedo.png` (sRGB), `normal.png` (OpenGL +Y) and `roughness.png` (linear red). All repeat, use mipmaps and are 1024 square.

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

For the six ground surfaces, bind matching layers in three texture arrays in the order above. Sample with world XZ and the existing terrain masks. Blend into the course colour before shadows, cup and grid overlays. Preserve mowing stripes and course-specific tint. Fade microdetail by distance and retain the procedural fallback on low settings. For bark, use trunk-local cylindrical UVs with V up. Project rock in object space. These are visual changes only. Keep surface IDs and ball response unchanged.

## Vegetation hookup for Claude

Load `res://assets/botany.glb` as a mesh library. All six children have local origins at ground level. Select one mesh per batch instead of placing the entire library. Keep procedural placement, clearances and collision unchanged.

| Nodes | Material override | Suggested use |
| --- | --- | --- |
| RidgeOak_near / RidgeOak_far | Existing foliage material with leaf_tex | Broadleaf trees about 11 m tall. Switch to far around 45 m. |
| Myrtle_near / Myrtle_far | Same foliage material | Edge shrubs about 1.6 m tall. Switch around 20 m. |
| BentFescue | Existing grass material | Close accents only. Replace a few existing clumps within 10 m. |
| FieldDaisy | Existing flower material | Sparse clusters along rough edges within 15 m. |

The foliage shader expects the game's existing leaf texture on the cards. Negative UVs mark solid geometry. Vertex alpha separates wood and leaves or stems and petals. Grass uses V for height and U for blade width. Keep the lighter procedural clumps at distance and use the existing MultiMesh culling. Profile these starting distances on target hardware.

The updates in foliage.gdshader, grass.gdshader and flowers.gdshader also apply to existing vegetation. The new mesh library and eight PBR materials need explicit assignment before they appear on courses.

## Visual QA

The caddie standing beside the bag has a raised hand in the gallery view on course 1, hole 0. If that pose should grip the bag, adjust the hand target in the caddie controller. The bag origin and rig have been preserved. Test Forward+ skin appearance and laptop frame time on hardware before release.
