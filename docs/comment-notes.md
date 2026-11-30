# Design notes moved out of the code

The longer reasoning that used to sit above code in the files below, kept here when the comment was cut to its summary. Each entry starts with the line that stayed in the code.

## `game/net/sc_hull_view.gd`

- Hands gs-combat the two callables that make shot lag compensation real. gs-combat names no gs-net type (the whole point of the seam), so it takes a rewind and a restore as [Callable]s and, unset, says so once at boot and then resolves every shot against the present anyway. A game that left the flag on and the callables unset would report lag compensation as enabled and do nothing; this family calls that "produced correctly and consumed by nothing". gs-net already records the history: `GSNetManager.server_tick` calls `history.record(identities, tick)` once a snapshot. The shooter is not excluded, and that is safe: `GSNetHistory.rewind` can leave one entity alone so rewinding does not move the shooter's muzzle, but `resolve_shot` fixes `shot.origin` before it rewinds anything and the resolver refuses self damage separately. Excluding would only save one entity moved and put back.

## `game/sc_touch.gd`

- The buttons are gs-game's fps preset (the use button labelled E). Fire and alt-fire (in the chopper's seat, the same two), jump/up, crouch/down, get in or out of the chopper, reload, the showdown's weapon arrows, the held scoreboard and chat. Smash Copter is a team game of platforms, which is why auto-fire and aim assist stay off.

## `tools/visual_qa.gd`

- person_<letter>, weapon_<id>, copter, prop_<id>. `person_<letter>`: one of the six people (ScFigure) standing, walking, running, jumping. `weapon_<id>`: a weapon the server deals; f is the real view model (ZeeViewModel with its arms) at the eye, t and o draw the person holding it (ScFigure.hold) through draw, fire and reload. `copter`: the chopper parked with its rotor idling, and flying nose-down; f is the pilot's seat. `prop_<id>`: a prop the cannon throws, on a turntable, one full turn in two seconds.
