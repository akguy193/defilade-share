# DefiladeSE — Modder SDK Guide (v1.2.1 / API v3)

Build GDScript, data-patch, and resource-pack mods for **Defilade** without modifying `Defilade.exe`, unpacking `Defilade.pck`, or even needing Godot Editor.

---

## 1. Quick Start: Create a Mod in 2 Minutes

Create a folder inside `<DefiladeDir>\mods\my_first_mod\` (or `%APPDATA%\Godot\app_userdata\Defilade\mods\my_first_mod\`) with two files:

### `mod.json`
```json
{
  "id": "my_first_mod",
  "name": "My First Defilade Mod",
  "version": "1.0.0",
  "author": "YourName",
  "description": "Short summary shown inside the F9 Mod Menu.",
  "priority": 100,
  "depends": [],
  "entry": "main.gd",
  "packs": [],
  "patches": ""
}
```

### `main.gd`
```gdscript
extends Node

var _api = null

func _mod_init(api) -> void:
	_api = api
	_api.log_info("Hello from my_first_mod!")

	# Register an MCM slider that appears automatically in the F9 Mod Menu
	_api.register_setting("pitch", {
		"type": "float",
		"label": "Camera Pitch",
		"default": 35.3,
		"min": 20.0,
		"max": 75.0,
		"step": 0.5,
		"callback": func(v):
			var g = _api.get_game()
			if g: g.call("set_cam_pitch", float(v))
	})

	# Listen to match & unit spawn events
	_api.on("match_started", func(game):
		_api.log_info("Match started on team: %d" % _api.get_player_team())
	)

	_api.on("vehicle_spawned", func(veh):
		_api.log_info("New vehicle spawned: %s" % str(veh))
	)

func _mod_unload() -> void:
	# Clean up any global state or off-tree 3D model caches here!
	# Called automatically on Hot-Reload, mod disable, AND game quit (v1.2.1+).
	pass
```

Save the file, press **`F9`** in-game, and click **Reload Mods** — your changes compile and run live without restarting Defilade.

---

## 2. Manifest (`mod.json`) Reference

| Field | Required | Description |
| --- | :---: | --- |
| `id` | Yes | Unique snake_case identifier (matches folder name). |
| `name` | Yes | Display name in the F9 Mod Menu. |
| `version` | Yes | Semantic version string (e.g. `"1.0.0"`). |
| `author` | No | Mod author name. |
| `description` | No | Shown in the Mod Menu detail pane. |
| `priority` | No | Lower loads earlier (default `100`). |
| `depends` | No | Array of mod IDs that must load before this mod. |
| `entry` | No | Entry GDScript path relative to mod folder (default `"main.gd"`). Can be `""` for pack/data-only mods. |
| `packs` | No | Array of `.pck` or `.zip` files relative to mod folder mounted via `ProjectSettings.load_resource_pack()`. |
| `patches` | No | Optional JSON file path (e.g. `"patches.json"`) with `{ "game_properties": { ... } }` applied automatically on load & match start. |

---

## 3. `DefiladeAPI` Reference

Every mod's `_mod_init(api)` and `_mod_ready(api)` receives a scoped `api` instance:

### Game & Entity Accessors
- `api.get_game() -> Node` — Returns `/root/Main` (`res://scripts/core/game.gd`).
- `api.get_camera() -> Camera3D` — Active 3D camera.
- `api.is_in_match() -> bool` — Whether the player is currently in an active 3D match (Skirmish, RTS, Campaign battle, Operations, Survival, Sandbox).
- `api.is_online_mp() -> bool` — Returns `true` when connected to a real Online/LAN Multiplayer session (`NetSession`/`NetGame`/remote peers), and `false` in solo Skirmish, RTS, Campaign, Sandbox, and local `SoloSplit` loopback sessions.
- `api.is_solo_split_active() -> bool` — Returns `true` if Defilade Early Access's local `SoloSplit` loopback process (`127.0.0.1:24850..24873`) is currently active.
- `api.get_soldiers() -> Array` — Live array of soldier instances (`Main.soldiers`).
- `api.get_squads() -> Array` — Live array of squad instances (`Main.squads`).
- `api.get_vehicles() -> Array` — Live array of vehicle instances (`Main.vehicles`).
- `api.get_player_team() -> int` — Local player's team index.
- `api.get_team_faction(team: int) -> int` — Resolves the true faction (`0=West, 1=East, 2=Rebels`) for a match team slot via `game.faction_of(team)` / `game.factions` (remember: `team` is side slot 0/1, NOT the faction!).
- `api.get_game_prop(name, default)` / `api.set_game_prop(name, value)` — Safe property read/write on `Main`.

