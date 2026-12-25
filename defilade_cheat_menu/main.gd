extends Node

# Defilade Tactical Cheat & Sandbox Menu (v1.1.5)
# Built on DefiladeSE — Single-Player / Skirmish / Operations / Defend / Front Defend / Campaign / Survival / Sandbox / Private Co-op Host.
# Online PvP Multiplayer is automatically detected and locked out.
# Toggle Menu: F10 (Rebindable in F9 MCM & Settings tab; also accessible via DefiladeSE Mod Dock).

const MOD_VERSION := "1.1.5"
const MENU_HOTKEY_OPTIONS := [
	"F10", "F11", "F12", "F5", "F6", "F7", "F8",
	"Insert", "Home", "End", "PageUp", "PageDown", "Backquote (`)",
]

var _api = null
var _ui_layer: CanvasLayer = null
var _ui_open: bool = false

# Toggle Cheat States
var god_soldiers: bool = false
var god_vehicles: bool = false
var god_buildings: bool = false
var inf_ammo: bool = false
var no_suppression: bool = false
var instant_veh_reload: bool = false
var inf_resources: bool = false
var free_strikes_on: bool = false
var instant_recruit: bool = false
var auto_build_defences: bool = false
var auto_build_buildings: bool = false
var keep_fog_revealed: bool = false
var soldier_speed_mult: float = 1.0
var unit_cap_override: int = 0 # 0 = Default (120), >0 = custom cap (e.g. 250, 500, 1000, 9999)
var unit_cap_all_teams: bool = false
var ai_supply_mult: float = 1.0 # 1.0 = Default, 3.0 = 300%, 5.0 = 500%, 10.0 = 1000%, 25.0 = 2500%
var ai_boost_manpower: bool = true
var _supply_cap_script: GDScript = null
var _command_cap_script: GDScript = null
var _men_cap_script: Script = null
var _men_cap_loaded: bool = false
var _native_men_cap: int = 0
var _army_cap_script: Script = null
var _army_cap_loaded: bool = false
var _front_cap_script: Script = null
var _front_cap_loaded: bool = false
var _orig_cfg_id: int = 0
var _orig_cfg_army_cap: int = -1
var _orig_cfg_army_each: int = 0
var _orig_ac_shell_off: bool = false
var _orig_eco_id: int = 0
var _orig_eco_room_off: bool = false
var _orig_eco_room_each: PackedInt32Array = PackedInt32Array()
var _orig_eco_base_cap: int = 75
var _orig_fc_on: bool = true
var _orig_fc_room: int = 75
var _orig_hunt_id: int = 0
var _orig_hunt_caps: Dictionary = {}
var _orig_def_total: int = 40
var _orig_att_total: int = 80
var _cram_script: Script = null
var _cram_checked: bool = false
var _deck_mount_script: Script = null
var _deck_mount_checked: bool = false
var _faction_script: Script = null
var _faction_checked: bool = false
var _match_seats_script: Script = null
var _match_seats_checked: bool = false
var spawn_friendly_ai_control: bool = false
var allow_coop_host: bool = false
var menu_hotkey_name: String = "F10"
var menu_hotkey_code: int = KEY_F10
var _mp_split_script: Script = null
var _mp_split_checked: bool = false
var _rebind_guard: bool = false
var _coop_save_guard: bool = false

# Track baseline max HP per vehicle/building & baseline move_speed per soldier so disabling restores cleanly
var _veh_max_hp: Dictionary = {}
var _bldg_max_hp: Dictionary = {}
var _soldier_base_speed: Dictionary = {}

var _tick_accum: float = 0.0
var _hud_accum: float = 0.0
var _ai_boost_accum: float = 0.0
var _solo_split_script: Script = null
var _solo_split_checked: bool = false
var _battle_ready_sig: int = 0
var _orig_camp_fog: bool = true
var _orig_camp_fog_saved: bool = false

# UI References
var _backdrop: ColorRect = null
var _window: PanelContainer = null
var _badge_btn: Button = null
var _close_btn: Button = null
var _hotkey_opt: OptionButton = null
var _status_lbl: Label = null
var _mp_banner: Label = null
var _feedback_lbl: Label = null
var _spawn_enemy_chk: CheckBox = null
var _spawn_friendly_ai_chk: CheckBox = null
var _squad_kind_opt: OptionButton = null
var _unit_kind_opt: OptionButton = null
var _veh_kind_opt: OptionButton = null
var _heli_kind_opt: OptionButton = null
var _speed_lbl: Label = null
var _timescale_lbl: Label = null
var _unit_cap_lbl: Label = null
var _ai_sup_lbl: Label = null

# Cached checkboxes so MCM + F10 stay synchronized
var _chk_map: Dictionary = {}
var _has_se_dock: bool = false

func _mod_init(api) -> void:
	_api = api
	_has_se_dock = _api.has_method("register_quick_button")
	_api.log_info("Defilade Tactical Cheat & Sandbox Menu v%s initializing..." % MOD_VERSION)

	# Register inside DefiladeSE v1.1.0+ Centralized Mod Dock so buttons never crowd top-left
	menu_hotkey_name = str(_api.get_setting("menu_hotkey", "F10"))
	if not MENU_HOTKEY_OPTIONS.has(menu_hotkey_name):
		menu_hotkey_name = "F10"
	menu_hotkey_code = _hotkey_name_to_code(menu_hotkey_name)
	if _has_se_dock:
		_api.register_quick_button("cheat_menu", "Tactical Cheat Menu", _hotkey_short_label(menu_hotkey_name), toggle_menu, 10)

	# Register MCM settings inside DefiladeSE F9 menu too
	_api.register_setting("open_menu_btn", {
		"type": "action",
		"label": "Open Cheat & Sandbox Menu",
		"callback": func(_v): toggle_menu(),
	})
	_api.register_setting("menu_hotkey", {
		"type": "choice",
		"label": "Menu Toggle Hotkey (Default: F10)",
		"options": MENU_HOTKEY_OPTIONS,
		"default": "F10",
		"callback": func(val): action_set_menu_hotkey(str(val), false),
	})
	_api.register_setting("allow_coop_host", {
		"type": "bool",
		"label": "Allow Host Cheats in Private Co-op vs AI (Host Only — PvP Locked)",
		"default": false,
		"callback": func(on): _set_toggle("allow_coop_host", bool(on)),
	})
	if _has_se_dock:
		_api.register_setting("show_standalone_f10_btn", {
			"type": "bool",
			"label": "Show Extra Standalone [F10] Corner Button (Outside Mod Dock)",
			"default": false,
			"callback": func(on):
				if _badge_btn:
					_badge_btn.visible = bool(on),
		})
	else:
		_api.register_setting("show_f10_badge", {
			"type": "bool",
			"label": "Show [F10] Cheat Menu Corner Button",
			"default": true,
			"callback": func(on):
				if _badge_btn:
					_badge_btn.visible = bool(on),
		})
	_api.register_setting("god_soldiers", {
		"type": "bool",
		"label": "Friendly Soldier God Mode",
		"default": false,
		"callback": func(on): _set_toggle("god_soldiers", bool(on)),
	})
	_api.register_setting("god_vehicles", {
		"type": "bool",
		"label": "Friendly Vehicle God Mode & Auto-Repair",
		"default": false,
		"callback": func(on): _set_toggle("god_vehicles", bool(on)),
	})
	_api.register_setting("god_buildings", {
		"type": "bool",
		"label": "Friendly Building, FOB & Outpost God Mode",
		"default": false,
		"callback": func(on): _set_toggle("god_buildings", bool(on)),
	})
	_api.register_setting("inf_ammo", {
		"type": "bool",
		"label": "Infinite Ammo, Vehicles, Drones, Missiles & No Jams (All Units & Outposts)",
		"default": false,
		"callback": func(on): _set_toggle("inf_ammo", bool(on)),
	})
	_api.register_setting("inf_resources", {
		"type": "bool",
		"label": "Keep Supply, Manpower & Sandbags Full",
		"default": false,
		"callback": func(on): _set_toggle("inf_resources", bool(on)),
	})
	_api.register_setting("instant_recruit", {
		"type": "bool",
		"label": "Instant Recruit (Infantry, Vehicles & Helicopters)",
		"default": false,
		"callback": func(on): _set_toggle("instant_recruit", bool(on)),
	})
	_api.register_setting("auto_build_defences", {
		"type": "bool",
		"label": "Instant Auto-Build: Trenches, Camo Nets, Wire & Field Defences",
		"default": false,
		"callback": func(on): _set_toggle("auto_build_defences", bool(on)),
	})
	_api.register_setting("auto_build_buildings", {
		"type": "bool",
		"label": "Instant Auto-Build: Buildings, FOBs & Outposts",
		"default": false,
		"callback": func(on): _set_toggle("auto_build_buildings", bool(on)),
	})
	_api.register_setting("keep_fog_revealed", {
		"type": "bool",
		"label": "Disable Fog of War (Reveal Full Map)",
		"default": false,
		"callback": func(on): _set_toggle("keep_fog_revealed", bool(on)),
	})
	_api.register_setting("unit_cap_preset", {
		"type": "choice",
		"label": "Friendly Army Unit Cap (Default: Native)",
		"options": ["Default (Native)", "250", "500", "1000", "Unlimited (9999)"],
		"default": "Default (Native)",
		"callback": func(val): action_set_unit_cap(_parse_unit_cap_preset(str(val))),
	})
	_api.register_setting("unit_cap_all_teams", {
		"type": "bool",
		"label": "Also Apply Custom Unit Cap to Enemy AI",
		"default": false,
		"callback": func(on): _set_toggle("unit_cap_all_teams", bool(on)),
	})
	_api.register_setting("ai_supply_preset", {
		"type": "choice",
		"label": "Enemy AI Supply Boost (Above 200%)",
		"options": ["Default (1x)", "300% (3x)", "500% (5x)", "1000% (10x)", "2500% (25x)"],
		"default": "Default (1x)",
		"callback": func(val): action_set_ai_supply_mult(_parse_ai_supply_preset(str(val))),
	})
	_api.register_setting("ai_boost_manpower", {
		"type": "bool",
		"label": "Also Scale Enemy AI Manpower Rate & Pool",
		"default": true,
		"callback": func(on): _set_toggle("ai_boost_manpower", bool(on)),
	})

	# Load saved defaults
	god_soldiers = bool(_api.get_setting("god_soldiers", false))
	god_vehicles = bool(_api.get_setting("god_vehicles", false))
	god_buildings = bool(_api.get_setting("god_buildings", false))
	inf_ammo = bool(_api.get_setting("inf_ammo", false))
	inf_resources = bool(_api.get_setting("inf_resources", false))
	instant_recruit = bool(_api.get_setting("instant_recruit", false))
	auto_build_defences = bool(_api.get_setting("auto_build_defences", false))
	auto_build_buildings = bool(_api.get_setting("auto_build_buildings", false))
	keep_fog_revealed = bool(_api.get_setting("keep_fog_revealed", false))
	unit_cap_override = _parse_unit_cap_preset(str(_api.get_setting("unit_cap_preset", "Default (Native)")))
	unit_cap_all_teams = bool(_api.get_setting("unit_cap_all_teams", false))
	ai_supply_mult = _parse_ai_supply_preset(str(_api.get_setting("ai_supply_preset", "Default (1x)")))
	ai_boost_manpower = bool(_api.get_setting("ai_boost_manpower", true))
	allow_coop_host = bool(_api.get_setting("allow_coop_host", false))
	_sync_mp_split_for_coop()
	if not is_online_mp() and unit_cap_override > 0:
		_sync_native_men_cap(unit_cap_override)

	# Register customizable menu hotkey via DefiladeSE
	_api.register_hotkey("toggle_cheat_menu", menu_hotkey_code, "Toggle Defilade Cheat & Sandbox Menu", toggle_menu)

	# Reset per-match caches cleanly
	_api.on("match_started", func(_g):
		_veh_max_hp.clear()
		_bldg_max_hp.clear()
		_soldier_base_speed.clear()
		_battle_ready_sig = 0
		_orig_camp_fog_saved = false
		_reset_cap_baselines()
		_populate_dynamic_spawn_lists()
		if not is_online_mp():
			var g_ms = _api.get_game()
			if unit_cap_override <= 0:
				_restore_front_cap_defaults()
			if keep_fog_revealed:
				action_reveal_fog()
			if g_ms != null and (unit_cap_override > 0 or ai_supply_mult > 1.01):
				_apply_supply_overrides(g_ms)
	)
	_api.on("match_ended", func(_g):
		Engine.time_scale = 1.0
		_veh_max_hp.clear()
		_bldg_max_hp.clear()
		_soldier_base_speed.clear()
		_battle_ready_sig = 0
		_orig_camp_fog_saved = false
		_reset_cap_baselines()
		if unit_cap_override <= 0:
			_restore_front_cap_defaults()
	)

	if DisplayServer.get_name() != "headless":
		_ensure_single_process_sp()
		_build_ui()

func _mod_unload() -> void:
	Engine.time_scale = 1.0
	_restore_soldier_speeds()
	_restore_soldier_hp()
	_restore_vehicle_hp()
	_restore_building_hp()
	_restore_supply_overrides()
	var mps_u := _get_mp_split_script()
	if mps_u != null and not bool(mps_u.get("child")):
		mps_u.set("on", true)
	if _api:
		_api.log_info("Unloaded Defilade Cheat & Sandbox Menu cleanly.")

# ---------------------------------------------------------------------------
# Customizable Menu Hotkey (Live Rebinding — Zero Restart Required)
# ---------------------------------------------------------------------------

func _hotkey_name_to_code(nm: String) -> int:
	match nm:
		"F5": return KEY_F5
		"F6": return KEY_F6
		"F7": return KEY_F7
		"F8": return KEY_F8
		"F10": return KEY_F10
		"F11": return KEY_F11
		"F12": return KEY_F12
		"Insert": return KEY_INSERT
		"Home": return KEY_HOME
		"End": return KEY_END
		"PageUp": return KEY_PAGEUP
		"PageDown": return KEY_PAGEDOWN
		"Backquote (`)": return KEY_QUOTELEFT
		_: return KEY_F10

func _hotkey_short_label(nm: String) -> String:
	if nm == "Backquote (`)":
		return "`"
	return nm

func action_set_menu_hotkey(hk_name: String, save_setting: bool = true) -> void:
	if _rebind_guard:
		return
	var clean_name: String = hk_name if MENU_HOTKEY_OPTIONS.has(hk_name) else "F10"
	_rebind_guard = true
	menu_hotkey_name = clean_name
	menu_hotkey_code = _hotkey_name_to_code(clean_name)
	var short_lbl: String = _hotkey_short_label(clean_name)

	# Update live registered hotkey inside DefiladeSE without requiring restart
	var updated_se: bool = false
	if _api != null and _api.has_method("get_se"):
		var se = _api.call("get_se")
		if se is Object and is_instance_valid(se):
			var hks = se.get("registered_hotkeys")
			if hks is Array:
				for item in (hks as Array):
					if item is Dictionary and str(item.get("action_id", "")) == "toggle_cheat_menu":
						item["keycode"] = menu_hotkey_code
						updated_se = true
						break
	if not updated_se and _api != null and _api.has_method("register_hotkey"):
		_api.register_hotkey("toggle_cheat_menu", menu_hotkey_code, "Toggle Defilade Cheat & Sandbox Menu", toggle_menu)

	# Update Mod Dock quick button & standalone/close labels live
	if _has_se_dock and _api != null:
		_api.register_quick_button("cheat_menu", "Tactical Cheat Menu", short_lbl, toggle_menu, 10)
	if _badge_btn != null and is_instance_valid(_badge_btn):
		_badge_btn.text = "[%s] Cheat Menu" % short_lbl
	if _close_btn != null and is_instance_valid(_close_btn):
		_close_btn.text = "Close [%s]" % short_lbl
	if _hotkey_opt != null and is_instance_valid(_hotkey_opt):
		var want_idx: int = MENU_HOTKEY_OPTIONS.find(clean_name)
		if want_idx >= 0 and _hotkey_opt.selected != want_idx:
			_hotkey_opt.select(want_idx)
	if save_setting and _api != null and _api.has_method("set_setting"):
		_api.set_setting("menu_hotkey", clean_name)
	_rebind_guard = false
	_set_feedback("Menu Hotkey changed to [%s] (active immediately)." % short_lbl, false)

# ---------------------------------------------------------------------------
# Multiplayer Safety & Private Co-op vs AI Host Detection
# ---------------------------------------------------------------------------

func _get_mp_split_script() -> Script:
	if not _mp_split_checked:
		_mp_split_checked = true
		if ResourceLoader.exists("res://scripts/core/mp_split.gd"):
			var sc = ResourceLoader.load("res://scripts/core/mp_split.gd")
			if sc is Script:
				_mp_split_script = sc
	return _mp_split_script

func _sync_mp_split_for_coop() -> void:
	var mps := _get_mp_split_script()
	if mps == null or bool(mps.get("child")):
		return
	var ss_scr := _get_solo_split_script()
	if ss_scr != null and bool(ss_scr.get("is_child")):
		return
	# When allow_coop_host is enabled, keep hosted Co-op lobbies running in-process on the Host
	# (MpSplit.on = false) so Host cheats run authoritatively and sync to Co-op teammates at 20 Hz.
	# PvP / Versus matches remain 100% locked regardless of MpSplit.on.
	var want_mp_split: bool = not allow_coop_host
	if bool(mps.get("on")) != want_mp_split:
		mps.set("on", want_mp_split)
		if _api != null:
			if allow_coop_host:
				_api.log_info("Private Co-op Host mode enabled (MpSplit.on = false for next hosted Co-op lobby; PvP remains locked).")
			else:
				_api.log_info("Private Co-op Host mode disabled (restored default MpSplit.on = true).")

func _get_solo_split_script() -> Script:
	if not _solo_split_checked:
		_solo_split_checked = true
		if ResourceLoader.exists("res://scripts/core/solo_split.gd"):
			var sc = ResourceLoader.load("res://scripts/core/solo_split.gd")
			if sc is Script:
				_solo_split_script = sc
	return _solo_split_script

func _ensure_single_process_sp() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var ss_scr := _get_solo_split_script()
	if ss_scr == null or bool(ss_scr.get("is_child")):
		return
	# Respect DefiladeSE's single_process_sp config (defaults to true so SoloSplit puppet never reverts cheats,
	# even if the user hasn't updated DefiladeSE from v1.1.1 yet)
	var allow_single: bool = true
	if _api != null and _api.has_method("get_se"):
		var se = _api.call("get_se")
		if se is Object and is_instance_valid(se):
			var cfg_d = se.get("config")
			if cfg_d is Dictionary and cfg_d.has("single_process_sp"):
				allow_single = bool(cfg_d["single_process_sp"])
	if allow_single and bool(ss_scr.get("on")):
		ss_scr.set("on", false)
		if _api != null:
			_api.log_info("Disabled Early Access SoloSplit for authoritative single-player mod control (Online MP untouched).")

func is_solo_split_puppet() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if _api != null and _api.has_method("is_solo_split_active"):
		return bool(_api.call("is_solo_split_active"))
	var g = _api.get_game() if _api != null else null
	if g == null or not is_instance_valid(g):
		return false
	var ss = g.get_node_or_null("SoloSplit") if g is Node else null
	if ss == null:
		var ss_scr := _get_solo_split_script()
		if ss_scr != null and ss_scr.get("i") is Object:
			ss = ss_scr.get("i")
	if ss is Object and is_instance_valid(ss):
		if (ss.has_method("joined") and bool(ss.call("joined"))) or int(ss.get("child_pid")) > 0 or int(ss.get("port")) >= 24850 or str(ss.get("nonce")) != "":
			return true
	var ng = g.get("net_game")
	if ng is Object and is_instance_valid(ng):
		var net_sess = ng.get_node_or_null("NetSession") if ng is Node else null
		if net_sess is Object and is_instance_valid(net_sess):
			var addr := str(net_sess.get("_address"))
			var prt := int(net_sess.get("_port"))
			if (addr == "127.0.0.1" or addr == "localhost" or addr == "::1") and prt >= 24850 and prt < 24880:
				return true
	return false

func _is_raw_online_mp() -> bool:
	if _api != null and _api.has_method("is_online_mp"):
		return bool(_api.call("is_online_mp"))
	var g = _api.get_game() if _api != null else null
	if g != null and is_instance_valid(g):
		var mp_scr := _get_mp_split_script()
		if mp_scr != null:
			if bool(mp_scr.get("child")) or bool(mp_scr.get("owner_joining")):
				return true
			var mps_inst = mp_scr.get("i")
			if mps_inst is Object and is_instance_valid(mps_inst):
				if bool(mps_inst.get("active")) or int(mps_inst.get("child_pid")) > 0:
					return true
		var ss_scr := _get_solo_split_script()
		if ss_scr != null and bool(ss_scr.get("is_child")):
			return false
		if is_solo_split_puppet():
			return false
		var ng = g.get("net_game")
		if ng is Object and is_instance_valid(ng):
			var net_sess = ng.get_node_or_null("NetSession") if ng is Node else null
			if net_sess is Object and is_instance_valid(net_sess):
				if net_sess.has_method("is_client") and bool(net_sess.call("is_client")):
					return true
				if net_sess.has_method("puppet") and bool(net_sess.call("puppet")):
					return true
				if net_sess.has_method("has_live_clients") and bool(net_sess.call("has_live_clients")):
					return true
				var cl = net_sess.get("clients")
				if cl is Dictionary and not cl.is_empty():
					return true
				if net_sess.get("_peer") != null and int(net_sess.get("stage")) > 0:
					return true
			if bool(ng.get("_in_net_match")) and not bool(ng.get("_solo_started")):
				if net_sess == null or int(net_sess.get("stage")) > 0:
					return true
	var tree := get_tree()
	if tree != null:
		var mp := tree.get_multiplayer()
		if mp != null and mp.has_multiplayer_peer() and mp.multiplayer_peer != null:
			if mp.multiplayer_peer.get_class() != "OfflineMultiplayerPeer":
				if mp.get_peers().size() > 0:
					return true
	return false

