extends "sc_net_bridge_events.gd"

const ScLayouts := preload("../sc_layouts.gd")

## Part of [code]sc_net_bridge.gd[/code] (split for size): the client half: applying layouts, platforms, seats and the clock. Never used on its own.


func client_tick(tick: int, command: GSFpsCommand, slot: int = 0, aim: bool = false) -> void:
	if _sim != null:
		_sim.client_tick(self, tick, command, slot, aim)


## Puts the whole client (world, every controller and the ENGINE) on the server's rate. The engine matters: at 60
## against 128 the clock ran correct ticks in bursts of two and three and the camera's apparent speed swung 47%,
## eight times a second. A server never calls this: its rate is `sv_tickrate`.
func _adopt_tick_rate(rate: int) -> void:
	if net == null or net.is_server or game == null or rate <= 0 or rate == game.tick_rate:
		return

	var before := game.tick_rate

	if not game.set_tick_rate(rate):
		return

	net.config.tick_rate = game.tick_rate
	# The LIVE one, which is built from the config back at `setup()` and is therefore not
	# updated by writing the config alone.
	net.clock.tick_rate = game.tick_rate
	# gs-net API 7 has GSNetClock.adopt_tick_rate(), which also raises the engine's step cap to
	# a quarter second of ticks, so a slow-frame client keeps up with the server. A shell built
	# before it gets the same rule here; remove this branch when the oldest shell is API 7.
	if GSAddonApi.build_level("gs_net") >= 7:
		GSNetClock.adopt_tick_rate(game.tick_rate)
	else:
		Engine.max_physics_steps_per_frame = maxi(Engine.max_physics_steps_per_frame, ceili(0.25 * float(game.tick_rate)))
		Engine.physics_ticks_per_second = game.tick_rate

	GSLog.info(CHANNEL, "adopted the server's tick rate", {
		"was": before, "now": game.tick_rate, "engine": Engine.physics_ticks_per_second,
	})


## Client, on TOYS: a mirror for every id at once, under the holder, whether this end's toys for the field exist yet
## or not. A client must know every entity a snapshot carries, since gs-net stops reading at the first it does not
## know, which froze every player after a missing toy mirror. Paired with its toy by index once both exist.
func _apply_toys(told: Dictionary) -> void:
	if net == null or net.is_server:
		return
	_release_toys()
	if _toy_holder == null:
		_toy_holder = Node3D.new()
		_toy_holder.name = "ToyMirrors"
		add_child(_toy_holder)
	_toys_map = told["map_id"]
	for id in (told["ids"] as PackedInt64Array):
		var _mirror := _toy_entity(null, _toy_holder, int(id))
	_pair_pending_toys()


# hot-script: hook round layout change only
func _apply_layout(reader: GSNetReader) -> void:
	var described := ScEvents.read_layout(reader)

	if not bool(described["ok"]) or game.platforms == null:
		return

	# Which layout this is, for what a client decides by name (the flashlight rule, the round card).
	game.layout = ScLayouts.by_id(game.config, described["layout_id"])
	game.config.columns = maxi(int(described["columns"]), 1)
	game.config.rows = maxi(int(described["rows"]), 1)
	game.config.column_pitch = float(described["column_pitch"])
	game.config.row_pitch = float(described["row_pitch"])
	game.config.platform_size = float(described["platform_size"])
	game.config.deck_height = float(described["deck_height"])

	# Let go of the old field BEFORE building the new one: a client's platform behaviour and identity are CHILDREN
	# of its body, so rebuilding frees them and a leftover registry entry makes gs-net read a freed node every
	# snapshot. The server has `world_clearing`; a client is told, so it happens here.
	_forget_platforms()

	game.platforms.build_cells(
		described["cells"],
		float(described["pitch_scale"]),
		float(described["stiffness_scale"]),
		game.physics,
		float(described.get("row_pitch_scale", 1.0)),
		float(described.get("row_shift", 0.0))
	)

	# The arena is derived from the same numbers, so it is rebuilt with them. A client whose floor, tube and
	# corners were laid out for a different platform field would have a cannon that fires out of the side of a
	# tube and corners that are not where the survivors arrive.
	if game.arena != null:
		game.arena.build()

	# The field's toys, placed from the decks just built, and handed to their mirrors.
	game.build_toys()
	_pair_pending_toys()


## Unregisters every platform this end is mirroring. Client side; see [method _apply_layout].
func _forget_platforms() -> void:
	for net_id in _bodies.keys():
		var behaviour: Variant = _bodies[net_id]

		# Freed with the scene on a disconnect; see `_apply_prop_gone`.
		if not is_instance_valid(behaviour):
			_bodies.erase(net_id)
			continue

		if not (behaviour is ScPlatformNet):
			continue

		_bodies.erase(net_id)

		if net != null:
			net.registry.unregister(int(net_id))


func _apply_platform(reader: GSNetReader) -> void:
	var told := ScEvents.read_platform(reader)

	if not bool(told["ok"]) or game.platforms == null:
		return

	var net_id := int(told["net_id"])
	var index := int(told["index"])

	if _bodies.has(net_id):
		return

	var deck := game.platforms.deck_at(index)

	if deck == null or deck.body == null:
		# Not an error: a client that has not yet been told this round's layout is one that
		# will be, and the platform entity will be announced again on the next round. Drawn
		# nothing rather than guessed at.
		GSLog.debug(CHANNEL, "a platform arrived before the field it belongs to", {
			"index": index,
		})
		return

	var behaviour := ScPlatformNet.new()
	behaviour.name = "Net"
	behaviour.index = index
	behaviour.platforms = game.platforms
	deck.body.add_child(behaviour)

	var identity := GSNetIdentity.new()
	identity.name = "Identity"
	identity.owner_peer_id = 0
	identity.authority = GSNetIdentity.Authority.SERVER
	identity.always_relevant = true
	deck.body.add_child(identity)

	var registered: GSResult = net.registry.register(identity, net_id, net.clock.tick, net.config)

	if not registered.ok:
		GSLog.warn(CHANNEL, "could not mirror a platform", {"error": str(registered.error)})
		return

	_bodies[net_id] = behaviour
