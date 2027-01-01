extends "sc_client_state.gd"

## The client's spectator half: who is watched, the free camera, and the input that steps through them.

## True while the load gate covers the screen: no input, no prediction sampling, no round clock.
## False without a gate.
func _covered() -> bool:
	return gate != null and not gate.is_open()


## What the third-person and spectator cameras stop against: the course and the props.
func _level_mask() -> int:
	return game.physics.mask_of([&"world", &"prop"]) if game.physics != null else 1


## Overridden by the camera half of the client.
func _place_camera(_seated: bool) -> void:
	pass


## Overridden by the camera half of the client.
func toggle_view() -> void:
	pass


## Whether this client's own player is out and watching somebody.
func is_spectating() -> bool:
	return player != null and game != null and game.spectate != null \
		and game.spectate.is_spectating(player.player_id)


## The free-roam key: into a free camera while out, and back onto a player from it. On a
## connected client the server decides (it owns the mode, and says no with a notice when
## `mp_freeroam 0` or `mp_forcecamera` forbids it); offline the local world is the server.
func toggle_roam() -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	if not is_spectating():
		return

	_free_cam = null
	_roam_look = Vector2.ZERO

	if bridge != null:
		bridge.call(&"ask_roam")
		return

	var res: GSResult = game.spectate.toggle_roam(player.player_id)

	if not res.ok and chat != null:
		chat.notice(res.error.message)


## The key an action is on, as the player has it bound.
func _key(action: StringName) -> String:
	if settings != null and settings.bindings != null:
		var text := settings.bindings.key_for(action)
		if text != "":
			return text

	var row := ScBindings.make().row_for_action(action)
	return str(row.get("default", action))


## Asks for the next or previous person to watch, or the other camera.
func spectate_step(direction: int) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	if audio != null:
		var _heard := audio.click()

	if bridge != null:
		bridge.call(&"ask_spectate", direction)
		return

	if game == null or game.spectate == null or player == null:
		return

	var moved: GSResult = game.spectate.step(player.player_id, direction)

	if not moved.ok and chat != null:
		chat.notice(moved.error.message)

		if audio != null:
			var _denied := audio.deny()


## Everybody's figure of one frame, posed in one native call (`smash/frame.rs`).
static var _figures := GSHumanoidFigureBatch.new()
var _frame_figures: GSHumanoidFigureBatch = _figures


## The phone's controls over the HUD (gs-mobile), on a touch device only. Fire and alt are the click's two buttons (out, they step who is watched); E asks to board; the arrows step the weapon wheel; TAB holds the scoreboard.
func _build_touch() -> void:
	if not GSPlatform.has_touch() or hud == null:
		return
	_touch = ScTouch.new()
	var _built: Variant = _touch.build(self, player.sampler if _offline and player != null else _sampler, game.mobile_rules, {
		ScTouch.FIRE: func(down: bool) -> void: _touch_pointer(true, down),
		ScTouch.ALT: func(down: bool) -> void: _touch_pointer(false, down),
		ScTouch.USE: func(down: bool) -> void:
			if down and not _covered():
				var _taken := GSSimPackInput.key(self, _action_event(ScBindings.BOARD), true),
		ScTouch.RELOAD: func(down: bool) -> void:
			if not is_spectating():
				_reloading = down,
		ScTouch.PREV: func(down: bool) -> void: _touch_step(-1, down),
		ScTouch.NEXT: func(down: bool) -> void: _touch_step(1, down),
		ScTouch.BOARD: func(down: bool) -> void:
			var board: Object = settings.menu.scoreboard if settings != null and settings.menu != null else null
			if board != null:
				board.call(&"open" if down else &"close"),
		ScTouch.CHAT: func(down: bool) -> void:
			if down and chat != null and chat.window != null and not _covered():
				chat.window.call(&"open"),
	}, _touch_ignores, platform)


func _action_event(action: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	return ev


## Fire or alt as the mouse button does it: held, or out, one step through who is watched.
func _touch_pointer(primary: bool, down: bool) -> void:
	if _covered():
		return
	if is_spectating():
		_firing = false
		_alt = false
		if down:
			spectate_step(1 if primary else -1)
	elif primary:
		_firing = down
	else:
		_alt = down


## A weapon step through the wheel's own ring, which a touch player reaches without a captured pointer.
func _touch_step(step: int, down: bool) -> void:
	if down:
		GSSimPackInput.wheel(self, step, true)


func _touch_ignores(position: Vector2) -> bool:
	var menu: Button = settings.menu.menu_button if settings != null and settings.menu != null else null
	return menu != null and menu.is_visible_in_tree() and menu.get_global_rect().has_point(position)


func describe() -> Dictionary:
	var out := {
		"offline": _offline,
		"session": _watch_id,
		"player": player != null,
		"view": "third" if third_person else "first",
		"armed": weapons != null,
		"watching": String(game.spectate.watching(player.player_id))
			if is_spectating() else "-",
	}

	if bridge != null:
		out["bridge"] = bridge.describe()

	if chat != null:
		out["chat"] = chat.describe()

	if game != null:
		out["world"] = game.describe()

	return out


## gs-game's chat box and microphone with this game's channels and voice format; also draws
## gs-server's own lines (votes, joins, `say`), which arrive on the client link. Static so a suite
## builds the same box the client does.
static func new_chat() -> GSGameChatClient:
	var box := GSGameChatClient.new()
	box.name = "Chat"
	box.channels = [
		{"id": ScServices.CH_ALL, "label": "All", "colour": Color(0.93, 0.94, 0.96)},
		{"id": ScServices.CH_TEAM, "label": "Team", "colour": Color(0.55, 0.82, 0.95)},
		{"id": ScServices.CH_NEAR, "label": "Near", "colour": Color(0.82, 0.86, 0.72)},
	]
	box.max_length = ScServices.chat_rules().max_length
	box.voice_config = ScServices.voice_format()
	# Six rows, not eight: a full log of eight reached the health number (ScHud puts it 170
	# pixels off the bottom; six rows end 162 off it). A wrapped vote line takes two.
	box.window_settings = {"max_lines": 6}
	# A phone: three narrow rows in the corner, so a log line is not drawn across the thumbstick and the buttons.
	if GSPlatform.has_touch():
		box.window_settings = {"max_lines": 3, "width": 200.0, "margin_left": 12.0, "margin_bottom": 8.0}
	return box


## Where a roster row's player stands, for gs-game's look-to-gag key (G, K).
func _look_position(row: Dictionary) -> Variant:
	if game == null:
		return null
	for who: ScPlayer in game.players.values():
		if who != player and who.display_name == row["name"]:
			return who.global_position + Vector3.UP * 1.5
	return null