func _get_mp_mode_state() -> String:
	if not _is_raw_online_mp():
		return "SP"
	var g = _api.get_game() if _api != null else null
	if g == null or not is_instance_valid(g):
		return "MP_LOCKED"
	var pteam: int = _api.get_player_team()
	var cfg = g.get("cfg")
	var ng = g.get("net_game")
	var ns = ng.get_node_or_null("NetSession") if (ng is Node and is_instance_valid(ng)) else null

	# 1. Strict PvP / Versus / Battle Royale detector — ALWAYS locked, even if allow_coop_host is ON!
	var is_pvp: bool = false
	if cfg is Object and is_instance_valid(cfg):
		if bool(cfg.get("versus")) or int(cfg.get("mode")) == 11:
			is_pvp = true
	if ns is Object and is_instance_valid(ns):
		if bool(ns.get("host_versus")):
			is_pvp = true
		var hs = ns.get("human_sides")
		if hs is Array:
			var seen_teams: Dictionary = {}
			for idx in range((hs as Array).size()):
				var elem = (hs as Array)[idx]
				if elem is bool:
					if elem:
						seen_teams[idx] = true
						if idx != pteam:
							is_pvp = true
				elif elem is int or elem is float:
					var si: int = int(elem)
					seen_teams[si] = true
					if si != pteam:
						is_pvp = true
			if seen_teams.size() > 1:
				is_pvp = true
		var cl = ns.get("clients")
		if cl is Dictionary and ng is Object and is_instance_valid(ng) and ng.has_method("team_of_peer"):
			for cid in (cl as Dictionary).keys():
				var ct: int = int(ng.call("team_of_peer", int(cid)))
				if ct >= 0 and ct != pteam:
					is_pvp = true
					break
	if is_pvp:
		return "PVP_LOCKED"

	# 2. Private Co-op vs AI — only allowed when opt-in allow_coop_host is enabled on the Authoritative Host
	if not allow_coop_host:
		return "MP_LOCKED"

	var mps := _get_mp_split_script()
	if mps != null:
		if bool(mps.get("child")) or bool(mps.get("owner_joining")):
			return "COOP_HOST_MPSPLIT"
		var mps_i = mps.get("i")
		if mps_i is Object and is_instance_valid(mps_i):
			if bool(mps_i.get("active")) or int(mps_i.get("child_pid")) > 0:
				return "COOP_HOST_MPSPLIT"

	if ns is Object and is_instance_valid(ns):
		var is_h: bool = ns.has_method("is_host") and bool(ns.call("is_host"))
		var is_p: bool = ns.has_method("puppet") and bool(ns.call("puppet"))
		var is_c: bool = ns.has_method("is_client") and bool(ns.call("is_client"))
		if is_h and (not is_p) and (not is_c):
			return "COOP_HOST"
		if is_c or is_p:
			return "COOP_CLIENT"

	return "MP_LOCKED"

func is_coop_host_active() -> bool:
	return _get_mp_mode_state() == "COOP_HOST"

func is_online_mp() -> bool:
	var st: String = _get_mp_mode_state()
	return st != "SP" and st != "COOP_HOST"

func _get_friendly_human_forces(g: Object, pteam: int, pforce: int) -> Array:
	var forces: Array = [pforce]
	if g == null or not is_instance_valid(g) or not is_coop_host_active():
		return forces
	var ng = g.get("net_game")
	var ns = ng.get_node_or_null("NetSession") if (ng is Node and is_instance_valid(ng)) else null
	if ns is Object and is_instance_valid(ns) and ng is Object and is_instance_valid(ng):
		var cl = ns.get("clients")
		if cl is Dictionary and ng.has_method("team_of_peer") and ng.has_method("force_of_peer"):
			for cid in (cl as Dictionary).keys():
				if int(ng.call("team_of_peer", int(cid))) == pteam:
					var cf: int = int(ng.call("force_of_peer", int(cid)))
					if cf >= 0 and not forces.has(cf):
						forces.append(cf)
	return forces

func _guard_sp(action_label: String) -> bool:
	var st: String = _get_mp_mode_state()
	if st != "SP" and st != "COOP_HOST":
		match st:
			"PVP_LOCKED":
				_set_feedback("BLOCKED: '%s' is permanently disabled in PvP / Versus Multiplayer." % action_label, true)
			"COOP_CLIENT":
				_set_feedback("BLOCKED: In Co-op, only the Lobby Host can run '%s' (Host cheats sync to teammates)." % action_label, true)
			"COOP_HOST_MPSPLIT":
				_set_feedback("BLOCKED: Re-host the Co-op lobby with 'Allow Co-op Host' ON so Host runs authoritative sim.", true)
			_:
				_set_feedback("BLOCKED: '%s' is disabled in Online Multiplayer (enable Co-op Host in Settings for private Co-op)." % action_label, true)
		return false
	var g = _api.get_game()
	if g == null:
		_set_feedback("Game Main node not ready.", true)
		return false
	return true

# ---------------------------------------------------------------------------
# Continuous Cheat Tick (10 Hz for zero FPS overhead)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _api == null:
		return

	_hud_accum += delta
	if _hud_accum >= 0.45:
		_hud_accum = 0.0
		_refresh_live_status()

	_tick_accum += delta
	if _tick_accum < 0.1:
		return
	var tick_dt: float = _tick_accum
	_tick_accum = 0.0

	if is_online_mp():
		return

	var g = _api.get_game()
	if g == null or not is_instance_valid(g):
		return

	# Ensure SoloSplit & Co-op MpSplit stay aligned while in menu
	if not _api.is_in_match():
		_ensure_single_process_sp()
		_sync_mp_split_for_coop()
		_battle_ready_sig = 0
	else:
		# Deferred match-ready hook: Front Defend / Campaign OneMap builds asynchronously for ~25-35s
		# after match_started fires, so command/supply/fog become live much later. Re-apply active
		# persistent toggles once the live battle nodes exist.
		var cmd_r = g.get("command")
		var sup_r = g.get("supply")
		if cmd_r != null and is_instance_valid(cmd_r):
			var cur_sig: int = cmd_r.get_instance_id() ^ (sup_r.get_instance_id() if (sup_r != null and is_instance_valid(sup_r)) else 0)
			if cur_sig != _battle_ready_sig:
				_battle_ready_sig = cur_sig
				_orig_camp_fog_saved = false
				if unit_cap_override <= 0:
					_restore_front_cap_defaults()
				else:
					_apply_supply_overrides(g, true)
				if keep_fog_revealed:
					_apply_fog_reveal(g, true)
				if free_strikes_on:
					_ensure_free_strikes(g, _api.get_player_team())

	var pteam: int = _api.get_player_team()
	var pforce_v = g.get("player_force")
	var pforce: int = int(pforce_v) if (pforce_v is int or pforce_v is float) else 0
	var human_forces: Array = _get_friendly_human_forces(g, pteam, pforce)

	# 1. Continuous Resource Refill (Zero double-credit across RTS/Skirmish, 2v2/3v3, Co-op Host, Survival, Defend, Front Defend & Campaign)
	if inf_resources:
		var df_r: Object = _get_defend_mode(g)
		var eco_r: Object = _get_campaign_eco(g)
		if df_r != null and df_r.has_method("supply") and df_r.has_method("pay"):
			var ds_v = df_r.call("supply", pteam)
			if (ds_v is float or ds_v is int) and is_finite(float(ds_v)) and float(ds_v) < 10000.0:
				df_r.call("pay", pteam, 10000.0 - float(ds_v))
		elif eco_r != null and eco_r.has_method("amount") and eco_r.has_method("earn"):
			var eco_touched: bool = false
			for hf_v2 in human_forces:
				var hf2: int = int(hf_v2)
				var es_v = eco_r.call("amount", pteam, "supply", hf2)
				if (es_v is float or es_v is int) and is_finite(float(es_v)) and float(es_v) < 15000.0:
					eco_r.call("earn", pteam, "supply", 15000.0 - float(es_v), hf2)
					eco_touched = true
				var em_v = eco_r.call("amount", pteam, "manpower", hf2)
				if (em_v is float or em_v is int) and is_finite(float(em_v)) and float(em_v) < 500.0:
					eco_r.call("earn", pteam, "manpower", 500.0 - float(em_v), hf2)
					eco_touched = true
			if eco_touched:
				_publish_campaign(g)
		else:
			var sup = g.get("supply")
			if sup != null and is_instance_valid(sup):
				for hf_v in human_forces:
					var hf: int = int(hf_v)
					if sup.has_method("balance") and sup.has_method("credit"):
						var bal_v = sup.call("balance", pteam, hf)
						if bal_v is float or bal_v is int:
							var bal: float = float(bal_v)
							if is_finite(bal) and bal < 5000.0:
								sup.call("credit", pteam, 5000.0 - bal, hf)
					if sup.has_method("men"):
						var cur_men_v = sup.call("men", pteam, hf)
						if cur_men_v is float or cur_men_v is int:
							var cur_men: float = float(cur_men_v)
							if is_finite(cur_men) and cur_men < 200.0:
								_add_manpower_direct(sup, pteam, hf, 200.0 - cur_men)
		var cmd = g.get("command")
		if cmd != null and is_instance_valid(cmd):
			var sb_v = cmd.get("sandbags")
			if (sb_v is int or sb_v is float) and int(sb_v) < 999:
				cmd.set("sandbags", 999)

	# 1.5. Crash-Free Enemy AI Supply & Manpower Boost (Early Access native credit/manpower tick, zero set_script)
	if ai_supply_mult > 1.01 and _get_men_cap_script() != null:
		_ai_boost_accum += minf(tick_dt, 1.0)
		if _ai_boost_accum >= 1.0:
			_ai_boost_accum = 0.0
			_tick_ai_supply_boost_native(g, pteam)

	# 2. Free Strikes Toggle (auto-stock real strikes & nukes so HUD + sandbox calls always fire)
	if free_strikes_on:
		_ensure_free_strikes(g, pteam)

	# 2.5. Instant Recruit Toggle (fast-forwards friendly Barracks, Factory & Helipad queues)
	if instant_recruit:
		_tick_instant_recruit(g, pteam)

	# 2.55. Instant Auto-Build Toggles (Trenches/Camo Nets/Wire/Defences & Buildings/FOBs/Outposts)
	if auto_build_defences or auto_build_buildings:
		_tick_auto_build(g, pteam)

	# 2.6. Army Unit Cap & Enemy AI Supply Overrides (SupplyNet subclass)
	if unit_cap_override > 0 or ai_supply_mult > 1.01:
		_apply_supply_overrides(g)

	# 2.7. Friendly Buildings, FOBs, Outposts & Fortifications Maintenance
	if god_buildings or inf_ammo:
		_tick_friendly_buildings(g, pteam)

	# 3. Continuous Fog Reveal (keep Fog + Shroud disabled so neither units nor black/grey terrain fog return)
	if keep_fog_revealed:
		_tick_fog_reveal(g)

	# 4. Friendly Soldiers Maintenance
	if god_soldiers or inf_ammo or no_suppression or absf(soldier_speed_mult - 1.0) > 0.01:
		var soldiers: Array = _api.get_soldiers()
		for s in soldiers:
			if not (s is Object) or not is_instance_valid(s):
				continue
			if int(s.get("team")) != pteam:
				continue
			if bool(s.get("dead")):
				continue

			if god_soldiers:
				if bool(s.get("downed")) and s.has_method("revive"):
					s.call("revive")
				s.set("hp", 999999.0)
				s.set("downed", false)
				s.set("hit_limp", 0.0)
				if s.has_method("heal_wound_limp"):
					s.call("heal_wound_limp")

			if inf_ammo:
				_refill_soldier_ammo(s)

			if no_suppression:
				s.set("suppression", 0.0)
				s.set("nerve", 1.0)
				s.set("aim_spread", 0.15)
				s.set("steady_rate", 2.0)

			if absf(soldier_speed_mult - 1.0) > 0.01:
				var sid: int = s.get_instance_id()
				if not _soldier_base_speed.has(sid):
					var cur_spd: float = float(s.get("move_speed"))
					_soldier_base_speed[sid] = cur_spd if cur_spd > 0.1 else 4.48
				s.set("move_speed", float(_soldier_base_speed[sid]) * soldier_speed_mult)

	# 5. Friendly Vehicles Maintenance
	if god_vehicles or inf_ammo or instant_veh_reload:
		var vehicles: Array = _api.get_vehicles()
		for v in vehicles:
			if not (v is Object) or not is_instance_valid(v):
				continue
			if int(v.get("team")) != pteam:
				continue
			if bool(v.get("dead")):
				continue

			var vid: int = v.get_instance_id()
			var native_max: float = float(v.call("max_hp")) if v.has_method("max_hp") else float(v.get("hp"))
			if not _veh_max_hp.has(vid) or (native_max > 1.0 and native_max < 50000.0):
				_veh_max_hp[vid] = maxf(native_max, 200.0)

			if god_vehicles:
				_apply_god_to_vehicle(v)

			if inf_ammo:
				_refill_vehicle_ammo(v)

			if instant_veh_reload:
				_apply_instant_veh_reload(v)

func _refill_soldier_ammo(s: Object) -> void:
	var cls = s.get("cls")
	var mag_sz: int = int(cls.get("mag_size")) if (cls is Object and is_instance_valid(cls)) else 30
	var target_ammo: int = maxi(100, mag_sz)
	if int(s.get("ammo")) < maxi(80, mag_sz):
		s.set("ammo", target_ammo)
	if int(s.get("spare_mags")) < 12:
		s.set("spare_mags", 12)
	if int(s.get("grenades")) < 4:
		s.set("grenades", 4)
	if int(s.get("smokes")) < 4:
		s.set("smokes", 4)
	if bool(s.get("ammo_save")):
		s.set("ammo_save", false)

	# RPG / Anti-Tank & MANPADS rockets (detect via cls.rockets too even if already emptied to 0)
	var cls_rockets: int = int(cls.get("rockets")) if (cls is Object and is_instance_valid(cls)) else 0
	if cls_rockets > 0 or s.get("_rpg") != null or s.get("manpads") != null or int(s.get("rockets")) > 0:
		if int(s.get("rockets")) < 6:
			s.set("rockets", 6)
			if s.has_method("_refresh_rocket_kit"):
				s.call("_refresh_rocket_kit")

	s.set("jam_state", 0)
	s.set("jam_down", false)
	s.set("jam_rate", 0.0)

	# Carried Ammo Crates (Support Squad / Ammo Runners)
	var cc = s.get("carried_crate")
	if cc is Object and is_instance_valid(cc):
		var c_max: int = int(cc.call("full_charges")) if cc.has_method("full_charges") else 6
		if c_max > 0 and int(cc.get("charges")) < c_max:
			cc.set("charges", c_max)
			if cc.has_method("show_charges"):
				cc.call("show_charges", c_max)

	# ATGM Teams (abort any ammo-fetch run, refill missiles & spare canisters)
	var atgm = s.get("atgm_team")
	if atgm is Object and is_instance_valid(atgm):
		if int(atgm.get("run")) != 0 and atgm.has_method("_end_run"):
			atgm.call("_end_run", true)
		if int(atgm.get("missiles")) < 4:
			atgm.set("missiles", 4)
		atgm.set("back_can", true)
		atgm.set("bundle_can", true)
		atgm.set("_dry_t", 0.0)

	# Mortar Teams & Outpost Mortar Crews (abort rearm walk/load without interrupting active salvos)
	var mortar = s.get("mortar_team")
	if mortar is Object and is_instance_valid(mortar):
		var m_state: int = int(mortar.get("state"))
		if (m_state == 5 or m_state == 6) and mortar.has_method("sandbox_fill"):
			mortar.call("sandbox_fill")
		if int(mortar.get("rounds")) < 18:
			mortar.set("rounds", 18)
		mortar.set("_dry_t", 0.0)
		var mtube = mortar.get("tube")
		if mtube is Object and is_instance_valid(mtube) and mtube.has_method("_show_box"):
			mtube.call("_show_box", 4)

	# FPV Drone Operators & Outpost Drone Pilots (infinite FPV drones + infinite flight endurance)
	var dop = s.get("drone_op")
	if dop is Object and is_instance_valid(dop):
		if int(dop.get("drones_left")) < 4:
			dop.set("drones_left", 4)
		var fly = dop.get("flying")
		if fly is Object and is_instance_valid(fly) and bool(fly.get("live")):
			fly.set("_life", 0.0)
			fly.set("_jam_t", 0.0)

	# Recon Team Scout Drones (infinite battery, zero swap/spare cooldown, instant recovery if shot down)
	var rt = s.get("recon_team")
	if rt is Object and is_instance_valid(rt):
		var sd = rt.get("drone")
		if sd is Object and is_instance_valid(sd):
			if float(sd.get("battery")) < 180.0:
				sd.set("battery", 180.0)
			if float(sd.get("ready_in")) > 0.0:
				sd.set("ready_in", 0.0)
			if int(sd.get("state")) == 6:
				if sd.has_method("_go_state"):
					sd.call("_go_state", 0)
				else:
					sd.set("state", 0)

func _refill_vehicle_ammo(v: Object) -> void:
	var vkind: int = int(v.get("kind"))

	# 1. Hull ammo (Tanks, Bradley, BMP-3, Stryker, BTR, MaxxPro, Kozak-5, Technical, Utility)
	var ha = v.get("hull_ammo")
	var belt_cap: int = 0
	if ha is Object and is_instance_valid(ha):
		var tows_max: int = int(ha.get("tows_max"))
		if tows_max > 0 and int(ha.get("tows")) < tows_max:
			ha.set("tows", tows_max)
		var shells_max: int = int(ha.get("shells_max"))
		if shells_max > 0 and int(ha.get("shells")) < shells_max:
			ha.set("shells", shells_max)
		var stow_max: int = int(ha.get("stow_max"))
		if stow_max > 0 and int(ha.get("stow")) < stow_max:
			ha.set("stow", stow_max)
		ha.set("net_dry", false)
		ha.set("save", false)
		# Abort any in-progress drive/wait/load rearm trip back to FOB or Ammo Truck
		if int(ha.get("phase")) != 0 or (ha.has_method("busy") and bool(ha.call("busy"))):
			if ha.has_method("cancel"):
				ha.call("cancel")
		if ha.has_method("belt_size"):
			belt_cap = int(ha.call("belt_size", vkind))

	# 2. Ready MG / coax / autocannon belt on vehicle (uses native belt_size per vehicle kind)
	if belt_cap <= 0:
		belt_cap = int(v.call("_mg_belt_capacity")) if v.has_method("_mg_belt_capacity") else int(v.get("_mg_cap"))
	if belt_cap > 0 and int(v.get("_mg_belt")) < belt_cap:
		v.set("_mg_belt", belt_cap)

	# 3. APC / IFV coaxial PKT gun (BTR-80, etc.: 250 ready belt + 1750 stowed)
	var apc_g = v.get("apc_gun")
	if apc_g is Object and is_instance_valid(apc_g):
		if apc_g.get("pkt_cls") != null:
			if int(apc_g.get("pkt_belt")) < 250 or int(apc_g.get("pkt_stow")) < 1750:
				if apc_g.has_method("rearmed"):
					apc_g.call("rearmed")
				else:
					apc_g.set("pkt_belt", 250)
					apc_g.set("pkt_stow", 1750)

	# 4. BMP-3 coaxial PKT & 100mm gun mount (bmp3_guns.gd: 250 ready belt + 1750 stowed)
	var bmp_g = v.get("bmp_guns")
	if bmp_g is Object and is_instance_valid(bmp_g):
		if int(bmp_g.get("pkt_belt")) < 250 or int(bmp_g.get("pkt_stow")) < 1750:
			if bmp_g.has_method("rearmed"):
				bmp_g.call("rearmed")
			else:
				bmp_g.set("pkt_belt", 250)
				bmp_g.set("pkt_stow", 1750)

	# 5. Artillery / MLRS / Ballistic launchers (M119 Howitzer, Grad, TOS-1A, BM-13, Heavy Artillery, Scud)
	var ln = v.get("launcher")
	if ln is Object and is_instance_valid(ln):
		var full_r: int = int(ln.call("full_rounds")) if ln.has_method("full_rounds") else 14
		var ln_state: int = int(ln.get("state"))
		if ln_state >= 4:
			# Abort REARM_DRIVE (4) / REARM_LOAD (5) immediately via native sandbox_fill()
			if ln.has_method("sandbox_fill"):
				ln.call("sandbox_fill")
			else:
				ln.set("state", 0)
				if full_r > 0:
					ln.set("rounds", full_r)
			ln.set("_rearm_t", 0.0)
			ln.set("_topping", false)
		elif full_r > 0 and int(ln.get("rounds")) < full_r:
			ln.set("rounds", full_r)
			if ln.has_method("_sync_noses"):
				ln.call("_sync_noses")
			elif ln.has_method("_sync_rockets"):
				ln.call("_sync_rockets")

	# 6. Air Defence / SPAA & SAMs (both Gepard flak_guns.gd AND SAM air_defence.gd via spec.rounds)
	var aad = v.get("aad")
	if aad is Object and is_instance_valid(aad):
		var max_r: int = int(aad.get("max_rounds")) if aad.get("max_rounds") != null else 0
		if max_r <= 0:
			var aad_spec = aad.get("spec")
			if aad_spec is Dictionary and aad_spec.has("rounds"):
				max_r = int(aad_spec.get("rounds", 0))
		var cur_aad: int = int(aad.get("rounds"))
		var aad_state: int = int(aad.get("state"))
		if (max_r > 0 and cur_aad < max_r) or aad_state == 1:
			if aad.has_method("sandbox_fill"):
				aad.call("sandbox_fill")
			elif max_r > 0:
				aad.set("rounds", max_r)
				aad.set("state", 0)
			aad.set("_rearm_t", 0.0)

	# 7. Helicopters (Apache, Hind & Black Hawk — Hellfires, rockets, flares, 3D stores, door miniguns & rearm state)
	var heli = v.get("heli")
	if heli is Object and is_instance_valid(heli):
		var stores_changed: bool = false
		var hf_max: int = int(heli.get("hellfires_max"))
		if hf_max > 0 and int(heli.get("hellfires")) < hf_max:
			heli.set("hellfires", hf_max)
			stores_changed = true
		var rk_max: int = int(heli.get("rockets_max"))
		if rk_max > 0 and int(heli.get("rockets")) < rk_max:
			heli.set("rockets", rk_max)
			stores_changed = true
		if int(heli.get("flares")) < 4:
			heli.set("flares", 4)
		if stores_changed and heli.has_method("_show_stores"):
			heli.call("_show_stores")
		if bool(heli.get("_going_home")):
			heli.set("_going_home", false)
		if bool(heli.get("rearm_short")):
			heli.set("rearm_short", false)
		if float(heli.get("_rearm_t")) > 0.0:
			heli.set("_rearm_t", 0.0)
		if float(heli.get("_empty_t")) > 0.0:
			heli.set("_empty_t", 0.0)
		if float(heli.get("net_rearm_left")) > 0.0:
			heli.set("net_rearm_left", 0.0)
		var dg = heli.get("door_gun")
		if dg is Object and is_instance_valid(dg):
			if dg.has_method("belt") and dg.has_method("belt_full") and dg.has_method("reload"):
				if int(dg.call("belt")) < int(dg.call("belt_full")):
					dg.call("reload")

	# 8. Onboard infantry resupply crates, Ammo Truck stock & Vehicle Roof MANPADS (DeckMount)
	var cr = v.get("crates")
	if cr is Object and is_instance_valid(cr):
		var c_cap: int = int(cr.get("cap"))
		if c_cap > 0 and int(cr.get("stock")) < c_cap:
			cr.set("stock", c_cap)
			if cr.has_method("_show_boxes"):
				cr.call("_show_boxes")
	var am = v.get("ammo")
	if am is Object and is_instance_valid(am):
		var s_max: float = float(am.call("stock_max")) if am.has_method("stock_max") else 6.0
		if s_max > 0.0 and float(am.get("stock")) < s_max:
			am.set("stock", s_max)
		if am.has_method("tubes_max"):
			var t_max: int = int(am.call("tubes_max"))
			if t_max > 0 and int(am.get("tubes")) < t_max:
				am.set("tubes", t_max)
	var dm := _get_deck_mount_script()
	if dm != null and dm.has_method("racked") and bool(dm.call("racked", v)):
		if dm.has_method("rounds") and dm.has_method("set_rounds"):
			if int(dm.call("rounds", v)) < 6:
				dm.call("set_rounds", v, 6)

