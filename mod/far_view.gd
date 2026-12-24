extends RefCounted
# The view from high up. Seen from there a house is a few dozen pixels tall, so the outlying houses
# are drawn as simplified copies in a few batches, and the heavy things in the game's own far
# batches are swapped for simplified ones. Close up nothing changes.

const FAR_IN := 175.0      # metres of ground the screen is tall when the batches take over
const FAR_OUT := 160.0
const TOP_IN := 520.0      # and when they get simpler still
const TOP_OUT := 480.0
const ERR_FAR := 0.16      # how far a simplified face may stray, metres (about a pixel at that height)
const ERR_TOP := 0.6
const BIT_FAR := 0.25      # loose bits smaller than this are left out
const BIT_TOP := 0.7
const ERR_BATCH := 0.2     # the game's own batches, which it draws from about 300 up
const LOT_IN := 300.0      # the houses near the fighting, drawn a block at a time from here
const LOT_OUT := 280.0
const LOT_CELL := 150.0
const LOT_BIT := 0.45      # metres; a pixel or two from there
const LOT_CAST := 1.6      # and what is smaller than this throws no shadow
const LOTS_A_FRAME := 6
const SAME := 4            # copies in one block
const LOOKS_A_FRAME := 400
const HEAVY := 240         # triangles below which a mesh is left alone
const BUDGET_US := 4000

var home = null
var near: Node3D = null    # the outlying houses, one by one
var far: Node3D = null     # the same in batches
var note := {}
var _level := 0
var _sets: Array = []      # [MultiMesh, far mesh, top mesh]
var _thin := {}            # mesh and error -> [the mesh, its simplified twin]
var _queue: Array = []

func begin(h) -> void:
	home = h

func end() -> void:
	near = null
	far = null
	_level = 0
	_sets.clear()
	_queue.clear()
	_cells.clear()
	held.clear()
	_up = false

# ------------------------------------------------------------------ simplified twins

func tris(m: Mesh, s: int) -> int:
	if not (m is ArrayMesh) or m.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
		return 0
	var i: int = m.surface_get_array_index_len(s)
	return (i if i > 0 else m.surface_get_array_len(s)) / 3

func weight(m: Mesh) -> int:
	var n := 0
	for s in range(m.get_surface_count()):
		n += tris(m, s)
	return n

# the arrays of one surface with the corners that lie within a cell of each other made one; it takes
# scanned wrecks and heaps of small boxes alike, which the engine's own simplifier does not
func _cut(m: ArrayMesh, s: int, cell: float) -> Array:
	var arr := m.surface_get_arrays(s)
	if tris(m, s) < 24:
		return arr
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ix := PackedInt32Array()
	if arr[Mesh.ARRAY_INDEX] != null:
		ix = arr[Mesh.ARRAY_INDEX]
	if ix.is_empty():
		ix.resize(v.size())
		for i in range(v.size()):
			ix[i] = i
	var at := {}
	var id := PackedInt32Array()
	id.resize(v.size())
	var inv := 1.0 / cell
	for i in range(v.size()):
		var q := Vector3i((v[i] * inv).round())
		var k = at.get(q)
		if k == null:
			at[q] = i
			k = i
		id[i] = k
	var had := {}
	var out := PackedInt32Array()
	for t in range(0, ix.size() - 2, 3):
		var a := id[ix[t]]
		var b := id[ix[t + 1]]
		var c := id[ix[t + 2]]
		if a == b or b == c or a == c:
			continue
		var lo := mini(a, mini(b, c))
		var key := Vector3i(lo, b, c) if lo == a else (Vector3i(lo, c, a) if lo == b else Vector3i(lo, a, b))
		if had.has(key):
			continue
		had[key] = true
		out.append(a)
		out.append(b)
		out.append(c)
	if out.is_empty():
		return arr
	arr[Mesh.ARRAY_INDEX] = out
	# corners no longer used are dropped
	var st := SurfaceTool.new()
	st.create_from_arrays(arr, Mesh.PRIMITIVE_TRIANGLES)
	st.deindex()
	st.index()
	return st.commit_to_arrays()

