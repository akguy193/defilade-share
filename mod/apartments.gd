extends RefCounted
# Real apartment buildings: the game's own multi-storey blocks, whose stairs, floors, rooms, damage
# and collapse all stay as they are, with the outer walls and roof drawn from a kit made in Blender.
# The kit's parts are the block's own wall pieces, so each is drawn whole or broken as its piece is.
# Each time the game draws a storey, its outer walls are left out and the kit's put in their place.

const STOREY := 2.8
const SECTION := 15.0
const DEEP := 12.0
const HALF_T := 0.16      # the game's walls stand astride the block's edge, the kit's inside it
const BAND := 0.17

var home = null
var note := {}
var _kits := {}
var _blocks: Array = []
var _look_t := 0.0

func begin(h) -> void:
	home = h

func end() -> void:
	_blocks.clear()
	_kits.clear()

# ------------------------------------------------------------------ the kit

func _kit(code: String) -> Dictionary:
	if _kits.has(code):
		return _kits[code]
	var dir: String = home._api.resolve_path("stores")
	var list = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + code + "_kit.json"))
	var mats := {}
	var g := GDScript.new()
	g.source_code = FileAccess.get_file_as_string(home._api.resolve_path("store_hall.gd"))
	if g.reload() != OK:
		return {}
	var reader = g.new()
	var got: Dictionary = reader._read(dir + "/" + code + ".glb", mats)
	reader.free()
	if got.is_empty() or not (list is Dictionary):
		return {}
	var slots := {}
	for p in list["parts"]:
		var at := [[p["id"], Vector3.ZERO]]
		for i in range((p.get("also_used_at", []) as Array).size()):
			var o: Array = p["also_used_offset"][i]
			at.append([p["also_used_at"][i], Vector3(o[0], o[2], -o[1])])
		for a in at:
			var side := str(a[0]).get_slice("_", 1)
			var s := {}
			for st in ["whole", "broken"]:
				s[st] = []
				for look in p[st]:
					var v := {"lo": [], "hi": [], "all": []}
					for nm in p[st][look]:
						v[str(nm).get_slice("__", str(nm).get_slice_count("__") - 1)].append(_fit(got[nm], a[1], side))
					s[st].append(v)
			slots[a[0]] = s
	_kits[code] = {"slots": slots, "mats": mats}
	return _kits[code]

# from the kit's 12.0 m deep walls to the game's 12.32
func _fit(part: Dictionary, off: Vector3, side: String) -> Dictionary:
	var out := {}
	for key in part:
		var v: PackedVector3Array = part[key][0].duplicate()
		for i in range(v.size()):
			var p := v[i] + off
			var d := -p.z
			if side == "F":
				d -= HALF_T
			elif side == "B":
				d += HALF_T
			elif side == "E0" or side == "E1":
				p.x += -HALF_T if side == "E0" else HALF_T
				if d < 0.33 and d > 0.31:
					d = HALF_T
				elif d > DEEP - 0.33 and d < DEEP - 0.31:
					d = DEEP - HALF_T
			p.z = -d
			v[i] = p
		out[key] = [v, part[key][1], part[key][2]]
	return out

# ------------------------------------------------------------------ the blocks

func take(b, code: String) -> bool:
	var k := _kit(code)
	if k.is_empty():
		home._api.log_error("the apartment kit %s could not be read" % code)
		return false
	var L = b.layout
	var u: Vector3 = L.u_dir()
	var v: Vector3 = L.v_dir()
	var e := {"b": b, "L": L, "kit": k, "n": (L.sections as Array).size(), "basis": Basis(u, Vector3.UP, -v), "zero": L.to_world(0.0, 0.0, 0.0), "made": {}, "src": {}, "cut": {}, "roof": false, "side": {}, "holes": 0}
	e["flip"] = (e["basis"] as Basis).determinant() < 0.0
	for i in range((L.walls as Array).size()):
		var w = L.walls[i]
		if int(w.side) >= 0:
			e["side"][i] = ["F", "B", "E0", "E1"][int(w.side)]
	_blocks.append(e)
	for s in range(e["n"]):
		for f in range(int(b.storeys) + 1):
			_see(e, s, f)
	return true

func tick(dt: float) -> void:
	_look_t -= dt
	var ask := _look_t <= 0.0
	if ask:
		_look_t = 0.3
	for e in _blocks:
		var b = e["b"]
		if not is_instance_valid(b):
			continue
		if ask:
			_see_roof(e)
		for s in range(e["n"]):
			for f in range(int(b.storeys) + 1):
				_see(e, s, f)

