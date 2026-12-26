extends Node
# Hometown Map: feeds a real-world plan to the game's own arena builder.
# The arena gets a small subclass just before it builds; the game then makes
# the ground, slopes, houses and cover itself. Only acts on matches begun with F7.

const BASE_MAP := 8          # Autumn: the 2.2 km map
const RTS_MODE := 4

var _api = null
var _def: Dictionary = {}
var _armed := false
var _active := false
var _injected := false
var _raised := false
var _planted := false
var _sub: GDScript = null
var _sub_base = null
var _ts = null
var _ter = null
var _subs := {}
var _h := PackedFloat32Array()
var _hn := 0
var _ext := 1240.0
var _step := 4.0
var _report: Dictionary = {}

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
	_api.register_setting("with_lawns", {"type": "bool", "label": "Real lawns", "default": true})
	_api.register_setting("with_street", {"type": "bool", "label": "Real street furniture", "default": true})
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
	_saving_back()
	_room_for_hills(false)
	if _hills != null:
		_hills.end()
	if _far != null:
		_far.end()
	_tints_back()
	_lawn_back()
	_street_down()
	if get_tree() != null and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)

func _start_cb(_v = null) -> void:
	_start()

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

# ------------------------------------------------------------------ the arena

func _on_node_added(n: Node) -> void:
	if not _armed:
		if not _active:
			return
		if _hills != null and n.get_script() is Script:
			var sp := str(n.get_script().resource_path)
			if sp == "res://scripts/world/trench_runs.gd":
				_report["runs taken"] = _hills.take_runs(n)
				return
			if n.name == &"Trench" and n.get_parent() == _api.get_game():
				_take_trench.call_deferred(n)
				return
		if _is_command(n):
			_command_due = n      # not before the match is on: see _process
			return
		if n is MultiMeshInstance3D and n.get_parent() == _arena and str(n.name).begins_with("FarBoxes"):
			if _far != null:
				_far.took(n)      # the game's own batches of what already stands right
			return
		if _settle_on and n is Node3D and n.get_parent() == _arena:
			_fresh.append([n, 0])
		elif _settle_on and n is Node3D and n.get_parent() == _api.get_game() and _is_loose(n):
			_lift_new.call_deferred(n)
		elif _settle_on and n is OmniLight3D and n.get_parent() == _api.get_game():
			_lift_light.call_deferred(n)      # the flash of a burst is lit a metre over nought
		if not _planted and n.get_script() is Script and str(n.get_script().resource_path).ends_with("world/terrain_props.gd"):
			_take_trees(n)
		return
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
	_playing = false
	_settle_on = false
	_settle_due = false
	_box_seen = 0
	_fresh.clear()
	_sweep_i = 0
	_swept.clear()
	_net_tried = 0
	_general_tried = 0
	_bursts_tried = 0
	_strikes_tried = 0
	_blocks_done.clear()
	_trees_seen = false
	_floor_y.clear()
	_tints_back()
	_one_tint(n)
	if _hills != null:
		_hills.end()
	var hs = GDScript.new()
	hs.source_code = FileAccess.get_file_as_string(_api.resolve_path("trench_hills.gd"))
	_hills = null
	if hs.reload() == OK:
		_hills = hs.new()
		_hills.begin(self)
	else:
		_api.log_error("trench_hills.gd did not compile")
	if _far != null:
		_far.end()
	_far = null
	if _flats != null:
		_flats.end()
	_flats = null
	var ap = GDScript.new()
	ap.source_code = FileAccess.get_file_as_string(_api.resolve_path("apartments.gd"))
	if ap.reload() == OK:
		_flats = ap.new()
		_flats.begin(self)
	else:
		_api.log_error("apartments.gd did not compile")
	var fs = GDScript.new()
	fs.source_code = FileAccess.get_file_as_string(_api.resolve_path("far_view.gd"))
	if fs.reload() == OK:
		_far = fs.new()
		_far.begin(self)
	else:
		_api.log_error("far_view.gd did not compile")
	_api.log_info("arena taken in hand")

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
	_lawn_back()
	_street_down()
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

# ------------------------------------------------------------------ called by the arena while it builds

func half() -> float:
	return float(_def["half"])

func flag_count() -> int:
	return (_def["flags"] as Array).size()

func phase(a, args: Array) -> void:
	var nm := str(args[0]) if args.size() > 0 else ""
	(_report["phases"] as Array).append(nm)
	if nm == "plan" and not _injected:
		_injected = true
		_inject(a)
	elif nm == "rocks" and _ter != null:
		_dress_ground(a)
	elif nm == "buildings" and _injected and not _raised:
		_raised = true
		_raise(a)

func spawns(a) -> void:
	if not _injected:
		return
	var cur = a.get("spawns")
	if not (cur is Array or cur is PackedVector3Array):
		return
	var out: Array = []
	for i in range(cur.size()):
		var v = cur[i]
		if i < (_def["spawns"] as Array).size():
			var p := _v2(_def["spawns"][i])
			v = Vector3(p.x, _y(p), p.y)
		out.append(v)
	if cur is Array:
		for i in range(out.size()):
			cur[i] = out[i]
	else:
		a.set("spawns", PackedVector3Array(out))
	_report["spawns"] = str(a.get("spawns"))

func built(a) -> void:
	_report["injected"] = _injected
	_ground_on(_ts)
	for s in _stores:
		s.join()
	_report["settled"] = settle(a)
	_settle_on = true
	_lawn_feet(a)
	_street_up(a)
	if _far != null:
		_far.ready_for(a)
		_far.lots(a)
		_report["far view"] = _far.note
	_report["after_build"] = _describe(a.get("plan"), 1)
	_save()
	_api.log_info("built: phases %s" % str(_report["phases"]))
	if not _injected:
		_api.notify("Hometown Map: the game never asked for a plan, see log.", "error", 8.0)

# ------------------------------------------------------------------ everything else the game sets out

# The game knows only flat land, so its bases, poles and wrecks are laid at height nought.
# Whatever stands far under our ground is raised to the ground (or house floor) above it.
const BURIED := 3.0
var _arena = null
var _settle_on := false
var _settle_due := false
var _settle_t := 0.0
var _box_seen := 0
var _floor_y := {}
var _tally := {}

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

func _tell(k: String) -> void:
	_tally[k] = int(_tally.get(k, 0)) + 1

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

func _settle_boxes(a, done: Dictionary) -> void:
	var bx: Array = a.get("boxes")
	for i in range(maxi(0, _box_seen - 200), bx.size()):
		var b: Dictionary = bx[i]
		if b.get("dead", false):
			continue
		var c: Vector3 = b["center"]
		var dy := _rise(c)
		if dy == 0.0:
			continue
		b["center"] = c + Vector3(0, dy, 0)
		_tell("box")
		for k in ["body", "mesh"]:
			var o = b.get(k)
			if o is Node3D and is_instance_valid(o) and not done.has(o):
				done[o] = true
				if o.global_position.y < c.y + 8.0:
					o.global_position.y += dy
	_box_seen = bx.size()

var _trees_seen := false

# Later on only what is new is looked at, twice, and a few of the old each frame. Going over the
# whole map each time something was added held the game up for half a second.
const SWEEP_US := 250
const NOT_SETTLED := ["HometownFar", "HometownFarBatches", "HometownSheets", "TerrainProps", "Deck", "Terraces2", "TrenchRuns", "FloorBody", "HometownStreet"]
var _fresh: Array = []
var _sweep_i := 0
var _swept := {}
var _sweeping := false
func settle_new(a) -> void:
	_tally = {}
	var done := {}
	_settle_boxes(a, done)
	var again: Array = []
	for f in _fresh:
		var c = f[0]
		if not is_instance_valid(c) or not c.is_inside_tree() or c.get_parent() != a or c == _ter or str(c.name) in NOT_SETTLED:
			continue
		_settle_node(c, done, 0)
		if f[1] < 3:
			again.append([c, f[1] + 1])
	_fresh = again
	if not _tally.is_empty():
		_report["settled_later"] = _tally.duplicate()

func _sweep(a: Node) -> void:
	var n := a.get_child_count()
	if n == 0:
		return
	_tally = {}
	var t0 := Time.get_ticks_usec()
	var i := 0
	while i < n and Time.get_ticks_usec() - t0 < SWEEP_US:
		i += 1
		_sweep_i = (_sweep_i + 1) % n
		var c = a.get_child(_sweep_i)
		if not (c is Node3D) or c == _ter:
			continue
		if c is MultiMeshInstance3D:
			var id: int = c.get_instance_id()
			var k: int = c.multimesh.instance_count if c.multimesh != null else 0
			if _swept.get(id) == k:
				continue
		if str(c.name) in NOT_SETTLED or str(c.name).begins_with("FarBoxes"):
			continue
		_sweeping = true      # the grass is hundreds of patches under one node: only what changed is read
		_settle_node(c, {}, 0)
		_sweeping = false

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
		if _sweeping and _swept.get(n.get_instance_id()) == mm.instance_count:
			return
		_swept[n.get_instance_id()] = mm.instance_count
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

# where the ray from a click meets the hills; the game looks no higher than its two storeys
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

# the outline of what is to be built is drawn in flat land: it is raised to our ground
const COMMAND := """
func _ht_home():
	return get_tree().get_first_node_in_group(&"hometown_map") if is_inside_tree() else null

func _refresh_ghost() -> void:
	super._refresh_ghost()
	var h = _ht_home()
	if h != null:
		h.raise_outline(self)

func _process(delta: float) -> void:
	super._process(delta)
	var h = _ht_home()
	if h != null:
		h.raise_marks(self)

"""

