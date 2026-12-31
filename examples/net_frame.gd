extends RefCounted
## One drawn frame of a bare net client, for the net suite and `tools/net_shot.gd`: the same native round frame the
## real client draws (`smash/frame.rs`), without a client scene around it. Never used by the game.

const ScRoundFrame := preload("../game/sc_round_frame.gd")

static var _figures := GSHumanoidFigureBatch.new()


## Interpolates, then draws every body; returns how many are shown. [param alpha]: -1 asks the engine.
static func present(
	net: GSNetManager, game: Node, own: Node, first_person: bool, delta: float, alpha: float = -1.0
) -> int:
	var networked := net != null and net.is_running()

	if networked:
		net.interpolate_frame(alpha)

	if own != null and own.get("controller") != null:
		own.get("controller").set(&"render_clock", net.clock if networked else null)

	if game == null or ScRoundFrame.native == null:
		return 0

	return ScRoundFrame.native.frame(
		game.get("players").values(), game.get("sides"), own, null, networked, first_person, delta, 0.0, _figures
	)
