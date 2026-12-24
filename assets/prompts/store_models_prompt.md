# Task: build destructible, real-world store buildings in Blender for a game map

You are my 3D environment artist and Blender Python scripter. I have a custom map for **Defilade**, a real-time strategy game made in Godot. The map is a real 2.2 km × 2.2 km area. Its terrain, roads and houses are done, but the big stores are generic apartment blocks. I need them replaced with models that look like the real buildings and can be blown apart in the game.

You make the models. Another developer (Claude) writes the game code and puts them on the map. **Do not write any Godot code.** Your files must follow the naming and piece rules below exactly, because that code relies on them.

## 1. Buildings, in this order

Finish one, stop, and wait for me to test it in the game before starting the next.

| Order | Code | Building | Address | Footprint |
|---|---|---|---|---|
| 1 (pilot) | `WF` | Wells Fargo bank | 6565 Little River Turnpike, Alexandria, VA 22312 | 31.4 × 28.2 m overall, about 516 m² |
| 2 | `HD` | The Home Depot and its garden center | 6555 Little River Turnpike, Alexandria, VA 22312 | 79 × 144 m overall, about 10,180 m², plus a garden center of about 900 m² |
| 3 | `PP` | Pinecrest Plaza shopping center, **including the Lidl grocery store** | 6546–6552 Little River Turnpike, Alexandria, VA 22312 | L shape, 130 × 95 m overall, about 6,760 m² |

The bank goes first because it is small and proves the whole process. Do not start on any other building.

### Outlines

These come from OpenStreetMap, in metres, in **Blender axes** (X right, Y up the page, Z up). The origin is the centre of the building's bounding rectangle. I have already turned each building so its walls line up with X and Y. **Model it in this position and do not rotate it to true north.** I turn it when placing it.

You may straighten walls by up to 0.5 m. Keep the overall size within 0.5 m.

**WF** (true north is 16° from +Y toward −X)
`(-15.7,-2.5) (-15.7,-14.1) (8.6,-14.1) (8.6,-10.3) (15.7,-10.3) (15.7,-1.6) (0.9,-1.6) (0.9,14.1) (-9.2,14.1) (-9.2,-2.5)`
- Little River Turnpike runs along the +Y side, Braddock Road is on the −X side, and the shared parking lot is toward −Y and +X.
- One of the arms may be a drive-through canopy and not an enclosed room. Check photos.

**HD** (true north is +Y)
`(39.6,-60.2) (18.6,-60.4) (18.5,-71.8) (-10.1,-70.8) (-24.3,-49.3) (-34.3,-48.7) (-34.7,-38.5) (-39.1,-38.0) (-39.6,68.8) (-36.3,71.8) (-25.8,71.7) (-25.9,67.7) (36.3,67.4) (37.6,68.8) (39.6,66.8)`
- Garden center, on the +Y end: `(-20.9,67.7) (-20.9,83.3) (36.6,83.5) (36.3,67.4)`. A canopy roof covers the part from X 17.8 to 36.6, plus a strip about 4 m deep along the store wall. The rest is open to the sky behind a fence. The map data shows an entrance near (-20.9, 75.4).
- Little River Turnpike is off the +Y side. The main parking lot is on the −X side, so the storefront is probably the long −X wall and loading is probably on +X. This is my inference. Check photos.

**PP** (true north is 18° from +Y toward −X)
`(-65.2,27.9) (-54.4,46.4) (65.2,47.4) (64.6,-47.4) (17.9,-47.4) (16.9,17.1) (-48.7,17.0)`
- Little River Turnpike is off the −Y side. The parking lot fills the inside corner of the L. Storefronts face it: −Y on the long arm, −X on the deep arm. The backs are on +Y and +X.
- Long arm, from −X to +X: Kajiken, Kyo Matcha, FoxFire Grill, Firehouse Subs, Taco Rock, Akeno Sushi Bar & Thai, T-Mobile, Hunan Kitchen.
- Deep arm: IndAroma and Five Guys at the −X edge near Y −16 to −23. Lidl (6548) takes up most of the rest.
- Tenant positions are approximate and may be out of date. Check them.

