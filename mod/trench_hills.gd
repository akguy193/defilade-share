extends RefCounted
# Digging on real hills. The game cuts, draws and measures its trenches on flat land at height
# nought. This stands between: what it builds is bent onto our ground, our ground is opened where
# it digs, and every height it is asked for or answers with is carried across.

const TILE := 32.0
const SURFACE := "res://shaders/trench_surface.gdshader"

var home = null
var tn = null
var runs = null
var raw := 0            # above nought: the game is talking to itself, in flat land
var any := false
var note := {}

var _hm: PackedFloat32Array
var _hn := 0
var _ext := 0.0
var _step := 4.0
var _half := 0.0
var _surf: Shader = null
var _surf_code := ""
var _seen := {}         # node id -> what it held when last bent
var _open := {}         # deck tiles the game has cut in place of our ground
var _tops := {}         # our own ground tiles: index -> {mi, cs, mesh, shape, i, j}
var _t := 0.0
var _slots_done := {}
var _main := OS.get_main_thread_id()

func begin(h) -> void:
	home = h
	_hm = h._h
	_hn = h._hn
	_ext = h._ext
	_step = h._step
	_half = h.half()
	var im := Image.create_from_data(_hn, _hn, false, Image.FORMAT_RF, _hm.to_byte_array())
	var tex := ImageTexture.create_from_image(im)
	_ink_begin(tex)
	_surf = load(SURFACE)
	if _surf == null or _surf_code != "":
		return
	var c := _surf.code
	var mark := "w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);"
	if not c.contains(mark) or c.contains("ht_rise"):
		note["shader"] = "not as expected"
		return
	_surf_code = c
	c = c.replace("void vertex() {", """uniform sampler2D ht_map : filter_nearest, repeat_disable;
float ht_rise(vec2 p) {
	vec2 g = clamp((p + %f) / %f, vec2(0.0), vec2(%f));
	ivec2 i = ivec2(floor(g));
	vec2 f = g - vec2(i);
	float b = texelFetch(ht_map, i + ivec2(1, 0), 0).r;
	float d = texelFetch(ht_map, i + ivec2(0, 1), 0).r;
	if (f.x + f.y <= 1.0) {
		float a = texelFetch(ht_map, i, 0).r;
		return a + f.x * (b - a) + f.y * (d - a);
	}
	float e = texelFetch(ht_map, i + ivec2(1, 1), 0).r;
	return e + (1.0 - f.x) * (d - e) + (1.0 - f.y) * (b - e);
}

void vertex() {""" % [_ext, _step, _hn - 1.001])
	# not what is seen in the look below, nor what already stands on the hill by its own place
	c = c.replace(mark, mark + "\n\tfloat ht_o = ht_rise(MODEL_MATRIX[3].xz);\n\tbool ht_up = abs(MODEL_MATRIX[3].x) + abs(MODEL_MATRIX[3].z) > 0.05 && ht_o > 0.3 && abs(MODEL_MATRIX[3].y - ht_o) < 0.25;\n\tif (CAMERA_VISIBLE_LAYERS != 262144u && !ht_up) {\n\t\tVERTEX += (inverse(MODEL_MATRIX) * vec4(0.0, ht_rise(w_pos.xz), 0.0, 0.0)).xyz;\n\t}")
	_surf.code = c
	_surf.set_default_texture_parameter("ht_map", tex)

# Rings, lanes, supply lines and the marks of an order are drawn close to height nought. Whatever is
# drawn far beneath the hill is raised to it as it is drawn.
const INK := "res://shaders/order_line.gdshader"
const INK_RISE := """
void vertex() {
	vec3 ht_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float ht_g = ht_rise(ht_w.xz);
	if (CAMERA_VISIBLE_LAYERS != 262144u && ht_w.y > -45.0 && ht_w.y < 0.35 * ht_g && ht_g - ht_w.y > 3.0) {
		VERTEX.y += ht_g;
	}
}
"""
var _ink: Shader = null
var _ink_code := ""
var marks_mat: ShaderMaterial = null
func _rise_fn() -> String:
	return """uniform sampler2D ht_map : filter_nearest, repeat_disable;
float ht_rise(vec2 p) {
	vec2 g = clamp((p + %f) / %f, vec2(0.0), vec2(%f));
	ivec2 i = ivec2(floor(g));
	vec2 f = g - vec2(i);
	float a = texelFetch(ht_map, i, 0).r;
	float b = texelFetch(ht_map, i + ivec2(1, 0), 0).r;
	float d = texelFetch(ht_map, i + ivec2(0, 1), 0).r;
	float e = texelFetch(ht_map, i + ivec2(1, 1), 0).r;
	return mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
}
""" % [_ext, _step, _hn - 1.001]

