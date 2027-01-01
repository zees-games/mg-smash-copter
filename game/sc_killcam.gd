extends Node

const ScPlayer := preload("sc_player.gd")
const ScRoundFrame := preload("sc_round_frame.gd")
const ScWeaponIcons := preload("sc_weapon_icons.gd")

## The killcam at a round's end (client side): every drawn frame goes into gs-replay's
## [GSKillcamBuffer], decisive moments are noted, and [GSKillcam] replays the last one from
## its player's eyes. Length is `mp_killcam_time`; 0 skips to [signal over].

const CHANNEL := "smashcopter.killcam"

## Skip keys: jump, the use key and Escape.
const SKIP_ACTIONS: PackedStringArray = ["gs_fps_jump", "ui_cancel"]

## The killcam is over (or never began); the end-of-round flow goes on from here.
signal over(skipped: bool)

## Every ScPlayer to record, this frame.
var players_fn: Callable = Callable()
var _client: Object = null

## `func(key: StringName) -> ScPlayer` or null.
var player_for_fn: Callable = Callable()

## `func(p: ScPlayer) -> Color`: the colour of the player's side.
var colour_fn: Callable = func(_p: Node) -> Color: return Color.WHITE  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## The killcam's length in seconds; 0 disables.
var seconds_fn: Callable = func() -> float: return 7.0

## Seconds, monotonic. Injected by a test.
var now_fn: Callable = func() -> float: return Time.get_ticks_usec() / 1000000.0  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## Nodes hidden while the replay runs (the HUD): anything with `visible`.
var hide_while_playing: Array = []

var buffer := GSKillcamBuffer.new()
var _figures := GSHumanoidFigureBatch.new()
var killcam: GSKillcam = null
var camera: Camera3D = null

## Where the camera sits ([enum GSKillViewRules.Camera]): the server's `mp_killview_camera`.
var camera_mode_fn: Callable = func() -> int: return GSKillViewRules.Camera.EYE  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## Layers the camera boom stops against (the level's).
var world_mask: int = 1

var _previous_camera: Camera3D = null
var _framing: GSKillcamFraming = null
var _stage: Object = GSKillcamHost.stage
var _base_fov: float = 75.0
var _touched: Dictionary = {}
var _hidden: Dictionary = {}


func _ready() -> void:
	killcam = GSKillcam.new()
	killcam.name = "Killcam"
	killcam.skip_actions = SKIP_ACTIONS
	killcam.icon_provider = _weapon_icon
	add_child(killcam)
	killcam.started.connect(_on_started)
	# gs-sim records each drawn frame (GSSimCopter's client frame) and puts each replayed one on screen.
	if ScRoundFrame.native != null:
		killcam.frame_drawn.connect(Callable(ScRoundFrame.native, &"smash_replay").bind(self))
	killcam.finished.connect(_on_finished)
	camera = Camera3D.new()
	camera.name = "KillcamCamera"
	add_child(camera)


func is_playing() -> bool:
	return killcam != null and killcam.is_active()


## A moment worth replaying: [param subject] is whose eyes the replay is behind, [param what]
## the banner's words ("reached the end", "caught by a trap"), [param victim] the one a shot
## put down or "", [param weapon_id] what did it, for the banner's icon ("" for none).
func note_moment(subject: StringName, what: String, victim: String = "", weapon_id: StringName = &"") -> void:
	buffer.note_event(now_fn.call(), &"moment", {"subject": String(subject), "what": what, "victim": victim, "weapon_id": String(weapon_id)})


## The round ended: replay its last moment if there is one to show. False means [signal over]
## has already been emitted and nothing will play.
func round_ended() -> bool:
	if killcam == null or is_playing():
		return is_playing()
	killcam.max_seconds = maxf(float(seconds_fn.call()), 0.0)
	var moment := buffer.last_event(&"moment")
	var subject: Node = _player(StringName(String(moment["data"].get("subject", "")))) if not moment.is_empty() else null
	if not killcam.enabled() or subject == null:
		over.emit(false)
		return false
	var played := killcam.play(buffer, moment, {
		"title": "THE LAST MOMENT",
		"killer": String(subject.get(&"display_name")),
		"victim": String(moment["data"].get("victim", "")),
		"weapon": String(moment["data"].get("what", "")),
		"weapon_id": String(moment["data"].get("weapon_id", "")),
		"hint": "Jump to skip",
	})
	if not played.ok:
		GSLog.debug(CHANNEL, "no killcam", {"why": played.error.message})
		over.emit(false)
		return false
	return true


## The banner's icon for a weapon id; null (an empty or unknown id) keeps the text only.
func _weapon_icon(id: String) -> Texture2D:
	return ScWeaponIcons.shared.menu_texture(StringName(id)) if id != "" else null


func skip() -> void:
	if killcam != null:
		killcam.skip()


func _player(key: StringName) -> Node:
	if key == &"" or not player_for_fn.is_valid():
		return null
	var p: Variant = player_for_fn.call(key)
	return p as Node if p is Node and is_instance_valid(p) else null


func _on_started(_kill: Dictionary) -> void:
	_previous_camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	if _previous_camera != null and _previous_camera != camera:
		camera.fov = _previous_camera.fov
		camera.cull_mask = _previous_camera.cull_mask
	_base_fov = camera.fov
	if _framing == null:
		_framing = GSKillcamFraming.new(camera.get_world_3d() if is_inside_tree() else null, world_mask)
	_framing.probe.collision_mask = world_mask
	_framing.reset()
	camera.make_current()
	for n: Variant in hide_while_playing:
		if n is Object and is_instance_valid(n) and (n as Object).get(&"visible") != null:
			_hidden[n] = bool((n as Object).get(&"visible"))
			(n as Object).set(&"visible", false)
	GSLog.info(CHANNEL, "round killcam", killcam.describe())


func _on_finished(skipped: bool) -> void:
	for p: Variant in _touched:
		if is_instance_valid(p):
			var figure: Node3D = (p as Node).get(&"figure")
			if figure != null:
				figure.transform = _touched[p][0]
				figure.visible = _touched[p][1]
	_touched.clear()
	for n: Variant in _hidden:
		if is_instance_valid(n):
			(n as Object).set(&"visible", _hidden[n])
	_hidden.clear()
	if _previous_camera != null and is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	_previous_camera = null
	over.emit(skipped)


func describe_lines() -> PackedStringArray:
	var out := buffer.describe_lines()
	if killcam != null:
		out.append_array(killcam.describe_lines())
	return out
