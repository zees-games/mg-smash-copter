extends RefCounted

## The players' movement tick as one native loop: gs-player-controller's roster rows (its API 88), one row a player,
## each against the hulls where its own view drew them when the rules ask (mp_solidplayers_unlag).
## The carry comes after everybody has moved. The tick itself is `smash/walk.rs`; this holds the rows and seats them.

const ScPlayer := preload("sc_player.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

var _rows: RefCounted = null
var _step: RefCounted = GSNativeHooks.make(&"GSSimRosterStep", "the players are ticked one by one")
var _seated: Array[ScPlayer] = []
var _ids: Array[StringName] = []
## Whether the players' own carry signal is off, the roster doing it for everybody.
var _taken := false


func _init() -> void:
	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Once after a join or a leave, asked by `smash/walk.rs`.
# hot-script: hook the native tick asks it only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func _seat(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	_seated.clear()
	_ids.clear()
	var controllers: Array[GSFpsController] = []  # perf-lint: allow alloc once per join
	var nodes: Array[Node3D] = []  # perf-lint: allow alloc once per join
	for id: StringName in players:
		var player: ScPlayer = players[id]
		_seated.append(player)
		_ids.append(id)
		controllers.append(player.controller)
		nodes.append(player)
	_rows.call(&"set_rows", controllers, nodes, _ids)  # perf-lint: allow dynamic_call an addon script older pins lack; once per join
