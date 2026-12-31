extends "sc_client_spectate.gd"

## The client's sounds, offline from the world's own signals and online from the wire.


## Offline: the world IS the authority, so its own signals are what happened.
##
## Both this and [method _hear_the_wire] call the same [ScAudio] method, so offline and online differ only in where a fact came from, never in what it sounds like.
func _hear_the_world() -> void:
	if audio == null or game == null:
		return

	game.round_began.connect(func(_n: int, _layout: StringName) -> void:
		var _heard := audio.on_round(true))
	game.round_over.connect(func(_n: int, _winner: int) -> void:
		var _heard := audio.on_round(false))
	game.phase_changed.connect(_hear_phase)
	game.special_changed.connect(func(_id: StringName, starting: bool, _blurb: String) -> void:
		if starting:
			var _heard := audio.on_special())
	game.player_died.connect(func(id: StringName, _by: StringName, why: StringName, _weapon_id: StringName) -> void:
		_hear_death(game.players.get(id), why))
	game.platform_collapsed.connect(func(index: int, _why: StringName) -> void:
		_hear_collapse(index))
	game.blast.connect(func(at: Vector3, _radius: float) -> void:
		var _heard := audio.on_blast(at))
	# What a shot, a landing or a fired prop sounds like is gs-sim's (`smash/heard.rs`), which calls [ScAudio]'s own methods only where a game overrides them.
	game.platform_struck.connect(Callable(_sim, &"deck_struck").bind(self))
	game.props.spawned.connect(Callable(_sim, &"prop_out").bind(self))
	# Everybody else's weapons. A rig is built at every handover and freed at the next
	# round, so this connects to each new one rather than once.
	game.player_armed.connect(func(id: StringName, _weapon: StringName) -> void:
		var armed: ScPlayer = game.players.get(id)
		if armed == null or armed == player or armed.weapons == null:
			return
		armed.weapons.used.connect(Callable(_sim, &"rig_shot").bind(armed, self))
	)


## Connected: the same sounds, from what the server said.
func _hear_the_wire() -> void:
	if audio == null or bridge == null:
		return

	bridge.impact_received.connect(Callable(_sim, &"blow_heard").bind(self))
	bridge.blast_received.connect(func(at: Vector3, _radius: float) -> void:
		var _heard := audio.on_blast(at))
	bridge.prop_arrived.connect(Callable(_sim, &"prop_landed").bind(self))
	# Your own is heard from your own rig, a round trip sooner. See `_arm_locally`.
	bridge.weapon_used_by.connect(Callable(_sim, &"wire_shot").bind(self))
	bridge.notice_received.connect(func(_text: String) -> void:
		var _heard := audio.deny())


func _hear_phase(phase: int) -> void:
	if audio == null:
		return

	match phase:
		ScGame.Phase.HANDOVER:
			var _heard := audio.on_handover()
		ScGame.Phase.SHOWDOWN:
			var _heard := audio.on_showdown()


func _hear_death(who: ScPlayer, why: StringName) -> void:
	_fall(who)

	if audio == null or who == null:
		return

	var _heard := audio.on_death(who.global_position, why == ScGame.DIED_FELL, who == player)


func _hear_collapse(index: int) -> void:
	if audio == null or game.platforms == null:
		return

	var deck = game.platforms.deck_at(index)

	if deck != null:
		var _heard := audio.on_collapse(deck.centre)


## [param who]'s body falls the way the server picked ([member ScPlayer.death]), copied from the figure this client draws.
##
## The figure stays hidden while they are dead ([method ScPlayer.present_body]); nobody's figure, nothing.
func _fall(who: ScPlayer) -> void:
	if who == null or ragdolls == null or who.figure == null or not who.figure.is_inside_tree():
		return
	if game.physics != null:
		# The level is on `world`; a body lands on it and on nothing else.
		game.ragdoll_rules.collision_mask = game.physics.layer_mask(&"world")
	var velocity := who.controller.state.velocity if who.controller != null else Vector3.ZERO
	var _body := ragdolls.spawn(who.figure, who.death if who.death != null else GSPlayerDeath.new(), velocity)
