extends Node

const ScArena := preload("sc_arena.gd")
const ScConfig := preload("sc_config.gd")
const ScContent := preload("sc_content.gd")
const ScNative := preload("sc_native.gd")
const ScPlatforms := preload("sc_platforms.gd")
const ScSpecials := preload("sc_specials.gd")

## The thing in the middle of the map, and everything it has thrown.
## It aims: it picks a platform, solves the arc that reaches it and scatters the aim by a few metres, so every shot is a warning a player can read off the sky (a straight-up random lean is unreadable and half wasted).
## It owns everything it fired: a prop is on a clock from the tube, else the map is a scrapyard by round end, yet one that stopped moving is kept so cover a player earned is not removed.

const CHANNEL := "sc.cannon"

## Something has left the tube. The client draws a puff; the server decided it.
signal launched(prop_id: StringName, at: Vector3, velocity: Vector3, tier: int)

## Metres per second of sideways drift a shot is given at random, on top of its aim.
## Separate from [member ScConfig.cannon_spread], which scatters where it is AIMED; this scatters how it flies, so two props aimed at one square do not travel as a pair.
const DRIFT := 1.1

## How fast a prop is spinning when it leaves, in radians per second.
## Not zero: a crate that rises and falls without turning reads as a sprite, one that tumbles reads as an object with weight, which a player must judge in about a second.
const TUMBLE := 3.4

@export var config: ScConfig = null

## Where props go. The world's own spawner, not a player's.
var props: GSPropSpawner = null

var platforms: ScPlatforms = null
var arena: ScArena = null

## The stream every one of this cannon's decisions is drawn from.
## A named stream rather than the global generator, which makes a round reproducible: two servers on one seed fire the same props at the same platforms at the same moments.
var stream: GSRandomStream = null

## Seconds until the next shot.
var _cooldown: float = 0.0

## Prop instance id -> seconds it has been in the world.
var _ages: Dictionary = {}
var _native := ScNative.new()

## Whether the last shot was held for the prop budget, so the log says so on the edge
## rather than once a shot.
var _held_for_budget: bool = false

## Whether this round has already said the catalogue gave it nothing to fire.
var _said_nothing_to_fire: bool = false

## Whether this round has already said the spawner refused a prop.
var _said_refused: bool = false

var shots_fired: int = 0
var props_launched: int = 0


func _ready() -> void:
	if config == null:
		config = ScConfig.new()


## Puts the cannon back to the state a round starts in.
## Called on a round beginning, and the cooldown is not zero: a cannon firing on the first tick would land before anybody was teleported onto a platform, a death with no decision in it.
func begin_round() -> void:
	_cooldown = maxf(config.cannon_interval, 0.1)
	_ages.clear()
	shots_fired = 0
	props_launched = 0
	_held_for_budget = false
	_said_nothing_to_fire = false
	_said_refused = false


## One tick. [param elapsed] is how far into the survival phase the round is.
func advance(delta: float, elapsed: float, active: ScSpecials.Active) -> void:
	if _native.sim != null:
		_native.sim.cannon(self, delta, elapsed, active)


## How long the gap between shots is right now, in seconds.
## It closes as the round goes on, so the last thirty seconds are not identical to the first and the map a player has learned stops being the one they stand on.
func interval_at(elapsed: float, active: ScSpecials.Active) -> float:
	var progress := clampf(elapsed / maxf(config.survival_seconds, 0.001), 0.0, 1.0)
	var ramp := lerpf(1.0, config.cannon_interval_ramp, progress)

	return config.cannon_interval * ramp * maxf(active.cannon_interval_scale, 0.01)


## How many props one shot puts up right now.
func volley_at(elapsed: float, active: ScSpecials.Active) -> int:
	var progress := clampf(elapsed / maxf(config.survival_seconds, 0.001), 0.0, 1.0)
	var ramp := lerpf(1.0, config.cannon_volley_ramp, progress)
	var wanted := float(config.cannon_volley) * ramp * maxf(active.cannon_volley_scale, 0.0)

	# At least one; no ceiling but the server's `cannon_volley`.
	return maxi(int(round(wanted)), 1)


