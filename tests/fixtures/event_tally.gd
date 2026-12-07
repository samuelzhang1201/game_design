class_name EventTally
extends RefCounted
## Counts what Game delivers from the kernel's outbound queue (a test's
## stand-in for watch_signals: kernel events are not signals). `watch(kind)`
## for an event with a payload; `watch(&"revision", false)` for the revision.
## Its handlers go when it is freed.

var counts: Dictionary = {}
var payloads: Dictionary = {}


func watch(kind: StringName, with_payload := true) -> EventTally:
	if with_payload:
		Game.on(kind, func(payload: Variant) -> void: __add(kind, payload))
	else:
		Game.on(kind, func() -> void: __add(kind, null))
	return self


func count(kind: StringName) -> int:
	return int(counts.get(kind, 0))


func __add(kind: StringName, payload: Variant) -> void:
	counts[kind] = count(kind) + 1
	var list: Array = payloads.get(kind, [])
	list.append(payload)
	payloads[kind] = list
