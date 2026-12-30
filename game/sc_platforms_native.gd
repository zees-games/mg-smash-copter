extends "sc_platforms_physics.gd"
## The platforms' tick: gs-sim's [code]GSSimDecks[/code] loads and steps every deck in one call each.
##
## The native class reads and writes the [code]Deck[/code] objects itself, and answers with the decks that
## leant too far, lost their support or left the world. Only those come back here, for the game's rule.

## How far above a deck a loose prop still counts as resting on it, metres.
const PROP_REACH := 1.8
const EVENT_LEANT := 0
const EVENT_UNSUPPORTED := 1

var _sim: RefCounted = GSNativeHooks.make(&"GSSimDecks", "the platforms stand still")


## Steps every deck by [param delta] and acts on the ones that gave way.
func step(delta: float) -> void:
	if _sim != null and authoritative and delta > 0.0:
		_run_events(_sim.step_field(self, delta))


## Forgets what stood on every deck the tick before.
# native-twin: GSSimDecks.clear_loads
func begin_loads() -> void:
	if _sim != null:
		_sim.clear_loads(decks)


## Adds one weight to one deck. The game's own weights go through [method load_all] in one call.
# native-twin: GSSimDecks.add_one
func add_load(index: int, at: Vector3, kilos: float, motion: float = 0.0) -> void:
	if _sim != null:
		_sim.add_one(decks, index, at, kilos, motion, _load_rules())


## Loads every deck from the rows gs-sim's [code]GSSimCopter.gather_loads[/code] answered.
# native-twin: GSSimDecks.load_field
func load_all(rows: Array[Variant]) -> void:
	if _sim != null:
		_sim.load_field(self, rows)


## The native field holding this tick's decks, or null when there are none.
func native_field() -> RefCounted:
	if _sim == null or decks.is_empty():
		return null
	_sim.pull(decks)
	return _sim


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


# Hands the built field's shape over; every build ends here.
func _setup_layout() -> void:
	if _sim == null:
		return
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
	_sim.set_layout(centres, halves, footprints, lips, supports)