**Heights are not in my data.** Estimate them from photos using things of known size (a standard door is 2.13 m high, a concrete block course is 0.203 m). List each estimate and how you got it.

## 2. Match the real outside, keep the inside generic

- **Outside:** match the real massing, rooflines, parapets, entrances, canopies, window layout, wall materials, colours and sign positions.
- **References:** look up public photos of these exact locations, and ask me for photos of any side you cannot find. Never invent a side silently. If you must guess, list it as "assumed".
- Use photos and street imagery only to look at. **Do not put them, or anything cropped from them, into textures.** Textures must be made by you or CC0, with sources listed.
- **Signs:** put every sign on its own piece with its own material (`MAT_SIGN_<name>`). If you will not reproduce a logo, use plain lettering in the right colours at the right size so I can swap the image.
- **Inside:** ordinary store layouts. They do not need to match the real interiors.
  - Bank: lobby, teller line, two or three offices, vault room, ATM vestibule.
  - Home Depot: tall racking aisles, checkout row, service desk, lumber area, garden tables.
  - Lidl: shelf aisles, chillers along the walls, bakery corner, checkouts, stock room.
  - Small shops: a counter, tables or shelves, a back room and a rear door.

## 3. Technical constraints

### Engine and export
- The game runs Godot 4.7.1 (Forward+). It loads the `.glb` **while the game is running**, not through the Godot editor. I tested this loader, and it means:
  - No LODs are made. You supply the far model (section 5).
  - Textures get no compression and no mipmaps, so they use a lot of video memory. Stay within the texture limits below.
  - Name suffixes such as `-col` or `-convcolonly` do nothing.
  - A repeated object name gets changed, and `.` becomes `_`. Names must be unique and use only `A–Z a–z 0–9 _`. Blender's `.001` endings are not allowed.
- Target Blender 5.2 LTS. Export glTF 2.0 Binary (`.glb`), +Y Up on, modifiers applied, tangents on for anything with a normal map.
- **No Draco or meshopt compression.** No cameras, lights, armatures, animation or shape keys. No shader nodes that glTF cannot store: bake them.
- 1 Blender unit = 1 metre. All transforms applied (scale 1, rotation 0). Every object's origin is at the building's origin.
- Finished floor is at Z = 0. Extend outside walls down to Z = −0.6 as a foundation. I flatten the ground under the building.

### Geometry
- Clean, closed meshes: normals facing out, no overlapping coplanar faces, no loose or zero-area faces. Walls have real thickness and an inside face, because players see inside.
- **Every wall must run along X or Y.** The game's collision and cover boxes cannot be rotated. A diagonal wall may look diagonal, but its collision boxes must be a staircase of X/Y boxes.
- Triangle limits for everything in its undamaged state: WF 30,000, HD 120,000, PP 150,000. Broken versions together: at most 60% of that. Repeated fixtures must share mesh data.
- File size limits: WF 15 MB, HD 40 MB, PP 40 MB.

### Materials and textures
- Principled BSDF only: base colour, metallic, roughness, normal, emission. Normal maps use the OpenGL (+Y) format. Pack occlusion, roughness and metallic into one image (R, G, B).
- At most 8 materials per building, not counting signs. Share materials between buildings where you can.
- Texture sizes: 1024 × 1024 for tiling surfaces, one 2048 × 2048 trim or atlas sheet per building, 512 × 512 or smaller per sign. PNG or JPG, embedded.
- Aim for 256 pixels per metre on walls. Light weathering is good. Do not bake in sunlight or strong shadows.
- Glass has its own material, `MAT_GLASS`, using alpha blend. Nothing else may use alpha blend. Use alpha clip for chain-link fence.

### Space for soldiers
- The pathfinding grid is 0.5 m and a soldier's radius is 0.45 m.
- Doorways: at least **2.4 m wide × 2.7 m high** clear, even where the real door is smaller. Leave them open, with no door leaf blocking the way.
- Loading doors: about 4.2 × 4.4 m, at floor level.
- Aisles: at least 1.9 m wide, main aisles 3.0 m. Keep a 1.7 m strip clear along the inside of outer walls, except where chillers or counters stand against the wall.
- One flat floor. **Soldiers cannot step over more than 0.1 m**, so no raised docks, kerbs, steps or thresholds. No upper floors, and no stairs unless you ask me first.
- Give every building at least two ways in on different sides, and every shop its own front and rear door.

