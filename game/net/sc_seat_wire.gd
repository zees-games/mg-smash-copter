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
