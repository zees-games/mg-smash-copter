extends "sc_net_bridge_repl.gd"

## Part of [code]sc_net_bridge.gd[/code] (split for size): the server half: reactions to the world, chat, requests and the tick. Never used on its own.


## Somebody the world drives itself: a stand-in, or a test's player. [b]The same entity a peer gets, with a
## peer id of zero.[/b] A bot is replicated, scored and crushed exactly like a person — what it does not have
## is a socket — and that is the whole of the difference.
func add_bot(display_name: String, team: int = 0) -> ScPlayer:
	if net == null or not net.is_server or game == null:
		return null

	var session_id := _next_bot_session
	_next_bot_session += 1

	var player := game.add_player(player_key(session_id), display_name, team)

	if player == null:
		return null

	player.is_bot = true
	return player


func _on_player_added(id: StringName) -> void:
	if net == null or not net.is_server:
		return

	var session_id := session_of(id)

	if _behaviours.has(session_id):
		return

	# Every id on the wire is `u<session>`, and anything else parses back to zero: a player called `bot` would
	# replicate under session 0, which is also gs-net's broadcast address, and a second would replace the first
	# here. Refused with a line, else one stand-in plays and the other stands still for ever.
	if player_key(session_id) != id:
		GSLog.warn(CHANNEL, "a player whose id is not a session key is not replicated", {
			"id": String(id), "hint": "use add_bot() or ScNetBridge.player_key()",
		})
		return

	var player: ScPlayer = game.players.get(id)

	if player == null:
		return

	var identity := _build_entity(player, peer_for_player(session_id))
	var registered: GSResult = net.registry.register(identity, 0, net.clock.tick, net.config)

	if not registered.ok:
		GSLog.warn(CHANNEL, "could not replicate a player", {"error": str(registered.error)})
		return

	# Before the JOIN, so the first thing anybody hears about this person is their face.
	if player.avatar == null and avatar_fn.is_valid():
		var avatar: Variant = avatar_fn.call(session_id)
		player.avatar = avatar as GSAvatar if avatar is GSAvatar else null

	call(&"_broadcast", ScEvents.Kind.JOIN, _join_body(session_id))
	roster_changed.emit(session_id)


func _on_player_removed(id: StringName) -> void:
	var session_id := session_of(id)

	if _behaviours.has(session_id):
		# The game removed them itself; the entity and the LEAVE are still ours.
		_release_entity(session_id)
		call(&"_broadcast", ScEvents.Kind.LEAVE, ScEvents.write_player(session_id))
		roster_changed.emit(session_id)


## A whole new field of platforms, announced then replicated one entity each; the description goes first, since a
## client builds its field from the cell list and then learns which net id moves which index. Lets go of every
## platform before the field they live on is freed, or `_bodies` keeps freed instances.
func _on_world_clearing() -> void:
	if net == null or not net.is_server:
		return

	if _sim != null:
		_sim.forget_platforms(self, ScPlatforms.WHY_ROUND)


func _on_world_rebuilt() -> void:
	if net == null or not net.is_server or game.platforms == null:
		return

	_layout_body = _describe_layout()
	call(&"_broadcast", ScEvents.Kind.LAYOUT, _layout_body)
	_register_toys()

	for index in range(game.platforms.count()):
		_replicate_platform(index)


## Says what a survivor was handed. Called by the game through the module.
@warning_ignore("native_method_override")
# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
func announce_armed(player_id: StringName, weapon_id: StringName) -> void:
	if _sim != null:
		_sim.announce_armed(self, player_id, weapon_id)


func server_tick(tick: int) -> void:
	if _sim != null:
		_sim.server_tick(self, tick)


func ensure_game_ticked(tick: int) -> void:
	if _sim != null:
		_sim.ensure_game_ticked(self, tick)


## Text for one player: a refusal, a rate limit, a command's reply. To the one person who asked, since "you are
## talking too fast" and "you are gagged" are nobody else's business and a broadcast refusal is a punishment
## announced to everybody.
@warning_ignore("native_method_override")
func notice(peer_id: int, text: String) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_tell", peer_id, ScEvents.Kind.NOTICE, ScEvents.write_notice(text))


