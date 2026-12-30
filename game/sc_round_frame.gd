extends RefCounted
## gs-sim's round frame for this game: every player's body, beacon and flashlight, and the killcam's record and replay,
## each in one native call a frame. There is no script version: without the library nobody is drawn.

## gs-sim's RIDERS, RIGS and OWN_BEACON.
const FLAGS := 2 | 8 | 32
## How many sides get their colour ahead of time.
const SIDES := 64

## The shared native pass, or null (said once) without the gs-sim library.
static var native: RefCounted = _make_native()
static var _alone := GSHumanoidFigureBatch.new()


static func _make_native() -> RefCounted:
	var made: RefCounted = GSNativeHooks.make(&"GSSimRoundFrame", "nobody is drawn")

	if made == null:
		return null

	var slots := {}

	for def in ZeeWeaponPack.weapons():
		slots[def.id] = def.slot

	var palette := PackedColorArray()

	for index in SIDES:
		var _full := palette.push_back(GSTeamSet.palette_colour(index))

	made.setup(
		FLAGS, Vector2(1.6, 1.6), GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, palette, Color.WHITE, slots
	)
	return made


## Draws one player outside the frame loop: a tool, a suite.
# native-twin: GSSimRoundFrame.one
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	if native == null:
		return false

	return native.one(
		body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone
	)
