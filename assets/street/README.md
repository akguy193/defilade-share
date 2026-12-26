# Street kit

Generic street furniture for US-style streets: 48 pieces, 141 meshes, 5,933 triangles in total.
All of them share one material (`street`) and one 1024 x 1024 texture sheet. No photos: the sheet is drawn by a script.

**Not tested as solid objects in the game.** The collision boxes in `kit.json` are suggestions only.
Check frame time, the number of physics bodies, and vehicles driving into posts and fences.

## Files

| File | What it is |
|---|---|
| `street_kit.glb` | all meshes, each at the origin, texture included |
| `street_kit.blend` | the same pieces laid out side by side, texture packed |
| `street_sheet.png`, `cells.json` | the texture sheet, and where each cell is on it |
| `kit.json` | names, sizes, triangle counts, facing, suggested collision |
| `contact_sheet.png`, `street_scene.png` | pictures, with a 1.8 m figure for scale. The scene is made up |
| `make_sheet.py`, `build_kit.py`, `render_kit.py`, `label_kit.py` | the scripts that make all of the above |

## Pieces

Most pieces come in three versions: `X` full, `X_lod1` simple (for far away), `X_broken` fallen.
The red, amber and green signal heads have no broken version; use `signal_head_broken`.

Triangles are full / simple / broken.

| Piece | Size | Triangles |
|---|---|---|
| `light_cobra` | 9.9 m high, reaches 2.85 m over the road | 106 / 30 / 118 |
| `light_lot1`, `light_lot2` | 8.0 m high, one or two heads | 56 / 22 / 64, 80 / 34 / 88 |
| `light_post` | 4.0 m high | 126 / 26 / 142 |
| `signal_mast_6`, `_9`, `_12` | 6.45 m high, arm 6, 9 or 12 m | 114 / 14 / 130 |
| `signal_head`, `_red`, `_amber`, `_green` | 0.6 x 1.36 m | 66 / 18 / 66 |
| `signal_side`, `signal_ped` | 3.5 m and 2.75 m high | 32 / 10 / 48, 80 / 22 / 96 |
| `sign_stop`, `sign_yield`, `sign_speed_25`, `sign_speed_35`, `sign_no_parking`, `sign_bus` | 2.6 to 2.9 m high | 18-38 / 8-18 / 26-46 |
| `sign_blade_a` to `_d` | 0.9 x 0.2 m, goes on top of `sign_stop` | 18 / 4 / 18 |
| `sign_name` | 3.33 m high, post with two name blades | 46 / 14 / 54 |
| `fence_wood_180_panel` | 1.8 m high | 130 / 14 / 172 |
| `fence_link_120_panel`, `_180_`, `_300_` | 1.2, 1.8 and 3.0 m high chain link | 32-52 / 12-20 / 28-48 |
| `fence_rail_120_panel` | 1.2 m high black metal | 198 / 12 / 184 |
| `fence_split_100_panel` | 1.0 m high split rail | 62 / 22 / 60 |
| `wall_brick_panel`, `wall_block_panel` | 0.9 and 1.0 m high | 24 / 18 / 216 |

Each fence and wall also has a `_post` and an `_end` piece. `kit.json` has the exact figures.

## Size and facing

- 1 unit = 1 m. Game axes: x, y up, z.
- The front is game +Z. In Godot use `Basis(Vector3.UP, deg_to_rad(yaw))`; the front then points along x = sin(yaw), z = cos(yaw).
- The origin is at ground level. Posts and walls go on 0.4 m below it, for slopes.
  Exception: `signal_head` has its origin where it hangs on the arm or post.
- Signal arms run to -X, so the pole stands on the far right corner as the driver sees it.
- A fence panel runs from its origin to x = 2.4 and carries the post at x = 0. Put `_end` at the far end of a run and `_post` on corners.
  On a slope, tilt basis.x towards the next post and keep basis.y upright.
- The material is a cutout at 0.5 and two-sided. A `.glb` loaded while the game runs gets no mipmaps, so make them in code, or chain link will flicker far away.
- Signals are dark by default. The lit heads are only a brighter colour; they do not glow.

## Street names

`ALPHA ST`, `BRAVO AVE`, `CHARLIE RD` and `DELTA DR` are placeholders.
To use others, change `NAMES` in `make_sheet.py` (four names, same order) and rebuild.

## Rebuilding

Needs Windows (Arial from `C:/Windows/Fonts`), Python with numpy and Pillow, and Blender 5.3. Run in this folder, in this order:

```
python make_sheet.py
blender -b --factory-startup -P build_kit.py
blender -b --factory-startup -P render_kit.py -- <temp folder> sheet scene
python label_kit.py <temp folder>
```

The last two only check the `.glb` and make the pictures.
Blender writes the folder path on your computer into the `.blend`. It was removed from the copy here; do the same before sharing your own.

## Left out on purpose

The script that places these pieces on a map, and the placement data it makes, are not here because they show a real place.
