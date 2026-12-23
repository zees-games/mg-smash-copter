extends GSVehicleChassis

## The chopper: a fourth kind of vehicle, because neither of gs-vehicle's two is one.
## [GSVehicleHover] returns early with nothing under it (a helicopter's whole life) and [GSVehicleWheeled] needs wheels, so `GSVehicleDef.chassis_script_path` names this script by PATH; nothing in gs-vehicle is forked.
## Controls: `command.throttle` collective, `steer` pedals, `brake` rotor brake; the cyclic (Vector2) rides in `vehicle.meta.cyclic`, as widening gs-vehicle's wire-shaped command would break every game. Not predicted: Godot's solver is not reproducible across machines.

const ScNative := preload("sc_native.gd")

const CHANNEL := "sc.copter"

## What the native flight stands in for: a chassis that overrides one flies in script.
const FLY_HOOKS: PackedStringArray = [
	"_drive", "_apply_lift", "_apply_cyclic", "_apply_yaw", "_apply_levelling", "_apply_lateral_damping",
]
## What `fly` answers.
const FLEW_OVER := 1
const FLEW_INVERTED := 2

## Where the game writes the pilot's forward and back. See the class documentation.
const META_CYCLIC := &"cyclic"

## And the height it may not climb past, in metres. Written by the game because the
## ceiling is a property of the map rather than of the machine.
const META_CEILING := &"ceiling"

## How hard it holds itself level, in radians per second squared per radian of tip.
## High: a real machine is balanced by a person making hundreds of corrections a minute and a player has a keyboard, so this stands in for the pilot, else the first gust puts the rotor disc on its side.
const LEVEL_GAIN := 26.0

## And how much of its own tipping speed it takes back out per second.
const LEVEL_DAMPING := 7.5

## Radians the nose drops at full forward cyclic.
## Cosmetic and load-bearing: the tip is how anybody on a platform knows which way it has committed, and it is about to drop something on them.
const CYCLIC_TIP := 0.34

## How much sideways drift is removed per second, as a fraction.
## Zero never stops going the way it last went and cannot be parked; one is on rails. This is what gives it mass.
const LATERAL_DAMPING := 1.15

## The lift multiplier at full collective. Written by the game from the configuration.
var lift_ratio: float = 1.9

## Metres per second squared the world is pulling down with. Written by the game, because
## a chopper in a low-gravity round has to hover with less.
var gravity: float = 20.0

## How fast it may fly over the ground. Taken from the tunables at bind time.
var _top_speed: float = 19.0

## Whether it was being held at the ceiling last tick, and whether it was on its back, so
## both are logged on the edge rather than every tick they last.
var _at_ceiling: bool = false
var _inverted: bool = false
var _native := ScNative.new("sc_copter.gd")


func _setup() -> GSResult:
	var body := vehicle.body()

	if body == null:
		return GSResult.fail(
			GSError.CODE_INVALID,
			"A chopper needs a RigidBody3D at the root of its scene.",
			String(vehicle.def.id) if vehicle.def != null else "?"
		)

	_top_speed = maxf(tunables.top_speed, 1.0)

	# Off: Godot sleeps a nearly still body, which a parked chopper is, so the first collective input would reach a body the solver had stopped integrating.
	body.can_sleep = false

	# Angular damping of its own, on top of the levelling torque: a spring alone rings, and this stops a bumped chopper rocking for the rest of the round.
	# The linear damping is the tunables' (`linear_damp`), written by gs-vehicle before this.
	body.angular_damp = 2.4

	return GSResult.success(self)


func _drive(command: GSVehicleCommand, delta: float) -> void:
	var body := vehicle.body()

	if body == null or delta <= 0.0:
		return

	var sim := _native.of(self, &"fly", FLY_HOOKS)
	if sim != null:
		_fly_native(sim, body, command, delta)
		return

	var transform := body.global_transform
	var mass := maxf(body.mass, 1.0)
	var weight := mass * gravity

	_apply_lift(body, command, weight)
	_apply_cyclic(body, transform, mass)
	_apply_yaw(body, delta)
	_apply_levelling(body, transform)
	_apply_lateral_damping(body, transform, mass, delta)


## The five forces below in one call, the same bits; what it logs stays here.
func _fly_native(sim: RefCounted, body: RigidBody3D, command: GSVehicleCommand, delta: float) -> void:
	var cyclic: Vector2 = vehicle.meta.get(META_CYCLIC, Vector2.ZERO)
	var ceiling := float(vehicle.meta.get(META_CEILING, 0.0))
	var flew: int = sim.call(&"fly", body, command.throttle, command.brake, cyclic, steering, lift_ratio, gravity,  # perf-lint: allow all one call a chopper a tick
		_top_speed, ceiling, tunables.engine_force, delta)
	_note_ceiling(flew & FLEW_OVER != 0, ceiling)
	_note_inverted(flew & FLEW_INVERTED != 0)


