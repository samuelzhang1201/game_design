class_name Msg
extends RefCounted
## A message for the player, as data: {key, params} (docs/design/I18N.md).
## The engine and the kernel return messages; only scripts/ui/ turns one into
## words, through the translation tables (OrderWords for order refusals).
##
## - key: a stable id, "order.refused.no_gold"; "" means "nothing to say"
##   (for a validator: the order is legal).
## - params: raw values only — ids, whole numbers, bools, short codes. Never a
##   float (a message may be saved, and saved state holds no floats) and
##   never a finished name: the screen looks a name up from its id in the
##   current language.
##
## A plain Dictionary, not a class: it goes into the save and into the
## engine's outcome dictionaries as it is, and GameState.to_dict / from_dict
## round-trip it with no code of their own.

## The key of a sentence the engine still writes in English: a validator
## outside ActionSystem not yet moved to keys, or a label read from a data
## CSV. The screen shows params.text as it is. It goes away as each source
## moves to keys (I18N.md, "Migration order").
const LEGACY := "legacy.text"


## A message with `key` and `params`. Asserts that every param is a whole
## number, a bool or a String (an id or a code).
static func make(key: String, params: Dictionary = {}) -> Dictionary:
	for k: Variant in params:
		var v: Variant = params[k]
		assert(v is int or v is bool or v is String or v is StringName,
			"Msg %s: param %s must be an int, bool or id, not %s" % [key, str(k), type_string(typeof(v))])
	return {"key": key, "params": params}


## Nothing to say: a legal order.
static func ok() -> Dictionary:
	return {"key": "", "params": {}}


## An English sentence from a source not yet moved to keys; "" is ok().
static func legacy(text: String) -> Dictionary:
	return ok() if text == "" else {"key": LEGACY, "params": {"text": text}}


## Whether `m` says nothing (a legal order). Takes a message, or — while
## sources still hand over sentences — a String, where "" is nothing.
static func is_ok(m: Variant) -> bool:
	if m is Dictionary:
		return String((m as Dictionary).get("key", "")) == ""
	return String(m) == ""


## The key of `m`; LEGACY for a non-empty String, "" for nothing.
static func key_of(m: Variant) -> String:
	if m is Dictionary:
		return String((m as Dictionary).get("key", ""))
	return "" if String(m) == "" else LEGACY


## The English sentence a LEGACY message carries ("" for any other).
static func legacy_text(m: Variant) -> String:
	if m is Dictionary:
		return String(((m as Dictionary).get("params", {}) as Dictionary).get("text", "")) \
			if String((m as Dictionary).get("key", "")) == LEGACY else ""
	return String(m)
