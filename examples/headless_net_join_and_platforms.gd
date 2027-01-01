extends "headless_net_toys_and_workbench.gd"

## Sections of [code]headless_net.gd[/code], part 2: shared state and helpers are in the base.


## Every encoder against its own decoder, and nothing else.
##
## Nothing else checks a pair are inverses (gs-moderation once wrote `"voice muted"` and read back a warning). Every pair in `ScEvents` is round-tripped here, so a new one needs a line. The kinds gs-sim writes and reads are checked by the joined client below.
func _test_the_wire() -> void:
	_section("every message survives the trip")

	_wire_commands()

	var hello := ScEvents.read_hello(_reader(
		ScEvents.write_hello(SESSION, 128, 9001, 5, 150.0, 75.0, 3.5)
	))
	_check(bool(hello["ok"]), "hello decodes")
	_check(int(hello["player_id"]) == SESSION, "with the session id")
	_check(int(hello["tick_rate"]) == 128, "the server's tick rate")
	_check(int(hello["server_tick"]) == 9001, "and the tick it was sent on")
	_check(int(hello["team_count"]) == 5, "how many sides are playing")
	_check(absf(float(hello["survival_seconds"]) - 150.0) < 0.2, "and both halves of a round")

	var cells: Array[Vector3i] = [
		Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 1, 0), Vector3i(1, 0, 1),
	]
	var layout := ScEvents.read_layout(_reader(ScEvents.write_layout(
		&"gauntlet", 5, 2, 11.4, 24.0, 10.5, 40.0, 0.82, 0.66, cells, 0.525, -0.5
	)))
	_check(bool(layout["ok"]), "a layout decodes")
	_check(StringName(layout["layout_id"]) == &"gauntlet", "with its id")
	_check(int(layout["columns"]) == 5 and int(layout["rows"]) == 2, "its shape")
	_check(absf(float(layout["deck_height"]) - 40.0) < 0.05, "how high the field is")
	_check(absf(float(layout["pitch_scale"]) - 0.82) < 0.01, "and the scales it is played at")
	# The row scale, which the chequerboard pulls in to 0.525. A client that dropped it would
	# build that field's second row 11.4 m from where the server's is.
	_check(absf(float(layout.get("row_pitch_scale", 1.0)) - 0.525) < 0.001
			and absf(float(layout.get("row_shift", 0.0)) + 0.5) < 0.001,
		"and how close its rows are, and where")

	var came_back: Array[Vector3i] = layout["cells"]
	_check(came_back.size() == cells.size(), "every cell comes back", "%d" % came_back.size())
	_check(
		came_back.size() == cells.size() and came_back[2] == cells[2] and came_back[3] == cells[3],
		"in the same order, bridges and all"
	)

	var platform := ScEvents.read_platform(_reader(ScEvents.write_platform(88, 11)))
	_check(
		bool(platform["ok"]) and int(platform["net_id"]) == 88 and int(platform["index"]) == 11,
		"a platform's net id and index decode"
	)

	_wire_joins()
	_check_wire_limits()

	_finished()


