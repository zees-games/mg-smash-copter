extends "sc_game_state.gd"

## The stand-ins. Their minds are gs-sim's `GSSimCopterMinds`, one call a tick for all of them:
## walk and balance, whom to face, the showdown's aim and trigger, cover, and the command each
## controller is handed. Here is only what it is told: the settings, the ground and the clock.

const BOT_NAMES := ["Wobble", "Teeter", "Lurch", "Tilt", "Keel", "Sway", "Pitch", "Yaw"]

var _bot_minds: RefCounted = _make_minds()
var _bot_sight: RefCounted = GSNativeHooks.make(&"GSSimSightRay", "stand-ins see through everything")
## The arena whose ground the minds were last told, so it is told once.
var _bot_ground_of: Object = null
var _bot_no_rids: Array[RID] = []


## Runs every stand-in for a tick.
func _drive_bots(delta: float) -> void:
	var minds := _bot_minds
	if minds == null:
		return
	var decks := platforms.native_field() if platforms != null else null
	if decks == null:
		return
	var showdown := phase == Phase.SHOWDOWN
	if showdown:
		_setup_bot_ground()
		_bind_bot_sight()
	var clock := PackedFloat64Array([_bot_now(), delta, float(_tick), 1.0 if showdown else 0.0,  # perf-lint: allow alloc one a tick
		deg_to_rad(config.bot_lean_notice_degrees), config.bot_spray_metres, config.bot_advance_metres])
	minds.drive(players, sides, decks,
		clock, GSBotSettings.of(self), _bot_sight if showdown else null)


## What a stand-in's aim is doing: `[target entity id or -1, engaged at, first shot at, that
## shot's error in degrees]`; empty for anybody who has none. For suites and tools.
# native-twin: GSSimCopterMinds.aim_of
func bot_aim_facts(id: StringName) -> PackedFloat64Array:
	return _bot_minds.aim_of(id) if _bot_minds != null else PackedFloat64Array()


## A new aim for every stand-in, for a new round.
func reset_bots() -> void:
	_bot_ground_of = null
	if _bot_minds != null:
		_bot_minds.forget()


func _make_minds() -> RefCounted:
	var minds: RefCounted = GSNativeHooks.make(&"GSSimCopterMinds", "stand-ins stand still")
	if minds != null:
		minds.made_by(_make_bot)
	return minds


## Two commands to take in turn, and the key of its aim's stream: seeded with the round, so the
## next fight between stand-ins is a different one.
func _make_bot(player: ScPlayer) -> Array[Variant]:
	var aim := GSBotAim.new(hash("%s#%d" % [String(player.player_id), round_number]), _bot_settings_of(player))
	return [GSFpsCommand.new(), GSFpsCommand.new(), aim._rng._key]


## Once an arena: the first showdown tick on it.
func _setup_bot_ground() -> void:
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
	_bot_minds.ground(corners, ring)


func _bind_bot_sight() -> void:
	if _bot_sight == null or combat == null or combat.trace == null:
		return
	_bot_sight.call(&"bind", get_world_3d().direct_space_state, combat.trace.collision_mask, _bot_no_rids,
		null, null, 0, Vector3.ZERO, 0.0, 0.0)


## The settings a stand-in plays by: its own, or the game's.
func _bot_settings_of(player: ScPlayer) -> GSBotSettings:
	if player.has_meta(GSBotSettings.META):
		return GSBotSettings.of(player)
	return GSBotSettings.of(self)


## The aim's clock.
func _bot_now() -> float:
	return float(_tick) * delta_for_tick()