func _apply_instant_veh_reload(v: Object) -> void:
	v.set("_reload_t", 0.0)
	v.set("_mg_reload", 0.0)
	v.set("_tow_t", 0.0)
	var apc_g = v.get("apc_gun")
	if apc_g is Object and is_instance_valid(apc_g):
		apc_g.set("_pkt_reload", 0.0)
	var bmp_g = v.get("bmp_guns")
	if bmp_g is Object and is_instance_valid(bmp_g):
		bmp_g.set("_main_t", 0.0)
		bmp_g.set("_pkt_reload", 0.0)
	var ln = v.get("launcher")
	if ln is Object and is_instance_valid(ln):
		ln.set("_reload_left", 0.0)
		ln.set("_shot_t", 0.0)
		ln.set("_rearm_t", 0.0)
	var aad = v.get("aad")
	if aad is Object and is_instance_valid(aad):
		aad.set("_rearm_t", 0.0)
		aad.set("_next_ok", 0.0)
		var heat = aad.get("_heat")
		if heat is Array:
			var h_arr: Array = heat
			for hi in range(h_arr.size()):
				h_arr[hi] = 0.0
		var gcd = aad.get("_gun_cd")
		if gcd is Array:
			var cd_arr: Array = gcd
			for ci in range(cd_arr.size()):
				cd_arr[ci] = 0.0
	var heli = v.get("heli")
	if heli is Object and is_instance_valid(heli):
		heli.set("_hf_t", 0.0)
		heli.set("_cannon_t", 0.0)
		heli.set("_ripple_t", 0.0)
		heli.set("_rearm_t", 0.0)
		heli.set("_fire_heat", 0.0)
	var zu = v.get("zu")
	if zu is Object and is_instance_valid(zu):
		zu.set("_heat", 0.0)
		zu.set("_cd", 0.0)

func _apply_god_to_vehicle(v: Object) -> void:
	v.set("hp", 999999.0)
	v.set("tracks_dead", false)
	v.set("mobility", 1.0)
	v.set("fuel_dry", false)
	v.set("_burn_t", 0.0)
	v.set("_cook_burn", 0.0)
	v.set("era_spent", 0)
	if v.has_method("gear_damaged") and bool(v.call("gear_damaged")) and v.has_method("repair_gear"):
		v.call("repair_gear")
	var crew = v.get("crew")
	if crew is Object and is_instance_valid(crew):
		var alive = crew.get("alive")
		if alive is Array:
			var alive_arr: Array = alive
			for ci in range(alive_arr.size()):
				alive_arr[ci] = true

func _restore_vehicle_hp() -> void:
	if _api == null:
		return
	var pteam: int = _api.get_player_team()
	for v in _api.get_vehicles():
		if not (v is Object) or not is_instance_valid(v) or bool(v.get("dead")):
			continue
		if int(v.get("team")) != pteam:
			continue
		var cur_hp: float = float(v.get("hp"))
		if cur_hp > 50000.0:
			var vid: int = v.get_instance_id()
			var target_hp: float = float(v.call("max_hp")) if v.has_method("max_hp") else float(_veh_max_hp.get(vid, 300.0))
			v.set("hp", maxf(target_hp, 100.0))

func _restore_soldier_hp() -> void:
	if _api == null:
		return
	var pteam: int = _api.get_player_team()
	for s in _api.get_soldiers():
		if not (s is Object) or not is_instance_valid(s) or bool(s.get("dead")):
			continue
		if int(s.get("team")) != pteam:
			continue
		if float(s.get("hp")) > 50000.0:
			s.set("hp", 100.0)

func _restore_soldier_speeds() -> void:
	if _api == null:
		return
	for s in _api.get_soldiers():
		if s is Object and is_instance_valid(s):
			var sid: int = s.get_instance_id()
			if _soldier_base_speed.has(sid):
				s.set("move_speed", float(_soldier_base_speed[sid]))

func _parse_unit_cap_preset(label: String) -> int:
	if "9999" in label or "Unlimited" in label:
		return 9999
	if "1000" in label:
		return 1000
	if "500" in label:
		return 500
	if "250" in label:
		return 250
	return 0

func _parse_ai_supply_preset(label: String) -> float:
	if "2500" in label or "25x" in label:
		return 25.0
	if "1000" in label or "10x" in label:
		return 10.0
	if "500" in label or "5x" in label:
		return 5.0
	if "300" in label or "3x" in label:
		return 3.0
	return 1.0

func _collect_friendly_buildings(g: Object, pteam: int) -> Array:
	var out: Array = []
	if g == null or not is_instance_valid(g):
		return out
	var seen: Dictionary = {}
	var sup = g.get("supply")
	if sup is Object and is_instance_valid(sup):
		for key in ["fobs", "facilities", "posts"]:
			var arr = sup.get(key)
			if arr is Array:
				for item in arr:
					if item is Object and is_instance_valid(item):
						var iid: int = item.get_instance_id()
						if seen.has(iid):
							continue
						var t = item.get("team")
						if t != null and int(t) == pteam:
							seen[iid] = true
							out.append(item)
	for gkey in ["bunkers", "forts", "towers", "nests", "pits"]:
		var garr = g.get(gkey)
		if garr is Array:
			for gitem in garr:
				if gitem is Object and is_instance_valid(gitem):
					var giid: int = gitem.get_instance_id()
					if seen.has(giid):
						continue
					var gt = gitem.get("team")
					if gt != null and int(gt) == pteam:
						seen[giid] = true
						out.append(gitem)
	# Survival mode defended Town HQ
	var surv = g.get("survival")
	if surv is Object and is_instance_valid(surv):
		var shq = surv.get("hq")
		if shq is Object and is_instance_valid(shq):
			var siid: int = shq.get_instance_id()
			if not seen.has(siid):
				seen[siid] = true
				out.append(shq)
	return out

func _apply_god_to_building(b: Object) -> void:
	if b.get("dead") == true or b.get("destroyed") == true or b.get("ruined") == true:
		return
	var cur = b.get("hp")
	if cur == null:
		return
	var bid: int = b.get_instance_id()
	var native_max: float = float(b.call("max_hp")) if b.has_method("max_hp") else float(cur)
	if not _bldg_max_hp.has(bid) or (native_max > 1.0 and native_max < 50000.0):
		_bldg_max_hp[bid] = maxf(native_max, 200.0)
	# Never set `invulnerable = true` on FOBs/Outposts: Defilade's outpost_place.gd
	# skips FOBs with `invulnerable == true`, causing Outpost placement to report
	# "NEEDS A FORWARD BASE". Using a 999,999 HP buffer keeps FOBs, Outposts,
	# Facilities & fortifications invincible while integrity() still clamps to 100%.
	b.set("hp", 999999.0)

func _refill_building_ammo(b: Object) -> bool:
	var touched: bool = false
	if b.has_method("ammo_max") and b.get("ammo") != null:
		var amax: float = float(b.call("ammo_max"))
		if amax > 0.0 and float(b.get("ammo")) < amax:
			b.set("ammo", amax)
		touched = true
	# MG Nests & Outpost Heavy Machine Guns (mg_nest.gd: belt = 96, belts = 3)
	if b.get("belt") != null and b.get("belts") != null:
		if int(b.get("belt")) < 96:
			b.set("belt", 96)
		if int(b.get("belts")) < 3:
			b.set("belts", 3)
		if bool(b.get("left_empty")):
			b.set("left_empty", false)
		touched = true
	return touched

func _refill_world_ammo(g: Object, pteam: int) -> void:
	if g == null or not is_instance_valid(g):
		return
	# Deployed friendly Ammo Crates (Support Squad / Ammo Runners)
	var crates = g.get("crates")
	if crates is Array:
		for cr in crates:
			if cr is Object and is_instance_valid(cr) and int(cr.get("team")) == pteam:
				var c_max: int = int(cr.call("full_charges")) if cr.has_method("full_charges") else 6
				if c_max > 0 and int(cr.get("charges")) < c_max:
					cr.set("charges", c_max)
					if cr.has_method("show_charges"):
						cr.call("show_charges", c_max)
	# Live friendly FPV Drones in flight (keep battery/endurance full)
	var drones = g.get("drones")
	if drones is Array:
		for dr in drones:
			if dr is Object and is_instance_valid(dr) and int(dr.get("team")) == pteam:
				if bool(dr.get("live")):
					if dr.get("_life") != null:
						dr.set("_life", 0.0)
					if dr.get("_jam_t") != null:
						dr.set("_jam_t", 0.0)
					if dr.get("battery") != null and float(dr.get("battery")) < 180.0:
						dr.set("battery", 180.0)
	# Friendly FOB C-RAM Base Defence Turrets (Early Access Cram: MAG = 1550)
	var cram_scr := _get_cram_script()
	if cram_scr != null and cram_scr.has_method("of_team"):
		var crams = cram_scr.call("of_team", pteam)
		if crams is Array:
			for cm in crams:
				if cm is Object and is_instance_valid(cm) and not bool(cm.get("wrecked")):
					if int(cm.get("rounds")) < 1550:
						cm.set("rounds", 1550)
					if float(cm.get("_reload_t")) > 0.0:
						cm.set("_reload_t", 0.0)

func _tick_friendly_buildings(g: Object, pteam: int) -> void:
	var bldgs: Array = _collect_friendly_buildings(g, pteam)
	for b in bldgs:
		if god_buildings:
			_apply_god_to_building(b)
		if inf_ammo:
			_refill_building_ammo(b)
	if god_buildings:
		# Front Defend: prevent enemy HQ capture timer loss & keep friendly Airfields/FOB intact
		var fd_sys: Object = _get_campaign_system(g, "frontdefend")
		if fd_sys != null:
			var hqt = fd_sys.get("hq_t")
			if (hqt is float or hqt is int) and float(hqt) > 0.0:
				fd_sys.set("hq_t", 0.0)
			if fd_sys.get("hq_held") != null:
				fd_sys.set("hq_held", false)
		var ca_sys: Object = _get_campaign_system(g, "air")
		if ca_sys != null:
			var flds = ca_sys.get("fields")
			if flds is Array:
				for fld in (flds as Array):
					if fld is Dictionary and int(fld.get("side", -1)) == pteam and bool(fld.get("lost", false)):
						fld["lost"] = false
		# Survival: prevent Town HQ breach loss while Building/HQ God Mode is active
		var surv = g.get("survival")
		if surv is Object and is_instance_valid(surv):
			var br = surv.get("breach")
			if (br is float or br is int) and float(br) > 0.0:
				surv.set("breach", 0.0)
	if inf_ammo:
		_refill_world_ammo(g, pteam)
		# Front Defend / Campaign: keep friendly campaign artillery racks & fuel full if active
		var arty_sys: Object = _get_campaign_system(g, "artillery")
		if arty_sys != null:
			var rack = arty_sys.get("_rack")
			if rack is Dictionary:
				var war_a = arty_sys.get("war")
				if war_a is Object and is_instance_valid(war_a) and war_a.has_method("unit"):
					for rk in (rack as Dictionary).keys():
						var ru = war_a.call("unit", int(rk))
						if ru is Object and is_instance_valid(ru) and int(ru.get("side")) == pteam:
							var rv = rack[rk]
							if (rv is float or rv is int) and float(rv) < 24.0:
								rack[rk] = 24.0
		var fuel_sys: Object = _get_campaign_system(g, "fuel")
		if fuel_sys != null and bool(fuel_sys.get("on")):
			var ftanks = fuel_sys.get("tanks")
			if ftanks is Dictionary:
				var war_f = fuel_sys.get("war")
				if war_f is Object and is_instance_valid(war_f) and war_f.has_method("unit"):
					for fk in (ftanks as Dictionary).keys():
						var fu = war_f.call("unit", int(fk))
						if fu is Object and is_instance_valid(fu) and int(fu.get("side")) == pteam:
							var fv = ftanks[fk]
							if (fv is float or fv is int) and float(fv) < 500.0:
								ftanks[fk] = 500.0

func _restore_building_hp() -> void:
	if _api == null:
		return
	var g = _api.get_game()
	if g == null or not is_instance_valid(g):
		return
	var pteam: int = _api.get_player_team()
	var bldgs: Array = _collect_friendly_buildings(g, pteam)
	for b in bldgs:
		var cur = b.get("hp")
		if cur != null and float(cur) > 50000.0:
			var bid: int = b.get_instance_id()
			var target_hp: float = float(b.call("max_hp")) if b.has_method("max_hp") else float(_bldg_max_hp.get(bid, 900.0))
			b.set("hp", maxf(target_hp, 200.0))

func _get_cram_script() -> Script:
	if not _cram_checked:
		_cram_checked = true
		if ResourceLoader.exists("res://scripts/weapons/cram.gd"):
			var sc = ResourceLoader.load("res://scripts/weapons/cram.gd")
			if sc is Script:
				_cram_script = sc
	return _cram_script

func _get_deck_mount_script() -> Script:
	if not _deck_mount_checked:
		_deck_mount_checked = true
		if ResourceLoader.exists("res://scripts/vehicles/deck_mount.gd"):
			var sc = ResourceLoader.load("res://scripts/vehicles/deck_mount.gd")
			if sc is Script:
				_deck_mount_script = sc
	return _deck_mount_script

func _get_faction_script() -> Script:
	if not _faction_checked:
		_faction_checked = true
		if ResourceLoader.exists("res://scripts/core/faction.gd"):
			var sc = ResourceLoader.load("res://scripts/core/faction.gd")
			if sc is Script:
				_faction_script = sc
	return _faction_script

func _get_men_cap_script() -> Script:
	if not _men_cap_loaded:
		_men_cap_loaded = true
		if ResourceLoader.exists("res://scripts/logistics/men_cap.gd"):
			var sc = ResourceLoader.load("res://scripts/logistics/men_cap.gd")
			if sc is Script:
				_men_cap_script = sc
				var cap_on: bool = bool(_men_cap_script.call("on")) if _men_cap_script.has_method("on") else true
				if not cap_on:
					_native_men_cap = 0
				elif _men_cap_script.has_method("limit"):
					var cur_lim: int = int(_men_cap_script.call("limit"))
					_native_men_cap = cur_lim if (cur_lim > 0 and cur_lim <= 500) else 0
	return _men_cap_script

func _get_army_cap_script() -> Script:
	if not _army_cap_loaded:
		_army_cap_loaded = true
		if ResourceLoader.exists("res://scripts/logistics/army_cap.gd"):
			var sc = ResourceLoader.load("res://scripts/logistics/army_cap.gd")
			if sc is Script:
				_army_cap_script = sc
				_orig_ac_shell_off = bool(sc.get("shell_off"))
	return _army_cap_script

func _get_front_cap_script() -> Script:
	if not _front_cap_loaded:
		_front_cap_loaded = true
		if ResourceLoader.exists("res://scripts/logistics/front_cap.gd"):
			var sc = ResourceLoader.load("res://scripts/logistics/front_cap.gd")
			if sc is Script:
				_front_cap_script = sc
				_orig_fc_on = bool(sc.call("on")) if sc.has_method("on") else true
				var sr: int = int(sc.call("side_room")) if sc.has_method("side_room") else 75
				_orig_fc_room = sr if (sr > 0 and sr < 500) else 75
	return _front_cap_script

func _reset_cap_baselines() -> void:
	_orig_cfg_id = 0
	_orig_eco_id = 0
	_orig_hunt_id = 0
	_orig_hunt_caps.clear()

func _get_campaign_system(g: Object, sys_name: String) -> Object:
	if g == null or not is_instance_valid(g):
		return null
	var camp = g.get("campaign")
	if not (camp is Object) or not is_instance_valid(camp):
		return null
	var war = camp.get("war")
	if not (war is Object) or not is_instance_valid(war):
		return null
	if war.has_method("system"):
		var sy = war.call("system", sys_name)
		if sy is Object and is_instance_valid(sy):
			return sy
	return null

func _get_campaign_eco(g: Object) -> Object:
	return _get_campaign_system(g, "economy")

func _publish_campaign(g: Object) -> void:
	if g == null or not is_instance_valid(g):
		return
	var camp = g.get("campaign")
	if not (camp is Object) or not is_instance_valid(camp):
		return
	if camp.has_method("_purses_to_battle"):
		camp.call("_purses_to_battle")
	if camp.has_method("_publish"):
		camp.call("_publish")

func _restore_front_cap_defaults() -> void:
	var fc: Script = _get_front_cap_script()
	if fc != null and fc.has_method("set_on"):
		var cur_r: int = int(fc.call("side_room")) if fc.has_method("side_room") else _orig_fc_room
		var cur_on: bool = bool(fc.call("on")) if fc.has_method("on") else _orig_fc_on
		if cur_on != _orig_fc_on or cur_r != _orig_fc_room:
			fc.call("set_on", _orig_fc_on, _orig_fc_room)

func _get_defend_mode(g: Object) -> Object:
	if g == null or not is_instance_valid(g):
		return null
	var hunt = g.get("hunt")
	if hunt is Object and is_instance_valid(hunt):
		var df = hunt.get("defend")
		if df is Object and is_instance_valid(df):
			return df
	return null

func _sync_native_men_cap(cap_int: int) -> bool:
	var mc: Script = _get_men_cap_script()
	if mc == null or not mc.has_method("set_limit"):
		return false
	# On Early Access, MenCap is legacy/disabled (_native_men_cap == 0) — NEVER turn it ON!
	# Only keep it off (0) on Early Access; on Demo builds (_native_men_cap > 0), apply custom limit.
	var target: int = 0
	if _native_men_cap > 0:
		target = cap_int if cap_int > 0 else _native_men_cap
	var cur: int = int(mc.call("limit")) if mc.has_method("limit") else -1
	if cur != target:
		mc.call("set_limit", target)
		if mc.has_method("forget"):
			mc.call("forget", 0)
			mc.call("forget", 1)
			mc.call("forget", 2)
		return true
	return false

func _apply_early_access_multi_mode_caps(g: Object, cap_int: int) -> bool:
	var changed: bool = false
	if g == null or not is_instance_valid(g):
		return false
	var pteam: int = _api.get_player_team() if _api != null else 0

	# 1. Early Access ArmyCap + MatchConfig (RTS / Skirmish / Survival / Multi-Seat)
	var ac: Script = _get_army_cap_script()
	var cfg = g.get("cfg")
	if ac != null and cfg is Object and is_instance_valid(cfg):
		var cid: int = cfg.get_instance_id()
		if _orig_cfg_id != cid:
			_orig_cfg_id = cid
			_orig_cfg_army_cap = int(cfg.get("army_cap"))
			_orig_cfg_army_each = int(cfg.get("army_each"))
		if cap_int <= 0:
			if int(cfg.get("army_cap")) != _orig_cfg_army_cap:
				cfg.set("army_cap", _orig_cfg_army_cap)
				changed = true
			if int(cfg.get("army_each")) != _orig_cfg_army_each:
				cfg.set("army_each", _orig_cfg_army_each)
				changed = true
			if bool(ac.get("shell_off")) != _orig_ac_shell_off:
				ac.set("shell_off", _orig_ac_shell_off)
				changed = true
		elif cap_int >= 9999:
			if int(cfg.get("army_cap")) != 9999:
				cfg.set("army_cap", 9999)
				changed = true
			if int(cfg.get("army_each")) != 9999:
				cfg.set("army_each", 9999)
				changed = true
			if not bool(ac.get("shell_off")):
				ac.set("shell_off", true)
				changed = true
		else:
			if bool(ac.get("shell_off")):
				ac.set("shell_off", false)
				changed = true
			if int(cfg.get("army_cap")) != cap_int:
				cfg.set("army_cap", cap_int)
				changed = true
			if int(cfg.get("army_each")) != cap_int:
				cfg.set("army_each", cap_int)
				changed = true
		if changed and ac.has_method("forget"):
			for t_i in range(6):
				ac.call("forget", t_i)

	# 2. Early Access FrontCap + CampaignEconomy (Front Defend & Campaign / Frontline)
	var eco: Object = _get_campaign_eco(g)
	var fc: Script = _get_front_cap_script()
	if eco != null:
		var eco_changed: bool = false
		var eid: int = eco.get_instance_id()
		if _orig_eco_id != eid:
			_orig_eco_id = eid
			_orig_eco_room_off = bool(eco.get("room_off"))
			var re_orig = eco.get("room_each")
			_orig_eco_room_each = (re_orig as PackedInt32Array).duplicate() if re_orig is PackedInt32Array else PackedInt32Array()
			var base_c: int = int(eco.call("cap_of", 0, 0)) if eco.has_method("cap_of") else 75
			_orig_eco_base_cap = base_c if (base_c > 0 and base_c < 500) else _orig_fc_room
		var p_side: int = clampi(pteam, 0, 1)
		var e_side: int = 1 - p_side
		if cap_int <= 0:
			if bool(eco.get("room_off")) != _orig_eco_room_off:
				eco.set("room_off", _orig_eco_room_off)
				eco_changed = true
			var cur_re = eco.get("room_each")
			if not (cur_re is PackedInt32Array) or (cur_re as PackedInt32Array) != _orig_eco_room_each:
				eco.set("room_each", _orig_eco_room_each.duplicate())
				eco_changed = true
			if fc != null and fc.has_method("set_on"):
				var fc_cur_room: int = int(fc.call("side_room")) if fc.has_method("side_room") else -1
				var fc_cur_on: bool = bool(fc.call("on")) if fc.has_method("on") else true
				if fc_cur_on != _orig_fc_on or fc_cur_room != _orig_fc_room or eco_changed:
					fc.call("set_on", _orig_fc_on, _orig_fc_room)
					if fc.has_method("begin"):
						fc.call("begin", eco)
					eco_changed = true
		elif cap_int >= 9999 and unit_cap_all_teams:
			if not bool(eco.get("room_off")):
				eco.set("room_off", true)
				eco_changed = true
			var cur_re_u = eco.get("room_each")
			if cur_re_u is PackedInt32Array and (cur_re_u as PackedInt32Array).size() > 0:
				eco.set("room_each", PackedInt32Array())
				eco_changed = true
			if fc != null and fc.has_method("set_on"):
				var fc_r_u: int = int(fc.call("side_room")) if fc.has_method("side_room") else 0
				if fc_r_u < 9999:
					fc.call("set_on", true, 9999)
					if fc.has_method("begin"):
						fc.call("begin", eco)
					eco_changed = true
		else:
			if bool(eco.get("room_off")):
				eco.set("room_off", false)
				eco_changed = true
			var want_p: int = cap_int
			var want_e: int = cap_int if unit_cap_all_teams else _orig_eco_base_cap
			var target_re := PackedInt32Array()
			target_re.resize(8)
			for fi in range(4):
				target_re[p_side * 4 + fi] = want_p
				target_re[e_side * 4 + fi] = want_e
			var cur_re2 = eco.get("room_each")
			if not (cur_re2 is PackedInt32Array) or (cur_re2 as PackedInt32Array) != target_re:
				eco.set("room_each", target_re)
				eco_changed = true
			if fc != null and fc.has_method("set_on"):
				var want_fc_r: int = cap_int if unit_cap_all_teams else maxi(_orig_fc_room, _orig_eco_base_cap)
				var cur_fc_r: int = int(fc.call("side_room")) if fc.has_method("side_room") else -1
				if cur_fc_r != want_fc_r:
					fc.call("set_on", true, want_fc_r)
					if fc.has_method("begin"):
						fc.call("begin", eco)
					eco_changed = true
		if eco_changed:
			changed = true
			# Immediately recount FrontCap so FrontCap.fits() unlocks on frame 0 and BasePanel updates live!
			if fc != null and fc.has_method("recount"):
				fc.call("recount", eco, g)
			_publish_campaign(g)

	# 3. Early Access Defend (THE LINE / ENCIRCLED) & Search and Destroy (Hunt)
	var hunt = g.get("hunt")
	if hunt is Object and is_instance_valid(hunt):
		var hid: int = hunt.get_instance_id()
		var slots = hunt.get("slots")
		var df = hunt.get("defend")
		if _orig_hunt_id != hid:
			_orig_hunt_id = hid
			_orig_hunt_caps.clear()
			if slots is Object and is_instance_valid(slots):
				var sc_raw = slots.get("caps")
				if sc_raw is Dictionary:
					_orig_hunt_caps = (sc_raw as Dictionary).duplicate(true)
			if df is Object and is_instance_valid(df):
				_orig_def_total = int(df.get("def_total"))
				_orig_att_total = int(df.get("att_total"))
		if slots is Object and is_instance_valid(slots):
			var caps_d = slots.get("caps")
			if caps_d is Dictionary:
				var cd: Dictionary = caps_d
				for seat_k in cd.keys():
					var seat_s: String = str(seat_k)
					var orig_c: int = int(_orig_hunt_caps.get(seat_k, int(cd[seat_k])))
					var target_c: int = orig_c
					if cap_int > 0:
						var s_side: int = int(slots.call("side_of", seat_s)) if slots.has_method("side_of") else (0 if seat_s.begins_with("w") else 1)
						if unit_cap_all_teams or s_side == pteam:
							target_c = cap_int
					if int(cd[seat_k]) != target_c:
						cd[seat_k] = target_c
						changed = true
		if df is Object and is_instance_valid(df):
			var want_def: int = _orig_def_total
			var want_att: int = _orig_att_total
			if cap_int > 0:
				var d_seats: int = maxi(1, int(df.get("def_seats")))
				var a_seats: int = maxi(1, int(df.get("att_seats")))
				if unit_cap_all_teams or pteam == 0:
					want_def = maxi(_orig_def_total, cap_int * d_seats)
				if unit_cap_all_teams or pteam == 1:
					want_att = maxi(_orig_att_total, cap_int * a_seats)
			if int(df.get("def_total")) != want_def:
				df.set("def_total", want_def)
				changed = true
			if int(df.get("att_total")) != want_att:
				df.set("att_total", want_att)
				changed = true
	return changed

