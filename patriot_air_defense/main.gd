extends Node
# Patriot Air Defense: radar towers and Patriot batteries for BLUFOR.
#   fire_net.gd  who may shoot at what (closest linked battery with a round)
#   launcher.gd  the game's missile launcher, taking its targets from the fire net
#   radar.gd     the radar tower, a building of the game's own kind

const ART := "../call_to_defilade/"
const PATRIOT := ART + "assets/packed/patriot.scn"
const RADAR := ART + "assets/radar/radar_station.scn"
const LAUNCH_WAV := ART + "assets/Audio/Patriot/patriot_launch.wav"
const BAKED := deg_to_rad(42.0)          # the model's tubes are drawn already raised by this much
const OK_COL := Color(0.45, 0.85, 1.0, 0.95)
const BAD_COL := Color(0.96, 0.36, 0.30, 0.95)
const GREY := Color(0.62, 0.62, 0.62, 0.9)      # wired up, but no Patriot listens
const NOTE := &"patriot_air_defense_note"
const PICK_R := 9.0
const KIND := &"pad_kind"        # battery, fixed or cmd, kept on the hull itself
const HOME := &"pad_home"
const GUN_RADAR := 210.0   # what a C-RAM sees without any tower
const BURST_R := 35.0      # one missile takes every enemy rocket this near its burst
# Cards on the Buildings tab: what, tool number (the game's own use 0 and up), name, note
const CARDS := [
	["radar", -8711, "RADAR TOWER", "Goes anywhere on the map and watches a small circle. Link it to a Patriot battery."],
	["battery", -8712, "PATRIOT", "Fires at what its linked radar towers see. The closest loaded battery fires first."],
	["spy", -8715, "SPY RADAR", "Big flat-panel radar on a trailer. Sees much further than a tower and links the same way."],
	["cmd", -8716, "COMMAND TRUCK", "Links stationary batteries to the radars. Link the truck to a radar, then the batteries to the truck. Lose it and they go blind."],
	["fixed", -8717, "STATIONARY PATRIOT", "Patriot launcher on a trailer. Cannot move, costs less, and only works through a command truck."],
	["cram", -8714, "C-RAM", "Stands alone anywhere on the map, with its own radar. Shoots down rockets, mortar and artillery shells."],
	["link", -8713, "LINK RADARS", "Links launchers and command trucks to a radar, launchers to a truck, or radars to each other. A Patriot gets every radar on the same chain."],
]

var _api = null
var _net = null
var _Net: GDScript
var _Launcher: GDScript
var _Radar: GDScript
var _Missile: GDScript
var _Stand: GDScript
var _Gun: GDScript
var _Cab: GDScript
var _heights := {}          # ground heights already asked for
var _scuds: Array = []      # weakrefs
var _scene := {}
var _wav: AudioStream = null
var _nodes := {}            # id -> radar or vehicle
var _shots := {}            # contact id -> [weakref missile]
var _mode := ""             # "", link, or what is being placed
var _src: Array = []        # what is being linked: Patriots, or one radar tower
var _drawn := false
var _menu: HBoxContainer    # Link / Unlink over what is picked
var _menu_link: Button
var _menu_cut: Button
var _menu_ids: Array = []   # kept here: the click itself may drop the game's selection
var _held_more: Array = []       # radars picked together with it
var _pull_from := Vector2.INF     # where the game's own selection box began
var _pull := Rect2()              # that box once let go, looked at when the game has done its part
var _pull_wait := 0
var _boxed: Array = []            # radars that were in the box along with a command truck
var _held := -1             # the picked radar tower; the game itself would treat it as a factory
var _unit = null            # the game's own unit card, filled in for a picked C-RAM or tower
var _unit_of := -1
var _unit_t := 0.0
var _menu_trucks: Array = []      # command trucks picked together with launchers
var _drag_from := Vector2.INF     # a box being pulled over launchers while linking
var _drag_to := Vector2.INF
var _drag_at := Vector3.INF       # the ground under where it began
var _frame: Panel
var _once := false          # started from a picked Patriot: done after one link
var _tags: Array = []       # labels over the Patriots
var _t := 0.0
var _layer: CanvasLayer
var _bar: PanelContainer
var _buttons := {}
var _words: Label
var _ring: MeshInstance3D
var _mesh: ImmediateMesh
var _cards := {}            # what -> our button in the game's purchase panel
var _card_tex := {}
var _card_t := 0.0
var _threat := {}           # rocket id -> would it land near us
var log_picks: Array = []
var log_shots: Array = []   # for testing: what was given to whom, and why

func _mod_init(api) -> void:
	_api = api
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100      # after the game has filled its panels
	_Net = _api.load_script("fire_net.gd")
	_Launcher = _api.load_script("launcher.gd")
	_Radar = _api.load_script("radar.gd")
	_Missile = _api.load_script("missile.gd")
	_Stand = _api.load_script("gun.gd")
	_Gun = _api.load_script("cram_gun.gd")
	_Cab = _api.load_script("cab.gd")
	if _Cab == null or _Stand == null or _Gun == null or _Net == null or _Launcher == null or _Radar == null or _Missile == null:
		_api.log_error("a part did not load; air defence is off")
		return
	for p in [PATRIOT, RADAR]:
		if not FileAccess.file_exists(_api.resolve_path(p)):
			_api.log_error("missing model %s: the Call to Defilade folder must be in mods" % p)
			_api.notify("The Call to Defilade mod folder is needed for the models", "warn", 6.0)
			return
	_num("radar_radius", "Radar radius (m)", "How far one radar tower sees.", 220, 60, 800, 10)
	_num("patriot_reach", "Patriot reach (m)", "How far a battery can shoot at what its radars see.", 900, 200, 2500, 50)
	_num("reload", "Reload per missile (s)", "Time to refill one of the four tubes.", 12, 2, 60, 1)
	_num("radar_price", "Radar price (RES)", "Cost of one radar tower.", 240, 0, 2000, 10)
	_num("patriot_price", "Patriot price (RES)", "Cost of one battery.", 600, 0, 3000, 50)
	_num("rocket_keep", "Missiles kept for aircraft", "A Patriot stops firing at rocket artillery when it has this many missiles left.", 1, 0, 3, 1)
	_num("spy_times", "Spy radar range (x tower)", "How much further a spy radar sees than a radar tower.", 2, 1, 5, 0.25)
	_num("spy_price", "Spy radar price (RES)", "Cost of one spy radar.", 700, 0, 3000, 10)
	_num("cmd_price", "Command truck price (RES)", "Cost of one command truck.", 300, 0, 2000, 10)
	_num("fixed_price", "Stationary Patriot price (RES)", "Cost of one stationary battery.", 450, 0, 3000, 10)
	_num("cram_price", "C-RAM price (RES)", "Cost of one C-RAM gun.", 350, 0, 2000, 10)
	_num("cram_cover", "C-RAM cover (m)", "A gun shoots at rockets and shells that would land this close to it.", 110, 40, 250, 5)
	_net = _Net.new()
	_api.register_hotkey("panel", KEY_F5, "Air defense panel", toggle)
	_api.register_quick_button("panel", "Air Defense", "F5", toggle, 45)
	_api.on("match_ended", func(_g): reset())
	_api.on("match_started", func(_g): reset())
	_wav = _api.load_audio(LAUNCH_WAV)
	get_tree().node_added.connect(_on_node)
	_make_ui()
	_take_note()
	_api.log_info("air defense ready: F5 in a match")

func _num(key: String, label: String, what: String, d: float, lo: float, hi: float, step: float) -> void:
	_api.register_setting(key, {"type": "float", "label": label, "description": what, "default": d, "min": lo, "max": hi, "step": step})

func radar_reach(spy: bool) -> float:
	return num("radar_radius") * (num("spy_times") if spy else 1.0)

# By its name: a tower that stood before a reload may still run an older radar.gd.
func _is_spy(id: int) -> bool:
	return is_instance_valid(_nodes.get(id)) and _nodes[id].name.begins_with("SpyRadar")

func spy_model() -> Node3D:
	return _api.load_gltf("spy.glb")

func num(key: String) -> float:
	return float(_api.get_setting(key, 0.0))

func _mod_unload() -> void:
	_api.unregister_quick_button("panel")
	if get_tree().node_added.is_connected(_on_node):
		get_tree().node_added.disconnect(_on_node)
	_leave_note()
	reset()

# Reloading the mods in the middle of a match: what stands, and how it is linked, is handed on.
func _leave_note() -> void:
	if _net == null or _nodes.is_empty() or not _api.is_in_match():
		return
	var rounds := {}
	for id in _nodes:
		if is_instance_valid(_nodes[id]):
			if _net.batteries.has(id) and not _net.is_gun(id):
				rounds[id] = _nodes[id].aad.rounds
	var links := {}
	for b in _net.batteries:
		links[b] = _net.batteries[b].links.keys()
	for b in _net.posts:
		links[b] = _net.posts[b].links.keys()
	var wires := {}
	for a in _net.wires:
		wires[a] = _net.wires[a].keys()
	Engine.set_meta(NOTE, {"rounds": rounds, "links": links, "wires": wires})

