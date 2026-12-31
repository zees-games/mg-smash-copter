extends "sc_game_toys.gd"

## Part of [code]sc_game.gd[/code] (split for size): special rounds, wind, quakes, platform loads, props landing and falls. Never used on its own.

const NOBODY: Array[Variant] = []


func _clear_world() -> void:
	clear_toys()

	for prop in props.all_props():
		cannon.forget(prop.instance_id)
		var _gone := props.remove(prop.instance_id, GSPropSpawner.REASON_CLEANUP)

	_prop_velocity.clear()

	for instance_id in _copter_ids:
		var copter := vehicles.get_vehicle(instance_id)

		if copter == null:
			continue

		# Riders out before the machine goes: `GSVehicleRide` holds its own index and does not watch the spawner,
		# so a chopper removed under somebody leaves them "already in a vehicle" for good. `occupants` is keyed by
		# SEAT and valued by RIDER, and `exit` wants the rider, not the seat name.
		for rider_id: StringName in copter.occupants.values():
			var _out := ride.exit(copter, rider_id, true)

		var _removed := vehicles.remove(instance_id)

	_copter_ids.clear()
	_copter_drop.clear()


func _roll_round_special() -> void:
	_special_until.clear()
	_round_special = &""
	_last_special_tick = _tick

	if not config.specials_enabled:
		_refold()
		return

	var stream := random.stream(&"specials")

	if stream.next_range_f(0.0, 100.0) >= config.special_round_chance:
		_refold()
		return

	var special := ScSpecials.pick(config, stream)

	if special == null:
		_refold()
		return

	_round_special = special.id
	_refold()

	special_changed.emit(special.id, true, special.blurb)
	GSLog.info(CHANNEL, "this round is a special", {"special": String(special.id)})


func _on_specials_over(ids: Array[Variant]) -> void:
	for id: StringName in ids:
		var special := ScSpecials.by_id(id)
		special_changed.emit(id, false, special.display_name if special != null else "")


## Mid-round specials: when one starts, and when the running ones stop.
func _advance_specials(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.specials(self, delta)


func _may_roll_mid_round() -> bool:
	return native_loops.sim != null and native_loops.sim.roll_special(self)


## Recomputes what is in force and puts it on everything that reads it. [b]One place, and everything
## downstream is told rather than asking.[/b] The alternative is every consumer folding the list itself, which
## is five copies of the same loop and five chances for one of them to miss a special that started this tick.
func _refold() -> void:
	active = ScSpecials.Active.new()

	if _round_special != &"":
		var round_one := ScSpecials.by_id(_round_special)

		if round_one != null:
			active.fold(round_one)

	for id: StringName in _special_until:
		var special := ScSpecials.by_id(id)

		if special != null:
			active.fold(special)

	_apply_gravity()

	platforms.stiffness_scale = layout.stiffness_scale * active.stiffness_scale if layout != null \
		else active.stiffness_scale
	platforms.grip = config.platform_grip * active.grip_scale
	platforms.gravity = config.gravity * maxf(active.gravity_scale, 0.05)

	for id: StringName in players:
		(players[id] as ScPlayer).retune(active)

	for instance_id in _copter_ids:
		var copter := vehicles.get_vehicle(instance_id)
		var chassis := copter.chassis as ScCopter if copter != null else null

		if chassis != null:
			chassis.gravity = config.gravity * maxf(active.gravity_scale, 0.05)


func _clear_specials() -> void:
	_special_until.clear()
	_round_special = &""
	_refold()


## Which way the wind blows this round. Drawn once, so it is a fact about the round.
func _draw_wind_heading() -> Vector3:
	var angle := random.stream(&"weather").next_range_f(0.0, TAU)
	return Vector3(cos(angle), 0.0, sin(angle))


## Pushes everything loose the way the wind is going: props and players, not the platforms (bolted to a pillar, they
## feel it as what they push). An acceleration rather than a force, so a crate and a monolith drift at the same
## rate, as wind does.
func _apply_wind(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.apply_wind(self, delta)


func _advance_quake(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.quake(self, delta)


## Tells every platform what is standing on it this tick, gathered here rather than pushed by each thing, because
## the model needs one consistent set: what tips a platform is the sum, and the sum has to be taken between one step
## and the next, not by whichever arrived last.
func _load_platforms() -> void:
	if native_loops.sim != null:
		native_loops.sim.load_platforms(self)


## Watches everything in the air for the moment it stops being in the air: a velocity drop rather than a contact
## signal, because an impulse is not readable in `linear_velocity` until its step has run. It needs no contact
## monitoring and a headless suite can drive it by hand.
func _watch_props(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.watch_props(self, delta)


## Something arrived. What it hit, and what that cost.
func _land(prop: GSPropInstance, at: Vector3, speed: float, _delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.land(self, prop, at, speed)


## Who was standing where that landed, hurt in proportion to the momentum: a crate at terminal velocity is a bruise
## and the tier-four prop is not survivable, the same ordering the platforms are hurt in and the reason the tiers
## can be read off the sky.
func _crush_nearby(at: Vector3, impulse: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.crush_nearby(self, at, impulse)


func _watch_falls() -> void:
	if native_loops.sim != null:
		native_loops.sim.watch_falls(self)


## A rider falls with the machine; skipping riders made the floor survivable. A rider's own position is where they
## boarded, so measure the MACHINE: within [constant COPTER_FLOOR_CLEARANCE] of the floor has reached it (its origin
## rests that far up on its skids). Out of the seat first, or [method _clear_world] exits somebody not there.
func _watch_rider_fall(player: ScPlayer) -> void:
	var aboard := vehicles.get_vehicle(ride.vehicle_id_of(player.player_id))
	var body := aboard.body() if aboard != null else null

	if body == null or body.global_position.y > config.kill_height + COPTER_FLOOR_CLEARANCE:
		return

	var at := body.global_position
	var _out := ride.exit(aboard, player.player_id, true)

	_kill_by_fall(player, at)


func _kill_by_fall(player: ScPlayer, at: Vector3) -> void:
	var damage := GSDamage.make(0, player.entity_id, player.health.max_health * 4.0, null)
	damage.point = at
	damage.direction = Vector3.DOWN
	damage.tick = _tick
	damage.context = {"why": DIED_FELL}

	var _applied := combat.apply_damage(damage)