func _ensure_supply_cap_script(sup: Object) -> bool:
	if sup == null or not is_instance_valid(sup):
		return false
	if sup.get("se_cap_override") != null:
		return true
	var orig_scr = sup.get_script()
	if not (orig_scr is Script):
		return false
	var res_path: String = (orig_scr as Script).resource_path
	if res_path.is_empty():
		return false
	if _supply_cap_script == null:
		var sub := GDScript.new()
		sub.source_code = """extends "%s"

var se_cap_team: int = 0
var se_cap_override: float = -1.0
var se_native_cap: float = 0.0
var se_cap_all_teams: bool = false
var se_ai_supply_mult: float = 1.0
var se_ai_boost_men: bool = true
var _se_in_deliv: bool = false
var _se_in_men: bool = false

func force_cap(team: int) -> float:
	if se_cap_override > 0.0:
		if se_cap_all_teams or team == se_cap_team:
			return se_cap_override
		if se_native_cap > 0.0:
			return se_native_cap
	return super.force_cap(team)

func has_force_room(team: int, weight: float = 1.0) -> bool:
	if se_cap_override > 0.0:
		if se_cap_all_teams or team == se_cap_team:
			return float(force_used(team)) + weight <= se_cap_override
		if se_native_cap > 0.0:
			return float(force_used(team)) + weight <= se_native_cap
	return super.has_force_room(team, weight)

func _se_ai_cap_blocked(team: int, kind: int, unit: int) -> bool:
	if se_cap_override <= 0.0 or se_cap_all_teams or team == se_cap_team or se_native_cap <= 0.0:
		return false
	var need_men: int = int(call("men_for", kind, unit)) if has_method("men_for") else 0
	var w_cap: float = 2.0 if (kind == 1 or unit == 210) else 1.0
	if kind == 0 or unit == 210:
		w_cap = maxf(w_cap, float(need_men))
	return float(force_used(team)) + w_cap > se_native_cap

func _se_native_cap_blocked(team: int, weight: float) -> bool:
	if not bool(super.has_force_room(team, 1.0)):
		return true
	if not bool(super.has_force_room(team, weight)):
		return true
	var nat_cap: float = float(super.force_cap(team))
	if not is_inf(nat_cap) and nat_cap > 0.0 and nat_cap < 1e8 and float(force_used(team)) + weight > nat_cap:
		return true
	return false

func _se_bypass_train(team: int, f, kind: int, unit: int, cost: float, check_q: bool) -> bool:
	if f == null or not is_instance_valid(f):
		return false
	if se_cap_override <= 0.0 or not (se_cap_all_teams or team == se_cap_team):
		return false
	if not bool(f.get("built")):
		return false
	if f.has_method("orphaned") and bool(f.call("orphaned")):
		return false
	var need_men: int = int(call("men_for", kind, unit)) if has_method("men_for") else 0
	var w_cap: float = 2.0 if (kind == 1 or unit == 210) else 1.0
	if kind == 0 or unit == 210:
		w_cap = maxf(w_cap, float(need_men))
	var w_nat: float = maxf(w_cap, float(need_men) + (2.0 if kind == 1 else 0.0))
	if unit == 210:
		w_nat = maxf(w_nat, 16.0)
	if not _se_native_cap_blocked(team, w_nat):
		return false
	if float(force_used(team)) + w_cap > se_cap_override:
		return false
	if check_q:
		var q = f.get("queue")
		if q is Array and q.size() >= 8:
			return false
	var f_force: int = int(f.get("force"))
	if has_method("aircraft_unit") and bool(call("aircraft_unit", unit)):
		if has_method("hinds_over_pads") and bool(call("hinds_over_pads", team, f_force)):
			return false
	if need_men > 0 and not bool(has_men(team, need_men, f_force)):
		return false
	if cost > 0.0 and float(balance(team, f_force)) < cost:
		return false
	if cost > 0.0 and not bool(spend(team, cost, f_force)):
		return false
	if need_men > 0:
		spend_men(team, need_men, f_force)
	f.call("order", unit, cost, need_men, f_force)
	return true

func train(team: int, kind: int, unit: int, cost: float, below: bool = false, want = null):
	if _se_ai_cap_blocked(team, kind, unit):
		return null
	var res = super.train(team, kind, unit, cost, below, want)
	if res != null:
		return res
	if se_cap_override > 0.0 and (se_cap_all_teams or team == se_cap_team):
		var f = producer(team, kind, true, below, -1, false, want)
		if f != null and _se_bypass_train(team, f, kind, unit, cost, false):
			return f
	return null

func train_at(team: int, at, unit: int, cost: float) -> bool:
	if at != null and is_instance_valid(at) and _se_ai_cap_blocked(team, int(at.get("kind")), unit):
		return false
	if super.train_at(team, at, unit, cost):
		return true
	if se_cap_override > 0.0 and (se_cap_all_teams or team == se_cap_team) and at != null and is_instance_valid(at):
		return _se_bypass_train(team, at, int(at.get("kind")), unit, cost, true)
	return false

func delivery_value(f) -> float:
	if _se_in_deliv:
		return float(super.delivery_value(f))
	_se_in_deliv = true
	var base_v: float = float(super.delivery_value(f))
	_se_in_deliv = false
	if se_ai_supply_mult > 1.01 and f is Object and is_instance_valid(f) and int(f.get("team")) != se_cap_team:
		return round(base_v * se_ai_supply_mult)
	return base_v

func delivery_load(f) -> float:
	if _se_in_deliv:
		return float(super.delivery_load(f))
	_se_in_deliv = true
	var base_l: float = float(super.delivery_load(f))
	_se_in_deliv = false
	if se_ai_supply_mult > 1.01 and f is Object and is_instance_valid(f) and int(f.get("team")) != se_cap_team:
		return round(base_l * se_ai_supply_mult)
	return base_l

func men_rate(team: int) -> float:
	if _se_in_men:
		return float(super.men_rate(team))
	_se_in_men = true
	var base_r: float = float(super.men_rate(team))
	_se_in_men = false
	if se_ai_supply_mult > 1.01 and se_ai_boost_men and team != se_cap_team:
		return base_r * se_ai_supply_mult
	return base_r

func men_max(team: int, force: int = -1) -> float:
	if _se_in_men:
		return float(super.men_max(team, force))
	_se_in_men = true
	var base_m: float = float(super.men_max(team, force))
	_se_in_men = false
	if se_ai_supply_mult > 1.01 and se_ai_boost_men and team != se_cap_team:
		return base_m * se_ai_supply_mult
	return base_m
""" % res_path
		if sub.reload() != OK:
			return false
		_supply_cap_script = sub
	# Preserve every live script variable and all Node processing flags across set_script()
	var saved: Dictionary = {}
	for p in sup.get_property_list():
		if (int(p.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var pn: String = str(p.get("name", ""))
			saved[pn] = sup.get(pn)
	var was_phys: bool = sup.is_physics_processing() if sup is Node else false
	var was_proc: bool = sup.is_processing() if sup is Node else false
	var was_inp: bool = sup.is_processing_input() if sup is Node else false
	var was_unh: bool = sup.is_processing_unhandled_input() if sup is Node else false
	var was_ukey: bool = sup.is_processing_unhandled_key_input() if sup is Node else false
	sup.set_script(_supply_cap_script)
	for pn in saved.keys():
		sup.set(pn, saved[pn])
	if sup is Node:
		(sup as Node).set_physics_process(was_phys)
		(sup as Node).set_process(was_proc)
		(sup as Node).set_process_input(was_inp)
		(sup as Node).set_process_unhandled_input(was_unh)
		(sup as Node).set_process_unhandled_key_input(was_ukey)
	return sup.get("se_cap_override") != null

func _ensure_command_cap_script(cmd: Object) -> bool:
	if cmd == null or not is_instance_valid(cmd):
		return false
	if cmd.get("se_cap_override") != null:
		return true
	var orig_scr = cmd.get_script()
	if not (orig_scr is Script):
		return false
	var res_path: String = (orig_scr as Script).resource_path
	if res_path.is_empty():
		return false
	if _command_cap_script == null:
		var csub := GDScript.new()
		csub.source_code = """extends "%s"

var se_cap_override: float = -1.0

func tool_locked(t: int) -> String:
	var reason: String = str(super.tool_locked(t))
	if se_cap_override > 0.0 and reason.begins_with("UNIT CAP"):
		var sup = game.get("supply") if game != null else null
		if sup != null and sup.has_method("force_used"):
			var used: float = float(sup.call("force_used", team))
			var w: float = float(_cap_weight(t)) if has_method("_cap_weight") else 1.0
			if sup.has_method("men_for_tool"):
				w = maxf(w, float(sup.call("men_for_tool", t)))
			if used + w <= se_cap_override:
				return ""
			return "UNIT CAP %%d/%%d" %% [int(round(used)), int(round(se_cap_override))]
	return reason
""" % res_path
		if csub.reload() != OK:
			return false
		_command_cap_script = csub
	var saved: Dictionary = {}
	for p in cmd.get_property_list():
		if (int(p.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			var pn: String = str(p.get("name", ""))
			saved[pn] = cmd.get(pn)
	var was_phys: bool = cmd.is_physics_processing() if cmd is Node else false
	var was_proc: bool = cmd.is_processing() if cmd is Node else false
	var was_inp: bool = cmd.is_processing_input() if cmd is Node else false
	var was_unh: bool = cmd.is_processing_unhandled_input() if cmd is Node else false
	var was_ukey: bool = cmd.is_processing_unhandled_key_input() if cmd is Node else false
	cmd.set_script(_command_cap_script)
	for pn in saved.keys():
		cmd.set(pn, saved[pn])
	if cmd is Node:
		(cmd as Node).set_physics_process(was_phys)
		(cmd as Node).set_process(was_proc)
		(cmd as Node).set_process_input(was_inp)
		(cmd as Node).set_process_unhandled_input(was_unh)
		(cmd as Node).set_process_unhandled_key_input(was_ukey)
	return cmd.get("se_cap_override") != null

func _refresh_rts_sidebar(g: Object) -> void:
	if g == null or not is_instance_valid(g):
		return
	var cmd = g.get("command")
	if cmd is Object and is_instance_valid(cmd):
		var sb = cmd.get("_rts_sidebar")
		if sb is Object and is_instance_valid(sb) and sb.has_method("_refresh"):
			sb.call("_refresh", true)
		var pp = cmd.get("_post_panel")
		if pp is Object and is_instance_valid(pp) and pp.has_method("refresh"):
			if not pp.has_method("is_open") or bool(pp.call("is_open")):
				pp.call("refresh")

func _tick_ai_supply_boost_native(g: Object, pteam: int) -> void:
	if g == null or not is_instance_valid(g) or ai_supply_mult <= 1.01:
		return
	var eteam: int = 1 if pteam == 0 else 0
	var extra_mult: float = ai_supply_mult - 1.0
	# 1. Defend (The Line / Encircled) enemy attackers
	var df_ai: Object = _get_defend_mode(g)
	if df_ai != null and df_ai.has_method("pay"):
		var bonus_df: float = round(18.0 * extra_mult)
		if bonus_df > 0.0:
			df_ai.call("pay", eteam, bonus_df)
		return
	# 2. Front Defend / Campaign enemy strategic economy
	var eco_ai: Object = _get_campaign_eco(g)
	if eco_ai != null and eco_ai.has_method("earn"):
		var bonus_eco: float = round(75.0 * extra_mult)
		if bonus_eco > 0.0:
			eco_ai.call("earn", eteam, "supply", bonus_eco, 0)
		if ai_boost_manpower:
			eco_ai.call("earn", eteam, "manpower", 1.5 * extra_mult, 0)
		return
	# 3. Standard RTS / Skirmish SupplyNet
	var sup = g.get("supply")
	if sup == null or not is_instance_valid(sup):
		return
	# Scale enemy AI supply income smoothly (~4.5 supply/sec baseline per extra 1x, proportional to FOBs)
	var fob_cnt: int = 1
	if sup.has_method("fobs_owned"):
		fob_cnt = maxi(1, int(sup.call("fobs_owned", eteam)))
	var bonus_sup: float = round(4.5 * float(fob_cnt) * extra_mult)
	if bonus_sup > 0.0 and sup.has_method("credit"):
		var fcnt: int = int(sup.call("forces_of", eteam)) if sup.has_method("forces_of") else 1
		fcnt = maxi(1, fcnt)
		for fi in range(fcnt):
			sup.call("credit", eteam, bonus_sup / float(fcnt), fi)
	if ai_boost_manpower:
		var base_rate: float = float(sup.call("men_rate", eteam)) if sup.has_method("men_rate") else 6.0
		if is_finite(base_rate) and base_rate > 0.0:
			var bonus_men: float = (base_rate / 60.0) * extra_mult
			if bonus_men > 0.0:
				_add_manpower_direct(sup, eteam, 0, bonus_men)

func _apply_supply_overrides(g: Object, refresh_ui: bool = false) -> bool:
	var mc_changed: bool = _sync_native_men_cap(unit_cap_override)
	var ea_changed: bool = _apply_early_access_multi_mode_caps(g, unit_cap_override)
	if g == null or not is_instance_valid(g):
		return mc_changed or ea_changed
	# On Defilade Early Access (where ArmyCap / FrontCap / MenCap exist), NEVER call sup.set_script() / cmd.set_script()!
	# Native multi-mode cap sync handles RTS/Skirmish, Defend, Front Defend, Campaign, Search & Destroy & Survival cleanly
	# with zero risk of Godot 4.7.1 set_script crashes on live multi-threaded SupplyNet nodes.
	if _get_army_cap_script() != null or _get_men_cap_script() != null:
		if refresh_ui or mc_changed or ea_changed:
			_refresh_rts_sidebar(g)
		return true
	var sup = g.get("supply")
	if sup == null or not is_instance_valid(sup):
		return mc_changed or ea_changed
	var cmd = g.get("command")
	var cap_val: float = float(unit_cap_override) if unit_cap_override > 0 else -1.0
	var need_sup_hook: bool = (unit_cap_override > 0) or (ai_supply_mult > 1.01)
	var changed: bool = refresh_ui or mc_changed or ea_changed
	if not need_sup_hook:
		if sup.get("se_cap_override") != null:
			if absf(float(sup.get("se_cap_override")) - (-1.0)) > 0.01:
				changed = true
			sup.set("se_cap_override", -1.0)
			sup.set("se_ai_supply_mult", 1.0)
		if cmd is Object and is_instance_valid(cmd) and cmd.get("se_cap_override") != null:
			if absf(float(cmd.get("se_cap_override")) - (-1.0)) > 0.01:
				changed = true
			cmd.set("se_cap_override", -1.0)
		if changed:
			_refresh_rts_sidebar(g)
		return true
	if not _ensure_supply_cap_script(sup):
		return false
	var prev_cap: float = float(sup.get("se_cap_override"))
	if absf(prev_cap - cap_val) > 0.01:
		changed = true
	sup.set("se_cap_team", _api.get_player_team())
	sup.set("se_cap_override", cap_val)
	sup.set("se_native_cap", float(_native_men_cap))
	sup.set("se_cap_all_teams", unit_cap_all_teams)
	sup.set("se_ai_supply_mult", ai_supply_mult)
	sup.set("se_ai_boost_men", ai_boost_manpower)
	if cmd is Object and is_instance_valid(cmd):
		if unit_cap_override > 0 and _get_men_cap_script() == null:
			if _ensure_command_cap_script(cmd):
				var prev_cmd_cap: float = float(cmd.get("se_cap_override"))
				if absf(prev_cmd_cap - cap_val) > 0.01:
					changed = true
				cmd.set("se_cap_override", cap_val)
		elif cmd.get("se_cap_override") != null:
			if absf(float(cmd.get("se_cap_override")) - (-1.0)) > 0.01:
				changed = true
			cmd.set("se_cap_override", -1.0)
	if changed:
		_refresh_rts_sidebar(g)
	return true

func _restore_supply_overrides() -> void:
	_sync_native_men_cap(0)
	if _api == null:
		return
	var g = _api.get_game()
	if g == null or not is_instance_valid(g):
		return
	_apply_early_access_multi_mode_caps(g, 0)
	var sup = g.get("supply")
	if sup != null and is_instance_valid(sup) and sup.get("se_cap_override") != null:
		sup.set("se_cap_override", -1.0)
		sup.set("se_ai_supply_mult", 1.0)
	var cmd = g.get("command")
	if cmd != null and is_instance_valid(cmd) and cmd.get("se_cap_override") != null:
		cmd.set("se_cap_override", -1.0)
	_refresh_rts_sidebar(g)

func action_set_unit_cap(cap: int) -> void:
	unit_cap_override = maxi(0, cap)
	if is_online_mp():
		return
	_sync_native_men_cap(unit_cap_override)
	var g = _api.get_game()
	if g != null:
		_apply_supply_overrides(g, true)
	_refresh_live_status()
	if unit_cap_override <= 0:
		var def_txt: String = "Default (%d)" % _native_men_cap if _native_men_cap > 0 else "Default (Native)"
		_set_feedback("Army Unit Cap restored to %s across all modes." % def_txt, false)
	elif unit_cap_override >= 9999:
		_set_feedback("Army Unit Cap set to Unlimited (9,999)%s." % (" [All Teams]" if unit_cap_all_teams else " [Player Team]"), false)
	else:
		_set_feedback("Army Unit Cap raised to %d%s." % [unit_cap_override, " [All Teams]" if unit_cap_all_teams else " [Player Team]"], false)

func action_set_ai_supply_mult(mult: float) -> void:
	ai_supply_mult = maxf(1.0, mult)
	if is_online_mp():
		return
	var g = _api.get_game()
	if g != null:
		_apply_supply_overrides(g)
	_refresh_live_status()
	if ai_supply_mult <= 1.01:
		_set_feedback("Enemy AI Supply Boost restored to Default (1x).", false)
	else:
		_set_feedback("Enemy AI Supply Boost set to %.0f%% (%.0fx)%s." % [ai_supply_mult * 100.0, ai_supply_mult, " + Manpower" if ai_boost_manpower else ""], false)

# ---------------------------------------------------------------------------
# Concrete Cheat Actions (Verified Against Live Defilade APIs)
# ---------------------------------------------------------------------------

func action_add_supply(amount: float) -> void:
	if not _guard_sp("Add Supply"): return
	var g = _api.get_game()
	var sup = g.get("supply")
	var pteam: int = _api.get_player_team()
	var pforce_v = g.get("player_force")
	var pforce: int = int(pforce_v) if (pforce_v is int or pforce_v is float) else 0
	var human_forces: Array = _get_friendly_human_forces(g, pteam, pforce)
	var added_any: bool = false
	var shown_bal: float = -1.0
	var df: Object = _get_defend_mode(g)
	var eco: Object = _get_campaign_eco(g)
	if df != null and df.has_method("pay"):
		df.call("pay", pteam, amount)
		if df.has_method("supply"):
			shown_bal = float(df.call("supply", pteam))
		added_any = true
	elif eco != null and eco.has_method("earn"):
		# Front Defend / Campaign: credit via CampaignEconomy ONLY (sup.credit forwards to eco and would double-add)
		for hf_v in human_forces:
			eco.call("earn", pteam, "supply", amount, int(hf_v))
		_publish_campaign(g)
		if eco.has_method("amount"):
			shown_bal = float(eco.call("amount", pteam, "supply", pforce))
		added_any = true
	elif sup != null and is_instance_valid(sup) and sup.has_method("credit"):
		for hf_v2 in human_forces:
			sup.call("credit", pteam, amount, int(hf_v2))
		if sup.has_method("balance"):
			shown_bal = float(sup.call("balance", pteam, pforce))
		added_any = true
	if added_any:
		var coop_tag: String = " [Co-op Team]" if human_forces.size() > 1 else ""
		_set_feedback("Added +%.0f Supply%s (New Balance: %.0f)" % [amount, coop_tag, maxf(0.0, shown_bal)], false)
	else:
		var cmd = g.get("command")
		if cmd != null and is_instance_valid(cmd) and cmd.has_method("refund"):
			cmd.call("refund", amount)
			_set_feedback("Refunded +%.0f via Command budget." % amount, false)
		else:
			_set_feedback("Supply economy is not active in this mode/menu.", true)

func _add_manpower_direct(sup: Object, pteam: int, pforce: int, amount: float) -> void:
	if sup == null or not is_instance_valid(sup) or not is_finite(amount) or absf(amount) < 0.0001:
		return
	# 1. Standard team manpower array: [team0_men, team1_men, ...]
	var mp_arr = sup.get("manpower")
	if mp_arr is Array and pteam >= 0 and pteam < mp_arr.size():
		var cur_v = mp_arr[pteam]
		if cur_v is float or cur_v is int:
			mp_arr[pteam] = float(cur_v) + amount
			sup.set("manpower", mp_arr)
	# 2. Multi-force 2v2 / 3v3 pools (fmen can map team -> Array[float] OR Vector2i(team, force) -> float)
	var fmen = sup.get("fmen")
	if fmen is Dictionary and not fmen.is_empty():
		var fkey := Vector2i(pteam, pforce)
		if fmen.has(fkey):
			var fv = fmen[fkey]
			if fv is float or fv is int:
				fmen[fkey] = float(fv) + amount
		elif fmen.has(pteam):
			var tv = fmen[pteam]
			if tv is Array and pforce >= 0 and pforce < (tv as Array).size():
				var elem = (tv as Array)[pforce]
				if elem is float or elem is int:
					(tv as Array)[pforce] = float(elem) + amount
			elif tv is float or tv is int:
				fmen[pteam] = float(tv) + amount
	# 3. Campaign manpower pools (strict type-safe check — NEVER call float() on an Array or Dictionary!)
	var camp_men = sup.get("camp_men")
	if camp_men is Dictionary and not camp_men.is_empty():
		for ck in camp_men.keys():
			var cv = camp_men[ck]
			if cv is float or cv is int:
				camp_men[ck] = float(cv) + amount
			elif cv is Array and pforce >= 0 and pforce < (cv as Array).size():
				var celem = (cv as Array)[pforce]
				if celem is float or celem is int:
					(cv as Array)[pforce] = float(celem) + amount

func action_add_manpower(amount: float) -> void:
	if not _guard_sp("Add Manpower"): return
	var g = _api.get_game()
	var sup = g.get("supply")
	var pteam: int = _api.get_player_team()
	var pforce_v = g.get("player_force")
	var pforce: int = int(pforce_v) if (pforce_v is int or pforce_v is float) else 0
	var human_forces: Array = _get_friendly_human_forces(g, pteam, pforce)
	var added_any: bool = false
	var shown_men: float = -1.0
	var eco: Object = _get_campaign_eco(g)
	if eco != null and eco.has_method("earn"):
		# Front Defend / Campaign: credit via CampaignEconomy ONLY (avoid double-adding via sup.manpower)
		for hf_v in human_forces:
			eco.call("earn", pteam, "manpower", amount, int(hf_v))
		_publish_campaign(g)
		if eco.has_method("amount"):
			shown_men = float(eco.call("amount", pteam, "manpower", pforce))
		added_any = true
	elif sup != null and is_instance_valid(sup):
		for hf_v2 in human_forces:
			_add_manpower_direct(sup, pteam, int(hf_v2), amount)
		if sup.has_method("men"):
			shown_men = float(sup.call("men", pteam, pforce))
		added_any = true
	if added_any:
		var coop_tag: String = " [Co-op Team]" if human_forces.size() > 1 else ""
		_set_feedback("Added +%.0f Manpower%s (New Total: %.0f)" % [amount, coop_tag, maxf(0.0, shown_men)], false)
	else:
		_set_feedback("Manpower pool is not active in this mode/menu.", true)

func action_add_sandbags(amount: int) -> void:
	if not _guard_sp("Add Sandbags"): return
	var g = _api.get_game()
	var cmd = g.get("command")
	if cmd != null and is_instance_valid(cmd):
		var next_val: int = int(cmd.get("sandbags")) + amount
		cmd.set("sandbags", next_val)
		_set_feedback("Added +%d Sandbags (Total: %d)" % [amount, next_val], false)
	else:
		_set_feedback("Command system not active (start a match first).", true)

func _add_campaign_air_sorties(g: Object, pteam: int, delta_sorties: float, min_floor: float = -1.0) -> int:
	var ca: Object = _get_campaign_system(g, "air")
	if ca == null:
		return 0
	var flds = ca.get("fields")
	if not (flds is Array):
		return 0
	var touched: int = 0
	for fld in (flds as Array):
		if fld is Dictionary and int(fld.get("side", -1)) == pteam and not bool(fld.get("lost", false)):
			var cur_s: float = float(fld.get("sorties", 0.0))
			if min_floor >= 0.0:
				if cur_s < min_floor:
					fld["sorties"] = min_floor
					touched += 1
			else:
				fld["sorties"] = cur_s + delta_sorties
				touched += 1
	if touched > 0:
		_publish_campaign(g)
	return touched

func action_add_strikes(count: int) -> void:
	if not _guard_sp("Add Airstrikes"): return
	var g = _api.get_game()
	var sup = g.get("supply")
	var pteam: int = _api.get_player_team()
	var did_sup: bool = false
	if sup != null and is_instance_valid(sup) and sup.has_method("stock_strike"):
		sup.call("stock_strike", pteam, count)
		did_sup = true
	var air_n: int = _add_campaign_air_sorties(g, pteam, float(count))
	if did_sup or air_n > 0:
		var extra: String = " + %d Airfield(s) sorties" % air_n if air_n > 0 else ""
		_set_feedback("Stocked +%d Airstrike(s)%s for Team %d." % [count, extra, pteam], false)
	else:
		_set_feedback("Supply/Strike system not active (start a match first).", true)

func action_add_nukes(count: int) -> void:
	if not _guard_sp("Add Nukes"): return
	var g = _api.get_game()
	var sup = g.get("supply")
	var cmd = g.get("command")
	var pteam: int = _api.get_player_team()
	if sup != null and is_instance_valid(sup) and sup.has_method("stock_nuke"):
		sup.call("stock_nuke", pteam, count)
		var hud_nukes: int = int(cmd.call("nukes_ready")) if (cmd != null and is_instance_valid(cmd) and cmd.has_method("nukes_ready")) else count
		if hud_nukes <= 0:
			_set_feedback("Stocked +%d Nuke(s) (Use Sandbox Spawner -> 'Call Tactical Nuke' in modes without a Silo)." % count, false)
		else:
			_set_feedback("Stocked +%d Nuke(s) for Team %d." % [count, pteam], false)
	else:
		_set_feedback("Supply/Nuke system not active (start a match first).", true)

func action_add_ea_ordnance(count: int) -> void:
	if not _guard_sp("Add Strike Jets, JDAMs, Napalm & Mines"): return
	var g = _api.get_game()
	var sup = g.get("supply")
	var pteam: int = _api.get_player_team()
	var stocked: Array = []
	if sup != null and is_instance_valid(sup):
		if sup.has_method("stock_jet"):
			sup.call("stock_jet", pteam, count)
			stocked.append("Jets")
		if sup.has_method("stock_jdam"):
			sup.call("stock_jdam", pteam, count)
			stocked.append("JDAMs")
		if sup.has_method("stock_napalm"):
			sup.call("stock_napalm", pteam, count)
			stocked.append("Napalm")
		if sup.has_method("stock_mines"):
			sup.call("stock_mines", pteam, count)
			stocked.append("Mine Drops")
	var air_n: int = _add_campaign_air_sorties(g, pteam, float(count))
	if air_n > 0:
		stocked.append("Airfield Sorties")
	if stocked.is_empty():
		_set_feedback("Supply/Strike system not active (start a match first).", true)
	else:
		_set_feedback("Stocked +%d %s for Team %d." % [count, ", ".join(stocked), pteam], false)

func action_heal_revive_all() -> void:
	if not _guard_sp("Heal & Revive Friendly"): return
	var pteam: int = _api.get_player_team()
	var healed := 0
	for s in _api.get_soldiers():
		if s is Object and is_instance_valid(s) and int(s.get("team")) == pteam and not bool(s.get("dead")):
			if bool(s.get("downed")) and s.has_method("revive"):
				s.call("revive")
			s.set("hp", 100.0)
			s.set("downed", false)
			s.set("suppression", 0.0)
			s.set("hit_limp", 0.0)
			if s.has_method("heal_wound_limp"):
				s.call("heal_wound_limp")
			healed += 1
	_set_feedback("Healed & revived %d friendly soldier(s)." % healed, false)

func action_resupply_all() -> void:
	if not _guard_sp("Resupply Friendly"): return
	var g = _api.get_game()
	var pteam: int = _api.get_player_team()
	var cnt := 0
	for s in _api.get_soldiers():
		if s is Object and is_instance_valid(s) and int(s.get("team")) == pteam and not bool(s.get("dead")):
			if s.has_method("resupply"):
				s.call("resupply", 12, 4)
			_refill_soldier_ammo(s)
			cnt += 1
	var vcnt := 0
	for v in _api.get_vehicles():
		if v is Object and is_instance_valid(v) and int(v.get("team")) == pteam and not bool(v.get("dead")):
			_refill_vehicle_ammo(v)
			vcnt += 1
	var bcnt := 0
	for b in _collect_friendly_buildings(g, pteam):
		if _refill_building_ammo(b):
			bcnt += 1
	_refill_world_ammo(g, pteam)
	_set_feedback("Resupplied %d soldier(s), %d vehicle(s) & %d base/outpost/nest(s)." % [cnt, vcnt, bcnt], false)

func action_repair_all_vehicles() -> void:
	if not _guard_sp("Repair Friendly Vehicles"): return
	var pteam: int = _api.get_player_team()
	var cnt := 0
	for v in _api.get_vehicles():
		if v is Object and is_instance_valid(v) and int(v.get("team")) == pteam and not bool(v.get("dead")):
			var vid: int = v.get_instance_id()
			var max_hp: float = float(_veh_max_hp.get(vid, maxf(float(v.get("hp")), 250.0)))
			v.set("hp", max_hp)
			v.set("tracks_dead", false)
			v.set("fuel_dry", false)
			v.set("_burn_t", 0.0)
			v.set("_cook_burn", 0.0)
			if v.has_method("repair_gear"):
				v.call("repair_gear")
			cnt += 1
	_set_feedback("Repaired %d friendly vehicle(s)." % cnt, false)

func action_repair_all_buildings() -> void:
	if not _guard_sp("Repair Friendly Buildings"): return
	var g = _api.get_game()
	var pteam: int = _api.get_player_team()
	var cnt := 0
	for b in _collect_friendly_buildings(g, pteam):
		var cur = b.get("hp")
		if cur != null:
			var bid: int = b.get_instance_id()
			var max_hp: float = float(b.call("max_hp")) if b.has_method("max_hp") else float(_bldg_max_hp.get(bid, maxf(float(cur), 700.0)))
			b.set("hp", 999999.0 if god_buildings else maxf(max_hp, 200.0))
			cnt += 1
	_set_feedback("Repaired %d friendly building(s), FOB(s) & outpost(s)." % cnt, false)

func action_kill_enemy_soldiers() -> void:
	if not _guard_sp("Eliminate Enemy Infantry"): return
	var pteam: int = _api.get_player_team()
	var killed := 0
	for s in _api.get_soldiers():
		if s is Object and is_instance_valid(s) and int(s.get("team")) != pteam and not bool(s.get("dead")):
			var pos: Vector3 = s.global_position if s is Node3D else Vector3.ZERO
			if s.has_method("take_damage"):
				s.call("take_damage", 9999.0, pos + Vector3(1.0, 0.0, 0.0))
			if not bool(s.get("dead")):
				if s.has_method("_die"):
					s.call("_die")
				else:
					s.set("hp", 0.0)
			killed += 1
	_set_feedback("Eliminated %d enemy soldier(s)." % killed, false)

func action_destroy_enemy_vehicles() -> void:
	if not _guard_sp("Destroy Enemy Vehicles"): return
	var pteam: int = _api.get_player_team()
	var killed := 0
	for v in _api.get_vehicles():
		if v is Object and is_instance_valid(v) and int(v.get("team")) != pteam and not bool(v.get("dead")):
			# Clear enemy vehicle crew before knockout so surviving crew don't bail out alive
			var crew = v.get("crew")
			if crew is Object and is_instance_valid(crew):
				var alive = crew.get("alive")
				if alive is Array:
					var alive_arr: Array = alive
					for ci in range(alive_arr.size()):
						alive_arr[ci] = false
			var pos: Vector3 = v.global_position if v is Node3D else Vector3.ZERO
			if v.has_method("take_fire"):
				v.call("take_fire", 99999.0, pos + Vector3(2.0, 0.0, 0.0))
			if not bool(v.get("dead")):
				if v.has_method("_knocked_out"):
					v.call("_knocked_out", pos + Vector3(2.0, 0.0, 0.0))
				elif v.has_method("start_cookoff"):
					v.call("start_cookoff", 0)
				else:
					v.set("hp", 0.0)
			killed += 1
	_set_feedback("Destroyed %d enemy vehicle(s)." % killed, false)

func _ensure_free_strikes(g: Object, pteam: int) -> void:
	var sup = g.get("supply")
	var cmd = g.get("command")
	if sup != null and is_instance_valid(sup):
		if sup.has_method("strikes_ready") and sup.has_method("stock_strike"):
			var cur_s: int = int(sup.call("strikes_ready", pteam))
			if cur_s < 5:
				sup.call("stock_strike", pteam, 5 - cur_s)
		if sup.has_method("jets_ready") and sup.has_method("stock_jet"):
			var cur_j: int = int(sup.call("jets_ready", pteam))
			if cur_j < 5:
				sup.call("stock_jet", pteam, 5 - cur_j)
		if sup.has_method("jdams_ready") and sup.has_method("stock_jdam"):
			var cur_jd: int = int(sup.call("jdams_ready", pteam))
			if cur_jd < 5:
				sup.call("stock_jdam", pteam, 5 - cur_jd)
		if sup.has_method("napalms_ready") and sup.has_method("stock_napalm"):
			var cur_np: int = int(sup.call("napalms_ready", pteam))
			if cur_np < 5:
				sup.call("stock_napalm", pteam, 5 - cur_np)
		if sup.has_method("mines_ready") and sup.has_method("stock_mines"):
			var cur_mn: int = int(sup.call("mines_ready", pteam))
			if cur_mn < 5:
				sup.call("stock_mines", pteam, 5 - cur_mn)
		if sup.has_method("nukes_ready") and sup.has_method("stock_nuke"):
			var cur_n: int = int(sup.call("nukes_ready", pteam))
			if cur_n < 2:
				sup.call("stock_nuke", pteam, 2 - cur_n)
		# Keep command.free_strikes false when supply is active so HUD uses real stocked strikes
		# (which Main.call_airstrike() validates against supply.strikes_ready).
		if cmd != null and is_instance_valid(cmd) and bool(cmd.get("free_strikes")):
			cmd.set("free_strikes", false)
	elif cmd != null and is_instance_valid(cmd):
		cmd.set("free_strikes", true)
	# Front Defend / Campaign: keep friendly Airfield sorties topped up continuously
	_add_campaign_air_sorties(g, pteam, 0.0, 12.0)

func _tick_instant_recruit(g: Object, pteam: int) -> void:
	# 1. Standard RTS / Skirmish Barracks, Factory, Helipad & FOB truck queues
	var sup = g.get("supply")
	if sup != null and is_instance_valid(sup):
		var facs = sup.get("facilities")
		if facs is Array:
			for fc in facs:
				if not (fc is Object) or not is_instance_valid(fc):
					continue
				if int(fc.get("team")) != pteam or not bool(fc.get("built")):
					continue
				if not fc.has_method("tick"):
					continue
				var q = fc.get("queue")
				if q is Array:
					for _step in range(6):
						if (q as Array).is_empty():
							break
						var prev_sz: int = (q as Array).size()
						fc.call("tick", 60.0)
						q = fc.get("queue")
						if not (q is Array) or (q as Array).size() >= prev_sz:
							break
		var fobs = sup.get("fobs")
		if fobs is Array:
			for fb in fobs:
				if not (fb is Object) or not is_instance_valid(fb):
					continue
				if int(fb.get("team")) != pteam or not bool(fb.get("built")):
					continue
				var at: float = float(fb.get("ammo_train_t"))
				if at >= 0.0 and at < 999.0:
					fb.set("ammo_train_t", 999.0)
				var dt: float = float(fb.get("digger_train_t"))
				if dt >= 0.0 and dt < 999.0:
					fb.set("digger_train_t", 999.0)

	# 2. Defend (The Line / Encircled): fast-forward ONLY friendly player rows in defend.arrive.queue
	var df: Object = _get_defend_mode(g)
	if df != null:
		var arr = df.get("arrive")
		var hunt = g.get("hunt")
		var slots = hunt.get("slots") if (hunt is Object and is_instance_valid(hunt)) else null
		if arr is Object and is_instance_valid(arr):
			var aq = arr.get("queue")
			if aq is Array and not (aq as Array).is_empty():
				var rushed_df: bool = false
				for row in (aq as Array):
					if row is Dictionary:
						var seat_s: String = str(row.get("seat", ""))
						var s_side: int = int(slots.call("side_of", seat_s)) if (slots is Object and is_instance_valid(slots) and slots.has_method("side_of")) else (0 if seat_s.begins_with("w") else 1)
						if s_side == pteam and float(row.get("due", 0.0)) > 0.05:
							row["due"] = 0.0
							rushed_df = true
				if rushed_df and arr.has_method("tick"):
					arr.call("tick", 0.25)

	# 3. Front Defend / Campaign: fast-forward friendly CampaignEconomy training queue
	var eco: Object = _get_campaign_eco(g)
	if eco != null and eco.has_method("_train"):
		var eq = eco.get("queue")
		if eq is Array and pteam >= 0 and pteam < (eq as Array).size():
			var pq = (eq as Array)[pteam]
			if pq is Array and not (pq as Array).is_empty():
				var tt = eco.get("train_t")
				if tt is Array and pteam < (tt as Array).size():
					(tt as Array)[pteam] = 0.0
				for _cstep in range(6):
					pq = (eq as Array)[pteam]
					if not (pq is Array) or (pq as Array).is_empty():
						break
					var prev_cq: int = (pq as Array).size()
					eco.call("_train", pteam, 9999.0)
					pq = (eq as Array)[pteam]
					if not (pq is Array) or (pq as Array).size() >= prev_cq:
						break
				_publish_campaign(g)

func _collect_bldg_site_cells(g: Object, pteam: int) -> Dictionary:
	var out: Dictionary = {}
	var sup = g.get("supply")
	if sup == null or not is_instance_valid(sup):
		return out
	for key in ["fobs", "facilities", "posts"]:
		var arr = sup.get(key)
		if arr is Array:
			for item in arr:
				if not (item is Object) or not is_instance_valid(item):
					continue
				var t = item.get("team")
				if t == null or int(t) != pteam:
					continue
				var sc = item.get("site_cell")
				if sc != null:
					out[sc] = true
				var pads = item.get("pad_cells")
				if pads is Array:
					for pc in pads:
						out[pc] = true
	return out

func _is_building_work(k, meta, bldg_cells: Dictionary) -> bool:
	if bldg_cells.has(k):
		return true
	if meta is Dictionary:
		if meta.has("facility") or meta.has("fob") or meta.has("post") or meta.has("outpost"):
			return true
	return false

func _tick_auto_build(g: Object, pteam: int) -> void:
	if g == null or not is_instance_valid(g):
		return
	# Front Defend / Campaign: finish friendly airstrips & accelerate paper-map defence works
	if auto_build_buildings:
		var ca_b: Object = _get_campaign_system(g, "air")
		if ca_b != null:
			var flds_b = ca_b.get("fields")
			if flds_b is Array:
				var air_built: bool = false
				for fld_b in (flds_b as Array):
					if fld_b is Dictionary and int(fld_b.get("side", -1)) == pteam and not bool(fld_b.get("lost", false)):
						if float(fld_b.get("built", 1.0)) < 1.0:
							fld_b["built"] = 1.0
							air_built = true
				if air_built:
					_publish_campaign(g)
	if auto_build_defences:
		var pw: Object = _get_campaign_system(g, "paperworks")
		if pw != null and pw.has_method("step"):
			var pw_acc = pw.get("_acc")
			if (pw_acc is float or pw_acc is int) and float(pw_acc) < 10.0:
				pw.call("step", 8.0)

	var tr = g.get("trench")
	if tr == null or not is_instance_valid(tr) or not tr.has_method("build_now"):
		return
	var works = tr.get("works")
	if not (works is Dictionary):
		return
	var bldg_cells: Dictionary = _collect_bldg_site_cells(g, pteam)
	var to_build: Array = []
	var pending_def: int = 0
	for k in works.keys():
		var w = works[k]
		if not (w is Dictionary):
			continue
		if int(w.get("team", -1)) != pteam:
			continue
		if bool(w.get("owed", false)) or float(w.get("done", 0.0)) >= 1.0:
			continue
		var meta = w.get("meta")
		var is_bldg: bool = _is_building_work(k, meta, bldg_cells)
		if is_bldg:
			if auto_build_buildings:
				to_build.append(k)
		else:
			pending_def += 1
			if auto_build_defences:
				to_build.append(k)
	if not to_build.is_empty():
		tr.call("build_now", to_build)
	elif auto_build_defences and pending_def == 0:
		# Advance multi-stage Defence Line blueprints (Trench -> Camo Net / Wire / Bunker) once dig queue drains
		var owed = tr.get("_dig_owed")
		var owed_empty: bool = (not (owed is Array)) or (owed as Array).is_empty()
		if owed_empty:
			var cmd = g.get("command")
			if cmd is Object and is_instance_valid(cmd):
				var dw = cmd.get("_defence_works")
				if dw is Object and is_instance_valid(dw):
					var dlines = dw.get("lines")
					if dlines is Array and not (dlines as Array).is_empty():
						var dt_cur: float = float(dw.get("_t"))
						if dt_cur < 0.99:
							dw.set("_t", 0.99)

func _get_shroud(g: Object) -> Object:
	if g == null or not is_instance_valid(g):
		return null
	var shroud = g.get("shroud")
	if shroud == null and g is Node:
		shroud = g.get_node_or_null("Shroud")
	if shroud != null and is_instance_valid(shroud):
		return shroud
	return null

func _apply_fog_reveal(g: Object, full_refresh: bool) -> bool:
	var touched: bool = false
	var fog = g.get("fog")
	if fog != null and is_instance_valid(fog):
		touched = true
		var need_fog: bool = full_refresh or fog.is_processing() or (fog is Node3D and fog.visible)
		if fog.is_processing():
			fog.set_process(false)
		if need_fog and fog.has_method("reveal_all"):
			fog.call("reveal_all")
		if fog is Node3D:
			fog.visible = false

	var shroud = _get_shroud(g)
	if shroud != null:
		touched = true
		var need_shroud: bool = full_refresh or shroud.is_processing() or (shroud is Node3D and shroud.visible)
		if shroud.is_processing():
			shroud.set_process(false)
		if need_shroud:
			if shroud.has_method("reveal_all"):
				shroud.call("reveal_all")
			var simg = shroud.get("_img")
			if simg is Image and not simg.is_compressed():
				simg.fill(Color(1.0, 1.0, 1.0, 1.0))
				shroud.set("_dirty", true)
				shroud.set("version", int(shroud.get("version")) + 1)
				if shroud.has_method("_upload"):
					shroud.call("_upload")
			# Also fill shroud.sight so live sight_at() == 1.0 and HUD airstrikes aren't blocked by blind fog
			var sight = shroud.get("sight")
			if sight != null and is_instance_valid(sight):
				var sb = sight.get("bytes")
				if sb is PackedByteArray and sb.size() > 0:
					sb.fill(255)
					sight.set("bytes", sb)
				var sg_img = sight.get("img")
				if sg_img is Image and not sg_img.is_compressed():
					sg_img.fill(Color(1.0, 1.0, 1.0, 1.0))
					var sg_tex = sight.get("tex")
					if sg_tex is ImageTexture:
						sg_tex.update(sg_img)
				sight.set("version", int(sight.get("version")) + 1)
		if shroud is Node3D:
			shroud.visible = false
			for ch in shroud.get_children():
				if ch is Node3D:
					ch.visible = false

	# Front Defend / Campaign War Map Fog Reveal (keep war table & enemy units visible too!)
	var camp_f = g.get("campaign")
	if camp_f is Object and is_instance_valid(camp_f):
		touched = true
		if not _orig_camp_fog_saved:
			_orig_camp_fog_saved = true
			_orig_camp_fog = bool(camp_f.get("fog"))
		if bool(camp_f.get("fog")):
			camp_f.set("fog", false)
		var war_f = camp_f.get("war")
		if war_f is Object and is_instance_valid(war_f) and war_f.has_method("know"):
			var pteam_f: int = _api.get_player_team()
			var wunits_f = war_f.get("units")
			if wunits_f is Array:
				for wu in (wunits_f as Array):
					if wu is Object and is_instance_valid(wu) and int(wu.get("side")) != pteam_f:
						war_f.call("know", pteam_f, wu)

	# Keep all live soldiers & vehicles (including newly spawned units) unhidden
	for s in _api.get_soldiers():
		if s is Node3D and is_instance_valid(s) and not bool(s.get("dead")):
			if not s.visible:
				s.visible = true
	for v in _api.get_vehicles():
		if v is Node3D and is_instance_valid(v) and not bool(v.get("dead")):
			if not v.visible:
				v.visible = true
			if fog != null and is_instance_valid(fog) and v.has_method("fog_hid") and bool(v.call("fog_hid")):
				if fog.has_method("_show"):
					fog.call("_show", v, true)
	return touched

func _tick_fog_reveal(g: Object) -> void:
	_apply_fog_reveal(g, false)

func action_reveal_fog() -> void:
	if not _guard_sp("Reveal Fog of War"): return
	var g = _api.get_game()
	keep_fog_revealed = true
	_sync_checkbox("keep_fog_revealed", true)
	if _apply_fog_reveal(g, true):
		_set_feedback("Fog of War & Shroud disabled — entire map revealed!", false)
	else:
		_set_feedback("Fog of War is not active in this mode/menu.", true)

func action_reset_fog() -> void:
	if not _guard_sp("Reset Fog of War"): return
	keep_fog_revealed = false
	_sync_checkbox("keep_fog_revealed", false)
	var g = _api.get_game()
	var touched: bool = false
	var shroud = _get_shroud(g)
	if shroud != null:
		touched = true
		if shroud is Node3D:
			shroud.visible = true
			for ch in shroud.get_children():
				if ch is Node3D:
					ch.visible = true
		shroud.set_process(true)
		if shroud.has_method("reset"):
			shroud.call("reset")
		if shroud.has_method("_stamp_all"):
			shroud.call("_stamp_all", true)
		if shroud.has_method("_sight_pass"):
			shroud.call("_sight_pass")
		if shroud.has_method("_upload"):
			shroud.call("_upload")
	var fog = g.get("fog")
	if fog != null and is_instance_valid(fog):
		touched = true
		if fog is Node3D:
			fog.visible = true
		fog.set_process(true)
		if fog.has_method("reset"):
			fog.call("reset")
		if fog.has_method("_apply"):
			fog.call("_apply")
	var camp_rf = g.get("campaign")
	if camp_rf is Object and is_instance_valid(camp_rf) and _orig_camp_fog_saved:
		touched = true
		camp_rf.set("fog", _orig_camp_fog)
		_orig_camp_fog_saved = false
	if touched:
		_set_feedback("Fog of War & Shroud restored.", false)
	else:
		_set_feedback("Fog of War is not active in this mode/menu.", true)

# ---------------------------------------------------------------------------
# Sandbox Spawner Helpers (Spawns at Camera Ground Target)
# ---------------------------------------------------------------------------

func _get_spawn_team() -> int:
	var pteam: int = _api.get_player_team()
	if _spawn_enemy_chk and _spawn_enemy_chk.button_pressed:
		return 1 if pteam == 0 else 0
	return pteam

func _get_camera_ground_pos(for_vehicle: bool = false) -> Vector3:
	var g = _api.get_game()
	var pos := Vector3.ZERO
	if g != null:
		var pivot = g.get("_cam_pivot")
		if pivot is Node3D and is_instance_valid(pivot):
			pos = pivot.global_position
		elif g.has_method("camera_position"):
			var cp = g.call("camera_position")
			if cp is Vector3:
				pos = cp
		pos.y = 0.0
		var tmap = g.get("map")
		if tmap != null and is_instance_valid(tmap):
			if for_vehicle and tmap.has_method("nearest_free_vehicle"):
				var free_v = tmap.call("nearest_free_vehicle", pos)
				if free_v is Vector3 and is_finite(free_v.x):
					pos = free_v
			elif tmap.has_method("nearest_free"):
				var free_p = tmap.call("nearest_free", pos)
				if free_p is Vector3 and is_finite(free_p.x):
					pos = free_p
	return pos

func _get_mech_squad_script(g: Object) -> Script:
	var sup = g.get("supply")
	if sup is Object and is_instance_valid(sup) and sup.get_script() is Script:
		var smap: Dictionary = (sup.get_script() as Script).get_script_constant_map()
		var ms = smap.get("MECH_SQUAD")
		if ms is Script:
			return ms
	var cmd = g.get("command")
	if cmd is Object and is_instance_valid(cmd) and cmd.get_script() is Script:
		var cmap: Dictionary = (cmd.get_script() as Script).get_script_constant_map()
		var ms2 = cmap.get("MECH_SQUAD")
		if ms2 is Script:
			return ms2
	if ResourceLoader.exists("res://scripts/ai/mech_squad.gd"):
		var loaded = ResourceLoader.load("res://scripts/ai/mech_squad.gd")
		if loaded is Script:
			return loaded
	return null

func _map_campaign_veh_kind(kind_id: int) -> int:
	# CampaignUnit.Kind: 5=TANKS, 6=IFV, 7=ENGINEERS, 8=ARTILLERY, 9=GRAD, 10=AMMO, 11=RADAR, 12=HELI, 13=AA, 14=APC
	match kind_id:
		0, 7, 12, 27, 29, 30: return 5
		8, 9: return 6
		14, 24, 25: return 7
		5: return 8
		3, 18, 26, 28: return 9
		10: return 10
		11: return 11
		6, 15, 16, 31: return 12
		13: return 13
		_: return 14

func _map_campaign_squad_kind(tool_id: int) -> int:
	# CampaignUnit.Kind: 0=RIFLES, 1=MG, 2=AT, 3=MORTAR, 4=RECON, 6=IFV, 7=ENGINEERS, 13=AA
	match tool_id:
		68: return 1
		69, 76: return 2
		73: return 3
		70, 74, 83: return 4
		60: return 6
		71: return 7
		72: return 13
		_: return 0

func _collect_new_objects(before: Array, after: Array) -> Array:
	var out: Array = []
	for item in after:
		if item is Object and is_instance_valid(item) and not before.has(item):
			out.append(item)
	return out

func _get_match_seats_script() -> Script:
	if not _match_seats_checked:
		_match_seats_checked = true
		if ResourceLoader.exists("res://scripts/core/match_seats.gd"):
			var sc = ResourceLoader.load("res://scripts/core/match_seats.gd")
			if sc is Script:
				_match_seats_script = sc
	return _match_seats_script

func _is_watch_ai_mode(g: Object) -> bool:
	if g == null or not is_instance_valid(g):
		return false
	var cfg = g.get("cfg")
	if cfg is Object and is_instance_valid(cfg):
		if bool(cfg.get("spectator")):
			return true
		var teams_n: int = int(cfg.get("teams"))
		if teams_n >= 2 and g.has_method("ai_sides"):
			if int(g.call("ai_sides")) >= teams_n:
				return true
	var cmd = g.get("command")
	if cmd is Object and is_instance_valid(cmd):
		if bool(cmd.get("spectating")) or bool(cmd.get("out_watching")):
			return true
	return false

func _is_spawn_ai_controlled(g: Object, team: int, base_force: int) -> bool:
	var pteam: int = _api.get_player_team()
	# Enemy team is always AI-controlled in single-player
	if team != pteam:
		return true
	# Explicit user override toggle in Sandbox Spawner tab
	if spawn_friendly_ai_control or (_spawn_friendly_ai_chk != null and _spawn_friendly_ai_chk.button_pressed):
		return true
	# Auto-detect "Watch AI Play" / Spectator / AI-vs-AI across Operations, RTS, Skirmish, Auto-Battle & Campaign
	if _is_watch_ai_mode(g):
		return true
	# Authoritative engine seat check: does an AI general hold (team, force)?
	var ms: Script = _get_match_seats_script()
	if ms != null and ms.has_method("general_holds"):
		if bool(ms.call("general_holds", g, team, base_force)):
			return true
	return false

func _find_ai_force_for_team(g: Object, team: int, fallback_force: int) -> int:
	var ms: Script = _get_match_seats_script()
	if ms == null or not ms.has_method("general_holds"):
		return fallback_force
	if bool(ms.call("general_holds", g, team, fallback_force)):
		return fallback_force
	var max_forces: int = 3
	var sup = g.get("supply")
	if sup is Object and is_instance_valid(sup) and sup.has_method("forces_of"):
		max_forces = maxi(max_forces, int(sup.call("forces_of", team)))
	for f in range(max_forces):
		if bool(ms.call("general_holds", g, team, f)):
			return f
	return fallback_force

func _register_spawned_entities(g: Object, team: int, pos: Vector3, camp_kind: int, new_vehs: Array, new_squads: Array) -> bool:
	if g == null or not is_instance_valid(g) or (new_vehs.is_empty() and new_squads.is_empty()):
		return false
	var pteam: int = _api.get_player_team()
	var pforce_v = g.get("player_force")
	var pforce: int = int(pforce_v) if (pforce_v is int or pforce_v is float) else 0
	var base_force: int = pforce if team == pteam else 0
	var ai_controlled: bool = _is_spawn_ai_controlled(g, team, base_force)
	var is_human_owned: bool = (team == pteam) and (not ai_controlled)
	var want_force: int = _find_ai_force_for_team(g, team, base_force) if ai_controlled else base_force

	# 1. Align force & player ownership across Operations / RTS / Skirmish / 2v2 / 3v3 / Auto-Battle / Survival
	#    In "Watch AI Play" (spectator=true) or when AI Controls Friendly Spawns is enabled, keep player=false
	#    and align to the AI general's force so Friendly AI picks up and moves spawned vehicles & squads.
	for v in new_vehs:
		if v is Object and is_instance_valid(v):
			v.set("force", want_force)
			v.set("player", is_human_owned)
	for sq in new_squads:
		if sq is Object and is_instance_valid(sq):
			if sq.get("force") != null:
				sq.set("force", want_force)
			if sq.get("player") != null:
				sq.set("player", is_human_owned)

	# 2. Register ownership in Defend (The Line / Encircled) & Search and Destroy (Hunt)
	var hunt = g.get("hunt")
	if hunt is Object and is_instance_valid(hunt):
		var target_p = null
		var me_p = hunt.call("me") if hunt.has_method("me") else null
		if is_human_owned and me_p is Object and is_instance_valid(me_p):
			target_p = me_p
		if target_p == null:
			var pls = hunt.get("players")
			if pls is Array:
				for pl in pls:
					if pl is Object and is_instance_valid(pl) and int(pl.get("side")) == team:
						if (not is_human_owned) and pl == me_p:
							continue
						target_p = pl
						break
				if target_p == null and team == pteam and me_p is Object and is_instance_valid(me_p):
					target_p = me_p
		if target_p is Object and is_instance_valid(target_p):
			if hunt.has_method("_own_hull"):
				for v in new_vehs:
					if v is Object and is_instance_valid(v):
						hunt.call("_own_hull", target_p, v)
			if hunt.has_method("_own_squad"):
				for sq in new_squads:
					if sq is Object and is_instance_valid(sq):
						hunt.call("_own_squad", target_p, sq)

	# 3. Register ownership in Campaign / Frontline / Front Defend
	var camp = g.get("campaign")
	if camp is Object and is_instance_valid(camp):
		var war = camp.get("war")
		if war is Object and is_instance_valid(war) and war.has_method("add_unit"):
			var at2 := Vector2(pos.x, pos.z)
			var front = war.get("front")
			var live_sec: int = int(camp.get("live"))
			if live_sec < 0 and war.get("live_sector") != null:
				live_sec = int(war.get("live_sector"))
			if live_sec >= 0 and front is Object and is_instance_valid(front):
				var sc_v = null
				if front.has_method("centre_of"):
					sc_v = front.call("centre_of", live_sec)
				elif front.has_method("sector_centre"):
					sc_v = front.call("sector_centre", live_sec)
				if sc_v is Vector2:
					at2 = (sc_v as Vector2) + Vector2(pos.x, pos.z)
			else:
				var w_units = war.get("units")
				if w_units is Array and not (w_units as Array).is_empty():
					var u0 = (w_units as Array)[0]
					if u0 is Object and is_instance_valid(u0) and u0.get("pos") is Vector2:
						at2 = u0.get("pos")
			var cu = war.call("add_unit", team, camp_kind, at2, 0.0)
			if cu is Object and is_instance_valid(cu):
				cu.set("force", want_force)
				cu.set("live", true)
				cu.set("full_control", is_human_owned)
				cu.set("bought", true)
				var cu_id: int = int(cu.get("id"))
				if not new_vehs.is_empty():
					var hof = camp.get("_hulls_of")
					if hof is Dictionary:
						(hof as Dictionary)[cu_id] = new_vehs.duplicate()
					for v in new_vehs:
						if v is Object and is_instance_valid(v):
							v.set_meta("campaign_unit", cu_id)
				if not new_squads.is_empty():
					var sof = camp.get("_squad_of")
					if sof is Dictionary:
						(sof as Dictionary)[cu_id] = new_squads[0]
					for sq in new_squads:
						if sq is Object and is_instance_valid(sq):
							sq.set_meta("campaign_unit", cu_id)
	return ai_controlled

func action_spawn_squad(tool_id: int) -> void:
	if not _guard_sp("Spawn Squad"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var s_before: int = _api.get_soldiers().size()
	var v_before_arr: Array = _api.get_vehicles().duplicate()
	var sq_before_arr: Array = _api.get_squads().duplicate()
	if tool_id == 60:
		var pos_v: Vector3 = _get_camera_ground_pos(true)
		var ms: Script = _get_mech_squad_script(g)
		if ms != null and ms.has_method("spawn"):
			var ret_m = ms.call("spawn", g, team, pos_v, null, 14)
			var new_v: Array = _collect_new_objects(v_before_arr, _api.get_vehicles())
			var new_sq: Array = _collect_new_objects(sq_before_arr, _api.get_squads())
			_register_spawned_entities(g, team, pos_v, _map_campaign_squad_kind(60), new_v, new_sq)
			var sd: int = _api.get_soldiers().size() - s_before
			var vd: int = new_v.size()
			if ret_m != null or sd > 0 or vd > 0:
				_set_feedback("Spawned Mechanized Squad (+%d veh, +%d men) for Team %d at (%.0f, %.0f)." % [vd, sd, team, pos_v.x, pos_v.z], false)
			else:
				_set_feedback("Mechanized Squad spawn returned null (move camera to open terrain).", true)
		else:
			_set_feedback("MECH_SQUAD script not available in this build.", true)
		return
	var pos: Vector3 = _get_camera_ground_pos(false)
	if g.has_method("spawn_squad_card"):
		var no_rally := Vector3(INF, INF, INF)
		var ret = g.call("spawn_squad_card", team, pos, tool_id, no_rally)
		var new_v2: Array = _collect_new_objects(v_before_arr, _api.get_vehicles())
		var new_sq2: Array = _collect_new_objects(sq_before_arr, _api.get_squads())
		_register_spawned_entities(g, team, pos, _map_campaign_squad_kind(tool_id), new_v2, new_sq2)
		var sd2: int = _api.get_soldiers().size() - s_before
		if ret != null or sd2 > 0:
			_set_feedback("Spawned Barracks Squad (tool #%d, +%d men) for Team %d at (%.0f, %.0f)." % [tool_id, sd2, team, pos.x, pos.z], false)
		else:
			_set_feedback("Squad spawn (tool #%d) returned null (start a match & center camera on open ground)." % tool_id, true)
	else:
		_set_feedback("spawn_squad_card not available.", true)

func action_spawn_infantry(kind_id: int) -> void:
	if not _guard_sp("Spawn Infantry"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(false)
	var sq_before_arr: Array = _api.get_squads().duplicate()
	if g.has_method("spawn_rts_infantry"):
		g.call("spawn_rts_infantry", team, pos, kind_id)
		var new_sq: Array = _collect_new_objects(sq_before_arr, _api.get_squads())
		_register_spawned_entities(g, team, pos, 0, [], new_sq)
		_set_feedback("Spawned infantry (kind=%d) for Team %d at (%.0f, %.0f)." % [kind_id, team, pos.x, pos.z], false)
	else:
		_set_feedback("spawn_rts_infantry not available.", true)

func action_spawn_recon() -> void:
	if not _guard_sp("Spawn Recon"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(false)
	var sq_before_arr: Array = _api.get_squads().duplicate()
	if g.has_method("spawn_recon"):
		g.call("spawn_recon", team, pos)
		var new_sq: Array = _collect_new_objects(sq_before_arr, _api.get_squads())
		_register_spawned_entities(g, team, pos, 4, [], new_sq)
		_set_feedback("Spawned Recon unit for Team %d at (%.0f, %.0f)." % [team, pos.x, pos.z], false)

func action_spawn_engineer() -> void:
	if not _guard_sp("Spawn Engineer"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(false)
	var sq_before_arr: Array = _api.get_squads().duplicate()
	if g.has_method("spawn_engineer_at"):
		g.call("spawn_engineer_at", team, pos)
		var new_sq: Array = _collect_new_objects(sq_before_arr, _api.get_squads())
		_register_spawned_entities(g, team, pos, 7, [], new_sq)
		_set_feedback("Spawned Engineer for Team %d at (%.0f, %.0f)." % [team, pos.x, pos.z], false)

func _swap_team_faction_for_kind(g: Object, team: int, kind_id: int) -> int:
	var g_factions = g.get("factions")
	var fac_scr := _get_faction_script()
	if not (g_factions is Array) or team < 0 or team >= (g_factions as Array).size():
		return -1
	if fac_scr == null or not fac_scr.has_method("hull_for"):
		return -1
	var cur_fac: int = int((g_factions as Array)[team])
	if int(fac_scr.call("hull_for", cur_fac, kind_id)) == kind_id:
		return -1
	for cand_fac in [0, 1, 2]:
		if int(fac_scr.call("hull_for", cand_fac, kind_id)) == kind_id:
			(g_factions as Array)[team] = cand_fac
			return cur_fac
	return -1

func _restore_team_faction(g: Object, team: int, saved_fac: int) -> void:
	if saved_fac < 0:
		return
	var g_factions = g.get("factions")
	if g_factions is Array and team >= 0 and team < (g_factions as Array).size():
		(g_factions as Array)[team] = saved_fac

func action_spawn_vehicle(kind_id: int) -> void:
	if not _guard_sp("Spawn Vehicle"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(true)
	var v_before_arr: Array = _api.get_vehicles().duplicate()
	# Temporarily align g.factions[team] so cross-faction sandbox vehicles (SCUD, Katyusha,
	# T-72, T-90, BMP-3, BTR-80, MT-LB, 4x4 Jeep) spawn the exact selected hull without faction remapping
	var saved_fac: int = _swap_team_faction_for_kind(g, team, kind_id)
	if g.has_method("spawn_rts_vehicle"):
		g.call("spawn_rts_vehicle", team, pos, kind_id, null)
	elif g.has_method("_spawn_rts_vehicle"):
		g.call("_spawn_rts_vehicle", team, pos, kind_id, null)
	else:
		_restore_team_faction(g, team, saved_fac)
		_set_feedback("Vehicle spawner not available.", true)
		return
	_restore_team_faction(g, team, saved_fac)
	var new_vehs: Array = _collect_new_objects(v_before_arr, _api.get_vehicles())
	var ai_ctl: bool = _register_spawned_entities(g, team, pos, _map_campaign_veh_kind(kind_id), new_vehs, [])
	var spawned_lbl: String = "kind=%d" % kind_id
	if not new_vehs.is_empty():
		var nv = new_vehs[new_vehs.size() - 1]
		if nv is Object and is_instance_valid(nv) and nv.has_method("label"):
			spawned_lbl = str(nv.call("label"))
	var ai_tag: String = " [AI-Controlled]" if (ai_ctl and team == _api.get_player_team()) else ""
	_set_feedback("Spawned %s for Team %d%s at (%.0f, %.0f)." % [spawned_lbl, team, ai_tag, pos.x, pos.z], false)

func action_spawn_helicopter(kind_id: int) -> void:
	if not _guard_sp("Spawn Helicopter"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(true)
	var v_before_arr: Array = _api.get_vehicles().duplicate()
	if g.has_method("spawn_helicopter"):
		var saved_fac: int = _swap_team_faction_for_kind(g, team, kind_id)
		g.call("spawn_helicopter", team, pos, Vector3.FORWARD, kind_id)
		_restore_team_faction(g, team, saved_fac)
		var new_vehs: Array = _collect_new_objects(v_before_arr, _api.get_vehicles())
		var ai_ctl_h: bool = _register_spawned_entities(g, team, pos, 12, new_vehs, [])
		var ai_tag_h: String = " [AI-Controlled]" if (ai_ctl_h and team == _api.get_player_team()) else ""
		_set_feedback("Spawned helicopter (kind=%d) for Team %d%s at (%.0f, %.0f)." % [kind_id, team, ai_tag_h, pos.x, pos.z], false)

func _clamp_strike_point(cmd: Object, p: Vector3) -> Vector3:
	var out: Vector3 = Vector3(p.x, 0.0, p.z)
	if cmd == null or not is_instance_valid(cmd) or not cmd.has_method("strike_point_ok"):
		return out
	if bool(cmd.call("strike_point_ok", out)):
		return out
	for scale in [0.85, 0.70, 0.55, 0.40, 0.25, 0.10, 0.0]:
		var cand: Vector3 = Vector3(out.x * float(scale), 0.0, out.z * float(scale))
		if bool(cmd.call("strike_point_ok", cand)):
			return cand
	return Vector3.ZERO

func action_call_airstrike() -> void:
	if not _guard_sp("Call Airstrike"): return
	var g = _api.get_game()
	var cmd = g.get("command")
	var team: int = _get_spawn_team()
	var pos: Vector3 = _clamp_strike_point(cmd, _get_camera_ground_pos(false))
	# Keep bombing lane inside valid strike bounds centered on camera target
	var from_pos: Vector3 = _clamp_strike_point(cmd, pos + Vector3(-28.0, 0.0, 0.0))
	var to_pos: Vector3 = _clamp_strike_point(cmd, pos + Vector3(28.0, 0.0, 0.0))
	if from_pos.distance_to(to_pos) < 10.0:
		from_pos = _clamp_strike_point(cmd, pos + Vector3(0.0, 0.0, -28.0))
		to_pos = _clamp_strike_point(cmd, pos + Vector3(0.0, 0.0, 28.0))
	if from_pos.distance_to(to_pos) < 10.0:
		from_pos = Vector3(-28.0, 0.0, 0.0)
		to_pos = Vector3(28.0, 0.0, 0.0)
	var sup = g.get("supply")
	# Ensure team has at least 1 strike stocked if calling via call_airstrike
	if sup != null and is_instance_valid(sup) and sup.has_method("strikes_ready") and sup.has_method("stock_strike"):
		if int(sup.call("strikes_ready", team)) <= 0:
			sup.call("stock_strike", team, 1)
	var ok: bool = false
	if g.has_method("call_airstrike"):
		var res = g.call("call_airstrike", team, from_pos, to_pos)
		ok = bool(res)
	if not ok and g.has_method("spawn_bomber"):
		# Direct fallback: spawn_bomber(team:int, from:Vector3, to:Vector3, seed:int, nuke:Object)
		var b = g.call("spawn_bomber", team, from_pos, to_pos, randi(), null)
		ok = (b != null)
	if ok:
		_set_feedback("Airstrike inbound on (%.0f, %.0f)!" % [pos.x, pos.z], false)
	else:
		_set_feedback("Airstrike failed (move camera over playable battlefield).", true)

func action_call_nuke() -> void:
	if not _guard_sp("Call Tactical Nuke"): return
	var g = _api.get_game()
	var cmd = g.get("command")
	var team: int = _get_spawn_team()
	var pos: Vector3 = _clamp_strike_point(cmd, _get_camera_ground_pos(false))
	var heading := Vector3(1.0, 0.0, 0.0)
	var from_pos: Vector3 = _clamp_strike_point(cmd, pos + Vector3(-40.0, 0.0, 0.0))
	var sup = g.get("supply")
	if sup != null and is_instance_valid(sup) and sup.has_method("nukes_ready") and sup.has_method("stock_nuke"):
		if int(sup.call("nukes_ready", team)) <= 0:
			sup.call("stock_nuke", team, 1)
	var ok: bool = false
	if g.has_method("call_nuke"):
		var res = g.call("call_nuke", team, pos, heading, from_pos)
		ok = bool(res)
	if ok:
		_set_feedback("Tactical Nuke inbound on (%.0f, %.0f)!" % [pos.x, pos.z], false)
	else:
		_set_feedback("Nuke call returned false (start a match & center camera on map).", true)

func action_artillery_blast() -> void:
	if not _guard_sp("Artillery Blast"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(false)
	if g.has_method("apply_blast"):
		g.call("apply_blast", pos, team, null, 8.0, 22.0, 260.0, 120.0, null, 1.0, true)
		_set_feedback("Detonated heavy artillery blast at (%.0f, %.0f)!" % [pos.x, pos.z], false)

func action_build_fort(which: String) -> void:
	if not _guard_sp("Build Fortification"): return
	var g = _api.get_game()
	var team: int = _get_spawn_team()
	var pos: Vector3 = _get_camera_ground_pos(true)
	if which == "mg_nest" and g.has_method("build_mg_nest"):
		g.call("build_mg_nest", pos, team, Vector3.FORWARD, null)
		_set_feedback("Built MG Nest at (%.0f, %.0f)." % [pos.x, pos.z], false)
	elif which == "tank_pit" and g.has_method("build_tank_pit"):
		g.call("build_tank_pit", pos, team, 0.0)
		_set_feedback("Built Tank Pit at (%.0f, %.0f)." % [pos.x, pos.z], false)
	elif which == "tower" and g.has_method("build_tower"):
		g.call("build_tower", pos, team)
		_set_feedback("Built Watchtower at (%.0f, %.0f)." % [pos.x, pos.z], false)

func _repopulate_option_list(opt: OptionButton, roster: Array) -> void:
	if opt == null:
		return
	var prev_id: int = opt.get_item_id(opt.selected) if opt.selected >= 0 else -1
	opt.clear()
	var restore_idx: int = 0
	for i in range(roster.size()):
		var pair = roster[i]
		var item_id: int = int(pair[0])
		opt.add_item("%s (#%d)" % [str(pair[1]), item_id], item_id)
		if item_id == prev_id:
			restore_idx = i
	if opt.item_count > 0:
		opt.select(restore_idx)

# Populate verified Defilade Early Access v0.1.238 Barracks squad, infantry, vehicle & helicopter spawn IDs
func _populate_dynamic_spawn_lists() -> void:
	if _unit_kind_opt == null or _veh_kind_opt == null:
		return

	# Verified live against Main.spawn_squad_card(team, pos, tool, rally) & MECH_SQUAD.spawn(...)
	var squad_roster: Array = [
		[67, "Rifle Squad — 9 Men"],
		[68, "MG Team — 5 Men"],
		[69, "AT Team — 3 Men"],
		[70, "Recon Team — 4 Men"],
		[71, "Engineers / Sappers — 6 Men"],
		[72, "MANPADS Team — 2 Men"],
		[73, "Mortar Section — 4 Men"],
		[74, "Sniper Pair — 2 Men"],
		[76, "ATGM Team — 3 Men"],
		[77, "Support Squad — 3 Men"],
		[83, "Special Forces Team — 5 Men"],
		[60, "Mechanized Squad — Carrier + 14 Men"],
	]
	_repopulate_option_list(_squad_kind_opt, squad_roster)

	# Verified live against SoldierClass.Kind & Main.spawn_rts_infantry(team, pos, kind)
	var inf_roster: Array = [
		[0, "Rifleman"],
		[1, "Machine Gunner (LMG)"],
		[2, "Marksman"],
		[3, "Medic"],
		[4, "Support (Ammo Carrier)"],
		[5, "RPG / Anti-Tank (AT)"],
		[6, "Drone Operator"],
		[7, "Mortar Team (2-Man)"],
		[9, "Medevac"],
		[10, "Engineer"],
		[13, "MANPADS (Anti-Air)"],
		[14, "ATGM Team (2-Man)"],
		[16, "Recon Sniper (2-Man)"],
		[17, "Spotter / Special Forces"],
	]
	_repopulate_option_list(_unit_kind_opt, inf_roster)

	# Verified live against Vehicle.Kind & shipped 3D models in Defilade Early Access v0.1.238
	var veh_roster: Array = [
		[7, "Leopard 2A7V"],
		[12, "T-90"],
		[27, "T-72"],
		[0, "Main Battle Tank"],
		[9, "M2A3 Bradley IFV"],
		[8, "BMP-3 IFV"],
		[19, "M1130 Stryker APC"],
		[20, "BTR-80 APC"],
		[1, "M113 Utility APC"],
		[17, "MT-LB Utility APC"],
		[5, "M119 / 2S35 Artillery"],
		[3, "Grad MLRS"],
		[18, "TOS-1A"],
		[28, "Katyusha BM-13"],
		[26, "SCUD Ballistic Missile"],
		[13, "Air Defence (SPAA / SAM)"],
		[14, "Bridge Tank"],
		[25, "Land Drone (UGV)"],
		[21, "Kozak-5 MRAP"],
		[22, "MaxxPro MRAP"],
		[4, "Technical"],
		[23, "4x4 Jeep"],
		[2, "Supply Truck"],
		[10, "Ammo Truck"],
		[11, "Radar Truck"],
		[24, "Digger"],
	]
	_repopulate_option_list(_veh_kind_opt, veh_roster)

	# Verified live against Vehicle.Kind & shipped 3D models in Defilade Early Access v0.1.238
	var heli_roster: Array = [
		[6, "Hind Gunship (Mi-24)"],
		[15, "Apache Gunship (AH-64)"],
		[16, "Black Hawk (UH-60)"],
	]
	_repopulate_option_list(_heli_kind_opt, heli_roster)

# ---------------------------------------------------------------------------
# UI Construction (Sleek Tactical Cheat Overlay — Toggle F10)
# ---------------------------------------------------------------------------

func toggle_menu() -> void:
	set_menu_open(not _ui_open)

func set_menu_open(open: bool) -> void:
	_ui_open = open
	if _backdrop:
		_backdrop.visible = open
	if _window:
		_window.visible = open
	if open:
		_populate_dynamic_spawn_lists()
		_refresh_live_status()

func _set_toggle(key: String, on: bool) -> void:
	match key:
		"god_soldiers":
			god_soldiers = on
			if not is_online_mp():
				if on:
					var pteam_s: int = _api.get_player_team()
					for s in _api.get_soldiers():
						if s is Object and is_instance_valid(s) and int(s.get("team")) == pteam_s and not bool(s.get("dead")):
							s.set("hp", 999999.0)
				else:
					_restore_soldier_hp()
		"god_vehicles":
			god_vehicles = on
			if not is_online_mp():
				if on:
					var pteam_v: int = _api.get_player_team()
					for v in _api.get_vehicles():
						if v is Object and is_instance_valid(v) and int(v.get("team")) == pteam_v and not bool(v.get("dead")):
							_apply_god_to_vehicle(v)
				else:
					_restore_vehicle_hp()
		"god_buildings":
			god_buildings = on
			if not is_online_mp():
				var g_b = _api.get_game()
				if on and g_b != null:
					_tick_friendly_buildings(g_b, _api.get_player_team())
				else:
					_restore_building_hp()
		"inf_ammo":
			inf_ammo = on
			if on and not is_online_mp():
				var pteam_a: int = _api.get_player_team()
				for s in _api.get_soldiers():
					if s is Object and is_instance_valid(s) and int(s.get("team")) == pteam_a and not bool(s.get("dead")):
						_refill_soldier_ammo(s)
				for v in _api.get_vehicles():
					if v is Object and is_instance_valid(v) and int(v.get("team")) == pteam_a and not bool(v.get("dead")):
						_refill_vehicle_ammo(v)
				var g_ia = _api.get_game()
				if g_ia != null:
					_tick_friendly_buildings(g_ia, pteam_a)
		"no_suppression": no_suppression = on
		"instant_veh_reload":
			instant_veh_reload = on
			if on and not is_online_mp():
				var pteam_r: int = _api.get_player_team()
				for v in _api.get_vehicles():
					if v is Object and is_instance_valid(v) and int(v.get("team")) == pteam_r and not bool(v.get("dead")):
						_apply_instant_veh_reload(v)
		"inf_resources": inf_resources = on
		"instant_recruit":
			instant_recruit = on
			var g_ir = _api.get_game()
			if on and g_ir != null and not is_online_mp():
				_tick_instant_recruit(g_ir, _api.get_player_team())
		"auto_build_defences":
			auto_build_defences = on
			var g_abd = _api.get_game()
			if on and g_abd != null and not is_online_mp():
				_tick_auto_build(g_abd, _api.get_player_team())
		"auto_build_buildings":
			auto_build_buildings = on
			var g_abb = _api.get_game()
			if on and g_abb != null and not is_online_mp():
				_tick_auto_build(g_abb, _api.get_player_team())
		"free_strikes_on":
			free_strikes_on = on
			var g = _api.get_game()
			if g != null and not is_online_mp():
				if on:
					_ensure_free_strikes(g, _api.get_player_team())
				else:
					var cmd = g.get("command")
					if cmd != null and is_instance_valid(cmd):
						cmd.set("free_strikes", false)
		"keep_fog_revealed":
			keep_fog_revealed = on
			if not is_online_mp():
				if on:
					action_reveal_fog()
				else:
					action_reset_fog()
		"unit_cap_all_teams":
			unit_cap_all_teams = on
			var g_uc = _api.get_game()
			if g_uc != null and not is_online_mp() and (unit_cap_override > 0 or ai_supply_mult > 1.01):
				_apply_supply_overrides(g_uc)
			_refresh_live_status()
		"ai_boost_manpower":
			ai_boost_manpower = on
			var g_am = _api.get_game()
			if g_am != null and not is_online_mp() and (unit_cap_override > 0 or ai_supply_mult > 1.01):
				_apply_supply_overrides(g_am)
			_refresh_live_status()
		"allow_coop_host":
			allow_coop_host = on
			_sync_mp_split_for_coop()
			if not _coop_save_guard and _api != null and _api.has_method("set_setting"):
				_coop_save_guard = true
				_api.set_setting("allow_coop_host", on)
				_coop_save_guard = false
			_refresh_live_status()
	_sync_checkbox(key, on)

func _sync_checkbox(key: String, on: bool) -> void:
	if _chk_map.has(key):
		var chk: CheckBox = _chk_map[key]
		if is_instance_valid(chk) and chk.button_pressed != on:
			chk.set_pressed_no_signal(on)

func _set_feedback(msg: String, is_err: bool) -> void:
	if _api:
		if is_err:
			_api.log_warn(msg)
		else:
			_api.log_info(msg)
		if not _ui_open and _api.has_method("notify"):
			_api.notify(msg, "error" if is_err else "info", 2.8)
	if _feedback_lbl:
		_feedback_lbl.text = msg
		_feedback_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.45, 0.45) if is_err else Color(0.55, 0.94, 0.64)
		)

func _create_theme() -> Theme:
	var t := Theme.new()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.08, 0.09, 0.105, 0.96)
	panel.border_color = Color(0.84, 0.62, 0.20, 0.95)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(5)
	panel.set_content_margin_all(10)
	t.set_stylebox("panel", "PanelContainer", panel)

	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.15, 0.18, 0.205, 1.0)
	btn.border_color = Color(0.32, 0.37, 0.41, 1.0)
	btn.set_border_width_all(1)
	btn.set_corner_radius_all(3)
	btn.set_content_margin_all(6)

	var btn_h: StyleBoxFlat = btn.duplicate()
	btn_h.bg_color = Color(0.22, 0.26, 0.30, 1.0)
	btn_h.border_color = Color(0.92, 0.70, 0.24, 1.0)

	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", btn_h)
	t.set_stylebox("pressed", "Button", btn_h)
	t.set_stylebox("focus", "Button", btn_h)
	t.set_color("font_color", "Button", Color(0.93, 0.95, 0.97))
	t.set_color("font_color", "Label", Color(0.90, 0.92, 0.95))

	var tab_p := StyleBoxFlat.new()
	tab_p.bg_color = Color(0.10, 0.115, 0.13, 1.0)
	tab_p.border_color = Color(0.25, 0.30, 0.34, 1.0)
	tab_p.set_border_width_all(1)
	tab_p.set_content_margin_all(10)
	t.set_stylebox("panel", "TabContainer", tab_p)

	var tab_s := StyleBoxFlat.new()
	tab_s.bg_color = Color(0.19, 0.22, 0.25, 1.0)
	tab_s.border_color = Color(0.92, 0.70, 0.22, 1.0)
	tab_s.border_width_top = 2
	tab_s.border_width_left = 1
	tab_s.border_width_right = 1
	tab_s.set_content_margin_all(7)
	t.set_stylebox("tab_selected", "TabContainer", tab_s)

	var tab_u := StyleBoxFlat.new()
	tab_u.bg_color = Color(0.10, 0.11, 0.125, 1.0)
	tab_u.border_color = Color(0.22, 0.26, 0.30, 1.0)
	tab_u.set_border_width_all(1)
	tab_u.set_content_margin_all(7)
	t.set_stylebox("tab_unselected", "TabContainer", tab_u)

	t.set_font_size("font_size", "Label", 13)
	t.set_font_size("font_size", "Button", 13)
	return t

func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "DefiladeCheatMenuLayer"
	_ui_layer.layer = 130
	_ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS

	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _create_theme()
	_ui_layer.add_child(root)

	# Optional standalone corner button (hidden by default when DefiladeSE v1.1.0+ Mod Dock is active)
	var hk_short: String = _hotkey_short_label(menu_hotkey_name)
	_badge_btn = Button.new()
	_badge_btn.text = "[%s] Cheat Menu" % hk_short
	_badge_btn.position = Vector2(12, 44)
	_badge_btn.custom_minimum_size = Vector2(145, 24)
	_badge_btn.focus_mode = Control.FOCUS_NONE
	_badge_btn.modulate = Color(1, 1, 1, 0.78)
	if _has_se_dock:
		_badge_btn.visible = bool(_api.get_setting("show_standalone_f10_btn", false))
	else:
		_badge_btn.visible = bool(_api.get_setting("show_f10_badge", true))
	_badge_btn.pressed.connect(toggle_menu)
	root.add_child(_badge_btn)

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.02, 0.03, 0.04, 0.55)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.visible = false
	root.add_child(_backdrop)

	_window = PanelContainer.new()
	_window.anchor_left = 0.14
	_window.anchor_top = 0.10
	_window.anchor_right = 0.86
	_window.anchor_bottom = 0.90
	_window.offset_left = 0
	_window.offset_top = 0
	_window.offset_right = 0
	_window.offset_bottom = 0
	_window.mouse_filter = Control.MOUSE_FILTER_STOP
	_window.visible = false
	root.add_child(_window)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_window.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "DEFILADE TACTICAL CHEAT & SANDBOX MENU  v%s" % MOD_VERSION
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.96, 0.76, 0.26))
	hdr.add_child(title)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)

	_status_lbl = Label.new()
	_status_lbl.text = "SP Ready"
	_status_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.88))
	hdr.add_child(_status_lbl)

	_close_btn = Button.new()
	_close_btn.text = "Close [%s]" % hk_short
	_close_btn.pressed.connect(func(): set_menu_open(false))
	hdr.add_child(_close_btn)

	_mp_banner = Label.new()
	_mp_banner.text = "ONLINE MULTIPLAYER DETECTED — ALL CHEATS AUTOMATICALLY DISABLED"
	_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42))
	_mp_banner.visible = false
	vbox.add_child(_mp_banner)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(tabs)

	tabs.add_child(_build_economy_tab())
	tabs.add_child(_build_combat_tab())
	tabs.add_child(_build_spawner_tab())
	tabs.add_child(_build_world_tab())

	# Bottom feedback bar
	_feedback_lbl = Label.new()
	_feedback_lbl.text = "Single-Player / Private Co-op Host Ready. Press %s anytime to toggle." % hk_short
	_feedback_lbl.add_theme_color_override("font_color", Color(0.60, 0.86, 0.68))
	vbox.add_child(_feedback_lbl)

	_api.add_overlay(_ui_layer)