func _take_note() -> void:
	var note: Dictionary = Engine.get_meta(NOTE) if Engine.has_meta(NOTE) else {}
	if Engine.has_meta(NOTE):
		Engine.remove_meta(NOTE)
	if not _api.is_in_match():
		return
	_adopt(note.get("rounds", {}))
	for a in note.get("wires", {}):
		for b in note.wires[a]:
			if a < b:
				_net.wire(a, b)
	for b in note.get("links", {}):
		for a in note.links[b]:
			_net.toggle(b, a)

# Takes charge of every tower and Patriot of ours that stands on the map.
func _adopt(rounds: Dictionary) -> void:
	var g = _api.get_game()
	if g == null or not is_instance_valid(g.command) or not is_instance_valid(g.supply):
		return
	for n in g.vehicles:
		if not is_instance_valid(n) or n.dead or n.team != g.command.team:
			continue
		var art = n.get_node_or_null("PatriotArt")
		var id: int = n.get_instance_id()
		if art == null or _nodes.has(id):
			continue
		_fit(n, art)
		_nodes[id] = n
		if n.get_meta(KIND, "battery") == "cmd":
			_net.add_post(id, n.global_position)
			continue
		n.aad.rounds = rounds.get(id, 4)
		_net.add_battery(id, n.global_position, 36.0, num("patriot_reach"), n.aad.rounds)
		_net.batteries[id].fixed = n.get_meta(KIND, "battery") == "fixed"
	for n in g.supply.facilities:
		if not is_instance_valid(n) or not (n.name.begins_with("RadarTower") or n.name.begins_with("SpyRadar") or n.name.begins_with("CramGun")) or n.hp <= 0.0 or n.team != g.command.team or not "ctl" in n:
			continue
		n.ctl = self
		_nodes[n.get_instance_id()] = n
		if n.name.begins_with("CramGun"):
			if is_instance_valid(n.gun):
				n.gun.ctl = self
				_net.add_gun(n.get_instance_id(), n.global_position)
			else:
				_nodes.erase(n.get_instance_id())
			continue
		_net.add_radar(n.get_instance_id(), n.global_position, radar_reach(n.name.begins_with("SpyRadar")))
		_nodes[n.get_instance_id()] = n

func reset() -> void:
	_stop()
	for c in _cards.values():
		if is_instance_valid(c):
			c.queue_free()
	_cards.clear()
	if _bar != null:
		_bar.visible = false
	_clear()
	_held = -1
	_held_more = []
	_boxed = []
	_pull_from = Vector2.INF
	_pull_wait = 0
	if is_instance_valid(_unit):
		_unit.queue_free()
	_unit = null
	_nodes.clear()
	_shots.clear()
	log_shots.clear()
	log_picks.clear()
	_threat.clear()
	_heights.clear()
	_scuds.clear()
	_net = _Net.new()

func scene(path: String) -> PackedScene:
	if not _scene.has(path):
		_scene[path] = ResourceLoader.load(_api.resolve_path(path).simplify_path(), "PackedScene")
	return _scene[path]

# ---- the panel ----

func _make_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 64
	_bar = PanelContainer.new()
	_bar.visible = false
	# low in the middle, clear of the unit cards and the warnings at the top
	_bar.anchor_left = 0.5
	_bar.anchor_right = 0.5
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.offset_top = -150
	_bar.offset_bottom = -110
	_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var row := HBoxContainer.new()
	_bar.add_child(row)
	for b in [["radar", "Radar tower"], ["battery", "Patriot battery"], ["spy", "Spy radar"], ["cmd", "Command truck"], ["fixed", "Stationary Patriot"], ["cram", "C-RAM gun"], ["link", "Link radars"], ["all", "Link everything"]]:
		var n := Button.new()
		n.text = b[1]
		n.focus_mode = Control.FOCUS_NONE
		n.pressed.connect(_pressed.bind(b[0]))
		row.add_child(n)
		_buttons[b[0]] = n
	_layer.add_child(_bar)
	_menu = HBoxContainer.new()
	_menu.visible = false
	_menu_link = _menu_button("Link to radar", _menu_go)
	_menu_cut = _menu_button("Unlink", _menu_unlink)
	_layer.add_child(_menu)
	_frame = Panel.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.visible = false
	var edge := StyleBoxFlat.new()
	edge.bg_color = Color(OK_COL, 0.12)
	edge.border_color = OK_COL
	edge.set_border_width_all(1)
	_frame.add_theme_stylebox_override("panel", edge)
	_layer.add_child(_frame)
	_words = Label.new()
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.add_theme_font_size_override("font_size", 15)
	_words.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_words.add_theme_constant_override("outline_size", 5)
	_words.visible = false
	_layer.add_child(_words)
	_api.add_overlay(_layer)

func _menu_button(text: String, what: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	b.pressed.connect(what)
	for k in [["normal", Color(0.05, 0.08, 0.10, 0.88)], ["hover", Color(0.13, 0.27, 0.34, 0.95)], ["pressed", Color(0.2, 0.4, 0.5, 0.95)]]:
		var look := StyleBoxFlat.new()
		look.bg_color = k[1]
		look.border_color = OK_COL
		look.set_border_width_all(1)
		look.set_corner_radius_all(3)
		look.content_margin_left = 10
		look.content_margin_right = 10
		look.content_margin_top = 4
		look.content_margin_bottom = 4
		b.add_theme_stylebox_override(k[0], look)
	_menu.add_child(b)
	return b

func _menu_go() -> void:
	var ids := _menu_ids.filter(func(id): return _pos_of(id).is_finite())
	var trucks := _menu_trucks.filter(func(id): return _net.posts.has(id))
	if not trucks.is_empty() and lock_reason() == "":      # picked together: nothing left to ask
		_join(ids + _boxed, trucks)
		_pick(trucks + ids)
		return
	if ids.is_empty() or lock_reason() != "":
		return
	if _mode != "link":
		_pressed("link")
	_src = ids
	_once = _net.batteries.has(ids[0])      # a truck or tower goes on linking
	_pick(ids)

func _menu_unlink() -> void:
	for id in _menu_ids if not _menu_ids.is_empty() else _menu_trucks:
		_net.unlink(id)
	_api.notify("Unlinked", "info", 1.6)
	_pick(_menu_trucks + _menu_ids)

# Keeps the pieces picked in the game, so their status stays in view.
func _pick(ids: Array) -> void:
	var c = _api.get_game().command
	var hulls := ids.filter(func(id): return is_instance_valid(_nodes.get(id)) and _nodes[id] is Vehicle).map(func(id): return _nodes[id])
	if not hulls.is_empty():
		c.select_units([], hulls, false)
	elif not ids.is_empty() and is_instance_valid(_nodes.get(ids[0])):
		c.select_units([], [], false)
		_held = ids[0]
		_held_more = ids.slice(1).filter(func(id): return _net.radars.has(id))

# Over the first picked piece, but always on the screen.
func _show_menu(ids: Array) -> void:
	var cam := get_viewport().get_camera_3d()
	if ids.is_empty() or _mode != "" or cam == null:
		_menu.hide()
		return
	_menu_ids = ids.duplicate()
	var tower: bool = _net.radars.has(ids[0])
	_menu_link.text = ("Link this radar" if ids.size() == 1 else "Link %d radars" % ids.size()) if tower else ("Link command truck" if _net.posts.has(ids[0]) else (("Link to command truck" if _net.is_fixed(ids[0]) else "Link to radar") if ids.size() == 1 else "Link " + _who(ids)))
	_menu_trucks = []
	if _net.batteries.has(ids[0]):
		for v in _api.get_game().command.selected_vehicles:
			if is_instance_valid(v) and _net.posts.has(v.get_instance_id()):
				_menu_trucks.append(v.get_instance_id())
	_boxed = _boxed.filter(func(id): return _net.radars.has(id))
	if not _boxed.is_empty() and _menu_trucks.is_empty() and _net.posts.has(ids[0]):
		_menu_trucks = ids.duplicate()
		_menu_ids = []
	if not _menu_trucks.is_empty():
		_menu_link.text = "Link %s to %s" % [_what(_menu_ids + _boxed), "this truck" if _menu_trucks.size() == 1 else "these %d trucks" % _menu_trucks.size()]
	_menu_cut.visible = ids.any(func(id): return _net.has_links(id))
	_menu.reset_size()
	var at := _pos_of(ids[0]) + Vector3.UP * (9.0 if tower else 8.0)
	var p := cam.unproject_position(at) - Vector2(_menu.size.x * 0.5, _menu.size.y + 26.0)
	if tower:      # the game writes its own plate above a building
		p = cam.unproject_position(_pos_of(ids[0])) + Vector2(-_menu.size.x * 0.5, 16.0)
	var room := get_viewport().get_visible_rect().size
	if cam.is_position_behind(at):
		p = room * 0.5
	_menu.position = p.clamp(Vector2(270, 90), (room - _menu.size - Vector2(320, 60)).max(Vector2(270, 90)))
	_menu.show()

func lock_reason() -> String:
	var g = _api.get_game()
	if not _api.is_in_match() or g == null or g.match_over or not is_instance_valid(g.command) or not is_instance_valid(g.arena):
		return "Start a match first"
	if _api.is_online_mp():
		return "Single player only"
	if g.command.spectating:
		return "Not while spectating"
	if Game.faction_of(g.command.team) != Faction.Kind.BLUE:
		return "BLUFOR only"
	return ""

func toggle() -> void:
	if _bar == null:
		return
	var why := lock_reason()
	if why != "":
		_api.notify(why, "warn", 2.0)
		return
	_bar.visible = not _bar.visible
	if not _bar.visible:
		_stop()

func _pressed(what: String) -> void:
	if lock_reason() != "":
		return
	var picked := selected()      # before the game drops the selection
	if what == "all":
		for b in _net.batteries.keys() + _net.posts.keys():
			for r in _net.posts.keys() if _net.is_fixed(b) else _net.radars.keys():
				if not _net.linked(b, r):
					_net.toggle(b, r)
		if _net.posts.is_empty() and _net.batteries.keys().any(func(b): return _net.is_fixed(b)):
			_api.notify("Linked, but stationary Patriots need a command truck", "warn", 3.0)
		else:
			_api.notify("Every radar linked to every battery", "info", 2.0)
		return
	var again := _mode == what
	_stop()
	if not again:
		_api.get_game().command.cancel_build()
		var bb = _buster()
		if bb != null and bb._aiming:
			bb._stop_aim()
		_mode = what
		_card_t = 0.0
		if what == "link":
			_src = picked
		_words.visible = true

func _stop() -> void:
	_mode = ""
	_card_t = 0.0
	_src = []
	_once = false
	_end_drag()
	if _words != null:
		_words.visible = false
	if _mesh != null:
		_mesh.clear_surfaces()

func _price(what: String) -> float:
	var g = _api.get_game()
	if bool(g.command.free_strikes) or bool(g.free_strikes()):
		return 0.0
	return num({"radar": "radar_price", "battery": "patriot_price"}.get(what, what + "_price"))

func why_not(what: String, at: Vector3) -> String:
	var why := lock_reason()
	if why != "":
		return why
	var g = _api.get_game()
	if not at.is_finite() or absf(at.x) > g.arena.half or absf(at.z) > g.arena.half:
		return "Off the map"
	for id in _nodes:
		if is_instance_valid(_nodes[id]) and _net.flat(_nodes[id].global_position, at) < 10.0:
			return "Too close to another one"
	if not clear_ground(g, at):
		return "Needs open, level ground"
	if is_instance_valid(g.supply) and g.supply.balance(g.command.team, g.command.force) < _price(what):
		return "Needs %d RES" % int(_price(what))
	return ""

func _over_ui() -> bool:
	var c := get_viewport().gui_get_hovered_control()
	return c != null and c.mouse_filter == Control.MOUSE_FILTER_STOP

func _input(e: InputEvent) -> void:
	if _mode == "":
		_pick_input(e)
		return
	if e is InputEventMouseMotion:
		if _drag_from.is_finite():
			_drag_to = e.position
		return
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		_stop()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and _drag_from.is_finite():
		# linking acts on release, wherever that is: a click, or a box pulled over launchers
		get_viewport().set_input_as_handled()
		var box := Rect2(_drag_from, e.position - _drag_from).abs()
		var at := _drag_at
		_end_drag()
		if maxf(box.size.x, box.size.y) > 12.0:
			box_link(box, e.shift_pressed)
		else:
			click(at, e.shift_pressed)
	elif e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] \
			and (not _over_ui() or (e.button_index == MOUSE_BUTTON_RIGHT and _over_card())):
		get_viewport().set_input_as_handled()
		if not e.pressed:
			return
		if e.button_index == MOUSE_BUTTON_RIGHT:
			if _drag_from.is_finite():
				_end_drag()
			elif not _src.is_empty():
				_src = []
			else:
				_stop()
			return
		if _mode == "link":
			_drag_from = e.position
			_drag_to = e.position
			_drag_at = _api.get_game().command._ground_under_mouse()
			return
		click(_api.get_game().command._ground_under_mouse(), e.shift_pressed)

