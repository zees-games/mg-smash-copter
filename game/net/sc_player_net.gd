extends GSNetBehaviour

const ScNetCommand := preload("sc_net_command.gd")
const ScSeatWire := preload("sc_seat_wire.gd")
const ScPlayer := preload("../sc_player.gd")

## What a networked player replicates: the movement state, their health, and whether they are flying.
## The movement half is gs-player-controller's own [GSFpsNetSync.state_specs] (type names are STRINGS so the addon describes a gs-net layout without naming gs-net); listing the fields here would be a second copy to drift.
## Health and riding are not derivable from movement. Team is deliberately NOT here: it changes once a round at most and arrives reliably in JOIN and TEAM; per-tick property for what changes per tick, an event for a decision.

## Somebody this client is watching used their weapon, [param times] times since the last
## snapshot. What a game draws a muzzle flash from.
signal weapon_used(times: int, kind: int)

var player: ScPlayer = null
var bridge: Node = null

var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_crouch: float = 0.0
var net_flags: int = 0
var net_modifiers: int = 0

## The jump timers (coyote, jump buffer, cooldown), owner only, for the owner's rewind. Opt-in on gs-player-controller API 10; see its docs/networking.md.
var net_timers: int = 0

## Hit points, and the one field with a hard cap on the wire.
## Sent against 0..1000 rather than the player's own maximum: raising `player_health` mid-round would otherwise change what every number sent earlier MEANT.
var net_health: float = 100.0

## Whether they are in a chopper.
var net_riding: bool = false

# Seven fields, and the pack's own `ZeeWeaponNet.all_specs()` names all of them; concatenating by hand is a second place to forget the pack's half, which presents as weapons silent for everybody but the holder.
# The magazine and the reserve are `owner_only`: exact ammunition is information an opponent should not have, as gs-combat decides.

var net_slot: int = 0
var net_magazine: int = 0
var net_reserve: int = 0
var net_fire_seq: int = 0
var net_fire_kind: int = 0
var net_reloading: bool = false
var net_switching: bool = false


## `ScPlayer.blinded`. Owner only: see [method _register_net_vars].
var net_blind: bool = false

## `ScPlayer.beacon`. Everybody's.
var net_beacon: bool = false

## `ScPlayer.flashlight`. Everybody's: the beam is drawn for the others.
var net_flashlight: bool = false

## `ScPlayer.warps`, four bits of it: how many times the server has put this player
## somewhere rather than moved them there. See [method _forget_the_path].
var net_warp: int = 0

## The last [member net_warp] this mirror acted on.
var _seen_warp: int = -1

## What this watcher last saw of that counter, so a wrap is read as uses rather than as a
## negative. One integer per watched player, which is what lets `ZeeWeaponNet` keep none.
var _seen_fire_seq: int = 0

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## And the slot they last asked for, which is simulation state on the showdown's side of
## the round: the arsenal is edge-triggered against it.
var last_slot: int = 0

## The aim button of the last command a peer sent (the sights up), which the body's rig and motor read.
var last_aim: bool = false

## The view the last command named ([ScNetCommand.view_lag_q], `view_back`, `view_span`) and the tick it was for: what the hull rewind moves the other players' hulls by. Retained across a lost packet like the movement; -1 is no view.
var last_view_q: int = -1
var last_view_back: int = -1
var last_view_span: int = 0
var last_view_tick: int = -1

var last_state_tick: int = -1


func _register_net_vars() -> void:
	for spec in GSFpsNetSync.state_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if spec["property"] == &"net_crouch":
			declaration.range_of(0.0, 1.0)

	# Owner-only jump timers, appended after the movement specs (declaration order is wire order).
	# Guarded: a shell without API 10 has no GSFpsNetSync.rewind_specs().
	if GSAddonApi.build_level("gs_player_controller") >= 10:
		for spec in GSFpsNetSync.rewind_specs():
			var _timers := replicate(spec["property"], GSNetVar.Type[spec["type"]]).bits(int(spec["bits"])).to_owner_only()

	replicate(&"net_health", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1000.0).bits(12).server_driven()
	replicate(&"net_riding", GSNetVar.Type.BOOL).server_driven()

	for spec in ZeeWeaponNet.all_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if bool(spec["owner_only"]):
			var _owner := declaration.to_owner_only()

	# Health, riding, blind, beacon and warp are written by the game alone, never by the owner's prediction: server-driven, so a server bump is not a misprediction.
	# Per-player state rather than an event, so both survive what an event does not: a client joining after `beacon`, a lost snapshot, a field re-laid at round top are baselines the next snapshot corrects.
	# The blind goes to its owner alone (an opponent would learn when somebody could not see). No relevance change for a beacon: every player is already always relevant (`ScNetBridge`); setting `always_relevant` false would drop the player from every snapshot.
	var _blind := replicate(&"net_blind", GSNetVar.Type.BOOL).to_owner_only().server_driven()
	replicate(&"net_beacon", GSNetVar.Type.BOOL).server_driven()
	replicate(&"net_flashlight", GSNetVar.Type.BOOL)
	replicate(&"net_warp", GSNetVar.Type.UINT).bits(4).server_driven()


func _net_apply_input(input: GSNetInput, _tick: int) -> void:
	var command := input as ScNetCommand

	if command != null:
		last_move = command.move
		last_slot = command.slot
		last_aim = command.aim
		last_view_q = command.view_lag_q
		last_view_back = command.view_back
		last_view_span = command.view_span
		last_view_tick = command.tick

		if player != null:
			player.wanted_slot = command.slot
			player.aiming = command.aim


## On the authority the whole game ticks as one: the first behaviour through drives the world, and the bridge says all
## of them in one call. On a predicting client the one predicted player is all it may compute.
func _net_simulate(tick: int, delta: float) -> void:
	if player == null:
		return

	if identity != null and identity.is_authoritative:
		if bridge != null:
			bridge.ensure_game_ticked(tick)
	else:
		player.controller.apply_command(last_move.duplicate_command())
		# A rider is not predicted: the machine's position comes from the server and is not reproducible. The command is
		# still applied, because those keys ARE the collective and the pedals.
		if not player.riding:
			bridge.game.step_against_view(player.player_id, tick, player.step_controller.bind(tick, delta))
		pull()


## What the simulation left this player as.
func pull() -> void:
	if player != null:
		ScSeatWire.pull(self)


## The server's answer, adopted wholesale: on the owner the rewind half of reconciliation. The node of a predicted
## player is not moved, because the predictor reads it as what the client is showing.
func _net_state_applied(tick: int) -> void:
	if player == null:
		return

	# `set_riding` and not the flag: getting out of a chopper also clears the controller's velocity and puts its mode
	# back to AIR, or the pilot is thrown off the map carrying the machine's speed.
	if player.riding != net_riding and identity != null and not identity.is_authoritative:
		player.set_riding(net_riding)

	ScSeatWire.applied(self, tick, player.riding)


## Every frame on a remote player.
func _net_interpolated(_tick: int) -> void:
	if player != null:
		ScSeatWire.interpolated(self)