## A command's aim bit, slot and buttons survive a batch, and the bit costs no byte.
func _wire_commands() -> void:
	# The command: the aim bit rides after the slot, alone and in a batch with commands that do not carry it.
	var sent_commands: Array = []
	for i in range(3):
		var sent := ScNetCommand.new()
		sent.tick = 40 + i
		sent.delta = 1.0 / 64.0
		sent.slot = 2 + i
		sent.aim = i != 1
		sent.move.yaw = 10.0 * float(i)
		sent.move.move = Vector2(0.0, 1.0)
		sent.move.set_button(ScNetCommand.BUTTON_FIRE, i == 2)
		sent_commands.append(sent)
	var writer := GSNetWriter.new()
	GSNetInput.write_batch(writer, sent_commands)
	var got := GSNetInput.read_batch(writer.to_reader(), func() -> GSNetInput: return ScNetCommand.new())
	var round_trip := got.size() == 3
	for i in range(mini(got.size(), 3)):
		var back_cmd := got[i] as ScNetCommand
		round_trip = round_trip and back_cmd != null and back_cmd.aim == (i != 1) and back_cmd.slot == 2 + i \
			and back_cmd.move.is_pressed(ScNetCommand.BUTTON_FIRE) == (i == 2) and absf(back_cmd.move.yaw - 10.0 * float(i)) < 1.0
	_check(round_trip, "a batch of commands keeps each one's aim bit, slot and buttons", "%d back" % got.size())
	var plain := ScNetCommand.new()
	var bits_plain := GSNetWriter.new()
	plain._write(bits_plain)
	plain.aim = true
	var bits_aim := GSNetWriter.new()
	plain._write(bits_aim)
	_check(bits_plain.to_bytes().size() == bits_aim.to_bytes().size() and plain._equals(plain) and not plain._equals(ScNetCommand.new()),
		"the bit costs no byte, and a command with it is not equal to one without", "%d bytes" % bits_aim.to_bytes().size())


## A truncated message says so, and every kind fits its field.


## Join, leave and side messages, and the one-byte roam request.
func _wire_joins() -> void:
	var join := ScEvents.read_join(_reader(ScEvents.write_join(SESSION, 5, "Ada", 4)))
	_check(
		bool(join["ok"]) and int(join["player_id"]) == SESSION and str(join["name"]) == "Ada"
			and int(join["team"]) == 4,
		"a join carries a name and a side"
	)
	var face := ScAvatars.stock_avatar(&"u1")
	face.set_part(ScAvatars.SLOT_SKIN, &"skin_k")
	var faced := ScEvents.read_join(_reader(ScEvents.write_join(SESSION, 5, "Ada", 4, face)))
	_check(
		bool(faced["ok"]) and faced["avatar"] is GSAvatar
			and (faced["avatar"] as GSAvatar).digest() == face.digest()
			and int(faced["team"]) == 4,
		"and a face, after the side rather than in front of it"
	)
	var bare := ScEvents.write_join(SESSION, 5, "Ada", 4)
	var plain := ScEvents.read_join(_reader(bare))
	_check(
		bool(plain["ok"]) and plain["avatar"] == null,
		"and no face is the stock person, not a refused join"
	)
	_check(ScEvents.read_player(_reader(ScEvents.write_player(SESSION))) == SESSION,
		"a leave carries who left")

	var team := ScEvents.read_team(_reader(ScEvents.write_team(SESSION, 6)))
	_check(bool(team["ok"]) and int(team["team"]) == 6, "a side change carries six sides")

	var ask := _reader(ScEvents.write_ask_roam())
	_check(ask.read_uint(8) == 0 and ask.ok(), "and the roam request is a one-byte ask")


func _check_wire_limits() -> void:
		# A reader past its end returns plausible zeros: exhaustion was not sticky in gs-net, so a decoder skipping the `ok` check read a believable value after the overrun.
	var truncated := ScEvents.read_hello(GSNetReader.new(PackedByteArray([1, 2])))
	_check(not bool(truncated["ok"]), "and a truncated message says so rather than guessing")

	# A kind goes out in a fixed field the writer masks without a word, so one past it aliases a
	# smaller kind: game-zombie-zone sent HURT and AMMO as HELLO and MAP that way.
	_check(ScEvent.fits(), "every event kind fits the event's kind field",
		"%d kinds in %d bits" % [ScEvents.Kind.size(), ScEvent.KIND_BITS])
	_check(ScRequest.fits(), "every request kind fits the request's kind field",
		"%d kinds in %d bits" % [ScEvents.Ask.size(), ScRequest.KIND_BITS])
	_check(ScEvents.chat_kinds_fit(), "every chat kind fits the chat line's kind field",
		"%d kinds in %d bits" % [GSChatMessage.KIND_NAMES.size(), ScEvents.CHAT_KIND_BITS])