## One routed line to one peer. What [GSGameServices] sends through, via the link.
@warning_ignore("native_method_override")
func send_chat(peer_id: int, wire: Dictionary) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_tell", peer_id, ScEvents.Kind.CHAT, ScEvents.write_chat(wire))


## Somebody who is out asked to look at somebody else. The server's list, the server's rule. [b]A refusal goes
## back as a notice rather than being dropped.[/b] "This server only lets you watch your own side" is the
## answer to a key that did nothing, and a key that silently does nothing is reported as broken.
func _spectate_step(peer_id: int, direction: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var session_id := player_for_peer(peer_id)

	if session_id == 0 or game.spectate == null:
		return

	var moved: GSResult = game.spectate.step(player_key(session_id), direction)

	if not moved.ok:
		call(&"notice", peer_id, moved.error.message)


## Somebody who is out pressed the free-roam key. The mode is the server's; the refusal
## ("Free roam is off on this server") goes back as a notice, like a refused step.
func _spectate_roam(peer_id: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var session_id := player_for_peer(peer_id)

	if session_id == 0 or game.spectate == null:
		return

	var toggled: GSResult = game.spectate.toggle_roam(player_key(session_id))

	if not toggled.ok:
		call(&"notice", peer_id, toggled.error.message)


func _board(peer_id: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var session_id := player_for_peer(peer_id)

	if session_id == 0:
		return

	var answer := game.try_board(player_key(session_id))

	if not answer.ok:
		call(&"notice", peer_id, answer.error.message)


func _switch_team(peer_id: int, team: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var session_id := player_for_peer(peer_id)

	if session_id == 0 or team < 1 or team > game.config.team_count:
		return

	if not game.config.allow_team_choice:
		call(&"notice", peer_id, "This server picks the sides.")
		return

	var id := player_key(session_id)

	if not game.players.has(id):
		return

	# It lands on the next round, by rule: a player who changed sides in the middle of a survival phase would stand
	# on a platform of the team they left with their new team's win condition. gs-player-class documents the same
	# decision about changing class mid-fight.
	game.sides[id] = team
	(game.players[id] as ScPlayer).team = team

	var _moved := game.match_node.switch_team(String(id), team, _tick)
	call(&"_broadcast", ScEvents.Kind.TEAM, ScEvents.write_team(session_id, team))
	call(&"notice", peer_id, "You are on the other side from the next round.")


@warning_ignore("native_method_override")
func ask_ready() -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_ask", ScEvents.Ask.READY, PackedByteArray([0]))


## Says something. The server decides what it means and who hears it.
@warning_ignore("native_method_override")
func ask_say(channel_id: StringName, text: String) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	if text.strip_edges() == "":
		return

	call(&"_ask", ScEvents.Ask.SAY, ScEvents.write_say(channel_id, text))


## Asks to get into, or out of, whatever is nearest.
func ask_board() -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_ask", ScEvents.Ask.BOARD, ScEvents.write_board())


@warning_ignore("native_method_override")
func ask_team(team: int) -> void:
	call(&"_ask", ScEvents.Ask.TEAM, ScEvents.write_ask_team(team))


## Switch the flashlight. The server owns on/off and answers in the player's replicated state.
@warning_ignore("native_method_override")
func ask_flashlight() -> void:
	call(&"_ask", ScEvents.Ask.FLASHLIGHT, PackedByteArray([0]))


## Out, and asking for the free camera, or to go back onto a player from it.
@warning_ignore("native_method_override")
func ask_roam() -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_ask", ScEvents.Ask.ROAM, ScEvents.write_ask_roam())


## Out, and asking to watch somebody else: +1 next, -1 previous, 0 the other camera.
@warning_ignore("native_method_override")
func ask_spectate(direction: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	call(&"_ask", ScEvents.Ask.SPECTATE, ScEvents.write_ask_spectate(direction))


## Sends one encoded voice packet to the server. Client side.
@warning_ignore("native_method_override")
func send_voice(payload: PackedByteArray) -> void:
	if link != null and net != null and not net.is_server:
		link.send_voice(1, payload)


@warning_ignore("native_method_override")
func _ask(kind: int, body: PackedByteArray) -> void:
	if net == null or net.is_server:
		return

	net.send(ScRequest.new(kind, body), 1)
