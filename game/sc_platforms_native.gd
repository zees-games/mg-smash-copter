extends "sc_platforms_physics.gd"
## The platforms' tick: gs-sim's [code]GSSimDecks[/code] loads and steps every deck in one call each.
##
## The native class reads and writes the [code]Deck[/code] objects itself, and answers with the decks that
## leant too far, lost their support or left the world. Only those come back here, for the game's rule.

## How far above a deck a loose prop still counts as resting on it, metres.
const PROP_REACH := 1.8
const EVENT_LEANT := 0
const EVENT_UNSUPPORTED := 1

var _sim: RefCounted = null
var _sim_asked := false
var _held_decks: int = -1
## What [method step] sends of the config, kept to be written over.
var _rules := PackedFloat64Array()


## Steps every deck by [param delta] and acts on the ones that gave way.
func step(delta: float) -> void:
	if not authoritative or delta <= 0.0:
		return
	var sim := _field()
	if sim == null:
		return
	_rules.resize(8)
	_rules[0] = config.platform_stiffness * maxf(stiffness_scale, 0.01)
	_rules[1] = maxf(config.platform_inertia, 1.0)
	_rules[2] = config.platform_damping
	_rules[3] = config.platform_collapse_lean
	_rules[4] = config.fall_tip_rate
	_rules[5] = gravity
	_rules[6] = config.fall_gravity_scale
	_rules[7] = config.platform_fall_seconds
	var events: PackedInt32Array = sim.call(&"step_all", decks, _rules, delta)  # perf-lint: allow dynamic_call one call a tick for the whole field
	_run_events(events)


## Forgets what stood on every deck the tick before.
func begin_loads() -> void:
	var sim := _field()
	if sim != null:
		sim.call(&"clear_loads", decks)  # perf-lint: allow dynamic_call one call a tick


## Adds one weight to one deck. The game's own weights go through [method load_all] in one call.
func add_load(index: int, at: Vector3, kilos: float, motion: float = 0.0) -> void:
	var sim := _field()
	if sim != null:
		sim.call(&"add_one", decks, index, at, kilos, motion, _load_rules())  # perf-lint: allow dynamic_call tools and suites only


## Loads every deck from the rows gs-sim's [code]GSSimCopter.gather_loads[/code] answered.
func load_all(rows: Array) -> void:  # perf-lint: allow untyped_array five packed kinds
	var sim := _field()
	if sim != null:
		sim.call(&"load_all", decks, rows, _load_rules())  # perf-lint: allow dynamic_call one call a tick


## The native field holding this tick's decks, or null when there are none.
func native_field() -> RefCounted:
	var sim := _field()
	if sim != null:
		sim.call(&"pull", decks)  # perf-lint: allow dynamic_call one call a tick
	return sim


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


func _load_rules() -> PackedFloat64Array:
	return PackedFloat64Array([
		config.platform_motion_gain, config.run_speed, config.platform_load_gain, PROP_REACH,
	])


# The native field with its layout held, or null when there is no deck to run.
func _field() -> RefCounted:
	if decks.is_empty():
		return null
	if not _sim_asked:
		_sim_asked = true
		if GSSim.has(&"decks"):
			_sim = ClassDB.instantiate(GSSim.MODULES[&"decks"])  # perf-lint: allow dynamic_call made once
		if _sim == null:
			push_error("smash-copter: the platforms need gs-sim's decks module")
	if _sim != null and _held_decks != decks.size():
		_hold_layout()
	return _sim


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
