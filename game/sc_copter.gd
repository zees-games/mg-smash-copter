extends GSVehicleChassis

## The chopper: a fourth kind of vehicle, because neither of gs-vehicle's two is one.
## [GSVehicleHover] returns early with nothing under it (a helicopter's whole life) and [GSVehicleWheeled] needs wheels, so `GSVehicleDef.chassis_script_path` names this script by PATH; nothing in gs-vehicle is forked.
## Controls: `command.throttle` collective, `steer` pedals, `brake` rotor brake; the cyclic (Vector2) rides in `vehicle.meta.cyclic`, as widening gs-vehicle's wire-shaped command would break every game. Not predicted: Godot's solver is not reproducible across machines.

const ScNative := preload("sc_native.gd")

const CHANNEL := "sc.copter"

## What `fly` answers.
const FLEW_OVER := 1
const FLEW_INVERTED := 2

## Where the game writes the pilot's forward and back. See the class documentation.
const META_CYCLIC := &"cyclic"

## And the height it may not climb past, in metres. Written by the game because the
## ceiling is a property of the map rather than of the machine.
const META_CEILING := &"ceiling"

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
var _native := ScNative.new()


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
	var sim := _native.sim()
	if body == null or sim == null or delta <= 0.0:
		return
	var cyclic: Vector2 = vehicle.meta.get(META_CYCLIC, Vector2.ZERO)
	var ceiling := float(vehicle.meta.get(META_CEILING, 0.0))
	var flew: int = sim.call(&"fly", body, command.throttle, command.brake, cyclic, steering, lift_ratio, gravity,  # perf-lint: allow all one call a chopper a tick
		_top_speed, ceiling, tunables.engine_force, delta)
	_note_ceiling(flew & FLEW_OVER != 0, ceiling)
	_note_inverted(flew & FLEW_INVERTED != 0)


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