# men on the roof, or the player looking there: the pitched roof is lifted off the flat one
func _see_roof(e: Dictionary) -> void:
	var b = e["b"]
	var on: bool = int(b.focus) == int(b.storeys)
	if not on:
		var r: Rect2 = (e["L"].rect as Rect2).grow(0.6)
		var y: float = b.global_position.y + STOREY * float(b.storeys) - 0.6
		for m in home._api.get_soldiers():
			if is_instance_valid(m) and m.global_position.y > y and r.has_point(Vector2(m.global_position.x, m.global_position.z)):
				on = true
				break
	if on != e["roof"]:
		e["roof"] = on
		for s in range(e["n"]):
			_dress(e, s, int(b.storeys))
	if (b.roof_holes as Array).size() != e["holes"]:
		e["holes"] = (b.roof_holes as Array).size()
		for s in range(e["n"]):
			_dress(e, s, int(b.storeys))

func _see(e: Dictionary, s: int, f: int) -> void:
	var b = e["b"]
	var i: int = b.chunk_index(s, f)
	var mi = b._mesh[i] if i < (b._mesh as Array).size() else null
	if mi == null or not is_instance_valid(mi):
		return
	if mi.mesh != e["made"].get(i):      # the game has drawn it afresh
		e["src"][i] = mi.mesh
		_dress(e, s, f)
	# the game wears its cut-off look over the whole mesh; ours is cut by leaving out what is above
	if mi.material_override != null:
		e["cut"][i] = mi.material_override
		mi.material_override = null
		_dress(e, s, f)
	elif e["cut"].has(i) and (int(b.focus) != f or not (b.walls_down or b.ruin_cut)):
		e["cut"].erase(i)
		mi.set_surface_override_material(0, null)
		_dress(e, s, f)

func _dress(e: Dictionary, s: int, f: int) -> void:
	var b = e["b"]
	var i: int = b.chunk_index(s, f)
	var mi = b._mesh[i]
	if mi == null or not is_instance_valid(mi):
		return
	var src = e["src"].get(i)
	if src == null:
		return
	var top: bool = f == int(b.storeys)
	if not (src is ArrayMesh) or src.get_surface_count() == 0 or int(b.cell[i]) == 0 or (top and e["roof"]):
		mi.mesh = src
		e["made"][i] = src
		return
	var cut: bool = e["cut"].has(i)
	var by := {}
	if top:
		_roof(e, s, by)
	else:
		_walls(e, s, f, cut, by)
	var out := ArrayMesh.new()
	var arr: Array = src.surface_get_arrays(0)
	arr[Mesh.ARRAY_INDEX] = _inside(e, arr, s, top)
	if arr[Mesh.ARRAY_INDEX].is_empty():
		arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 0, 0])      # its place must be kept
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, src.surface_get_material(0))
	for key in by:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = by[key][0]
		a[Mesh.ARRAY_NORMAL] = by[key][1]
		a[Mesh.ARRAY_TEX_UV] = by[key][2]
		var q := out.get_surface_count()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(q, e["kit"]["mats"][key])
	mi.mesh = out
	e["made"][i] = out
	if cut:
		mi.set_surface_override_material(0, e["cut"][i])

# the game's own triangles less its outer walls, balconies and, under our roof, all that stands on its flat one
func _inside(e: Dictionary, arr: Array, s: int, top: bool) -> PackedInt32Array:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var to: Transform3D = Transform3D(e["basis"], e["zero"]).affine_inverse()
	var p: PackedVector3Array = to * v
	var zone := PackedByteArray()
	zone.resize(p.size())
	var far_u: float = SECTION * float(e["n"]) - BAND
	var high: float = STOREY * float(e["b"].storeys) + 0.12
	for i in range(p.size()):
		var z := 0
		if -p[i].z <= BAND:
			z = 1
		elif -p[i].z >= DEEP - BAND:
			z = 2
		if p[i].x <= BAND:
			z |= 4
		elif p[i].x >= far_u:
			z |= 8
		if top and p[i].y > high:
			z |= 16
		if -p[i].z < -BAND - 0.02 or -p[i].z > DEEP + BAND + 0.02:
			z |= 32
		zone[i] = z
	var out := PackedInt32Array()
	for t in range(0, ix.size(), 3):
		var a := zone[ix[t]]
		var b := zone[ix[t + 1]]
		var c := zone[ix[t + 2]]
		if (a & b & c) != 0 or ((a | b | c) & 48) != 0:
			continue
		out.append(ix[t])
		out.append(ix[t + 1])
		out.append(ix[t + 2])
	return out

# ------------------------------------------------------------------ putting the parts in

