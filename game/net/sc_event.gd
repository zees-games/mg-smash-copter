extends GSNetMessage

const ScEvents := preload("sc_events.gd")

## Anything the authority tells a client that is not a snapshot. Reliable, to clients.

const NAME := &"sc.event"
const KIND_BITS := 5
const MAX_BODY := 4096

var _kind_limit: int = ScEvents.Kind.size()
var kind: int = 0
var body: PackedByteArray = PackedByteArray()


## [b]Built with [code]new(kind, body)[/code], and this file does not preload itself.[/b]
## It used to, for a typed [code]static func of() -> ScEvent[/code] factory. A script that
## [code]extends GSNetMessage[/code] and preloads ITSELF, first loaded from a module a
## running [GSServer] loads at runtime — which is how every deployed server loads this
## game — leaks the whole script graph at exit on Godot 4.7.2. Measured in
## mg-buses-from-hell (8ed866c) with a two-line reproduction. The registry decodes with a
## bare [code]new()[/code], which is why both arguments default.
func _init(p_kind: int = 0, p_body: PackedByteArray = PackedByteArray()) -> void:
	kind = p_kind
	body = p_body


@warning_ignore("native_method_override")
func _type_name() -> StringName:
	return NAME

## Whether every [enum ScEvents.Kind] fits in [constant KIND_BITS]. What a check reads: the writer
## masks a value to its field, so a kind past it goes out as a smaller one and nothing errors.
static func fits() -> bool:
	return int(ScEvents.Kind.values().max()) < (1 << KIND_BITS)

func _to_string() -> String:
	return "ScEvent(%s, %d bytes)" % [ScEvents.kind_name(kind), body.size()]