## The rotor. Collective up climbs, collective down drops it out of the sky.
## At zero collective it hovers exactly: a neutral that is a slow sink is fought the whole time a player is trying to aim.
func _apply_lift(body: RigidBody3D, command: GSVehicleCommand, weight: float) -> void:
	var collective := clampf(command.throttle, -1.0, 1.0)
	var factor := 1.0 + collective * (maxf(lift_ratio, 1.01) - 1.0)

	# The rotor brake, which is the only way down in a hurry. It cuts lift rather than
	# pushing down, because a helicopter cannot push down.
	if command.brake > 0.0:
		factor *= clampf(1.0 - command.brake, 0.0, 1.0)

	factor = maxf(factor, 0.0)

	var ceiling := float(vehicle.meta.get(META_CEILING, 0.0))

	var over := ceiling > 0.0 and body.global_position.y > ceiling

	_note_ceiling(over, ceiling)

	if over:
		# [b]Held rather than pushed back down.[/b] A ceiling that shoved would throw a
		# pilot who touched it back through the map; one that simply stops holding them up
		# lets them settle onto it, which reads as the air getting thin.
		factor = minf(factor, 1.0)

		if body.linear_velocity.y > 0.0:
			factor = minf(factor, 0.55)

	body.apply_central_force(Vector3.UP * weight * factor)


## The cyclic: the nose goes down and the machine goes that way.
func _apply_cyclic(body: RigidBody3D, transform: Transform3D, mass: float) -> void:
	var cyclic: Vector2 = vehicle.meta.get(META_CYCLIC, Vector2.ZERO)

	if cyclic.length() < 0.01:
		return

	var forward := -transform.basis.z
	forward.y = 0.0

	if forward.length() < 0.001:
		return

	forward = forward.normalized()

	var over_ground := Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z)

	# Measured on the way it is actually going, not on the way it is pointing: a chopper
	# sliding sideways at its top speed is not travelling forward at all, and one that
	# judged this on `speed()` would refuse to accelerate out of a slide.
	if over_ground.dot(forward) < _top_speed or cyclic.y < 0.0:
		body.apply_central_force(forward * cyclic.y * tunables.engine_force)

	# And the disc tips, which is what everybody underneath reads it by.
	var pitch_axis := transform.basis.x

	body.apply_torque(pitch_axis * cyclic.y * CYCLIC_TIP * mass * 3.2)


## The pedals. [member GSVehicleChassis.steering] is already smoothed by the base.
func _apply_yaw(body: RigidBody3D, delta: float) -> void:
	if absf(steering) < 0.0001:
		return

	var wanted := -steering / maxf(delta, 0.0001)
	var change := wanted - body.angular_velocity.y

	# A torque toward the rate that was asked for rather than a flat one, so the machine turns at the rate the tunables name; `steering_rate_deg` therefore means degrees per second of yaw.
	body.apply_torque(Vector3.UP * clampf(change, -6.0, 6.0) * body.mass * 0.45)


## The autopilot that keeps the disc flat. See [constant LEVEL_GAIN].
func _apply_levelling(body: RigidBody3D, transform: Transform3D) -> void:
	var up := transform.basis.y
	var axis := up.cross(Vector3.UP)

	# The reversed case cannot use the general formula: two opposite vectors have a zero cross product, so the axis is undefined and the torque is NaN, which stops the body being simulated with nothing reported.
	# An inverted chopper is pushed off its back onto a fixed axis instead.
	var inverted := up.dot(Vector3.UP) < 0.0

	_note_inverted(inverted)

	if axis.length() < 0.0001:
		if inverted:
			body.apply_torque(transform.basis.x * LEVEL_GAIN * body.mass * 0.4)
		return

	var angle := up.angle_to(Vector3.UP)

	body.apply_torque(axis.normalized() * angle * LEVEL_GAIN * body.mass * 0.4)

	# The damper, applied on the two axes the levelling owns and NOT on yaw — which is
	# the pilot's. A damper on all three would fight the pedals.
	var spin := body.angular_velocity
	spin.y = 0.0
	body.apply_torque(-spin * LEVEL_DAMPING * body.mass * 0.4)


## Removes the sideways drift a helicopter has no way to stop by itself.
func _apply_lateral_damping(
	body: RigidBody3D, transform: Transform3D, mass: float, delta: float
) -> void:
	var right := transform.basis.x
	right.y = 0.0

	if right.length() < 0.001:
		return

	var sideways := body.linear_velocity.dot(right.normalized())

	body.apply_central_force(
		-right.normalized() * sideways * LATERAL_DAMPING * mass * delta * 60.0
	)


func _note_ceiling(over: bool, ceiling: float) -> void:
	if over == _at_ceiling:
		return
	_at_ceiling = over
	GSLog.debug(CHANNEL, "a chopper reached the ceiling" if over else "a chopper came down from the ceiling", {  # perf-lint: allow alloc on the edge
		"vehicle": _name(), "ceiling": "%.1f m" % ceiling,  # perf-lint: allow string_build on the edge
	})


## DEBUG, on the edge: an inverted machine rights itself, and a pilot who asks why theirs rolled is the reason anybody
## reads this.
func _note_inverted(inverted: bool) -> void:
	if inverted == _inverted:
		return
	_inverted = inverted
	GSLog.debug(CHANNEL, "a chopper went over on its back" if inverted else "a chopper righted itself", {  # perf-lint: allow alloc on the edge
		"vehicle": _name(),
	})


func describe() -> Dictionary:
	var out := super.describe()
	var body := vehicle.body() if vehicle != null else null

	out["lift"] = "%.2fx" % lift_ratio
	out["gravity"] = "%.1f m/s2" % gravity
	out["ceiling"] = "%.0f m" % float(vehicle.meta.get(META_CEILING, 0.0)) if vehicle != null else "?"

	if body != null:
		out["altitude"] = "%.1f m" % body.global_position.y
		out["climb"] = "%.1f m/s" % body.linear_velocity.y

	return out


func _name() -> String:
	return String(vehicle.def.id) if vehicle != null and vehicle.def != null else "?"