# Whether a thing may stand somewhere is judged by cliffs, plateaus and the ways up them, none of
# which we have. So the question is put, and the thing set down, as if in flat land; it is lifted
# to the hill the moment it stands. This goes over everything else, or others would ask first.
const ON_TOP := """
	var hills = null
	const STRUCTURES := [4, 5, 6, 7, 8, 20, 22, 25, 26, 28, 32, 37, 38, 39, 40, 41, 42, 43, 44, 45, 50, 53, 55, 58, 84, 85, 91]

	func ground_error(t: int, at: Vector3, side: int) -> String:
		if hills == null or hills.through() or not (t in STRUCTURES):
			return super.ground_error(t, at, side)
		hills.go_in()
		var r: String = super.ground_error(t, at, side)
		hills.go_out()
		return r

	func _place_at(c: Vector2i) -> bool:
		if hills == null or hills.through() or not (tool in STRUCTURES):
			return super._place_at(c)
		hills.go_in()
		var r: bool = super._place_at(c)
		hills.go_out()
		return r

	func _area_error(at: Vector3, pit_yaw: float = INF, bk_flip: int = -1) -> String:
		if hills == null or hills.through():
			return super._area_error(at, pit_yaw, bk_flip)
		hills.go_in()
		var r: String = super._area_error(at, pit_yaw, bk_flip)
		hills.go_out()
		return r

	func _commit_area() -> void:
		if hills == null or hills.through():
			super._commit_area()
			return
		hills.go_in()
		super._commit_area()
		hills.go_out()

	func _commit_nest() -> void:
		if hills == null or hills.through():
			super._commit_nest()
			return
		hills.go_in()
		super._commit_nest()
		hills.go_out()

	func _commit_outpost() -> void:
		if hills == null or hills.through():
			super._commit_outpost()
			return
		hills.go_in()
		super._commit_outpost()
		hills.go_out()

	func _lip_site_ok() -> bool:
		if hills == null or hills.through():
			return super._lip_site_ok()
		hills.go_in()
		var r: bool = super._lip_site_ok()
		hills.go_out()
		return r

	func _can_place(c: Vector2i) -> bool:
		if hills == null or hills.through() or not (tool in STRUCTURES):
			return super._can_place(c)
		hills.go_in()
		var r: bool = super._can_place(c)
		hills.go_out()
		return r
"""

# one more class at the foot of a script put together by another mod
var _topped := {}
func _top(whole: Script, body: String):
	if _topped.has(whole):
		return _topped[whole]
	var src := ""
	var nm := ""
	if whole.has_meta(&"ctd_owner_script"):
		var o = whole.get_meta(&"ctd_owner_script")
		src = str(o.source_code)
		var k = o.get_script_constant_map().find_key(whole)
		nm = str(k) if k != null else ""
	elif whole.source_code != "" and whole.get_base_script() != null:
		var lines := whole.source_code.replace("\r\n", "\n").split("\n")
		src = "extends RefCounted\n\nclass HtUnder extends \"%s\":\n" % whole.get_base_script().resource_path
		for l in lines:
			if not l.begins_with("extends "):
				src += ("\t" + l if l != "" else "") + "\n"
		nm = "HtUnder"
	if src == "" or nm == "":
		return null
	var g := GDScript.new()
	g.source_code = src + "\n\nclass HillsTop extends %s:\n" % nm + body
	if g.reload() != OK:
		_api.save_json("last_source.json", {"src": g.source_code})
		return null
	var out = g.get_script_constant_map().get("HillsTop")
	if out != null:
		for m in whole.get_meta_list():
			out.set_meta(m, whole.get_meta(m))
		out.set_meta(&"ht_owner", g)
	_topped[whole] = out
	return out

const NET_ASKS := ["placement_error", "can_place", "ctd_site_error", "ctd_helipad_ground", "build_facility", "build_fob", "outpost_error", "post_error", "stake_error", "build_outpost", "build_post"]
# The computer's general looks for ground to build on by the same rules, and on our hills found none
# at all: it never had a barracks or a factory, and its army never grew.
const GENERAL_ASKS := ["_facility_site", "_shed_site", "_ring_site", "_radar_site", "_docks_site"]
var _general_tried := 0
func _take_general(n) -> void:
	if _hills == null or n == null or _general_tried > 5 or n.has_meta(&"hometown_general"):
		return
	_general_tried += 1
	var sc = n.get_script()
	var src: String = _hills._wraps(sc, [], [], [], GENERAL_ASKS)
	var sub = null
	if str(sc.resource_path) != "":
		sub = _make_sub(str(sc.resource_path), 'extends "%s"\n' % sc.resource_path + src)
	else:
		var body := ""
		for l in src.split("\n"):
			body += ("\t" + l if l != "" else "") + "\n"
		sub = _top(sc, body)
	if sub != null and _swap(n, sub):
		n.hills = _hills
		n.set_meta(&"hometown_general", true)
		_api.log_info("the general builds on the hills")
	elif _general_tried == 5:
		_api.log_warn("the general keeps to flat land")

# A burst digs its hole only where the ground lies at nought: the game takes anything higher for a roof
# or a deck. On our hills no shell ever left a mark, so we dig for it, by the game's own measure. Its
# fragments are thrown for every burst that would have dug and for no other, so we listen there.
const BLAST_K: Array[float] = [1.15, 1.4, 1.7, 1.0, 1.9, 1.35, 2.35, 2.85]      # by explosion_fx.Kind
const BURST_TOP := 30.0
var _bursts_tried := 0
func _take_bursts(game) -> void:
	# roads and paths lie over the ground in a sheet of their own, new with each match: it has to
	# open where a hole is
	var field = _arena.get("craters")
	if field != null and _over != null and not field.get("_mats").has(_over):
		field.apply_to(_over)
	# the game keeps its effects from match to match, and with them what we made of them
	var n = game.get_node_or_null("FX/Shrapnel")
	if n != null and n.has_meta(&"hometown_bursts"):
		n.home = self
		return
	if n == null or _bursts_tried > 5:
		return
	_bursts_tried += 1
	var sc = n.get_script()
	var body := _replace(sc, "burst", {}, "super.burst(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11)\n\tif is_instance_valid(home):\n\t\thome.dig(a0, a1, a3, a4, a5)")
	var sub = _make_sub(str(sc.resource_path), 'extends "%s"\nvar home = null\n' % sc.resource_path + body.replace("Dictionary = null", "Dictionary = {}"))
	if sub == null or not _swap(n, sub):
		_api.log_warn("shells leave no craters: the fragments kept their own script")
		return
	n.home = self
	n.set_meta(&"hometown_bursts", true)
	_api.log_info("shells dig craters on the hills")

func dig(at: Vector3, deck: float, rel: float, kind: int, shock: bool) -> void:
	if not _active or _ts == null or not is_instance_valid(_arena) or kind < 0 or kind >= BLAST_K.size():
		return
	var y: float = _ts.gy(at.x, at.z)
	# at nought the game has dug already; well over the ground it is a roof, a bridge or a burst in the air
	if deck < 0.5 or deck > y + 1.0 or at.y > y + BURST_TOP or _in_water(at.x, at.z):
		return
	var r := 1.85 * pow(BLAST_K[kind] * rel, 1.6)
	if kind < 2 and not shock:
		r *= 0.5
	r = clampf(r, 0.5 if kind < 2 and not shock else 1.0, 4.5 if kind < 2 and not shock else 9.0)
	var field = _arena.get("craters")
	if field != null:
		field.stamp(Vector3(at.x, y, at.z), r, clampf((r - 1.6) / 3.6, 0.2, 1.0))

# What a bullet or a splinter throws up is told by its height alone: above a hand's breadth it is a
# roof, and stone dust flies. So a hit on the ground is dealt as if at nought, and set up on the hill.
const STRIKE := """
var home = null
var lift := 0.0
func _place(a0: Vector3, a1: Vector3, a2: Vector3, a3: float, a4: float, a5: bool) -> bool:
	if not is_instance_valid(home) or a1.y < 0.6 or a0.y < 0.3:
		return super._place(a0, a1, a2, a3, a4, a5)
	var up: float = home.on_ground(a0)
	if up <= 0.0:
		return super._place(a0, a1, a2, a3, a4, a5)
	var was: Array = Array(_cursor)
	if lumps != null:
		lumps.set(&"lift", up)
	var r: bool = super._place(Vector3(a0.x, 0.02, a0.z), a1, a2, a3, a4, a5)
	if lumps != null:
		lumps.set(&"lift", 0.0)
	if not r:
		return r
	for b in range(was.size()):
		if _cursor[b] == was[b]:
			continue
		for n in [_batches[b], _shadows[b]]:
			if n != null and n.multimesh != null and was[b] < n.multimesh.instance_count:
				var t: Transform3D = n.multimesh.get_instance_transform(was[b])
				if t.origin.y < up * 0.5:
					t.origin.y += up
					n.multimesh.set_instance_transform(was[b], t)
					if n == _batches[b]:
						_xf[b][was[b]] = t
		var top: Vector3 = _hi[b]
		_hi[b] = Vector3(top.x, maxf(top.y, up + 6.0), top.z)
	return r
"""
const LUMP := """
var lift := 0.0
func throw(a0: Vector3, a1: Vector3, a2: Vector3, a3: float, a4: int, a5: String, a6: String, a7: Color, a8: bool, a9: float, a10: float = 0.0) -> void:
	super.throw(Vector3(a0.x, a0.y + lift, a0.z), a1, a2, a3, a4, a5, a6, a7, a8, a9, a10)
"""
# how far the ground here is above nought, if this point lies on it; else nothing
func on_ground(at: Vector3) -> float:
	if not _active or _ts == null:
		return 0.0
	var y: float = _ts.gy(at.x, at.z)
	return at.y - 0.02 if y > 0.3 and absf(at.y - y) < 0.5 else 0.0

var _strikes_tried := 0
func _take_strikes(game) -> void:
	var n = game.get_node_or_null("FX/Strikes")
	if n != null and n.has_meta(&"hometown_strikes"):
		n.home = self
		return
	if n == null or _strikes_tried > 5:
		return
	_strikes_tried += 1
	var l = n.get("lumps")
	var ls = l.get_script() if l != null else null
	var lsub = _make_sub(str(ls.resource_path), 'extends "%s"\n' % ls.resource_path + LUMP) if ls != null else null
	var sc = n.get_script()
	var sub = _make_sub(str(sc.resource_path), 'extends "%s"\n' % sc.resource_path + STRIKE)
	if sub == null or lsub == null or not _swap(l, lsub) or not _swap(n, sub):
		_api.log_warn("hits on the ground throw stone dust: the strikes kept their own script")
		return
	n.home = self
	n.set_meta(&"hometown_strikes", true)
	_api.log_info("hits on the hills throw earth")

var _net_tried := 0
func _take_net(n) -> void:
	if _hills == null or _net_tried > 20 or n.has_meta(&"hometown_net"):
		return
	_net_tried += 1
	var sc = n.get_script()
	var body := ""
	for l in _hills._wraps(sc, [], [], [], NET_ASKS).split("\n"):
		body += ("\t" + l if l != "" else "") + "\n"
	var whole = null
	if str(sc.resource_path) != "":
		if _ctd() != null and _net_tried < 10:
			return      # it has still to put its own there
		var g := GDScript.new()
		g.source_code = "extends RefCounted\n\nclass HillsTop extends \"%s\":\n" % sc.resource_path + body
		if g.reload() == OK:
			whole = g.get_script_constant_map().get("HillsTop")
			_topped[sc] = whole
			whole.set_meta(&"ht_owner", g)
	else:
		whole = _top(sc, body)
	if whole != null and _swap(n, whole):
		n.hills = _hills
		n.set_meta(&"hometown_net", true)
		_api.log_info("supply builds on the hills")
	elif _net_tried == 20:
		_api.log_error("the supply net refused our script")