func thin(m: Mesh, err: float) -> Mesh:
	if not (m is ArrayMesh) or m.get_blend_shape_count() > 0:
		return m
	var key := "%d:%d" % [m.get_instance_id(), roundi(log(maxf(err, 0.0001)) * 2.0)]
	if _thin.has(key):
		return _thin[key][1]
	var out := ArrayMesh.new()
	for s in range(m.get_surface_count()):
		if m.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES or (m.surface_get_format(s) & (Mesh.ARRAY_FORMAT_BONES | Mesh.ARRAY_FORMAT_CUSTOM0)) != 0:
			out = null
			break
		var before := out.get_surface_count()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _cut(m, s, err))
		if out.get_surface_count() == before:
			out = null
			break
		out.surface_set_material(before, m.surface_get_material(s))
	if out == null or weight(out) == 0:
		out = m
	_thin[key] = [m, out]
	return out

# ------------------------------------------------------------------ the outlying houses

# Nobody enters these houses and their roofs never open, so what no one can see from above is left
# out: each connected piece is kept if a line from it gets out to the sky. Twice, the second time
# without the smaller loose bits.
func _shells(m: ArrayMesh) -> Array:
	var tm := m.generate_triangle_mesh()
	var ways: Array = [Vector3.UP]
	for i in range(8):
		ways.append(Vector3(cos(i * TAU / 8.0 + 0.2) * 0.82, 0.57, sin(i * TAU / 8.0 + 0.2) * 0.82).normalized())
	var out := [ArrayMesh.new(), ArrayMesh.new()]
	for s in range(m.get_surface_count()):
		var arr := m.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix := PackedInt32Array()
		if arr[Mesh.ARRAY_INDEX] != null:
			ix = arr[Mesh.ARRAY_INDEX]
		if ix.is_empty():
			ix.resize(v.size())
			for i in range(v.size()):
				ix[i] = i
		# corners at one place are one corner
		var at := {}
		var id := PackedInt32Array()
		id.resize(v.size())
		for i in range(v.size()):
			var q := Vector3i((v[i] * 500.0).round())
			if not at.has(q):
				at[q] = i
			id[i] = at[q]
		var up := PackedInt32Array()
		up.resize(v.size())
		for i in range(v.size()):
			up[i] = i
		for t in range(0, ix.size() - 2, 3):
			var a := id[ix[t]]
			while up[a] != a:
				up[a] = up[up[a]]
				a = up[a]
			for k in [1, 2]:
				var b := id[ix[t + k]]
				while up[b] != b:
					up[b] = up[up[b]]
					b = up[b]
				up[b] = a
		var parts := {}
		for t in range(0, ix.size() - 2, 3):
			var a := id[ix[t]]
			while up[a] != a:
				a = up[a]
			if not parts.has(a):
				parts[a] = PackedInt32Array()
			parts[a].append(t)
		var keep := [PackedInt32Array(), PackedInt32Array()]
		for a in parts:
			var list: PackedInt32Array = parts[a]
			var bb := AABB(v[ix[list[0]]], Vector3.ZERO)
			for t in list:
				bb = bb.expand(v[ix[t]]).expand(v[ix[t + 1]]).expand(v[ix[t + 2]])
			var long := bb.get_longest_axis_size()
			if long < BIT_FAR:
				continue
			var seen := false
			for k in range(0, list.size(), maxi(1, list.size() / 10)):
				var t := list[k]
				var c := (v[ix[t]] + v[ix[t + 1]] + v[ix[t + 2]]) / 3.0
				for w in ways:
					if tm.intersect_ray(c + w * 0.03, w).is_empty():
						seen = true
						break
				if seen:
					break
			if not seen:
				continue
			for t in list:
				for k in range(3):
					keep[0].append(ix[t + k])
					if long >= BIT_TOP:
						keep[1].append(ix[t + k])
		for l in range(2):
			if keep[l].is_empty():
				continue
			arr[Mesh.ARRAY_INDEX] = keep[l]
			var st := SurfaceTool.new()
			st.create_from_arrays(arr, Mesh.PRIMITIVE_TRIANGLES)
			var n: int = out[l].get_surface_count()
			# only the corners still in use
			st.deindex()
			st.index()
			st.commit(out[l])
			if out[l].get_surface_count() > n:
				out[l].surface_set_material(n, m.surface_get_material(s))
	return out