func _ink_begin(tex: Texture2D) -> void:
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode blend_mix, unshaded, depth_test_disabled, cull_disabled, shadows_disabled;\n" + _rise_fn() + INK_RISE + "void fragment() {\n\tALBEDO = COLOR.rgb;\n\tALPHA = COLOR.a;\n}\n"
	sh.set_default_texture_parameter("ht_map", tex)
	marks_mat = ShaderMaterial.new()
	marks_mat.shader = sh
	if not ResourceLoader.exists(INK) or _ink_code != "":
		return
	_ink = load(INK)
	var c := _ink.code
	if c.contains("void vertex()") or c.count("void fragment() {") != 1:
		note["ink"] = "not as expected"
		return
	_ink_code = c
	_ink.code = c.replace("void fragment() {", _rise_fn() + INK_RISE + "\nvoid fragment() {")
	_ink.set_default_texture_parameter("ht_map", tex)

func _ink_end() -> void:
	if _ink != null and _ink_code != "":
		_ink.code = _ink_code
	_ink_code = ""
	marks_mat = null

func end() -> void:
	_ink_end()
	if _surf != null and _surf_code != "":
		_surf.code = _surf_code
	_surf_code = ""
	_seen.clear()
	_asked.clear()
	_open.clear()
	_tops.clear()
	_slots_done.clear()
	any = false
	tn = null
	runs = null
	_minds_back()

# ------------------------------------------------------------------ heights across

func gy(x: float, z: float) -> float:
	return home._ts.gy(x, z)

func _is_way(v: Vector3) -> bool:
	return v.length_squared() < 1.1

# Tunnels are dug at the game's own depth under nought all over the map, however high the hill above:
# the game tells what is underground by that depth alone, in ways that cannot be laid over. Only the
# shafts reach from there to the top of the hill.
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

# how far a dug channel lies under the ground at this place; nought where nothing is dug
func drop(x: float, z: float) -> float:
	if not any or through() or tn == null or not is_instance_valid(tn):
		return 0.0
	if not _open.has(Vector2i(floori((x + _half) / TILE), floori((z + _half) / TILE))) and tn.cells.is_empty():
		return 0.0
	go_in()
	var p := Vector3(x, 0.0, z)
	var d := 0.0
	if tn.contains_point(p):
		d = minf(0.0, tn.floor_y(p))
	go_out()
	return d

# ------------------------------------------------------------------ the two scripts of the game's

const T_AT := ["centre_of", "dig_stand", "dig_focus", "next_work", "net_off_band", "_dig_point", "_inside_dig_point", "_line_mid", "_line_point", "_section_mid", "_section_point", "_section_dig_point", "traversal_between", "dump_anchor", "nest_lip"]
const T_Y := ["floor_y", "drawn_ground_y"]
const T_IN := ["contains_point", "blast_shelter", "sheltered", "under_roof", "near_dug", "net_hit", "net_blast", "blast_nets", "under_net", "net_between", "hides_from_above", "wall_beside", "speed_scale_at", "section_footing", "net_barred", "net_leg_barred", "nets_near", "lip_grip_height", "can_dig_from_inside"]
const T_RAW := ["rebuild", "_rebuild_works", "_cut_stroke_ground", "_absorb", "_flush_traps", "_flush_wire", "_flush_mines", "works_arrays", "works_meshes", "stamp_fields", "_setup_traps", "nav_blocks", "cave_cut"]
const R_AT := ["open_way_in", "route", "crossing"]
const R_Y := ["floor_y", "bank_y", "lip_height"]
const R_IN := ["contains", "near", "near_dug", "tile_d", "under_roof", "wall_side"]
const R_RAW := ["add_run", "add_pieces", "remove_run", "cut", "settle", "flush_picture", "pay_picture", "lay_deck", "make_slots", "stamp_defilade", "_update_rect", "_near_tick", "graph_ready", "_fine_run", "_build_graph", "_near_request", "_near_commit"]
const WAYS := ["out", "facing", "dirv", "normal", "along", "_along", "_out"]

func _literal(v, type: int) -> String:
	if v == null or v is Object:
		return "[]" if type == TYPE_ARRAY else ("{}" if type == TYPE_DICTIONARY else "null")
	return var_to_str(v).replace("inf", "INF")