func _add_section_header(parent: VBoxContainer, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.94, 0.76, 0.32))
	l.add_theme_font_size_override("font_size", 14)
	parent.add_child(l)

func _add_toggle_chk(parent: Control, key: String, text: String, initial: bool) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = text
	cb.button_pressed = initial
	cb.toggled.connect(func(on: bool):
		_set_toggle(key, on)
		_set_feedback("%s -> %s" % [text, "ON" if on else "OFF"], false)
	)
	_chk_map[key] = cb
	parent.add_child(cb)
	return cb

func _add_action_btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _build_economy_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Economy & Strikes"
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	_add_section_header(v, "Continuous Resource Cheats")
	_add_toggle_chk(v, "inf_resources", "Unlimited Supply, Manpower & Sandbags (Auto-Refill)", inf_resources)
	_add_toggle_chk(v, "free_strikes_on", "Free Air / Artillery Strikes (command.free_strikes)", free_strikes_on)
	_add_toggle_chk(v, "instant_recruit", "Instant Recruit (Infantry, Vehicles & Helicopters)", instant_recruit)
	_add_toggle_chk(v, "auto_build_defences", "Instant Auto-Build: Trenches, Camo Nets, Wire & Field Defences", auto_build_defences)
	_add_toggle_chk(v, "auto_build_buildings", "Instant Auto-Build: Buildings, FOBs & Outposts", auto_build_buildings)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Army Unit Cap — All Modes (Skirmish, Defend, Front Defend, Campaign & Hunt)")
	var cap_row := HBoxContainer.new()
	cap_row.add_theme_constant_override("separation", 6)
	v.add_child(cap_row)
	_add_action_btn(cap_row, "Default (Native)", func(): action_set_unit_cap(0))
	_add_action_btn(cap_row, "250", func(): action_set_unit_cap(250))
	_add_action_btn(cap_row, "500", func(): action_set_unit_cap(500))
	_add_action_btn(cap_row, "1000", func(): action_set_unit_cap(1000))
	_add_action_btn(cap_row, "Unlimited (9999)", func(): action_set_unit_cap(9999))
	_unit_cap_lbl = Label.new()
	_unit_cap_lbl.text = "Current Cap: Default (Native)"
	_unit_cap_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
	v.add_child(_unit_cap_lbl)
	_add_toggle_chk(v, "unit_cap_all_teams", "Also apply custom Unit Cap to Enemy AI (huge battles)", unit_cap_all_teams)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Enemy AI Supply & Manpower Boost (Above 200%)")
	var ai_row := HBoxContainer.new()
	ai_row.add_theme_constant_override("separation", 6)
	v.add_child(ai_row)
	_add_action_btn(ai_row, "Default (1x)", func(): action_set_ai_supply_mult(1.0))
	_add_action_btn(ai_row, "300% (3x)", func(): action_set_ai_supply_mult(3.0))
	_add_action_btn(ai_row, "500% (5x)", func(): action_set_ai_supply_mult(5.0))
	_add_action_btn(ai_row, "1000% (10x)", func(): action_set_ai_supply_mult(10.0))
	_add_action_btn(ai_row, "2500% (25x)", func(): action_set_ai_supply_mult(25.0))
	_ai_sup_lbl = Label.new()
	_ai_sup_lbl.text = "Enemy AI Economy: Default (1x)"
	_ai_sup_lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.62))
	v.add_child(_ai_sup_lbl)
	_add_toggle_chk(v, "ai_boost_manpower", "Also scale Enemy AI Manpower rate & pool (so AI spends its supply)", ai_boost_manpower)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Instant Resource Grants")

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 8)
	v.add_child(r1)
	_add_action_btn(r1, "+1,000 Supply", func(): action_add_supply(1000.0))
	_add_action_btn(r1, "+10,000 Supply", func(): action_add_supply(10000.0))
	_add_action_btn(r1, "+50 Manpower", func(): action_add_manpower(50.0))
	_add_action_btn(r1, "+500 Manpower", func(): action_add_manpower(500.0))

	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 8)
	v.add_child(r2)
	_add_action_btn(r2, "+500 Sandbags", func(): action_add_sandbags(500))
	_add_action_btn(r2, "+5 Airstrikes", func(): action_add_strikes(5))
	_add_action_btn(r2, "+5 Jets/JDAM/Napalm", func(): action_add_ea_ordnance(5))
	_add_action_btn(r2, "+1 Tactical Nuke", func(): action_add_nukes(1))

	return scroll