# walls and roofs throw a shadow from up there; sills, crates and wrecks need not
func _part(m: ArrayMesh, big: bool) -> ArrayMesh:
	var out := ArrayMesh.new()
	var whole := m.get_aabb().size
	for s in range(m.get_surface_count()):
		var arr := m.surface_get_arrays(s)
		var bb := AABB()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if v.is_empty():
			continue
		bb.position = v[0]
		for p in v:
			bb = bb.expand(p)
		var wide := bb.size.x > whole.x * 0.6 and bb.size.z > whole.z * 0.6
		if wide != big:
			continue
		var k := out.get_surface_count()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(k, m.surface_get_material(s))
	return out

func houses(root: Node3D) -> void:
	near = root
	_sets.clear()
	far = Node3D.new()
	far.name = "HometownFarBatches"
	far.visible = false
	root.get_parent().add_child(far)
	var by := {}
	for c in root.get_children():
		if c is MeshInstance3D and c.mesh is ArrayMesh:
			if not by.has(c.mesh):
				by[c.mesh] = []
			by[c.mesh].append(c.transform)
	var t := [0, 0, 0]
	var surfaces := 0
	for m in by:
		home._breathe()
		var list: Array = by[m]
		var two := _shells(m)
		home._breathe()
		var low := thin(two[0], ERR_FAR) as ArrayMesh
		var top := thin(two[1], ERR_TOP) as ArrayMesh
		t[0] += weight(m) * list.size()
		t[1] += weight(low) * list.size()
		t[2] += weight(top) * list.size()
		for big in [true, false]:
			var a := _part(low, big)
			var b := _part(top, big)
			if a.get_surface_count() == 0:
				continue
			if b.get_surface_count() == 0:
				b = a
			surfaces += a.get_surface_count()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = a
			mm.instance_count = list.size()
			for i in range(list.size()):
				mm.set_instance_transform(i, list[i])
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if big else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.add_child(mi)
			_sets.append([mm, a, b])
	note["houses"] = "%d models, %d surfaces, triangles %dk close, %dk far, %dk from the top" % [by.size(), surfaces, t[0] / 1000, t[1] / 1000, t[2] / 1000]

func look(zoom: float) -> void:
	_look_lots(zoom)
	if far == null or not is_instance_valid(far) or not is_instance_valid(near):
		return
	var l := _level
	if l == 0 and zoom > FAR_IN:
		l = 1
	if l == 1 and zoom > TOP_IN:
		l = 2
	if l == 2 and zoom < TOP_OUT:
		l = 1
	if l == 1 and zoom < FAR_OUT:
		l = 0
	if l == _level:
		return
	_level = l
	near.visible = l == 0
	far.visible = l > 0
	if l > 0:
		for s in _sets:
			s[0].mesh = s[l]

# ------------------------------------------------------------------ the game's own far batches

func took(n: Node) -> void:
	_queue.append(n)

func _scale_of(x: Transform3D) -> float:
	return maxf(x.basis.x.length(), maxf(x.basis.y.length(), x.basis.z.length()))

