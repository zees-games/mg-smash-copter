extends GSNetBehaviour

## What a prop replicates: where it is and how it is turned.
##
## [b]Server-authoritative and never predicted, and that is a decision rather than an
## omission.[/b] Godot's rigid-body solver is not reproducible across machines — island
## ordering, sleep thresholds and contact caching all differ — so a client predicting a
## sky full of falling crates would disagree with the server within a second and be
## corrected continuously. In this game it matters more than in most: a prop is a thing
## that is about to land on a platform, and a prop a few centimetres out on a client is a
## player who dodged the wrong way.
##
## The consequence a player feels is that a crate they watched leave the tube is drawn
## about a snapshot behind where the server has it, and that is the correct trade: a
## wrong-but-immediate crate that snaps back is worse than a right one that arrives a
## moment late.

var prop: Node3D = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY


func _register_net_vars() -> void:
	_mirrored_as(&"prop", "sc_prop_net.gd")
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Smallest-three, nine bits an element. A tumbling crate's orientation does not need
	# more: the error is under a degree, and nobody aligns a falling crate to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()


## Where this body is, for anything that does not care what kind of body it is.
##
## [b]A method and not a property read, because a chopper does not use [member
## net_position].[/b] [ScCopterNet] replicates through [GSVehicleNetSync], whose layout is
## three separate floats — so code that read `net_position` off a mirrored chopper got the
## zero it was constructed with, and a joining player was told every machine in the map was
## at the origin. It was the announcement to a late joiner that had it in
## game-buses-from-hell, which is the one path a suite that joins first never takes.
func replicated_position() -> Vector3:
	return net_position


## `GSSimBodyMirror`: reads every body into its behaviour before a snapshot and draws a client's from it. Null
## without a gs-sim that has it.
static var _mirror: Object = null


static func mirror() -> Object:
	if _mirror == null and ClassDB.class_exists(&"GSSimBodyMirror"):
		_mirror = ClassDB.instantiate(&"GSSimBodyMirror")

	return _mirror


## Names what gs-sim does for this script: where the body is and how it is drawn. A script that extends it keeps its own `pull` and `_draw`.
func _mirrored_as(shape: StringName, stock: String) -> void:
	var native := mirror()

	if native != null:
		native.call(&"bind", self, stock, shape)  # perf-lint: allow dynamic_call once per body


## Reads one body now, for its announcement; the bridge reads all of them every tick.
static func pull_now(behaviour: GSNetBehaviour) -> void:
	var native := mirror()

	if native != null:
		native.call(&"pull", behaviour)  # perf-lint: allow dynamic_call once per spawn
