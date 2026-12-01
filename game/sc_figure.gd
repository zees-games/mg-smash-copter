extends ZeeHeldFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) at its stock side tint, with
## the weapon they hold drawn in the right hand ([ZeeHeldFigure]).
## Client side only; top level, placed by `ScClient.present_frame` every frame (this game
## drew no person at all until 2026-09-24).
## Somebody else's shot sounds from the counter (`ScAudio.on_weapon`); the hand draws the flash and the tracer.


func _init() -> void:
	channel = "sc.figure"
	# The addon's 1.7 left a launcher the length of a forearm in these chibi fists (visual QA).
	held_scale = 2.4
