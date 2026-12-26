extends Facility
# A radar tower: one of the game's own buildings, so it can be shot at, shelled and lost.
# It stands at once wherever it is put and needs no base or supply line.
var ctl = null
var spy := false              # the big flat panel on a trailer instead of the tower
var dish: Node3D = null

func _stake() -> void:
	pass

func _build_site() -> void:
	pass

func _build_structure() -> void:
	_structure = Node3D.new()
	_structure.name = "Structure"
	add_child(_structure)
	var art: Node3D = ctl.spy_model() if spy else ctl.scene(ctl.RADAR).instantiate()
	_structure.add_child(art)
	dish = art.find_child("Dish", true, false)

func _process(delta: float) -> void:
	super._process(delta)
	if built and hp > 0.0 and is_instance_valid(dish):
		dish.rotate_y(0.85 * delta)

func _hull() -> Vector3:
	return Vector3(4.6, 4.2, 9.4) if spy else Vector3(7.65, 5.52, 7.34)

func _hull_at() -> Vector3:
	return Vector3.ZERO

func supplied() -> bool:
	return built and hp > 0.0

func orphaned() -> bool:
	return false

func cycle_time() -> float:
	return 0.0

func site_words() -> Array:
	var w: Array = super.site_words()
	if not w.is_empty():
		w[0] = String(w[0]).replace("FACTORY", "SPY RADAR" if spy else "RADAR TOWER")
	return w

func lock_words() -> String:
	return super.lock_words().replace("FACTORY", "SPY RADAR" if spy else "RADAR TOWER")