### Safe Reflection & Scene Queries
- `api.has_prop(obj, name) -> bool`
- `api.get_prop(obj, name, default)` / `api.set_prop(obj, name, value) -> bool`
- `api.scale_prop(obj, name, multiplier: float) -> bool` — Scales an `int` or `float` property safely.
- `api.find_nodes(name_pattern := "*", class_filter := "") -> Array`
- `api.find_nodes_by_script(path_fragment: String) -> Array`
- `api.add_overlay(node: Node)` — Attaches a child node (e.g. `CanvasLayer` HUD) managed & auto-freed on unload/hot-reload.

### Event Bus & Node Watchers
- `api.on(event_name: String, callback: Callable)`
- `api.emit(event_name: String, payload := null)`
- `api.watch_nodes(class_or_script_match: String, callback: Callable)` — Fires whenever a matching node enters `SceneTree`.

Built-in events:
- `match_started(game)` / `match_ended(game)`
- `soldier_spawned(soldier)` / `squad_spawned(squad)` / `vehicle_spawned(vehicle)`
- `node_added(node)` / `node_removed(node)`
- `tick(delta)`
- `setting_changed({ mod_id, key, value })`

### MCM (Mod Configuration Menu)
- `api.register_setting(key, spec) -> Variant` — Registers a persistent setting automatically rendered in `F9 -> Mods & Settings`.
  - Supported `type` values: `"bool"`, `"float"`, `"int"`, `"choice"` (`options: [...]`), `"string"`, `"action"` (button).
- `api.get_setting(key, default)` / `api.set_setting(key, value)`

### Centralized Mod Dock & Toast Notifications (v1.1.0+, API v2)
- `api.register_quick_button(action_id: String, label: String, hotkey_text: String, callback: Callable, order: int = 100)` — Adds a clean quick-action entry to the single shared collapsible Mod Dock drawer (automatically removed on unload/hot-reload). Recommended instead of creating separate top-left corner buttons!
- `api.unregister_quick_button(action_id: String)` — Removes a quick button dynamically.
- `api.notify(message: String, kind: String = "info", duration: float = 3.0)` (alias `api.show_toast(...)`) — Displays a click-through top-center toast (`kind`: `"info"`, `"success"`, `"warn"`, `"error"`).

### Hotkeys & External Assets
- `api.register_hotkey(action_id, keycode, description, callback)`
- `api.load_script(rel_path) -> GDScript` — Compiles additional `.gd` helper modules from your mod folder.
- `api.load_json(rel_path, default)` / `api.save_json(rel_path, data)`
- `api.load_texture(rel_path) -> Texture2D` (PNG/JPG/WEBP)
- `api.load_audio(rel_path) -> AudioStream` (OGG/WAV/MP3)
- `api.load_gltf(rel_or_abs_path) -> Node3D` (glTF/GLB — creates a fresh scene every call)
- `api.get_gltf_cached(rel_or_abs_path) -> Node3D` *(v1.2.0)* — Parses a GLB/glTF **once** per mod and returns the cached prototype (auto-freed on unload; prevents per-unit stutter/OOM!).
- `api.get_texture_cached(rel_or_abs_path) -> Texture2D` *(v1.2.0)* — Loads and caches PNG/JPG/WEBP textures once per mod.
- `api.mount_pack(rel_path, replace_files := true) -> bool` — Mounts a `.pck`/`.zip` resource pack and automatically reloads Defilade's `Language` table if `res://Assets/lang/zh_CN.json` was overridden *(v1.2.1)*.
- `api.get_game_language() -> String` *(v1.2.1)* — Returns Defilade's active language ID (e.g. `"en"`, `"zh_CN"`).
- `api.set_game_language(lang_id: String) -> bool` *(v1.2.1)* — Switches Defilade's active language table at runtime and broadcasts `NOTIFICATION_TRANSLATION_CHANGED`.
- `api.reload_game_language() -> bool` *(v1.2.1)* — Reloads Defilade's `res://scripts/ui/language.gd` dictionary (useful for `.pck` translation patches mounted after boot).
- `api.get_ui_language() -> String` *(v1.2.1)* — Returns DefiladeSE Mod Menu's active UI language code (`"en"`, `"zh"`, `"ko"`, `"tr"`).
- `api.dump_game_api(filename) -> String` — Exports live SceneTree properties/methods/signals to `mods/DefiladeSE/dumps/`.

