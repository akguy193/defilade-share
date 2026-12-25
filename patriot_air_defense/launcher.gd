extends AirDefence
# A Patriot's launcher. The fire net gives it one contact at a time; it turns, locks and
# fires one of the game's radar missiles. Tubes refill on the spot, one at a time.

const PATRIOT := {
	"name": "PATRIOT", "guns": false, "rounds": 4, "salvo": 1, "salvo_gap": 1.5, "follow_up": 1.5,
	"lock": 0.6, "reach": 900.0, "search": 1200.0, "min_range": 36.0,
	"elev_min": 0.0, "elev_max": 1.3, "elev_rate": 1.6, "traverse": 2.6,
	"ready_elev": 0.733, "clear_elev": 0.35, "travel_elev": 0.1745,
	"reload_time": 34.0, "reload_crates": 0.0, "missile": SamMissile.Type.KUB,
	"radar_rate": 0.0, "radar_tracks": false, "heavy_launch": true,
	"tubes": ["Tube_01", "Tube_02", "Tube_03", "Tube_04"], "elevator": "Launcher",
	"launch_rock": Vector2(0.12, 0.08), "net_back_elev": 0.0785, "net_back_from": 0.0087,
	"rails": [], "rail_lead": 0.0, "rail_tail": 2.77, "stow_yaw": 0.0, "tube_len": 0.0,
}
const BAKED := deg_to_rad(42.0)      # the model's tubes are drawn already raised by this much
const LAY := 0.07

var ctl = null
var order = null                     # the contact the fire net gave us
var fill_t := 0.0
var fill_time := 12.0
var gap_t := 0.0

func give(contact) -> void:
	order = contact
	target = contact
	_lock_t = 0.0

func release() -> void:
	order = null
	target = null
	_lock_t = 0.0

func manned() -> bool:
	return not is_instance_valid(veh.crew) or veh.crew.can_shoot()

func ready_now() -> bool:
	return order == null and gap_t <= 0.0 and manned()

func _pick() -> void:
	pass

func _valid(a) -> bool:
	return is_instance_valid(a) and is_same(a, order)

func _in_search(a) -> bool:
	return _valid(a)

func _in_envelope(a) -> bool:
	return _valid(a) and rounds > 0

func tick(delta: float) -> void:
	if not is_instance_valid(veh) or veh.dead or not is_instance_valid(ctl):
		return
	gap_t = maxf(0.0, gap_t - delta)
	if order != null and (not is_instance_valid(order) or rounds <= 0 or not manned() or not ctl.still_on(self, order)):
		release()
	if rounds < int(spec.rounds):
		fill_t += delta
		if fill_t >= fill_time:
			fill_t = 0.0
			rounds += 1
	else:
		fill_t = 0.0
	if order == null:
		_lay(0.0, BAKED, delta * 0.35)
		return
	var from: Vector3 = _turret.global_position
	var to: Vector3 = ctl.contact_at(order) + ctl.contact_v(order) * clampf(from.distance_to(ctl.contact_at(order)) / 220.0, 0.0, 6.0)
	if order is ScudMissile or ctl.is_rocket(order):
		to = ctl.meet(order, from)
	if ctl.is_rocket(order) and not ctl.in_time(order, from, 0.0):
		release()      # it would be down before a missile got there
		return
	var d: Vector3 = veh.global_basis.inverse() * (to - from)
	var want := atan2(-d.x, -d.z)
	var up := clampf(atan2(d.y, Vector2(d.x, d.z).length()) + 0.14, 0.35, 1.3)
	if _lay(want, up, delta):
		_lock_t += delta
		if _lock_t >= (0.2 if ctl.is_rocket(order) else float(spec.lock)) and (not order is ScudMissile or ctl.to_dive(order) < ctl.flight(from.distance_to(order.dive_start())) - 0.3):
			_launch()

# Turns towards these angles; true once it is there.
func _lay(yaw: float, pitch: float, delta: float) -> bool:
	_yaw = rotate_toward(_yaw, yaw, float(spec.traverse) * delta)
	_pitch = move_toward(_pitch, pitch, float(spec.elev_rate) * delta)
	_turret.rotation.y = _yaw
	_elev.rotation.x = _pitch - BAKED
	return absf(angle_difference(_yaw, yaw)) < LAY and absf(_pitch - pitch) < LAY

func _launch() -> void:
	var tube: Marker3D = _tubes[(int(spec.rounds) - rounds) % _tubes.size()]
	var from: Vector3 = tube.global_position
	var dir: Vector3 = (veh.global_basis * (Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Vector3.FORWARD)).normalized()
	var m = ctl.new_missile()
	game.add_child(m)
	m.launch(game, veh, veh.team, SamMissile.Type.KUB, from, dir, order)
	m.tune(float(spec.reach))
	launch_fx(from, from - dir * 5.5, dir)
	rounds -= 1
	fired += 1
	gap_t = float(spec.salvo_gap)
	ctl.launched(self, m, order, from)
	release()
