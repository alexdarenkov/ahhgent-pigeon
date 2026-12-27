extends RefCounted

enum Type { GLOCK, USP }
const NAMES := ["Glock 18", "USP-S"]
const SCENES := [preload("res://scenes/Glock18.tscn"), preload("res://scenes/USP.tscn")]
const SOCKET := Vector3(0.399, 0.192, -0.36)
const LENGTHS := [0.520, 0.961]

static func elevation(pitch: float) -> float:
	# The camera looks over the wing. Converge at a typical engagement distance.
	return clampf(pitch + 0.15, -0.9, 0.45)

static func mount(elevation_angle: float) -> Transform3D:
	# Keep the grip fixed in the wing as the barrel lifts.
	var tilt := Basis(Vector3.RIGHT, elevation_angle)
	var hold := Vector3(0, -0.215, 0.01)
	return Transform3D(tilt, SOCKET + hold - tilt * hold)
