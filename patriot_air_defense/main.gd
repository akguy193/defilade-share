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
const GUN_RADAR := 210.0   # what a C-RAM sees without any tower
const BURST_R := 35.0      # one missile takes every enemy rocket this near its burst
# Cards on the Buildings tab: what, tool number (the game's own use 0 and up), name, note
const CARDS := [
	["radar", -8711, "RADAR TOWER", "Goes anywhere on the map and watches a small circle. Link it to a Patriot battery."],
	["battery", -8712, "PATRIOT", "Fires at what its linked radar towers see. The closest loaded battery fires first."],
	["cram", -8714, "C-RAM", "Stands alone anywhere on the map, with its own radar. Shoots down rockets, mortar and artillery shells."],
	["link", -8713, "LINK RADARS", "Links Patriots and C-RAM guns to a radar tower, or towers to each other. A Patriot gets every tower on the same chain."],
]

var _api = null
var _net = null
var _Net: GDScript
var _Launcher: GDScript
var _Radar: GDScript
var _Missile: GDScript
var _Stand: GDScript
var _Gun: GDScript
var _heights := {}          # ground heights already asked for
var _scuds: Array = []      # weakrefs
var _scene := {}
var _wav: AudioStream = null
var _nodes := {}            # id -> radar or vehicle
var _shots := {}            # contact id -> [weakref missile]
var _mode := ""             # "", radar, battery, link
var _src: Array = []        # what is being linked: Patriots, or one radar tower
var _drawn := false
var _menu: HBoxContainer    # Link / Unlink over what is picked
var _menu_link: Button
var _menu_cut: Button
var _menu_ids: Array = []   # kept here: the click itself may drop the game's selection
var _held := -1             # the picked radar tower; the game itself would treat it as a factory
var _unit = null            # the game's own unit card, filled in for a picked C-RAM or tower
var _unit_of := -1
var _unit_t := 0.0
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
	if _Stand == null or _Gun == null or _Net == null or _Launcher == null or _Radar == null or _Missile == null:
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
		n.aad.rounds = rounds.get(id, 4)
		_net.add_battery(id, n.global_position, 36.0, num("patriot_reach"), n.aad.rounds)
		_nodes[id] = n
	for n in g.supply.facilities:
		if not is_instance_valid(n) or not (n.name.begins_with("RadarTower") or n.name.begins_with("CramGun")) or n.hp <= 0.0 or n.team != g.command.team or not "ctl" in n:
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
		_net.add_radar(n.get_instance_id(), n.global_position, num("radar_radius"))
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
	for b in [["radar", "Radar tower"], ["battery", "Patriot battery"], ["cram", "C-RAM gun"], ["link", "Link radars"], ["all", "Link everything"]]:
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
	if ids.is_empty() or lock_reason() != "":
		return
	if _mode != "link":
		_pressed("link")
	_src = ids
	_once = _net.batteries.has(ids[0])
	_pick(ids)

func _menu_unlink() -> void:
	for id in _menu_ids:
		_net.unlink(id)
	_api.notify("Unlinked", "info", 1.6)
	_pick(_menu_ids)

# Keeps the pieces picked in the game, so their status stays in view.
func _pick(ids: Array) -> void:
	var c = _api.get_game().command
	var hulls := ids.filter(func(id): return _net.batteries.has(id) and not _net.is_gun(id) and is_instance_valid(_nodes.get(id))).map(func(id): return _nodes[id])
	if not hulls.is_empty():
		c.select_units([], hulls, false)
	elif not ids.is_empty() and is_instance_valid(_nodes.get(ids[0])):
		c.select_units([], [], false)
		_held = ids[0]

# Over the first picked piece, but always on the screen.
func _show_menu(ids: Array) -> void:
	var cam := get_viewport().get_camera_3d()
	if ids.is_empty() or _mode != "" or cam == null:
		_menu.hide()
		return
	_menu_ids = ids.duplicate()
	var tower: bool = _net.radars.has(ids[0])
	_menu_link.text = "Link this tower" if tower else ("Link to radar" if ids.size() == 1 else "Link " + _who(ids))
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
		for b in _net.batteries:
			for r in _net.radars:
				if not _net.linked(b, r):
					_net.toggle(b, r)
		_api.notify("Every radar tower linked to every battery", "info", 2.0)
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
	if _words != null:
		_words.visible = false
	if _mesh != null:
		_mesh.clear_surfaces()

