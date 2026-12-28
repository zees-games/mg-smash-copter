extends "sc_game_state.gd"

## The stand-ins. Their minds are gs-sim's `GSSimCopterMinds`, one call a tick for all of them:
## walk and balance, whom to face, the showdown's aim and trigger, cover, and the command each
## controller is handed. Here is only what it is told: the settings, the ground and the clock.

const BOT_NAMES := ["Wobble", "Teeter", "Lurch", "Tilt", "Keel", "Sway", "Pitch", "Yaw"]

var _bot_minds: RefCounted = null
var _bot_minds_asked := false
var _bot_sight: RefCounted = null
## The arena whose ground the minds were last told, so it is told once.
var _bot_ground_of: Object = null
var _bot_no_rids: Array[RID] = []


## Runs every stand-in for a tick.
func _drive_bots(delta: float) -> void:
	var minds := _native_minds()
	if minds == null:
		return
	var decks := platforms.native_field() if platforms != null else null
	if decks == null:
		return
	var showdown := phase == Phase.SHOWDOWN
	if showdown:
		_tell_bot_ground(minds)
		_bind_bot_sight()
	var clock := PackedFloat64Array([_bot_now(), delta, float(_tick), 1.0 if showdown else 0.0,  # perf-lint: allow alloc one a tick
		deg_to_rad(config.bot_lean_notice_degrees), config.bot_spray_metres, config.bot_advance_metres])
	minds.call(&"drive", players, sides, decks, platforms.deck_leans(), platforms.deck_states(),  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
		clock, GSBotSettings.of(self), _bot_sight if showdown else null)


## What a stand-in's aim is doing: `[target entity id or -1, engaged at, first shot at, that
## shot's error in degrees]`; empty for anybody who has none. For suites and tools.
func bot_aim_facts(id: StringName) -> PackedFloat64Array:
	var minds := _native_minds()
	return minds.call(&"aim_of", id) if minds != null else PackedFloat64Array()


## A new aim for every stand-in, for a new round.
func _forget_bots() -> void:
	_bot_ground_of = null
	if _bot_minds != null:
		_bot_minds.call(&"forget")


func _native_minds() -> RefCounted:
	if not _bot_minds_asked:
		_bot_minds_asked = true
		if GSSim.has(&"copter_minds"):
			_bot_minds = ClassDB.instantiate(GSSim.MODULES[&"copter_minds"])
			_bot_minds.call(&"made_by", _make_bot)
			if GSSim.has(&"sight"):
				_bot_sight = ClassDB.instantiate(GSSim.MODULES[&"sight"])
		else:
			push_error("mg-smash-copter's stand-ins need gs-sim's copter_minds")
	return _bot_minds


## Two commands to take in turn, and the key of its aim's stream: seeded with the round, so the
## next fight between stand-ins is a different one.
func _make_bot(player: ScPlayer) -> Array:
	var aim := GSBotAim.new(hash("%s#%d" % [String(player.player_id), round_number]), _bot_settings_of(player))
	return [GSFpsCommand.new(), GSFpsCommand.new(), aim._rng._key]


func _tell_bot_ground(minds: RefCounted) -> void:
	if arena == null or arena.config == null or _bot_ground_of == arena:
		return
	_bot_ground_of = arena
	var corners := PackedVector3Array([arena.showdown_centre()])
	var count := maxi(config.team_count, 1)
	for i in range(count):
		corners.append(arena.corner_point(i, count))
	var ring := PackedFloat64Array([arena.ring_half(),
		config.corner_distance - config.corner_size * 0.5,
		arena.config.corner_distance - arena.config.corner_size * 0.5 - 1.0])
	minds.call(&"ground", corners, ring)


func _bind_bot_sight() -> void:
	if _bot_sight == null or combat == null or combat.trace == null:
		return
	_bot_sight.call(&"bind", get_world_3d().direct_space_state, combat.trace.collision_mask, _bot_no_rids,  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
		null, null, 0, Vector3.ZERO, 0.0, 0.0)


## The settings a stand-in plays by: its own, or the game's.
func _bot_settings_of(player: ScPlayer) -> GSBotSettings:
	if player.has_meta(GSBotSettings.META):
		return GSBotSettings.of(player)
	return GSBotSettings.of(self)


## The aim's clock.
func _bot_now() -> float:
	return float(_tick) * delta_for_tick()