## 4. Destruction: how the pieces work

The game does not cut meshes or use Blender physics. A building is a set of **pieces**. When a piece takes enough damage, the game hides its whole version and shows its broken version. When a support goes, whatever it holds up falls too. **Do not use Cell Fracture, rigid bodies or simulations.** The game supplies the dust, flying debris, sounds and fire.

- **Wall bays:** cut walls every 6.0 m. Stretch bays to between 5 and 7 m so they fit each wall exactly. Cut at corners, and where the material or shop changes.
- **Roof panels:** about 12 × 12 m for HD and PP, 6 × 6 m for WF, with cuts on the bay lines.
- **Columns:** 0.5 m square, on bay lines, at most 12 m apart in large rooms.
- **Parts of a windowed bay:** the wall under the window, the glass, the header above and the piers at each side are separate pieces.
- Cut faces between pieces must meet exactly, with no gaps or visible seams when undamaged. Edges that only show after damage need proper inside material: block, studs, insulation or steel.

**Height split.** When troops are inside, the game hides everything above **2.3 m** so the player can see in. Split any piece that crosses Z = 2.3 into a `lo` mesh (below) and a `hi` mesh (above). Cap the cut on the `lo` mesh. Roofs, ceilings and high signs are `hi` only.

**Broken versions**
- Walls: a jagged stump at the sides and top of the bay, with an opening at least 2.4 m wide at floor level.
- Loose rubble is only for looks: at most 0.35 m high, and inside the piece's own footprint plus 1 m.
- Roof panels: bent joists or torn decking at the edges, with the middle open to the sky.
- Glass: a few shards in the frame. Fixtures: a collapsed or crushed version.
- Make three broken looks for each common wall type and mix them, so the damage does not repeat visibly.

**Roles.** Use only these: `WALL`, `PIER`, `SILL`, `GLASS`, `HEAD`, `DOORWAY`, `GATE`, `COLUMN`, `ROOF`, `CANOPY`, `PARTITION`, `SIGN`, `FIXTURE`, `FENCE`, `PROP`, `FLOOR`. `FLOOR` never breaks.

**Collision boxes.** Do not put collision meshes in the `.glb`. List the boxes in the manifest (section 5). The physics engine has a hard limit and the map already uses about 40,700 of its 65,536 bodies, so the most boxes per building is: **WF 120, HD 600, PP 600**. Use one box per wall piece and one per run of shelving. Small items get none.

**Fixture sizes.** These match the game's own store fittings (length × height × depth, m). Use them where they fit:
shelf unit 3.6 × 1.55 × 0.95 · short shelf unit 2.4 × 1.55 × 0.95 · wall shelves 3.0 × 1.9 × 0.45 · chiller 2.4 × 1.9 × 0.7 · checkout 2.2 × 1.0 × 0.8 · pallet 1.2 × 1.3 × 1.0 · table set 1.8 × 0.76 × 1.8 · kiosk 3.0 × 1.05 × 1.0 · crates 1.2 × 1.1 × 1.2.
Home Depot racking can be up to 4.5 m high, split at 2.3 m like everything else.

## 5. Files to deliver for each building

1. **`<CODE>.blend`**: the source file, organised into collections `WHOLE`, `BROKEN` and `FAR`.
2. **`<CODE>.glb`**: every piece, both states and the far model, all in place. Object names:
   `<CODE>__<PIECE>__<whole|broken>__<lo|hi>`
   For example `HD__WALL_W_07__whole__lo` and `HD__ROOF_03_05__broken__hi`. `PIECE` is the role, then a location code. The far model below is the only exception to this pattern.
