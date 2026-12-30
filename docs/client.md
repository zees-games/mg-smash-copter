<p align="right"><a href="README.md">← Back to docs</a></p>

# The client: camera, spectating, sound, figures, HUD, menus

Built only by `ScClient`; a dedicated server draws and plays nothing.

## The camera

The rig is drawn every frame from `GSFpsController.render_state` (a blend of the controller's last two ticks), never from the player's node, which only moves on a tick: at 64 ticks and 144 frames, more than half the frames stood still. `place_at` goes through `teleport` so the handover does not sweep the view across the map for a frame, and applies a command carrying the new angle, because the motor reads its view from the COMMAND and repeats the last one: set the yaw alone and it is taken straight back. First person and third.

## Being out

Last-team-standing, so the people who are out have the most reason to watch, and in the showdown the most reason to cheat by watching. `ScSpectate` is a `GSSpectatorHost` over a `GSSpectatorManager`, built by `ScGame` on both ends: **on a server it decides; on a connected client it is a mirror that is told** (see [netcode.md](netcode.md#what-crosses)). The client computes the camera from players its world already draws, so the wire carries a decision per event, never a transform per frame.

- **A faller's death camera is not where they died.** A fall is recorded at the kill height; `on_died` moves the camera back up over where they went down and looks down the drop (`DROP_CAM_RISE`).
- **Anybody may be watched, and free roam is on, by default** (`mp_forcecamera 0`, `mp_freeroam 1`; `sc_spectate_camera` is the deprecated name and writes through `mp_forcecamera`). The survival phase is harmless to watch, but a dead player on voice with a camera on the other corner is a free scout in the showdown, so an operator who minds sets `mp_forcecamera 1`: own side only, first person forced (a chase camera sees round corners), and **roaming off, silently** (a restriction wins). `2` is nobody. The rules are the world's `spectate_rules`, bound by the module as REPLICATED cvars and followed by the client.
- **Free roam is G** (`ScBindings.ROAM`). The server owns the mode (`Ask.ROAM` to `toggle_roam`, a refusal as a notice, `SPECTATE` carries ROAMING back); the client flies a 3D `GSSpectatorFreeCam` each frame (this game is 3D) on the movement keys and the mouse, Walk slow, and the roamer's own movement command is zeroed online and offline. `mp_freeroam 0` mid-roam puts the roamer back on a player.
- **The server's own choice goes to a team-mate first** (`_prefer_side`); gs-spectate's key order would pick a stranger. A viewer stepping through the list is left where they asked.
- **Nobody left on your side is a fixed camera, one per phase** (`camera_for`): over the field and over the corners, built from the decks actually laid out. The phase is a fact the client has, so it is not sent.
- **No delay**: every player is always relevant, so a delay hides nothing; a mirror records no history anyway.
- The client moves its camera off the player's node while they watch (a camera under the chase arm has its transform undone by the arm) and hands it back through `_place_camera` at round start. The watched body is not drawn round a first-person camera (`present_frame`'s `watched`), and the view model is hidden. Left and right click step; F5 swaps first person and behind.

## Sound

The cannon is behind you as often as in front, and the creak is the platform under you going; here sound is information, not polish. `ScAudio.sound_catalogue()` is every decision as a document (positional or flat, cull distance, concurrency, priority) naming `.ogg` paths under `ScPaths.rebase("res://audio")`, and `sound_recipes()` names the `GSAudioSynth` voice standing in for each. Dropping a real file in switches that id over.

- **Distances are the map's**: the corners are 133 m from the tube, so the cannon and a collapse carry 260 m.
- **The cannon's bang is a prop that arrived within `MUZZLE_REACH` of the muzzle**, from `ScNetBridge.prop_arrived` (offline `props.spawned`). A prop already in the air when a client joins arrives the same way, so anything else would be a volley on every join.
- **The creak is derived on the client**: a lean past 70% of the collapse angle, from numbers every client has 30 times a second, with hysteresis (again only after settling below 50%), or it creaks every snapshot.
- **Weapons by kind of use, not by weapon**: five kinds are what a player acts on. Your own shots from your rig's `used` signal (a round trip sooner), everybody else's from `ScNetBridge.weapon_used_by`.
- **The ears are wherever the eyes are**, spectator camera included.
- **The beacon's ping stays in `GSFxBeacon`** (its own `AudioStreamPlayer3D`, pinned to once a second by the suite); `beacon` is the id to move it to when real audio ships.
- A headless client gets gs-audio's null sink; whether a speaker moves is `tools/audio_probe.sh` under xvfb, which drains the mixer before quitting (quitting with a voice sounding leaks the stream).

## Figures, and a gun in somebody else's hand

`ScFigure` is one of the family's animated people: it wraps gs-player-char's `GSHumanoidFigure` (its docs/people.md), the person the avatar's blocky atlas letter names (`ScAvatars.SKINS` in `ScFigure.ATLASES` order, `GSHumanoidLook.from_letter`), the side on the top. The stock person is the old id hash, exactly (`ScAvatars.stock_avatar`), so a server with no platform draws everybody as the same people as before. It is told the floor, the vertical speed and the crouch, so a jump and a crouch are drawn.

- **The gun is in the person's own gun hand** (`GSHumanoidFigure.attachment`, a bone attachment on the kit's gun hand, the left), so it moves with the gun clips (idle, walk and run holding a gun); the figure advances its clip by hand, so the arms are written after the legs.
- **A watched melee use is a swing**: `ScFigure.fired` plays the person's slash on the upper body, so the legs keep their clip.
- **The flash and tracer are the hand's; the report is the game's.** The world model is built with zee-gs-weapons' `sounds` off, set **by name**, because a shell older than that property fails to parse a pack that names it.

## HUD, admin overlays, chat

`ScHud`: four numbers, a tilt bar, a dot, and who you are watching. **Health and the clock are gs-ui's glance pieces**: `GSVitals` (bar, cross and number on one plate, red at a quarter, the tilt bar's green as its fill) and `GSScoreStrip` (the clock alone, red for the last ten seconds, hidden between rounds, with the phase line under it), coloured by `ScHud.piece_theme()` (a dark slate plate, the platforms' yellow as highlight). Naming them makes the pack need a client shell with gs-ui API level 4; the derived `requires.json` asks for it and `headless_run` checks it.

- `blind_overlay` fades a near-black rect in under the numbers and **hides the tilt bar**, because the bar is the floor drawn as a number, and a blinded player would balance by instrument.
- **The chat box is on its own CanvasLayer (layer 2)**: in the default canvas it drew under every CanvasLayer, so a blind covered the line saying an admin had done it.
- **The health plate and the chat box both anchor bottom-left**; they once overlapped. The plate ends 170 pixels off the bottom, above the six-row log's 162 (`headless_run`). A headless viewport is 64x64, where nothing can overlap anything: only a render shows layout.
- `GSFxBeacon` (gs-fx's, shared with every game that marks a player) is a ring, a once-a-second ripple, a 30 m column through everything except on your own, placed by `ScClient.present_beacons` at the drawn position, on the client, never the world (which also runs on a dedicated server).

## Settings and the menu

`ScSettings` is gs-menu's `GSMenuSettings` with this game's schema (the same as mg-buses-from-hell's): sensitivity (ACCOUNT, the family's 0.022 degrees per unit), field of view (SERVER_CLAMPED, default 92), three volumes. Escape opens it over the field, walking suspended while it is up. The config file (`user://cfg/smash-copter.json`) is the server's rules; the settings document is the player's (`user://smash_settings`).

## Touch

On a touch device `ScClient._build_touch` adds gs-mobile's `GSMobileControls` (`game/sc_touch.gd`) over the HUD: a stick on the left half, drag-look on the right, and gs-game's fps button preset (fire, alt, jump, crouch, E, reload, the weapon arrows, scoreboard, chat). It drives the client's own `GSFpsTouchSampler` (the player's offline, the client's connected; `_sync_touch` follows the one in use) and pauses under the menu, console, typing and the load gate. Jump and crouch are sampler bits; the rest reach the same handlers the keys and mouse buttons do. The overlay forwards its own touches, so `_unhandled_input` drops them and the mouse Godot emulates from them. The server's `sv_mobile_*` cvars (`ScGame.mobile_rules`) bound it. Auto-fire and aim assist are gs-mobile's and are off: the game gives no crosshair query, because a gun is only the last round's. `headless_touch` checks the layout on three phones and the overlay.

## Cameras and bodies

F5 switches first and third person under the server's `mp_forceview` (gs-player-controller's `GSPlayerViewRules`, bound REPLICATED by the module and followed through the link). The third-person camera is a gs-core `GSCameraBoom` swept from the eye, `CHASE_UP` above it added as `lift` (seated in the chopper too), stopping against the decks and props: backing up to a deck's edge and looking up used to be a view from inside the floor. A `GSCameraFade` on the camera is handed every other player and hides one at the lens. gs-spectate is handed the level for its chase and death cameras. Players pass through each other by default here (`mp_solidplayers 0`: a shove on a leaning deck is a load the model never saw); an owner who sets 1 gets a hull on every body, and on a deck that carries two players into each other they walk out through each other rather than lock. `tools/camera_check.sh [--render]` flies both cameras round every deck with the pitch to 1.2 rad (armed), checks the default and a walk into another player both ways, and draws both views and the walk-in before and after.

