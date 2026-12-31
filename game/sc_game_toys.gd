extends "sc_game_bots.gd"

## Part of [code]sc_game.gd[/code] (split for size): toys, held weapons, choppers and the reactions to props, platforms and deaths. Never used on its own.

## A tick of everybody's guns.
var _turn: RefCounted = GSNativeHooks.make(&"GSSimArmedTurn", "nobody can fire")
## A subclass wrote its own [method weapon_command_for].
var _own_command: bool = not ScNative.is_stock(self, "sc_game.gd", ["weapon_command_for"], "everybody's buttons")


## One tick of everybody's weapons. A shot is resolved by gs-combat, never by the rig: a behaviour reaching into a
## `GSHealth` would be a client deciding who dies.
# native-twin: GSSimArmedTurn.run
func _advance_weapons() -> void:
	if native_loops.sim != null:
		native_loops.sim.advance_weapons(self)


## What a shot does to the toys. A subclass may answer its own, here and in the hooks below: gs-sim calls one only when a
## class overrides it, and does the work itself otherwise.
# native-twin: GSSimArmedTurn.toys
func _shoot_toys(shot: GSShot) -> void:
	if _turn != null and physics != null:
		_turn.toys(toys, shot, physics.layer_mask(&"world"))


## The shooter's confirmed hits of one shot.
# native-twin: GSSimArmedTurn.note
func _note_hits(shooter: ScPlayer, shot: GSShot) -> void:
	if _turn != null:
		_turn.note(self, shooter, shot)


## The field's toys from its decks: a beach ball a little off the middle of every platform (not a bridge), on
## both ends in deck order, which is how a client pairs each with the server's entity. Called after the
## platforms are built: by the round on the server, by LAYOUT on a client.
func build_toys() -> void:
	clear_toys()
	var placements: Array = []
	for index in range(platforms.count()):
		var deck := platforms.deck_at(index)
		if deck == null or deck.is_bridge:
			continue
		# Toward the outer corner the platform leans to under nobody, never the middle: the
		# ball is the first thing to roll when somebody walks out to the edge.
		var off := Vector3(deck.half * 0.45, 0.0, -deck.half * 0.45).rotated(Vector3.UP, float(index) * PI * 0.5)
		var at := deck.centre + off
		placements.append({"toy": "beach_ball", "at": [at.x, at.y, at.z]})
	if toys == null:
		toys = _make_toy_box()
	toys.gravity = config.gravity
	var built := toys.build(placements)
	if not built.ok:
		GSLog.warn(CHANNEL, "the field's toys would not build", {"why": built.error.message})


## The box kept for every field after the first: with [member GSPropBodyBox.reuse_toys] a ball moves to its
## new deck instead of a new body entering the physics space at round start (mg-smash-copter-3).
func _make_toy_box() -> GSPropBodyBox:
	var box := GSPropBodyBox.new()
	box.name = "Toys"
	box.authoritative = authoritative
	box.rules = toy_rules
	box.kill_y = -20.0
	box.reuse_toys = true
	if physics != null:
		box.loose_layer = physics.layer_mask(&"toy")
		box.loose_mask = physics.collision_mask(&"toy")
		box.solid_layer = physics.layer_mask(&"prop")
		box.solid_mask = physics.collision_mask(&"prop")
		box.footprint_layer = physics.layer_mask(&"footprint")
		box.aim_mask = physics.layer_mask(&"world") | physics.layer_mask(&"toy")
	add_child(box)
	var _sounds := box.sound.connect(func(id: StringName, at: Vector3, strength: float) -> void: toy_sound.emit(id, at, strength))
	return box


## The old field's toys are about to be rebuilt: the bridge releases their entities (or unpairs its mirrors)
## now. The box and its toys stay until [method build_toys] moves them home or frees them.
func clear_toys() -> void:
	if toys == null:
		return
	toys_clearing.emit()


## A toy made a sound, on whichever end draws it.
signal toy_sound(id: StringName, at: Vector3, strength: float)


