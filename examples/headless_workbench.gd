extends GSGameWorkbenchSuite

## mg-smash-copter: the workbench over the config binder, one edit per profile set, the export and its cfg round trip.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const ScConfig := preload("../game/sc_config.gd")


func _make_config() -> GSConfig:
	return ScConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return ScConfig.make_binder(config)


## Two corners, so the F9 section moves one.
func _make_spawn_model() -> GSGameMapEditSpawns:
	var points: Array = [{"id": "corner_1", "pos": Vector3(0, 0, 0), "yaw": 0.0, "team": "1"}, {"id": "corner_2", "pos": Vector3(4, 0, 2), "yaw": 90.0, "team": "2"}]
	return GSGameMapEditSpawns.make("mg-smash-copter", func() -> String: return "showdown", func(_map_id: String) -> Array: return points)