## One shot: a volley of props, each aimed at a platform of its own.
func fire(elapsed: float, active: ScSpecials.Active) -> int:
	return _native.sim.volley(self, elapsed, active) if _native.sim != null else 0


func _launch_one(elapsed: float, active: ScSpecials.Active) -> GSPropInstance:
	return _native.sim.launch(self, elapsed, active) if _native.sim != null else null


## Drops a prop from a point, with whatever the dropper was doing.
## What the chopper's trigger does. It goes through the cannon so a dropped crate is on the same clock, counts against the same budget and replicates by the same path as a fired one.
func drop(at: Vector3, inherited: Vector3, tier: int) -> GSPropInstance:
	return _native.sim.drop_prop(self, at, inherited, tier) if _native.sim != null else null


## The velocity that takes a body from [param from] to [param to] over an arc of [param apex] metres.
## Solved rather than tuned: the apex decides the climb, the height difference decides the fall, and the sideways speed covers the distance in that time. A constant arc would leave the outer columns safe all round.
static func solve_arc(from: Vector3, to: Vector3, apex: float, gravity: float) -> Vector3:
	var g := maxf(gravity, 0.01)
	var rise := maxf(apex, 0.5)

	var up := sqrt(2.0 * g * rise)
	var climb := up / g

	# How far it falls from the top of the arc to the target. Negative — a target above
	# the apex — cannot be reached at all, so the drop is floored at nothing and the body
	# arrives on the way up, which is the honest answer rather than a NaN.
	var drop := maxf(from.y + rise - to.y, 0.0)
	var descent := sqrt(2.0 * drop / g)
	var flight := maxf(climb + descent, 0.05)

	var across := Vector3(to.x - from.x, 0.0, to.z - from.z)

	return Vector3(across.x / flight, up, across.z / flight)


## Which tier this shot is allowed to be.
## Two gates: the clock says which tiers exist yet, and the configuration says which the server allows at all.
func _pick_tier(elapsed: float, active: ScSpecials.Active) -> int:
	return _native.sim.pick_tier(self, elapsed, active) if _native.sim != null else 1


## A cannon with a catalogue that has nothing in the tier asked for or below it is a quiet
## cannon, and a server whose operator narrowed the catalogue should hear that once a round
## rather than find out from players standing still for two minutes.
func _say_nothing_to_fire(tier: int) -> void:
	if _said_nothing_to_fire:
		return

	_said_nothing_to_fire = true
	GSLog.warn(CHANNEL, "the prop catalogue has nothing the cannon can fire", {
		"tier": tier, "catalogue": props.catalogue != null if props != null else false,
	})


## One prop id from a tier, or an empty name if the catalogue has none.
func _pick_prop(tier: int) -> StringName:
	return _native.sim.pick_prop(self, tier) if _native.sim != null else &""


func _pick_target() -> Vector3:
	return _native.sim.pick_target(self) if _native.sim != null else Vector3.ZERO


func _gravity(active: ScSpecials.Active) -> float:
	return config.gravity * maxf(active.gravity_scale, 0.05)


## Takes away anything that has been in the world too long.
## Counted in simulated seconds advanced by the host, never a wall clock: a bad server second would clear the map early and the same round replayed would differ.
func _age_props(delta: float) -> void:
	if _native.sim != null:
		_native.sim.age_props(self, delta)


func _expire(instance_id: int) -> void:
	_ages.erase(instance_id)
	props.remove(instance_id, GSPropSpawner.REASON_CLEANUP)


## Forgets a prop that has gone for some other reason: broken, or the round ending.
func forget(instance_id: int) -> void:
	_ages.erase(instance_id)


## How many of this cannon's props are still up.
func live_count() -> int:
	return _ages.size()


func describe() -> Dictionary:
	return {
		"enabled": config.cannon_enabled,
		"shots": shots_fired,
		"launched": props_launched,
		"in_the_world": live_count(),
		"next_in": "%.2f s" % maxf(_cooldown, 0.0),
	}