# A block of flats finds its floors and stairs by height over nought. It is asked in world heights,
# so what goes in is brought down to the foot of the block, and the way it gives is put back up.
const FLOORS := """
var ht_y := 0.0
func _dn(p: Vector3) -> Vector3:
	return Vector3(p.x, p.y - ht_y, p.z) if p.y > ht_y - 2.0 else p
func _up1(p: Vector3) -> Vector3:
	return Vector3(p.x, p.y + ht_y, p.z) if p.y < ht_y - 2.0 else p
func _ups(r: PackedVector3Array) -> PackedVector3Array:
	for i in range(r.size()):
		r[i] = _up1(r[i])
	return r
"""
# A block judges by height from nought too: which storey a man is on, and how near a shell burst.
# On our hills every shell was taken to pass forty metres over it, and nothing could hurt it.
const WALLS := """
var ht = null
func take_blast(at: Vector3, radius: float, power: float) -> Rect2:
	var r := _blast(_dn(at), radius, power)
	if ht != null and r.has_area():
		ht.block_hit(self)
	return r
# the storey looked into is cut off at a height from nought: above our ground that is all of it
func _cuts() -> void:
	for mi in _mesh:
		if mi == null or not is_instance_valid(mi):
			continue
		var m = mi.material_override
		if m is ShaderMaterial and not m.has_meta(&"hometown"):
			mi.material_override = ht.cut_at(m, ht_y)
func _apply_focus_to(s: int, k: int) -> void:
	super._apply_focus_to(s, k)
	if ht != null:
		_cuts()
func _commit_job() -> void:
	super._commit_job()
	if ht != null:
		_cuts()
func _draw(s: int, k: int) -> void:
	super._draw(s, k)
	if ht != null:
		_cuts()
func _blast(at: Vector3, radius: float, power: float) -> Rect2:
	var mod = Engine.get_meta(&"call_to_defilade") if Engine.has_meta(&"call_to_defilade") else null
	var arsenal = mod.get("arsenal") if is_instance_valid(mod) else null
	if arsenal == null:
		return super.take_blast(at, radius, power)
	var clamped: Array = arsenal.clamp_grid_blast(self, at, radius, power)
	if not bool(clamped[0]):
		return Rect2()
	return super.take_blast(at, float(clamped[1]), float(clamped[2]))

"""
var _cut_mats := {}
func cut_at(m: ShaderMaterial, y: float) -> ShaderMaterial:
	var k := [m, snappedf(y, 0.01)]
	if not _cut_mats.has(k):
		var d: ShaderMaterial = m.duplicate()
		d.set_shader_parameter("cut_y", float(m.get_shader_parameter("cut_y")) + y)
		d.set_meta(&"hometown", true)
		_cut_mats[k] = d
	return _cut_mats[k]

const PLAIN := """
var ht_plain := false
func _no_balconies(list):
	if ht_plain:
		for o in list:
			if int(o["hole"]) == 1:
				o["hole"] = 0
				o["lo"] = SILL
	return list

"""
func _layout_sub():
	var q := "res://scripts/world/panel_layout.gd"
	return _make_sub(q, 'extends "%s"\n' % q + FLOORS + PLAIN + _replace(load(q), "storey_of_y", {}, "return super.storey_of_y(a0 - ht_y if a0 > ht_y - 2.0 else a0)") + _replace(load(q), "openings", {}, "return _no_balconies(super.openings(a0, a1))"))

# A block without balconies: the game deals them itself in raise_block, so its layout is made and
# altered here first, and the block put down in the game's lists as raise_block would.
func _raise_plain(a, r: Rect2, storeys: int, sd: int, yard_lo: bool):
	var L = load("res://scripts/world/panel_layout.gd").make(r, storeys, sd, yard_lo)
	var sub = _layout_sub()
	if L == null or sub == null or not _swap(L, sub):
		return a.call("raise_block", r, storeys, sd, yard_lo, 0.0, false)
	L.ht_plain = true
	var bk = load("res://scripts/world/panel_block.gd").new()
	bk.name = "PanelBlock%d" % (a.blocks as Array).size()
	(a as Node).add_child(bk)
	bk.raise(a, L, int(a.style), 0.0)
	for i in bk._balc_shapes:      # it hangs them whatever the wall is like
		for cs in bk._balc_shapes[i]:
			if is_instance_valid(cs):
				cs.free()
	bk._balc_shapes.clear()
	for i in range(bk._balc_dead.size()):
		bk._balc_dead[i] = 1
	for i in range(bk.slots.size() - 1, -1, -1):
		if L.to_local(bk.slots[i].position).y > 12.35:
			bk.slots.remove_at(i)
	a.blocks.append(bk)
	a.buildings.append(bk.building)
	a.frames.append(null)
	a._no_build.append(r.grow(0.32))
	for s in bk.slots:
		a.upper_slots.append(s)
	return bk

func _take_walls(bk) -> void:
	var y: float = bk.global_position.y
	var p := "res://scripts/world/panel_block.gd"
	var base = load(p)
	var sub = _make_sub(p, 'extends "%s"\n' % p + FLOORS + WALLS + _replace(base, "storey_of", {}, "return super.storey_of(_dn(a0))") + _replace(base, "hole_roof", {}, "super.hole_roof(_dn(a0), a1)"))
	if sub != null and _swap(bk, sub):
		bk.set("ht_y", y)
		bk.set("ht", self)
	else:
		_tell("block kept its own heights")
	var lsub = _layout_sub()
	if lsub != null and _swap(bk.layout, lsub):
		bk.layout.set("ht_y", y)

var _blocks_done := {}
func take_floors(a) -> int:
	var p := "res://scripts/ai/storey_graph.gd"
	var base = load(p)
	var src := 'extends "%s"\n' % p + FLOORS
	for r in [["locate", "return super.locate(_dn(a0))"], ["_at", "return super._at(_dn(a0))"], ["route", "return _ups(super.route(_dn(a0), _dn(a1)))"],
			["route_out", "return _ups(super.route_out(_dn(a0), _dn(a1)))"], ["route_in", "return _ups(super.route_in(_dn(a0), _dn(a1)))"],
			["entry", "return _up1(super.entry(_dn(a0), _dn(a1)))"], ["exit", "return _up1(super.exit(_dn(a0), _dn(a1)))"],
			["stair_leg", "return _ups(super.stair_leg(_dn(a0), _dn(a1)))"]]:
		src += _replace(base, r[0], {}, r[1])
	var sub = _make_sub(p, src)
	if sub == null:
		return 0
	var n := 0
	for b in a.get("buildings"):
		var bk = b.get("block")
		if bk == null or not is_instance_valid(bk) or _blocks_done.has(bk):
			continue
		var g = bk.get("graph")
		if g == null or bk.global_position.y < 16.0:
			continue
		if _swap(g, sub):
			g.set("ht_y", bk.global_position.y)
			_take_walls(bk)
			_blocks_done[bk] = true
			n += 1
	return n

func raise_outline(c) -> void:
	if not _active or _hills == null or _ts == null or looks_below():
		return
	var g = c._ghost
	if g != null and is_instance_valid(g) and g.mesh != null and g.mesh.get_surface_count() > 0:
		var bb: AABB = g.mesh.get_aabb()
		var m := bb.get_center()
		if bb.position.y < _ts.gy(m.x, m.z) - BURIED:
			g.mesh = _hills._raise_mesh(g.mesh)
	raise_marks(c)

func raise_marks(c) -> void:
	if not _active or _ts == null:
		return
	for k in ["_nest_ghost", "_nest_ghost_gun", "_net_ghost", "_bk_ghost", "_fort_ghost"]:
		var o = c.get(k)
		if o is Node3D and is_instance_valid(o) and o.visible:
			_lift(o)
	var mk = c.get("_marks")
	if mk is MeshInstance3D and _hills != null and _hills.marks_mat != null and mk.material_override != _hills.marks_mat and mk.material_override is StandardMaterial3D:
		mk.material_override = _hills.marks_mat
		mk.extra_cull_margin = 16000.0
		if c.get("_ink") is MeshInstance3D:
			c._ink.extra_cull_margin = 16000.0
		var gh = c.get("_ghost")
		if gh is MeshInstance3D and gh.material_override is StandardMaterial3D and gh.material_override.no_depth_test:
			gh.material_override = _hills.marks_mat
	# tank traps are shown one by one, along the line drawn
	var row = c.get("_line_ghost")
	if row is Array:
		for o in row:
			if o is MultiMeshInstance3D and is_instance_valid(o) and o.visible:
				_settle_node(o, {}, 0)

func _lift(o: Node3D) -> bool:
	var at := o.global_position
	if absf(at.x) + absf(at.z) < 0.05 or at.y < -2.2 or tunnel_at(at):
		return false
	var dy := _rise(at)
	if dy != 0.0:
		o.global_position.y += dy
	return dy != 0.0

# towers, guns, pits, bunkers, crates and mines hang under the game itself
const LOOSE := ["/world/", "/logistics/", "units/mg_nest", "units/mortar_emp", "units/atgm_launcher", "units/ammo_crate", "units/barrow", "units/stretcher", "units/porter", "fx/smoke_cloud", "weapons/ied", "weapons/mine", "vehicles/rearm"]
const NOT_LOOSE := ["world/arena", "world/trench", "world/terra"]
func _path_of(n: Node) -> String:
	var sc = n.get_script()
	while sc is Script and str(sc.resource_path) == "":
		sc = sc.get_base_script()
	return str(sc.resource_path) if sc is Script else ""

func _is_loose(n: Node) -> bool:
	var p := _path_of(n)
	if p == "":
		return false
	for k in NOT_LOOSE:
		if p.contains(k):
			return false
	for k in LOOSE:
		if p.contains(k):
			return true
	return false

# the game sets a stretcher at rest back down every frame, so it is held up after the game has had its turn
class Late extends Node:
	var home = null
	func _process(dt: float) -> void:
		if home != null and is_instance_valid(home):
			home.hold_litters()
			home.hold_covers()
			home.hold_hatches()
			home.hold_view()
			home.hold_foot()
			if home._flats != null and home._active and home._playing:
				home._flats.tick(dt)
	func _physics_process(dt: float) -> void:
		if home != null and is_instance_valid(home):
			home.hold_pits()
			home.walk_cellars(dt)