# Picking radars. The game takes one building at a time, reads a shift-click as an order and
# leaves buildings out of its selection box, so several radars are picked here.
func _pick_input(e: InputEvent) -> void:
	if e is InputEventKey:
		if _held >= 0 and e.pressed and e.keycode == KEY_ESCAPE:
			_held = -1
			get_viewport().set_input_as_handled()
		return
	if not e is InputEventMouseButton or not e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	if e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		if _pull_from.is_finite():
			_pull = Rect2(_pull_from, e.position - _pull_from).abs()
			_pull_from = Vector2.INF
			_pull_wait = 3 if maxf(_pull.size.x, _pull.size.y) > 12.0 else 0
		return
	if not e.pressed or _over_ui() or lock_reason() != "":
		return
	if e.button_index == MOUSE_BUTTON_LEFT and e.shift_pressed and _shift_pick():
		get_viewport().set_input_as_handled()
		return
	_boxed = []
	if not e.shift_pressed:
		_held = -1      # a click elsewhere lets go; the game picks the next thing itself
	if e.button_index == MOUSE_BUTTON_LEFT:
		_pull_from = e.position

# Shift-click on a radar: one more, or one less. False when it was not on a radar of ours.
func _shift_pick() -> bool:
	var c = _api.get_game().command
	var units: bool = not c.selected_vehicles.is_empty() or not c.selected_men.is_empty()
	var id := -1
	var under = c._facility_under_mouse()
	if is_instance_valid(under):
		id = under.get_instance_id()
	if not _net.radars.has(id):
		if units:
			return false      # shift beside a radar with units picked is an order to them
		id = nearest(c._ground_under_mouse(), _net.radars)
	if id < 0:
		return false
	if c.selected_vehicles.any(func(v): return is_instance_valid(v) and _net.posts.has(v.get_instance_id())):
		if _boxed.has(id):      # with a command truck picked, radars are gathered beside it
			_boxed.erase(id)
		else:
			_boxed.append(id)
		return true
	if units:
		c.select_units([], [], false)
	var all: Array = [] if units or not _net.radars.has(_held) else ([_held] + _held_more).filter(func(x): return _net.radars.has(x))
	if all.has(id):
		all.erase(id)
	else:
		all.append(id)
	_hold(all)
	return true

func _hold(ids: Array) -> void:
	_held = ids[0] if not ids.is_empty() else -1
	_held_more = ids.slice(1)

# After the game's own box: if it took no units, the radars in it are picked. If it took a
# command truck, they are kept beside it for its link button.
func _after_pull() -> void:
	var c = _api.get_game().command
	var radars: Array = _in_box(_pull).radars
	if radars.is_empty():
		return
	if c.selected_vehicles.is_empty() and c.selected_men.is_empty():
		_hold(radars)
	elif c.selected_vehicles.any(func(v): return is_instance_valid(v) and _net.posts.has(v.get_instance_id())):
		_boxed = radars

func _end_drag() -> void:
	_drag_from = Vector2.INF
	if _frame != null:
		_frame.hide()

# What stands inside this box on the screen. C-RAMs count only when there is no Patriot in it.
func _in_box(box: Rect2) -> Dictionary:
	var out := {"launchers": [], "radars": [], "trucks": []}
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return out
	var inside := func(id) -> bool:
		var p: Vector3 = _pos_of(id) + Vector3.UP * 1.5
		return not cam.is_position_behind(p) and box.has_point(cam.unproject_position(p))
	var all: Array = _net.batteries.keys().filter(inside)
	var patriots: Array = all.filter(func(b): return not _net.is_gun(b))
	out.launchers = patriots if not patriots.is_empty() else all
	out.radars = _net.radars.keys().filter(inside)
	out.trucks = _net.posts.keys().filter(inside)
	return out

# With a truck or radar at the start, everything in the box that can be linked to it is linked.
# With launchers at the start the box picks launchers, or links to the trucks and radars in it.
func box_link(box: Rect2, more := false) -> void:
	var f := _in_box(box)
	var kind := ""
	if not _src.is_empty():
		kind = "launchers" if _net.batteries.has(_src[0]) else ("radars" if _net.radars.has(_src[0]) else "trucks")
	if kind == "" or (kind == "launchers" and not f.launchers.is_empty()) or (kind == "radars" and more):
		if kind == "":
			# a mixed box means what there is most of
			kind = "launchers" if not f.launchers.is_empty() and f.launchers.size() >= f.radars.size() else ("radars" if not f.radars.is_empty() else "trucks")
		var ids: Array = f[kind]
		if ids.is_empty():
			return
		if more:
			for id in _src:
				if not ids.has(id):
					ids.append(id)
		_src = ids
		return
	var others: Array = f.trucks + f.radars
	if kind == "trucks":
		others = f.launchers + f.radars
	elif kind == "radars":
		others = f.launchers + f.trucks + f.radars.filter(func(id): return not _src.has(id))
	if not others.is_empty():
		_join(others, _src)

# Is there a link between these two already, whichever way round it is kept?
func _tied(a: int, b: int) -> bool:
	return _net.linked(a, b) or _net.linked(b, a) or _net.wires.get(a, {}).has(b)

# Links the two if they go together at all. Never parts them.
func _tie(a: int, b: int) -> bool:
	if a == b:
		return false
	if _tied(a, b):
		return true
	if _net.radars.has(a) and _net.radars.has(b):
		return _net.wire(a, b)
	return _net.toggle(a, b) or _net.toggle(b, a)

