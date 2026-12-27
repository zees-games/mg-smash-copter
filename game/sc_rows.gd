extends RefCounted

## The players' movement tick as one native loop: gs-player-controller's roster rows (its API 88), one row a player,
## each against the hulls where its own view drew them when the rules ask (mp_solidplayers_unlag).
## The carry comes after everybody has moved ([method ScPlayer.after_tick]).
## [method ready] is false on an older addon or without the native class: the game then ticks each player itself.

const ScPlayer := preload("sc_player.gd")
const ScHullView := preload("net/sc_hull_view.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"
## The rows' `After` value: the carry runs for everybody who moved.
const AFTER_ALWAYS := 1

var _rows: RefCounted = null
var _seated: Array[ScPlayer] = []
var _ids: Array[StringName] = []
## Whether the players' own `simulated` handler is off, the carry being done here.
var _taken := false


func _init() -> void:
	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Whether [method tick] may run for [param players] now. A hull view of the game's own keeps its `around`, per player.
# hot-script: a few questions a tick, no loop over players
func ready(players: Dictionary, hull_view: RefCounted, rules: GSPlayerBodyRules) -> bool:  # perf-lint: allow untyped_array the game's own table
	if _rows == null or (hull_view != null and hull_view.get_script() != ScHullView):
		release()
		return false
	if players.values() != _seated:  # perf-lint: allow alloc one array compare a tick finds a join or a leave
		release()
		_seat(players)
	var shared: GSPlayerHullView = (hull_view as ScHullView).view if hull_view != null else null
	_rows.set(&"view", shared)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	_rows.set(&"rules", rules)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	_rows.set(&"bodies", players)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	var able: bool = _rows.call(&"ready")  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	if able != _taken:
		_take(able)
	return able


## Hands the players' carry back to each controller's signal.
# hot-script: one flag test a tick; acts only when the rows stop being used
func release() -> void:
	if _taken:
		_take(false)


# hot-script: runs when the rows start or stop being used, not per tick
func _take(taken: bool) -> void:
	_taken = taken
	for player in _seated:
		if is_instance_valid(player):
			player.hear_ticks(not taken)


# hot-script: runs once after a join or a leave, not per tick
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


## Ticks everybody: commands, one native call for the movement, then the carries.
# hot-script: gathers the game's own state (keys, aim pace, views) into columns; the walk is GSSimRosterLanes.run
func tick(tick_number: int, delta: float, hull_view: RefCounted) -> void:
	var on := PackedByteArray()
	var after := PackedByteArray()
	var scales := PackedFloat64Array()
	for player in _seated:
		on.append(int(player.before_tick(delta)))
		scales.append(player.pace_scale())
		after.append(AFTER_ALWAYS)
	_rows.set(&"on", on)  # perf-lint: allow dynamic_call one column for everybody, once a tick
	_rows.set(&"scales", scales)  # perf-lint: allow dynamic_call one column for everybody, once a tick
	_rows.set(&"after_rows", after)  # perf-lint: allow dynamic_call one column for everybody, once a tick
	if hull_view != null:
		_rows.set(&"views", (hull_view as ScHullView).views_of(_ids))  # perf-lint: allow dynamic_call one column for everybody, once a tick

	var due: PackedInt64Array = _rows.call(&"tick", tick_number, delta)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	for row in due:
		var player := _seated[row]
		if is_instance_valid(player):
			player.after_tick()