func _wrap(base, nm: String, how: String) -> String:
	var mi: Dictionary = home._info(base, nm)
	if mi.is_empty() or (int(mi.get("flags", 0)) & METHOD_FLAG_STATIC) != 0:
		note["no " + nm] = true
		return ""
	var ps := []
	var plain := []
	var bent := []
	var args: Array = mi["args"]
	var defs: Array = mi["default_args"]
	var first := ""
	for i in range(args.size()):
		var tt: String = home._type(args[i])
		var an := "a%d" % i
		var p := an + ("" if tt == "" else ": " + tt)
		var di := i - (args.size() - defs.size())
		if di >= 0:
			p += " = " + _literal(defs[di], int(args[i]["type"]))
		ps.append(p)
		plain.append(an)
		if int(args[i]["type"]) == TYPE_VECTOR3 and not (str(args[i]["name"]) in WAYS):
			bent.append("hills.flat(%s)" % an)
			if first == "":
				first = an
		else:
			bent.append(an)
	# men judge whether they are down in the trench by their height alone: judge it from the hill
	if nm in ["traversal_between", "crossing"] and bent.size() > 2:
		bent[2] = "hills.down(a0)"
	var ret: Dictionary = mi["return"]
	var rt: String = home._type(ret)
	var gives := rt != "" or (int(ret.get("usage", 0)) & PROPERTY_USAGE_NIL_IS_VARIANT) != 0
	var call_plain := "super.%s(%s)" % [nm, ", ".join(plain)]
	var call_bent := "super.%s(%s)" % [nm, ", ".join(bent if how != "raw" else plain)]
	var s := "func %s(%s)%s:\n" % [nm, ", ".join(ps), (" -> " + rt) if rt != "" else ("" if gives else " -> void")]
	if gives:
		s += "\tif hills == null or hills.through():\n\t\treturn %s\n\thills.go_in(\"%s\")\n\tvar r = %s\n\thills.go_out()\n" % [call_plain, nm, call_bent]
		if how == "at":
			s += "\treturn hills.up(r)\n\n"
		elif how == "y":
			s += "\treturn r + hills.gy(%s.x, %s.z)\n\n" % [first, first]
		else:
			s += "\treturn r\n\n"
	else:
		s += "\tif hills == null or hills.through():\n\t\t%s\n\t\treturn\n\thills.go_in(\"%s\")\n\t%s\n\thills.go_out()\n\n" % [call_plain, nm, call_bent]
	return s

func _wraps(base, at: Array, y: Array, inn: Array, rw: Array) -> String:
	var s := "var hills = null\n\n"
	for nm in at:
		s += _wrap(base, nm, "at")
	for nm in y:
		s += _wrap(base, nm, "y")
	for nm in inn:
		s += _wrap(base, nm, "in")
	for nm in rw:
		s += _wrap(base, nm, "raw")
	return s

static var _kept := {}

func take_runs(n) -> bool:
	var p := "res://scripts/world/trench_runs.gd"
	if not _kept.has(p):
		var g := GDScript.new()
		g.source_code = 'extends "%s"\n\n' % p + _wraps(load(p), R_AT, R_Y, R_IN, R_RAW)
		if g.reload() != OK:
			home._api.save_json("last_source.json", {"src": g.source_code})
			return false
		_kept[p] = g
	if not home._swap(n, _kept[p]):
		return false
	n.hills = self
	runs = n
	n.child_entered_tree.connect(_soon)
	return true

# a piece the game has just laid is bent before anyone can step on it
var _due := false
func _soon(_c) -> void:
	if not _due:
		_due = true
		_now.call_deferred()

func _now() -> void:
	_due = false
	if home != null and tn != null and is_instance_valid(tn) and is_instance_valid(runs):
		bend()

# The way over the lip is a curve whose middle is fixed in flat land. The man's place along it is
# read from where he stands, and his height taken from the same curve carried onto the hill.
func _climb(s, p: Vector3, g: float) -> bool:
	var a: Vector3 = s._trench_from
	var b: Vector3 = s._trench_to
	var c: Vector3 = s.trench_traverse_crest
	if not (a.is_finite() and b.is_finite() and c.is_finite()):
		return false
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var l := ab.length_squared()
	if l < 0.01:
		return false
	var want := clampf(Vector2(p.x - a.x, p.z - a.z).dot(ab) / l, 0.0, 1.0)
	var fa := flat(a)
	var fb := flat(b)
	var fc := flat(c)
	var best := 1e9
	var y := 0.0
	for j in [false, true]:
		var lo := 0.0
		var hi := 1.0
		for i in range(8):
			var m := (lo + hi) * 0.5
			var q: Vector3 = s.trench_path_point(j, fa, fb, fc, s._trench_dir, m)
			if Vector2(q.x - a.x, q.z - a.z).dot(ab) / l < want:
				lo = m
			else:
				hi = m
		var u := (lo + hi) * 0.5
		# of the two ways over, his is the one the game has just put him on
		var off := absf(float(s.trench_path_point(j, a, b, c, s._trench_dir, u).y) - p.y)
		if off < best:
			best = off
			y = s.trench_path_point(j, fa, fb, fc, s._trench_dir, u).y
	s.global_position = Vector3(p.x, g + clampf(y, -1.9, 1.5), p.z)
	return true

var unstuck := 0
func _on_open_ground(p: Vector3) -> bool:
	for o in [Vector2.ZERO, Vector2(0.8, 0), Vector2(-0.8, 0), Vector2(0, 0.8), Vector2(0, -0.8)]:
		if drop(p.x + o.x, p.z + o.y) != 0.0:
			return false
	return true

