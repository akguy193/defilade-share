extends SamMissile
# The game's radar missile, faster and longer ranged, and able to meet a falling Scud.
var ctl = null
var scud_pk := 0.7
var note = null          # this shot's line in ctl.log_shots
var _was := Vector3.INF

func tune(reach: float) -> void:
	var s: Dictionary = (SPEC[Type.KUB] if _s.is_empty() else _s).duplicate()
	s.merge({"reach": reach * 1.3, "v_max": 210.0, "boost_a": 160.0, "sustain_a": 60.0, "sustain_t": 6.0, "drag": 0.0002,
		"g_lim": 95.0, "sigma": 0.6, "frag": 19.0, "lethal": 5.2, "damage": 1.32, "seduce": 0.0, "fov": 1.2,
		"life": maxf(11.0, reach / 170.0 + 6.0)}, true)
	_s = s

func _scud() -> bool:
	return is_instance_valid(target) and target is ScudMissile

# Things on a known path, met where they are going to be: Scuds and artillery rockets.
func _falling() -> bool:
	return _scud() or (is_instance_valid(ctl) and ctl.is_rocket(target))

func _aim_point(delta: float) -> Vector3:
	if _falling():
		return ctl.meet(target, _pos, maxf(_vel.length(), 120.0))
	return super._aim_point(delta)

func _aim_vel() -> Vector3:
	return Vector3.ZERO if _falling() else super._aim_vel()

func _fuse(from: Vector3, to: Vector3) -> bool:
	if not _falling():
		return super._fuse(from, to)
	if _scud() and (target.landed or target._blew or not target.in_dive()):
		return false
	# both are fast, so the nearest pass within the step decides
	var now: Vector3 = ctl.contact_at(target)
	var was := now if not _was.is_finite() else _was
	_was = now
	var gap := from - was
	var step := (to - now) - gap
	var t := clampf(-gap.dot(step) / maxf(step.length_squared(), 0.000001), 0.0, 1.0)
	if (gap + step * t).length() > float(_s.fuse):
		return false
	var at := from.lerp(to, t)
	if not _scud():
		_sweep(at)
	elif randf() <= scud_pk:
		target.shot_down(was.lerp(now, t))
	_detonate(at, End.HIT)
	return true

func _sweep(at: Vector3) -> void:
	var n := 0
	for r in CramPrey.all(_game, team):
		if ctl.is_rocket(r) and CramPrey.alive(r) and CramPrey.centre(r).distance_to(at) <= ctl.BURST_R:
			r.shot_down(CramPrey.centre(r))
			n += 1
	if note != null:
		note["rockets"] = n

func _detonate(at: Vector3, how: int, normal := Vector3.UP) -> void:
	if note != null:
		note["end"] = End.find_key(how)
		note["flew"] = snappedf(_t, 0.1)
	# the game's own blast passes attack drones by, so a hit on one is given to it here
	var drone = target if is_instance_valid(target) and target is ShahedDrone and not target.dead else null
	var had: float = drone.hp if drone != null else 0.0
	super._detonate(at, how, normal)
	if drone != null and is_instance_valid(drone) and how in [End.HIT, End.NEAR] and drone.hp >= had and not net_cosmetic:
		drone.take_warhead(200.0, at, shooter)

# The radar net guides it, so it does not hang on the launcher's own radar beam.
func _check_link(_delta: float, _c: Vector3) -> void:
	pass
