extends "sc_platforms_physics.gd"

## The field's tick through gs-sim's `GSSimDecks`: every platform in one call, the same bits as the script, which
## stays the spec and runs without the extension, with [member native_decks] off, or where a method here is overridden.

## The methods the native tick stands in for: a game that overrides one gets the script.
const NATIVE_HOOKS: PackedStringArray = [
	"begin_loads", "add_load", "step", "_step_standing", "_step_falling", "_step_rested", "_share_along", "_draw",
	"_surface_y_of", "index_at", "is_on", "_footprint", "deck_at",
]
## What [method has_stock_decks] answers for.
const DECK_HOOKS: PackedStringArray = ["index_of_body", "lift_at", "deck_at", "count"]
## How far above a surface a prop still weighs on it. What [method ScGameWorld._load_platforms] passes `is_on`.
const PROP_REACH := 1.8

const MARK_MOVED := 1
const MARK_KEEP_LAST := 2
const MARK_DRAWN := 4
const EVENT_LEANT := 0
const EVENT_UNSUPPORTED := 1

## Off runs the script. For a suite comparing the two, and an operator who suspects one.
var native_decks := true
## Ticks stepped each way.
var native_steps: int = 0
var script_steps: int = 0

var _carry_asked := false
var _carry_stock := false
var _sim: RefCounted = null
var _sim_asked := false
## How many decks the native side holds, -1 when the field was laid out again since.
var _held_decks: int = -1
## The decks' leans and states as last packed: the bots' scan asks for the same rows.
var _leans := PackedVector2Array()
var _states := PackedInt32Array()
## What [method _step_native] sends of the config, kept to be written over.
var _rules := PackedFloat64Array()


func step(delta: float) -> void:
	if not authoritative or delta <= 0.0:
		return
	if _step_native(delta):
		native_steps += 1
		return
	script_steps += 1
	super(delta)


## The native object holding this field's layout, or null for the script. [member _leans] and [member _states] are
## packed when it answers.
func native_field() -> RefCounted:
	if not native_decks or decks.is_empty() or not _has_native():
		return null
	if _held_decks != decks.size():
		_hold_layout()
	var total := decks.size()
	_leans.resize(total)
	_states.resize(total)
	for i in total:
		var deck := decks[i]
		_leans[i] = deck.lean
		_states[i] = deck.state
	return _sim


## Whether a native loop may read the decks itself: no game overrides how one is found or what it lifts. Asked once.
func has_stock_decks() -> bool:
	if not _carry_asked:
		_carry_asked = true
		_carry_stock = not GSNativeHooks.overridden(self, _stock_script(), DECK_HOOKS, "sc.decks")
	return _carry_stock


func deck_leans() -> PackedVector2Array:
	return _leans


func deck_states() -> PackedInt32Array:
	return _states


## Everything on the field at once, in place of `begin_loads` and an `add_load` each. [param weights] is kilos and
## speed per rider. False when the script has to do it.
func load_all(
	riders: PackedInt32Array, rider_at: PackedVector3Array, weights: PackedFloat64Array,
	prop_at: PackedVector3Array, prop_kilos: PackedFloat64Array
) -> bool:
	var sim := native_field()
	if sim == null:
		return false
	var total := decks.size()
	var sinks := PackedFloat64Array()
	sinks.resize(total)
	for i in total:
		sinks[i] = decks[i].sink
	var rules := PackedFloat64Array([
		config.platform_motion_gain, config.run_speed, config.platform_load_gain, PROP_REACH,
	])
	var out: Array = sim.call(&"loads", _leans, _states, sinks, riders, rider_at, weights, prop_at, prop_kilos, rules)  # perf-lint: allow all one call a tick, two packed kinds back
	if out.size() != 2:
		return false
	var torques: PackedVector2Array = out[0]
	var masses: PackedFloat64Array = out[1]
	for i in total:
		decks[i].load_torque = torques[i]
		decks[i].load_mass = masses[i]
	return true


