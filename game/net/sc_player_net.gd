extends GSNetBehaviour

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

## Both halves of a tick, a peer's command and the step, in gs-sim. The server and the predictor call it directly; the two
## methods below are for a script that calls or extends them.
var _work: RefCounted = ScSeatWire.player_work
var _seat_wire: Object = ScSeatWire.seat
var _scale: Script = GSFpsNetSync

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## And the slot they last asked for, which is simulation state on the showdown's side of
## the round: the arsenal is edge-triggered against it.
var last_slot: int = 0

## The aim button of the last command a peer sent (the sights up), which the body's rig and motor read.
var last_aim: bool = false

## The view the last command named (`sc_net_command.gd` view_lag_q, `view_back`, `view_span`) and the tick it was for: what the hull rewind moves the other players' hulls by. Retained across a lost packet like the movement; -1 is no view.
var last_view_q: int = -1
var last_view_back: int = -1
var last_view_span: int = 0
var last_view_tick: int = -1

var last_state_tick: int = -1
