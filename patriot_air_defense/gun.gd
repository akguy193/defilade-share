extends Facility
# The stand of a C-RAM gun: a small building, so it can be shot at and lost. It carries the
# game's own Phalanx (cram_gun.gd) and needs no base or supply line.
var ctl = null
var gun = null

func _stake() -> void:
	pass

func _build_site() -> void:
	pass

func _build_structure() -> void:
	_structure = Node3D.new()
	_structure.name = "Structure"
	add_child(_structure)

func arm(script: GDScript, g) -> void:
	gun = script.new()
	gun.ctl = ctl
	gun.name = "Cram"
	gun.fob = self
	gun.game = g
	gun.team = team
	add_child(gun)
	gun.stand_at(global_position)

func _process(delta: float) -> void:
	super._process(delta)
	if hp <= 0.0 and is_instance_valid(gun) and not gun.wrecked:
		gun.wreck()

func _hull() -> Vector3:
	return Vector3(3.2, 3.2, 3.2)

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
		w[0] = String(w[0]).replace("FACTORY", "C-RAM")
	return w

func lock_words() -> String:
	return super.lock_words().replace("FACTORY", "C-RAM")