func _step_native(delta: float) -> bool:
	var sim := native_field()
	if sim == null:
		return false
	var total := decks.size()
	var velocities := PackedVector2Array()
	var torques := PackedVector2Array()
	var numbers := PackedFloat64Array()
	velocities.resize(total)
	torques.resize(total)
	numbers.resize(total * 4)
	for i in total:
		var deck := decks[i]
		velocities[i] = deck.lean_velocity
		torques[i] = deck.load_torque
		numbers[i] = deck.sink
		numbers[total + i] = deck.sink_velocity
		numbers[total * 2 + i] = deck.falling_for
		numbers[total * 3 + i] = deck.load_mass
	_rules.resize(8)
	_rules[0] = config.platform_stiffness * maxf(stiffness_scale, 0.01)
	_rules[1] = maxf(config.platform_inertia, 1.0)
	_rules[2] = config.platform_damping
	_rules[3] = config.platform_collapse_lean
	_rules[4] = config.fall_tip_rate
	_rules[5] = gravity
	_rules[6] = config.fall_gravity_scale
	_rules[7] = config.platform_fall_seconds
	var out: Array = sim.call(&"step", _leans, _states, velocities, torques, numbers, _rules, delta)  # perf-lint: allow all one call a tick, seven packed kinds back
	if out.size() != 7:
		return false
	_take_step(out)
	var events: PackedInt32Array = out[6]
	_run_events(events)
	return true


## Writes a native step back onto the decks and their bodies.
func _take_step(out: Array) -> void:  # perf-lint: allow untyped_array seven packed kinds
	var marks: PackedInt32Array = out[0]
	var leans: PackedVector2Array = out[1]
	var velocities: PackedVector2Array = out[2]
	var numbers: PackedFloat64Array = out[3]
	var normals: PackedVector3Array = out[4]
	var transforms: Array[Transform3D] = out[5]
	var total := decks.size()
	for i in total:
		var mark := marks[i]
		if mark & MARK_MOVED == 0:
			continue
		var deck := decks[i]
		if mark & MARK_KEEP_LAST != 0:
			deck.previous_normal = deck.normal()
			deck.previous_sink = deck.sink
		deck.lean = leans[i]
		deck.keep_normal(normals[i])
		deck.lean_velocity = velocities[i]
		deck.sink = numbers[i]
		deck.sink_velocity = numbers[total + i]
		deck.falling_for = numbers[total * 2 + i]
		# The guard is [method _draw]'s.
		if mark & MARK_DRAWN != 0 and deck.body != null and is_instance_valid(deck.body) \
				and deck.body.is_inside_tree():
			deck.body.global_transform = transforms[i]


## What the step decided, in the order the script would have come to it.
func _run_events(events: PackedInt32Array) -> void:
	for at in range(0, events.size(), 2):
		var index := events[at]
		var deck := deck_at(index)
		# A listener may have cleared the field.
		if deck == null:
			return
		match events[at + 1]:
			EVENT_LEANT:
				_collapse(index, deck, WHY_LEAN)
			EVENT_UNSUPPORTED:
				_collapse(index, deck, WHY_UNSUPPORTED)
			_:
				_finish_fall(index, deck)


func _hold_layout() -> void:
	var centres := PackedVector3Array()
	var halves := PackedFloat64Array()
	var footprints := PackedVector2Array()
	var lips := PackedVector2Array()
	var supports := PackedInt32Array()
	for deck in decks:
		centres.append(deck.centre)
		halves.append(deck.half)
		footprints.append(_footprint(deck))
		lips.append(deck.lips)
		var rested := deck.is_rested()
		supports.append(deck.supports.x if rested else -1)
		supports.append(deck.supports.y if rested else -1)
	_held_decks = _sim.call(&"set_layout", centres, halves, footprints, lips, supports)  # perf-lint: allow dynamic_call once a field


## Whether the extension has the module and nothing here is overridden. Asked once.
func _has_native() -> bool:
	if not _sim_asked:
		_sim_asked = true
		if GSSim.has(&"decks") and not GSNativeHooks.overridden(self, _stock_script(), NATIVE_HOOKS, "sc.platforms"):
			_sim = ClassDB.instantiate(GSSim.MODULES.get(&"decks", &""))  # perf-lint: allow dynamic_call made once; MODULES.get keeps an older gs-sim parsing
	return _sim != null


## The game's own field script, below any that extends it.
func _stock_script() -> Script:
	var at: Script = get_script()
	while at.get_base_script() != null and at.resource_path.get_file() != "sc_platforms.gd":
		at = at.get_base_script()
	return at
