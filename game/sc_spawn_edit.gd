extends RefCounted

## F9 spawn editing for mg-smash-copter: gs-game's [GSGameMapEditSpawns] over the showdown corners, one point per team. The round start is not edited: it places each side on a platform the layout picks per round, so there is no authored point to move. An edit moves a team's whole corner: every seat keeps its offset from the corner point.

const GAME_ID := "mg-smash-copter"
const MAP := "showdown"


## The model over [param game]'s arena.
static func make_model(game: Node) -> GSGameMapEditSpawns:
	var id_fn := func() -> String: return MAP
	var base_fn := func(_map_id: String) -> Array: return make_points(game)
	return GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn)


## [param game]'s model, made on the first ask and kept.
static func model_for(game: Node) -> GSGameMapEditSpawns:
	if game.spawn_model == null:
		game.spawn_model = make_model(game)
	return game.spawn_model


## One point per team: the middle of its corner, facing the middle.
static func make_points(game: Node) -> Array[Variant]:
	var out: Array[Variant] = []
	if game.arena == null:
		return out
	var teams: int = game.config.team_count
	for team in range(teams):
		out.append({
			"id": "corner_%d" % (team + 1),
			"pos": game.arena.showdown_spawn(team, teams, 0, 1),
			"yaw": game.arena.showdown_yaw(team, teams),
			"team": str(team + 1),
		})
	return out


## Where seat [param seat] of [param slots] on 0-based [param team] arrives: the arena's own spot, carried by an F9 edit of the team's corner.
static func make_spot(game: Node, team: int, seat: int, slots: int) -> Array[Variant]:
	var teams: int = game.config.team_count
	var own: Vector3 = game.arena.showdown_spawn(team, teams, seat, slots)
	var yaw: float = game.arena.showdown_yaw(team, teams)
	var model: GSGameMapEditSpawns = game.spawn_model
	if model == null:
		return [own, yaw]
	var list: Variant = model.spawn_list(str(team + 1), MAP)
	if list.is_empty():
		return [own, yaw]
	var base: Vector3 = game.arena.showdown_spawn(team, teams, 0, 1)
	return [own + ((list[0]["pos"] as Vector3) - base), float(list[0]["yaw"])]


## Registers the model's profile set on [param wb] before it starts, adds [param wb] to [param host], and attaches F9 once its api exists (with_editor).
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	var model := model_for(game)
	model.register(wb)
	host.add_child(wb)
	if with_editor:
		model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game.arena)