func _build_combat_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Units & Combat"
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	_add_section_header(v, "Friendly Army Toggles")
	_add_toggle_chk(v, "god_soldiers", "Soldier God Mode (Full HP, Auto-Revive, No Limp)", god_soldiers)
	_add_toggle_chk(v, "god_vehicles", "Vehicle God Mode (Full HP, Auto-Repair Tracks/Fuel/Fire)", god_vehicles)
	_add_toggle_chk(v, "god_buildings", "Building, FOB & Outpost God Mode (Invincible Bases, Facilities, Outposts & Forts)", god_buildings)
	_add_toggle_chk(v, "inf_ammo", "Infinite Ammo, Vehicles, Drones, Missiles & No Jams (All Units, Vehicles & Outposts)", inf_ammo)
	_add_toggle_chk(v, "no_suppression", "No Suppression & Laser Steady Aim (Friendly Infantry)", no_suppression)
	_add_toggle_chk(v, "instant_veh_reload", "Instant Vehicle Main Gun, MG & TOW/Missile Reload (Friendly Vehicles)", instant_veh_reload)

	var spd_row := HBoxContainer.new()
	spd_row.add_theme_constant_override("separation", 10)
	v.add_child(spd_row)
	var sl := Label.new()
	sl.text = "Friendly Soldier Move Speed:"
	sl.custom_minimum_size = Vector2(210, 0)
	spd_row.add_child(sl)
	var slider := HSlider.new()
	slider.min_value = 0.5
	slider.max_value = 3.0
	slider.step = 0.1
	slider.value = soldier_speed_mult
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value_changed.connect(func(val: float):
		soldier_speed_mult = val
		_speed_lbl.text = "%.1fx" % val
		if absf(val - 1.0) <= 0.01:
			_restore_soldier_speeds()
	)
	spd_row.add_child(slider)
	_speed_lbl = Label.new()
	_speed_lbl.text = "1.0x"
	_speed_lbl.custom_minimum_size = Vector2(48, 0)
	spd_row.add_child(_speed_lbl)

	v.add_child(HSeparator.new())
	_add_section_header(v, "One-Click Battlefield Actions")

	var a1 := HBoxContainer.new()
	a1.add_theme_constant_override("separation", 8)
	v.add_child(a1)
	_add_action_btn(a1, "Heal & Revive Friendly", action_heal_revive_all)
	_add_action_btn(a1, "Resupply All Friendly", action_resupply_all)
	_add_action_btn(a1, "Repair Vehicles", action_repair_all_vehicles)
	_add_action_btn(a1, "Repair Buildings & Outposts", action_repair_all_buildings)

	var a2 := HBoxContainer.new()
	a2.add_theme_constant_override("separation", 8)
	v.add_child(a2)
	_add_action_btn(a2, "Eliminate All Enemy Infantry", action_kill_enemy_soldiers)
	_add_action_btn(a2, "Destroy All Enemy Vehicles", action_destroy_enemy_vehicles)

	return scroll