# The ladder of a shaft runs from the hill to the tunnel, which may be seventy metres: he climbs its
# first and last lengths, as long together as in flat land, and is passed over what lies between.
const RUNGS_AT := 1.8
const CLIMB := 1.35          # metres a second on a ladder
var _shaft_n := {}
var shafts := 0
func _in_shaft(s) -> bool:
	var l = s.get("ladder_line")
	if not (l is Dictionary) or not l.has("at") or not deep(l["at"].y):
		return false
	var y: float = s.global_position.y
	var hi := gy(l["at"].x, l["at"].z) - RUNGS_AT
	if y >= hi or y <= -RUNGS_AT or hi < 1.0:
		return true
	# where he is on the ladder follows from how long he has been on it
	var id: int = s.get_instance_id()
	var now := Engine.get_physics_frames()
	if now - int(_shaft_n.get(id, -99)) > 4 and s.get("_lad_t") is float:
		var left: float = (hi - y) if s.ladder_going_up() else (y + RUNGS_AT)
		if left > 0.3:
			_shaft_n[id] = now
			s._lad_t += left / CLIMB
			shafts += 1
	# it is no fall
	if s.get("_fall_from") is Vector3:
		s._fall_from = Vector3.INF
	return true

# no man stays under the ground: he is stood on whatever floor is above him
var saved := 0
var routes := 0
var climbs := 0
func hold_up(men: Array) -> void:
	for s in men:
		if not is_instance_valid(s) or not s.is_inside_tree():
			continue
		if not _minds.is_empty():
			_mind(s)
		if s.get("ladder") != null and s.ladder != 0 and _in_shaft(s):
			continue
		# the way finder works apart, in flat land: its steps are raised as the man takes them up
		if "path" in s and s.path is PackedVector3Array and not s.path.is_empty():
			var w: PackedVector3Array = s.path
			var bent := false
			for i in range(w.size()):
				var h := gy(w[i].x, w[i].z)
				if w[i].y < h - 3.0 and not deep(w[i].y):
					w[i].y += h
					bent = true
			if bent:
				s.path = w
				routes += 1
		if s.get("trench_traverse") != null and s.trench_traverse != 0:
			for k in ["_trench_to", "_trench_from", "trench_traverse_crest"]:
				var v: Vector3 = s.get(k)
				if v.is_finite() and v.y < gy(v.x, v.z) - 3.0:
					s.set(k, Vector3(v.x, v.y + gy(v.x, v.z), v.z))
					climbs += 1
		var p: Vector3 = s.global_position
		var g := gy(p.x, p.z)
		if s.get("trench_traverse") != null and s.trench_traverse != 0 and _climb(s, p, g):
			continue
		if absf(p.x) > _half or absf(p.z) > _half:
			continue
		if p.y < -0.9 and g - p.y > 2.0 and home.tunnel_at(p):
			continue
		if p.y > g - 0.5:
			# while the ground is changed for a new trench the men on it drop a little, and would then
			# be held in by the edge of the next tile
			if p.y < g - 0.12 and any and not home.cellar_at(p) and _on_open_ground(p):
				s.global_position = Vector3(p.x, g + 0.03, p.z)
				if "velocity" in s:
					s.velocity = Vector3(s.velocity.x, 0.0, s.velocity.z)
				unstuck += 1
			continue
		if p.y > g - 2.0 and home.cellar_at(p):
			continue
		var f := g + drop(p.x, p.z)
		if p.y < f - 0.35:
			s.global_position = Vector3(p.x, f + 0.03, p.z)
			if "velocity" in s:
				s.velocity = Vector3(s.velocity.x, 0.0, s.velocity.z)
			saved += 1

# Call to Defilade lays its own script over the trenches: ours goes on top of a copy of it
func take_trench(n) -> bool:
	var p := "res://scripts/world/trench.gd"
	var ctd = home._ctd()
	var key: String = p + ("+" if ctd != null else "")
	if not _kept.has(key):
		var body := _wraps(load(p), T_AT, T_Y, T_IN, T_RAW)
		var g := GDScript.new()
		var made = null
		if ctd != null:
			var f: String = str(ctd.api.mod_dir).path_join("features/air_strikes/ordnance_trench.gd") if "api" in ctd and ctd.api != null else ""
			if f != "" and FileAccess.file_exists(f):
				var ind := ""
				for l in body.split("\n"):
					ind += ("\t" + l if l != "" else "") + "\n"
				g.source_code = FileAccess.get_file_as_string(f).replace("\r\n", "\n") + "\n\nclass Hills extends Trench:\n" + ind
				if g.reload() == OK:
					made = g.get_script_constant_map().get("Hills")
					note["with ctd"] = made != null
				else:
					home._api.save_json("last_source.json", {"src": g.source_code})
		if made == null:
			g = GDScript.new()
			g.source_code = 'extends "%s"\n\n' % p + body
			if g.reload() != OK:
				home._api.save_json("last_source.json", {"src": g.source_code})
				return false
			made = g
		_kept[key] = made
		_kept[key + " owner"] = g
	if not home._swap(n, _kept[key]):
		return false
	n.hills = self
	tn = n
	if _minds.is_empty() and not take_minds():
		home._api.log_error("the men would not be told of the hills")
	return true

# ------------------------------------------------------------------ what a man believes of where he is