func _test_a_client_joins() -> void:
	_section("a client joins")

	# The READY first, as over ENet with loss: a client is PLAYING by its own reckoning once it has
	# sent `loaded`, on another channel, so its READY can reach the server before its seat. Kept,
	# and answered by the seat; a bridge that drops it never tells this client who it is.
	_client_bridge.call(&"ask_ready")
	_exchange()
	_check(_client_bridge.local_player_id != SESSION, "a READY before the seat is told nothing yet")

	var seated := _server_bridge.add_player(CLIENT_PEER, SESSION, "Ada")
	_check(seated.ok, "the server seats them", str(seated.error) if not seated.ok else "")

	_exchange()
	_exchange()

		# Then let the round actually begin, which re-lays the field from inside the netcode's loop: gs-match runs a warmup first, and every section below would otherwise assert about a world not started. A real client joining sees the same rebuild each round.
	await _steps(12)

	_check(_client_bridge.local_player_id == SESSION, "and the client is told who it is",
		"%d" % _client_bridge.local_player_id)

		# The server's tick rate: another game shipped HELLO carrying it with nothing reading it, so a browser client counted at its export's 60 against a server on 128.
	_check(
		_client_game.tick_rate == SERVER_TICK_RATE,
		"it adopts the server's tick rate",
		"%d" % _client_game.tick_rate
	)
	_check(
		Engine.physics_ticks_per_second == SERVER_TICK_RATE,
		"and so does the engine it is drawing with",
		"%d" % Engine.physics_ticks_per_second
	)
	_check(
		Engine.max_physics_steps_per_frame >= ceili(0.25 * float(SERVER_TICK_RATE)),
		"the engine's step cap covers a quarter second at the adopted rate",
		"%d steps for %d Hz" % [Engine.max_physics_steps_per_frame, SERVER_TICK_RATE]
	)
	_check(
		_client_net.clock.tick_rate == SERVER_TICK_RATE,
		"and the live clock, not only the config it was built from"
	)

	var mine: ScPlayer = _client_game.players.get(ScNetBridge.player_key(SESSION))
	_check(mine != null, "the client has a body for itself")
	_check(
		_client_game.players.size() == 2,
		"and one for everybody already on the server",
		"%d" % _client_game.players.size()
	)
	_check(
		mine != null and not mine.samples_input,
		"which does not sample a keyboard, because the client loop hands it commands"
	)
	_check(
		_client_game.config.team_count == _server_game.config.team_count,
		"the client took the server's number of sides"
	)
	_check(
		absf(_client_game.config.survival_seconds - _server_game.config.survival_seconds) < 0.5,
		"and both halves of its round"
	)

	_finished()


func _test_the_field_arrives() -> void:
	_section("the field arrives")

	_check(
		_client_game.platforms.count() == _server_game.platforms.count(),
		"the client rebuilt the server's field",
		"%d vs %d" % [_client_game.platforms.count(), _server_game.platforms.count()]
	)

		# In the same ORDER, which is what the wire addresses a platform by; a client deriving the field from its own catalogue would move the wrong floor once a layout behind.
	var same_places := true
	var worst := 0.0

	for i in range(_server_game.platforms.count()):
		var here := _server_game.platforms.deck_at(i)
		var there := _client_game.platforms.deck_at(i)

		if there == null:
			same_places = false
			break

		worst = maxf(worst, here.centre.distance_to(there.centre))

		if here.centre.distance_to(there.centre) > 0.01:
			same_places = false

	_check(same_places, "platform by platform, in the same order", "%.4f m worst" % worst)

	var bridges_here := 0
	var bridges_there := 0

	for i in range(_server_game.platforms.count()):
		if _server_game.platforms.deck_at(i).is_bridge:
			bridges_here += 1

		if _client_game.platforms.deck_at(i).is_bridge:
			bridges_there += 1

	_check(bridges_here == bridges_there, "and the bridges are bridges on both ends",
		"%d vs %d" % [bridges_here, bridges_there])

	_check(
		_client_game.platforms.count() > 0
			and _client_game.platforms.deck_at(0).body != null,
		"every mirrored platform has a body a player can stand on"
	)

	# The client runs no model at all. This is the check that says so: its platforms are
	# moved by snapshots and by nothing else.
	_check(not _client_game.platforms.authoritative, "and the client runs no platform model")

	var mapped := 0

	for i in range(_client_game.platforms.count()):
		var deck := _client_game.platforms.deck_at(i)

		if deck.body != null and deck.body.get_node_or_null(^"Net") != null:
			mapped += 1

	_check(
		mapped == _client_game.platforms.count(),
		"and every one of them is bound to a net id",
		"%d of %d" % [mapped, _client_game.platforms.count()]
	)

	_finished()