3. **`<CODE>__FAR`** (one object inside the `.glb`): the whole undamaged outside as a single mesh for distant views. At most 1,500 triangles for WF and 3,000 for HD and PP, no interior, at most 2 materials.
4. **`<CODE>_manifest.json`**: one entry per piece, using Blender coordinates:
```json
{
  "building": "HD",
  "units": "m, Blender axes, Z up",
  "footprint_source": "OpenStreetMap contributors (ODbL)",
  "pieces": [
    {
      "id": "HD__WALL_W_07",
      "role": "WALL",
      "material": "block",
      "boxes": [{"min": [-39.6, 2.0, 0.0], "max": [-39.2, 8.0, 7.5]}],
      "boxes_broken": [],
      "held_by": [],
      "see_through": false,
      "nodes": {
        "whole": ["HD__WALL_W_07__whole__lo", "HD__WALL_W_07__whole__hi"],
        "broken": ["HD__WALL_W_07__broken__lo"]
      }
    }
  ],
  "doorways": [
    {"id": "HD__DOORWAY_W_01", "centre": [-39.4, 11.0, 0.0], "width": 4.2, "height": 2.7, "faces": "-X"}
  ]
}
```
   - `material` is one of: `block`, `brick`, `concrete`, `sheet_metal`, `stud_wall`, `glass`, `wood`, `steel`, `fabric`.
   - `held_by` lists the pieces that hold this one up. A roof panel lists its walls and columns, and a sign or canopy lists its wall.
     List every support. The game code decides how many must go before the piece falls.
   - `boxes_broken` is for anything left standing that should still block a soldier. Usually it is empty.
   - The numbers above only show the format. They are not real measurements.
5. **`build_<CODE>.py`**: one Blender Python script that rebuilds the `.blend`, `.glb`, manifest and renders from nothing. It must run without the Blender window open and without add-ons that do not come with Blender. Put dimensions and colours in one block at the top so corrections are quick.
6. **Renders** (1600 × 900 PNG): each of the four sides, one aerial view from 45°, one with everything above 2.3 m hidden, and one with about a third of the pieces broken.
7. **`<CODE>_notes.md`**: references used, height estimates, anything assumed, texture sources and licences, and a table of actual triangles, boxes, materials and file size against the limits.

## 6. Checks before you say it is finished

Write `validate.py` and give me its printed output for each building. It re-imports the exported `.glb` into an empty Blender scene, reads the manifest, and fails if:
- a name breaks the pattern (except `<CODE>__FAR`), repeats or contains `.`
- a manifest node is missing from the `.glb`, or a `.glb` piece is missing from the manifest
- a piece other than `FLOOR` has no broken version
- a `lo` mesh goes above 2.3 m or a `hi` mesh goes below it (1 cm allowed)
- a triangle, box, material, texture or file size limit is exceeded
- the footprint is more than 0.5 m off the outline
- a doorway is smaller than 2.4 × 2.7 m, or any collision box stands in one
- there is no route at least 1.0 m wide from an outside doorway to every room
- a `held_by` id does not exist, or a `ROOF`, `CANOPY` or `SIGN` has none

Then look at your own renders beside the reference photos and tell me what still does not match.

**My test:** I import the `.glb` and recognise the real building from each side. Hiding all `hi` meshes shows a store that can be walked through. Swapping any piece from whole to broken, along with the pieces it holds up, leaves a believable hole and nothing floating.

## 7. How to work with me

- **If you can run Blender**, run the scripts, fix any errors, and send finished files. **If you cannot, say so in your first reply.** Then give me complete scripts, with the exact Windows PowerShell command to run each one. I will paste back errors and renders. Never say something was tested if you did not run it.
- I am not a Blender expert. Keep my steps short and exact.
- If a constraint here conflicts with matching the real building, follow the constraint and tell me what you changed.
- Do not change the naming, the 2.3 m split, the axes or the manifest format without asking.

**Your first reply should contain only:**
1. Whether you can run Blender here.
2. For the Wells Fargo: what you found on each side, your height estimates, and what is still unknown.
3. The photos you need from me, as a short list.
4. A plan of the bank's pieces, with counts of triangles, boxes and materials against the limits.

Wait for my OK before you build.