# A man holds his bay, and stays in it, because he knows that he is down in a trench; and he knows
# it by standing half a metre under height nought. Here he is told it from the hill he stands on.
const MIND := """extends %s:
	static var hills = null
	var _ht_twin: CoverPoint = null

	func in_trench() -> bool:
		if hills == null:
			return super.in_trench()
		return body != null and is_instance_valid(body) and hills.man_down(body.global_position)

	# orders into a trench come at height nought: a man sent there would never find he had arrived
	func take_order(at: Vector3, slot: CoverPoint = null, radius: float = 11.0, direct: bool = false, kind: int = -1) -> void:
		super.take_order(at if hills == null else hills.lift(at), slot, radius, direct, kind)

	func _is_dug(p: CoverPoint) -> bool:
		return super._is_dug(p) if hills == null or p == null else hills.down(p.position)

	func _trench_swing(p: CoverPoint) -> bool:
		return super._trench_swing(p) if hills == null or p == null else super._trench_swing(_ht_flat(p))

	func _ditch_fight(at: Vector3) -> bool:
		return super._ditch_fight(at) if hills == null else super._ditch_fight(hills.flat(at))

	func _on_deck(p: Vector3) -> bool:
		if hills == null:
			return super._on_deck(p)
		hills.go_in()
		var r := super._on_deck(hills.flat(p))
		hills.go_out()
		return r

	# upstairs, to the game, is two metres over nought, and the stairs begin at half a metre: on a
	# hill every man indoors would think himself upstairs already, and never climb
	func _aloft() -> bool:
		if not super._aloft():
			return false
		return hills == null or body == null or not is_instance_valid(body) or hills.over(body.global_position) > 1.6

	func _on_stairs() -> bool:
		if not super._on_stairs():
			return false
		return hills == null or body == null or not is_instance_valid(body) or hills.over(body.global_position) > 0.6

	# the same bay as it would be in flat land; each man keeps his own, for they think on many threads
	func _ht_flat(p: CoverPoint) -> CoverPoint:
		if _ht_twin == null:
			_ht_twin = CoverPoint.new()
		for k in hills.cp_keys(p):
			_ht_twin.set(k, p.get(k))
		_ht_twin.position = hills.flat(p.position)
		return _ht_twin
"""

var _minds := {}        # the script a man thinks by -> ours, laid over it
var _minds_ctd := []
var raised := 0
var _cp_keys: PackedStringArray = []

func cp_keys(p) -> PackedStringArray:
	return _cp_keys

func lift(v: Vector3) -> Vector3:
	if not v.is_finite() or _is_way(v) or deep(v.y):
		return v
	var g := gy(v.x, v.z)
	return Vector3(v.x, v.y + g, v.z) if v.y < g - 3.0 else v

# how far a man stands over the hill beneath him
func over(at: Vector3) -> float:
	if home == null or absf(at.x) > _half or absf(at.z) > _half:
		return at.y
	return at.y - gy(at.x, at.z)

func man_down(at: Vector3) -> bool:
	var d := at.y - gy(at.x, at.z)
	if d >= -0.5 or d < -2.6 or tn == null or not is_instance_valid(tn):
		return false
	go_in()
	var r: bool = tn.contains_point(Vector3(at.x, d, at.z))
	go_out()
	return r