# Links every one of these to every one of those. Never parts any: that takes a click.
func _join(ids: Array, to: Array) -> void:
	# radars among themselves: all to the first one, not each to each
	var ends := func(i) -> Array: return to.slice(0, 1) if _net.radars.has(i) and _net.radars.has(to[0]) else to
	var fresh: int = ids.filter(func(i): return ends.call(i).any(func(x): return not _tied(i, x))).size()
	var fit: Array = ids.filter(func(i): return ends.call(i).map(func(x): return _tie(i, x)).has(true))
	if fit.is_empty():
		_api.notify("A stationary Patriot links to a command truck, not to a radar", "warn", 3.0)
		return
	var words := "%s linked to %s" % [_what(fit), _what(to)]
	if fresh == 0:
		words = "%s already linked to %s" % [_what(fit), _what(to)]
	if fit.size() < ids.size():
		words += " (stationary ones need a command truck)"
	_api.notify(words, "info", 2.6)

# "5 Patriots, 2 radars", for any mix.
func _what(ids: Array) -> String:
	var out: Array = []
	var launchers: Array = ids.filter(func(id): return _net.batteries.has(id))
	if not launchers.is_empty():
		out.append(_who(launchers))
	for k in [["command truck", _net.posts], ["radar", _net.radars]]:
		var n: int = ids.filter(func(id): return k[1].has(id)).size()
		if n > 0:
			out.append("1 %s" % k[0] if n == 1 else "%d %ss" % [n, k[0]])
	return ", ".join(out)

func _over_card() -> bool:
	return _cards.values().has(get_viewport().gui_get_hovered_control())

func nearest(at: Vector3, pool: Dictionary) -> int:
	var best := -1
	var d := PICK_R
	for id in pool:
		var x: float = _net.flat(pool[id].pos, at)
		if x < d:
			d = x
			best = id
	return best

# Our own pieces that are picked in the game: Patriots, or else a radar tower.
func selected() -> Array:
	var g = _api.get_game()
	if g == null or not is_instance_valid(g.command):
		return []
	var out: Array = []
	for v in g.command.selected_vehicles:
		if is_instance_valid(v) and _net.batteries.has(v.get_instance_id()):
			out.append(v.get_instance_id())
	if out.is_empty():
		for v in g.command.selected_vehicles:
			if is_instance_valid(v) and _net.posts.has(v.get_instance_id()):
				out.append(v.get_instance_id())
		if not out.is_empty():
			return out
	if out.is_empty() and _pos_of(_held).is_finite():
		out.append(_held)
		if _net.radars.has(_held):
			out.append_array(_held_more.filter(func(id): return id != _held and _net.radars.has(id)))
	return out

# A tower picked in the game becomes ours to hold: no factory plate, no rally point.
func _hold_tower() -> void:
	var c = _api.get_game().command
	if is_instance_valid(c.selected_facility):
		var id: int = c.selected_facility.get_instance_id()
		_held = -1
		_held_more = []
		if _net.radars.has(id) or _net.is_gun(id):
			_held = id
			c.selected_facility = null
	elif _held >= 0 and (not _pos_of(_held).is_finite() or not c.selected_vehicles.is_empty() or not c.selected_men.is_empty()):
		_held = -1

# The game's own panels know these hulls as a FLAKPANZER and the towers as a FACTORY.
func _rename() -> void:
	var c = _api.get_game().command
	var dos = c.get("_dossier")
	if is_instance_valid(dos):
		var card = dos.get("_hull_card")
		if is_instance_valid(card) and card.vm is Dictionary:
			var photo = card._photo
			var id: int = int(card.vm.get("id", 0))
			if _net.batteries.has(id) or _net.posts.has(id):
				var post: bool = _net.posts.has(id)
				var pic := _card_picture("cmd" if post else ("fixed" if _net.is_fixed(id) else "battery"))
				if card.vm.get("name") != _title(id):
					card.vm["name"] = _title(id)
					card.vm["kicker"] = ["LINKS LAUNCHERS TO RADARS" if post else "LONG-RANGE AIR DEFENCE"]
					if post:
						card.vm["arms"] = []
					card.queue_redraw()
					card._face.queue_redraw()
				if is_instance_valid(photo) and pic != null and photo.tex != pic:
					photo.set_picture(pic)
			elif is_instance_valid(photo) and photo.tex != null and _card_tex.values().has(photo.tex):
				photo.set_picture(card.vm.get("photo"))
		var list = dos.get("_roster")
		if is_instance_valid(list) and "rows" in list:
			for row in list.rows:
				if row is Dictionary and row.get("hull", false) and is_instance_valid(row.get("body")) \
						and (_net.batteries.has(row.body.get_instance_id()) or _net.posts.has(row.body.get_instance_id())) and row.name != _title(row.body.get_instance_id()):
					row["name"] = _title(row.body.get_instance_id())
					list.queue_redraw()
	var plate = c.get("_hover_plate")
	if is_instance_valid(plate) and is_instance_valid(plate._target):
		var id: int = plate._target.get_instance_id()
		if (_net.posts.has(id) or (_net.batteries.has(id) and not _net.is_gun(id))) and plate.title != _title(id):
			plate.title = _title(id)
			plate._panel.queue_redraw()
		elif (_net.radars.has(id) or _net.is_gun(id)) and plate.title != _title(id):
			plate.title = _title(id)
			for i in range(plate.rows.size() - 1, -1, -1):
				if plate.rows[i].l == "RALLY POINT":
					plate.rows.remove_at(i)
				elif plate.rows[i].l == "PRODUCTION":
					plate.rows[i].l = "RADARS" if _net.is_gun(id) else "LINKED"
					plate.rows[i].v = str(_net.network(id).size()) if _net.is_gun(id) else _listeners(id)
			plate._layout()
			plate._panel.queue_redraw()

# ---- the unit card of a building of ours ----

func _tend_unit_card(dt: float) -> void:
	var id: int = _held if _mode == "" and _pos_of(_held).is_finite() and is_instance_valid(_nodes.get(_held)) else -1
	if id < 0:
		_drop_unit_card()
		return
	if not is_instance_valid(_unit):
		var dos = _api.get_game().command.get("_dossier")
		var like = dos.get("_hull_card") if is_instance_valid(dos) else null
		if not is_instance_valid(like):
			return
		_unit = like.get_script().new()
		_layer.add_child(_unit)
		if _unit.has_signal(&"watch"):
			_unit.watch.connect(_look_at_held)
		_unit_of = -1
	_unit_t -= dt
	if id != _unit_of or _unit_t <= 0.0:
		_unit_t = 0.1
		_unit.show_hull(_unit_facts(id))
		if id != _unit_of:
			_unit_of = id
			_unit.arrive()
	_unit.step(dt)
	_unit.show()
	var room := get_viewport().get_visible_rect().size
	_unit.position = Vector2(8.0, room.y - _unit.size.y - 50.0)      # above the game's line with the men

func _drop_unit_card() -> void:
	_unit_of = -1
	if is_instance_valid(_unit):
		_unit.hide()

func _look_at_held(_a = null, _b = null) -> void:
	var at := _pos_of(_held)
	var pivot = _api.get_game().get_node_or_null("CamPivot")
	if at.is_finite() and pivot != null:
		pivot.position = Vector3(at.x, pivot.position.y, at.z)

# What the card says, in the shape the game's own card wants it.
func _unit_facts(id: int) -> Dictionary:
	var n = _nodes[id]
	var vm := {"id": id, "kind": Vehicle.Kind.SAM, "faction": 0, "air": false, "hp": clampf(n.hp / Facility.max_hp(), 0.0, 1.0), "hp_word": "HEALTH",
		"plan": {}, "harm": [], "arms": [], "crew": [], "nick": "", "lead_air": false, "reverse": true, "watching": false, "sheet": false, "sheet_open": false, "tone": 0,
		"rearm": {"phase": 0, "frac": 0.0, "left": 0.0, "at": 0, "why": 0, "have": 0, "need": 0}}
	if _net.is_gun(id):
		var gun = n.gun
		var loading: bool = gun._reload_t > 0.0
		vm.merge({"name": "C-RAM", "kicker": ["ROCKET DEFENCE"], "photo": _card_picture("cram"),
			"stats": [[str(gun.kills), "SHOT DOWN"], [str(_net.network(id).size()), "RADARS"]],
			"arms": [{"word": "AMMO  %d / %d" % [gun.rounds, gun.MAG], "arm": 1, "changing": loading,
				"frac": clampf(1.0 - gun._reload_t / gun.RELOAD if loading else float(gun.rounds) / gun.MAG, 0.0, 1.0)}],
			"word": "RELOADING, %d S" % ceili(gun._reload_t) if loading else ("FIRING" if gun._firing else ("TRACKING" if gun.target != null else "READY"))}, true)
	else:
		var users := 0
		for b in _net.batteries:
			if _net.network(b).has(id):
				users += 1
		vm.merge({"name": _title(id), "kicker": ["LONG-RANGE RADAR" if _is_spy(id) else "AIR SEARCH RADAR"], "photo": _card_picture("spy" if _is_spy(id) else "radar"),
			"stats": [[str(_net.chain([id]).size()), "IN CHAIN"], [str(users), "LAUNCHERS"]], "word": "SEARCHING"}, true)
	return vm