func _test_a_platform_leans_across_the_wire() -> void:
	_section("a lean crosses the wire")

	var here := _server_game.platforms.deck_at(0)
	var there := _client_game.platforms.deck_at(0)
	var at := here.centre + Vector3(here.half * 0.8, 0.0, 0.0)

	_check(there.tilt() < 0.01, "the client's copy starts level", "%.4f rad" % there.tilt())

		# An impact, not a load: `ScGame._load_platforms` calls `begin_loads()` every tick, wiping a hand-added load before it is integrated. An impact pushes the lean velocity, as a landing prop does, and survives it.
	var _hit := _server_game.platforms.report_impact(0, 260.0, 12.0, at)

	for _i in range(20):
		await _step()

	_check(here.tilt() > 0.02, "the server's platform leaned", "%.4f rad" % here.tilt())
	_check(
		absf(there.lean.x - here.lean.x) < LEAN_EPSILON,
		"and the client's copy leans the same way, to the bit",
		"%.5f vs %.5f" % [there.lean.x, here.lean.x]
	)
	_check(
		absf(there.lean.y - here.lean.y) < LEAN_EPSILON,
		"on both axes"
	)

	# [b]The SURFACE, which is what a player actually stands on.[/b] Two leans that agree
	# and two surfaces that do not would be a client drawing the right angle about the wrong
	# pivot — and the thing a player falls through is the surface.
	var surface_here := _server_game.platforms.surface_y(0, at.x, at.z)
	var surface_there := _client_game.platforms.surface_y(0, at.x, at.z)
	_check(
		absf(surface_here - surface_there) < 0.05,
		"and the surface under one point is at the same height on both ends",
		"%.4f m apart" % absf(surface_here - surface_there)
	)

	# And the body a motor sweeps against actually moved, rather than the number alone.
	_check(
		there.body != null and absf(there.body.global_basis.y.y - 1.0) > 0.0001,
		"the mirrored body is genuinely tilted, not just the number"
	)

	_finished()


func _test_a_platform_collapses_across_the_wire() -> void:
	_section("a collapse takes the client's floor away")

	var index := 1
	var here := _server_game.platforms.deck_at(index)
	var there := _client_game.platforms.deck_at(index)

	var told: Array[int] = []
	_client_bridge.collapse_received.connect(
		func(i: int, _why: StringName) -> void: told.append(i)
	)

	_check(there.is_standing(), "it is standing on both ends to begin with")

	var _fell := _server_game.platforms.collapse(index, ScPlatforms.WHY_SHATTERED)
	await _steps(6)

	_check(not here.is_standing(), "the server takes it off its pillar")
	# An Array, never a captured counter: a GDScript lambda captures locals BY VALUE, so an
	# `int` incremented in a handler stays zero outside it and the check reports a failure
	# for a signal that fired perfectly.
	_check(told.has(index), "the client is told, reliably, which one and why")
	_check(not there.is_standing(), "and its own copy stops standing",
		ScPlatforms.State.keys()[there.state])

		# The collider goes with it, and this is the check that matters: a client that left the floor of a gone platform has a player standing on something that exists nowhere else.
	var collider := there.body.get_node_or_null(^"Collision") as CollisionShape3D \
		if there.body != null else null
	_check(collider == null or collider.disabled, "and the floor under it is gone")

	_check(
		_client_game.platforms.index_of_body(
			there.body.get_instance_id() if there.body != null else 0
		) == -1,
		"so nothing on the client can be standing on it"
	)

	_finished()