func take_minds() -> bool:
	var p := "res://scripts/ai/soldier_brain.gd"
	if _cp_keys.is_empty():
		var cp = load("res://scripts/ai/cover_point.gd")
		if cp is Script:
			for q in cp.get_script_property_list():
				if (int(q["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and not (str(q["name"]) in ["reserved_by", "_held_id", "position"]):
					_cp_keys.append(q["name"])
	var ctd = home._ctd()
	var inf = ctd.get("infantry") if ctd != null else null
	var names := []
	var src := ""
	if inf != null and is_instance_valid(inf):
		if inf.has_method("_ensure_parts"):
			inf._ensure_parts()
		var f: String = str(ctd.api.mod_dir).path_join("features/infantry/infantry_brains.gd") if "api" in ctd and ctd.api != null else ""
		if f != "" and FileAccess.file_exists(f) and inf.get("PerfSoldierBrain") != null and inf.get("ScoutAwareBrain") != null:
			src = FileAccess.get_file_as_string(f).replace("\r\n", "\n")
			names = ["PerfSoldierBrain", "ScoutAwareBrain"]
	if names.is_empty():
		src = "extends RefCounted\n"
		names = ["SoldierBrain"]
	for nm in names:
		src += "\n\nclass Hills%s " % nm + MIND % nm
	var key := "minds " + str(names)
	if not _kept.has(key):
		var g := GDScript.new()
		g.source_code = src
		if g.reload() != OK:
			home._api.save_json("last_source.json", {"src": src})
			return false
		_kept[key] = g
	var made: Dictionary = _kept[key].get_script_constant_map()
	_minds.clear()
	_minds_ctd.clear()
	for nm in names:
		var ours = made["Hills" + nm]
		ours.hills = self
		if nm == "SoldierBrain":
			_minds[load(p)] = ours
		else:
			# Call to Defilade gives every man his mind from these two: let it hand out ours
			_minds[inf.get(nm)] = ours
			_minds_ctd.append([inf, nm, inf.get(nm), ours])
			inf.set(nm, ours)
	note["minds"] = names
	return true

func _mind(s) -> void:
	var b = s.get("brain")
	if b == null or not is_instance_valid(b):
		return
	var ours = _minds.get(b.get_script())
	if ours != null and home._swap(b, ours):
		note["minds given"] = int(note.get("minds given", 0)) + 1
	_lift_all(b, ["objective", "order_at"])
	var q = b.squad
	if q != null and is_instance_valid(q):
		_lift_all(q, ["objective", "cmd_at", "_there_at"])

func _lift_all(o, names: Array) -> void:
	for k in names:
		var v = o.get(k)
		if v is Vector3:
			var w := lift(v)
			if w != v:
				o.set(k, w)
				raised += 1

func _minds_back() -> void:
	for m in _minds.values():
		m.hills = null
	for r in _minds_ctd:
		if is_instance_valid(r[0]) and r[0].get(r[1]) == r[3]:
			r[0].set(r[1], r[2])
	_minds.clear()
	_minds_ctd.clear()

# ------------------------------------------------------------------ bending what is built

func tick(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or runs == null or not is_instance_valid(runs) or tn == null or not is_instance_valid(tn):
		return
	_t = 0.1
	_look_n += 1
	bend()

func bend() -> void:
	var want := {}
	for k in runs._deck_tiles:
		want[k] = true
	var moved := want.size() != _open.size()
	for k in want:
		if not _open.has(k):
			moved = true
	if moved:
		var changed := {}
		for k in want:
			if not _open.has(k):
				changed[k] = true
		for k in _open:
			if not want.has(k):
				changed[k] = true
		_open = want
		_reopen(changed)
	any = not _open.is_empty() or not tn.cells.is_empty()
	for c in runs.get_children():
		if c is Node3D:
			_look(c, 0)
	for c in tn.get_children():
		if c is Node3D:
			_look(c, 0)
	_bend_slots()

func _look(n: Node3D, depth: int) -> void:
	var at := n.position
	if absf(at.x) + absf(at.z) > 0.05 and not (n is CollisionShape3D):
		# a thing set down whole, a bunker or a nest: lift it by its foot
		var g := gy(n.global_position.x, n.global_position.z)
		if n.global_position.y < g - 3.0:
			n.global_position.y += g
		return
	var id := n.get_instance_id()
	if n is MultiMeshInstance3D:
		var mm: MultiMesh = n.multimesh
		if mm != null and mm.instance_count > 0 and mm.transform_format == MultiMesh.TRANSFORM_3D:
			if _on_surface(n):
				if _seen.get(id) != mm.instance_count:
					_seen[id] = mm.instance_count
					n.custom_aabb = AABB(Vector3(-_half, -5, -_half), Vector3(_half * 2.0, 90, _half * 2.0))
			elif _ask_now(n, id, mm):
				_shift(n, mm)
	elif n is MeshInstance3D and n.mesh != null and n.mesh.get_surface_count() > 0:
		var mid: int = n.mesh.get_instance_id()
		if _seen.get(id) != mid:
			if _on_surface(n):
				_seen[id] = mid
				var bb: AABB = n.mesh.get_aabb()
				n.custom_aabb = _tall(bb)
			elif str(n.name).begins_with("Deck_"):
				n.mesh = _lay(n.mesh)
				n.custom_aabb = AABB()
				n.material_overlay = home._over
				_seen[id] = n.mesh.get_instance_id()
			else:
				n.mesh = _raise_mesh(n.mesh)
				n.custom_aabb = AABB()
				_seen[id] = n.mesh.get_instance_id()
	elif n is CollisionShape3D and n.shape != null:
		var sid: int = n.shape.get_instance_id()
		if _seen.get(id) != sid:
			if n.shape is ConcavePolygonShape3D:
				var s := ConcavePolygonShape3D.new()
				s.backface_collision = n.shape.backface_collision
				s.set_faces(_bend_faces(n.shape.get_faces()))
				n.shape = s
			else:
				var g := gy(n.global_position.x, n.global_position.z)
				if n.global_position.y < g - 3.0:
					n.global_position.y += g
			_seen[id] = n.shape.get_instance_id()
	if depth < 4:
		for c in n.get_children():
			if c is Node3D:
				_look(c, depth + 1)

func _on_surface(n) -> bool:
	var m = n.material_override
	if m == null and n is MeshInstance3D:
		m = n.get_active_material(0)
	if m == null and n is MultiMeshInstance3D and n.multimesh.mesh != null and n.multimesh.mesh.get_surface_count() > 0:
		m = n.multimesh.mesh.surface_get_material(0)
	return m is ShaderMaterial and m.shader == _surf and _surf_code != ""

func _tall(bb: AABB) -> AABB:
	var lo := 1e9
	var hi := -1e9
	for i in range(5):
		for j in range(5):
			var h := gy(bb.position.x + bb.size.x * i / 4.0, bb.position.z + bb.size.z * j / 4.0)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return AABB(Vector3(bb.position.x, bb.position.y + lo - 2.0, bb.position.z), Vector3(bb.size.x, bb.size.y + hi - lo + 4.0, bb.size.z))

# Asking where a copy stands makes the game wait for the graphics card. So only what has changed is
# asked, for half a second after it did, and of the rest one every few looks.
var _asked := {}
var _look_n := 0
func _ask_now(n, id: int, mm: MultiMesh) -> bool:
	var a = _asked.get(id)
	if a == null or a[0] != mm.get_instance_id() or a[1] != mm.instance_count or a[2] != mm.visible_instance_count:
		_asked[id] = [mm.get_instance_id(), mm.instance_count, mm.visible_instance_count, 5]
		return true
	if a[3] > 0:
		a[3] -= 1
		return true
	return (_look_n + id / 16) % 64 == 0

func _shift(n, mm: MultiMesh) -> void:
	var a := mm.get_instance_transform(0).origin
	var b := mm.get_instance_transform(mm.instance_count - 1).origin
	if a.y > gy(a.x, a.z) - 3.0 and b.y > gy(b.x, b.z) - 3.0:
		return
	for i in range(mm.instance_count):
		var t := mm.get_instance_transform(i)
		var g := gy(t.origin.x, t.origin.z)
		if t.origin.y < g - 3.0:
			t.origin.y += g
			mm.set_instance_transform(i, t)
	if n.custom_aabb.has_volume():
		n.custom_aabb = _tall(n.custom_aabb)
	if mm.custom_aabb.has_volume():
		mm.custom_aabb = _tall(mm.custom_aabb)

func _raise_mesh(m: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for k in range(m.get_surface_count()):
		var arr := m.surface_get_arrays(k)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in range(v.size()):
			var g := gy(v[i].x, v[i].z)
			if v[i].y < g - 3.0:
				v[i].y += g
		arr[Mesh.ARRAY_VERTEX] = v
		if v.is_empty():
			continue
		var prim: int = m.surface_get_primitive_type(k) if m is ArrayMesh else int(RenderingServer.mesh_get_surface(m.get_rid(), k)["primitive"])
		var n0 := out.get_surface_count()
		out.add_surface_from_arrays(prim, arr, [], {}, m.surface_get_format(k) & (0xFFF << 13) if m is ArrayMesh else 0)
		if out.get_surface_count() > n0:
			out.surface_set_material(n0, m.surface_get_material(k))
	return out

# ------------------------------------------------------------------ cutting along our ground's own folds

static func _half_plane(p: PackedVector2Array, nx: float, nz: float, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := p.size()
	for i in range(n):
		var a := p[i]
		var b := p[(i + 1) % n]
		var da := a.x * nx + a.y * nz - d
		var db := b.x * nx + b.y * nz - d
		if da <= 0.0:
			out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0):
			out.append(a.lerp(b, da / (da - db)))
	return out

static func _box(p: PackedVector2Array, x0: float, z0: float, x1: float, z1: float) -> PackedVector2Array:
	p = _half_plane(p, 1, 0, x1)
	if p.size() > 2:
		p = _half_plane(p, -1, 0, -x0)
	if p.size() > 2:
		p = _half_plane(p, 0, 1, z1)
	if p.size() > 2:
		p = _half_plane(p, 0, -1, -z0)
	return p

# a flat triangle laid over the hills: cut wherever the ground folds, so that it lies flush
func _drape(a: Vector2, b: Vector2, c: Vector2, out: PackedVector3Array, dy := 0.0) -> void:
	var tri := PackedVector2Array([a, b, c])
	var lo := a.min(b).min(c)
	var hi := a.max(b).max(c)
	var i0 := floori((lo.x + _ext) / _step)
	var i1 := ceili((hi.x + _ext) / _step)
	var j0 := floori((lo.y + _ext) / _step)
	var j1 := ceili((hi.y + _ext) / _step)
	for j in range(j0, j1):
		var z0 := j * _step - _ext
		var row := tri
		if j1 - j0 > 1:
			row = _half_plane(_half_plane(tri, 0, 1, z0 + _step), 0, -1, -z0)
			if row.size() < 3:
				continue
		for i in range(i0, i1):
			var x0 := i * _step - _ext
			var cell := row
			if i1 - i0 > 1:
				cell = _half_plane(_half_plane(row, 1, 0, x0 + _step), -1, 0, -x0)
				if cell.size() < 3:
					continue
			var f := x0 + z0 + _step
			for half in [_half_plane(cell, 1, 1, f), _half_plane(cell, -1, -1, -f)]:
				for k in range(1, half.size() - 1):
					if absf((half[k] - half[0]).cross(half[k + 1] - half[0])) < 1e-5:
						continue
					for q in [half[0], half[k], half[k + 1]]:
						out.append(Vector3(q.x, gy(q.x, q.y) + dy, q.y))

func _bend_faces(f: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in range(0, f.size(), 3):
		# level pieces, the ground and the channel's floor alike, are laid flush with the hill
		if absf(f[i].y - f[i + 1].y) < 0.002 and absf(f[i].y - f[i + 2].y) < 0.002:
			_drape(Vector2(f[i].x, f[i].z), Vector2(f[i + 1].x, f[i + 1].z), Vector2(f[i + 2].x, f[i + 2].z), out, f[i].y)
		else:
			for k in range(3):
				var v := f[i + k]
				out.append(Vector3(v.x, v.y + gy(v.x, v.z), v.z))
	return out

func _slope(x: float, z: float) -> Vector3:
	return Vector3(gy(x - _step, z) - gy(x + _step, z), 2.0 * _step, gy(x, z - _step) - gy(x, z + _step)).normalized()

func _sheet(v: PackedVector3Array) -> ArrayMesh:
	var nm := PackedVector3Array()
	var uv := PackedVector2Array()
	nm.resize(v.size())
	uv.resize(v.size())
	for i in range(v.size()):
		nm[i] = _slope(v[i].x, v[i].z)
		uv[i] = Vector2(v[i].x, v[i].z)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nm
	arr[Mesh.ARRAY_TEX_UV] = uv
	var m := ArrayMesh.new()
	if not v.is_empty():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _lay(m: Mesh) -> ArrayMesh:
	var f := m.get_faces()
	var out := _sheet(_bend_faces(f))
	if out.get_surface_count() > 0:
		out.surface_set_material(0, m.surface_get_material(0))
	return out

# our ground's tiles, told of when they are laid
func top(k: int, mi: MeshInstance3D, cs: CollisionShape3D, ti: int, tj: int, w: int, hgt: int) -> void:
	_tops[k] = {"mi": mi, "cs": cs, "mesh": mi.mesh, "shape": cs.shape, "r": Rect2(-_ext + ti * _step, -_ext + tj * _step, (w - 1) * _step, (hgt - 1) * _step)}

func _tile_rect(k: Vector2i) -> Rect2:
	return Rect2(k.x * TILE - _half, k.y * TILE - _half, TILE, TILE)

func _reopen(changed: Dictionary) -> void:
	for id in _tops:
		var t: Dictionary = _tops[id]
		var r: Rect2 = t["r"]
		var hit := false
		for k in changed:
			if r.intersects(_tile_rect(k)):
				hit = true
				break
		if not hit:
			continue
		var out := PackedVector3Array()
		var cut := false
		for k in _open:
			if r.intersects(_tile_rect(k)):
				cut = true
		if not cut:
			t["mi"].visible = true
			t["mi"].mesh = t["mesh"]
			t["cs"].shape = t["shape"]
			continue
		var nx := roundi(r.size.x / _step)
		var nz := roundi(r.size.y / _step)
		for j in range(nz):
			for i in range(nx):
				var x0 := r.position.x + i * _step
				var z0 := r.position.y + j * _step
				var x1 := x0 + _step
				var z1 := z0 + _step
				var k0 := Vector2i(floori((x0 + _half) / TILE), floori((z0 + _half) / TILE))
				var k1 := Vector2i(floori((x1 - 0.001 + _half) / TILE), floori((z1 - 0.001 + _half) / TILE))
				var full := true
				var none := true
				for b in range(k0.y, k1.y + 1):
					for a in range(k0.x, k1.x + 1):
						if _open.has(Vector2i(a, b)):
							none = false
						else:
							full = false
				if full:
					continue
				var A := Vector2(x0, z0)
				var B := Vector2(x1, z0)
				var C := Vector2(x0, z1)
				var D := Vector2(x1, z1)
				if none:
					for q in [A, B, C, B, D, C]:
						out.append(Vector3(q.x, gy(q.x, q.y), q.y))
					continue
				for tri in [[A, B, C], [B, D, C]]:
					for b in range(k0.y, k1.y + 1):
						for a in range(k0.x, k1.x + 1):
							if _open.has(Vector2i(a, b)):
								continue
							var tr := _tile_rect(Vector2i(a, b))
							var p := _box(PackedVector2Array(tri), tr.position.x, tr.position.y, tr.end.x, tr.end.y)
							for k in range(1, p.size() - 1):
								if absf((p[k] - p[0]).cross(p[k + 1] - p[0])) < 1e-5:
									continue
								for q in [p[0], p[k], p[k + 1]]:
									out.append(Vector3(q.x, gy(q.x, q.y), q.y))
		t["mi"].visible = not out.is_empty()
		if not out.is_empty():
			t["mi"].mesh = _sheet(out)
		if out.is_empty():
			t["cs"].shape = null
		else:
			var s := ConcavePolygonShape3D.new()
			s.set_faces(out)
			t["cs"].shape = s

# places to stand and lean along the parapet
func _bend_slots() -> void:
	var a: Array = tn.slots
	if a.is_empty():
		return
	for s in [a[0], a[a.size() - 1]]:
		if s.position.y < gy(s.position.x, s.position.z) - 3.0:
			for q in a:
				var g := gy(q.position.x, q.position.z)
				if q.position.y >= g - 3.0:
					continue
				for k in ["position", "brace_at", "mount_at", "mass_crown", "mass_lip", "mass_edge", "anchor", "access"]:
					var v: Vector3 = q.get(k)
					if v.is_finite() and v != Vector3.ZERO and v.y < g - 3.0:
						q.set(k, Vector3(v.x, v.y + g, v.z))
			return