# Places to take cover beside trees, walls and houses are found at height nought, and more are added
# as things fall and are built. A few are looked at each frame, over and over.
const COVER_AT := ["anchor", "access", "mount_at", "brace_at", "mass_lip", "mass_crown", "mass_edge"]
const COVER_A_FRAME := 1500
var _cover_i := 0
var _cover_n := 0
var _cover_calm := 0
var covers_raised := 0
func hold_covers() -> void:
	if not _active or not _settle_on or _ts == null:
		return
	var game = _api.get_game()
	if game == null or not is_instance_valid(game.get("cover")):
		return
	var pts: Array = game.cover.points
	var n := pts.size()
	if n == 0:
		return
	if n != _cover_n:
		_cover_n = n
		_cover_calm = 0
	for _i in range(mini(COVER_A_FRAME if _cover_calm < n else COVER_A_FRAME / 8, n)):
		_cover_i += 1
		_cover_calm += 1
		if _cover_i >= n:
			_cover_i = 0
		var cp = pts[_cover_i]
		if cp == null or cp.position.y != 0.0:
			continue
		var at: Vector3 = cp.position
		var g: float = _ts.gy(at.x, at.z)
		if g < BURIED:
			continue
		cp.position = Vector3(at.x, g, at.z)
		covers_raised += 1
		_cover_calm = 0
		for k in COVER_AT:
			var v = cp.get(k)
			if v is Vector3 and v.is_finite() and (v.x != 0.0 or v.z != 0.0) and g - v.y > BURIED:
				cp.set(k, Vector3(v.x, v.y + g, v.z))

func _tunnels():
	var game = _api.get_game()
	var t = game.get("tunnels") if game != null else null
	return t if t != null and is_instance_valid(t) else null

# the dugout under a headquarters that stands in a house
func cellar_at(p: Vector3) -> bool:
	var game = _api.get_game()
	var net = game.get_node_or_null("Supply") if game != null else null
	if net == null:
		return false
	for f in net.get("fobs"):
		var o = f.get("house") if is_instance_valid(f) else null
		if o != null and is_instance_valid(o) and o.get("raised") == true and o.get("cellar") is Rect2:
			if (o.cellar as Rect2).has_point(Vector2(p.x, p.z)):
				return true
	return false

# The game lets a man pass under the boards of a house only if he is under nought: on a hill he would
# knock against them, climb out and try again for ever. From the mouth of the dugout to its hatch he
# is walked along the way he was given, at the pace he would keep there.
const DUG_PACE := 1.3
var _dug_men := {}
var _houses: Array = []
var _houses_t := 0.0
var dug_walks := 0
func _find_houses() -> void:
	_houses.clear()
	var game = _api.get_game()
	var net = game.get_node_or_null("Supply") if game != null else null
	if net == null:
		return
	for f in net.get("fobs"):
		var o = f.get("house") if is_instance_valid(f) else null
		if o != null and is_instance_valid(o) and o.get("raised") == true and o.get("cellar") is Rect2 and o.get("fallen") != true:
			var c: Vector2 = (o.cellar as Rect2).get_center()
			if _ts.gy(c.x, c.y) > BURIED:
				_houses.append(o)

func _is_dug_in(o, p: Vector3) -> bool:
	return (o.cellar as Rect2).grow(0.15).has_point(Vector2(p.x, p.z)) and p.y < _ts.gy(p.x, p.z) - 0.6