# Who gets this tower's picture, in words; empty when nobody does.
func _listeners(radar: int) -> String:
	var n := [0, 0]
	for b in _net.batteries:
		if _net.network(b).has(radar):
			n[int(_net.batteries[b].gun)] += 1
	var out: Array = []
	if n[0] > 0:
		out.append("1 PATRIOT" if n[0] == 1 else "%d PATRIOTS" % n[0])
	if n[1] > 0:
		out.append("%d C-RAM" % n[1])
	var trucks: int = _net.posts.keys().filter(func(p): return _net.network(p).has(radar)).size()
	if trucks > 0:
		out.append("1 COMMAND TRUCK" if trucks == 1 else "%d COMMAND TRUCKS" % trucks)
	return "NOBODY" if out.is_empty() else ", ".join(out)

func _title(id: int) -> String:
	if _net.radars.has(id):
		return "SPY RADAR" if _is_spy(id) else "RADAR TOWER"
	if _net.posts.has(id):
		return "COMMAND TRUCK"
	return "C-RAM" if _net.is_gun(id) else ("STATIONARY PATRIOT" if _net.is_fixed(id) else "PATRIOT")

func _who(ids: Array) -> String:
	if ids.size() == 1 and _net.posts.has(ids[0]):
		return "Command truck"
	var guns: int = ids.filter(func(id): return _net.is_gun(id)).size()
	if guns == ids.size():
		return "C-RAM" if guns == 1 else "%d C-RAM guns" % guns
	if guns == 0:
		return "Patriot" if ids.size() == 1 else "%d Patriots" % ids.size()
	return "%d launchers" % ids.size()

func _towers(n: int) -> String:
	return "1 radar" if n == 1 else "%d radars" % n

func _link_click(at: Vector3, more: bool) -> void:
	var hit := -1
	var d := INF
	for pool in [_net.batteries, _net.radars, _net.posts]:
		var id := nearest(at, pool)
		if id >= 0 and _net.flat(pool[id].pos, at) < d:
			d = _net.flat(pool[id].pos, at)
			hit = id
	if hit < 0:
		return
	if _src.is_empty():
		_src = [hit]
		return
	if _src == [hit]:
		if more or not _net.batteries.has(hit):      # a double click on a launcher keeps it
			_src = []
		return
	var first: int = _src[0]
	if _net.radars.has(first) and (_src.size() > 1 or (more and _net.radars.has(hit))):
		if more and _net.radars.has(hit):      # one more radar, or one less
			if _src.has(hit):
				_src.erase(hit)
			else:
				_src.append(hit)
		else:
			_join(_src.filter(func(id): return id != hit), [hit])
		return
	if _net.posts.has(first) and _src.size() > 1 and not _net.posts.has(hit):      # several trucks: each gets it
		_join([hit], _src)
		return
	if _net.batteries.has(hit):
		if _net.batteries.has(first):      # Patriot after Patriot: another start, or one more
			if not more:
				_src = [hit]
			elif _src.has(hit):
				_src.erase(hit)
			else:
				_src.append(hit)
		else:
			_say_link([hit], first)
	elif _net.batteries.has(first):
		var ids := _src
		if _say_link(ids, hit) and _once and not more:
			_stop()
			_pick(ids)
	elif _net.posts.has(first) and _net.posts.has(hit):
		_src = [hit]
	elif _net.posts.has(first):
		_say_link([first], hit)
	elif _net.posts.has(hit):
		_say_link([hit], first)
	else:
		var on: bool = _net.wire(first, hit)
		if on:
			_api.notify("Radars linked: %s on this chain" % _towers(_net.chain([hit]).size()), "info", 1.8)
			_src = [hit]      # so the next click carries the chain on
		else:
			_api.notify("Radars unlinked", "info", 1.8)

# Links or parts, and says what came of it. False when these cannot be linked at all.
func _say_link(ids: Array, to: int) -> bool:
	var fit: Array = ids.filter(func(i): return _net.can_link(i, to))
	if fit.is_empty():
		_api.notify("A stationary Patriot links to a command truck, not to a radar", "warn", 3.0)
		return false
	var on: bool = _net.link_all(fit, to)
	var what := "the command truck" if _net.posts.has(to) else "this radar"
	var words := "%s unlinked from %s" % [_who(fit), what]
	if on:
		words = "%s linked to %s: %s" % [_who(fit), what, _towers(_net.network(fit[0]).size())]
	if fit.size() < ids.size():
		words += " (stationary ones need a command truck)"
	_api.notify(words, "info", 2.2)
	return true

func click(at: Vector3, keep := false) -> void:
	if _mode == "link":
		_link_click(at, keep)
		return
	if _mode == "":
		return
	var what := _mode
	var why := why_not(what, at)
	if why == "":
		why = place(what, at)
	if why != "":
		_api.notify(why, "warn", 2.0)
	elif not keep:
		_stop()

# ---- the cards in the purchase panel ----
# The panel frees its cards whenever it changes tab, so ours are put back when missing.

func _tend_cards() -> void:
	var g = _api.get_game()
	if g == null or not is_instance_valid(g.command):
		return
	var bar = g.command.get_node_or_null("RtsSidebar")
	if bar == null or not is_instance_valid(bar._grid):
		return
	var beside = null      # any card of the game's own on this tab, for its looks
	if lock_reason() == "" and int(bar._category) == RtsSidebar.CAT_BUILDINGS:
		for c in bar._cards.values():
			if is_instance_valid(c) and not c.is_queued_for_deletion() and c.get_parent() == bar._grid:
				beside = c
	if beside == null:
		for c in _cards.values():
			if is_instance_valid(c):
				c.hide()
		return
	for k in CARDS:
		var what: String = k[0]
		var card = _cards.get(what)
		if not is_instance_valid(card) or card.is_queued_for_deletion() or card.get_parent() != bar._grid:
			card = beside.get_script().new()
			card.name = "AirDefense_" + what
			card.initialise(bar._look)
			card.pressed.connect(_pressed.bind(what))
			bar._grid.add_child(card)
			_cards[what] = card
		var cost := 0 if what == "link" else int(_price(what))
		var why := ""
		if what == "link":
			if _net.radars.is_empty() and (_net.posts.is_empty() or _net.batteries.is_empty()):
				why = "NEEDS A RADAR"
			elif _net.batteries.is_empty() and _net.posts.is_empty() and _net.radars.size() < 2:
				why = "NEEDS A LAUNCHER"
		elif cost > 0 and is_instance_valid(g.supply) and g.supply.balance(g.command.team, g.command.force) < cost:
			why = "NEEDS %d RES" % cost
		card.show()
		card.custom_minimum_size = beside.custom_minimum_size
		card.tooltip_text = beside.tooltip_text
		card.short_supply = what != "link" and why != ""
		card.update_view({"tool": k[1], "name": k[2], "cost": cost, "was": cost, "cat": RtsSidebar.CAT_BUILDINGS, "note": k[3],
			"ok": why == "" or _mode == what, "why": why, "roll": "", "current": _mode == what, "keep": true},
			_card_picture(what), {"count": 0, "front": false, "running": false, "progress": 0.0, "seconds": 0, "rate": 0.0}, false)

# The panel sizes itself for the game's cards alone; give ours their row while there is room.
func _make_room() -> void:
	var card = _cards.get("link")
	var g = _api.get_game()
	if not is_instance_valid(card) or not card.is_visible_in_tree() or g == null or not is_instance_valid(g.command):
		return
	var bar = g.command.get_node_or_null("RtsSidebar")
	if bar == null or not is_instance_valid(bar._bay) or not is_instance_valid(bar._column) or int(bar._category) != RtsSidebar.CAT_BUILDINGS:
		return
	var want: float = minf(bar._grid.get_combined_minimum_size().y + 20.0, bar._column.size.y - bar._bay.position.y - 8.0)
	if bar._bay.custom_minimum_size.y < want - 0.5:
		bar._bay.custom_minimum_size.y = want

func _card_picture(what: String) -> Texture2D:
	if not _card_tex.has(what):
		var im := Image.load_from_file(_api.resolve_path("card_%s.png" % {"battery": "patriot"}.get(what, what)))
		if im != null:
			im.generate_mipmaps()
			_card_tex[what] = ImageTexture.create_from_image(im)
		else:
			_card_tex[what] = null
	return _card_tex[what]

func _buster():
	var m = _api.get_se().mods.get("bunker_buster", {}).get("instance")
	return m if is_instance_valid(m) and "_aiming" in m else null

# Something else was picked while ours was active.
func _other_aim(c) -> bool:
	var bb = _buster()
	return c.jdam_aiming() or c.jet_aiming() or c.airstrike_active() or bool(c.get("build_mode")) or (bb != null and bb._aiming)

# ---- placing ----

func place(what: String, at: Vector3) -> String:
	var g = _api.get_game()
	var team: int = g.command.team
	var force: int = g.command.force
	var cost := _price(what)
	at.y = ground(at)
	if cost > 0.0 and is_instance_valid(g.supply) and not g.supply.spend(team, cost, force):
		return "Needs %d RES" % int(cost)
	var n: Node3D = _place_hull(g, team, at, what) if what in ["battery", "fixed", "cmd"] else _place_building(g, team, force, at, what)
	if n == null:
		if cost > 0.0 and is_instance_valid(g.supply):
			g.supply.credit(team, cost, force)
		return "Could not be placed here"
	_nodes[n.get_instance_id()] = n
	if what in ["radar", "spy"]:
		_net.add_radar(n.get_instance_id(), at, radar_reach(what == "spy"))
	elif what == "cmd":
		_net.add_post(n.get_instance_id(), at)
	elif what == "cram":
		_net.add_gun(n.get_instance_id(), at)
	else:
		_net.add_battery(n.get_instance_id(), at, 36.0, num("patriot_reach"), 4)
		_net.batteries[n.get_instance_id()].fixed = what == "fixed"
	return ""