func _price(what: String) -> float:
	var g = _api.get_game()
	if bool(g.command.free_strikes) or bool(g.free_strikes()):
		return 0.0
	return num({"radar": "radar_price", "battery": "patriot_price", "cram": "cram_price"}[what])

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
		# a click elsewhere lets go of the tower; the game picks the next thing itself
		if _held >= 0 and ((e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and not _over_ui()) \
				or (e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE)):
			_held = -1
			if e is InputEventKey:
				get_viewport().set_input_as_handled()
		return
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		_stop()
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] \
			and (not _over_ui() or (e.button_index == MOUSE_BUTTON_RIGHT and _over_card())):
		get_viewport().set_input_as_handled()
		if not e.pressed:
			return
		if e.button_index == MOUSE_BUTTON_RIGHT:
			if not _src.is_empty():
				_src = []
			else:
				_stop()
			return
		click(_api.get_game().command._ground_under_mouse(), e.shift_pressed)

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
	if out.is_empty() and _pos_of(_held).is_finite():
		out.append(_held)
	return out

# A tower picked in the game becomes ours to hold: no factory plate, no rally point.
func _hold_tower() -> void:
	var c = _api.get_game().command
	if is_instance_valid(c.selected_facility):
		var id: int = c.selected_facility.get_instance_id()
		_held = -1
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
			if _net.batteries.has(int(card.vm.get("id", 0))):
				if card.vm.get("name") != "PATRIOT":
					card.vm["name"] = "PATRIOT"
					card.vm["kicker"] = ["LONG-RANGE AIR DEFENCE"]
					card.queue_redraw()
					card._face.queue_redraw()
				if is_instance_valid(photo) and _card_picture("battery") != null and photo.tex != _card_picture("battery"):
					photo.set_picture(_card_picture("battery"))
			elif is_instance_valid(photo) and photo.tex != null and photo.tex == _card_tex.get("battery"):
				photo.set_picture(card.vm.get("photo"))
		var list = dos.get("_roster")
		if is_instance_valid(list) and "rows" in list:
			for row in list.rows:
				if row is Dictionary and row.get("hull", false) and is_instance_valid(row.get("body")) and row.name != "PATRIOT" \
						and _net.batteries.has(row.body.get_instance_id()):
					row["name"] = "PATRIOT"
					list.queue_redraw()
	var plate = c.get("_hover_plate")
	if is_instance_valid(plate) and is_instance_valid(plate._target):
		var id: int = plate._target.get_instance_id()
		if _net.batteries.has(id) and not _net.is_gun(id) and plate.title != "PATRIOT":
			plate.title = "PATRIOT"
			plate._panel.queue_redraw()
		elif (_net.radars.has(id) and plate.title != "RADAR TOWER") or (_net.is_gun(id) and plate.title != "C-RAM"):
			plate.title = "C-RAM" if _net.is_gun(id) else "RADAR TOWER"
			for i in range(plate.rows.size() - 1, -1, -1):
				if plate.rows[i].l == "RALLY POINT":
					plate.rows.remove_at(i)
				elif plate.rows[i].l == "PRODUCTION":
					plate.rows[i].l = "RADAR TOWERS" if _net.is_gun(id) else "LINKED"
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
			"stats": [[str(gun.kills), "SHOT DOWN"], [str(_net.network(id).size()), "TOWERS"]],
			"arms": [{"word": "AMMO  %d / %d" % [gun.rounds, gun.MAG], "arm": 1, "changing": loading,
				"frac": clampf(1.0 - gun._reload_t / gun.RELOAD if loading else float(gun.rounds) / gun.MAG, 0.0, 1.0)}],
			"word": "RELOADING, %d S" % ceili(gun._reload_t) if loading else ("FIRING" if gun._firing else ("TRACKING" if gun.target != null else "READY"))}, true)
	else:
		var users := 0
		for b in _net.batteries:
			if _net.network(b).has(id):
				users += 1
		vm.merge({"name": "RADAR TOWER", "kicker": ["AIR SEARCH RADAR"], "photo": _card_picture("radar"),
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
	return "NOBODY" if out.is_empty() else ", ".join(out)

func _who(ids: Array) -> String:
	var guns: int = ids.filter(func(id): return _net.is_gun(id)).size()
	if guns == ids.size():
		return "C-RAM" if guns == 1 else "%d C-RAM guns" % guns
	if guns == 0:
		return "Patriot" if ids.size() == 1 else "%d Patriots" % ids.size()
	return "%d launchers" % ids.size()

func _towers(n: int) -> String:
	return "1 tower" if n == 1 else "%d towers" % n

func _link_click(at: Vector3, more: bool) -> void:
	var b := nearest(at, _net.batteries)
	var r := nearest(at, _net.radars)
	if b >= 0 and r >= 0:      # both near: the closer one is meant
		if _net.flat(_net.batteries[b].pos, at) <= _net.flat(_net.radars[r].pos, at):
			r = -1
		else:
			b = -1
	var from_radar: bool = _src.size() == 1 and _net.radars.has(_src[0])
	if b >= 0:
		if from_radar:
			_say_link([b], _src[0])
		elif more and not _src.is_empty():
			if _src.has(b):
				_src.erase(b)
			else:
				_src.append(b)
		else:
			_src = [b]
	elif r >= 0:
		if _src.is_empty():
			_src = [r]
		elif not from_radar:
			var ids := _src
			_say_link(ids, r)
			if _once and not more:
				_stop()
				_pick(ids)
		elif _src[0] == r:
			_src = []
		else:
			var on: bool = _net.wire(_src[0], r)
			if on:
				_api.notify("Radars linked: %s on this chain" % _towers(_net.chain([r]).size()), "info", 1.8)
				_src = [r]      # so the next click carries the chain on
			else:
				_api.notify("Radars unlinked", "info", 1.8)

func _say_link(bats: Array, r: int) -> void:
	var on: bool = _net.link_all(bats, r)
	var who := _who(bats)
	_api.notify("%s linked: %s" % [who, _towers(_net.chain([r]).size())] if on else who + " unlinked from this tower", "info", 1.8)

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
			if _net.radars.is_empty():
				why = "NEEDS A RADAR TOWER"
			elif _net.batteries.is_empty() and _net.radars.size() < 2:
				why = "NEEDS A PATRIOT OR C-RAM"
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
		var im := Image.load_from_file(_api.resolve_path("card_%s.png" % {"radar": "radar", "battery": "patriot", "link": "link", "cram": "cram"}[what]))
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
	var n: Node3D = _place_battery(g, team, at) if what == "battery" else _place_building(g, team, force, at, what)
	if n == null:
		if cost > 0.0 and is_instance_valid(g.supply):
			g.supply.credit(team, cost, force)
		return "Could not be placed here"
	_nodes[n.get_instance_id()] = n
	if what == "radar":
		_net.add_radar(n.get_instance_id(), at, num("radar_radius"))
	elif what == "cram":
		_net.add_gun(n.get_instance_id(), at)
	else:
		_net.add_battery(n.get_instance_id(), at, 36.0, num("patriot_reach"), 4)
	return ""

func _place_building(g, team: int, force: int, at: Vector3, what: String) -> Node3D:
	var net = g.supply
	if not is_instance_valid(net):
		return null
	var r = (_Radar if what == "radar" else _Stand).new()
	r.ctl = self
	r.name = "RadarTower" if what == "radar" else "CramGun"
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

func _place_battery(g, team: int, at: Vector3) -> Node3D:
	var hull = g.spawn_rts_vehicle(team, at, Vehicle.Kind.SAM)
	if not is_instance_valid(hull):
		return null
	var old = hull.get_node_or_null("Model")
	if old != null:
		for m in old.find_children("*", "VisualInstance3D", true, false):
			m.layers = 0
	var art: Node3D = scene(PATRIOT).instantiate()
	art.name = "PatriotArt"
	hull.add_child(art)
	_fit(hull, art)
	return hull

func _fit(hull, art: Node3D) -> void:
	var sam = _Launcher.new()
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
	sam.ctl = self
	sam.veh = hull
	sam.game = hull.game
	sam.spec = _Launcher.PATRIOT.duplicate(true)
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
			_net.drop(id)
			if tower and had.has(id):
				var cut: int = had.size() - 1 - _net.served().size()
				_api.notify("Radar tower lost" + (": %s cut off behind it" % _towers(cut) if cut > 0 else ""), "warn", 4.0)
			continue
		if _net.radars.has(id):
			_net.set_on(id, bool(n.built))
		elif not _net.is_gun(id):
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
	var live: bool = _net != null and not (_net.batteries.is_empty() and _net.radars.is_empty()) and lock_reason() == ""
	if live:
		_hold_tower()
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
	_draw_tags((_net.batteries.keys() + picked.filter(func(id): return _net.radars.has(id))) if all else picked, hot)
	if _mode != "":
		var at: Vector3 = g.command._ground_under_mouse()
		var room := get_viewport().get_visible_rect().size - _words.size
		_words.position = (get_viewport().get_mouse_position() + Vector2(22, 14)).clamp(Vector2.ZERO, room.max(Vector2.ZERO))
		var col := OK_COL
		if _mode == "link":
			if _src.is_empty():
				_words.text = "Click a Patriot, a C-RAM or a radar tower"
			elif _net.radars.has(_src[0]):
				_words.text = "Click the next radar tower to chain it, or a Patriot or C-RAM\nRight-click: start somewhere else"
			else:
				_words.text = "%s: click a radar tower to link or unlink\nShift-click: add a Patriot   Right-click: start somewhere else" % _who(_src).to_upper()
			for id in _src:
				var p := _pos_of(id)
				if at.is_finite() and p.is_finite():
					_line(p, at, Color(1, 1, 1, 0.5))
		else:
			var why := why_not(_mode, at)
			col = OK_COL if why == "" else BAD_COL
			_words.text = "%s  %d RES\n%s" % [{"radar": "RADAR TOWER", "battery": "PATRIOT", "cram": "C-RAM"}[_mode], int(_price(_mode)), why if why != "" else "Shift-click to place several"]
			if at.is_finite():
				_circle(at, {"radar": num("radar_radius"), "battery": 7.0, "cram": num("cram_cover")}[_mode], 0.6, col)
		_words.modulate = col
	_mesh.surface_end()

func _pos_of(id: int) -> Vector3:
	if _net.batteries.has(id):
		return _net.batteries[id].pos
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
		lit.merge(_net.network(id) if _net.batteries.has(id) else _net.chain([id]))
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
	for b in _net.batteries:
		var on: bool = hot.has(b)
		# a picked tower shows the Patriots on its chain too
		if not all and not on and not _net.batteries[b].links.keys().any(func(r): return lit.has(r)):
			continue
		_circle(_net.batteries[b].pos, 5.0 if _net.is_gun(b) else 7.0, 0.35, Color(1, 0.8, 0.3, 1.0 if on else 0.5))
		if _net.is_gun(b) and (on or all):
			_circle(_net.batteries[b].pos, num("cram_cover"), 0.4, Color(1, 0.8, 0.3, 0.7 if on else 0.35))
		for r in _net.batteries[b].links:
			_line(_net.batteries[b].pos, _net.radars[r].pos, Color(1, 0.8, 0.3, 0.95 if on else 0.5))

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
			tag.text = "RADAR TOWER\n%s%s" % ["" if chain < 2 else "CHAIN OF %d, " % chain, "NOTHING LINKED" if n == 0 else who]
		else:
			tag.text = ("C-RAM\n" if _net.is_gun(b) else "") + ("NOT LINKED" if n == 0 else "LINKED: " + _towers(n).to_upper())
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