func tick() -> void:
	if _queue.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < BUDGET_US:
		var n = _queue.pop_back()
		if not is_instance_valid(n) or not (n is MultiMeshInstance3D) or n.multimesh == null:
			continue
		var mm: MultiMesh = n.multimesh
		if mm.mesh == null or mm.instance_count == 0 or not (mm.mesh is ArrayMesh) or weight(mm.mesh) < HEAVY:
			continue
		var k := _scale_of(n.global_transform * mm.get_instance_transform(0))
		if k > 0.0001:
			mm.mesh = thin(mm.mesh, ERR_BATCH / k)

# made ready while the map loads, so that the first look from above does not wait for them
func ready_for(a: Node) -> void:
	var seen := {}
	var many := {}
	for i in range(a.get_child_count()):
		var c = a.get_child(i)
		for mi in ([c] if c is MeshInstance3D else (c.find_children("*", "MeshInstance3D", true, false) if c.get_class() == "Node3D" and c.get_child_count() < 6 else [])):
			if mi.mesh is ArrayMesh:
				many[mi.mesh] = int(many.get(mi.mesh, 0)) + 1
				if not seen.has(mi.mesh):
					seen[mi.mesh] = _scale_of(mi.global_transform)
	var n := 0
	var t0 := Time.get_ticks_msec()
	for m in seen:
		if int(many[m]) >= 3 and seen[m] > 0.0001 and weight(m) >= HEAVY and Time.get_ticks_msec() - t0 < 8000:
			home._breathe()
			thin(m, ERR_BATCH / seen[m])
			n += 1
	note["ready"] = "%d meshes in %d ms" % [n, Time.get_ticks_msec() - t0]

# ------------------------------------------------------------------ the houses near the fighting

# Each of these is a hundred separate things that can break. From high up a block of them is drawn as
# one sheet and the things themselves are kept from being drawn, only that: the game still has them.
# A block goes back to its own things for good once anything in it is hurt, and for as long as a roof
# in it stands open.
var _lots: Array = []      # [middle, floor height, footprint, storeys, nodes, first box, last box]
var _cells: Array = []
var held := {}             # what stands in a sheet, by instance id
var _up := false
var _open_t := 0.0
var _look_i := 0
var _kept_off := false
var _post := BoxMesh.new() # stands in for thin posts, a pixel wide from there

func lot(d: Dictionary, nodes: Array, b0: int, b1: int) -> void:
	var r: Array = d["rect"]
	_lots.append([Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), float(d["y"]), int(d["storeys"]), int(d["block"]), nodes, b0, b1])