func _flat_far(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# his own way as far as it runs through the dugout, and the first step out of it
func _dug_way(o, at: Vector3, path: PackedVector3Array, from: int) -> Dictionary:
	var pts: Array = []
	var i := from
	while i < path.size() and _is_dug_in(o, path[i]):
		pts.append(path[i])
		i += 1
	if i < path.size():
		var n: Vector3 = path[i]
		var last: Vector3 = at if pts.is_empty() else pts[-1]
		if _flat_far(n, o.hatch_top()) < 0.6 and _flat_far(last, o.hatch_foot()) < 0.6:
			pts.append(n)
			i += 1
		elif n.y < _ts.gy(n.x, n.z) - 0.6 and _flat_far(n, last) < 6.0:
			pts.append(n)      # out by the mouth, into the trench
			i += 1
		elif _is_dug_in(o, at) or not pts.is_empty():
			pts.append(o.hatch_foot())
			pts.append(o.hatch_top())
	return {"pts": pts, "next": i}

func walk_cellars(dt: float) -> void:
	if not _active or not _settle_on or _ts == null:
		return
	_houses_t -= dt
	if _houses_t <= 0.0:
		_houses_t = 1.0
		_find_houses()
	if _houses.is_empty():
		_dug_men.clear()
		return
	var game = _api.get_game()
	if game == null:
		return
	for s in game.soldiers:
		if not is_instance_valid(s) or not s.is_inside_tree():
			continue
		var id: int = s.get_instance_id()
		var w = _dug_men.get(id)
		if s.dead or s.get("carrier") != null or s.ladder != 0:
			if w != null:
				_dug_men.erase(id)
			continue
		var path: PackedVector3Array = s.path
		if w == null:
			if path.is_empty() or s.path_index >= path.size():
				continue
			var p: Vector3 = s.global_position
			for o in _houses:
				if not is_instance_valid(o) or not (o.cellar as Rect2).grow(2.5).has_point(Vector2(p.x, p.z)):
					continue
				var n: Vector3 = path[s.path_index]
				if not _is_dug_in(o, n):
					continue
				if p.y < _ts.gy(p.x, p.z) - 0.6 or (_flat_far(p, o.hatch_top()) < 2.0 and _flat_far(n, o.hatch_foot()) < 0.4):
					w = {"o": o, "at": p, "path": PackedVector3Array(), "pts": [], "next": 0}
					_dug_men[id] = w
					dug_walks += 1
					break
			if w == null:
				continue
		if not is_instance_valid(w.o) or w.o.get("fallen") == true:
			_dug_men.erase(id)
			continue
		if path != w.path:
			w.path = path.duplicate()
			var way := _dug_way(w.o, w.at, path, s.path_index)
			w.pts = way["pts"]
			w.next = way["next"]
		var done := false
		if not s.downed and not path.is_empty():
			var left := DUG_PACE * dt
			while left > 0.0 and not w.pts.is_empty():
				var to: Vector3 = w.pts[0]
				var far: float = (w.at as Vector3).distance_to(to)
				if far <= left:
					w.at = to
					w.pts.pop_front()
					left -= far
				else:
					w.at = (w.at as Vector3).move_toward(to, left)
					left = 0.0
			done = w.pts.is_empty() and not _is_dug_in(w.o, w.at)
		s.global_position = w.at
		s.trench_traverse = 0
		if s.get("_fall_from") is Vector3:
			s._fall_from = Vector3.INF
		if not path.is_empty():
			s.path_index = clampi(w.next if done else w.next - 1, 0, path.size() - 1)
		if done:
			_dug_men.erase(id)

func looks_below() -> bool:
	var game = _api.get_game()
	return game != null and game.get("view_below") == true

func tunnel_at(p: Vector3) -> bool:
	if p.y > -0.9 or p.y < -6.0:
		return false
	var t = _tunnels()
	return t != null and t.has(t.cell_of(p))

# The mouth of a shaft stands on the hill; what is seen of it from below stays at the tunnel's depth.
const BELOW_ONLY := 262144
func hold_hatches() -> void:
	if not _active or not _settle_on or _ts == null:
		return
	var t = _tunnels()
	if t == null:
		return
	for e in t.get("entrances"):
		if not is_instance_valid(e) or not e.is_inside_tree():
			continue
		var at: Vector3 = e.global_position
		var dy := _rise(at)
		if dy != 0.0:
			e.global_position.y += dy
		var y: float = e.global_position.y
		if y < 3.0:
			continue
		for k in e.get_children():
			if k is VisualInstance3D and (k.layers & BELOW_ONLY) != 0 and (k.layers & 1) == 0 and k.global_position.y > y * 0.5:
				k.global_position.y -= y

# The game holds the camera's foot on the hill. While the player looks below it belongs at nought, over
# the tunnels. It is put there straight after the game's own turn, so that the mouse agrees with it.
class Eye extends Node:
	var home = null
	func _process(_dt: float) -> void:
		if home != null and is_instance_valid(home) and home.looks_below():
			var pv = get_parent().get("_cam_pivot")
			if pv is Node3D and pv.global_position.y != 0.0:
				pv.global_position.y = 0.0
				pv.force_update_transform()
func hold_foot() -> void:
	if _active and looks_below():
		var pv = _api.get_game().get("_cam_pivot")
		if pv is Node3D and pv.global_position.y != 0.0:
			pv.global_position.y = 0.0

func hold_view() -> void:
	if not _active or _ts == null or not _settle_on:
		return
	var game = _api.get_game()
	if game == null or not game.is_inside_tree() or game.has_meta(&"hometown_eye"):
		return
	game.set_meta(&"hometown_eye", true)
	var e := Eye.new()
	e.name = "HometownEye"
	e.home = self
	game.add_child(e)
	game.move_child(e, 0)

# a tank in a pit of another mod's making is set at the depth of the pit alone
func hold_pits() -> void:
	if not _active or not _settle_on or _ts == null:
		return
	var game = _api.get_game()
	if game == null or not (game.get("pits") is Array):
		return
	for p in game.pits:
		if not is_instance_valid(p) or p.get("ht") != null:
			continue
		for v in game.vehicles:
			if not is_instance_valid(v):
				continue
			var at: Vector3 = v.global_position
			if at.y < 2.0 and Vector2(at.x - p.global_position.x, at.z - p.global_position.z).length() < 40.0:
				var g: float = _ts.gy(at.x, at.z)
				if g - at.y > BURIED:
					v.global_position.y = at.y + g
var _litters := []
func hold_litters() -> void:
	if not _active or not _settle_on or _ts == null:
		_litters.clear()
		return
	for i in range(_litters.size() - 1, -1, -1):
		var o = _litters[i]
		if not is_instance_valid(o):
			_litters.remove_at(i)
		elif o.is_inside_tree():
			_lift(o)

# a man may start up a watchtower's ladder only from under one metre over nought
const RUNGS := """
func _low(p: Vector3) -> Vector3:
	var f: float = stair_foot.y
	return Vector3(p.x, p.y - f, p.z) if f > 3.0 and p.y > f - 3.0 and p.y < f + 1.8 else p

# Call to Defilade's own rule for blasts, which would otherwise be lost with the script it came on
func take_blast(at: Vector3, radius: float, power: float) -> Rect2:
	var mod = Engine.get_meta(&"call_to_defilade") if Engine.has_meta(&"call_to_defilade") else null
	var arsenal = mod.get("arsenal") if is_instance_valid(mod) else null
	if arsenal == null:
		return super.take_blast(at, radius, power)
	var clamped: Array = arsenal.clamp_grid_blast(self, at, radius, power)
	if not bool(clamped[0]):
		return Rect2()
	return super.take_blast(at, float(clamped[1]), float(clamped[2]))

"""
func _take_tower(n) -> void:
	if n.has_meta(&"hometown_rungs") or not _path_of(n).ends_with("world/tower.gd"):
		return
	n.set_meta(&"hometown_rungs", true)
	# a tower of another mod's own has a ladder of its own, and knows where its foot is
	var sc = n.get_script()
	if str(sc.resource_path) == "" and (sc.get_base_script() == null or str(sc.get_base_script().resource_path) == ""
			or sc.get_script_method_list().filter(func(m): return m["name"] == "ladder_leg").size() > 1):
		return
	var p := "res://scripts/world/tower.gd"
	var sub = _make_sub(p, 'extends "%s"\n' % p + RUNGS + _replace(load(p), "ladder_leg", {}, "return super.ladder_leg(_low(a0), _low(a1))"))
	if sub == null or not _swap(n, sub):
		_api.log_warn("a watchtower refused our ladder")

# A bunker judges who is inside, and how near a shell fell, by heights from nought: its men were
# taken to be outside it, and had no shelter from it.
const ROOFS := """
var ht = null
func _dn(p: Vector3) -> Vector3:
	if ht == null or not p.is_finite():
		return p
	var g: float = ht._ts.gy(global_position.x, global_position.z)
	return Vector3(p.x, p.y - g, p.z) if g > 6.0 and p.y > g * 0.5 else p
func _up(p: Vector3) -> Vector3:
	if ht == null or not p.is_finite():
		return p
	var g: float = ht._ts.gy(global_position.x, global_position.z)
	return Vector3(p.x, p.y + g, p.z) if g > 6.0 and p.y < g * 0.5 else p

# Call to Defilade's own rule for blasts, which would otherwise be lost with the script it came on
func take_blast(at: Vector3, radius: float, power: float) -> Rect2:
	var mod = Engine.get_meta(&"call_to_defilade") if Engine.has_meta(&"call_to_defilade") else null
	var arsenal = mod.get("arsenal") if is_instance_valid(mod) else null
	if arsenal == null:
		return super.take_blast(at, radius, power)
	var clamped: Array = arsenal.clamp_grid_blast(self, at, radius, power)
	if not bool(clamped[0]):
		return Rect2()
	return super.take_blast(at, float(clamped[1]), float(clamped[2]))

"""
func _take_bunker(n) -> void:
	if n.has_meta(&"hometown_roof") or not _path_of(n).ends_with("world/bunker.gd"):
		return
	n.set_meta(&"hometown_roof", true)
	var sc = n.get_script()
	if str(sc.resource_path) == "" and (sc.get_base_script() == null or str(sc.get_base_script().resource_path) == ""
			or sc.get_script_method_list().filter(func(m): return m["name"] == "contains").size() > 1):
		_api.log_warn("another mod's bunker is left as it is")
		return
	var p := "res://scripts/world/bunker.gd"
	var src := 'extends "%s"\n' % p + ROOFS
	for q in [["contains", "_dn(a0), a1"], ["same_storey", "_dn(a0), _dn(a1), a2"], ["roofed", "_dn(a0)"], ["shields", "_dn(a0), _dn(a1)"], ["roof_hit", "_dn(a0), _dn(a1)"], ["_gap", "_dn(a0)"]]:
		src += _replace(load(p), q[0], {}, "return super.%s(%s)" % q)
	src += _replace(load(p), "roof_top", {}, "return _up(super.roof_top())")
	var sub = _make_sub(p, src)
	if sub != null and _swap(n, sub):
		n.set("ht", self)
	else:
		_api.log_warn("a bunker refused our heights")

# Some things give out places at height nought, though they stand on the hill themselves: a gun
# would wait for ever for a gunner who is forty metres above his own post. They are laid over so
# that the places come out on the hill.
const PLACES := """
var ht = null
func _ht_up(r: Vector3) -> Vector3:
	return r if ht == null or not r.is_finite() else Vector3(r.x, r.y + ht._rise(r), r.z)
func _ht_ride(r: float, p: Vector3) -> float:
	return r if ht == null or r > 20.0 else r + ht._ts.gy(p.x, p.z)
func _ht_dn(p: Vector3) -> Vector3:
	if ht == null or not p.is_finite():
		return p
	var g: float = ht._ts.gy(p.x, p.z)
	return Vector3(p.x, p.y - g, p.z) if absf(p.y - g) < absf(p.y) else p
"""
# and some judge by height who is down in them
const TAKES := {
	"res://scripts/logistics/fob_house.gd": ["contains", "below", "mouth_near"],
}
const GIVES := {
	"res://scripts/units/mg_nest.gd": ["station"],
	"res://scripts/units/mg_loader.gd": ["_spot"],
	"res://scripts/logistics/fob_house.gd": ["hatch_crest", "hatch_foot", "hatch_top", "jump_from"],
	"res://scripts/world/tank_pit.gd": ["ride_y"],
}
var _gives_said := {}
func _take_places(o: Object) -> void:
	if o == null or o.has_meta(&"hometown_places"):
		return
	var sc = o.get_script()
	if not (sc is Script):
		return
	var p := str(sc.resource_path)
	if not GIVES.has(p):
		if p == "" and sc.get_base_script() != null and GIVES.has(str(sc.get_base_script().resource_path)):
			o.set_meta(&"hometown_places", true)
			_api.log_warn("another mod's %s is left as it is" % str(sc.get_base_script().resource_path).get_file())
		return
	o.set_meta(&"hometown_places", true)
	var src := 'extends "%s"\n' % p + PLACES
	for nm in GIVES[p]:
		var mi := _info(sc, nm)
		if mi.is_empty():
			continue
		var a := PackedStringArray()
		for i in range((mi["args"] as Array).size()):
			a.append("a%d" % i)
		var gave := "super.%s(%s)" % [nm, ", ".join(a)]
		src += _replace(sc, nm, {}, ("return _ht_ride(%s, a0)" if nm == "ride_y" else "return _ht_up(%s)") % gave)
	for nm in TAKES.get(p, []):
		var ti := _info(sc, nm)
		if ti.is_empty() or (int(ti["flags"]) & METHOD_FLAG_STATIC) != 0:
			continue
		var b := PackedStringArray()
		for i in range((ti["args"] as Array).size()):
			b.append(("_ht_dn(a%d)" if int(ti["args"][i]["type"]) == TYPE_VECTOR3 else "a%d") % i)
		src += _replace(sc, nm, {}, "return super.%s(%s)" % [nm, ", ".join(b)])
	var sub = _make_sub(p, src)
	if sub != null and _swap(o, sub):
		o.set("ht", self)
	elif not _gives_said.has(p):
		_gives_said[p] = true
		_api.log_warn("%s refused our places" % p.get_file())

# the helpers a thing keeps to itself
func _take_kept(o: Object) -> void:
	if o == null or o.has_meta(&"hometown_kept"):
		return
	for q in o.get_property_list():
		if int(q["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = o.get(q["name"])
			if typeof(v) == TYPE_OBJECT and is_instance_valid(v) and v != o and v.get_script() != null and GIVES.has(str((v.get_script() as Script).resource_path)):
				_take_places(v)
	o.set_meta(&"hometown_kept", true)

func _lift_light(n) -> void:
	if _active and is_instance_valid(n) and n.is_inside_tree():
		_lift(n)

func _lift_new(n) -> void:
	if _active and is_instance_valid(n):
		_take_tower(n)
		_take_bunker(n)
		_take_places(n)
	if _active and is_instance_valid(n) and _path_of(n).ends_with("units/stretcher.gd") and not _litters.has(n):
		_litters.append(n)
	if _active and _settle_on and is_instance_valid(n) and n.is_inside_tree() and _lift(n):
		_settle_due = true

func _settle_game(game) -> void:
	for c in game.get_children():
		if c is Node3D and _is_loose(c):
			_take_tower(c)
			_take_bunker(c)
			_take_places(c)
			_take_kept(c)
			var at: Vector3 = c.global_position
			if absf(at.x) + absf(at.z) > 0.05:
				if _lift(c):
					_settle_due = true
			elif str(c.name) == "Tunnels":
				hold_hatches()
			elif str(c.name) in ["Helipads", "Walls"]:
				for k in c.get_children():
					if k is Node3D:
						_settle_node(k, {}, 0)

func _take_command(n) -> void:
	var p := "res://scripts/ui/command.gd"
	var src := 'extends "%s"\n\n' % p
	src += COMMAND
	src += "func _ground_under_mouse() -> Vector3:\n\tvar p: Vector3 = super._ground_under_mouse()\n\tvar h = get_tree().get_first_node_in_group(&\"hometown_map\")\n\tvar cam = get_viewport().get_camera_3d()\n\tif h == null or cam == null:\n\t\treturn p\n\treturn h.click_ground(p, cam.project_ray_normal(get_viewport().get_mouse_position()))\n"
	var sc = _make_sub(p, src)
	if sc == null or not is_instance_valid(n) or n.has_meta(&"hometown_clicks"):
		return
	# Call to Defilade puts its own commands on this node: let it build them on top of ours
	var whole = sc
	var ctd = _ctd()
	if ctd != null and str(n.get_script().resource_path) != p:
		whole = ctd.compat_ops.chain_command(sc, ctd.command_hooks)
		if whole == null:
			_api.log_warn("clicks: Call to Defilade would not share the command layer")
			return
	var top = _top(whole, ON_TOP) if whole != sc else null
	if whole == sc:
		# kept under a name of its own: by the path alone we were handed the script above, without this layer
		sc = _make_sub(p + "#top", src + "\n" + ON_TOP.replace("\n\t", "\n"))
		top = sc
	if top == null:
		_api.log_warn("clicks: no layer for building on the hills")
	if _swap(n, whole if top == null else top):
		if top != null:
			n.hills = _hills
		n.set_meta(&"hometown_clicks", true)
		_api.log_info("clicks follow the hills")
	else:
		_api.log_error("the command layer refused our script")

func _is_command(n: Node) -> bool:
	var sc = n.get_script()
	while sc is Script:
		if str(sc.resource_path) == "res://scripts/ui/command.gd":
			return true
		sc = sc.get_base_script()
	return false

func _ctd():
	var m = _api.get_se().mods.get("call_to_defilade", {})
	var i = m.get("instance") if m is Dictionary else null
	return i if i != null and is_instance_valid(i) and "compat_ops" in i and is_instance_valid(i.compat_ops) else null

# flags, bases and whatever is built during the match hang under the supply net
func _settle_supply(n: Node, depth: int) -> void:
	for c in n.get_children():
		if c is Node3D:
			var at: Vector3 = c.global_position
			if absf(at.x) + absf(at.z) > 0.05:
				var dy := _rise(at)
				if dy != 0.0:
					c.global_position.y += dy
					continue
		if depth < 3:
			_settle_supply(c, depth + 1)

var _hills = null
var _far = null            # the view from high up, far_view.gd
var _flats = null          # real apartment buildings, apartments.gd
var _over = null
func _take_trench(n) -> void:
	if not is_instance_valid(n) or _hills == null:
		return
	if _hills.take_trench(n):
		_api.log_info("trenches follow the hills %s" % str(_hills.note))
	else:
		_api.log_error("the trenches refused our script")

func _physics_process(_dt: float) -> void:
	if _active and _hills != null and _ts != null and _settle_on:
		var g = _api.get_game()
		if g != null and g.get("soldiers") is Array:
			_hills.hold_up(g.soldiers)

# The view is drawn from a plane laid for flat land: what stands on higher ground low on the screen
# was nearer than that and was sliced open or left out. It is set back while our map is up.
const SET_BACK := 30.0
var _near := 0.0
var _playing := false
var _command_due = null
func _room_for_hills(on: bool) -> void:
	var game = _api.get_game()
	var c = game.get("camera") if game != null else null
	if not (c is Camera3D):
		return
	if on and c.near > 0.0:
		_near = c.near
		c.near = _near - SET_BACK
	elif not on and c.near < 0.0 and _near > 0.0:
		c.near = _near

func _process(dt: float) -> void:
	_room_for_hills(_active and is_instance_valid(_arena))
	if not _save_off.is_empty() and not (_active and is_instance_valid(_arena)):
		_saving_back()
	if not _active or _ts == null or not is_instance_valid(_arena):
		return
	_settle_t -= dt
	if _hills != null:
		_hills.tick(dt)
	var game = _api.get_game()
	if _settle_on and _settle_t <= 0.0:
		_settle_t = 0.5
		var net = game.get_node_or_null("Supply") if game != null else null
		if net != null:
			_settle_supply(net, 0)
			for f in net.get("fobs"):
				if is_instance_valid(f):
					_take_kept(f)
			if not net.has_meta(&"hometown_net"):
				_take_net(net)
			_raise_gates(net)
			_no_saving()
			if _playing:
				_take_general(game.get_node_or_null("RtsCommander"))
				_take_bursts(game)
				_take_strikes(game)
		if _blocks_done.is_empty() and _arena.get("buildings") is Array and (_arena.get("buildings") as Array).size() > 0:
			var nb := take_floors(_arena)
			if nb > 0:
				_api.log_info("%d blocks know their floors" % nb)
		if game != null:
			_settle_game(game)
		if (_arena.get("boxes") as Array).size() != _box_seen:
			_settle_due = true
	if (_settle_due or not _fresh.is_empty()) and _settle_t == 0.5:
		_settle_due = false
		settle_new(_arena)
	elif _settle_on and _playing:
		_sweep(_arena)
	# While the map loads the game walks through its own steps and waits for them one by one. A script
	# changed under a step that is waiting ends it without a word: the game then waited for ever, gave
	# up after twenty seconds, and the match began with no men and no bases on either side.
	if not _playing:
		_playing = _api.is_in_match()
	if _playing and _command_due != null:
		var cn = _command_due
		_command_due = null
		if is_instance_valid(cn):
			_take_command(cn)
	if _playing and not _joined.is_empty():
		_part_joined()
	if _playing and _far != null:
		_far.tick()
		if game != null:
			_far.look(float(game.get("_cam_zoom")))
	if _playing and game != null:
		if _street != null:
			_street.look(float(game.get("_cam_zoom")))
		for s in _stores:
			if is_instance_valid(s):
				s.look(float(game.get("_cam_zoom")))
	# the view turns about a point on the ground, not one far beneath it
	var piv = game.get_node_or_null("CamPivot") if game != null else null
	if piv is Node3D:
		piv.position.y = lerpf(piv.position.y, _ts.gy(piv.position.x, piv.position.z), minf(1.0, dt * 6.0))

# The game can save a match on this map but not bring it back: it builds one of its own maps first,
# lays the saved battle over that, and stops answering. So its button is off while ours is up.
var _save_off: Array = []
var _save_t := 0
func _no_saving() -> void:
	_save_t += 1
	if not _playing or _save_t % 4 != 0:
		return
	var game = _api.get_game()
	if game == null:
		return
	for c in game.get_children():
		if not (c is CanvasLayer or c is Control):
			continue
		for b in c.find_children("*", "Button", true, false):
			if str(b.text).strip_edges().to_upper() == "SAVE GAME" and not b.disabled:
				b.disabled = true
				b.tooltip_text = "Saving does not work on the Hometown Map"
				if not _save_off.has(b):
					_save_off.append(b)

func _saving_back() -> void:
	for b in _save_off:
		if is_instance_valid(b):
			b.disabled = false
			b.tooltip_text = ""
	_save_off.clear()

# A lorry's run is over when it is back at the edge of the map, a point kept at height nought: on our
# hills none ever got there, and each made one delivery and stood at the gate for good.
func _raise_gates(net) -> void:
	var gs = net.get("gates")
	if not _playing or not (gs is Array):
		return
	for i in range(gs.size()):
		if gs[i] is Vector3 and is_finite(gs[i].x):
			var y: float = _ts.gy(gs[i].x, gs[i].z)
			if absf(gs[i].y - y) > 0.5:
				gs[i] = Vector3(gs[i].x, y, gs[i].z)

func _pivot_down() -> void:
	var game = _api.get_game()
	var piv = game.get_node_or_null("CamPivot") if game != null else null
	if piv is Node3D:
		piv.position.y = 0.0

func _save() -> void:
	_api.save_json("build_report.json", _report)

func _v2(p) -> Vector2:
	return Vector2(float(p[0]), float(p[1]))

func _y(p: Vector2) -> float:
	return _ts.gy(p.x, p.y) if _ts != null else 0.0

func _fill(o, key: String, items: Array) -> int:
	if o == null:
		return -1
	var cur = o.get(key)
	if not (cur is Array):
		return -1
	cur.clear()
	for it in items:
		cur.append(it)
	return cur.size()

func _wipe(o, keys: Array) -> void:
	if o == null:
		return
	for k in keys:
		var v = o.get(k)
		if v is Array or v is Dictionary:
			v.clear()

func _first(o, key: String):
	if o == null:
		return null
	var v = o.get(key)
	return v[0] if v is Array and not v.is_empty() else null

# what the game's plan looks like: names, types and sizes, for tuning the map
func _describe(o, depth: int) -> Dictionary:
	var d := {}
	if not (o is Object) or not is_instance_valid(o):
		return d
	var sc = o.get_script()
	d["script"] = str(sc.resource_path) if sc is Script else o.get_class()
	if sc is Script:
		var ms: Array = []
		for m in sc.get_script_method_list():
			var an: Array = []
			for x in m["args"]:
				an.append(str(x["name"]))
			ms.append("%s(%s)" % [m["name"], ", ".join(an)])
		d["methods"] = ms
		var cs := {}
		var cm: Dictionary = sc.get_script_constant_map()
		for k in cm:
			cs[k] = str(cm[k]).left(160)
		d["constants"] = cs
	var ps := {}
	for p in o.get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var k := str(p["name"])
		var v = o.get(k)
		if v is Array:
			ps[k] = "Array[%d]" % v.size()
			if depth > 0 and not v.is_empty():
				ps[k + "[0]"] = _describe(v[0], 0) if v[0] is Object else str(v[0]).left(200)
		elif v is Dictionary:
			ps[k] = "Dictionary{%d}" % v.size()
		elif v is Object and is_instance_valid(v):
			ps[k] = _describe(v, depth - 1) if depth > 0 else "<object>"
		else:
			ps[k] = str(v).left(120)
	d["props"] = ps
	return d

func _inject(a) -> void:
	var pl = a.get("plan")
	var fm = pl.get("farm") if pl != null else null
	_report["native_plan"] = _describe(pl, 3)
	_save()
	if fm == null:
		_api.log_error("the game's plan has no map plan to fill")
		return
	var notes: Array = []
	notes.append(_put_ground(a, fm))
	if bool(_api.get_setting("with_roads", true)):
		notes.append(_put_roads(pl, fm))
	# the native town gives way
	for k in ["plots", "sites", "town_blocks", "gardens", "yards", "quarters", "infill", "industries", "outs", "park_paths", "lanes", "stamps", "front_roads", "woods", "airfield_sites", "extra_runs", "out_cross", "village_junctions"]:
		_fill(fm, k, [])
	for k in ["plots", "parks"]:
		_fill(pl, k, [])
	var hm = fm.get("hamlets")
	if hm != null:
		if _ts != null and hm.get("_ts") != null:
			hm.set("_ts", _ts)
		_wipe(hm, ["sites", "tracks", "bridges", "discs", "_lines", "_line_rects"])
		var vp = hm.get("vp")
		if vp != null:
			_wipe(vp, ["compounds", "gardens", "roads", "sites", "stalls", "junctions", "wells", "_taken"])
	_wipe(fm.get("nature"), ["towns", "roads", "_road_rects", "woods", "lowlands", "_town_of", "_woods_of", "_east_patches"])
	_wipe(fm.get("point_sites"), ["sites", "rocks"])
	var wk = fm.get("works")
	if wk != null:
		_wipe(wk, ["runs", "rock_sites", "wreck_sites", "nest_sites", "wire_pts", "mine_pts", "trap_pts", "wire_lines", "trap_lines", "net_lines"])
		if wk.has_method("_index"):
			wk.call("_index")
	notes.append(_put_flags(pl, fm))
	_report["notes"] = notes
	_save()
	_api.log_info("plan placed: " + " | ".join(notes))

func _count(o, key: String) -> int:
	var v = o.get(key)
	return v.size() if v is Array else 0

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

# the ground itself: one smooth sheet in tiles, with a body men and shells meet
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

# the game makes its ground's material with the floor, after our sheet is laid
func _dress_ground(a) -> void:
	var mat = a.call("ground_material")
	_report["ground_mat"] = str(mat)
	if not (mat is Material):
		return
	for c in _ter.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("Top"):
			c.material_override = mat
	_lawn(mat)

# Lawns and woodland floor after the aerial view. The game chooses the colour of its grass in one line of
# its ground's shader; ours is set in just before it, so craters, trenches and tracks still fall on top.
# The strip of ground round each house is drawn by a second copy of that shader. If an update changes
# the line, the game's own grass stays.
const LAWN_AT := "	alb = mix(alb, salb, sand_amt);"
const LAWN_FN := "\nvoid fragment() {"
const LAWN_MAPS := {"ht_lawn": "lawn.png", "ht_turf": "turf.png", "ht_grass_a": "textures/Grass005_1K-JPG_Color.jpg", "ht_grass_n": "textures/Grass005_1K-JPG_NormalGL.jpg", "ht_leaf_a": "textures/Ground023_1K-JPG_Color.jpg", "ht_leaf_n": "textures/Ground023_1K-JPG_NormalGL.jpg"}
var _lawn_tex := {}
var _lawn_was := []      # [material, the game's shader]
func _lawn(mat) -> void:
	if not (mat is ShaderMaterial) or mat.shader == null or not bool(_api.get_setting("with_lawns", true)):
		return
	for w in _lawn_was:
		if w[0] == mat:
			return
	var code: String = mat.shader.code
	if code.count(LAWN_AT) != 1 or code.count(LAWN_FN) != 1 or not code.contains("vec2 sgrad") or not code.contains("world_pos"):
		_api.log_warn("the ground's shader has changed: the game's own grass stays")
		return
	if _lawn_tex.is_empty():
		for k in LAWN_MAPS:
			var f: String = _api.resolve_path(LAWN_MAPS[k])
			var im: Image = Image.load_from_file(f) if FileAccess.file_exists(f) else null
			if im == null:
				_lawn_tex.clear()
				_api.log_info("no lawns: %s is missing" % LAWN_MAPS[k])
				return
			im.generate_mipmaps()
			_lawn_tex[k] = ImageTexture.create_from_image(im)
	var sh := Shader.new()
	sh.code = code.replace(LAWN_FN, "\n" + FileAccess.get_file_as_string(_api.resolve_path("lawn.gdshaderinc")) + LAWN_FN).replace(LAWN_AT, "	ht_ground(world_pos.xz, salb, sgrad);\n" + LAWN_AT)
	if sh.get_shader_uniform_list().is_empty():
		_api.log_warn("the lawns did not compile: the game's own grass stays")
		return
	_lawn_was.append([mat, mat.shader])
	mat.shader = sh
	for k in _lawn_tex:
		mat.set_shader_parameter(k, _lawn_tex[k])
	mat.set_shader_parameter("ht_ext", _ext)
	_api.log_info("lawns laid (%d)" % _lawn_was.size())

func _lawn_feet(a) -> void:
	var wf = (a as Node).find_child("WallFoot", true, false)
	if wf == null:
		return
	for c in wf.get_children():
		if c is GeometryInstance3D:
			var ms := [c.material_override]
			if c is MeshInstance3D and c.mesh != null and c.mesh.get_surface_count() > 0:
				ms.append(c.mesh.surface_get_material(0))
			for m in ms:
				if m is ShaderMaterial and m.shader != null and m.shader.code.contains(LAWN_AT):
					_lawn(m)
					return

# street lights, signals, signs and fences: see street.gd
var _street = null
func _street_up(a) -> void:
	_street_down()
	if not bool(_api.get_setting("with_street", true)):
		return
	var g := GDScript.new()
	g.source_code = FileAccess.get_file_as_string(_api.resolve_path("street.gd"))
	if g.source_code == "" or g.reload() != OK:
		_api.log_warn("street.gd is missing or did not compile: no street furniture")
		return
	_street = g.new()
	var ok: bool = _street.begin(self, a, _api.resolve_path("street"), _ts)
	_api.log_info(_street.note)
	if not ok:
		_street = null

func _street_down() -> void:
	if _street != null:
		_street.end()
	_street = null

func _lawn_back() -> void:
	for w in _lawn_was:
		if w[0] != null:
			w[0].shader = w[1]
	_lawn_was.clear()
	_lawn_tex.clear()

# The plaster's height above its own ground is kept per object by the game, there is only room for
# so many, and it will not draw such walls in batches. Our copy of the shader reads the ground's
# height for itself, so one copy of each of the game's few plasters does for every house.
const PLASTER := "res://shaders/village_plaster.gdshader"
var _plaster := {}
var _plaster_sh: Shader = null
func _plaster_for(m):
	if not (m is ShaderMaterial) or m.shader == null or str(m.shader.resource_path) != PLASTER:
		return null
	if _plaster_sh == null:
		var c: String = m.shader.code
		var was := "instance uniform float base_y = 0.0;"
		var use := "v_world.y - base_y"
		if c.count(was) != 1 or c.count(use) != 1:
			_api.log_error("the plaster shader is not as expected")
			return null
		_plaster_sh = Shader.new()
		_plaster_sh.code = c.replace(was, "uniform sampler2D ht_ground : filter_linear, repeat_disable;\nfloat ht_base(vec2 p) {\n\treturn textureLod(ht_ground, ((p + %.4f) / %.4f + 0.5) / %.1f, 0.0).r;\n}" % [_ext, _step, float(_hn)]).replace(use, "v_world.y - ht_base(v_world.xz)")
		_plaster_sh.set_default_texture_parameter("ht_ground", ImageTexture.create_from_image(Image.create_from_data(_hn, _hn, false, Image.FORMAT_RF, _h.to_byte_array())))
	var k: int = m.get_instance_id()
	if not _plaster.has(k):
		var d: ShaderMaterial = m.duplicate()
		d.shader = _plaster_sh
		_plaster[k] = [d, m]
	return _plaster[k][0]

func _share_plaster(a, from: int) -> void:
	for i in range(from, (a as Node).get_child_count()):
		var c = (a as Node).get_child(i)
		if not (c is MeshInstance3D):
			continue
		var m = c.material_override
		if m == null and c.mesh != null and c.mesh.get_surface_count() == 1:
			m = c.get_active_material(0)
		var d = _plaster_for(m)
		if d != null:
			c.material_override = d

# One raised house as a single mesh about its own middle: the outlying houses are copies of it.
func _copy_house(a, from: int, c: Vector2, y: float, sz: Vector2) -> Dictionary:
	var by := {}
	var inv := Transform3D(Basis(), Vector3(-c.x, -y, -c.y))
	for i in range(from, (a as Node).get_child_count()):
		var top = (a as Node).get_child(i)
		if top is Node3D and not top.visible:
			continue
		for mi in ([top] + top.find_children("*", "MeshInstance3D", true, false)):
			if not (mi is MeshInstance3D) or mi.mesh == null or not mi.visible or (mi.layers & 1) == 0 or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			for k in range(mi.mesh.get_surface_count()):
				var m = mi.get_active_material(k)
				if m == null:
					continue
				var own = _plaster_for(m)
				if own != null:
					m = own
				if not by.has(m):
					by[m] = SurfaceTool.new()
				by[m].append_from(mi.mesh, k, inv * mi.global_transform)
	var out := ArrayMesh.new()
	for m in by:
		var n0 := out.get_surface_count()
		by[m].commit(out)
		if out.get_surface_count() > n0:
			out.surface_set_material(n0, m)
	return {"mesh": out, "sz": sz}

# The physics engine holds 65536 bodies and a flat block alone takes two hundred. Past the limit
# soldiers get none and cannot walk, so outlying blocks keep all their walls in a single body.
const WHOLE_BLOCKS := 30
const JOINED_A_FRAME := 300
var _joined: Array = []     # [the box, its share of the single body]
var _joined_i := 0
# a wall that is blown away must take its part of the single body with it
func _part_joined() -> void:
	for _i in range(mini(JOINED_A_FRAME, _joined.size())):
		_joined_i = (_joined_i + 1) % _joined.size()
		var j: Array = _joined[_joined_i]
		if j[0].get("dead", false):
			if is_instance_valid(j[1]):
				j[1].queue_free()
			_joined[_joined_i] = _joined[-1]
			_joined.pop_back()
			if _joined.is_empty():
				return

func block_hit(bk) -> void:
	if _far != null and is_instance_valid(bk):
		_far.hurt_at(bk.layout.rect.get_center())

func _fuse(a, from: int) -> int:
	var bx: Array = a.get("boxes")
	var into := {}
	var n := 0
	for i in range(from, bx.size()):
		var o = bx[i].get("body")
		if not (o is StaticBody3D) or not is_instance_valid(o) or o.get_child_count() == 0:
			continue
		var plain := true
		for c in o.get_children():
			if not (c is CollisionShape3D):
				plain = false
		if not plain:
			continue
		var key := Vector2i(o.collision_layer, o.collision_mask)
		if not into.has(key):
			var b := StaticBody3D.new()
			b.collision_layer = o.collision_layer
			b.collision_mask = o.collision_mask
			(a as Node).add_child(b)
			b.global_position = o.global_position
			into[key] = b
		for c in o.get_children():
			var cs := CollisionShape3D.new()
			cs.shape = c.shape
			cs.disabled = c.disabled
			into[key].add_child(cs)
			cs.global_transform = c.global_transform
			_joined.append([bx[i], cs])
		bx[i]["body"] = null
		o.free()
		n += 1
	return n

func _raise_far(a, far: Array, temps: Array) -> int:
	if temps.is_empty():
		return 0
	var root := Node3D.new()
	root.name = "HometownFar"
	(a as Node).add_child(root)
	var n := 0
	for d in far:
		_breathe()
		var r: Array = d["rect"]
		var sz := Vector2(float(r[2]), float(r[3]))
		var c := Vector2(float(r[0]), float(r[1])) + sz * 0.5
		var y := float(d["y"])
		var best := 1e9
		var bt = null
		var turn := 0
		for k in range(temps.size()):
			var ts: Vector2 = temps[k]["sz"]
			for q in [0, 1]:
				var u := Vector2(ts.y, ts.x) if q == 1 else ts
				var e := absf(log(u.x / sz.x)) + absf(log(u.y / sz.y)) + 0.02 * float((k * 7 + n * 3) % 11)
				if e < best:
					best = e
					bt = temps[k]
					turn = q
		var bs: Vector2 = bt["sz"]
		var fit := Vector2(sz.y, sz.x) if turn == 1 else sz
		var kx := clampf(fit.x / bs.x, 0.8, 1.25)
		var kz := clampf(fit.y / bs.y, 0.8, 1.25)
		var ang := PI * 0.5 * float(turn) + (PI if n % 2 == 0 else 0.0)
		var mi := MeshInstance3D.new()
		mi.mesh = bt["mesh"]
		mi.transform = Transform3D(Basis(Vector3.UP, ang) * Basis.from_scale(Vector3(kx, 1.0, kz)), Vector3(c.x, y, c.y))
		root.add_child(mi)
		var bb := sz.min(Vector2(bs.y * kz, bs.x * kx) if turn == 1 else Vector2(bs.x * kx, bs.y * kz))
		a.call("add_box", Vector3(c.x, y, c.y), Vector3(bb.x, 5.0, bb.y), null, {"body": true, "dress": false, "mud": false, "fixed": true})
		a.call("reserve", Rect2(c - sz * 0.5, sz))
		n += 1
	if _far != null:
		_far.houses(root)
	return n

# asphalt, lane lines, paths and water laid over the ground by a second pass on the same sheet
var _paint_im: Image = null
func _in_water(x: float, z: float) -> bool:
	if _paint_im == null:
		return false
	var w := _paint_im.get_width()
	var i := int((x / (2.0 * _ext) + 0.5) * w)
	var j := int((z / (2.0 * _ext) + 0.5) * _paint_im.get_height())
	return i >= 0 and j >= 0 and i < w and j < _paint_im.get_height() and _paint_im.get_pixel(i, j).a > 0.5

func _paint_material() -> ShaderMaterial:
	var sh := Shader.new()
	# lanes.png comes with the paving that follows the aerial view; a map without it keeps the plain roads
	var real := FileAccess.file_exists(_api.resolve_path("lanes.png")) and FileAccess.file_exists(_api.resolve_path("paving.gdshader"))
	sh.code = FileAccess.get_file_as_string(_api.resolve_path("paving.gdshader" if real else "paint.gdshader"))
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = -20
	var im := Image.load_from_file(_api.resolve_path("paint.png"))
	_paint_im = im.duplicate()
	im.generate_mipmaps()
	m.set_shader_parameter("paint", ImageTexture.create_from_image(im))
	m.set_shader_parameter("ext", _ext)
	if real:
		for k in [["lanes", "lanes.png"], ["worn_a", "textures/Asphalt031_1K-JPG_Color.jpg"], ["worn_n", "textures/Asphalt031_1K-JPG_NormalGL.jpg"], ["crack_a", "textures/Asphalt026C_1K-JPG_Color.jpg"], ["crack_n", "textures/Asphalt026C_1K-JPG_NormalGL.jpg"]]:
			var tx := Image.load_from_file(_api.resolve_path(k[1]))
			if tx == null:
				_api.log_warn("road texture missing: %s" % k[1])
				continue
			if k[0] != "lanes":
				tx.generate_mipmaps()
			m.set_shader_parameter(k[0], ImageTexture.create_from_image(tx))
		_api.log_info("paving follows the aerial view")
	return m

func _put_roads(pl, fm) -> String:
	var tm = _first(fm, "roads")
	if tm == null:
		tm = _first(pl, "roads")
	if tm == null:
		return "roads: no sample road in this base map"
	var cls = tm.get_script()
	var ia: Array = []
	var idf: Array = []
	for m in cls.get_script_method_list():
		if str(m["name"]) == "_init":
			ia = m["args"]
			idf = m["default_args"]
	var out: Array = []
	for r in _def["roads"]:
		var pts: Array = r["pts"]
		for i in range(pts.size() - 1):
			var p := _v2(pts[i])
			var q := _v2(pts[i + 1])
			var w := float(r["w"])
			var k := int(r["kind"])
			var hw := bool(r["highway"])
			var want := {"a": p, "b": q, "from": p, "to": q, "width": w, "w": w, "kind": k, "k": k, "highway": hw, "hw": hw, "id": -1, "link": -1, "reach": 9.5, "drawn": true, "mapped": true}
			var ca: Array = []
			for j in range(ia.size()):
				var an := str(ia[j]["name"])
				var dj := j - (ia.size() - idf.size())
				ca.append(want[an] if want.has(an) else (idf[dj] if dj >= 0 else null))
			var o = cls.callv("new", ca)
			if o == null:
				continue
			for key in ["drawn", "mapped", "reach"]:
				o.set(key, want[key])
			out.append(o)
	var n := _fill(fm, "roads", out)
	_fill(fm, "village_roads", [])
	_fill(fm, "streets", [])
	_fill(fm, "junctions", [])
	var n2 := _fill(pl, "roads", out)
	_fill(pl, "junctions", [])
	return "road pieces %d/%d of %d" % [n, n2, out.size()]

func _put_flags(pl, fm) -> String:
	var sq: Array = []
	for f in _def["flags"]:
		sq.append(Vector3(float(f["at"][0]), 0.0, float(f["at"][1])))
	_fill(pl, "squares", sq)
	_fill(fm, "squares", sq)
	var tf = _first(fm, "flag_sites")
	if tf == null:
		return "points: no sample"
	var cls = tf.get_script()
	var out: Array = []
	for f in _def["flags"]:
		var o = cls.new()
		for p in cls.get_script_property_list():
			if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
				o.set(p["name"], tf.get(p["name"]))
		o.set("at", _v2(f["at"]))
		o.set("letter", str(f["letter"]))
		o.set("word", str(f["word"]))
		o.set("runs", [])
		out.append(o)
	return "points %d" % _fill(fm, "flag_sites", out)

# Raising the houses takes the best part of half a minute in one go. Windows takes a window that
# is silent that long for a hung one, so it is answered as we work.
var _breath := 0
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
	_joined.clear()
	_cut_mats.clear()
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
		var real = null
		if int(d["block"]) == 1:
			blocks += 0 if d.has("kit") else 1
			var bk = _raise_plain(a, Rect2(c - sz * 0.5, sz), int(d["storeys"]), int(d["seed"]), bool(d["yard_lo"])) if d.has("plain") else a.call("raise_block", Rect2(c - sz * 0.5, sz), int(d["storeys"]), int(d.get("seed", 4100 + i * 37)), bool(d.get("yard_lo", true)), 0.0, false)
			if bk is Node3D:
				also.append(bk)
				if d.has("kit"):
					real = bk
		else:
			a.call("spawn_building", Vector3(c.x, 0.0, c.y), sz, 4100 + i * 37, fr, int(d["storeys"]), false)
		a.call("lift_since", mark, float(d["y"]), also)
		if real != null and _flats != null:
			_flats.take(real, str(d["kit"]), d.get("paint", []))
		if int(d["block"]) == 0 and int(d.get("big", 0)) == 0 and temps.size() < 40 and i % 5 == 0:
			temps.append(_copy_house(a, kids, c, float(d["y"]), sz))
		_share_plaster(a, kids)
		if int(d["block"]) == 1 and blocks > WHOLE_BLOCKS and real == null:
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

# Real buildings made in Blender stand as halls of the game's own kind, see store_hall.gd.
var _stores: Array = []
var _store_sub: GDScript = null
func _raise_stores(a) -> void:
	_stores.clear()
	var said := {}
	var lib := {}
	for d in _def.get("stores", []):
		_breathe()
		if _store_sub == null:
			var g := GDScript.new()
			g.source_code = FileAccess.get_file_as_string(_api.resolve_path("store_hall.gd"))
			if g.reload() != OK:
				_api.log_error("store_hall.gd did not compile")
				return
			_store_sub = g
		var at := _v2(d["at"])
		for r in d["rooms"] + d["also"]:
			_mark_floor({"rect": [at.x + float(r[0]), at.y + float(r[1]), r[2], r[3]], "y": d["y"]})
			a.call("reserve", Rect2(at.x + float(r[0]), at.y + float(r[1]), float(r[2]), float(r[3])))
		var mark = a.call("lift_mark")
		var s = _store_sub.new()
		s.name = "Store%d%s" % [_stores.size(), d["code"]]
		s.turn = int(d.get("turn", 0))
		s.lib = lib
		s.wings = d.get("wings", [])
		var bad: String = s.stand(a, at, str(d["code"]), _api.resolve_path("stores"), d["rooms"], d["also"], int(a.get("style")))
		if bad != "":
			_api.log_error("%s: %s" % [d["code"], bad])
			s.queue_free()
			continue
		a.call("lift_since", mark, float(d["y"]), [])
		s.settle_at(float(d["y"]))
		_stores.append(s)
		s.lib = {}
		said[str(d.get("id", d["code"]))] = s.notes
	_report["stores"] = said

# the game's own planter sets out our trees in place of its woods and hedges
func _take_trees(n) -> void:
	_planted = true
	if not bool(_api.get_setting("with_trees", true)):
		return
	var p := "res://scripts/world/terrain_props.gd"
	var b = n.get_script()
	var src := 'extends "%s"\n\nvar hometown = null\n\n' % p
	src += _replace(b, "_front_woods", {}, "hometown.plant(self)")
	for k in ["_hedgerows", "_hedgerows_natural", "_lone_trees", "_groves", "_tree_lines", "_woods", "_farm_trees", "_park_trees", "_garden_hedges", "_thickets"]:
		src += _replace(b, k, {}, "pass")
	var sc = _make_sub(p, src)
	if sc == null or not _swap(n, sc):
		_api.log_error("the planter refused our script")
		return
	n.set("hometown", self)
	_report["planter"] = "taken"

# The game tints each near tree through a small fixed table that thousands of trees overrun
# (they turn black). While this map stands its tree shaders use one tint; they go back after it.
const TREE_SHADERS := ["res://shaders/tree_near.gdshader", "res://shaders/tree_foot.gdshader"]
var _tree_code := {}
var _tree_held := []   # or the game would load them afresh, unchanged
func _one_tint(a) -> void:
	for p in TREE_SHADERS:
		var sh = load(p) if ResourceLoader.exists(p) else null
		if not (sh is Shader) or not sh.code.contains("instance uniform") or _tree_code.has(p):
			continue
		_tree_code[p] = sh.code
		_tree_held.append(sh)
		sh.code = sh.code.replace("instance uniform vec4 near_tone = vec4(1.0)", "uniform vec4 near_tone = vec4(1.0, 1.0, 0.8, 1.0)").replace("instance uniform", "uniform")
	(a as Node).tree_exiting.connect(_tints_later, CONNECT_ONE_SHOT)
	(a as Node).tree_exiting.connect(_ground_off, CONNECT_ONE_SHOT)

# not until the trees that share the tint are gone
func _tints_later() -> void:
	var tree := get_tree()
	for i in range(5):
		await tree.process_frame
	if not _active:
		_tints_back()

func _tints_back() -> void:
	for p in _tree_code:
		var sh = load(p)
		if sh is Shader:
			sh.code = _tree_code[p]
	_tree_code.clear()
	_tree_held.clear()

func plant(tp) -> void:
	var broad := [&"oak", &"maple", &"linden", &"birch", &"ash", &"poplar", &"hornbeam", &"oak", &"maple"]
	var n := 0
	for t in _def["trees"]:
		var x := float(t[0])
		var z := float(t[1])
		var h := absi(hash(Vector2(x, z)))
		if n % 200 == 0:
			_breathe()
		tp.call("_put", broad[h % broad.size()], Vector3(x, _ts.gy(x, z), z), float(t[2]), Vector3.ONE)
		n += 1
	_report["trees"] = n
	_api.log_info("trees planted: %d" % n)
