extends Cram
# The Phalanx of the game's forward base, on its own stand. It only fires at what its linked
# radars see, and only at rockets and shells that would land in the ground it covers.
const PREY := [CramPrey.What.ROCKET, CramPrey.What.MORTAR, CramPrey.What.SHELL, CramPrey.What.S8]
var ctl = null
var log := []                 # for testing: what it was sent after
var _guard := Vector3.INF     # while the game's own test runs: the spot being guarded

func stand_at(at: Vector3) -> void:
	_unregister()
	global_position = at
	foot = at
	# what the game's own attach() does for the gun of a forward base
	var out := Vector3(-0.707107, 0.0, -0.707107)
	_rest_yaw = atan2(-out.x, -out.z)
	_yaw = _rest_yaw
	if not is_instance_valid(_mount):
		_build_tower(out)
		_build_mount(out)
	_register()

func _hq() -> Vector3:
	return _guard if _guard.is_finite() else foot

func _ground_under(p: Vector3) -> float:
	return ctl.ground(p) if is_instance_valid(ctl) else foot.y

func loaded() -> bool:
	return not wrecked and rounds > 0 and _reload_t <= 0.0

func free_for(t) -> bool:
	return loaded() and (target == null or is_same(target, t))

# In reach, on a linked radar, and coming down on the ground this gun covers.
func covers(t) -> bool:
	if not CramPrey.alive(t) or not PREY.has(CramPrey.what(t)):
		return false
	var at := CramPrey.centre(t)
	if at.distance_to(foot) > REACH or not ctl.gun_sees(self, at):
		return false
	var land: Array = CramPrey.landing(t, foot.y)
	if land.size() < 2:
		return false
	var spot := Vector3(land[0], foot.y, land[1])
	if ctl.flat(spot, foot) > ctl.num("cram_cover"):
		return false
	_guard = spot
	var ok := super.engageable(t)
	_guard = Vector3.INF
	return ok

func engageable(t) -> bool:
	if not is_instance_valid(ctl) or not is_instance_valid(fob) or fob.hp <= 0.0:
		return false
	return covers(t) and ctl.gun_turn(self, t)

func on_kill(t, w: int, at: Vector3) -> void:
	log.append(CramPrey.WHAT_NAME[w])
	if log.size() > 500:
		log.pop_front()
	super.on_kill(t, w, at)