### Safe Unit, Uniform/Camo & Weapon Modding Toolkit (v1.2.0+, API v3)
All helpers below are **non-destructive** (vanilla `Skeleton3D`, `Body`, `Rifle`, `RPG`, shared materials, and shared `SoldierClass` archetypes are never freed or mutated in place) and **100% auto-reverted** on `restore_soldier()`, `restore_all_unit_modifications()`, `match_ended`, and `Reload Mods` / mod disable:

- **Inspection:**
  - `api.get_soldier_info(soldier) -> Dictionary` — Safe read-only snapshot `{ valid, id, team, faction, class_kind, class_name, hp, is_dead, squad_id, skeleton, rifle_node, rpg_node, body_meshes }`.
  - `api.find_soldier_skeleton(soldier) -> Skeleton3D`
  - `api.find_soldier_weapon_node(soldier, slot := "primary") -> Node3D` (`"primary"`, `"launcher"`, or `"sidearm"`).
  - `api.get_weapon_class_props(soldier_or_kind) -> Dictionary` — Inspects all live `SoldierClass` property names & current values (great for discovering valid gun/ballistic fields before calling `customize_soldier_weapon`).
- **Uniform & Camo Variety:**
  - `api.set_uniform_camo(soldier, spec: Dictionary) -> int` — Applies non-destructive camo textures / tints / roughness / UV-scale overrides to a soldier's body & gear meshes (automatically excludes weapons & UI rings). Returns surfaces updated.
    - Supported `spec` keys: `"texture"` (`String` path or `Texture2D`), `"normal_texture"`, `"tint"` (`Color`, multiplies existing albedo), `"albedo_color"` (`Color`, replaces albedo), `"roughness"` (`float`), `"metallic"` (`float`), `"uv_scale"` (`float` / `Vector2` / `Vector3`), `"triplanar"` (`bool`), `"include_gear"` (`bool`, default `true`), `"surface_filter"` (`String` substring filter, e.g. `"helmet"` or `"body"`), `"force_standard"` (`bool`), `"material"` (`Material`).
  - `api.set_node_material(node: Node3D, spec: Dictionary) -> int` — Same crash-proof, tracked override helper for any vehicle, prop, weapon, or accessory `Node3D`.
- **Unit Model & Gear Variety (Multi-Rig Safe):**
  - `api.swap_soldier_model(soldier, glb_path: String, opts := {}) -> MeshInstance3D` — Hides vanilla body/gear safely and mounts a rigged humanoid GLB onto the live `Skeleton3D`, automatically rebinding its `Skin` to the live vanilla `Body.skin` across all 6 Defilade rigs (`mc_1`, `reb_1`, `ru_1`, `ru_ratnik`, `ru_naval`, `Swat.fbx`) with 0.00m foot-sole offset. Supports `opts`: `"scale"`, `"tint"`, `"texture"`, `"hide_gear"` (default `true`), `"cast_shadow"` (default `true`).
  - `api.attach_to_bone(soldier, bone_name: String, glb_path: String, opts := {}) -> BoneAttachment3D` — Attaches helmets, backpacks, pouches, gas masks, or insignia to any bone (`"Head"`, `"Chest"`, `"Spine"`, `"RightHand"`, etc.). Supports `opts`: `"tag"`, `"offset"` (`Vector3`), `"rotation_deg"` (`Vector3`), `"scale"`, `"tint"`, `"texture"`, `"cast_shadow"`.
