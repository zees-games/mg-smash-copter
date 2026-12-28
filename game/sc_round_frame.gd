extends RefCounted
## gs-sim's round frame for this game: every player's body, beacon and flashlight, and the killcam's record and replay,
## each in one native call a frame. There is no script version: without the library nobody is drawn.

## gs-sim's RIDERS, RIGS and OWN_BEACON.
const FLAGS := 2 | 8 | 32
## How many sides get their colour ahead of time.
const SIDES := 64

static var _native: Object = null
static var _asked := false
static var _alone := GSHumanoidFigureBatch.new()

## The shared native pass, or null (said once) without the gs-sim library.
static func native() -> Object:
	if _native != null or _asked:
		return _native

	_asked = true

	if not GSSim.has(&"round_frame"):
		push_error("[sc] drawing the players needs gs-sim's round_frame: install the gs-sim library")
		return null

	_native = ClassDB.instantiate(GSSim.MODULES[&"round_frame"])
	var slots := {}

	for def in ZeeWeaponPack.weapons():
		slots[def.id] = def.slot

	var palette := PackedColorArray()

	for index in SIDES:
		var _full := palette.push_back(GSTeamSet.palette_colour(index))

	# perf-lint: allow dynamic_call the library is optional
	_native.call(
		&"setup", FLAGS, Vector2(1.6, 1.6), GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, palette, Color.WHITE, slots
	)
	return _native


## Draws one player outside the frame loop: a tool, a suite.
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	var pass_native := native()

	if pass_native == null:
		return false

	# perf-lint: allow dynamic_call the library is optional
	return pass_native.call(
		&"one", body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone
	)