func lots(a: Node) -> void:
	var t0 := Time.get_ticks_msec()
	var by := {}
	for l in _lots:
		var c: Vector2 = l[0].get_center()
		var k := Vector2i((c / LOT_CELL).floor())
		if not by.has(k):
			by[k] = []
		by[k].append(l)
	_lots = []
	# wrecks and crates standing about, in blocks of their own
	for i in range(a.get_child_count()):
		var c = a.get_child(i)
		if c.get_class() == "Node3D" and c.get_script() == null and c.visible and c.scene_file_path != "" and c.get_child_count() > 0:
			var q := Vector2(c.global_position.x, c.global_position.z)
			var k := Vector3i(floori(q.x / LOT_CELL), floori(q.y / LOT_CELL), 1)
			if not by.has(k):
				by[k] = []
			by[k].append([Rect2(q, Vector2.ZERO), 0.0, 0, 1, [c], 0, 0])
	_cells.clear()
	held.clear()
	var boxes: Array = a.get("boxes")
	var root := Node3D.new()
	root.name = "HometownSheets"
	a.add_child(root)
	var tr := 0
	var sf := 0
	for k in by:
		home._breathe()
		var cell := {"things": [], "boxes": [], "rects": [], "stand": [], "state": 0, "hurt": false, "open": false}
		var tools := {}
		var same := {}      # [mesh, cast, materials] -> places
		for l in by[k]:
			var rect: Rect2 = l[0]
			if k is Vector3i:
				cell["stand"].append([l[4][0], l[4][0].global_transform])
			else:
				cell["rects"].append(rect)
			var inner := rect.grow(-0.6)
			var under: float = l[1] + 3.3 * float(l[2]) - 0.3
			for i in range(l[5], mini(l[6], boxes.size())):
				if not boxes[i].get("dead", false):
					cell["boxes"].append([boxes[i], float(boxes[i].get("hp", 1.0))])
			for n in l[4]:
				if not is_instance_valid(n) or not (n is Node3D) or (n.get_script() != null and not str(n.name).begins_with("PanelBlock")):
					continue
				for mi in ([n] + n.find_children("*", "MeshInstance3D", true, false)):
					if not (mi is MeshInstance3D) or mi.mesh == null or held.has(mi.get_instance_id()):
						continue
					held[mi.get_instance_id()] = true
					cell["things"].append(mi)
					if not mi.is_visible_in_tree() or (mi.layers & 1) == 0 or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or mi.transparency > 0.0:
						continue
					var bb: AABB = mi.global_transform * mi.get_aabb()
					var long := bb.get_longest_axis_size()
					if long < LOT_BIT:
						continue
					if l[3] == 0 and bb.end.y < under and inner.encloses(Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z)):
						continue
					var m: Mesh = mi.mesh
					if m is ArrayMesh and weight(m) >= HEAVY and (k is Vector3i or str(m.resource_path) != ""):
						m = thin(m, ERR_BATCH / maxf(_scale_of(mi.global_transform), 0.001))
					var cast: bool = mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and long >= LOT_CAST
					var at: Transform3D = mi.global_transform
					if m is CylinderMesh or m is BoxMesh:
						var b: AABB = m.get_aabb()
						at = at * Transform3D(Basis.from_scale(b.size), b.get_center()) if m is CylinderMesh else at
						m = _post if m is CylinderMesh else m
					var key := [m, cast]
					for q in range(m.get_surface_count()):
						key.append(mi.get_active_material(q))
					if not same.has(key):
						same[key] = []
					same[key].append(at)
		cell["sheets"] = []
		# What comes up often is drawn as copies of one mesh; reading a mesh back to join it to the
		# rest takes a quarter of a millisecond each time.
		for key in same:
			var list: Array = same[key]
			var m: Mesh = key[0]
			if list.size() >= SAME and m.get_surface_count() == 1 and key[2] != null:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = m
				mm.instance_count = list.size()
				for i in range(list.size()):
					mm.set_instance_transform(i, list[i])
				var many := MultiMeshInstance3D.new()
				many.multimesh = mm
				many.material_override = key[2]
				many.visible = false
				many.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key[1] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(many)
				cell["sheets"].append(many)
				tr += (weight(m) if m is ArrayMesh else 12) * list.size()
				sf += 1
				continue
			for q in range(m.get_surface_count()):
				if key[2 + q] == null:
					continue
				var tk := [key[2 + q], key[1]]
				if not tools.has(tk):
					tools[tk] = SurfaceTool.new()
				for at in list:
					tools[tk].append_from(m, q, at)
		for cast in [true, false]:
			var out := ArrayMesh.new()
			for key in tools:
				if key[1] != cast:
					continue
				var n0 := out.get_surface_count()
				if n0 >= 250:
					break
				tools[key].commit(out)
				if out.get_surface_count() > n0:
					out.surface_set_material(n0, key[0])
			if out.get_surface_count() == 0:
				continue
			var mi := MeshInstance3D.new()
			mi.mesh = out
			mi.visible = false
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
			cell["sheets"].append(mi)
			tr += weight(out)
			sf += out.get_surface_count()
		_cells.append(cell)
	_kept_off = false
	note["lots"] = "%d blocks for %d things, %d surfaces, %dk triangles, made in %d ms" % [_cells.size(), held.size(), sf, tr / 1000, Time.get_ticks_msec() - t0]

