extends RefCounted
# Street lights, signals, signs and fences: for the eye only, nothing stops a man or a hull.
# Each kind is drawn a block of 90 m at a time, all in one material. The view is a flat projection,
# so what is shown, and how plainly, goes by how much ground the screen is tall, not by distance.
const CELL := 90.0
const SIMPLE_IN := 130.0
const SIMPLE_OUT := 118.0
const GONE := {"sign": 330.0, "sign_blade": 260.0, "light": 800.0, "signal": 620.0, "fence": 620.0, "wall": 800.0}
const PANEL := 2.4

var home = null
var root: Node3D = null
var note := ""
var _sets: Array = []      # [node, full, simple, gone at]
var _simple := false
var _last := -1.0

func _kind(v: String) -> String:
	for k in ["sign_blade", "signal", "sign", "light", "wall"]:
		if v.begins_with(k):
			return k
	return "fence"

func _meshes(path: String, mat: Material) -> Dictionary:
	var d := GLTFDocument.new()
	var s := GLTFState.new()
	if d.append_from_file(path, s) != OK:
		return {}
	var top: Node = d.generate_scene(s)
	if top == null:
		return {}
	var out := {}
	for mi in top.find_children("*", "MeshInstance3D", true, false):
		for k in range(mi.mesh.get_surface_count()):
			mi.mesh.surface_set_material(k, mat)
		out[str(mi.name)] = mi.mesh
	top.free()
	return out

func _material(path: String) -> Material:
	var im := Image.load_from_file(path)
	if im == null:
		return null
	im.fix_alpha_edges()
	im.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.resource_name = "street"
	m.albedo_texture = ImageTexture.create_from_image(im)
	m.albedo_color = Color(0.86, 0.86, 0.86)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.35      # mesh wire thins out in the smaller copies of the sheet
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.roughness = 0.75
	m.metallic_specular = 0.3
	return m

func place(e: Array, ts) -> Transform3D:
	var x := float(e[1])
	var z := float(e[2])
	var b := Basis(Vector3.UP, deg_to_rad(float(e[3])))
	if e.size() > 6:      # a fence panel, sheared from one post to the next
		var y0: float = ts.gy(x, z)
		var a := Vector3(float(e[5]) - x, ts.gy(float(e[5]), float(e[6])) - y0, float(e[6]) - z) / PANEL
		var flat := Vector3(a.x, 0.0, a.z).normalized()
		return Transform3D(Basis(a, Vector3.UP, flat.cross(Vector3.UP)), Vector3(x, y0 + float(e[4]), z))
	return Transform3D(b, Vector3(x, ts.gy(x, z) + float(e[4]), z))

# dir: where the kit is; ts: the ground; nothing is added to the match unless all of it can be read
func begin(home_v, arena: Node, dir: String, ts) -> bool:
	home = home_v
	for f in ["street_kit.glb", "street_sheet.png", "street.json"]:
		if not FileAccess.file_exists(dir + "/" + f):
			note = "no street furniture: %s is missing" % f
			return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(dir + "/street.json"))
	var mat := _material(dir + "/street_sheet.png")
	var kit := _meshes(dir + "/street_kit.glb", mat) if mat != null else {}
	if not (data is Dictionary) or not (data.get("items") is Array) or kit.is_empty():
		note = "no street furniture: the kit could not be read"
		return false
	var by := {}
	var unknown := {}
	for e in data["items"]:
		var v := str(e[0])
		if not kit.has(v):
			unknown[v] = true
			continue
		var at: Array = e.duplicate()
		if e.size() == 7 and v == "signal_head":
			at = [v, e[1], e[2], e[3], float(e[4]) + ts.gy(float(e[5]), float(e[6])) - ts.gy(float(e[1]), float(e[2]))]
		var key := "%s|%d|%d" % [v, floori(float(e[1]) / CELL), floori(float(e[2]) / CELL)]
		if not by.has(key):
			by[key] = []
		by[key].append(place(at, ts))
	root = Node3D.new()
	root.name = "HometownStreet"
	var n := 0
	for key in by:
		var v: String = key.get_slice("|", 0)
		var list: Array = by[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = kit[v]
		mm.instance_count = list.size()
		for i in range(list.size()):
			mm.set_instance_transform(i, list[i])
		n += list.size()
		var mi := MultiMeshInstance3D.new()
		mi.name = "Street_" + key.replace("|", "_")
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if _kind(v).begins_with("sign_") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
		_sets.append([mi, kit[v], kit.get(v + "_lod1", kit[v]), float(GONE[_kind(v)])])
	arena.add_child(root)
	note = "%d pieces of street furniture in %d batches" % [n, _sets.size()]
	if not unknown.is_empty():
		note += ", not in the kit: %s" % str(unknown.keys())
	return true

func look(zoom: float) -> void:
	if root == null or not is_instance_valid(root) or absf(zoom - _last) < 0.5:
		return
	_last = zoom
	var s := zoom > (SIMPLE_OUT if _simple else SIMPLE_IN)
	for e in _sets:
		e[0].visible = zoom < e[3]
		if s != _simple:
			e[0].multimesh.mesh = e[2] if s else e[1]
	_simple = s

func end() -> void:
	if root != null and is_instance_valid(root):
		root.queue_free()
	root = null
	_sets.clear()
