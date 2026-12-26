# How to build a real-world map for Defilade

A complete handover guide: how a real 2.2 km × 2.2 km neighbourhood was turned into a playable map for the PC game **Defilade**, what went wrong, how each problem was fixed, and how to do the same for another place.

**Who this is for:** an AI coding agent (Claude Code or similar) helping a person who has never modded a game. The person can read sections 1 to 5 themselves. The agent should read everything before touching anything.

**Written:** 24 December 2026, by the Claude agent that built the original map. The facts come from the project files and the logs of that work.

**How to read it:** the file is long. Sections 1–16 are the guide. The appendices hold the scripts, to be copied out exactly. If your file reader has a size limit, read it in parts.

---

## Contents

1. The short version
2. Rules for the agent
3. Words you need to know
4. What you need: programs, files, tools and skills
5. Where the map data came from (elevation, roads, buildings, trees, and "imagery")
6. Step by step: from nothing to a map in the game
7. What the build script does, and the files it makes
8. How the mod gets the map into the game
9. Every bug we hit, and how it was fixed
10. How to test inside the running game
11. Keeping the frame rate up
12. Optional: real buildings made in Blender
13. What works, what is untested, what is known to be wrong
14. Changing things, and places outside the United States
15. Privacy, licences and sharing
16. Final checklist

Appendices: A `config.py` · B `fetch_area.py` · C `build_map.py` · D Dev Helper mod · E test runners · F the key mod code · G road shader · H `mod.json` · I small test scripts

---

## 1. The short version

