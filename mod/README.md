# Hometown Map mod code, version 0.10.0

Works with Defilade v0.1.275 and DefiladeSE 1.2.1. It does not run by itself: the map data is left out because it shows a real place. Build your own with the guide in `guide/`.

## New since 0.7.0

- **Roads** (`paving.gdshader`): asphalt, kerbs, sidewalks, driveways, lane lines and parking bays that follow real paving outlines.
- **Lawns** (`lawn.gdshaderinc`): mown grass, fallen leaves, worn ground, sports and golf turf. It is set into the game's own ground shader while a match loads, and taken out again afterwards.
- **Street furniture** (`street.gd`): lights, signals, signs and fences. Visual only: units pass through them.
- **Building on hills**: outposts and buildings are no longer refused with "too near the cliff edge" or "not on high ground".

Roads fall back to the plain look, lawns to the game's own grass, and street furniture is skipped if its files are missing. Lawns and street furniture can be switched off in the F9 settings.

## Files you make for your own map

All images are square and cover the map plus its margin (`ext` in `map.json`), north-west corner first, turned the same way as the map. A "distance" channel is 128 at the edge, higher inside, 8 m either way.

| File | Size | Channels |
|---|---|---|
| `paint.png` (for `paving.gdshader`) | 4096 | R distance to asphalt edge, G how pale the paving is, B distance to driveways, A distance to water |
| `lanes.png` | 4096 | R distance to sidewalks, G offset from the middle of the road or parking aisle (10 m either way), B distance along it folded back and forth (12 m for roads, 5.4 m for parking bays), A kind x 32 + lanes x 4 (kind: 1 two-way, 2 one-way, 3 parking bays) |
| `lawn.png` | 2048 | RGB grass colour compared with the usual lawn, 128 = the same |
| `turf.png` | 2048 | R fallen leaves, G how closely mown, B bare ground, A mowing direction |
| `street/street.json` | | `{"items": [...]}`, each `[piece, x, z, yaw in degrees, height above ground]` with piece names from `kit.json`. A fence panel adds `x2, z2`, the foot of its other end; a signal head adds the `x, z` of the pole it hangs from. Put `street_kit.glb` and `street_sheet.png` from `assets/street/` beside it |

Without `lanes.png` the mod uses `paint.gdshader`, which reads `paint.png` as the guide describes: G is then the distance from the middle of main roads.

## Textures

`textures/` holds colour and normal maps from [ambientCG](https://ambientcg.com), CC0: Asphalt031, Asphalt026C, Grass005 and Ground023.