## Everybody against the toys, after they moved: a walk into a ball sends it on. Server side.
func _advance_toys(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.advance_toys(self, delta)


## A player's movement command as a weapon command: fire, alt-fire and reload are the movement command's three spare
## buttons; the slot is this game's own input message. A subclass may answer its own.
# native-twin: GSSimArmedTurn.command
func weapon_command_for(player: ScPlayer) -> GSWeaponCommand:
	return _turn.command(player) if _turn != null else player.weapon_command


## Turns each pilot's keys into a chopper's controls, and drops what they asked to drop.
func _fly_choppers(delta: float) -> void:
	if native_loops.sim != null:
		native_loops.sim.fly_choppers(self, delta)


## The pilot's trigger, which drops a prop rather than firing anything: a chopper that only flies is a sightseeing
## tour, and one that can put a crate on somebody's platform is a second cannon with a person aiming it, which has
## to be overhead and so can be seen coming.
func _on_drop_asked(copter: GSVehicleInstance, _player: ScPlayer) -> void:
	if native_loops.sim != null:
		native_loops.sim.drop_chopper(self, copter)


func _on_player_died(player: ScPlayer, damage: GSDamage) -> void:
	# One dictionary read of the reverse index [GSEntityTable] keeps, instead of walking every player comparing
	# ints, on every death. An attacker of 0 is gs-combat's "the world" (a fall, a crate, a barrel nobody set off),
	# for which the table returns an empty key.
	var by := entities.key_for_id(damage.attacker)
	var why: StringName = damage.context.get("why", DIED_SHOT)

	# Before gs-match hears of it, and the order is the reason: `report_kill` can END the round synchronously (the
	# last of a side going is an elimination), dropping the phase to IDLE and filing the numbers, so a kill counted
	# after that is in no phase and no round. The winning shot of every showdown was missing.
	if spectate != null and authoritative:
		spectate.on_died(
			player.player_id, by, why == DIED_FELL,
			damage.point if damage.point != Vector3.ZERO else player.global_position,
			config.deck_height, _tick
		)

	if progress != null:
		progress.report_kill(damage.attacker, player.entity_id, String(damage.weapon_id if damage.weapon_id != &"" else damage.type.id))
		progress.on_died(
			player.player_id, by, why == DIED_FELL,
			phase == Phase.HANDOVER or phase == Phase.SHOWDOWN
		)

	# [b]Only a player is reported to gs-match.[/b] Anything registered with gs-combat arrives at this
	# handler looking the same, and a scoreboard row filed against a falling crate is a row nobody can
	# explain. The kind is in the id, which is what gs-entity's whole layout is for.
	if match_node != null and GSEntity.is_kind(player.entity_id, GSEntity.KIND_PLAYER):
		match_node.report_kill(
			String(by), String(player.player_id), why, _tick
		)

	# How the body falls, picked once, here, and carried on DEATH to every client.
	if authoritative:
		player.death = decide_death(player, damage)

	player_died.emit(player.player_id, by, why, damage.weapon_id)
	GSLog.debug(CHANNEL, "player died", {
		"id": String(player.player_id), "by": String(by), "why": String(why),
	})


## Where chopper [param index] is parked on [param on_layout]: the middle of the platform the layout names for the
## first ([member ScLayouts.Layout.chopper_cell], a bridge's middle when [member
## ScLayouts.Layout.chopper_on_bridge]), the arena's ordinary pads for the rest.
func chopper_pad_on(on_layout: ScLayouts.Layout, index: int) -> Vector3:
	if on_layout != null and index == 0 and on_layout.chopper_cell.x >= 0:
		for i in range(platforms.count()):
			var deck := platforms.deck_at(i)

			if deck.is_bridge == on_layout.chopper_on_bridge \
					and deck.column == on_layout.chopper_cell.x \
					and deck.row == on_layout.chopper_cell.y:
				return Vector3(deck.centre.x, config.deck_height + config.chopper_pad_height,
					deck.centre.z)

	return arena.chopper_pad(index, config.chopper_count)


func _place_choppers() -> void:
	if not config.chopper_enabled or layout == null or not layout.with_chopper:
		return

	for index in range(config.chopper_count):
		var at := chopper_pad_on(layout, index)
		var copter := vehicles.spawn(ScContent.COPTER, at, ScContent.WORLD_OWNER)

		if copter == null:
			GSLog.warn(CHANNEL, "a chopper could not be spawned", {"index": index})
			continue

		_copter_ids.append(copter.instance_id)
		_copter_drop[copter.instance_id] = 0.0

		copter.meta[ScCopter.META_CEILING] = config.deck_height + config.chopper_ceiling
		copter.meta[ScCopter.META_CYCLIC] = Vector2.ZERO

		var chassis := copter.chassis as ScCopter

		if chassis != null:
			chassis.lift_ratio = config.chopper_lift
			chassis.gravity = config.gravity * maxf(active.gravity_scale, 0.05)

		var body := copter.body()

		if body != null:
			body.set_meta(ScPlayer.META_CARRIER, true)

		if body != null and physics != null:
			var applied := physics.apply_to(body, &"vehicle")

			if not applied.ok:
				GSLog.warn(CHANNEL, "a chopper could not be put on its layer", {
					"why": applied.error.message,
				})


func _set_phase(to: int) -> void:
	if phase == to:
		return

	phase = to
	phase_changed.emit(to)
	GSLog.debug(CHANNEL, "the round changed phase", {"phase": Phase.keys()[to]})
