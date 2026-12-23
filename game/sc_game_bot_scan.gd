extends "sc_game_state.gd"

## Part of [code]sc_game.gd[/code] (split for size): what every stand-in does this tick, asked of gs-sim in one call.
## The script in [code]sc_game_bots.gd[/code] is the spec, and runs without the extension. Never used on its own.

## What the scan stands in for: a game that overrides one gets the script.
const SCAN_HOOKS: PackedStringArray = [
	"_walk_on_deck", "_nearest_enemy", "_showdown_goal", "_showdown_zone", "_on_arm",
]
const SCAN_WALK := 1
const SCAN_JUMP := 2
const SCAN_RING := 4

## Off runs the script. For a suite comparing the two.
var native_bots := true
## Ticks the stand-ins were driven from a scan.
var native_bot_scans: int = 0

var _scan_asked := false
var _scan_allowed := false
## The stand-in being driven, a row of the scan; -1 when the script decides.
var _scan_row: int = -1
var _scan_living: Array[ScPlayer] = []
var _scan_walks := PackedVector3Array()
var _scan_goals := PackedVector3Array()
## Two per stand-in: its SCAN_ flags, and its nearest enemy's row in [member _scan_living] or -1.
var _scan_facts := PackedInt32Array()

## What each native loop here stands in for.
const LIVING_HOOKS: PackedStringArray = ["_is_driven"]


## Whether [method _drive_bots] drives this one.
func _is_driven(player: ScPlayer) -> bool:
	return player.is_bot and player.is_alive() and not player.riding


## Asks for every driven stand-in's walk, enemy and showdown goal. False when the script has to work them out.
func _scan_bots() -> bool:
	if not native_bots or not _has_bot_scan():
		return false
	var showdown := phase == Phase.SHOWDOWN
	if showdown and (arena == null or arena.config == null):
		return false
	var rows := _scan_rows()
	var at: PackedVector3Array = rows[0]
	var on_side: PackedInt32Array = rows[1]
	var bots: PackedInt32Array = rows[2]
	if bots.is_empty():
		return false
	var sim := platforms.native_field()
	if sim == null:
		return false
	var corners := PackedVector3Array()
	var ring := PackedFloat64Array()
	if showdown:
		_pack_ring(corners, ring)
	var out: Array = sim.call(&"bots", platforms.deck_leans(), platforms.deck_states(), at, on_side, bots,  # perf-lint: allow all one call a tick, three packed kinds back
		deg_to_rad(config.bot_lean_notice_degrees), corners, ring)
	if out.size() != 3:
		return false
	_scan_walks = out[0]
	_scan_goals = out[1]
	_scan_facts = out[2]
	native_bot_scans += 1
	return true


## Everybody alive into [member _scan_living]; answers where each is, whose side, and three numbers per stand-in. One
## native call, or the loop that is its spec.
func _scan_rows() -> Array:  # perf-lint: allow untyped_array three packed kinds
	var loops := native_loops.of(self, &"living", LIVING_HOOKS)
	if loops != null:
		var out: Array = loops.call(&"living", players, sides)  # perf-lint: allow all one call a tick
		if out.size() == 4:
			_scan_living.assign(out[0])
			return out.slice(1)
	_scan_living.clear()
	var at := PackedVector3Array()
	var on_side := PackedInt32Array()
	var bots := PackedInt32Array()
	for id: StringName in players:
		var player: ScPlayer = players[id]
		if not player.is_alive():
			continue
		if _is_driven(player):
			bots.append(_scan_living.size())
			bots.append(player.team)
			bots.append(player.standing_on)
		_scan_living.append(player)
		at.append(player.controller.state.position)
		on_side.append(int(sides.get(id, 0)))
	return [at, on_side, bots]  # perf-lint: allow alloc one a tick


## The ring's middle and each pad's; and its half side, where a pad begins and where its catwalk's mouth is.
func _pack_ring(corners: PackedVector3Array, ring: PackedFloat64Array) -> void:
	corners.append(arena.showdown_centre())
	var count := maxi(config.team_count, 1)
	for index in count:
		corners.append(arena.corner_point(index, count))
	ring.append(arena.ring_half())
	ring.append(config.corner_distance - config.corner_size * 0.5)
	ring.append(arena.config.corner_distance - arena.config.corner_size * 0.5 - 1.0)


func _scan_has(flag: int) -> bool:
	return _scan_facts[_scan_row * 2] & flag != 0


func _scanned_enemy() -> ScPlayer:
	var row := _scan_facts[_scan_row * 2 + 1]
	return _scan_living[row] if row >= 0 else null


## Asked once: the module is there and nothing it stands in for is overridden.
func _has_bot_scan() -> bool:
	if not _scan_asked:
		_scan_asked = true
		var at: Script = get_script()
		while at.get_base_script() != null and at.resource_path.get_file() != "sc_game.gd":
			at = at.get_base_script()
		_scan_allowed = GSSim.has(&"decks") and not GSNativeHooks.overridden(self, at, SCAN_HOOKS, "sc.bots")
	return _scan_allowed
