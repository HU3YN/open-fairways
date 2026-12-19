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
