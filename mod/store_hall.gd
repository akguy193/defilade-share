extends "res://scripts/world/ind_hall.gd"
# A real building made in Blender, standing in the game as one of its own halls: the game opens it
# up when men are inside, sends it its blasts and keeps its rooms. The pieces, what holds them up
# and their boxes come from the manifest beside the model.

const SPLIT := 40.0       # drawn in squares of this many metres, so a hit redraws only its own
const FAR_IN := 260.0     # metres of ground the screen is tall when the plain model takes over
const FAR_OUT := 240.0
const SILL_TOP := 1.05     # the wall under a window: what the game's men need to crouch behind
const TOUGHNESS := {"WALL": 2.3, "PIER": 2.3, "COLUMN": 2.0, "SILL": 1.5, "HEAD": 1.2, "DOORWAY": 1.2, "GATE": 0.9, "ROOF": 0.75, "CANOPY": 0.75, "PARTITION": 0.6, "SIGN": 0.5, "FENCE": 0.5, "FIXTURE": 0.8, "PROP": 0.4}

var code := ""
var base_y := 0.0
var notes := {}
var _kind: Array = []       # the manifest's role of each piece
var _parts: Array = []      # per piece: {"whole": [lo, hi], "broken": [lo, hi]}, each {material: arrays}
var _cell: Array = []
var _cells := {}            # square -> [low, high, piece numbers]
var _floor: Array = []
var _stale := {}
var _rects: Array = []      # what the walls enclose, for "is he inside"
var _holes: Array = []      # windows: [box, what is under them]
var _far_mi: MeshInstance3D = null
var _is_far := false
var _hurt := false
var wings: Array = []       # rooms by number, a list for each house the game is to see
var houses: Array = []
var _drawn: Array = []
var _mats := {}
var turn := 0               # quarter turns to the left, seen from above
var lib := {}               # models read before, for those that stand in several places

func _read(path: String, mats: Dictionary) -> Dictionary:
	var d := GLTFDocument.new()
	var s := GLTFState.new()
	if d.append_from_file(path, s) != OK:
		return {}
	var root: Node = d.generate_scene(s)
	var out := {}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var by := {}
		for k in range(mi.mesh.get_surface_count()):
			var m = mi.mesh.surface_get_material(k)
			var key := str(m.resource_name)
			if not mats.has(key):
				mats[key] = _dress(m)
			var a: Array = mi.mesh.surface_get_arrays(k)
			var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var t = a[Mesh.ARRAY_TEX_UV]
			var v2 := PackedVector3Array()
			var n2 := PackedVector3Array()
			var t2 := PackedVector2Array()
			v2.resize(ix.size())
			n2.resize(ix.size())
			t2.resize(ix.size())
			for i in range(ix.size()):
				v2[i] = v[ix[i]]
				n2[i] = n[ix[i]]
				if t != null:
					t2[i] = t[ix[i]]
			if by.has(key):
				by[key][0].append_array(v2)
				by[key][1].append_array(n2)
				by[key][2].append_array(t2)
			else:
				by[key] = [v2, n2, t2]
		out[str(mi.name)] = by
	root.free()
	return out

# the loader gives textures no smaller copies, which shimmer from above
func _dress(m: Material) -> Material:
	if m is BaseMaterial3D:
		var tx = m.albedo_texture
		if tx != null:
			var im: Image = tx.get_image()
			if im != null:
				if im.is_compressed():
					im.decompress()
				im.generate_mipmaps()
				m.albedo_texture = ImageTexture.create_from_image(im)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		# the game's sun is strong, and white walls would glare
		var c: Color = m.albedo_color
		var lum := c.get_luminance()
		if tx != null:
			m.albedo_color = Color(c.r * 0.75, c.g * 0.75, c.b * 0.75, c.a)
		elif lum > 0.5:
			m.albedo_color = Color(c.r * 0.5 / lum, c.g * 0.5 / lum, c.b * 0.5 / lum, c.a)
		if m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			m.cull_mode = BaseMaterial3D.CULL_BACK
	return m

func _mesh_of(list: Array) -> ArrayMesh:
	var by := {}
	for part in list:
		for key in part:
			if not by.has(key):
				by[key] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
			for q in range(3):
				by[key][q].append_array(part[key][q])
	var out := ArrayMesh.new()
	for key in by:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = by[key][0]
		a[Mesh.ARRAY_NORMAL] = by[key][1]
		a[Mesh.ARRAY_TEX_UV] = by[key][2]
		var i := out.get_surface_count()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(i, _mats[key])
	return out