- **Gun Visual & Ballistic/Stat Variety:**
  - `api.swap_soldier_weapon(soldier, glb_path: String, opts := {}) -> Node3D` — Hides vanilla weapon meshes (`visible = false`, never frees `_rifle` / `_rpg`) and mounts a cached weapon GLB onto `"primary"`, `"launcher"`, or `"sidearm"`. Supports `opts`: `"slot"`, `"scale"`, `"offset"`, `"rotation_deg"`, `"tint"`, `"texture"`, `"cast_shadow"` (default `false`). Also cleanly restores dropped weapons!
  - `api.customize_soldier_weapon(soldier, overrides: Dictionary, opts := {}) -> Object` — Safely clones `soldier.cls` via `SoldierClass.make(kind)` (preserving original properties & caching clones by signature so shared vanilla classes are never corrupted!), validates every override key via `has_prop`, and assigns the clone. Automatically skips gameplay stat changes during Online MP (`is_online_mp() == true`) while keeping pure visual tracer overrides active unless `opts["allow_mp"] = true`.
    - Verified live `SoldierClass` keys on Defilade `v0.1.261`: `damage`, `fire_interval`, `mag_size`, `mags`, `reload_time`, `spread`, `settle_time`, `settle_gain`, `burst_lo`, `burst_hi`, `suppression_weight`, `suppress_radius`, `sight_range`, `ideal_range`, `move_scale`, `tracer_color`, `tracer_every`, `tracer_len`, `tracer_width`, `tracer_burns`, `muzzle_scale` (call `api.get_weapon_class_props(soldier)` to inspect all 46 fields live).
- **Restore:**
  - `api.restore_soldier(soldier)` / `api.restore_all_unit_modifications()` — Reverts all changes cleanly at any time.

#### Quick Example: Unit, Camo & Gun Variety Mod (Zero Crashes)
```gdscript
extends Node
var _api = null

func _mod_init(api) -> void:
	_api = api
	_api.on("soldier_spawned", _on_soldier)

func _on_soldier(soldier) -> void:
	var info: Dictionary = _api.get_soldier_info(soldier)
	if not bool(info.get("valid", false)) or bool(info.get("is_dead", false)):
		return

	# 1. Uniform Camo Variety (pick per-soldier camo variant deterministically)
	if int(info["faction"]) == 0:
		var camos: Array = [
			{ "tint": Color(0.78, 0.86, 0.72), "roughness": 0.88 },
			{ "texture": "assets/multicam_arid.png", "uv_scale": 2.0, "roughness": 0.86 },
		]
		var pick: Dictionary = camos[absi(int(info["id"])) % camos.size()]
		_api.set_uniform_camo(soldier, pick)

	# 2. Custom Helmet / Gear Variety on Head bone
	if int(info["class_kind"]) == 0: # Rifleman
		_api.attach_to_bone(soldier, "Head", "assets/boonie_hat.glb", { "offset": Vector3(0.0, 0.05, 0.0) })

	# 3. Custom Gun Visual + Safe Cloned Ballistic/Tracer Overrides
	if int(info["class_kind"]) == 1: # LMG
		_api.swap_soldier_weapon(soldier, "assets/m240b.glb", { "slot": "primary", "scale": 0.92 })
		_api.customize_soldier_weapon(soldier, {
			"tracer_color": Color(1.0, 0.55, 0.15, 1.0),
			"tracer_every": 2,
		})
```

---

## 4. Discovering Live Defilade Internals

1. Launch Defilade and press **`F9`**.
2. Open **Live Inspector** to browse every node in `/root` (click **Main** to inspect `game.gd`'s 950+ live properties and 760+ methods), edit values live, and double-click any method to test it in the **Console** tab.
3. Click **Dump API** in the header bar to export a full JSON snapshot of the active scene (`mods/DefiladeSE/dumps/defilade_api_dump.json`), including in-match unit/vehicle/squad classes once a battle is running!

---

## 5. Important Notes & Crash Prevention for Modders
- Do **not** use `class_name` in dynamically loaded mod scripts (use `api.load_script("helper.gd")` instead).
- Avoid `:=` type inference on `Variant` returns (e.g. `var x = obj.get("foo")` or `var x: int = int(obj.get("foo"))`) and avoid typed-array constants (`const A := [...]` instead of `const A: Array[String] = [...]`) on Defilade's Godot 4.7.1 build.
- **Never `free()` / `queue_free()` vanilla `Skeleton3D`, `Body`, `_rifle`, `_rpg`, or call `set_script()` on live engine nodes** — use `api.swap_soldier_model()`, `api.swap_soldier_weapon()`, `api.set_uniform_camo()`, and `api.customize_soldier_weapon()` instead.
- Always revert global changes (`Engine.time_scale`, overrides) in `_mod_unload()` so **Reload Mods** stays clean (`UnitKit` modifications revert automatically!).
- Keep gameplay/balance mods to single-player skirmish or private co-op sessions where all players agree.