func _put(e: Dictionary, by: Dictionary, slot: String, alive: bool, s: int, up: float, cut: bool, salt: int, to: int = 0) -> void:
	var k = e["kit"]["slots"].get(slot)
	if k == null:
		note["no part"] = slot
		return
	var looks: Array = k["whole" if alive else "broken"]
	if looks.is_empty():
		return
	var v: Dictionary = looks[(salt * 7 + s * 3) % looks.size()]
	var x := Transform3D(e["basis"], e["zero"] + (e["basis"] as Basis) * Vector3(float(s) * SECTION, up, 0.0))
	var nx := Transform3D(e["basis"], Vector3.ZERO)
	for h in ["lo", "all", "hi"]:
		if cut and h == "hi":
			continue
		for part in v[h]:
			for key in part:
				if key == "MAT_GLASS":
					continue
				if not by.has(key):
					by[key] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
				var pv: PackedVector3Array = part[key][0]
				if to != 0:      # the end of the run: out to the corner
					pv = pv.duplicate()
					for i in range(pv.size()):
						if to < 0 and pv[i].x < 0.01:
							pv[i].x -= HALF_T
						elif to > 0 and pv[i].x > SECTION - 0.01:
							pv[i].x += HALF_T
				pv = x * pv
				var pn: PackedVector3Array = nx * (part[key][1] as PackedVector3Array)
				var pt: PackedVector2Array = part[key][2]
				if e["flip"]:
					pv = pv.duplicate()
					pn = pn.duplicate()
					pt = pt.duplicate()
					for i in range(0, pv.size(), 3):
						var a := pv[i]
						pv[i] = pv[i + 1]
						pv[i + 1] = a
						a = pn[i]
						pn[i] = pn[i + 1]
						pn[i + 1] = a
						var u := pt[i]
						pt[i] = pt[i + 1]
						pt[i + 1] = u
				by[key][0].append_array(pv)
				by[key][1].append_array(pn)
				by[key][2].append_array(pt)

func _name(e: Dictionary, f: int, side: String, part: String) -> String:
	for st in (["G", "X", "M"] if f == 0 else ["M", "X", "G"]):
		var n := "%s_%s_%s" % [st, side, part]
		if e["kit"]["slots"].has(n):
			return n
	return "%s_%s_%s" % ["G" if f == 0 else "M", side, part]

func _walls(e: Dictionary, s: int, f: int, cut: bool, by: Dictionary) -> void:
	var b = e["b"]
	var up := STOREY * float(f)
	var sills := {}
	var entry := false
	var piers := {}
	for p in b.chunk_pieces(s, f):
		var side = e["side"].get(int(p.wall))
		if side == null:
			continue
		var gable: bool = side == "E0" or side == "E1"
		var to := 0
		var part := ""
		match int(p.role):
			0:
				var n: int = 0
				if gable:
					n = 0 if p.t0 < 3.0 else 1
				else:
					n = clampi(int(round((p.t0 + p.t1) * 0.5 / 3.0)), 0, 5)
					if s == 0 and n == 0:
						to = -1
					elif s == e["n"] - 1 and n == 5:
						to = 1
				part = ("GPIER%d" if gable else "PIER%d") % n
				if piers.has(side + part):      # one of the game's own halves of it
					continue
				piers[side + part] = true
			1:
				part = "GSILL" if gable else "SILL%d" % int(p.hole)
				sills["%s%d" % [side, int(p.hole)]] = true
			2:
				part = "GHEAD" if gable else "HEAD%d" % int(p.hole)
				if f == 0 and side == "F" and int(p.hole) == 3:
					entry = p.alive
			_:
				note["odd piece"] = int(p.role)
				continue
		_put(e, by, _name(e, f, side, part), p.alive, s, up, cut, int(p.id), to)
	if f == 0 and not cut:
		_put(e, by, "G_F_ENTRY", entry, s, up, cut, s)
	if f > 0:
		for q in [[1, 0], [3, 1]]:
			if not sills.has("B%d" % q[0]) and b.balcony_dealt(s, f, q[1]):
				_balcony(e, by, "M_B_BALCONY", b.balcony_alive(s, f, q[1]), s, up, cut, 6.0 * float(q[1]))

func _balcony(e: Dictionary, by: Dictionary, slot: String, alive: bool, s: int, up: float, cut: bool, along: float) -> void:
	var z: Vector3 = e["zero"]
	e["zero"] = z + (e["basis"] as Basis) * Vector3(along, 0.0, 0.0)
	_put(e, by, slot, alive, s, up, cut, s + int(along))
	e["zero"] = z

func _roof(e: Dictionary, s: int, by: Dictionary) -> void:
	var b = e["b"]
	var up := STOREY * float(b.storeys)
	for i in range(5):
		for h in [["F", 0.0], ["B", 6.0]]:
			var r := Rect2(SECTION * float(s) + 3.0 * float(i), h[1], 3.0, 6.0)
			var ok := true
			for q in b.roof_holes:
				var c: Vector2 = q[1]
				if c.distance_to(c.clamp(r.position, r.end)) < float(q[2]) * 0.6:
					ok = false
			_put(e, by, "T_R_ROOF%d%s" % [i, h[0]], ok, s, up, false, i)
	if s == 0:
		_put(e, by, "T_E0_ROOFEND", true, s, up, false, 0)
	if s == e["n"] - 1:
		_put(e, by, "T_E1_ROOFEND", true, s, up, false, 0)