func _aabb_of(b: Dictionary) -> AABB:
	var lo: Array = b["min"]
	var hi: Array = b["max"]
	var y0 := maxf(0.0, float(lo[2]))
	return AABB(origin + Vector3(float(lo[0]), y0, -float(hi[1])), Vector3(float(hi[0]) - float(lo[0]), float(hi[2]) - y0, float(hi[1]) - float(lo[1])))

func _face_of(s: String) -> Vector3:
	return {"-X": Vector3.LEFT, "+X": Vector3.RIGHT, "-Y": Vector3.BACK, "+Y": Vector3.FORWARD}.get(s, Vector3.FORWARD)

# which way is out: the side of a wall that is not in any of the rooms
func _out_of(c: Vector3, sz: Vector3) -> Vector3:
	var d := Vector3.BACK if sz.x >= sz.z else Vector3.RIGHT
	var p := c + d * 1.2
	for r in _rects:
		if r.has_point(Vector2(p.x, p.z)):
			return -d
	return d

# a copy of the model for this place: its own, since windowsills are changed in it
func _turned(all: Dictionary) -> Dictionary:
	var t := Transform3D(Basis(Vector3.UP, turn * PI * 0.5).orthonormalized(), Vector3.ZERO)
	var out := {}
	for nm in all:
		var by := {}
		for key in all[nm]:
			var a: Array = all[nm][key]
			by[key] = [t * (a[0] as PackedVector3Array), t * (a[1] as PackedVector3Array), a[2]]
		out[nm] = by
	return out

func _turn_boxes(man: Dictionary) -> void:
	for _i in range(turn):
		for e in man["pieces"]:
			for b in e["boxes"]:
				var lo: Array = b["min"]
				var hi: Array = b["max"]
				b["min"] = [-float(hi[1]), lo[0], lo[2]]
				b["max"] = [-float(lo[1]), hi[0], hi[2]]
		for d in man["doorways"]:
			var c: Array = d["centre"]
			d["centre"] = [-float(c[1]), c[0]]
			d["faces"] = {"+X": "+Y", "+Y": "-X", "-X": "-Y", "-Y": "+X"}[d["faces"]]