func _show(cell: Dictionary, sheet: bool) -> void:
	if (cell["state"] == 1) == sheet:
		return
	cell["state"] = 1 if sheet else 0
	for m in cell["sheets"]:
		if is_instance_valid(m):
			m.visible = sheet
	for mi in cell["things"]:
		if is_instance_valid(mi) and mi.is_inside_tree():
			RenderingServer.instance_set_visible(mi.get_instance(), not sheet and mi.is_visible_in_tree())

func _look_lots(zoom: float) -> void:
	if _cells.is_empty():
		return
	if not _kept_off:
		_keep_off(home._arena)
	if _up and zoom < LOT_OUT:
		_up = false
	elif not _up and zoom > LOT_IN:
		_up = true
	var left := LOTS_A_FRAME
	if _up:
		_open_t -= 1
		if _open_t <= 0:
			_open_t = 12
			_see_open()
		for i in range(LOOKS_A_FRAME / 40):
			_look_i = (_look_i + 1) % _cells.size()
			_see_hurt(_cells[_look_i])
	for c in _cells:
		var want: bool = _up and not c["hurt"] and not c["open"]
		if want != (c["state"] == 1):
			if want:
				_see_hurt(c)
				if c["hurt"]:
					continue
			_show(c, want)
			left -= 1
			if left <= 0:
				break

func _see_hurt(c: Dictionary) -> void:
	if c["hurt"]:
		return
	for b in c["boxes"]:
		if b[0].get("dead", false) or float(b[0].get("hp", 1.0)) < b[1] - 0.001:
			_hurt(c)
			return
	for w in c["stand"]:
		if not is_instance_valid(w[0]) or not w[0].is_inside_tree() or not w[0].visible or not w[0].global_transform.is_equal_approx(w[1]):
			_hurt(c)
			return

# from here on the game's own batches may have what is left of it
func _hurt(c: Dictionary) -> void:
	c["hurt"] = true
	for mi in c["things"]:
		if is_instance_valid(mi):
			held.erase(mi.get_instance_id())

# the walls of upper storeys are not among the boxes watched
func hurt_at(p: Vector2) -> void:
	for c in _cells:
		if not c["hurt"]:
			for r in c["rects"]:
				if r.has_point(p):
					_hurt(c)
					break

func _see_open() -> void:
	var g = home._api.get_game()
	var rv = g.get("roof_view") if g != null else null
	if rv == null or not rv.has_method("open_now"):
		return
	var at: Array = []
	for b in rv.open_now():
		if b is Object and is_instance_valid(b) and b.get("centre") is Vector3:
			at.append(Vector2(b.centre.x, b.centre.z))
	for c in _cells:
		var o := false
		for p in at:
			for r in c["rects"]:
				if r.has_point(p):
					o = true
		c["open"] = o

# the game's own batches must not take what stands in a sheet, or it would be drawn twice
func _keep_off(a: Node) -> void:
	var fb = a.get("far_boxes") if is_instance_valid(a) else null
	if fb == null:
		return      # the game makes them some time after the map is built
	_kept_off = true
	var p := "res://scripts/world/far_boxes.gd"
	if not (fb is Object) or fb.get_script() == null or str(fb.get_script().resource_path) != p:
		note["batches"] = "not as expected"
		return
	var sc := GDScript.new()
	sc.source_code = 'extends "%s"\nvar ht_far = null\nfunc _consider(mi):\n\tif ht_far != null and ht_far.held.has(mi.get_instance_id()):\n\t\treturn\n\tsuper._consider(mi)\n' % p
	if sc.reload() != OK:
		note["batches"] = "refused"
		return
	fb.release()
	var mine = sc.new(a)
	mine.ht_far = self
	a.set("far_boxes", mine)
	note["batches"] = "ours" if a.get("far_boxes") == mine else "not taken"