func _place_building(g, team: int, force: int, at: Vector3, what: String) -> Node3D:
	var net = g.supply
	if not is_instance_valid(net):
		return null
	var r = (_Stand if what == "cram" else _Radar).new()
	if what == "spy":
		r.spy = true
	r.ctl = self
	r.name = {"radar": "RadarTower", "spy": "SpyRadar", "cram": "CramGun"}[what]
	r.force = force
	net.add_child(r, true)
	r.host = Facility.host_for(g, at, team, 99999.0, force)
	# the game's tables have no entry for a radar; counted from the end this is the factory's
	r.setup(g, net, team, Facility.Kind.FACTORY - Facility.PAD.size(), at)
	r.auto = false
	net.facilities.append(r)
	net._forget_tops()
	if not r.built:
		r._raise(false)
	if what == "cram":
		r.arm(_Gun, g)
	return r

func _place_hull(g, team: int, at: Vector3, what: String) -> Node3D:
	var hull = g.spawn_rts_vehicle(team, at, Vehicle.Kind.SAM)
	if not is_instance_valid(hull):
		return null
	var old = hull.get_node_or_null("Model")
	if old != null:
		for m in old.find_children("*", "VisualInstance3D", true, false):
			m.layers = 0
	var art: Node3D = scene(PATRIOT).instantiate()
	art.name = "PatriotArt"
	if what == "fixed":       # the launcher off the truck, on a trailer bed
		art.find_child("Hull", true, false).mesh = null
		art.find_child("Gear", true, false).free()
		art.add_child(_api.load_gltf("bed.glb"))
	elif what == "cmd":       # the truck with a cabin instead of the launcher
		art.find_child("Turret", true, false).free()
		art.add_child(_api.load_gltf("cabin.glb"))
	hull.add_child(art)
	hull.set_meta(KIND, what)
	hull.set_meta(HOME, hull.global_transform)
	_fit(hull, art)
	return hull

func _fit(hull, art: Node3D) -> void:
	var cab: bool = hull.get_meta(KIND, "battery") == "cmd"
	var sam = (_Cab if cab else _Launcher).new()
	sam.ctl = self
	sam.veh = hull
	sam.game = hull.game
	sam.spec = _Launcher.PATRIOT.duplicate(true)
	if cab:
		sam.rounds = 4      # counts as full, so nobody tries to rearm it
		sam.state = AirDefence.State.SEARCH
		# game code may look at these on any air defence hull; here they are one bare marker
		var eye := Marker3D.new()
		eye.position = Vector3(0, 4, 2.5)
		art.add_child(eye)
		sam._turret = eye
		sam._elev = eye
		sam._radar = eye
		sam._tracker = eye
		sam._tubes.assign([eye])
	else:
		var turret: Node3D = art.find_child("Turret", true, false)
		var cradle: Node3D = art.find_child("Launcher", true, false)
		var tubes: Array[Marker3D] = []
		for i in 4:
			var t := Marker3D.new()
			art.find_child("Muzzle_0%d" % (i + 1), true, false).add_child(t)
			tubes.append(t)
		var eye := Marker3D.new()
		eye.position = Vector3(0, 2, -1)
		turret.add_child(eye)
		sam.spec["reach"] = num("patriot_reach")
		sam.spec["search"] = num("patriot_reach") + 300.0
		sam.fill_time = num("reload")
		sam.rounds = 4
		sam.state = AirDefence.State.SEARCH
		sam._turret = turret
		sam._elev = cradle
		sam._radar = eye
		sam._tracker = eye
		sam._tubes.assign(tubes)
		sam._pitch = BAKED
	var old = hull.aad
	if is_instance_valid(old):
		if old.get_parent() != null:
			old.get_parent().remove_child(old)
		old.queue_free()
	sam.name = "AirDefence"
	hull.add_child(sam)
	hull.aad = sam
	if is_instance_valid(hull._shape) and hull._shape.shape is BoxShape3D:
		hull._shape.shape = hull._shape.shape.duplicate()
		hull._shape.shape.size = Vector3(3.6, 2.7, 9.4)
		hull._shape.position = Vector3(0, 1.85, 0)

# Level and with nothing standing on it, by rays from above.
func clear_ground(g, at: Vector3) -> bool:
	var space = g.get_world_3d().direct_space_state
	var lo := INF
	var hi := -INF
	for o in [Vector3.ZERO, Vector3(4, 0, 4), Vector3(-4, 0, 4), Vector3(4, 0, -4), Vector3(-4, 0, -4)]:
		var p: Vector3 = at + o
		var y: float = ground(p)
		lo = minf(lo, y)
		hi = maxf(hi, y)
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 60.0, p.z), Vector3(p.x, y - 1.0, p.z), Soldier.LAYER_WORLD | Soldier.LAYER_ROOF)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty() and hit.position.y > y + 0.8:
			return false
	return hi - lo < 2.0

func ground(p: Vector3) -> float:
	var k := Vector2i(roundi(p.x), roundi(p.z))
	if not _heights.has(k):
		_heights[k] = JdamBomb.ground_at(_api.get_game(), p)
	return _heights[k]

func flat(a: Vector3, b: Vector3) -> float:
	return _net.flat(a, b)

# A C-RAM has a radar of its own; linked towers let it start on a target further out.
func gun_sees(gun, at: Vector3) -> bool:
	if _net.flat(gun.foot, at) <= GUN_RADAR:
		return true
	var net: Dictionary = _net.network(gun.fob.get_instance_id())
	return not net.is_empty() and _net.seen_by(at).any(func(r): return net.has(r))

# One gun to a rocket: the closest one that is loaded and free.
func gun_turn(gun, t) -> bool:
	var at := CramPrey.centre(t)
	var d: float = gun.foot.distance_to(at)
	for id in _net.batteries:
		if not _net.batteries[id].gun or not is_instance_valid(_nodes.get(id)):
			continue
		var other = _nodes[id].gun
		if other == gun or not is_instance_valid(other) or other.wrecked:
			continue
		if other.target != null and is_same(other.target, t):
			return false
		if other.target == null and other.loaded() and other.foot.distance_to(at) < d and other.covers(t):
			return false
	return true

func new_missile():
	var m = _Missile.new()
	m.ctl = self
	return m

func _on_node(n: Node) -> void:
	if not _nodes.is_empty() and n is ScudMissile:
		_scuds.append(weakref(n))

# ---- the fight ----

# Seconds until a Scud comes over the top; a dive lasts only about two seconds, so the
# radars call it a little before that.
func to_dive(c) -> float:
	return maxf(0.0, c.t_fly - ScudMissile.DIVE_S - c.s)

# About how long a missile needs for this distance.
func flight(d: float) -> float:
	return sqrt(maxf(d, 0.0) / 80.0) if d < 135.0 else 1.3 + (d - 135.0) / 205.0

# A rocket of the enemy's rocket artillery.
func is_rocket(c) -> bool:
	return is_instance_valid(c) and not c is ScudMissile and not c is Vehicle and c is Node3D and CramPrey.what(c) == CramPrey.What.ROCKET

# Can a missile that leaves in `wait` seconds still meet this rocket well above the ground?
func in_time(c, from: Vector3, wait: float) -> bool:
	var p := CramPrey.centre(c)
	var s := wait + flight(from.distance_to(p))
	var to := p + CramPrey.velocity(c) * s + Vector3.DOWN * 0.5 * CramPrey.gravity(c) * s * s
	return to.y > ground(to) + 12.0

# Does it come down near anything of ours? Its path is fixed, so one look is enough.
func threat(g, id: int, spot: Vector3) -> bool:
	if not _threat.has(id):
		if _threat.size() > 400:
			_threat.clear()
		var near := func(n) -> bool:
			return is_instance_valid(n) and n.team == g.command.team and _net.flat(n.global_position, spot) < 45.0
		_threat[id] = _nodes.values().any(near) or g.supply.facilities.any(near) \
			or g.vehicles.any(func(v): return near.call(v) and not v.dead) or g.soldiers.any(func(s): return near.call(s) and not s.dead)
	return _threat[id]

# Where a missile that still needs its time to get there will find the Scud.
func meet(c, from: Vector3, speed := 0.0) -> Vector3:
	if not c is ScudMissile:
		var p := CramPrey.centre(c)
		var v := CramPrey.velocity(c)
		var g := CramPrey.gravity(c)
		var to := p
		for i in 4:
			var far := from.distance_to(to)
			var s: float = far / speed if speed > 60.0 else flight(far)
			to = p + v * s + Vector3.DOWN * 0.5 * g * s * s
		return to
	var top: float = c.t_fly - ScudMissile.DIVE_S
	var at: Vector3 = c.dive_start()
	for i in 4:
		var d := from.distance_to(at)
		at = c._dive_at(clampf(c.s + (d / speed if speed > 60.0 else flight(d)), top + 0.02, c.t_fly - 0.02))
	return at

