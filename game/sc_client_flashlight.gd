extends "sc_client_round.gd"

## The flashlight's presentation, split out of `sc_client.gd`: the light on the eye and the others' beams (gs-flashlight); the server owns on/off. No `class_name`; the client extends this.


## Whether the camera is this player's own eye (first person, not watching anybody); the client says.
func _eye_is_ours() -> bool:
	return true


## The sound manager the flashlight clicks play through, or null before audio is up.
func _flash_audio_ref() -> GSNodeRef:
	if audio == null or audio.manager == null or not audio.manager.is_inside_tree():
		return null
	return GSNodeRef.of_path(audio.manager.get_path())


## The light on the eye follows the server's state (but not for 0.4 s after our own switch, which is shown at once); everybody else's beam, and ours when the camera is not our eye, comes from the crowd.
func _present_flashlights() -> void:
	if camera == null or player == null or game == null:
		return
	if flash == null or not is_instance_valid(flash) or flash_crowd == null:
		_make_flashlights()

	var own_eye := _eye_is_ours()
	var allowed: bool = _eye_light != null and _eye_light.step(flash, flash_crowd, player, game.players, camera, own_eye, String(game.layout.id) if game.layout != null else "", _flash_msec)
	var native := ScRoundFrame.native()
	if native != null:
		# perf-lint: allow dynamic_call the library is optional
		native.call(&"lights", game.players, player, own_eye, allowed, flash_crowd)


## The light on the eye and the crowd that draws everybody else's, whichever is missing.
func _make_flashlights() -> void:
	if flash == null or not is_instance_valid(flash):
		flash = GSFlashlight.new()
		flash.name = "Flashlight"
		flash.config = game.flashlight_conf()
		flash.handle_input = false
		flash.authoritative = false
		flash.audio = _flash_audio_ref()
		flash.switch_requested.connect(_on_flash_switch)
		camera.add_child(flash)
	if flash_crowd == null:
		flash_crowd = GSFlashlightCrowd.new()
		flash_crowd.name = "Flashlights"
		flash_crowd.config = game.flashlight_conf()
		flash_crowd.audio = _flash_audio_ref()
		add_child(flash_crowd)


## Our own switch: shown at once, asked of the server (or done here, offline).
func _on_flash_switch(_want: bool) -> void:
	_flash_msec = Time.get_ticks_msec()
	if bridge != null:
		bridge.ask_flashlight()
	elif game != null and player != null:
		var _switched := game.toggle_flashlight(player.player_id)