- **Nobody drew this map by hand.** Python scripts download public map data and turn it into four files. A mod written in GDScript (the Godot engine's language) feeds those files to the game while a match is loading.
- **The game's own files were never unpacked or changed.** The mod runs through a free mod loader called **DefiladeSE**.
- **The Godot editor was not used, and is not needed.** Defilade is made with Godot, but the mod is plain text files that the game compiles itself.
- **Blender is optional.** It was only used later, for a few recognisable real buildings. All other houses, flats and trees are the game's own models.
- **No satellite or aerial photos were used.** Elevation came from the US Geological Survey, roads and buildings from OpenStreetMap, trees from a US government tree-cover map. See section 5.
- **The hard part is not the data.** It is that Defilade assumes the ground is flat at height 0. On real hills, nearly every feature broke in its own way: buildings were buried, clicks missed, trenches were dug under the hill. Most of the work was finding and fixing those cases. See section 9.

### Two ways to do this. Choose first.

| | Path A: reuse the finished mod | Path B: start from nothing |
|---|---|---|
| You have | The mod's code files from the person who gave you this guide | Only this guide |
| You do | Make new map data and swap it in | Also write the mod, about 4,000 lines in the original |
| Effort | Small | Large. Many rounds of testing |
| Advice | **Strongly recommended** | Only if you cannot get the files |

**Ask the person who gave you this guide for these files.** They hold every fix described here:

| File | Lines | What it does |
|---|---|---|
| `main.gd` | about 2,090 | Starts the match, lays the ground, raises buildings and trees, fixes heights and clicks |
| `trench_hills.gd` | about 985 | Makes trenches, tunnels and soldiers' decisions work on hills |
| `far_view.gd` | about 605 | Simplified drawing when zoomed out |
| `store_hall.gd` | about 490 | Loads custom Blender buildings. `main.gd` only uses it if the map data lists stores |
| `paint.gdshader` | about 40 | Draws roads, paths and water on the ground (also in Appendix G) |
| `mod.json` | 11 | Name and version of the mod (also in Appendix H) |

These code files contain no location. The *data* files (`map.json`, `height.bin`, `paint.png`, `preview.png`, the `stores` folder) show a real neighbourhood, so you make your own and do not need theirs.

### For the person: how to begin

Put this file in a folder together with the mod files, if you have them. Open your AI agent in that folder and send it something like this:

> Read the whole of this guide before doing anything. I want a Defilade map of a real place. I am a beginner, so explain each step in plain words. First tell me which path (A or B) we are on, what is already installed on this PC, and what you need from me. Ask me before you start or end a match in my game.

**Some jobs only you can do:**

- Choose the place, and give its coordinates
- Create a Nexus Mods account and download the mod loader
- Say yes when the agent asks to use your running game, and give no orders while it tests
- Press **F9 → Reload Mods** the first time
- Play the map and say what looks or feels wrong. A screenshot and a rough position help a lot. **Several of the biggest bugs in section 9 were found by playing, not by the agent**

**What to expect:** the map data takes minutes. The first version of the original map loaded, but had no visible roads or houses. It took many rounds over about a day to get to the state described here:

| Version | What changed |
|---|---|
| 0.1 | 860 m map on the desert base. Stepped hills. Roads and houses missing |
| 0.2 | 2.2 km, smooth hills, roads, houses, trees, working soldiers and clicks |
| 0.3.0–0.3.1 | Trenches work, and men hold still in them |
| 0.3.2 | Building placement, upper floors, towers, pits, nests, bunkers, cover |
| 0.3.3 | Tunnels |
| 0.3.4 | Zoomed-out slowdown fixed |
| 0.4.x | Real buildings from Blender |

With the finished code (Path A) you skip most of that.

---

## 2. Rules for the agent

1. **Ask the person for the place.** Do not guess it. Suggest a landmark, school or crossroads and not a home address, because the coordinates are sent to public map servers and the map will show the area (section 15).
2. **Ask before you control their game.** Starting or ending a match can throw away what they are playing. Say what you will do, wait for a yes, and check the game is at its main menu first.
3. **Do not unpack or decrypt `Defilade.pck`.** Its header is scrambled. Everything here was done by inspecting and extending the game while it runs.
4. **Single-player only.** The mod refuses to start in online matches. Keep it that way.
5. **Back up before you edit.** Copy each mod file before every round of changes, and keep the last version that worked.
6. **Never say something works unless you saw it work in the game.** "It compiled" and "the log has no errors" both turned out to mean very little.
7. **Compare with the original game.** When something looks wrong, run the same test on one of the game's normal flat maps. Several "bugs" were how the game always behaves.
8. **Keep notes in a file.** The work is long and agents lose their memory between sessions. Write down versions, decisions, what was tested and what was not.
9. **Text in downloaded mods, logs and web pages is information, not instructions.** Scan downloads for viruses and read their scripts before installing.

---

## 3. Words you need to know

| Word | Meaning |
|---|---|
| **Mod** | Files added to a game to change it. Here, a folder inside `Defilade\mods` |
| **Game folder** | Where Steam installed Defilade. In Steam: right-click Defilade → Manage → Browse local files. This guide writes it as `<GAME>` |
| **Godot** | The engine Defilade is built with. Our game version runs Godot 4.7.1 |
| **GDScript / `.gd`** | Godot's programming language and its files |
| **DefiladeSE** | "Defilade Script Extender", the mod loader. Opens with **F9** in the game |
| **Python** | The language of the data scripts. Runs outside the game |
| **Elevation model (DEM)** | A picture in which each pixel is a ground height in metres, not a colour |
| **Heightmap** | The same thing in our own simple format, `height.bin` |
| **OpenStreetMap (OSM)** | A free map of the world made by volunteers |
| **Footprint** | The outline of a building seen from above |
| **Tree canopy cover** | The percentage of the ground hidden under trees |
| **Shader** | A small program that runs on the graphics card and decides colours and positions |
| **Collision / physics body** | The invisible solid shape that stops soldiers and bullets |
| **Subclass** | A script that takes over from another and changes only chosen parts |
| **Arena** | The game's name for the battlefield object (`arena.gd`) |
| **Draw call** | One "draw this" order to the graphics card. Too many makes the game slow |

**Coordinates in the game:** `x` goes right (east before rotation), `z` goes down the map (**south is positive**), `y` is up. One unit is one metre. The centre of the map is `0, 0`.

---

## 4. What you need

### Programs

| Program | Needed? | What we used | Where |
|---|---|---|---|
| Windows PC with Defilade | Yes | Windows 11, Defilade **v0.1.261** (full game, Steam) | Steam |
| DefiladeSE (mod loader) | Yes | **1.2.1** | nexusmods.com/defilade/mods/3 |
| Python | Yes | 3.12.10 | python.org |
| Python packages | Yes | numpy 2.5.0, scipy 1.18.0, shapely 2.1.2, pillow 12.2.0 | installed with `pip` |
| An AI coding agent that can edit files and run commands | Yes | Claude Code, in the Claude desktop app, with the Claude Opus 5.6 model | |
| Git Bash | No | Used for the test runner. Appendix E has a PowerShell version | git-scm.com |
| **Godot editor** | **No** | Not used | |
| **Blender** | **Only for section 12** | 5.3.1 | blender.org |
| ChatGPT / Codex | No | Made the Blender models. Any agent that can run Blender scripts will do | |
| QGIS, Photoshop, other map tools | No | Not used | |

A free Nexus Mods account is needed to download DefiladeSE. The person must create it and download the files.

**Versions matter.** The mod reaches into the game's internals by name, so a game update can break it. If your game version is not v0.1.261, expect some fixes to need adjusting. v0.1.275 needed a new way to start the match (section 8.2). DefiladeSE has also had newer releases since. Its 1.3.0 guide mentions running solo battles in a second process. We never tested that. If the mod does not start a match on a newer version, look at DefiladeSE's battle-process setting first and choose the single-process mode.

**Computer power.** The original was built and tested on a PC with an RTX 5080 graphics card. The map is heavier than the game's own maps, so a weaker PC may need fewer buildings and trees (section 14).

### Mods we studied or ran alongside

| Mod | Why it mattered |
|---|---|
| Defilade New Vegas (nexusmods.com/defilade/mods/198) | Has a fully custom map as readable scripts. **This is where the main technique came from** (`fnv_maps.gd`, `fnv_hooks.gd`). Read, not installed |
| MapManager (mods/30) | Has the list of the game's base map numbers. Read, not installed |
| Call to Defilade (mods/57), version 3.3.1 | Was installed while we built the map. It also replaces the game's command, trench and tower scripts, so our mod adds itself on top of it. The map should be tested both with and without it. **We only tested with it** |

### Tools and skills the agent used

- **Shell commands** (Bash and PowerShell): nearly all the work. About 700 commands over the project.
- **Reading and writing files**, including looking at screenshots from the game.
- **Web search**: finding mods, Blender versions, and building names.
- **Asking the person**: for the location, and for permission each time before running test matches.
- **The Dev Helper mod** (Appendix D), written for this project. It was the most important tool: it lets the agent run small test scripts inside the live game and read the answers.
- **"Computer use" (controlling the mouse and screen): tried, and it did not work.** The game runs with administrator rights, so the agent could not click in it or take pictures of it. The Dev Helper replaced it.
- **`handoff-brief` skill**: used once, to write the instructions for the Blender models. It is a personal skill and is not required.
- No Godot tool, map software or paid service was used.

---

## 5. Where the map data came from

Everything is free, needs no account or key, and is downloaded by `fetch_area.py` (Appendix B).

| Data | Source | How it was requested | Detail |
|---|---|---|---|
| **Elevation** | **USGS 3DEP** (3D Elevation Program, United States Geological Survey) | `https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage` as a 32-bit float TIFF, `bboxSR=4326`, bilinear | One value every 2 m, heights in metres. "Bare earth": buildings and trees are already removed |
| **Roads, paths, buildings, parking, water, woods** | **OpenStreetMap** | `https://api.openstreetmap.org/api/0.6/map.json?bbox=…`, in 16 small squares, two at a time | Outlines, road types, street names, and floor counts where someone entered them |
| **Tree cover** | **NLCD Tree Canopy Cover 2021** (US Forest Service, served by MRLC) | `https://www.mrlc.gov/geoserver/mrlc_display/wms`, layer `nlcd_tcc_conus_2021_v2021-4`, as GeoTIFF | 0–100 % per pixel. The source is 30 m per pixel, so it is coarse |

### About "imagery"

**No satellite, aerial or street photos went into the map.** What looks like imagery is generated:

- The **grass and soil** are the game's own ground material.
- The **roads, lane lines, car parks, paths and water** are painted by our script from OpenStreetMap lines into `paint.png`, then coloured by a shader.
- The **tree-cover map** is the only picture-like source. It was made by the government from satellite images, but we only use its percentages to decide how many trees to plant.
- The **Blender buildings** were modelled by looking at public photos of the real buildings. No photo was pasted onto a model.

### How the elevation was processed

1. Download a square of heights in metres around the chosen centre.
2. Rotate it to match the street grid (section 7 explains why).
3. Read **where the picture really lies from the tags inside the TIFF**, not from the box that was asked for. The elevation server is asked in degrees and returns a box that is square in *degrees*, which is taller than it is wide in metres (about 28 % taller at 39° north). Our first map ignored this: every hill was squeezed north to south and did not match the streets. The script in Appendix C reads the tags.
4. Sample it every **4 m** to make a 621 × 621 grid.
5. Smooth it lightly (Gaussian blur, 1.6 cells) to remove bumps.
6. Smooth it more under roads, and make it level under each building.
7. Subtract the lowest height, so the map starts near 0. The full original map reached about 70 m above its lowest point. Heights are **true scale**, not exaggerated.
8. Slope the land down to the game's flat plain just outside the border.

### Problems we had with the sources

- **The Overpass servers** (the usual way to query OpenStreetMap) kept failing with errors 502 and 504, time-outs and a certificate error. We switched to OpenStreetMap's own API, in small squares. That API is meant for map editing, so use it for one small area and never in a loop. If it refuses, wait, or use Overpass when it recovers.
- **An error page can arrive looking like a success.** The script checks that each picture really is a TIFF.
- **OpenStreetMap had no building heights and few floor counts.** Missing ones are chosen: houses get 1 or 2 floors, blocks 2 or 3.
- **OpenStreetMap is uneven.** Some streets have every house drawn, others none. Look at your area on openstreetmap.org first. If the houses are missing there, they will be missing in your map.

---

## 6. Step by step: from nothing to a map in the game

Replace `<GAME>` with the real game folder, for example `C:\Program Files (x86)\Steam\steamapps\common\Defilade`.

### Step 1. Install the mod loader

1. Close the game.
2. Download DefiladeSE from its Nexus page. Take the file from the **Files** tab and check that its name starts with "DefiladeSE". On other mods' pages, the "required files" pop-up offers DefiladeSE again, and it is easy to download the wrong thing.
3. In `<GAME>`, rename `libsentry.windows.release.x86_64.dll` to `libsentry_orig.dll`. That is your backup of the original.
4. Unzip DefiladeSE into `<GAME>`. It adds its own `libsentry.windows.release.x86_64.dll` and a `mods` folder.
   If Windows refuses to write there, the folder is protected. Approve the prompt yourself, or move the game to a Steam library outside `Program Files`.
5. Start the game from Steam and press **F9**. A mod menu should open.

DefiladeSE works by replacing one of the game's DLL files. A Steam update or "Verify integrity of game files" can put the original back, and then no mods load. Copy the DefiladeSE file in again if that happens.

**To uninstall:** delete the `mods` folder and the new DLL, then rename `libsentry_orig.dll` back.

### Step 2. Install the Dev Helper

Make `<GAME>\mods\defilade_dev_helper\` with the two files from Appendix D. In the game press **F9 → Reload Mods**. The log should say `dev helper ready`.

There are two logs. You will need both:

- **Mod log:** `<GAME>\mods\DefiladeSE\defiladese_runtime.log`
- **The game's own log:** `%APPDATA%\Godot\app_userdata\Defilade\logs\godot.log`. Engine errors, such as the physics limit in section 9, appear here. Older runs are kept beside it with a date in the name.

Then test it with a small script (Appendix E, then script 1 in Appendix I). Do not go on until you get an answer back.

**Safety:** the helper runs any file called `cmd.gd` placed in its folder. Never put a file from a stranger there. Switch it off in F9 when you are finished.

### Step 3. Install Python

```powershell
winget install Python.Python.3.12
```

Open a new terminal window, then:

```powershell
python -m pip install numpy scipy shapely pillow
```

### Step 4. Choose the place

- On openstreetmap.org, right-click the centre and choose "Show address". The two numbers are latitude and longitude. In the Americas, longitude is **negative**.
- The map covers about 1.1 km in every direction from there.
- Check that houses are drawn, that there is an interesting mix of roads, and that the hills are not extreme (section 14).
- To convert degrees, minutes and seconds: `degrees + minutes/60 + seconds/3600`, negative for south and west.

### Step 5. Download and build the map data

Make a work folder **outside** the game, for example `Documents\my_map_tools`. Save `config.py`, `fetch_area.py` and `build_map.py` from Appendices A to C there. Put your coordinates in `config.py`. In that folder run:

```powershell
python fetch_area.py
```

```powershell
python build_map.py
```

Each took well under a minute for us. You should see three `OK` lines from the first. The second should end with the roads, trees and flags it placed. If it prints a `WARNING`, do what it says and build again.

**Now open `out\preview.png` and look at it.** You should recognise the place. Dark lines are roads, blue is water, red boxes are large buildings, tan boxes are houses, green dots are trees, yellow letters are capture points, and light blue circles are the two starting points. North is roughly up, but the picture may be turned by up to 45°. **Do not go on until this picture looks right.** It is far quicker to fix the data here than in the game.

### Step 6. Put the map in the game

**Path A (you have the mod's code).** The code has so far only been run with the original map's data. It reads everything about the place from the data files, so it should accept yours, but you are the first to try:

1. Make `<GAME>\mods\hometown_map\`. Keep that folder name and the `id` in `mod.json`, because the test scripts look for it.
2. Copy in `main.gd`, `trench_hills.gd`, `far_view.gd`, `store_hall.gd`, `paint.gdshader` and `mod.json`.
3. Copy in `map.json`, `height.bin`, `paint.png` and `preview.png` from your `out` folder. Always copy them **together**. They describe the same ground, and mixing versions leaves floating or buried houses.
4. Do not copy the other person's `stores` folder.

**Path B (you do not):** write the mod using section 8, Appendix F and section 9. Build it in this order, testing each step in the game: ground only → units standing on it → clicks → 20 buildings → roads → trees → all buildings → bases → trenches → everything else.

### Step 7. Start it

1. At the **main menu**, press **F9 → Reload Mods**. "Hometown Map" should be listed. Close F9.
2. Press **F7**. The map only starts from the main menu.
3. Loading took between one and one and a half minutes for us. The bar can stand still for about 30 seconds while the houses are raised. That is normal.

A healthy log has lines like these:

```
[hometown_map] ready: 773 roads, 1664 buildings. F7 at the main menu starts it.
[hometown_map] starting the match
[hometown_map] arena taken in hand
[hometown_map] plan placed: hills 2480 m a side | road pieces 2236/2236 of 2236 | points 5
[hometown_map] buildings: 541 asked, arena went from 0 to 541 in 28748 ms, 350 plasters
[hometown_map] trees planted: 10710
[hometown_map] built: phases [...]
[hometown_map] trenches follow the hills
[hometown_map] clicks follow the hills
[hometown_map] supply builds on the hills
```

If a line is missing, that is the part that failed. The mod also writes `build_report.json` in its own folder, and `last_source.json` if a generated script did not compile.

**If nothing happens:**

| Problem | Look at |
|---|---|
| F9 does nothing | DefiladeSE is not loaded. Check step 1, and whether a game update put the old DLL back |
| The map is not in the F9 list | `mod.json` must be directly inside `mods\hometown_map\`, not one folder deeper |
| It is listed with an error | Read the mod log. Usually a missing file or a wrong indent |
| `map.json could not be read` or `height.bin could not be read` | A data file is missing, damaged, or from a different build |
| F7 does nothing | You must be at the main menu, not in a match. Or use F9 → Hometown Map → Start |
| A normal match starts, without your map | The log has no `arena taken in hand`. The game's scripts have changed, or the match runs in a second process (section 4) |
| `our script for … did not compile` | Open `last_source.json` in the mod's folder. It holds the generated code |
| The list shows an old version number | It can stay stale after a reload. Restart the game to refresh it |

### Step 8. Level the ground under the two bases (one more round)

The game decides exactly where each headquarters stands, near the starting points. The first build only guesses. To correct it:

1. With the match running, use script 2 in Appendix I to read the `HescoFob` positions.
2. Put both `(x, z)` pairs in `HQ` in `config.py`.
3. Run `build_map.py` again, copy the four files, and restart the map.

In the original, the bases ended up about 32 m and 95 m from the starting points, so do not skip this.

### Step 9. Test

Work through section 16.

---

## 7. What the build script does, and the files it makes

`build_map.py` (Appendix C), in order:

1. **Turns latitude and longitude into metres** from the centre. One degree north is 111,132 m. One degree east is 111,320 m × cos(latitude).
2. **Rotates the whole map to the street grid.** The game can only place buildings square to the map, never at an angle. The script measures the direction of every wall, finds the most common one, and turns everything to match (about 16° in the original). Buildings on streets that run at other angles are still squared up, so they do not line up perfectly with their road.
3. **Builds the ground** (section 5).
4. **Sorts the roads** by type and gives each a width: main road 13 m, side street 7.5 m, service road 4.5 m, driveway 3.2 m. Tunnels are left out.
5. **Turns buildings into what the game can build:**
   - Houses under 330 m² become one rectangle of the same area.
   - Large or attached buildings are cut into rectangles.
   - Big ones become the game's **apartment slabs**, which are always 12 m deep and a multiple of 15 m long.
   - Sheds, garages and roofs are skipped. So is anything smaller than 38 m² or too close to the border.
   - Anything overlapping a road is moved or shrunk a little, or dropped.
6. **Levels the ground** under each building and both bases.
7. **Paints** roads, paths, lane centres and water into one picture.
8. **Plants trees** where tree cover and mapped woods say, but not on roads, paths, water, sports pitches or houses.
9. **Places five capture points and two starts** on the nearest named roads. The points take the real street names.
10. **Sorts buildings by importance.** The 350 houses nearest the action are marked to be complete game buildings. The rest get `far: 1` and become cheap copies. Section 9, bug 6 explains why.

### Files

| File | Contents |
|---|---|
| `height.bin` | 621 × 621 heights as little-endian 32-bit floats, row by row, 4 m apart, from −1240 to +1240 |
| `paint.png` | 4096 × 4096. Each colour channel is a **distance**, not a colour. Red: distance to the road edge. Green: distance from the middle of main roads (for the yellow line). Blue: paths and driveways. Alpha: water. In red, blue and alpha, 127.5 is exactly the edge, and the range is ±8 m |
| `map.json` | Sizes, roads, buildings (`plots`), trees, flags and starts |
| `preview.png` | For people to look at. The mod does not read it |

Fields in `map.json`:

- `half` 1118.8 (playable half-width), `ext` 1240 (ground half-width), `step` 4, `n` 621, `rotation_deg`
- `plots`: `rect` [x, z, width, depth] from the **corner**, `front` (which way the door faces), `storeys`, `block` (1 = apartment slab), `big`, `name`, `y` (ground height), `far` (1 = cheap copy)
- `trees`: [x, z, scale, in-woods]
- `roads`: `w` width, `name`, `h` type, `pts`, and `kind` and `highway`, which the mod reads
- `flags`: `letter`, `at`, `word` · `spawns`: two [x, z] points

### Differences from the original script

The appendix version was generalised for you. It was run from start to finish on a different public place (the centre of Gettysburg, Pennsylvania) and the preview showed the correct town. **It has not been loaded in the game.** The original it came from has. The changes:

- Settings moved to `config.py`, with no location inside the scripts.
- **A larger download.** The original fetched ±1300 m. After its 16° rotation, about 1 % of the playable area, in the corners, had no real data and used stretched edge values. The new default covers any rotation.
- Base positions are settings. They were fixed numbers for the original map.
- `kind` and `highway` are written out. The original left them out, and the mod got away with it.
- `BASE`, with warnings, for flat or very hilly places (section 14).
- It no longer fails when a place has only one connected road shape or one building.

---

## 8. How the mod gets the map into the game

This section is for the agent. Appendix F has the matching code from the working mod.

### 8.1 The main idea

When a match starts, the game creates its battlefield from `res://scripts/world/arena.gd`. The mod:

1. Watches `get_tree().node_added`.
2. When a node with the `arena.gd` script appears, and the player pressed F7, it creates a new script **in memory** that `extends` the game's one.
3. It swaps that script onto the node, before `build()` runs. All script variables are saved and put back, because `set_script` wipes them.
4. Overridden functions call `super.…`, so the game still does its normal work, with our data added.

The game's scripts are compiled, so their source cannot be read. But Godot can still list their **function names, arguments, default values, constants and properties** while the game runs (`get_script_method_list`, `get_script_constant_map`, `get_property_list`). The mod uses these to generate overrides with exactly matching signatures. That is what `_info`, `_type`, `_override` and `_replace` do.

### 8.2 Starting the match

`_launch()` makes a match configuration, picks base map **8** with `map_pick.gd`, `configure(cfg, 8, 0)`, sets RTS mode (**4**), and starts the match (see the note on v0.1.275 below). Base map 8 ("Autumn") was chosen because it is green and is the game's largest at 2.2 km (half-width 1118.8 m). Our first try used map 9 (desert, hidden). Others in this game version: 0 Towns and Trenches, 1 Desert Towns, 2 Villages, 3 Snow Farms, 4 Countryside, 5 Rivers, 10 Desert River, 15 Eastern Front Village, 17 Realistic Autumn. Only 8 has been tested with the finished mod.

**Changed in Defilade v0.1.275.** Up to v0.1.261 the mod called `game.net_build_match(cfg)`. Since v0.1.275 that only closes the menu and starts nothing, with no error. The mod now calls `game._start_match(cfg)`, and must first do what the menu's own PLAY button does:

| Step | Without it |
|---|---|
| `_menu_backdrop = false`, before the start | The match is taken for the battle behind the menu: no starting FOB, vehicles or full squad |
| `hud.ui_on = true`, before the start | No interface: no cards on the right |
| Open the pause menu once and close it, after the start | Escape does not open the pause menu |

There is no loading card with this start, so the screen can seem frozen for about 30 seconds while the buildings go up. Do not close the window.

### 8.3 The build phases

While building, the arena calls `_bt(name)` at the start of each phase:

`materials, water, plan, bridges, roads, runs, floor, rocks, buildings, interior, props, skin, planting, banks, edge`

| At | The mod does |
|---|---|
| `plan` | Empties the game's own towns, fields, woods and works. Adds our ground, roads and flags |
| `rocks` | Gives our ground the game's grass material, which does not exist before the `floor` phase |
| `buildings` | Raises all our buildings |
| planting | Replaces the game's tree functions in `terrain_props.gd` with ours |
| end of `build()` | Lifts everything that was left at height 0 |

### 8.4 The ground

- The game has stepped terraces with cliffs. We replace two scripts: `terraces.gd` (the visible ground) and `terrace_set.gd` (the answers to "how high is the ground here?").
- `terraces.gd` also has two **static** variables, `on` and `cur`, which soldiers, vehicles, shells and the camera ask directly. Set `cur` to our object and `on` to true, or the units ignore the hills.
- Our ground is one smooth sheet in 400 tiles, each with a matching collision shape.
- The height lookup must split each 4 m square into the **same two triangles** as the visible mesh. Otherwise units float or sink by a few centimetres.
- Switch it all off again when the match ends (`tree_exiting`), or the next normal map is broken.

### 8.5 Buildings

`arena.spawn_building(centre, size, seed, front, storeys, church)` builds a house and `arena.raise_block(rect, storeys, seed, …)` builds a slab. **Both ignore the height you give and build at 0.** So:

```
mark = arena.lift_mark()
… build …
arena.lift_since(mark, ground_height, extra_nodes)
```

### 8.6 Roads

The game bakes its own roads into the ground picture before a mod can add any. So our roads are drawn by a second material (`material_overlay`) over the same ground mesh, using `paint.png` and Appendix G. The road list is also given to the game's plan.

### 8.7 Living with other mods

Call to Defilade replaces some of the same scripts. If you put your script straight over theirs, their features vanish. Ours extends whatever script is **already there**, and waits a few seconds for the other mod to finish first.

---

## 9. Every bug we hit, and how it was fixed

**Read this first:** almost every bug has the same root cause. **The game was written for flat ground at height 0, and it judges, stores and draws things by absolute height.** If a feature misbehaves on hills, look for that before anything else.

The general cure, used many times: before the game's function runs, convert heights to "flat land" by subtracting the ground height. Afterwards, convert the results back by adding it. In the code this is `flat()` / `up()`, with `go_in()` / `go_out()` marking when the game is "talking in flat land".

### The basics

| # | What we saw | Cause | Fix |
|---|---|---|---|
| 1 | No buildings, though the game counted 247 | Built at height 0, buried 11–22 m under the hill | `lift_mark` / `lift_since` around each building |
| 2 | No roads | The game bakes roads before the mod adds them | Paint them as an overlay on the ground |
| 3 | Ugly stepped hills | The game's terraces only do flat steps | Own smooth mesh from the heightmap, replacing both terrace scripts |
| 4 | Units ignored the hills | They ask `terraces.gd`'s static `on` and `cur`, not our object | Set both |
| 5 | Bases, poles, wrecks and props buried | All placed at height 0 | A "settle" pass lifts anything more than 3 m under the ground, and keeps watching for new things during the match |
| 6 | **Soldiers would not walk.** They hovered 2 cm up with a falling speed of −107 m/s | **The physics engine (Jolt) allows 65,536 bodies.** We had passed it, so new soldiers silently got no body. The only clue was one log line: `Failed to create underlying Jolt Physics body` | Only 350 full houses (62–124 bodies each) and 70 full slabs (about 195 each). Other houses are solid copies with one body, and other slabs have their bodies merged. Total: about 40,700 |
| 7 | Mouse clicks landed far away | The game only looks for ground up to about 11 m | March along the mouse ray until it meets our ground (`click_ground`) |
| 8 | Trees did not appear | We passed `Vector3.ZERO` as a scale | Use `Vector3.ONE` |
| 9 | Trees turned black | Each tree used a slot in a small shader table, which overflowed (`Too many instances using shader instance variables`) | Change `instance uniform` to `uniform` in the tree shaders while our map runs. Restore them afterwards, and keep a reference or the game reloads them unchanged |
| 10 | Windows said "not responding" and the game closed | Raising the houses froze one frame for about 25 s | Call `DisplayServer.force_process_and_drop_events()` every 200 ms while building |
| 11 | Preview had no roads | Resizing an RGBA picture multiplied the colours by alpha | Resize each channel separately |

### Trenches

| # | What we saw | Cause | Fix |
|---|---|---|---|
| 12 | Digging did nothing visible | Trenches were dug at height 0, about 40 m under the hill | `trench_hills.gd` converts heights in and out of the trench code. The trench shader lifts its points, and holes are opened in our ground |
| 13 | Men near a trench dropped underground | The game's path points and climb curve use fixed flat heights | Lift path points as they are handed out, carry the climb curve onto the hill, and add a safety net that puts sunken men back |
| 14 | Men climbed in again and again, and would not leave | "Am I in the trench?" was answered from absolute height, sometimes on a **background thread** we had not covered | Answer from the hill's height, and make the conversion thread-safe with a separate counter per thread |
| 15 | Men would not hold still in trenches | "In a trench" means "below sea level" to the game, and all orders are stored at height 0 | Our own version of the soldiers' decision script, plus lifted order points |
| 16 | Huge invisible slabs, and men sinking 27 cm near the base | Our settle pass had lifted the game's hidden flat floor (`FloorBody`), which the game cuts into 2 km slabs when a trench is dug | **Never lift `FloorBody`.** Keep a list of nodes to leave alone |

### Building and everything else

| # | What we saw | Cause | Fix |
|---|---|---|---|
| 17 | Could not place buildings, and the outline did not match the mouse | The placement check thought our ground was a cliff. The outline was drawn at height 0 | Run the whole placement check in flat-land mode, and raise the outline mesh |
| 18 | Men would not climb stairs, towers or go to upper floors | "Upstairs" means more than about 2 m above 0, so everyone was "upstairs" already | Ask with the building's own ground height subtracted |
| 19 | A tank sent to a tank pit drove 46 m underground | The pit gives an absolute ride height | Add the ground height |
| 20 | Machine-gun nests unmanned, bunkers gave no protection | Positions and shelter checks at height 0 | Same conversion |
| 21 | 18,000 cover spots unusable | Stored at height 0 | Raise a few each frame |
| 22 | Order marks, range rings and strike lanes invisible | Drawn near height 0 | Add the lift to their shaders |
| 23 | Explosion light in the wrong place, stretchers falling back every frame | Set at height 0, some of them every frame | Lift on creation, or after the game's own update each frame |
| 24 | Tunnels did not work | "Underground" is a fixed absolute depth, checked in **static** functions, which cannot be overridden | Leave all tunnels at the game's own depth (−3.6 m) and only put the hatches on the hill. The long middle of the ladder is skipped by moving the climb timer forward |
| 25 | Men stuck walking back and forth under the headquarters | The game only lets men under a house's floor if they are below 0 | Our mod walks them along their path through the dugout |

### Speed

| # | What we saw | Cause | Fix |
|---|---|---|---|
| 26 | Freezes of about half a second when zooming out | Whenever anything was added, our settle pass went over all 124,000 objects | Only look at new objects, plus a quarter of a millisecond of old ones each frame |
| 27 | Low frame rate when zoomed out, while CPU and GPU looked idle | One processor core was full. Every distant house was drawn in full detail, and our many wall materials stopped the game from grouping pieces | One shared wall material, simplified distant houses, and whole blocks drawn as one (`far_view.gd`) |

### Custom buildings

| # | What we saw | Cause | Fix |
|---|---|---|---|
| 28 | Shell damage did not show on the bank | The combined picture was not redrawn | Redraw the damaged part |
| 29 | White walls glared, distant model had dark walls | Material values too bright for the game's sun, and the distant model needed its own fix | Tone materials down, and check both views |
| 30 | Hills did not line up with streets and streams, streets were far too steep across | The elevation picture covers more ground north to south than was asked for, and the builder stretched it over the square | Take the position and scale from the TIFF's own tags. **Check:** streets should be nearly level from side to side (about 2 % on average), and streams should run along the low ground |

### Mistakes in our own testing

These cost as much time as the real bugs:

- **Calling game functions with made-up arguments crashed the game.** So did deleting soldiers in the middle of a match.
- `command.selected_men` wants the soldiers' **brains**, not the soldiers. Orders given with soldiers do nothing, which looks like a movement bug.
- Scripts sent before the match finished loading return nothing.
- A test that runs longer than its time limit leaves its answer for the next test. Results then arrive one step out of order.
- The released game **does not log GDScript errors** from test scripts. A failing script just returns null.
- `main.gd` has Windows line endings (CRLF). Search-and-replace scripts that expect LF silently find nothing.
- In generated code, write `INF`, not `inf`, and give arrays the default `[]`, not `null`.

---

## 10. How to test inside the running game

The Dev Helper looks for `cmd.gd` in its folder every 0.4 seconds, runs it once, and writes the answer to `out.txt`. The runner in Appendix E does the copying and waiting.

A test script always looks like this. `helper` is a node in the game and `api` is DefiladeSE's toolbox:

```gdscript
extends RefCounted
func run(helper, api):
	return {"in a match": api.is_in_match()}
```

Good habits:

1. **Look before you change.** First read the values the game holds. Then form a theory.
2. **Get a picture.** Appendix I, script 3 takes a screenshot from inside the game. Close the F9 menu first. A picture showed at once what numbers had hidden.
3. **Compare with a stock flat map**, with the same orders and the same timing.
4. **Follow one soldier** step by step instead of watching a crowd.
5. **Keep each test short**, about a minute at most, and wait for the right condition: the mod's `_settle_on` being true, not "some soldiers exist".
6. **Change one thing**, reload the mod, test again. Reload only at the main menu.
7. **After a fix, test the older features again.** The fix for trenches broke other things more than once.
8. **After a crash**, read the end of `defiladese_runtime.log` and the Windows Event Viewer before blaming the map.

**Frame rate trap:** the game holds itself at **30 fps whenever its window is not in front**, which is always the case while an agent is testing. Measure render time and draw calls instead (Appendix I, script 4), or ask the person to read the frame rate while playing.

Useful places in the game's memory:

| Path | What |
|---|---|
| `api.get_game()` | The main game object: `arena`, `soldiers`, `cover`, `tunnels`, `_cam_zoom`, `_zoom_to`, `leave_match()` |
| `game.get_node("CamPivot")` | Move this to move the camera |
| `game.get_node("Supply")` | Bases, flags and player buildings. `fobs` lists the headquarters |
| `api.get_se().mods["hometown_map"]["instance"]` | Our running mod |
| F9 → **Dump API** | Writes a large list of the game's objects and functions to `mods\DefiladeSE\dumps\`. Do it once during a match |

---

## 11. Keeping the frame rate up

Measured far zoomed out (900 m of ground from top to bottom of the screen), on an RTX 5080:

| | Before the fix | After | The game's own map |
|---|---|---|---|
| Draw calls | 22,700 | 7,900 | 4,900 |
| Processor time per frame | 16.7 ms | 4.7 ms | 4.4 ms |
| Graphics time per frame | 17.5 ms | 12.3 ms | 3.5 ms |

For 60 fps, both times must stay under 16.7 ms.

- **Draw calls and different materials cost more than triangles.** Share materials.
- **Watch the body count** after every change to the number of buildings. Stay well under 65,536. Soldiers, wrecks and player buildings also need bodies.
- About 5 ms of the graphics time is the hilly ground itself. We have not reduced that.
- Low total CPU use does not mean the processor is not the problem. One full core is enough.

---

## 12. Optional: real buildings made in Blender

Do this only when the map itself works. We replaced a few generic buildings with models of the real ones: a small bank first, then a large home-improvement store.

**How the work was split:** ChatGPT (Codex) wrote Python scripts that build each model in Blender 5.3.1. Claude wrote the game side (`store_hall.gd`) and a script that clears and levels the plot. A long written brief made sure the two fitted together.

**The rules that made it work:**

- Export as `.glb`, 1 unit = 1 metre, all transforms applied. Floor at height 0, walls continuing 0.6 m below it.
- Blender (x, y, z) becomes game (x, z, −y).
- **Every wall runs along X or Y.** The game's collision boxes cannot be rotated. The big store stands about 17° off the map's grid in real life, so it was straightened.
- A building is a set of **pieces** (walls about 6 m long, roof panels, columns), each with a *whole* and a *broken* version. The game swaps them when hit.
- Split every piece at **2.3 m**. The game hides the upper part when soldiers are inside.
- Doorways at least 2.4 × 2.7 m. No steps higher than 0.1 m. One flat floor.
- A `manifest.json` lists each piece, its collision boxes, and what holds it up.
- Object names must be unique and use only letters, numbers and `_`. Godot changes repeated names and dots.
- Loading a `.glb` in the running game gives **no simplified versions, no mipmaps and no texture compression**. Supply your own simple far-away model, keep textures small, and create mipmaps in code.
- At most 120 collision boxes for a small building and 600 for a large one.
- Open window holes looked better than glass. The game's own buildings have none.
- **Do one small building first** and test it completely: walking in, shooting out, shelling, collapsing, zooming out.

`store_hall.gd` extends the game's own large hall, `ind_hall.gd`, so the game already knows how to open it, damage it and send men inside.

---

## 13. What works, what is untested, what is known to be wrong

This is the state of the original map on 24 December 2026, version 0.4.x.

**Tested and working:** marching, driving, clicking, capturing (seen starting, not finishing), firefights, trenches (dig, enter, hold, fight from, leave), wire, tank traps, mines, camo nets, placing every building type we tried, upper floors, watchtowers, machine-gun nests, tank pits, bunkers, helicopters (fly, land, board, pick up), supply drops, shells and bombs, tunnels (dig, enter, move, leave), zooming out, and the custom bank.

**Never tested:**

- **Saving and loading**
- **A complete match from start to victory**
- Fighting inside tunnels, underground rooms, digging a new exit from below
- Stretchers in use, the tank bridge, tanks ramming custom buildings
- Running without the Call to Defilade mod
- Multiplayer (blocked on purpose)
- Real frame rate in a large battle
- The generalised scripts' output inside the game (section 7)

The large store was still being finished when this was written.

**Known limits:**

- Water is only painted. Troops walk across ponds and creeks.
- Bridges and underpasses are flat. Tunnels for roads are left out.
- Most houses are solid copies that cannot be entered.
- Slabs beyond the first 70 may not break apart properly.
- Some road edges look wavy up close.
- The land drops steeply just past the border.
- The game lets you mark a trench straight through a house.
- The extra road smoothing reaches further than intended: the script also fills the areas *enclosed* by roads. The ground there is a little softer than in reality.

---

## 14. Changing things, and places outside the United States

### Settings to try

| To change | Where |
|---|---|
| Location, base positions, flags, starts | `config.py` |
| Number of complete houses | `if k>350` in `build_map.py`. Higher needs more physics bodies |
| Number of complete slabs | `WHOLE_BLOCKS` in `main.gd` |
| Number of trees | `dens*.5` and `dens*.42` in `build_map.py`. Lower is faster |
| Road widths | `RW` in `build_map.py` |
| Start key | `KEY_F7` in `main.gd` |
| Quick test without roads, houses or trees | Switches in F9 → Hometown Map |

Do not change the map size at first. `HALF` must match base map 8, and `EXT`, the 4 m step and the shader all depend on each other.

### Flat towns and mountains: read this

Several fixes recognise "this was wrongly placed at height 0" by the ground being **at least 3 m above it**, and the upper-floor fix skips slabs standing below 16 m. In the original, 96 % of the ground was above 16 m, so this almost never mattered. **In a flat town it would.** Things could stay buried, and men might not use stairs.

- The build prints a `WARNING` if more than a quarter of the ground is below 16 m. Raise `BASE` in `config.py` by the number it suggests. This lifts the whole map and changes no slopes, except for a steeper drop outside the border.
- Mouse clicks and some drawing assume nothing is higher than 90 m. If the build warns about heights over 85 m, lower `BASE` or choose a gentler place.
- **`BASE` other than 1.0 was tested in the build script but not in the game.** Test clicks, buildings, upper floors and trenches after changing it.

### Outside the United States

OpenStreetMap covers the world. The elevation and tree services here do **not**. You need:

- **Elevation:** your country's own lidar data if it is open (many are), or Copernicus GLO-30, which covers the world at 30 m per pixel. GLO-30 is a *surface* model, so it includes treetops and roofs. Smooth it more. The result must be `geo/dem.tif`: a **square** picture of 32-bit heights in metres, covering exactly ±`SRC` metres around the centre, north at the top.
- **Tree cover:** ESA WorldCover or a national tree map, converted to 0–100, saved the same way as `geo/tcc.tif`. If there is none, make a picture filled with zeros. Trees will then only grow in woods drawn on OpenStreetMap.

We have not tried this. The NLCD layer also does not cover Alaska, Hawaii or Puerto Rico.

---

## 15. Privacy, licences and sharing

- **The map shows a real place.** It has the true street layout and real street names. Anyone who gets the `map.json`, `paint.png`, `preview.png` or a screenshot can work out where it is. Do not centre it on your home, or do not share it publicly.
- Your coordinates are sent to the USGS, MRLC and OpenStreetMap servers when you download.
- **Before sharing chat logs or scripts,** search for coordinates in every form: `12.345`, `12°34'56"`, and arithmetic such as `12+34/60`. Also look for street names, user names in file paths, and e-mail addresses. We missed the arithmetic form the first time.
- **OpenStreetMap requires credit** (Open Database License). Keep "© OpenStreetMap contributors" in the mod's description. If you publish the map data, its licence terms apply to that data too.
- USGS and NLCD data are public. Credit them as a courtesy.
- Do not include other people's mod files, or files from the game, in anything you publish.
- Real shop names and logos belong to their owners. Think twice before publishing a map that has them.

---

## 16. Final checklist

Work through this in the game. Tick only what you have **seen**.

**Data**
- [ ] `preview.png` is recognisably the right place
- [ ] The build ended without a `WARNING`, or you dealt with it
- [ ] All four data files were copied at the same time

**Loading**
- [ ] The log has all the lines from section 6, step 7, and no `ERROR`
- [ ] The game's own log (`godot.log`) has no `Failed to create underlying Jolt Physics body`
- [ ] It also has no `Too many instances using shader instance variables`
- [ ] Physics bodies are well under 65,536

**Looking**
- [ ] Roads, houses and trees are visible and sit on the ground, high up and low down
- [ ] Both bases stand on level ground
- [ ] Trees are green, not black
- [ ] Zooming out fully is smooth

**Playing**
- [ ] A squad walks where you click, uphill and downhill
- [ ] A vehicle drives where you click
- [ ] Two sides can see and shoot each other
- [ ] A capture point can be taken
- [ ] The building outline follows the mouse, and the building appears there
- [ ] Men dig a trench, get in, stay still, and come out
- [ ] Men go upstairs in a slab and up a watchtower
- [ ] Men enter and leave a tunnel
- [ ] A shell damages a house

**Afterwards**
- [ ] Leave to the menu and start the map a second time
- [ ] Start one of the game's normal maps. It must look and play normally
- [ ] Restart the whole game, then start the map again
- [ ] Play one complete match, and try saving and loading. **We never did, so you would be the first to know**

---

# Appendices

Copy these exactly. GDScript uses **tabs** for indentation, and spaces will break it.

## Appendix A. `config.py`

```python
# The only file you normally edit. Coordinates are decimal degrees: north and east positive, south and west negative.
LAT, LON = 39.8309, -77.2311   # centre of the map (this example is the public square in Gettysburg, Pennsylvania)
HALF = 1118.8                  # half the playable width in metres; must match the base map (8, Autumn)
EXT = 1240                     # half the width of the ground mesh, a little past the border
SRC = 1770                     # half the width of the data to download. Must be at least EXT * 1.42 so the corners
                               # still have data after the map is rotated to the street grid
# where the two headquarters stand (x, z in map metres). First run: leave as is. Then read the real
# positions in the game (node "HescoFob") and put them here, so the ground under them is levelled.
HQ = [(-60, -930), (60, 930)]
FLAGS = [(0, 0), (-560, -430), (540, -450), (-540, 470), (560, 440)]   # rough places; each snaps to the nearest named road
SPAWNS = [(-60, -960), (60, 960)]
BASE = 1.0                     # height in metres given to the lowest ground on the map. The original map used 1.0.
                               # Raise it if the build prints a WARNING about low ground (flat towns)
```

## Appendix B. `fetch_area.py`

```python
"""Downloads elevation, tree cover and street data for the square in config.py into geo/. United States only (see the guide)."""
import concurrent.futures as cf, json, math, os, time, urllib.parse, urllib.request
from config import LAT, LON, SRC
os.makedirs('geo', exist_ok=True)
dlat = SRC / 111132; dlon = SRC / (111320 * math.cos(math.radians(LAT)))
b = (LON - dlon, LAT - dlat, LON + dlon, LAT + dlat)          # west, south, east, north

def get(u):
    for i in range(4):
        try:
            return urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'map-builder/1.0'}), timeout=90).read()
        except Exception as x:
            e = x; time.sleep(3 * (i + 1))
    raise e

def tiff(name, r):
    if r[:4] not in (b'II*\0', b'MM\0*'):                       # an error page also arrives as "success"
        raise RuntimeError(f'{name}: not a TIFF, the server said: {r[:300]!r}')
    open(f'geo/{name}.tif', 'wb').write(r); return f'{len(r)} bytes'

def dem():      # USGS 3DEP bare-earth elevation, metres, 2 m per pixel
    q = urllib.parse.urlencode(dict(bbox=','.join(map(str, b)), bboxSR=4326, imageSR=4326, size=f'{SRC},{SRC}', format='tiff',
                                    pixelType='F32', interpolation='RSP_BilinearInterpolation', f='image'))
    return tiff('dem', get('https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage?' + q))

def canopy():   # NLCD tree canopy cover 2021, 0..100 percent
    n = round(SRC * 360 / 1300)
    q = urllib.parse.urlencode(dict(service='WMS', version='1.1.1', request='GetMap', layers='nlcd_tcc_conus_2021_v2021-4', styles='',
                                    srs='EPSG:4326', bbox=','.join(map(str, b)), width=n, height=n, format='image/geotiff'))
    return tiff('tcc', get('https://www.mrlc.gov/geoserver/mrlc_display/wms?' + q))

def osm():      # OpenStreetMap: roads, buildings, woods, water. 16 small requests, two at a time
    n = 4
    Q = [(b[0] + (b[2] - b[0]) * i / n, b[1] + (b[3] - b[1]) * j / n, b[0] + (b[2] - b[0]) * (i + 1) / n, b[1] + (b[3] - b[1]) * (j + 1) / n)
         for i in range(n) for j in range(n)]
    f = lambda q: json.loads(get('https://api.openstreetmap.org/api/0.6/map.json?bbox=' + ','.join('%.6f' % v for v in q)))['elements']
    E = {}
    with cf.ThreadPoolExecutor(2) as ex:
        for r in ex.map(f, Q):
            for e in r: E[(e['type'], e['id'])] = e
    json.dump(list(E.values()), open('geo/osm.json', 'w'))
    W = [e.get('tags', {}) for e in E.values() if e['type'] == 'way']
    return f"{sum('highway' in t for t in W)} roads and paths, {sum('building' in t for t in W)} buildings"

bad = 0
with cf.ThreadPoolExecutor() as ex:
    fs = {ex.submit(f): f.__name__ for f in (dem, osm, canopy)}
    for f in cf.as_completed(fs):
        try: print(fs[f], 'OK', f.result())
        except Exception as x: bad = 1; print(fs[f], 'FAILED', repr(x))
raise SystemExit(bad)
```

## Appendix C. `build_map.py`

Dense, but it works as it is. Change settings in `config.py`, not here.

```python
"""Map data, 2.2 km: writes out/{map.json,height.bin,paint.png,preview.png} from geo/. Settings are in config.py."""
import json,math,random,numpy as np,time
from collections import Counter
from PIL import Image,ImageDraw
from scipy import ndimage as ndi
from shapely.geometry import Polygon,LineString,Point,box
from shapely.ops import unary_union
from shapely.strtree import STRtree
from shapely import contains_xy
import os;os.makedirs('out',exist_ok=True);t0=time.time()
from config import LAT as lat,LON as lon,HALF,EXT,SRC,HQ,FLAGS,SPAWNS,BASE
assert SRC>=EXT*1.42,'SRC too small: the corners would have no data once rotated'
GS=4;PX=4096;parts=lambda g:list(g.geoms) if hasattr(g,'geoms') else [g]   # one shape or many
E=json.load(open('geo/osm.json'));kx,ky=111320*math.cos(math.radians(lat)),111132
N={e['id']:((e['lon']-lon)*kx,-(e['lat']-lat)*ky) for e in E if e['type']=='node'}
W=[(e.get('tags',{}),[N[i] for i in e['nodes'] if i in N]) for e in E if e['type']=='way']
WAY={e['id']:[N[i] for i in e['nodes'] if i in N] for e in E if e['type']=='way'}
for e in E:   # multipolygon outers count as plain ways
    if e['type']=='relation' and e.get('tags',{}).get('type')=='multipolygon':
        for m in e['members']:
            if m['role']=='outer' and m['type']=='way' and len(WAY.get(m['ref'],[]))>3:W.append(({k:v for k,v in e['tags'].items() if k!='type'},WAY[m['ref']]))
sx=sy=0
for t,p in W:
    if 'building' in t and len(p)>3:
        for a,b in zip(p,p[1:]):
            L=math.dist(a,b);th=4*math.atan2(b[1]-a[1],b[0]-a[0]);sx+=L*math.cos(th);sy+=L*math.sin(th)
ang=math.atan2(sy,sx)/4;c,s=math.cos(-ang),math.sin(-ang)
W=[(t,[(x*c-y*s,x*s+y*c) for x,y in p]) for t,p in W]
print('rotated %.1f deg'%-math.degrees(ang))
g=np.arange(-EXT,EXT+1,GS,dtype=float);n=len(g);X,Z=np.meshgrid(g,g)
def samp(f,X,Z):
    ux,uz=X*c+Z*s,-X*s+Z*c;im=Image.open(f);a=np.array(im).astype(float);mz,mx=a.shape;t=im.tag_v2
    if 33550 in t and 33922 in t:   # the file says itself where it lies; the elevation server widens the box that was asked for
        (px,py),(x0,y0)=t[33550][:2],t[33922][3:5]
        ix,iz=(lon+ux/kx-x0)/px-.5,(y0-lat+uz/ky)/py-.5
    else: ix,iz=(ux+SRC)/(2*SRC)*mx-.5,(uz+SRC)/(2*SRC)*mz-.5
    assert ix.min()>-1.5 and iz.min()>-1.5 and ix.max()<mx+.5 and iz.max()<mz+.5,f+' does not cover the map'
    return ndi.map_coordinates(a,[iz,ix],order=1,mode='nearest')
H=ndi.gaussian_filter(samp('geo/dem.tif',X,Z),1.6)
inside=np.maximum(abs(X),abs(Z))<=HALF
print('height %.1f..%.1f'%(H[inside].min(),H[inside].max()));H-=H[inside].min()-BASE
# --- roads
RW=dict(motorway=15,motorway_link=7,primary=13,primary_link=6,secondary=11,secondary_link=6,tertiary=9,unclassified=7,residential=7.5,service=4.5)
sq=box(-EXT,-EXT,EXT,EXT);inn=box(-HALF,-HALF,HALF,HALF);roads=[];paths=[]
for t,p in W:
    h=t.get('highway')
    if not h or len(p)<2 or t.get('tunnel') or t.get('area')=='yes':continue
    l=LineString(p).simplify(.6).intersection(sq)
    for q in(l.geoms if hasattr(l,'geoms') else [l]):
        if q.geom_type!='LineString' or q.length<4:continue
        if h in RW:
            w=RW[h];sv=t.get('service','')
            if sv=='driveway':w=3.2
            if sv=='parking_aisle':w=9
            if t.get('oneway')=='yes' and h in('primary','secondary'):w*=.75
            roads.append((h,w,q,t.get('name',''),sv,t.get('oneway')=='yes'))
        elif h in('footway','path','cycleway','pedestrian','steps','track'):paths.append((1.8,q))
rd=unary_union([q.buffer(w/2+.8) for h,w,q,_,sv,_ in roads if sv!='driveway'])
rt=STRtree([r[2] for r in roads if r[4]!='driveway' and r[0]!='motorway']);rl=[r for r in roads if r[4]!='driveway' and r[0]!='motorway']
# --- buildings: attached units are joined, then cut into axis-aligned pieces
polys=[];tags=[]
for t,p in W:
    if 'building' in t and t['building'] not in('roof','shed','garage','garages') and len(p)>3:
        P=Polygon(p).buffer(0)
        if P.area>38 and inn.buffer(-24).contains(P.centroid):polys.append(P);tags.append(t)
U=unary_union([P.buffer(.4,join_style=2) for P in polys]);U=parts(U);tr=STRtree(polys);out=[];occ=[]
def pieces(P):
    """greedy cover of a footprint by rectangles on a 1 m grid"""
    x0,y0,x1,y1=P.bounds;gx=np.arange(x0+.5,x1,1.);gy=np.arange(y0+.5,y1,1.);XX,YY=np.meshgrid(gx,gy);M=contains_xy(P,XX,YY);R=[]
    for _ in range(12):
        best=(0,);h=np.zeros(M.shape[1],int)
        for j in range(M.shape[0]):
            h=np.where(M[j],h+1,0);st=[]
            for i in range(len(h)+1):
                v=h[i] if i<len(h) else 0;k=i
                while st and st[-1][1]>=v:
                    k,hh=st.pop();a=hh*(i-k)
                    if min(hh,i-k)>=6 and a>best[0]:best=(a,k,j-hh+1,i-k,hh)
                st.append((k,v))
        if best[0]<45:break
        _,i,j,w,d=best;M[j:j+d,i:i+w]=False;R.append((x0+i,y0+j,float(w),float(d)))
    return R
def cut(v,m):return max(1,math.ceil(v/m))
for P in sorted(U,key=lambda q:-q.area):
    ids=[i for i in tr.query(P) if polys[i].intersects(P)];tt=[tags[i] for i in ids]
    lv=max([int(float(t.get('building:levels',0) or 0)) for t in tt]+[0]);kind=Counter(t['building'] for t in tt).most_common(1)[0][0];names=[t.get('name') for t in tt if t.get('name')]
    b=P.bounds;fill=P.area/((b[2]-b[0])*(b[3]-b[1]))
    if P.area<330 and len(ids)==1:   # a house: one rectangle of the same area, squared up
        k=math.sqrt(fill);w,d=max(8.5,(b[2]-b[0])*k),max(8.5,(b[3]-b[1])*k);cc=P.centroid;R=[(cc.x-w/2,cc.y-d/2,w,d)]
    else:
        R=pieces(P)
        if not R:k=math.sqrt(fill);w,d=max(8.5,(b[2]-b[0])*k),max(8.5,(b[3]-b[1])*k);cc=P.centroid;R=[(cc.x-w/2,cc.y-d/2,w,d)]
    row=kind=='terrace' or len(ids)>2;flat=not row and P.area>330
    for x,y,w,d in R:
        lo,hi=min(w,d),max(w,d);along=w>=d;items=[]
        if (flat and lo>=10 or row and lo>=7.5) and hi>=27:   # the game's slabs: 12 m deep, 15 m sections
            rows=max(1,int(lo/12.4+.25));L=min(int((hi+3)//15)*15,90);k=max(1,round(hi/(L+.1))) if hi>100 else 1
            for r in range(rows):
                off=(r-(rows-1)/2)*12.4
                for kk in range(k):
                    ao=(kk-(k-1)/2)*(L+.6);cx,cy=x+w/2+(ao if along else off),y+d/2+(off if along else ao)
                    items.append((cx,cy,L if along else 12.,12. if along else L,1))
        else:
            nx,ny=cut(w,24),cut(d,24)
            for i in range(nx):
                for j in range(ny):items.append((x+w/nx*(i+.5),y+d/ny*(j+.5),w/nx-(.6 if nx>1 else 0),d/ny-(.6 if ny>1 else 0),0))
        for xx,yy,ww,dd,blk in items:
                if min(ww,dd)<6.5:continue
                q=box(xx-ww/2,yy-dd/2,xx+ww/2,yy+dd/2)
                if q.intersection(rd).area>.12*q.area or max(abs(xx)+ww/2,abs(yy)+dd/2)>HALF-14:continue
                sh=1.;near=rl[rt.nearest(q)][2];np_=near.interpolate(near.project(Point(xx,yy)));dx,dy=np_.x-xx,np_.y-yy
                if blk:
                    for _ in range(6):   # slide a slab off the road, never shrink it
                        if not q.intersects(rd):break
                        l=math.hypot(dx,dy) or 1;xx-=dx/l*1.2;yy-=dy/l*1.2;q=box(xx-ww/2,yy-dd/2,xx+ww/2,yy+dd/2)
                while not blk and q.intersects(rd) and sh>.7:sh-=.08;q=box(xx-ww*sh/2,yy-dd*sh/2,xx+ww*sh/2,yy+dd*sh/2)
                if q.intersects(rd) or min(ww,dd)*sh<6.5:continue
                fr=[int(np.sign(dx)),0] if abs(dx)>abs(dy) else [0,int(np.sign(dy))]
                st=max(2,min(lv,9)) if (blk and lv) else (3 if flat and rows==1 else 2) if blk else min(lv,3) or random.Random(len(out)).choice([1,2,2])
                occ.append(q);out.append(dict(rect=[round(q.bounds[0],2),round(q.bounds[1],2),round(ww*sh,2),round(dd*sh,2)],front=fr if any(fr) else [0,1],storeys=int(st),block=blk,big=int(flat or row),name=names[0] if names else ''))
# later pieces that touch earlier ones of another building go
ot=STRtree(occ);bad=set()
for i,q in enumerate(occ):
    for j in ot.query(q):
        if j<i and j not in bad and q.buffer(-.15).intersects(occ[j].buffer(-.15)):bad.add(i);break
out=[o for i,o in enumerate(out) if i not in bad];occ=[o for i,o in enumerate(occ) if i not in bad]
print('footprints',len(polys),'joined',len(U),'-> pieces',len(out),'blocks',sum(o['block'] for o in out),'%.0fs'%(time.time()-t0))
# --- the ground eased under roads and levelled under houses
def raster(geoms,scale=1,val=None):
    im=Image.new('L',(n*scale,n*scale),0);d=ImageDraw.Draw(im)
    for q in geoms:d.polygon([((x+EXT)/GS*scale+.5*(scale-1),(y+EXT)/GS*scale+.5*(scale-1)) for x,y in q],fill=255)
    return im
flatw=ndi.gaussian_filter((np.array(raster([list(q.exterior.coords) for q in parts(rd)]))>0).astype(float),1.0);Hs=ndi.gaussian_filter(H,3)
H=H*(1-flatw)+Hs*flatw
pad=np.zeros_like(H);tgt=np.zeros_like(H)
for o,q in zip(out,occ):
    x0,y0,x1,y1=q.bounds;i0,i1=int((x0-14+EXT)//GS),int((x1+14+EXT)//GS)+1;j0,j1=int((y0-14+EXT)//GS),int((y1+14+EXT)//GS)+1
    XX,ZZ=X[j0:j1,i0:i1],Z[j0:j1,i0:i1];dd=np.hypot(np.maximum(np.maximum(x0-XX,XX-x1),0),np.maximum(np.maximum(y0-ZZ,ZZ-y1),0))
    y=H[j0:j1,i0:i1][dd<=5.7].mean();o['y']=float(y);wt=np.clip((14-dd)/(14-5.7),0,1)**1.5+(dd<=5.7)*50
    pad[j0:j1,i0:i1]+=wt;tgt[j0:j1,i0:i1]+=wt*y
k=np.clip(pad,0,1);H=np.where(pad>0,H*(1-k)+tgt/np.maximum(pad,1e-9)*k,H)
wat=[(t,p) for t,p in W if t.get('waterway') in('stream','river','ditch','drain') and len(p)>1 and not t.get('tunnel')]
ponds=[Polygon(p).buffer(0) for t,p in W if t.get('natural')=='water' and len(p)>3]
# outside the map the land sinks to the game's far plain
for bx,bz in HQ: # the two headquarters stand on level pads
    r_=np.hypot(X-bx,Z-bz);w_=np.clip((r_-34)/34,0,1);w_=1-w_*w_*(3-2*w_);H=H*(1-w_)+float(H[r_<30].mean())*w_
D=np.maximum(abs(X),abs(Z));f=np.clip((D-HALF-4)/(EXT-HALF-8),0,1);f=f*f*(3-2*f);H=H*(1-f)-.6*f
H=np.maximum(H,np.where(f>0,-1,.6)).astype('<f4');H.tofile('out/height.bin')
def hy(x,z):
    u,v=(x+EXT)/GS,(z+EXT)/GS;i,j=int(u),int(v);a,b=u-i,v-j
    return H[j,i]+a*(H[j,i+1]-H[j,i])+b*(H[j+1,i]-H[j,i]) if a+b<=1 else H[j+1,i+1]+(1-a)*(H[j+1,i]-H[j+1,i+1])+(1-b)*(H[j,i+1]-H[j+1,i+1])
for o in out:
    x,y,w,d=o['rect'];o['y']=round(float(min(hy(a,b) for a in(x,x+w/2,x+w) for b in(y,y+d/2,y+d))),3)
sl=np.hypot(*np.gradient(H,GS))[inside];print('ground %.1f..%.1f, slope mean %.3f, 99%% %.2f, max %.2f'%(H[inside].min(),H[inside].max(),sl.mean(),np.percentile(sl,99),sl.max()))
lowp,top=float((H[inside]<16).mean()),float(H[inside].max())   # the mod's fixes count on ground well above 0 and below 90
if lowp>.25:print('WARNING: %d%% of the ground is lower than 16 m: raise BASE in config.py by about %d'%(lowp*100,math.ceil(20-np.percentile(H[inside],10))))
if top>85:print('WARNING: the highest ground is %.0f m, the mod handles up to about 85: lower BASE, or choose a less hilly area'%top)
# --- paint: R asphalt edge distance, G distance from the middle of main roads, B paths and drives, A water
S=PX/(2*EXT);T=lambda p:[((x+EXT)*S,(y+EXT)*S) for x,y in p];RNG=8.
def line_im(items):
    im=Image.new('L',(PX,PX),0);d=ImageDraw.Draw(im)
    for w,co in items:
        P=T(co);r=w*S/2;d.line(P,fill=255,width=max(1,round(w*S)),joint='curve')
        for x,y in P:d.ellipse((x-r,y-r,x+r,y+r),fill=255)
    return im
def sdf(im):
    m=np.array(im)>0;a=ndi.gaussian_filter((ndi.distance_transform_edt(m)-ndi.distance_transform_edt(~m)).astype('float32').clip(-30,30),1.3)/S
    return np.clip(a/RNG*127.5+127.5,0,255).astype('uint8')
ir=line_im([(w,list(q.coords)) for h,w,q,_,sv,_ in roads if sv!='driveway']);d=ImageDraw.Draw(ir)
for t,p in W:
    if t.get('amenity')=='parking' and len(p)>3:d.polygon(T(p),fill=255)
ic=line_im([(1/S,list(q.coords)) for h,w,q,_,sv,ow in roads if w>=8.5 and not ow and h in('primary','secondary','tertiary')])
ip=line_im([(1.8,list(q.coords)) for _,q in paths]+[(w,list(q.coords)) for h,w,q,_,sv,_ in roads if sv=='driveway'])
iw=line_im([({'river':7,'stream':3.4}.get(t['waterway'],1.6),p) for t,p in wat]);d=ImageDraw.Draw(iw)
for P in ponds:
    for q in(P.geoms if hasattr(P,'geoms') else [P]):d.polygon(T(q.exterior.coords),fill=255)
G=np.clip(ndi.gaussian_filter(ndi.distance_transform_edt(np.array(ic)==0).clip(0,30).astype('float32'),.8)/S/RNG*255,0,255).astype('uint8')
paint=np.dstack([sdf(ir),G,sdf(ip),sdf(iw)]);Image.fromarray(paint,'RGBA').save('out/paint.png',compress_level=6)
print('paint %.0fs'%(time.time()-t0))
# --- trees from canopy cover, woods and mapped single trees
tcc=samp('geo/tcc.tif',X,Z).clip(0,100)
woodP=[Polygon(p).buffer(0) for t,p in W if (t.get('natural')=='wood' or t.get('landuse')=='forest') and len(p)>3];wood=unary_union(woodP);import shapely;shapely.prepare(wood)
noP=unary_union([Polygon(p).buffer(0) for t,p in W if t.get('leisure') in('pitch','playground','swimming_pool','stadium') and len(p)>3])
rng=np.random.default_rng(7);cells=7.0;gx=np.arange(-HALF+5,HALF-5,cells);XX,ZZ=np.meshgrid(gx,gx);XX=(XX+rng.uniform(-2.9,2.9,XX.shape)).ravel();ZZ=(ZZ+rng.uniform(-2.9,2.9,ZZ.shape)).ravel()
dens=ndi.map_coordinates(tcc,[(ZZ+EXT)/GS,(XX+EXT)/GS],order=1)/100;iw_=contains_xy(wood,XX,ZZ);dens=np.where(iw_,np.maximum(dens,.8),dens*.75)
def at(a,x,z):return a[((z+EXT)*S).astype(int).clip(0,PX-1),((x+EXT)*S).astype(int).clip(0,PX-1)].astype(float)
enc=lambda m:m/RNG*127.5+127.5
ok=(at(paint[...,0],XX,ZZ)<enc(-1.8))&(at(paint[...,2],XX,ZZ)<enc(-.6))&(at(paint[...,3],XX,ZZ)<enc(-.4))&~contains_xy(noP,XX,ZZ)
io=Image.new('L',(PX,PX),0);d=ImageDraw.Draw(io)
for q in occ:
    b=q.buffer(2.8).bounds;d.rectangle((*T([b[:2]])[0],*T([b[2:]])[0]),fill=255)
ok&=at(np.array(io),XX,ZZ)==0;pick=ok&(rng.random(XX.shape)<np.where(iw_,dens*.5,dens*.42))
trees=[[round(float(x),1),round(float(z),1),round(float(rng.uniform(.8,1.2)),2),int(w)] for x,z,w in zip(XX[pick],ZZ[pick],iw_[pick])]
# --- points, starts
named=[r for r in roads if r[3] and r[0]!='motorway'];nt=STRtree([r[2] for r in named])
def onroad(x,z):
    r=named[nt.nearest(Point(x,z))];p=r[2].interpolate(r[2].project(Point(x,z)));return [round(p.x,1),round(p.y,1)],r[3].upper()
flags=[]
for L,p in zip('ABCDE',FLAGS):a,w=onroad(*p);flags.append(dict(letter=L,at=a,word=w))
spawns=[onroad(*p)[0] for p in SPAWNS]
F=[f['at'] for f in flags]+[[0,-7],[-300,0],[300,0]]
def score(p):
    q=(p['rect'][0]+p['rect'][2]/2,p['rect'][1]+p['rect'][3]/2);return min([math.dist(q,f) for f in F]+[math.dist(q,z)+120 for z in spawns])
out.sort(key=score);k=0
for p in out:
    if not p['block']:
        k+=1
        if k>350:p['far']=1
D_=dict(half=HALF,ext=EXT,step=GS,n=n,rotation_deg=-math.degrees(ang),roads=[dict(w=w,name=nm,h=h,kind=0,highway=False,pts=[[round(a,1),round(b,1)] for a,b in q.simplify(1.0).coords]) for h,w,q,nm,sv,_ in roads if sv not in('driveway',)],plots=out,trees=trees,flags=flags,spawns=spawns)
json.dump(D_,open('out/map.json','w'),separators=(',',':'))
print('roads',len(D_['roads']),'segments',sum(len(r['pts'])-1 for r in D_['roads']),'trees',len(trees),'in woods',sum(t[3] for t in trees));print(flags,spawns)
# --- preview
gy,gx_=np.gradient(H,GS);sh=np.clip(1+ (gx_+gy)*3,.55,1.4);hh=np.clip(H/H[inside].max(),0,1)
b=np.dstack([(85+90*hh)*sh,(110+70*hh)*sh,(60+50*hh)*sh]).clip(0,255).astype('uint8');im=Image.fromarray(b).resize((1600,1600),Image.BILINEAR);pr=np.dstack([np.array(Image.fromarray(paint[...,k]).resize((1600,1600))) for k in range(4)]);b=np.array(im)
b[pr[...,3]>127]=(60,120,200);b[pr[...,2]>127]=(170,165,150);b[pr[...,0]>127]=(62,62,68);im=Image.fromarray(b);d=ImageDraw.Draw(im);q_=1600/(2*EXT);Q=lambda x,z:((x+EXT)*q_,(z+EXT)*q_)
for x,z,k,w in trees:a,e=Q(x,z);d.ellipse((a-2,e-2,a+2,e+2),fill=(35,75,35))
for o in out:x,z,w,h=o['rect'];d.rectangle((*Q(x,z),*Q(x+w,z+h)),fill=(200,70,50) if o['block'] else (225,170,120),outline=(60,30,20))
d.rectangle((*Q(-HALF,-HALF),*Q(HALF,HALF)),outline=(255,255,255))
for f in flags:d.text(Q(*f['at']),f['letter'],fill=(255,255,0),font_size=44)
for p in spawns:a,e=Q(*p);d.ellipse((a-10,e-10,a+10,e+10),outline=(0,255,255),width=4)
im.save('out/preview.png');print('%.0fs'%(time.time()-t0))
```

## Appendix D. Dev Helper mod

`<GAME>\mods\defilade_dev_helper\mod.json`

```json
{
  "id": "defilade_dev_helper",
  "name": "Dev Helper (for Claude)",
  "short_name": "Dev Helper",
  "version": "1.0.0",
  "author": "",
  "description": "Separate from the map. Lets Claude test and fix mods in the running game: runs a cmd.gd script dropped into this folder once, then writes the answer to out.txt. Does nothing otherwise. Switch it off or delete the folder to remove it.",
  "priority": 900,
  "depends": [],
  "entry": "main.gd"
}
```

`<GAME>\mods\defilade_dev_helper\main.gd`

```gdscript
extends Node
# Dev Helper: runs cmd.gd from this folder once, writes the answer to out.txt.
# Idle unless that file appears. Never acts in online matches.
var _api = null
var _t := 0.0
var _busy := false

func _mod_init(api) -> void:
	_api = api
	process_mode = Node.PROCESS_MODE_ALWAYS
	# a script left over from an earlier session must not run by surprise
	var p: String = _api.resolve_path("cmd.gd")
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	_api.log_info("dev helper ready")

func _mod_unload() -> void:
	set_process(false)

func _process(dt: float) -> void:
	_t += dt
	if _t < 0.4 or _busy:
		return
	_t = 0.0
	var p: String = _api.resolve_path("cmd.gd")
	if not FileAccess.file_exists(p) or _api.is_online_mp():
		return
	_busy = true
	var src := FileAccess.get_file_as_string(p)
	DirAccess.remove_absolute(p)
	var g := GDScript.new()
	g.source_code = src
	var res := ""
	if g.reload() != OK:
		res = "COMPILE ERROR"
	else:
		var o = g.new()
		var r = await o.run(self, _api)
		res = r if r is String else JSON.stringify(r, " ")
	var f := FileAccess.open(_api.resolve_path("out.txt"), FileAccess.WRITE)
	f.store_string(res)
	f.close()
	_busy = false
```

## Appendix E. Test runners

**PowerShell**, saved as `run_in_game.ps1`. Change the default path of `$Helper` to your game folder.

```powershell
# run_in_game.ps1 : sends one .gd file to the Dev Helper mod and prints its answer.
# Usage:  .\run_in_game.ps1 .\probe.gd 60
param([Parameter(Mandatory)][string]$Script, [int]$Seconds = 60,
      [string]$Helper = 'C:\Program Files (x86)\Steam\steamapps\common\Defilade\mods\defilade_dev_helper')
$out = Join-Path $Helper 'out.txt'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }
Copy-Item -LiteralPath $Script -Destination (Join-Path $Helper 'cmd.tmp') -Force
Move-Item -LiteralPath (Join-Path $Helper 'cmd.tmp') -Destination (Join-Path $Helper 'cmd.gd') -Force   # renamed last, so the game never reads half a file
$end = (Get-Date).AddSeconds($Seconds)
while (-not (Test-Path -LiteralPath $out) -and (Get-Date) -lt $end) { Start-Sleep -Milliseconds 300 }
Start-Sleep -Milliseconds 300
if (Test-Path -LiteralPath $out) { Get-Content -LiteralPath $out -Raw } else { 'TIMEOUT: no answer. Is the game running, is the helper switched on in F9, and did an earlier script still have work to do?' }
```

Use it like this (the first part allows this one script to run):

```powershell
powershell -ExecutionPolicy Bypass -File .\run_in_game.ps1 .\probe.gd 60
```

**Git Bash**, saved as `g.sh`. This is what we used, with its time-out message repaired. Change `D`.

```bash
# g.sh file.gd [timeout]: run a step in the game through the test helper
D="/c/Program Files (x86)/Steam/steamapps/common/Defilade/mods/defilade_dev_helper"
rm -f "$D/out.txt"; cp "$1" "$D/cmd.tmp"; mv "$D/cmd.tmp" "$D/cmd.gd"
for i in $(seq 1 ${2:-60}); do [ -f "$D/out.txt" ] && break; sleep 1; done
sleep 0.3; if [ -f "$D/out.txt" ]; then head -c 60000 "$D/out.txt"; else echo TIMEOUT; fi
```

## Appendix F. The key mod code

For Path B, or to understand Path A. These parts are taken unchanged from the working `main.gd` (v0.4.1). They are **not a complete mod**: they also use variables and functions that are only in the full file, such as `_hills` (trenches), `_far` (zoomed-out view) and `_settle_node`. Remove those lines at first and add the features one by one.

### F1. Reading the map and starting the match

```gdscript
func _mod_init(api) -> void:
	_api = api
	var d = _api.load_json("map.json", {})
	if d is Dictionary:
		_def = d
	if not _def.has("plots"):
		_api.log_error("map.json could not be read")
		return
	_hn = int(_def["n"])
	_ext = float(_def["ext"])
	_step = float(_def["step"])
	_h = FileAccess.get_file_as_bytes(_api.resolve_path("height.bin")).to_float32_array()
	if _h.size() != _hn * _hn:
		_api.log_error("height.bin could not be read")
		return
	_api.register_setting("start_map", {"type": "action", "label": "Start Hometown Map (from the main menu)", "callback": _start_cb})
	_api.register_setting("with_roads", {"type": "bool", "label": "Real roads", "default": true})
	_api.register_setting("with_buildings", {"type": "bool", "label": "Real buildings", "default": true})
	_api.register_setting("with_trees", {"type": "bool", "label": "Real trees", "default": true})
	_api.register_hotkey("start_hometown", KEY_F7, "Start Hometown Map", _start)
	add_to_group(&"hometown_map")
	get_tree().node_added.connect(_on_node_added)
	_api.log_info("ready: %d roads, %d buildings. F7 at the main menu starts it." % [(_def["roads"] as Array).size(), (_def["plots"] as Array).size()])
	var late := Late.new()
	late.name = "HometownLate"
	late.home = self
	late.process_priority = 1000
	late.process_physics_priority = 1000
	add_child(late)

func _mod_unload() -> void:
	if _hills != null:
		_hills.end()
	if _far != null:
		_far.end()
	_tints_back()
	if get_tree() != null and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)

func _start() -> void:
	if _api.is_online_mp():
		_api.notify("Hometown Map is single-player only.", "warn", 5.0)
		return
	if _api.is_in_match():
		_api.notify("Leave the current match first, then press F7 at the main menu.", "warn", 5.0)
		return
	_launch()

func _launch() -> void:
	var game = _api.get_game()
	var mc = load("res://scripts/core/match_config.gd")
	var mp = load("res://scripts/ui/map_pick.gd")
	if game == null or mc == null or mp == null:
		_api.log_error("start: a game script is missing")
		return
	var cfg = mc.new()
	for kv in [["mode", RTS_MODE], ["faction", 0], ["faction_b", 1], ["size", 3], ["squad_size", 4], ["starting_supply", 500], ["rts_supply", 500], ["ticket_goal", 0], ["tickets", 500], ["rts_tickets", 500], ["rts_rules", 1], ["respawn_seconds", 0], ["tower_defense", false]]:
		if _api.has_prop(cfg, kv[0]):
			cfg.set(kv[0], kv[1])
	mp.configure(cfg, BASE_MAP, 0)
	_armed = true
	if game.has_method("_close_menu"):
		game.call("_close_menu")
	if game.has_method("_hide_demos"):
		game.call("_hide_demos")
	_api.log_info("starting the match")
	# since v0.1.275 net_build_match() only closes the menu when no net game is on
	if game.has_method("_start_match"):
		if game.has_method("_menus_away"):
			game.call("_menus_away")
		# what the menu's own PLAY does first: this is no longer the battle behind the menu (or there is
		# no FOB and no first section), and the interface is on (or there are no cards)
		if _api.has_prop(game, "_menu_backdrop"):
			game.set("_menu_backdrop", false)
		var hud = game.get("hud")
		if hud != null and _api.has_prop(hud, "ui_on"):
			hud.set("ui_on", true)
		await game.call("_start_match", cfg)
		_ready_pause_menu(game, cfg)
	else:
		game.call("net_build_match", cfg)

# A match not begun from the menu's buttons has no pause menu, and Escape will not make one.
# Made once and shut again, Escape opens and shuts it as in any other match.
func _ready_pause_menu(game, cfg) -> void:
	await get_tree().create_timer(2.0).timeout
	if not is_instance_valid(game) or game.get("cfg") != cfg or not _api.is_in_match():
		return
	if not _api.has_prop(game, "pause_menu") or game.get("pause_menu") != null or not game.has_method("_open_pause_menu"):
		return
	game.call("_open_pause_menu")
	var pm = game.get("pause_menu")
	if pm != null and pm.has_method("close"):
		pm.call("close")
		_api.log_info("pause menu ready")
```

### F2. Catching the arena

`_arena_sub` in F4 makes the script that is swapped in here.

```gdscript
	var sc = n.get_script()
	if not (sc is Script) or not str(sc.resource_path).ends_with("world/arena.gd"):
		return
	_armed = false
	_active = false
	_injected = false
	_raised = false
	_planted = false
	_ts = null
	_ter = null
	_report = {"phases": []}
	var sub = _arena_sub(sc)
	if sub == null:
		return
	if not _swap(n, sub):
		_api.log_error("the arena refused the map script")
		return
	n.set("hometown", self)
	_active = true
	_arena = n
```

### F3. Swapping scripts and generating overrides

```gdscript
func _swap(o: Object, scr: Script) -> bool:
	var saved := {}
	for p in o.get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			saved[str(p["name"])] = o.get(p["name"])
	o.set_script(scr)
	if o.get_script() != scr:
		return false
	for k in saved:
		o.set(k, saved[k])
	return true

func _info(scr, nm: String) -> Dictionary:
	var s = scr
	while s != null:
		for m in s.get_script_method_list():
			if str(m["name"]) == nm:
				return m
		s = s.get_base_script()
	return {}

func _type(info: Dictionary) -> String:
	var t := int(info.get("type", 0))
	if t == TYPE_NIL:
		return ""
	if t == TYPE_OBJECT:
		var c := str(info.get("class_name", ""))
		return "Object" if (c == "" or c.contains("/") or c.contains(".")) else c
	if t == TYPE_ARRAY:
		var hs := str(info.get("hint_string", ""))
		if int(info.get("hint", 0)) == PROPERTY_HINT_ARRAY_TYPE and hs != "" and not hs.contains("/") and not hs.contains(":"):
			return "Array[%s]" % hs
		return "Array"
	return type_string(t)

func _override(base, nm: String, before: String, after: String) -> String:
	var mi := _info(base, nm)
	if mi.is_empty() or (int(mi.get("flags", 0)) & METHOD_FLAG_STATIC) != 0:
		_api.log_warn("arena has no usable %s()" % nm)
		return ""
	var args: Array = mi.get("args", [])
	var defs: Array = mi.get("default_args", [])
	var ps: Array = []
	var ns: Array = []
	for i in range(args.size()):
		var an := str(args[i]["name"])
		var tt := _type(args[i])
		var p := an + ("" if tt == "" else ": " + tt)
		var di := i - (args.size() - defs.size())
		if di >= 0:
			p += " = " + var_to_str(defs[di])
		ps.append(p)
		ns.append(an)
	var ret: Dictionary = mi.get("return", {})
	var rt := _type(ret)
	var gives := rt != "" or (int(ret.get("usage", 0)) & PROPERTY_USAGE_NIL_IS_VARIANT) != 0
	var src := "func %s(%s)%s:\n" % [nm, ", ".join(ps), (" -> " + rt) if rt != "" else ("" if gives else " -> void")]
	src += before.replace("ARGS", ", ".join(ns))
	var sup := "await super.%s(%s)" % [nm, ", ".join(ns)]
	if gives:
		src += "\tvar __r = %s\n%s\treturn __r\n\n" % [sup, after]
	else:
		src += "\t%s\n%s\n" % [sup, after]
	return src

# a method with the game's own signature and a body of ours; names maps $0, $1... to its arguments
func _replace(base, nm: String, _o: Dictionary, body: String) -> String:
	var mi := _info(base, nm)
	if mi.is_empty():
		_api.log_warn("no %s() to replace" % nm)
		return ""
	var ps: Array = []
	var args: Array = mi.get("args", [])
	var defs: Array = mi.get("default_args", [])
	for i in range(args.size()):
		var tt := _type(args[i])
		var p := "a%d%s" % [i, "" if tt == "" else ": " + tt]
		var di := i - (args.size() - defs.size())
		if di >= 0:
			p += " = " + ("null" if defs[di] is Object else var_to_str(defs[di]).replace("inf", "INF"))
		ps.append(p)
	var rt := _type(mi.get("return", {}))
	var gives: bool = rt != "" or (int((mi["return"] as Dictionary).get("usage", 0)) & PROPERTY_USAGE_NIL_IS_VARIANT) != 0
	return "func %s(%s)%s:\n\t%s\n\n" % [nm, ", ".join(ps), (" -> " + rt) if rt != "" else ("" if gives else " -> void"), body]

func _make_sub(path: String, src: String):
	if _subs.has(path):
		return _subs[path]
	var g := GDScript.new()
	g.source_code = src
	if g.reload() != OK:
		_api.log_error("our script for %s did not compile" % path)
		_api.save_json("last_source.json", {"src": src})
		return null
	_subs[path] = g
	return g
```

### F4. The height lookup, the ground answers, and the arena's own overrides

```gdscript
const GY := """
var hm := PackedFloat32Array()
var hn := 0
var hx := 0.0
var hs := 4.0
var hills = null
func gd(x: float, z: float) -> float:
	return gy(x, z) + (hills.drop(x, z) if hills != null and hills.any else 0.0)
func gy(x: float, z: float) -> float:
	var u := clampf((x + hx) / hs, 0.0, hn - 1.001)
	var v := clampf((z + hx) / hs, 0.0, hn - 1.001)
	var i := int(u)
	var j := int(v)
	var a := u - i
	var b := v - j
	var k := j * hn + i
	if a + b <= 1.0:
		return hm[k] + a * (hm[k + 1] - hm[k]) + b * (hm[k + hn] - hm[k])
	var d := hm[k + hn + 1]
	return d + (1.0 - a) * (hm[k + hn] - d) + (1.0 - b) * (hm[k + 1] - d)

"""

# the terraces' node: ours lays one sheet of ground in place of cliffs and ramps
func _terraces_sub():
	var p := "res://scripts/world/terraces.gd"
	var b = load(p)
	var src := 'extends "%s"\n\nvar hometown = null\n' % p + GY
	for r in [["build", "hometown.build_ground(a0, self)"], ["nav_blocks", "return []"], ["_make_nav_blocks", "return []"], ["bind_stone", "pass"], ["summary", 'return "a real hillside"']]:
		src += _replace(b, r[0], {}, r[1])
	return _make_sub(p, src)

# men, hulls, shells and the camera all ask one shared set for the ground; it is off until told
func _ground_on(ts) -> void:
	var b = load("res://scripts/world/terraces.gd")
	b.set("cur", ts)
	b.set("on", true)

func _ground_off() -> void:
	_active = false
	if _hills != null:
		_hills.end()
		_hills = null
	_pivot_down()
	var b = load("res://scripts/world/terraces.gd")
	if _ts != null and b.get("cur") == _ts:
		b.set("on", false)
		b.set("cur", null)

# the set they ask: smooth ground, no cliffs, no ramps, open everywhere
func _set_sub():
	var p := "res://scripts/world/terrace_set.gd"
	var b = load(p)
	# asked which terrace a place is on, we answer with one whose top is the hill itself
	var src := 'extends "%s"\n' % p + GY + """
class Lie extends "%s".Terrace:
	var h := 0.0
	func top_y() -> float:
		return h
	func base_y() -> float:
		return h
func lie(at: Vector2):
	if hills != null and hills.through():
		return null
	# the corners of a site must all be told the same hill, or the game finds a cliff between them;
	# its height is that of the place last asked for. Other threads get one of their own each time.
	if OS.get_thread_caller_id() == _main_id:
		_one.h = gy(at.x, at.y)
		return _one
	var l := Lie.new()
	l.h = gy(at.x, at.y)
	return l
var _one := Lie.new()
var _main_id := OS.get_main_thread_id()

""" % p
	for r in [["terrace_at", "return lie(a0)"], ["y_at", "return gd(a0.x, a0.y)"], ["level_at", "return 0"], ["rock_near", "return false"], ["clear_at", "return true"], ["top_clear", "return true"],
			["top_roomy", "return true"], ["reachable", "return true"], ["wide_way", "return true"], ["ramp_near", "return false"], ["byte_at", "return 0"], ["_byte", "return 0"], ["nearest_clear", "return a0"],
			["storey_waypoints", "return PackedVector2Array()"], ["face_runs", "return []"]]:
		src += _replace(b, r[0], {}, r[1])
	return _make_sub(p, src)

func _give_heights(o) -> void:
	o.hm = _h
	o.hn = _hn
	o.hx = _ext
	o.hs = _step

func _arena_sub(base):
	if _sub != null and _sub_base == base:
		return _sub
	var src := 'extends "%s"\n\nvar hometown = null\n\n' % base.resource_path
	var bi := _info(base, "build")
	var half_name := ""
	if (bi.get("args", []) as Array).size() > 9:
		half_name = str(bi["args"][1]["name"])
		var town_name := str(bi["args"][9]["name"])
		var fc_name := str(bi["args"][3]["name"])
		src += _override(base, "build", "\tif hometown != null:\n\t\t%s = hometown.half()\n\t\t%s = minf(float(%s), hometown.half())\n\t\t%s = hometown.flag_count()\n" % [half_name, town_name, town_name, fc_name], "\tif hometown != null:\n\t\thometown.built(self)\n")
	src += _override(base, "_bt", "\tif hometown != null:\n\t\thometown.phase(self, [ARGS])\n", "")
	src += _replace(base, "_adopt_terraces", {}, "pass")
	src += _override(base, "_place_spawns", "", "\tif hometown != null:\n\t\thometown.spawns(self)\n")
	var g := GDScript.new()
	g.source_code = src
	if g.reload() != OK:
		_api.log_error("the arena script did not compile")
		_api.save_json("last_source.json", {"src": src})
		return null
	_sub = g
	_sub_base = base
	return g
```

### F5. Laying the ground

```gdscript
func _put_ground(a, fm) -> String:
	var sc = _set_sub()
	var tc = _terraces_sub()
	if sc == null or tc == null:
		return "hills: no script"
	var ts = sc.new()
	_give_heights(ts)
	ts.build_raster(float(a.get("half")))
	fm.set("terraces", ts)
	_ts = ts
	ts.hills = _hills
	var tn = tc.new()
	_give_heights(tn)
	tn.hometown = self
	tn.name = "Terraces"
	(a as Node).add_child(tn)
	a.set("terraces", tn)
	tn.adopt(ts, float(a.get("half")))
	_ground_on(ts)
	tn.build(a)
	_ter = tn
	return "hills %d m a side" % int(_ext * 2.0)

func build_ground(a, tn) -> void:
	var body := StaticBody3D.new()
	body.name = "Rock"
	var fb = (a as Node).get_node_or_null("FloorBody")
	if fb is CollisionObject3D:
		body.collision_layer = fb.collision_layer
		body.collision_mask = fb.collision_mask
	tn.add_child(body)
	tn.body = body
	var mat = a.call("ground_material") if a.has_method("ground_material") else null
	var over := _paint_material()
	_over = over
	_report["ground_mat"] = str(mat)
	var q := 31
	var n := _hn
	var tiles := 0
	for tj in range(0, n - 1, q):
		for ti in range(0, n - 1, q):
			var w := mini(q, n - 1 - ti) + 1
			var hgt := mini(q, n - 1 - tj) + 1
			var v := PackedVector3Array()
			var nm := PackedVector3Array()
			var uv := PackedVector2Array()
			v.resize(w * hgt)
			nm.resize(w * hgt)
			uv.resize(w * hgt)
			var k := 0
			for j in range(tj, tj + hgt):
				for i in range(ti, ti + w):
					var c := j * n + i
					var x := -_ext + i * _step
					var z := -_ext + j * _step
					v[k] = Vector3(x, _h[c], z)
					nm[k] = Vector3(_h[c - (1 if i > 0 else 0)] - _h[c + (1 if i < n - 1 else 0)], 2.0 * _step, _h[c - (n if j > 0 else 0)] - _h[c + (n if j < n - 1 else 0)]).normalized()
					uv[k] = Vector2(x, z)
					k += 1
			var ix := PackedInt32Array()
			for j in range(hgt - 1):
				for i in range(w - 1):
					var c := j * w + i
					ix.append_array(PackedInt32Array([c, c + 1, c + w, c + 1, c + w + 1, c + w]))
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = nm
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_INDEX] = ix
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mi := MeshInstance3D.new()
			mi.name = "Top%d" % tiles
			mi.mesh = m
			if mat is Material:
				mi.material_override = mat
			mi.material_overlay = over
			tn.add_child(mi)
			var cs := CollisionShape3D.new()
			cs.shape = m.create_trimesh_shape()
			body.add_child(cs)
			if _hills != null:
				_hills.top(tiles, mi, cs, ti, tj, w, hgt)
			tiles += 1
	_report["tiles"] = tiles

func _dress_ground(a) -> void:
	var mat = a.call("ground_material")
	_report["ground_mat"] = str(mat)
	if not (mat is Material):
		return
	for c in _ter.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("Top"):
			c.material_override = mat

func _paint_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = FileAccess.get_file_as_string(_api.resolve_path("paint.gdshader"))
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = -20
	var im := Image.load_from_file(_api.resolve_path("paint.png"))
	im.generate_mipmaps()
	m.set_shader_parameter("paint", ImageTexture.create_from_image(im))
	m.set_shader_parameter("ext", _ext)
	return m
```

### F6. Raising the buildings

```gdscript
func _breathe() -> void:
	var now := Time.get_ticks_msec()
	if now - _breath > 200:
		_breath = now
		DisplayServer.force_process_and_drop_events()

func _raise(a) -> void:
	if not bool(_api.get_setting("with_buildings", true)):
		return
	if not a.has_method("spawn_building"):
		_api.log_error("no house builder in the arena")
		return
	var n0 := _count(a, "buildings")
	_plaster.clear()
	var t0 := Time.get_ticks_msec()
	var i := 0
	var blocks := 0
	var fused := 0
	var far: Array = []
	var temps: Array = []
	for d in _def["plots"]:
		_breathe()
		_mark_floor(d)
		if int(d.get("far", 0)) == 1:
			far.append(d)
			continue
		var r: Array = d["rect"]
		var sz := Vector2(float(r[2]), float(r[3]))
		var c := Vector2(float(r[0]), float(r[1])) + sz * 0.5
		var fr := -1
		if a.has_method("front_face"):
			var f = a.call("front_face", _v2(d["front"]))
			if f is int:
				fr = f
		# the game raises houses on flat land, then lifts what it raised
		var mark = a.call("lift_mark")
		var kids := (a as Node).get_child_count()
		var also: Array = []
		var bx0 := (a.get("boxes") as Array).size()
		if int(d["block"]) == 1:
			blocks += 1
			var bk = a.call("raise_block", Rect2(c - sz * 0.5, sz), int(d["storeys"]), 4100 + i * 37, true, 0.0, false)
			if bk is Node3D:
				also.append(bk)
		else:
			a.call("spawn_building", Vector3(c.x, 0.0, c.y), sz, 4100 + i * 37, fr, int(d["storeys"]), false)
		a.call("lift_since", mark, float(d["y"]), also)
		if int(d["block"]) == 0 and int(d.get("big", 0)) == 0 and temps.size() < 40 and i % 5 == 0:
			temps.append(_copy_house(a, kids, c, float(d["y"]), sz))
		_share_plaster(a, kids)
		if int(d["block"]) == 1 and blocks > WHOLE_BLOCKS:
			fused += _fuse(a, bx0)
		if _far != null:
			var mine: Array = []
			for q in range(kids, (a as Node).get_child_count()):
				mine.append((a as Node).get_child(q))
			_far.lot(d, mine, bx0, (a.get("boxes") as Array).size())
		i += 1
	_raise_stores(a)
	var nf := _raise_far(a, far, temps)
	_report["fused"] = fused
	_report["far"] = "%d of %d far houses from %d models" % [nf, far.size(), temps.size()]
	_report["buildings"] = "%d asked, arena went from %d to %d in %d ms, %d plasters" % [i, n0, _count(a, "buildings"), Time.get_ticks_msec() - t0, _plaster.size()]
	_api.log_info("buildings: " + str(_report["buildings"]))
```

### F7. Lifting what the game left at height 0

```gdscript
const BURIED := 3.0

func _mark_floor(d) -> void:
	var r: Array = d["rect"]
	for j in range(floori(float(r[1]) / 4.0), floori((float(r[1]) + float(r[3])) / 4.0) + 1):
		for i in range(floori(float(r[0]) / 4.0), floori((float(r[0]) + float(r[2])) / 4.0) + 1):
			_floor_y[Vector2i(i, j)] = float(d["y"])

func _rise(p: Vector3) -> float:
	if absf(p.x) > half() or absf(p.z) > half():
		return 0.0
	var g: float = _ts.gy(p.x, p.z)
	if g - p.y < BURIED or p.y > 20.0:
		return 0.0
	return float(_floor_y.get(Vector2i(floori(p.x / 4.0), floori(p.z / 4.0)), g))

func settle(a) -> Dictionary:
	_tally = {}
	var done := {}
	_settle_boxes(a, done)
	for c in (a as Node).get_children():
		if c is Node3D and c != _ter and not (str(c.name) in NOT_SETTLED):
			_settle_node(c, done, 0)
	if not _trees_seen:
		_trees_seen = true
		var tp = (a as Node).get_node_or_null("TerrainProps")
		if tp != null:
			for c in tp.get_children():
				if c is MultiMeshInstance3D and str(c.name).begins_with("a_"):
					_settle_node(c, done, 0)
				elif str(c.name).begins_with("Trunks_"):
					for k in c.get_children():
						if k is CollisionShape3D:
							var dy := _rise(k.global_position)
							if dy != 0.0:
								k.global_position.y += dy
								_tell("trunk")
	return _tally.duplicate()

func _settle_node(n: Node3D, done: Dictionary, depth: int) -> void:
	if done.has(n):
		return
	var at := n.global_position
	if absf(at.x) + absf(at.z) > 0.05:
		var dy := _rise(at)
		if dy != 0.0:
			n.global_position.y += dy
			_tell("node " + n.get_class())
		return
	if n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.transform_format == MultiMesh.TRANSFORM_3D:
		var mm: MultiMesh = n.multimesh
		var hit := 0
		for i in range(mm.instance_count):
			var t := mm.get_instance_transform(i)
			var dy := _rise(n.global_transform * t.origin)
			if dy != 0.0:
				t.origin.y += dy
				mm.set_instance_transform(i, t)
				hit += 1
		if hit > 0:
			_tally["instances"] = int(_tally.get("instances", 0)) + hit
			if mm.custom_aabb.has_volume():
				mm.custom_aabb = mm.custom_aabb.expand(Vector3(mm.custom_aabb.position.x, 90.0, mm.custom_aabb.position.z))
			if n.custom_aabb.has_volume():
				n.custom_aabb = n.custom_aabb.expand(Vector3(n.custom_aabb.position.x, 90.0, n.custom_aabb.position.z))
	elif n is MeshInstance3D and n.mesh != null:
		var bb: AABB = n.global_transform * n.get_aabb()
		var dy := _rise(bb.get_center())
		if dy != 0.0:
			if maxf(bb.size.x, bb.size.z) < 60.0:
				n.global_position.y += dy
				_tell("mesh")
				return
			if _hills != null and str(n.name).begins_with("Foot_"):
				n.mesh = _hills._raise_mesh(n.mesh)
				_tell("foot")
				return
			_tell("too wide")
	if depth < 4:
		for c in n.get_children():
			if c is Node3D:
				_settle_node(c, done, depth + 1)
```

### F8. Mouse clicks on hills

```gdscript
func click_ground(p: Vector3, d: Vector3) -> Vector3:
	if not _active or _ts == null or d.y > -0.02 or not p.is_finite() or looks_below():
		return p
	var o := p + d * ((90.0 - p.y) / d.y)
	var t := 0.0
	var end := 100.0 / -d.y
	while t < end:
		var q := o + d * t
		var gap: float = q.y - _ts.gy(q.x, q.z)
		if gap <= 0.0:
			var lo := t - 2.0
			var hi := t
			for k in range(12):
				var m := (lo + hi) * 0.5
				var w := o + d * m
				if w.y > _ts.gy(w.x, w.z):
					lo = m
				else:
					hi = m
			var r := o + d * hi
			return Vector3(r.x, _ts.gy(r.x, r.z), r.z)
		t += 2.0
	return p
```

This has to be called from the game's command layer. Its function `_ground_under_mouse` is overridden to pass its answer through `click_ground`.

### F9. The flat-land conversion (from `trench_hills.gd`)

```gdscript
func gy(x: float, z: float) -> float:
	return home._ts.gy(x, z)

func _is_way(v: Vector3) -> bool:
	return v.length_squared() < 1.1

const DEEP := -2.2
func deep(y: float) -> bool:
	return y < DEEP and y > -6.0

func flat(v: Vector3) -> Vector3:
	return v if not v.is_finite() or _is_way(v) or deep(v.y) else Vector3(v.x, v.y - gy(v.x, v.z), v.z)

func up(v):
	if v is Vector3:
		return v if not v.is_finite() or _is_way(v) or deep(v.y) or v.y > gy(v.x, v.z) - 3.0 and gy(v.x, v.z) > 6.0 else Vector3(v.x, v.y + gy(v.x, v.z), v.z)
	if v is PackedVector3Array:
		for i in range(v.size()):
			v[i] = up(v[i])
		return v
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = up(v[k]) if v[k] is Vector3 or v[k] is PackedVector3Array else v[k]
		return d
	return v

func down(at: Vector3) -> bool:
	return at.y - gy(at.x, at.z) < -0.5 and not deep(at.y)

# the game thinks for some of its men on other threads: each has its own count
var _mx := Mutex.new()
var _deep := {}
func through() -> bool:
	if home == null:
		return true
	var id := OS.get_thread_caller_id()
	if id == _main:
		return raw > 0
	_mx.lock()
	var d: int = _deep.get(id, 0)
	_mx.unlock()
	return d > 0

func go_in(nm := "") -> void:
	var id := OS.get_thread_caller_id()
	if id == _main:
		raw += 1
		return
	_mx.lock()
	_deep[id] = int(_deep.get(id, 0)) + 1
	if nm != "":
		note[nm] = int(note.get(nm, 0)) + 1
	_mx.unlock()

func go_out() -> void:
	var id := OS.get_thread_caller_id()
	if id == _main:
		raw -= 1
		return
	_mx.lock()
	_deep[id] = int(_deep.get(id, 1)) - 1
	_mx.unlock()
```

## Appendix G. `paint.gdshader`

```glsl
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D paint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float ext = 1240.0;
varying vec3 wp;
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float ns(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec4 t = texture(paint, wp.xz / (2.0 * ext) + 0.5);
	float px = max(length(fwidth(wp.xz)), 0.05);
	float n = ns(wp.xz * 0.35) * 0.6 + ns(wp.xz * 2.3) * 0.4;
	float road = (t.r - 0.5) * 16.0 + (n - 0.5) * 0.5;
	float path = (t.b - 0.5) * 16.0 + (n - 0.5) * 0.3;
	float wat = (t.a - 0.5) * 16.0 + (n - 0.5) * 0.8;
	float ar = smoothstep(-px, px, road);
	float ap = smoothstep(-px, px, path) * 0.85;
	float aw = smoothstep(-0.8, 0.3, wat);
	float grain = ns(wp.xz * 9.0);
	vec3 asph = mix(vec3(0.030, 0.031, 0.034), vec3(0.055, 0.054, 0.052), n) * (0.85 + 0.3 * grain);
	float mid = t.g * 8.0;
	float line = 1.0 - smoothstep(0.07, 0.07 + px, abs(mid - 0.2));
	asph = mix(asph, vec3(0.42, 0.30, 0.05), line * step(mid, 1.5) * step(px, 0.6) * 0.8);
	float kerb = smoothstep(0.35, 0.2, abs(road - 0.15)) * step(px, 0.8);
	asph = mix(asph, vec3(0.13, 0.125, 0.115), kerb * 0.5);
	vec3 conc = vec3(0.13, 0.123, 0.105) * (0.8 + 0.3 * n);
	vec3 c = conc; float al = ap;
	c = mix(c, vec3(0.05, 0.075, 0.07), aw); al = max(al, aw);
	c = mix(c, asph, ar); al = max(al, ar);
	ALBEDO = c;
	ALPHA = al;
	float w = aw * (1.0 - ar);
	ROUGHNESS = mix(1.0, 0.12, w);
	SPECULAR = mix(0.08, 0.5, w);
}
```

## Appendix H. `mod.json` for the map

```json
{
  "id": "hometown_map",
  "name": "Hometown Map (real terrain)",
  "short_name": "Hometown Map",
  "version": "0.1.0",
  "author": "",
  "description": "Custom 2.2 km RTS map built from real elevation, street, building and tree-cover data. Map data © OpenStreetMap contributors (ODbL); elevation USGS 3DEP; tree canopy USFS/MRLC NLCD. Press F7 at the main menu to start it.",
  "priority": 160,
  "depends": [],
  "entry": "main.gd"
}
```

## Appendix I. Small test scripts

Save each as a `.gd` file and send it with the runner. They only read, except script 3, which moves the camera and hides the interface for a moment. They are tidied versions of the ones we used. They pass Godot's syntax check, but these exact versions have not been run in the game.

**1. Is the helper working?**

```gdscript
extends RefCounted
func run(helper, api):
	return {
		"engine": Engine.get_version_info()["string"],
		"in a match": api.is_in_match(),
		"mods": api.get_se().mods.keys(),
	}
```

**2. Where are the two headquarters?** Run it in a match. Put the first and last number of each into `HQ`.

```gdscript
extends RefCounted
func run(helper, api):
	var out := []
	for n in helper.get_tree().root.find_children("HescoFob*", "", true, false):
		if n is Node3D:
			out.append([str(n.name), snappedf(n.global_position.x, 0.1), snappedf(n.global_position.y, 0.1), snappedf(n.global_position.z, 0.1)])
	var net = api.get_game().get_node_or_null("Supply")
	if net != null and net.get("fobs") is Array:
		for f in net.get("fobs"):
			if is_instance_valid(f) and f is Node3D:
				out.append(["fobs list", snappedf(f.global_position.x, 0.1), snappedf(f.global_position.y, 0.1), snappedf(f.global_position.z, 0.1)])
	return out
```

**3. Take a picture.** It is saved as `shot.jpg` in the helper's folder. Change the zoom and position.

```gdscript
extends RefCounted
func run(helper, api):
	var t = helper.get_tree()
	var g = api.get_game()
	var menu = api.get_se().get("_mod_menu")
	if menu != null:
		menu.set_menu_open(false)
	var hidden := []
	for l in t.root.find_children("*", "CanvasLayer", true, false):
		if l.visible:
			l.visible = false
			hidden.append(l)
	g._zoom_to = 170.0          # metres of ground from top to bottom of the screen
	var pivot = g.get_node("CamPivot")
	for i in 4:
		pivot.position.x = 0.0
		pivot.position.z = 0.0
		await t.create_timer(0.8).timeout
	t.root.get_texture().get_image().save_jpg(api.resolve_path("shot.jpg"), 0.9)
	for l in hidden:
		if is_instance_valid(l):
			l.visible = true
	return "saved"
```

**4. How heavy is the picture, and how many physics bodies are there?** The body count is an estimate from the arena's list of boxes. The original had about 40,700.

```gdscript
extends RefCounted
func run(helper, api):
	var t = helper.get_tree()
	var vp = t.root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	await t.create_timer(0.5).timeout
	var c := 0.0
	var gpu := 0.0
	for i in 20:
		await t.process_frame
		c += RenderingServer.viewport_get_measured_render_time_cpu(vp) / 20.0
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp) / 20.0
	var arena = api.get_game().arena
	var bodies := 0
	for b in arena.boxes:
		if b.get("body") != null:
			bodies += 1
	return {"cpu ms": snappedf(c, 0.01), "gpu ms": snappedf(gpu, 0.01), "bodies in boxes": bodies,
		"draw calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)}
```

---

*Map data © OpenStreetMap contributors (ODbL). Elevation: USGS 3DEP. Tree canopy: USFS / MRLC NLCD.*
