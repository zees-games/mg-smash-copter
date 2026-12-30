extends RefCounted
## The replicated half of every seated player and toy, through gs-sim's [code]GSSimSeatWire[/code] in one call a
## tick. Movement and the weapon's fields are its own; the tables here are this game's: `[target, op, source, a, b]`.

## What the world left a player as, onto the behaviour.
const PULLS: Array[Array] = [
	["net_health", "copy", "health.health"],
	["net_riding", "copy", "riding"],
	["net_blind", "copy", "blinded"],
	["net_beacon", "copy", "beacon"],
	["net_flashlight", "copy", "flashlight"],
]

## The server's alone: the client's own warps and ping_ms differ from the snapshot (a predicted pad, replays), so
## copying them made the prediction disagree with every snapshot (a replay storm).
const SERVER_PULLS: Array[Array] = [
	["net_warp", "mask", "warps", 15],
]

## A snapshot onto a mirrored player: what the server decided about it.
const ADOPTS: Array[Array] = [
	["health.health", "copy", "net_health"],
	["health.alive", "above", "net_health", 0.0],
	["blinded", "copy", "net_blind"],
	["beacon", "copy", "net_beacon"],
	["flashlight", "copy", "net_flashlight"],
]

## What a peer asked for besides its movement.
const COMMANDS: Array[Array] = [
	["wanted_slot", "copy", "last_slot"],
	["aiming", "copy", "last_aim"],
]

## A command onto the behaviour, for gs-sim's [code]GSSimNetPlayerWork[/code]: `[target, op, source, bits]`.
const INPUTS: Array[Array] = [
	["last_move", "copy", "move"],
	["last_slot", "copy", "slot"],
	["last_aim", "copy", "aim"],
	["last_view_q", "copy", "view_lag_q"],
	["last_view_back", "copy", "view_back"],
	["last_view_span", "copy", "view_span"],
	["last_view_tick", "copy", "tick"],
]

## And onto its player.
const SEAT_INPUTS: Array[Array] = [
	["wanted_slot", "copy", "slot"],
	["aiming", "copy", "aim"],
]

## The one wire every behaviour shares, or null without the library.
static var seat: Object = _make_wire()

## A player's input and tick, one object for every behaviour, or null without the library.
static var player_work: RefCounted = _make_work()


static func _make_wire() -> Object:
	if not GSSim.has(&"seat_wire"):
		return null

	var made: Object = ClassDB.instantiate(&"GSSimSeatWire")
	made.setup(PULLS, SERVER_PULLS, ADOPTS, COMMANDS, true)

	return made


static func _make_work() -> RefCounted:
	var made: RefCounted = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")

	if made != null:
		made.setup(INPUTS, SEAT_INPUTS, &"step_controller", true, true, true)

	return made


## The commands the peers sent, onto their players. A bot has no peer and is left alone.
# native-twin: GSSimSeatWire.commands
static func commands(behaviours: Dictionary[Variant, Variant]) -> void:
	if seat != null:
		seat.commands(behaviours)


## The ticked world onto everything replicated: players, then props and toys. A freed prop leaves [param bodies].
# native-twin: GSSimSeatWire.pull_all
static func pull_world(behaviours: Dictionary[Variant, Variant], bodies: Dictionary[Variant, Variant], toys: Array[Variant]) -> void:
	if seat != null:
		seat.pull_bodies(bodies, toys)
		seat.pull_all(behaviours, GSFpsNetSync.timer_scale)


## One player, on registration or after a predicted tick.
# native-twin: GSSimSeatWire.pull
static func pull(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.pull(behaviour, GSFpsNetSync.timer_scale)


## A snapshot, onto the player it is about. A predicted player's node moves only when it is
## [param carried]: a rider goes where the machine does.
# native-twin: GSSimSeatWire.applied
static func applied(behaviour: GSNetBehaviour, tick: int, carried: bool) -> void:
	if seat != null:
		seat.applied(behaviour, tick, GSFpsNetSync.timer_scale, carried)


## A frame between snapshots, onto a remote player.
# native-twin: GSSimSeatWire.interpolated
static func interpolated(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.interpolated(behaviour, GSFpsNetSync.timer_scale)