func contact_at(c) -> Vector3:
	if c is ScudMissile:
		return c.dive_point() if c.in_dive() else c.dive_start()
	if is_rocket(c):
		return CramPrey.centre(c)
	return c.air_centre() if c.has_method(&"air_centre") else c.global_position

func contact_v(c) -> Vector3:
	if c is ScudMissile:
		return c.dive_velocity() if c.in_dive() else Vector3.ZERO
	if is_rocket(c):
		return CramPrey.velocity(c)
	return AirTarget.velocity(c)

func alive(c) -> bool:
	if not is_instance_valid(c) or c.is_queued_for_deletion():
		return false
	if c is ScudMissile:
		return to_dive(c) < 4.0 and not (c.landed or c._blew or c.net_cosmetic)
	if is_rocket(c):
		return CramPrey.alive(c)
	return AirTarget.alive(c) and not (&"dead" in c and c.dead)      # one that is falling needs no more

func still_on(sam, c) -> bool:
	if not alive(c):
		return false
	var at := contact_at(c)
	return _net.may_engage(sam.veh.get_instance_id(), at, _net.seen_by(at))

func contacts(g, team: int) -> Array:
	var out: Array = []
	for list in [AirTarget.all(g, team), g.bombers, g.drones]:
		for c in list:
			if not out.has(c) and alive(c) and AirTarget.hostile(c, team):
				out.append(c)
	for w in _scuds.duplicate():
		var s = w.get_ref()
		if s == null or s.landed:
			_scuds.erase(w)
		elif s.team != team and alive(s):
			out.append(s)
	return out

func launched(sam, missile, c, from: Vector3) -> void:
	var id: int = c.get_instance_id()
	if not _shots.has(id):
		_shots[id] = []
	_shots[id].append(weakref(missile))
	missile.note = {"battery": sam.veh.get_instance_id(), "contact": id, "d": sam.veh.global_position.distance_to(contact_at(c)), "left": sam.rounds, "end": "", "flew": 0.0}
	log_shots.append(missile.note)
	if log_shots.size() > 200:
		log_shots.pop_front()
	if _wav != null:
		var a := AudioStreamPlayer3D.new()
		a.stream = _wav
		a.bus = MenuMusic.sfx_bus()
		a.unit_size = 60.0
		a.max_distance = 1200.0
		a.finished.connect(a.queue_free)
		sam.game.add_child(a)
		a.global_position = from
		a.play()

func _in_air(id: int) -> int:
	var n := 0
	for w in _shots.get(id, []):
		var m = w.get_ref()
		if m != null and not m.is_queued_for_deletion():
			n += 1
	return n

func _physics_process(dt: float) -> void:
	if _nodes.is_empty() or get_tree().paused:
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.1
	var g = _api.get_game()
	if g == null or not _api.is_in_match():
		return
	var given := {}
	for id in _nodes.keys():
		var n = _nodes[id]
		if is_instance_valid(n) and n is Vehicle and n.dead:
			_char(n)
		if not is_instance_valid(n) or n.is_queued_for_deletion() or n.hp <= 0.0 or (n is Vehicle and n.dead):
			_nodes.erase(id)
			_src.erase(id)
			var had: Dictionary = _net.served()
			var tower: bool = _net.radars.has(id)
			var blind: Array = _net.batteries.keys().filter(func(b): return not _net.network(b).is_empty()) if _net.posts.has(id) else []
			_net.drop(id)
			if not blind.is_empty():
				blind = blind.filter(func(b): return _net.network(b).is_empty())
				_api.notify("Command truck lost" + (": %s cut off" % ("1 launcher" if blind.size() == 1 else "%d launchers" % blind.size()) if not blind.is_empty() else ""), "warn", 4.0)
			if tower and had.has(id):
				var cut: int = had.size() - 1 - _net.served().size()
				_api.notify("Radar lost" + (": %s cut off behind it" % _towers(cut) if cut > 0 else ""), "warn", 4.0)
			continue
		if _net.radars.has(id):
			_net.set_on(id, bool(n.built))
		elif _net.posts.has(id):
			_net.posts[id].pos = n.global_position
		elif not _net.is_gun(id):
			if _net.is_fixed(id):
				_stay(n)
			var b: Dictionary = _net.batteries[id]
			b.pos = n.global_position
			b.rounds = n.aad.rounds
			b.free = n.aad.ready_now()
			if is_instance_valid(n.aad.order):
				var o: int = n.aad.order.get_instance_id()
				given[o] = given.get(o, 0) + 1
	if _net.batteries.is_empty() or _net.radars.is_empty():
		return
	var by_id := {}
	var list := []
	var seconds := []
	for c in contacts(g, g.command.team):
		var id: int = c.get_instance_id()
		var at := contact_at(c)
		# one missile each, a second one behind it for a Scud
		var due: int = (2 if c is ScudMissile else 1) - given.get(id, 0) - _in_air(id)
		if due <= 0 or _net.seen_by(at).is_empty():
			continue
		by_id[id] = c
		list.append({"id": id, "pos": at, "want": 1})
		if due > 1:
			seconds.append({"id": id, "pos": at, "want": 1})
	for a in _net.assign(list + seconds + _rockets(g, given, by_id)):
		var at := contact_at(by_id[a[1]])
		log_picks.append([a[0], a[1], _net.batteries.keys().map(func(b): return [int(_net.flat(_net.batteries[b].pos, at)), _net.batteries[b].rounds, _net.batteries[b].free])])
		if log_picks.size() > 200:
			log_picks.pop_front()
		_nodes[a[0]].aad.give(by_id[a[1]])

# Rockets worth a missile: on a radar, coming down inside some radar's circle, not already
# in the burst of a missile under way or in the sights of a C-RAM gun.
func _rockets(g, given: Dictionary, by_id: Dictionary) -> Array:
	var out := []
	var busy: Array = []      # where bursts are already on their way
	var guns: Array = []
	for id in _nodes:
		if not is_instance_valid(_nodes[id]):
			continue
		if _net.is_gun(id):
			if is_instance_valid(_nodes[id].gun) and _nodes[id].gun.target != null:
				guns.append(_nodes[id].gun.target)
		elif _net.batteries.has(id) and is_rocket(_nodes[id].aad.order):
			busy.append(CramPrey.centre(_nodes[id].aad.order))
	var all: Array = CramPrey.all(g, g.command.team).filter(func(c): return is_rocket(c) and CramPrey.alive(c))
	for c in all:
		if _in_air(c.get_instance_id()) > 0:
			busy.append(CramPrey.centre(c))
	for c in all:
		var id: int = c.get_instance_id()
		var at := CramPrey.centre(c)
		if given.has(id) or _in_air(id) > 0 or guns.any(func(t): return is_same(t, c)) or _net.seen_by(at).is_empty():
			continue
		if busy.any(func(b): return b.distance_to(at) < BURST_R * 0.8):
			continue
		var land: Array = CramPrey.landing(c, ground(at))
		if land.size() < 3 or not threat(g, id, Vector3(land[0], 0, land[1])):
			continue
		var b: int = _net.choose(at, {}, int(num("rocket_keep")))
		if b < 0 or not in_time(c, _pos_of(b) + Vector3.UP * 3.0, 0.7):
			continue
		busy.append(at)
		by_id[id] = c
		out.append({"id": id, "pos": at, "want": 1, "keep": int(num("rocket_keep")), "left": float(land[2])})
	return out

# A stationary battery takes no driving orders.
func _stay(n) -> void:
	if n.has_orders() or not n.route_queue.is_empty():
		n.cancel_orders()
		n.route_queue.clear()
	var home: Transform3D = n.get_meta(HOME, n.global_transform)
	var turned := absf(angle_difference(home.basis.get_euler().y, n.global_basis.get_euler().y))
	if _net.flat(home.origin, n.global_position) > 0.3 or turned > 0.05:
		n.global_transform = Transform3D(home.basis, Vector3(home.origin.x, n.global_position.y, home.origin.z))
		n._speed = 0.0

func _char(hull) -> void:
	var art = hull.get_node_or_null("PatriotArt")
	if art == null:
		return
	var soot := StandardMaterial3D.new()
	soot.albedo_color = Color(0.07, 0.065, 0.06)
	soot.roughness = 1.0
	for m in art.find_children("*", "MeshInstance3D", true, false):
		m.material_override = soot

# ---- what is drawn on the ground ----