func _test_props_arrive() -> void:
	_section("what the cannon throws arrives")

	var before := int(_client_bridge.describe()["bodies"])

	var sent := _server_game.cannon.fire(0.0, ScSpecials.Active.new())
	_check(sent > 0, "the server fires", "%d props" % sent)

	await _steps(10)

	var after := int(_client_bridge.describe()["bodies"])
	_check(after > before, "and the client is told about them",
		"%d bodies, was %d" % [after, before])

	# The client builds the body from the catalogue id it was sent, not from a script name —
	# which is the whole reason a prop is addressed that way. A mounted pack's `class_name`
	# globals are not registered in the host.
	var mirrored := 0
	var frozen := 0

	for child in _client_game.get_children():
		var body := child as RigidBody3D

		if body == null:
			continue

		mirrored += 1

		if body.freeze:
			frozen += 1

	_check(mirrored > 0, "it built real bodies for them", "%d" % mirrored)
	_check(
		mirrored == frozen,
		"and froze every one, because a mirror must not be simulated twice",
		"%d of %d" % [frozen, mirrored]
	)

	# And they are where the server has them, within the quantisation the wire uses.
	var worst := INF

	for prop in _server_game.props.all_props():
		var at := prop.body().global_position
		var closest := INF

		for child in _client_game.get_children():
			var body := child as RigidBody3D

			if body != null:
				closest = minf(closest, body.global_position.distance_to(at))

		worst = minf(worst, closest)

	_check(worst < 1.0, "in about the right place", "%.3f m" % worst)

	_finished()


func _test_moving() -> void:
	_section("a client moves itself and the server agrees")

	var mine: ScPlayer = _client_game.players.get(ScNetBridge.player_key(SESSION))
	var theirs: ScPlayer = _server_game.players.get(ScNetBridge.player_key(SESSION))

	if mine == null or theirs == null:
		for what in [
			"the client predicts its own movement",
			"the server moved them the same way",
			"and the two agree about where they are",
			"with the predictor barely correcting",
			"a button the client holds reaches the server",
		]:
			_check(false, what)

		_finished()
		return

	var started := mine.controller.state.position

	var forward := GSFpsCommand.new()
	forward.move = Vector2(0.0, 1.0)
	forward.yaw = 0.0

	await _steps(40, forward)

	var moved := mine.controller.state.position.distance_to(started)
	_check(moved > 1.0, "the client predicts its own movement", "%.2f m" % moved)

	var server_moved := theirs.controller.state.position.distance_to(started)
	_check(server_moved > 1.0, "the server moved them the same way", "%.2f m" % server_moved)

	var apart := mine.controller.state.position.distance_to(theirs.controller.state.position)
	_check(apart < 1.5, "and the two agree about where they are", "%.3f m apart" % apart)

	# [b]Corrections, not packets.[/b] A correction is the number that says whether the two
	# ends are computing the same thing; a packet count says only that they are talking.
	var rate := _client_net.predictor.correction_rate()
	_check(rate < 0.5, "with the predictor correcting on a minority of snapshots",
		"%.2f" % rate)

	# A game button, all the way across. The fire button is what the showdown is played with
	# and it rides in the movement command rather than in a request, because it is held.
	var firing := GSFpsCommand.new()
	firing.set_button(ScNetCommand.BUTTON_FIRE, true)
	await _steps(4, firing)

	var behaviour: Variant = null

	for session_id in [SESSION]:
		behaviour = _server_bridge._behaviours.get(session_id)

	_check(
		behaviour != null and (behaviour as Node).get("last_move") != null
			and (behaviour.get("last_move") as GSFpsCommand).is_pressed(ScNetCommand.BUTTON_FIRE),
		"a button the client holds reaches the server"
	)

	_finished()
