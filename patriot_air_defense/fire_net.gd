extends RefCounted
# Who may shoot at what. No game classes in here, so it can be tested on its own.
# A radar sees a circle. Radars can be wired to each other. A battery linked to one radar
# also gets every radar that hangs on it through the wires. When a radar is lost, its wires
# go with it, so whatever lay behind it stays cut off until someone links it again.
# Every contact goes to the closest linked battery that has a round and is free.

var radars := {}       # id -> {pos, r, on}
var wires := {}        # radar id -> {radar id: true}, always both ways
var _nets := {}        # battery id -> radars it reaches; emptied on every change
# Command trucks. A stationary battery can only be linked to one of these; the truck is linked
# to radars and hands their picture (and their chains) on to every battery linked to it.
var posts := {}        # id -> {pos, links: {radar id: true}}
var batteries := {}    # id -> {pos, rounds, free, on, near, reach, links: {radar id: true}}

func add_radar(id: int, pos: Vector3, r: float) -> void:
	radars[id] = {"pos": pos, "r": r, "on": true}
	wires[id] = {}
	_nets.clear()

func add_battery(id: int, pos: Vector3, near: float, reach: float, rounds: int) -> void:
	batteries[id] = {"pos": pos, "near": near, "reach": reach, "rounds": rounds, "free": true, "on": true, "links": {}, "gun": false, "fixed": false}
	_nets.clear()

func add_post(id: int, pos: Vector3) -> void:
	posts[id] = {"pos": pos, "links": {}}
	_nets.clear()

func is_fixed(id: int) -> bool:
	return batteries.has(id) and batteries[id].fixed

# The battery or command truck behind this id: the things that hold links.
func _holder(id: int) -> Dictionary:
	return batteries[id] if batteries.has(id) else posts.get(id, {})

func can_link(id: int, to: int) -> bool:
	if batteries.has(id):
		return posts.has(to) or (radars.has(to) and not batteries[id].fixed)
	return posts.has(id) and radars.has(to)

# A C-RAM gun: linked like a battery, but it picks its own targets.
func add_gun(id: int, pos: Vector3) -> void:
	add_battery(id, pos, 0.0, 0.0, 0)
	batteries[id].gun = true

func is_gun(id: int) -> bool:
	return batteries.has(id) and batteries[id].gun

func drop(id: int) -> void:
	radars.erase(id)
	wires.erase(id)
	for w in wires.values():
		w.erase(id)
	_nets.clear()
	batteries.erase(id)
	posts.erase(id)
	for p in posts.values():
		p.links.erase(id)
	for b in batteries.values():
		b.links.erase(id)

func linked(id: int, to: int) -> bool:
	return _holder(id).get("links", {}).has(to)

# Links every one of these to a radar or command truck; if all of them had it already, parts them.
func link_all(ids: Array, to: int) -> bool:
	ids = ids.filter(func(i): return can_link(i, to))
	if ids.is_empty():
		return false
	var on := not ids.all(func(i): return _holder(i).links.has(to))
	for i in ids:
		if on:
			_holder(i).links[to] = true
		else:
			_holder(i).links.erase(to)
	_nets.clear()
	return on

func toggle(bat: int, radar: int) -> bool:
	return link_all([bat], radar)

# Wires two radars together, or parts them. Returns true when wired.
func wire(a: int, b: int) -> bool:
	if a == b or not radars.has(a) or not radars.has(b):
		return false
	var on: bool = not wires[a].has(b)
	if on:
		wires[a][b] = true
		wires[b][a] = true
	else:
		wires[a].erase(b)
		wires[b].erase(a)
	_nets.clear()
	return on

# Takes every link off this battery or radar.
func unlink(id: int) -> void:
	if not _holder(id).is_empty():
		_holder(id).links.clear()
	if wires.has(id):
		for n in wires[id]:
			wires[n].erase(id)
		wires[id].clear()
	if wires.has(id) or posts.has(id):
		for h in batteries.values() + posts.values():
			h.links.erase(id)
	_nets.clear()

func has_links(id: int) -> bool:
	if not _holder(id).get("links", {}).is_empty() or not wires.get(id, {}).is_empty():
		return true
	return (batteries.values() + posts.values()).any(func(h): return h.links.has(id))

func set_on(id: int, on: bool) -> void:
	if radars[id].on != on:
		radars[id].on = on
		_nets.clear()

# Every working radar on the same wires as these, themselves included.
func chain(from: Array) -> Dictionary:
	var out := {}
	var todo := from.filter(func(r): return radars.has(r) and radars[r].on)
	while not todo.is_empty():
		var r: int = todo.pop_back()
		if out.has(r):
			continue
		out[r] = true
		for n in wires[r]:
			if not out.has(n) and radars[n].on:
				todo.append(n)
	return out

# The radars this battery gets its picture from, through one link or a whole chain.
func network(id: int) -> Dictionary:
	if _holder(id).is_empty():
		return {}
	if not _nets.has(id):
		var from: Array = []
		for l in _holder(id).links:
			if radars.has(l):
				from.append(l)
			elif posts.has(l):
				from.append_array(posts[l].links.keys())
		_nets[id] = chain(from)
	return _nets[id]

# Radars that any battery reaches.
func served() -> Dictionary:
	var out := {}
	for b in batteries.keys() + posts.keys():
		out.merge(network(b))
	return out

static func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# Ids of the working radars that have this point in their circle.
func seen_by(at: Vector3) -> Array:
	var out := []
	for id in radars:
		var r: Dictionary = radars[id]
		if r.on and flat(r.pos, at) <= r.r:
			out.append(id)
	return out

func may_engage(bat: int, at: Vector3, seers: Array, keep := 0) -> bool:
	var b: Dictionary = batteries.get(bat, {})
	if b.is_empty() or not b.on or b.rounds <= keep:
		return false
	var d: float = b.pos.distance_to(at)
	if d < b.near or d > b.reach:
		return false
	var net := network(bat)
	return seers.any(func(id): return net.has(id))

# The closest loaded battery for a contact at this point, or -1.
# keep: missiles it must still have left over for better targets.
func choose(at: Vector3, taken := {}, keep := 0) -> int:
	var seers := seen_by(at)
	var best := -1
	var best_d := INF
	if seers.is_empty():
		return best
	for id in batteries:
		if batteries[id].gun or not batteries[id].free or taken.has(id) or not may_engage(id, at, seers, keep):
			continue
		var d := flat(batteries[id].pos, at)
		if d < best_d:
			best_d = d
			best = id
	return best

# contacts: [{id, pos, want}] most urgent first; want = missiles still due.
# Returns [[battery id, contact id], ...], at most one contact per battery.
func assign(contacts: Array) -> Array:
	var out := []
	var taken := {}
	for c in contacts:
		for i in int(c.want):
			var b := choose(c.pos, taken, int(c.get("keep", 0)))
			if b < 0:
				break
			taken[b] = true
			out.append([b, c.id])
	return out