# everything stands at height nought here, as the game's own does, and is lifted after
func stand(arena_v: Node, at: Vector2, code_v: String, dir: String, rects: Array, also: Array, style_v: int) -> String:
	var t0 := Time.get_ticks_msec()
	arena = arena_v
	code = code_v
	style = style_v
	origin = Vector3(at.x, 0.0, at.y)
	if not lib.has(code):
		var ms := {}
		lib[code] = [FileAccess.get_file_as_string(dir + "/" + code + "_manifest.json"), _read(dir + "/" + code + ".glb", ms), ms]
	var man = JSON.parse_string(lib[code][0])
	_mats = lib[code][2]
	if not (man is Dictionary) or lib[code][1].is_empty():
		return "the model could not be read"
	var got := _turned(lib[code][1])
	_turn_boxes(man)
	for r in rects:
		_rects.append(Rect2(at.x + float(r[0]), at.y + float(r[1]), float(r[2]), float(r[3])))
	rect = _rects[0]
	for r in _rects:
		rect = rect.merge(r)
	var rooms := rect
	for r in also:      # a blast is only passed on if it falls near this
		rect = rect.merge(Rect2(at.x + float(r[0]), at.y + float(r[1]), float(r[2]), float(r[3])))
	long_x = rect.size.x >= rect.size.y
	len_u = maxf(rect.size.x, rect.size.y)
	wid_v = minf(rect.size.x, rect.size.y)
	eave = 0.0
	_rng = RandomNumberGenerator.new()
	_rng.seed = 7
	arena_v.add_child(self)
	var by_id := {}
	_roof_body = StaticBody3D.new()
	_roof_body.name = "HallRoof"
	_roof_body.collision_layer = 8
	_roof_body.collision_mask = 0
	add_child(_roof_body)
	glass = _panes_new()
	var held: Array = []
	for e in man["pieces"]:
		var role_n: String = e["role"]
		var pr := {}
		for st in ["whole", "broken"]:
			pr[st] = [[], []]
			for nm in e["nodes"].get(st, []):
				if not got.has(nm):
					return "a part is missing: " + str(nm)
				pr[st][1 if str(nm).ends_with("hi") else 0].append(got[nm])
		if role_n == "FLOOR":
			_floor.append_array(pr["whole"][0])
			continue
		if role_n == "GLASS":      # no panes, as in the game's own houses: the window is an open hole
			_holes.append([_aabb_of(e["boxes"][0]), e["held_by"]])
			continue
		if role_n == "SILL":
			_lift_sill(pr["whole"], float(e["boxes"][0]["max"][2]))
			e["boxes"][0]["max"][2] = maxf(SILL_TOP, float(e["boxes"][0]["max"][2]))
		var p = Piece.new()
		p.id = pieces.size() + 1
		p.role = {"SILL": Role.PIER, "WALL": Role.PIER, "PIER": Role.PIER, "COLUMN": Role.PIER, "HEAD": Role.HEAD, "DOORWAY": Role.HEAD, "SIGN": Role.HEAD, "GATE": Role.LEAF, "ROOF": Role.ROOF, "CANOPY": Role.ROOF}.get(role_n, Role.PROP)
		p.wall = {Role.ROOF: -1, Role.PROP: -2}.get(p.role, 0)
		p.panel = -1
		p.nave = -1
		p.bay = -1
		p.hp = 1.0
		p.alive = true
		p.tough = TOUGHNESS.get(role_n, 1.0)
		var bb := _bounds(pr["whole"])
		if role_n != "ROOF" and role_n != "CANOPY" and role_n != "SIGN" and e["boxes"].size() > 0:
			bb = _aabb_of(e["boxes"][0])
			for b in e["boxes"]:
				bb = bb.merge(_aabb_of(b))
		p.aabb = bb
		p.y0 = bb.position.y
		p.y1 = bb.end.y
		var ids := PackedInt32Array()
		for b in e["boxes"]:
			var bx := _aabb_of(b)
			if role_n == "FENCE":      # men see and shoot through it, but cannot get over
				bx.size.y = minf(bx.size.y, 1.5)
			ids.append(_store_box(bx, role_n))
		p.boxes = ids
		if p.role == Role.ROOF:
			var cs := CollisionShape3D.new()
			var pts := PackedVector3Array()
			for q in pr["whole"]:
				for part in q:
					for key in part:
						pts.append_array(part[key][0])
			var hull := ConvexPolygonShape3D.new()
			hull.points = pts
			cs.shape = hull
			cs.position = origin
			_roof_body.add_child(cs)
			p.shape = cs
		if p.y1 > eave and p.role == Role.PIER:
			eave = p.y1
		pieces.append(p)
		_kind.append(role_n)
		_parts.append(pr)
		_drawn.append(1)
		held.append(e["held_by"])
		by_id[e["id"]] = p.id
		var c := bb.get_center() - origin
		var key2 := Vector2i(floori(c.x / SPLIT + 0.5), floori(c.z / SPLIT + 0.5))
		_cell.append(key2)
		if not _cells.has(key2):
			_cells[key2] = [null, null, []]
		_cells[key2][2].append(p.id - 1)
	for i in range(pieces.size()):
		var hb := PackedInt32Array()
		for k in held[i]:
			if by_id.has(k):
				hb.append(by_id[k])
		pieces[i].held_by = hb
	for w in _holes:
		w[1] = w[1].map(func(k): return by_id.get(k, 0))
	box_count = 0
	for p in pieces:
		box_count += p.boxes.size()
		rect = rect.merge(Rect2(p.aabb.position.x, p.aabb.position.z, p.aabb.size.x, p.aabb.size.z))
	var fl := _child(_mesh_of(_floor), "Floor")
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in _cells:
		_cells[k][0] = _child(null, "Low")
		_cells[k][1] = _child(null, "High")
	_low = _cells.values()[0][0]
	_high = _cells.values()[0][1]
	_far_mi = _child(_mesh_of(_outside()), "Far")
	_far_mi.visible = false
	for k in _cells:
		_paint_cell(k)
	_house(man, rooms)
	notes["ms"] = Time.get_ticks_msec() - t0
	notes["pieces"] = pieces.size()
	notes["boxes"] = box_count
	return ""

# what shows from high up: the same walls, roofs and signs without anything inside
func _outside() -> Array:
	var out: Array = []
	for i in range(pieces.size()):
		if _kind[i] in ["FIXTURE", "PARTITION", "FENCE"] or (_kind[i] == "COLUMN" and contains(pieces[i].aabb.get_center())):
			continue
		out.append_array(_parts[i]["whole"][0])
		out.append_array(_parts[i]["whole"][1])
	return out