func _build_spawner_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "Sandbox Spawner"
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	_add_section_header(v, "Spawn Units, Vehicles & Strikes at Camera Center")

	var team_row := HBoxContainer.new()
	team_row.add_theme_constant_override("separation", 16)
	v.add_child(team_row)
	_spawn_enemy_chk = CheckBox.new()
	_spawn_enemy_chk.text = "Spawn as ENEMY Team (unchecked = Friendly)"
	team_row.add_child(_spawn_enemy_chk)
	_spawn_friendly_ai_chk = CheckBox.new()
	_spawn_friendly_ai_chk.text = "AI Controls Friendly Spawns (Auto in Watch AI Play)"
	_spawn_friendly_ai_chk.button_pressed = spawn_friendly_ai_control
	_spawn_friendly_ai_chk.toggled.connect(func(on: bool):
		spawn_friendly_ai_control = on
		_set_feedback("AI Controls Friendly Spawns -> %s" % ("ON" if on else "OFF (Auto in Watch AI Play)"), false)
	)
	team_row.add_child(_spawn_friendly_ai_chk)

	# Full Barracks Squad / Team spawner row
	var sq_row := HBoxContainer.new()
	sq_row.add_theme_constant_override("separation", 8)
	v.add_child(sq_row)
	var sql := Label.new()
	sql.text = "Squad / Team:"
	sql.custom_minimum_size = Vector2(108, 0)
	sq_row.add_child(sql)
	_squad_kind_opt = OptionButton.new()
	_squad_kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sq_row.add_child(_squad_kind_opt)
	var spawn_sq_btn := Button.new()
	spawn_sq_btn.text = "Spawn Squad"
	spawn_sq_btn.pressed.connect(func():
		if _squad_kind_opt.selected >= 0:
			action_spawn_squad(_squad_kind_opt.get_item_id(_squad_kind_opt.selected))
	)
	sq_row.add_child(spawn_sq_btn)

	# Single Infantry spawner row
	var inf_row := HBoxContainer.new()
	inf_row.add_theme_constant_override("separation", 8)
	v.add_child(inf_row)
	var il := Label.new()
	il.text = "Single Soldier:"
	il.custom_minimum_size = Vector2(108, 0)
	inf_row.add_child(il)
	_unit_kind_opt = OptionButton.new()
	_unit_kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inf_row.add_child(_unit_kind_opt)
	var spawn_inf_btn := Button.new()
	spawn_inf_btn.text = "Spawn Single"
	spawn_inf_btn.pressed.connect(func():
		if _unit_kind_opt.selected >= 0:
			action_spawn_infantry(_unit_kind_opt.get_item_id(_unit_kind_opt.selected))
	)
	inf_row.add_child(spawn_inf_btn)
	var spawn_rec_btn := Button.new()
	spawn_rec_btn.text = "+ Recon"
	spawn_rec_btn.pressed.connect(action_spawn_recon)
	inf_row.add_child(spawn_rec_btn)
	var spawn_eng_btn := Button.new()
	spawn_eng_btn.text = "+ Engineer"
	spawn_eng_btn.pressed.connect(action_spawn_engineer)
	inf_row.add_child(spawn_eng_btn)

	# Vehicle spawner row
	var veh_row := HBoxContainer.new()
	veh_row.add_theme_constant_override("separation", 8)
	v.add_child(veh_row)
	var vl := Label.new()
	vl.text = "Vehicle:"
	vl.custom_minimum_size = Vector2(108, 0)
	veh_row.add_child(vl)
	_veh_kind_opt = OptionButton.new()
	_veh_kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	veh_row.add_child(_veh_kind_opt)
	var spawn_veh_btn := Button.new()
	spawn_veh_btn.text = "Spawn Vehicle"
	spawn_veh_btn.pressed.connect(func():
		if _veh_kind_opt.selected >= 0:
			action_spawn_vehicle(_veh_kind_opt.get_item_id(_veh_kind_opt.selected))
	)
	veh_row.add_child(spawn_veh_btn)

	# Helicopter spawner row
	var heli_row := HBoxContainer.new()
	heli_row.add_theme_constant_override("separation", 8)
	v.add_child(heli_row)
	var hl := Label.new()
	hl.text = "Helicopter:"
	hl.custom_minimum_size = Vector2(108, 0)
	heli_row.add_child(hl)
	_heli_kind_opt = OptionButton.new()
	_heli_kind_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for hp in [[6, "Hind Gunship (Mi-24) (#6)"], [15, "Apache Gunship (AH-64) (#15)"], [16, "Black Hawk (UH-60) (#16)"]]:
		_heli_kind_opt.add_item(str(hp[1]), int(hp[0]))
	heli_row.add_child(_heli_kind_opt)
	var spawn_heli_btn := Button.new()
	spawn_heli_btn.text = "Spawn Helicopter"
	spawn_heli_btn.pressed.connect(func():
		if _heli_kind_opt.selected >= 0:
			action_spawn_helicopter(_heli_kind_opt.get_item_id(_heli_kind_opt.selected))
	)
	heli_row.add_child(spawn_heli_btn)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Ordnance & Instant Fortifications (At Camera Center)")

	var ord_row := HBoxContainer.new()
	ord_row.add_theme_constant_override("separation", 8)
	v.add_child(ord_row)
	_add_action_btn(ord_row, "Call Airstrike", action_call_airstrike)
	_add_action_btn(ord_row, "Call Tactical Nuke", action_call_nuke)
	_add_action_btn(ord_row, "Artillery Blast", action_artillery_blast)

	var fort_row := HBoxContainer.new()
	fort_row.add_theme_constant_override("separation", 8)
	v.add_child(fort_row)
	_add_action_btn(fort_row, "Build MG Nest", func(): action_build_fort("mg_nest"))
	_add_action_btn(fort_row, "Build Tank Pit", func(): action_build_fort("tank_pit"))
	_add_action_btn(fort_row, "Build Watchtower", func(): action_build_fort("tower"))

	return scroll

