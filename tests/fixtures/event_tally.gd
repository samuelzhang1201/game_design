class_name EventTally
extends RefCounted
## Counts what a session delivers from the kernel's outbound queue (a test's
## stand-in for watch_signals: kernel events are not signals). `watch(kind)`
## for an event with a payload; `watch(&"revision", false)` for the revision.
## Its handlers go when it is freed.

var counts: Dictionary = {}
var payloads: Dictionary = {}
var __session: Session


## A tally of what `session` delivers.
func _init(session: Session) -> void:
	__session = session


## Bound methods, not lambdas: a lambda would hold the tally and never let it
## be freed.
func watch(kind: StringName, with_payload := true) -> EventTally:
	__session.on(kind, __with_payload.bind(kind) if with_payload else __without.bind(kind))
	return self


func __with_payload(payload: Variant, kind: StringName) -> void:
	__add(kind, payload)


func __without(kind: StringName) -> void:
	__add(kind, null)


func count(kind: StringName) -> int:
	return int(counts.get(kind, 0))


func __add(kind: StringName, payload: Variant) -> void:
	counts[kind] = count(kind) + 1
	var list: Array = payloads.get(kind, [])
	list.append(payload)
	payloads[kind] = list