func _process(dt: float) -> void:
	if _bar == null:
		return
	_card_t -= dt
	if _card_t <= 0.0:
		_card_t = 0.15
		_tend_cards()
	_make_room()
	var live: bool = _net != null and not (_net.batteries.is_empty() and _net.radars.is_empty() and _net.posts.is_empty()) and lock_reason() == ""
	if live:
		_hold_tower()
		if _pull_wait > 0:
			_pull_wait -= 1
			if _pull_wait == 0 and _mode == "":
				_after_pull()
		_rename()
	var picked: Array = selected() if live else []
	if live:
		_tend_unit_card(dt)
	else:
		_drop_unit_card()
	if not _bar.visible and _mode == "" and picked.is_empty():
		_clear()
		return
	if lock_reason() != "":
		_bar.visible = false
		_stop()
		_clear()
		return
	var g = _api.get_game()
	if _mode != "" and _other_aim(g.command):
		_stop()
		if not _bar.visible and picked.is_empty():
			_clear()
			return
	_canvas(g)
	_drawn = true
	var all: bool = _bar.visible or _mode != ""
	var hot: Array = _src if _mode == "link" else picked
	_draw_net(all, hot)
	_show_menu(picked)
	_draw_tags((_net.batteries.keys() + _net.posts.keys() + picked.filter(func(id): return _net.radars.has(id))) if all else picked, hot)
	if _mode != "":
		var at: Vector3 = g.command._ground_under_mouse()
		var room := get_viewport().get_visible_rect().size - _words.size
		_words.position = (get_viewport().get_mouse_position() + Vector2(22, 14)).clamp(Vector2.ZERO, room.max(Vector2.ZERO))
		var col := OK_COL
		if _mode == "link":
			if _drag_from.is_finite():
				var box := Rect2(_drag_from, _drag_to - _drag_from).abs()
				_frame.position = box.position
				_frame.size = box.size
				_frame.visible = maxf(box.size.x, box.size.y) > 12.0
			if _src.is_empty():
				_words.text = "Click a launcher, a command truck or a radar\nDrag a box to take several launchers or radars"
			elif _net.radars.has(_src[0]):
				_words.text = ("Click the next radar to chain it, or a command truck or launcher" if _src.size() == 1 else "%d RADARS: click a command truck, a launcher or one more radar to link them all to it" % _src.size()) + "\nDrag a box: link all in it   Shift-click: take more radars   Right-click: start somewhere else"
			elif _net.posts.has(_src[0]):
				_words.text = "COMMAND TRUCK: click radars and launchers, or drag a box over many of them\nRight-click: start somewhere else"
			else:
				var to := "a command truck" if _src.all(func(id): return _net.is_fixed(id)) else "a radar or a command truck"
				_words.text = "%s: click %s to link or unlink\nShift-click or drag a box: more launchers   Right-click: start somewhere else" % [_who(_src).to_upper(), to]
			for id in _src:
				var p := _pos_of(id)
				if at.is_finite() and p.is_finite():
					_line(p, at, Color(1, 1, 1, 0.5))
		else:
			var why := why_not(_mode, at)
			col = OK_COL if why == "" else BAD_COL
			_words.text = "%s  %d RES\n%s" % [{"radar": "RADAR TOWER", "battery": "PATRIOT", "cram": "C-RAM", "spy": "SPY RADAR", "cmd": "COMMAND TRUCK", "fixed": "STATIONARY PATRIOT"}[_mode], int(_price(_mode)), why if why != "" else "Shift-click to place several"]
			if at.is_finite():
				_circle(at, {"radar": radar_reach(false), "spy": radar_reach(true), "cram": num("cram_cover")}.get(_mode, 7.0), 0.6, col)
		_words.modulate = col
	_mesh.surface_end()

func _pos_of(id: int) -> Vector3:
	if _net.batteries.has(id):
		return _net.batteries[id].pos
	if _net.posts.has(id):
		return _net.posts[id].pos
	return _net.radars[id].pos if _net.radars.has(id) else Vector3.INF

func _clear() -> void:
	if _menu != null:
		_menu.hide()
	if not _drawn:
		return
	_drawn = false
	if _mesh != null:
		_mesh.clear_surfaces()
	for l in _tags:
		l.hide()

# Everything, or only what hangs on the picked pieces. Bright: a Patriot gets this picture.
func _draw_net(all: bool, hot: Array) -> void:
	var lit := {}       # radars on the picked pieces' chains
	for id in hot:
		lit.merge(_net.chain([id]) if _net.radars.has(id) else _net.network(id))
	var served: Dictionary = _net.served()
	for id in _net.radars:
		if not all and not lit.has(id):
			continue
		var c := OK_COL if served.has(id) else GREY
		_circle(_net.radars[id].pos, _net.radars[id].r, 0.5, Color(c, 0.75 if lit.has(id) else 0.45))
		if hot.has(id):
			_circle(_net.radars[id].pos, 8.0, 0.35, Color(1, 1, 1, 0.9))
		for n in _net.wires[id]:
			if id < n:      # each wire once
				_line(_net.radars[id].pos, _net.radars[n].pos, Color(c, 0.95 if lit.has(id) else 0.5))
	for p in _net.posts:
		var on: bool = hot.has(p)
		var used: bool = hot.any(func(id): return _net.linked(id, p))
		if not all and not on and not used and not _net.posts[p].links.keys().any(func(r): return lit.has(r)):
			continue
		_circle(_net.posts[p].pos, 7.0, 0.35, Color(0.55, 1.0, 0.6, 1.0 if on else 0.6))
		for r in _net.posts[p].links:
			_line(_net.posts[p].pos, _net.radars[r].pos, Color(0.55, 1.0, 0.6, 0.95 if on or used else 0.5))
	for b in _net.batteries:
		var on: bool = hot.has(b) or hot.any(func(id): return _net.posts.has(id) and _net.linked(b, id))
		# a picked tower shows the Patriots on its chain too, also those behind a command truck
		if not all and not on and not _net.network(b).keys().any(func(r): return lit.has(r)):
			continue
		_circle(_net.batteries[b].pos, 5.0 if _net.is_gun(b) else 7.0, 0.35, Color(1, 0.8, 0.3, 1.0 if on else 0.5))
		if _net.is_gun(b) and (on or all):
			_circle(_net.batteries[b].pos, num("cram_cover"), 0.4, Color(1, 0.8, 0.3, 0.7 if on else 0.35))
		for r in _net.batteries[b].links:
			_line(_net.batteries[b].pos, _pos_of(r), Color(1, 0.8, 0.3, 0.95 if on else 0.5))

func _draw_tags(bats: Array, hot: Array) -> void:
	var cam := get_viewport().get_camera_3d()
	var i := 0
	for b in bats:
		var tower: bool = _net.radars.has(b)
		var at: Vector3 = _pos_of(b) + Vector3.UP * (9.0 if tower else 7.0)
		if cam == null or cam.is_position_behind(at):
			continue
		if i >= _tags.size():
			var l := Label.new()
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.add_theme_font_size_override("font_size", 14)
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			l.add_theme_constant_override("outline_size", 5)
			_layer.add_child(l)
			_layer.move_child(l, 0)
			_tags.append(l)
		var tag: Label = _tags[i]
		var n: int = _net.network(b).size()
		if tower:
			var who := _listeners(b)
			n = 0 if who == "NOBODY" else 1
			var chain: int = _net.chain([b]).size()
			tag.text = "%s\n%s%s" % [_title(b), "" if chain < 2 else "CHAIN OF %d, " % chain, "NOTHING LINKED" if n == 0 else who]
		else:
			tag.text = ("C-RAM\n" if _net.is_gun(b) else "") + ("NOT LINKED" if n == 0 else "LINKED: " + _towers(n).to_upper())
			if n == 0 and _net.posts.keys().any(func(p): return _net.linked(b, p)):
				tag.text = "NO RADAR ON ITS TRUCK"
			elif n == 0 and _net.is_fixed(b):
				tag.text = "NEEDS A COMMAND TRUCK"
			if _net.posts.has(b):
				var led: int = _net.batteries.keys().filter(func(x): return _net.linked(x, b)).size()
				tag.text = "COMMAND TRUCK\n%s, %s" % ["NO RADAR" if n == 0 else _towers(n).to_upper(), "1 LAUNCHER" if led == 1 else "%d LAUNCHERS" % led]
			if _net.is_gun(b) and n == 0:
				tag.text = "C-RAM\nREADY, OWN RADAR"
				n = 1
		tag.modulate = Color(BAD_COL if n == 0 else OK_COL, 1.0 if hot.has(b) else 0.7)
		tag.reset_size()
		tag.position = cam.unproject_position(at) - Vector2(tag.size.x * 0.5, tag.size.y)
		tag.show()
		i += 1
	while i < _tags.size():
		_tags[i].hide()
		i += 1

func _canvas(g) -> void:
	if not is_instance_valid(_ring):
		_mesh = ImmediateMesh.new()
		_ring = MeshInstance3D.new()
		_ring.mesh = _mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = true
		_ring.material_override = m
		_ring.extra_cull_margin = 16384.0
		g.add_child(_ring)
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:      # a surface may not be empty
		_mesh.surface_set_color(Color(0, 0, 0, 0))
		_mesh.surface_add_vertex(Vector3.ZERO)

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for p in [a, b, c, b, d, c]:
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(p)

func _on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, ground(p) + 0.3, p.z)

func _circle(at: Vector3, r: float, w: float, col: Color) -> void:
	var n := 72
	for i in n:
		var a := Vector3(cos(TAU * i / n), 0, sin(TAU * i / n))
		var b := Vector3(cos(TAU * (i + 1) / n), 0, sin(TAU * (i + 1) / n))
		_quad(_on_ground(at + a * (r - w)), _on_ground(at + a * (r + w)), _on_ground(at + b * (r - w)), _on_ground(at + b * (r + w)), col)

func _line(a: Vector3, b: Vector3, col: Color) -> void:
	var side := (b - a).cross(Vector3.UP).normalized() * 0.4
	var n := clampi(int(a.distance_to(b) / 12.0), 1, 80)
	for i in n:
		var p := a.lerp(b, float(i) / n)
		var q := a.lerp(b, float(i + 1) / n)
		_quad(_on_ground(p - side), _on_ground(p + side), _on_ground(q - side), _on_ground(q + side), col)
