extends AirDefence
# Stands where a launcher would be on the command truck: it has nothing to fire or aim.
var ctl = null

func _pick() -> void:
	pass

func _valid(_a) -> bool:
	return false

func _in_search(_a) -> bool:
	return false

func _in_envelope(_a) -> bool:
	return false

func tick(_delta: float) -> void:
	pass
