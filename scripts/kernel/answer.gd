class_name Answer
extends RefCounted
## What one part of the kernel tells another that asked it to do something: done, or not and why.
## One that brings something back is a small class that extends this one, in its giver's file.

## Why nothing was done, a message; Msg.ok() when it was.
var error: Variant = Msg.ok()


func is_ok() -> bool:
	return Msg.is_ok(error)


static func refused(why: Variant) -> Answer:
	var answer := Answer.new()
	answer.error = why
	return answer
