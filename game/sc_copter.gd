extends GSVehicleChassis

## The chopper: a fourth kind of vehicle, because neither of gs-vehicle's two is one.
## [GSVehicleHover] returns early with nothing under it (a helicopter's whole life) and [GSVehicleWheeled] needs wheels, so `GSVehicleDef.chassis_script_path` names this script by PATH; nothing in gs-vehicle is forked.
## Controls: `command.throttle` collective, `steer` pedals, `brake` rotor brake; the cyclic (Vector2) rides in `vehicle.meta.cyclic`, as widening gs-vehicle's wire-shaped command would break every game. Not predicted: Godot's solver is not reproducible across machines.

const ScNative := preload("sc_native.gd")

const CHANNEL := "sc.copter"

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
	if _native.sim != null:
		_native.sim.drive_chassis(self, command, delta)


## Called when it reaches the ceiling or comes away from it.
func _note_ceiling(over: bool, ceiling: float) -> void:
	_at_ceiling = over
	GSLog.debug(CHANNEL, "a chopper reached the ceiling" if over else "a chopper came down from the ceiling", {  # perf-lint: allow alloc on the edge
		"vehicle": _name(), "ceiling": "%.1f m" % ceiling,  # perf-lint: allow string_build on the edge
	})


## DEBUG, on the edge: an inverted machine rights itself, and a pilot who asks why theirs rolled is the reason anybody
## reads this.
func _note_inverted(inverted: bool) -> void:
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