# shop windows reach lower than the game's, and men behind them were shot over the wall
func _lift_sill(two: Array, top: float) -> void:
	var up := SILL_TOP - top
	if up <= 0.0:
		return
	for q in two:
		for part in q:
			for key in part:
				var v: PackedVector3Array = part[key][0]
				for i in range(v.size()):
					if v[i].y > top * 0.5:
						v[i].y += up
				part[key][0] = v

func _child(m, nm: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = m
	mi.position = origin
	add_child(mi)
	return mi

func _bounds(two: Array) -> AABB:
	var bb := AABB()
	var first := true
	for q in two:
		for part in q:
			for key in part:
				for v in part[key][0]:
					if first:
						bb = AABB(v, Vector3.ZERO)
						first = false
					else:
						bb = bb.expand(v)
	bb.position += origin
	return bb

func _store_box(bx: AABB, role_n: String) -> int:
	var low: bool = bx.position.y < 0.3
	var o := {"high": low and bx.size.y > 1.7, "walk": low, "slots": low and not (role_n in ["GATE", "FENCE"]) and bx.size.y > 0.6, "dress": false, "lift": false, "mud": false, "fixed": true, "body": true}
	if low and role_n in ["WALL", "PIER", "SILL", "GATE"]:
		var n := _out_of(bx.get_center(), bx.size)
		o["dry"] = -n
		if role_n == "SILL":
			o["window"] = -n
	return int(arena.call("add_box", Vector3(bx.get_center().x, bx.position.y, bx.get_center().z), bx.size, null, o))

# the game asks a hall for its panes; ours has none

func _panes_new():
	var g = load("res://scripts/world/ind_glass.gd").new()
	g.name = "HallGlass"
	g.hall = self
	g.collision_layer = 16
	g.collision_mask = 0
	add_child(g)
	return g

# ------------------------------------------------------------------ rooms, doors, windows

func _house(man: Dictionary, whole: Rect2) -> void:
	var k: Dictionary = load("res://scripts/world/building.gd").get_script_constant_map()
	var rooms: Array = []
	for r in _rects:
		var m = k["Room"].new()
		m.rect = r.grow(-0.4)
		m.centre = Vector3(r.get_center().x, 0.0, r.get_center().y)
		rooms.append(m)
	# Men sent into a building make for its middle. That of a big L is out in its car park, so such
	# a one is given to the game as two houses with one roof.
	if wings.is_empty():
		wings = [range(_rects.size())]
	var of := {}
	for w in wings:
		var b = k["Building"].new()
		b.hall = self
		b.rect = whole if wings.size() == 1 else _rects[int(w[0])]
		for q in w:
			b.rect = b.rect.merge(_rects[int(q)])
			b.wings.append(_rects[int(q)])
			b.wing_h.append(eave)
			if _rects.size() == 1 or _rects[int(q)].get_area() > 60.0:
				b.rooms.append(rooms[int(q)])
			of[rooms[int(q)]] = b
		b.centre = Vector3(b.rect.get_center().x, 0.0, b.rect.get_center().y)
		b.wall_col = Color(0.78, 0.75, 0.68)
		houses.append(b)
	for d in man["doorways"]:
		var o = k["Opening"].new()
		var c: Array = d["centre"]
		o.pos = origin + Vector3(float(c[0]), 0.0, -float(c[1]))
		o.normal = _face_of(d["faces"])
		o.exterior = true
		o.is_door = true
		o.sill_id = -1
		o.head_id = -1
		o.wall_h = eave
		var half := float(d["width"]) * 0.5 + 0.3
		var across := Vector3(absf(o.normal.z), 0.0, absf(o.normal.x)) * half
		var a: Vector3 = o.pos - across - o.normal.abs() * 2.6
		var e: Vector3 = o.pos + across + o.normal.abs() * 2.6
		doorways.append(Rect2(a.x, a.z, e.x - a.x, e.z - a.z))
		var m = _nearest(rooms, o.pos)
		of[m].doors.append(o)      # not among its openings, or men take post in a gateway with no cover
		m.doors.append(o)
	for w in _holes:
		var o = k["Opening"].new()
		var c2: Vector3 = w[0].get_center()
		o.pos = Vector3(c2.x, 0.0, c2.z)
		o.normal = _out_of(c2, w[0].size)
		o.exterior = true
		o.is_door = false
		o.sill_id = -1
		o.head_id = -1
		for h in w[1]:
			if h > 0 and pieces[h - 1].boxes.size() > 0:
				o.sill_id = pieces[h - 1].boxes[0]
		o.wall_h = eave
		var b = of[_nearest(rooms, o.pos)]
		b.windows.append(o)
		b.openings.append(o)
	building = houses[0]

# The game lays grass and dirt along the foot of every house it knows while it builds, over our
# paving too. So it hears of this one only when it is done.
func join() -> void:
	for b in houses:
		arena.buildings.append(b)
	arena.halls.append(self)

func _nearest(rooms: Array, p: Vector3):
	var best = rooms[0]
	var bd := 1e9
	for r in rooms:
		var q := Vector2(p.x, p.z)
		var d := q.distance_to(q.clamp(r.rect.position, r.rect.end))
		if d < bd:
			bd = d
			best = r
	return best

# up onto its ground, once the game has lifted the boxes
func settle_at(y: float) -> void:
	base_y = y
	for n in get_children():
		if n is MeshInstance3D:
			n.position.y = y + 0.03
		elif n is StaticBody3D:
			n.position.y = y
	for p in pieces:
		p.aabb.position.y += y
		p.y0 += y
		p.y1 += y
	origin.y = y
	for b in houses:
		b.lift_by(y)      # its rooms, doors and windows

# ------------------------------------------------------------------ drawing

# whole, broken, or gone: the torn edges of a roof hang on only while something still stands under them
const GONE := 2
func _state(p) -> int:
	if p.alive:
		return 1
	if _kind[p.id - 1] in ["ROOF", "CANOPY"] and not p.held_by.is_empty():
		for h in p.held_by:
			if pieces[h - 1].alive:
				return 0
		return GONE
	return 0

func _draw() -> void:
	for i in range(pieces.size()):
		if _state(pieces[i]) != _drawn[i]:
			_drawn[i] = _state(pieces[i])
			_stale[_cell[i]] = true
			_hurt = true

# What bears nothing any more comes down, a round at a time, until a round brings nothing more down.
func _drop_unheld(gone: PackedInt32Array) -> void:
	var falling := _unborne()
	while not falling.is_empty():
		for i in falling:
			_kill_one(i + 1, gone)
		falling = _unborne()

# the standing pieces that have lost too much of what is under them: a lintel goes with either of its
# piers, a roof once no more than half is left
func _unborne() -> Array:
	return range(pieces.size()).filter(func(i):
		if not pieces[i].alive:
			return false
		var under := Array(pieces[i].held_by)
		var left := under.filter(func(h): return pieces[h - 1].alive).size()
		if left == under.size():
			return false
		return left <= under.size() * 0.5 or _kind[i] in ["HEAD", "DOORWAY"])

# the game's halls darken what is gone in their own shader; ours is drawn afresh
func take_blast(at: Vector3, radius: float, power: float) -> PackedInt32Array:
	var gone: PackedInt32Array = super(at, radius, power)
	_draw()
	return gone

func kill(ids: PackedInt32Array) -> PackedInt32Array:
	var gone: PackedInt32Array = super(ids)
	_draw()
	return gone

func break_glass(pid: int) -> bool:
	var did: bool = super(pid)
	_draw()
	return did

func _paint_cell(k) -> void:
	var lo: Array = []
	var hi: Array = []
	for i in _cells[k][2]:
		var p = pieces[i]
		var now := _state(p)
		if now == GONE:
			continue
		var whole := now == 1
		var st: Array = _parts[i]["whole" if whole else "broken"]
		lo.append_array(st[0])
		hi.append_array(st[1])
	_cells[k][0].mesh = _mesh_of(lo)
	_cells[k][1].mesh = _mesh_of(hi)

func _process(_dt: float) -> void:
	if _stale.is_empty():
		return
	var k = _stale.keys()[0]
	_stale.erase(k)
	_paint_cell(k)
	_show()

func look(zoom: float) -> void:
	var f := zoom > (FAR_OUT if _is_far else FAR_IN) and not _hurt and not open
	if f != _is_far:
		_is_far = f
		_show()

func _show() -> void:
	if _is_far and (_hurt or open):
		_is_far = false
	_far_mi.visible = _is_far
	for k in _cells:
		_cells[k][0].visible = not _is_far
		_cells[k][1].visible = not _is_far and not open

func set_open(on: bool) -> void:
	open = on
	_show()

func _apply_open() -> void:
	_show()

func contains(p: Vector3, pad: float = 0.0) -> bool:
	for r in _rects:
		if r.grow(pad).has_point(Vector2(p.x, p.z)):
			return true
	return false

func top_y() -> float:
	return base_y + eave

func roof_y(_u: float, _v: float) -> float:
	return base_y + eave