func _build_world_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "World, Camera & Settings"
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)

	_add_section_header(v, "Menu Keybind & Private Co-op vs AI Settings")
	var hk_row := HBoxContainer.new()
	hk_row.add_theme_constant_override("separation", 8)
	v.add_child(hk_row)
	var hkl := Label.new()
	hkl.text = "Open/Close Menu Hotkey:"
	hkl.custom_minimum_size = Vector2(180, 0)
	hk_row.add_child(hkl)
	_hotkey_opt = OptionButton.new()
	_hotkey_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for hi in range(MENU_HOTKEY_OPTIONS.size()):
		_hotkey_opt.add_item(MENU_HOTKEY_OPTIONS[hi], hi)
	var cur_hi: int = MENU_HOTKEY_OPTIONS.find(menu_hotkey_name)
	_hotkey_opt.select(cur_hi if cur_hi >= 0 else 0)
	_hotkey_opt.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < MENU_HOTKEY_OPTIONS.size():
			action_set_menu_hotkey(MENU_HOTKEY_OPTIONS[idx], true)
	)
	hk_row.add_child(_hotkey_opt)
	_add_toggle_chk(v, "allow_coop_host", "Allow Host Cheats in Private Co-op vs AI (Host Only — PvP Always Locked)", allow_coop_host)
	var coop_note := Label.new()
	coop_note.text = "Co-op Tip: Enable this BEFORE hosting the Co-op lobby so Host runs authoritative sim. Cheats automatically sync to Co-op friends (PvP / Versus stays locked)."
	coop_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	coop_note.add_theme_color_override("font_color", Color(0.68, 0.78, 0.86))
	coop_note.add_theme_font_size_override("font_size", 11)
	v.add_child(coop_note)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Fog of War & Vision")
	_add_toggle_chk(v, "keep_fog_revealed", "Keep Fog of War Permanently Revealed", keep_fog_revealed)
	var fog_row := HBoxContainer.new()
	fog_row.add_theme_constant_override("separation", 8)
	v.add_child(fog_row)
	_add_action_btn(fog_row, "Reveal Fog Once", action_reveal_fog)
	_add_action_btn(fog_row, "Restore Fog", action_reset_fog)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Game Speed (Time Scale — Single-Player Only)")
	var ts_row := HBoxContainer.new()
	ts_row.add_theme_constant_override("separation", 6)
	v.add_child(ts_row)
	for preset in [0.0, 0.25, 0.5, 1.0, 2.0, 4.0]:
		var lbl: String = "Pause" if preset == 0.0 else ("%sx" % str(preset))
		_add_action_btn(ts_row, lbl, func():
			if not _guard_sp("Time Scale"): return
			if is_coop_host_active():
				_set_feedback("Time Scale is disabled in Co-op to prevent client desync/timeouts.", true)
				return
			Engine.time_scale = preset
			_timescale_lbl.text = "Current: %.2fx" % preset
			_set_feedback("Game Speed set to %.2fx" % preset, false)
		)
	_timescale_lbl = Label.new()
	_timescale_lbl.text = "Current: 1.00x"
	v.add_child(_timescale_lbl)

	v.add_child(HSeparator.new())
	_add_section_header(v, "Tactical Camera Freedom")
	var cam_row := HBoxContainer.new()
	cam_row.add_theme_constant_override("separation", 8)
	v.add_child(cam_row)
	_add_action_btn(cam_row, "Wide Zoom (80)", func():
		var g = _api.get_game()
		if g: g.set("_zoom_to", 80.0); g.set("_cam_zoom", 80.0)
	)
	_add_action_btn(cam_row, "Commander Zoom (130)", func():
		var g = _api.get_game()
		if g: g.set("_zoom_to", 130.0); g.set("_cam_zoom", 130.0)
	)
	_add_action_btn(cam_row, "Top-Down Pitch (72°)", func():
		var g = _api.get_game()
		if g and g.has_method("set_cam_pitch"): g.call("set_cam_pitch", 72.0)
	)
	_add_action_btn(cam_row, "Default View (35° / 33)", func():
		var g = _api.get_game()
		if g:
			if g.has_method("set_cam_pitch"): g.call("set_cam_pitch", 35.264)
			g.set("_zoom_to", 33.0); g.set("_cam_zoom", 33.0)
	)

	return scroll

func _refresh_live_status() -> void:
	if _status_lbl == null:
		return
	var mp_st: String = _get_mp_mode_state()
	var mp: bool = (mp_st != "SP" and mp_st != "COOP_HOST")
	var ss_pup: bool = (mp_st == "SP") and is_solo_split_puppet()
	if _mp_banner:
		match mp_st:
			"PVP_LOCKED":
				_mp_banner.text = "ONLINE PVP / VERSUS DETECTED — ALL CHEATS PERMANENTLY DISABLED"
				_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42))
				_mp_banner.visible = true
			"MP_LOCKED":
				_mp_banner.text = "ONLINE MULTIPLAYER DETECTED — CHEATS DISABLED (Enable 'Allow Co-op Host' in Settings before hosting private Co-op)"
				_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.42, 0.42))
				_mp_banner.visible = true
			"COOP_CLIENT":
				_mp_banner.text = "CO-OP CLIENT — Only the Lobby Host can run cheats (Host's cheats sync to all teammates automatically)"
				_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
				_mp_banner.visible = true
			"COOP_HOST_MPSPLIT":
				_mp_banner.text = "CO-OP HOST (MPSPLIT PUPPET) — Leave & re-host lobby with 'Allow Co-op Host' ON so Host runs authoritative sim"
				_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
				_mp_banner.visible = true
			"COOP_HOST":
				_mp_banner.text = "PRIVATE CO-OP HOST MODE ACTIVE — Host cheats sync to Co-op teammates (PvP remains locked)"
				_mp_banner.add_theme_color_override("font_color", Color(0.45, 0.90, 0.72))
				_mp_banner.visible = true
			_:
				if ss_pup:
					_mp_banner.text = "SOLOSPLIT PUPPET ACTIVE — Restart match (or update DefiladeSE v1.1.3+) for authoritative single-player cheats"
					_mp_banner.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
					_mp_banner.visible = true
				else:
					_mp_banner.visible = false
	var g = _api.get_game()
	if g == null:
		_status_lbl.text = "No Game"
		return
	var pteam: int = _api.get_player_team()
	var pforce_v = g.get("player_force")
	var pforce: int = int(pforce_v) if (pforce_v is int or pforce_v is float) else 0
	var sup_txt: String = "-"
	var men_txt: String = "-"
	var cap_used_txt: String = ""
	var sup = g.get("supply")
	var eco: Object = _get_campaign_eco(g)
	var df: Object = _get_defend_mode(g)
	var hunt = g.get("hunt")

	if df != null and df.has_method("supply"):
		sup_txt = "%.0f" % float(df.call("supply", pteam))
	elif eco != null and eco.has_method("amount"):
		sup_txt = "%.0f" % float(eco.call("amount", pteam, "supply", pforce))
		men_txt = "%.0f" % float(eco.call("amount", pteam, "manpower", pforce))
	elif sup != null and is_instance_valid(sup):
		if sup.has_method("balance"):
			sup_txt = "%.0f" % float(sup.call("balance", pteam, pforce))
		if sup.has_method("men"):
			men_txt = "%.0f" % float(sup.call("men", pteam, pforce))

	if hunt is Object and is_instance_valid(hunt):
		var slots = hunt.get("slots")
		var me_p = hunt.call("me") if hunt.has_method("me") else null
		if me_p is Object and is_instance_valid(me_p) and slots is Object and is_instance_valid(slots) and slots.has_method("cap"):
			var seat_s: String = str(me_p.get("seat"))
			var st_men: int = int(me_p.get("standing"))
			var st_cap: int = int(slots.call("cap", seat_s))
			var st_cap_txt: String = "Unlimited" if st_cap >= 9999 else str(st_cap)
			cap_used_txt = "  |  Defend/Hunt Pop: %d / %s" % [st_men, st_cap_txt]
	elif eco != null and eco.has_method("cap_of") and eco.has_method("held"):
		var f_used: float = float(eco.call("held", pteam, pforce))
		var f_cap: int = int(eco.call("cap_of", pteam, pforce))
		var f_cap_txt: String = "Unlimited" if f_cap >= 9999 else str(f_cap)
		cap_used_txt = "  |  Front Pop: %.0f / %s" % [f_used, f_cap_txt]
	elif sup != null and is_instance_valid(sup):
		var ac: Script = _get_army_cap_script()
		if ac != null and ac.has_method("room") and ac.has_method("used"):
			var au: float = float(ac.call("used", sup, pteam, pforce, false))
			var ar: int = int(ac.call("room", sup, pteam, pforce))
			var ac_off: bool = bool(ac.get("shell_off"))
			var ar_txt: String = "Unlimited" if (ac_off or ar <= 0 or ar >= 9999) else str(ar)
			cap_used_txt = "  |  Army Pop: %.0f / %s" % [au, ar_txt]
		elif sup.has_method("force_used") and sup.has_method("force_cap"):
			var fu: float = float(sup.call("force_used", pteam))
			var fc_v: float = float(sup.call("force_cap", pteam))
			var fc_txt: String = "Unlimited" if (is_inf(fc_v) or fc_v >= 1e8) else ("%.0f" % fc_v)
			cap_used_txt = "  |  Force Used: %.0f / %s" % [fu, fc_txt]
	if _unit_cap_lbl != null:
		var def_cap_name: String = "Default (%d)" % _native_men_cap if _native_men_cap > 0 else "Default (Native)"
		var cap_name: String = def_cap_name if unit_cap_override <= 0 else ("Unlimited (9999)" if unit_cap_override >= 9999 else str(unit_cap_override))
		_unit_cap_lbl.text = "Current Cap: %s%s%s" % [
			cap_name,
			" [All Teams]" if (unit_cap_override > 0 and unit_cap_all_teams) else "",
			cap_used_txt,
		]
	if _ai_sup_lbl != null:
		var ai_extra := ""
		if sup != null and is_instance_valid(sup):
			var eteam: int = 1 if pteam == 0 else 0
			var fobs = sup.get("fobs")
			if fobs is Array:
				for f in fobs:
					if f is Object and is_instance_valid(f) and int(f.get("team")) == eteam:
						if sup.has_method("delivery_value"):
							ai_extra += "  |  AI Delivery: %.0f / truck" % float(sup.call("delivery_value", f))
						break
			if sup.has_method("men_rate"):
				ai_extra += "  |  AI Men: %.1f/m" % float(sup.call("men_rate", eteam))
		var ai_name: String = "Default (1x)" if ai_supply_mult <= 1.01 else ("%.0f%% (%.0fx)%s" % [ai_supply_mult * 100.0, ai_supply_mult, " + Men" if ai_boost_manpower else ""])
		_ai_sup_lbl.text = "Enemy AI Economy: %s%s" % [ai_name, ai_extra]
	var mode_tag: String = "SP ACTIVE"
	match mp_st:
		"COOP_HOST": mode_tag = "CO-OP HOST"
		"COOP_CLIENT": mode_tag = "CO-OP CLIENT"
		"COOP_HOST_MPSPLIT": mode_tag = "CO-OP RE-HOST"
		"PVP_LOCKED": mode_tag = "PVP LOCKED"
		"MP_LOCKED": mode_tag = "MP LOCKED"
	_status_lbl.text = "%s  |  Supply: %s  |  Men: %s  |  Units: %d/%d" % [
		mode_tag,
		sup_txt, men_txt,
		_api.get_soldiers().size(),
		_api.get_vehicles().size(),
	]
