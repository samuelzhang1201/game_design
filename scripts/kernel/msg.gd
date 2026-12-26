class_name Msg
extends RefCounted
## A message for the player, as data: {key, params} (docs/design/I18N.md).
## The kernel returns messages; the screens turn one into words with Words
## (scripts/common/words/), through the translation tables.
##
## - key: a stable id, "order.refused.no_gold"; "" means "nothing to say"
##   (for a validator: the order is legal).
## - params: raw values only — ids, whole numbers, bools, short codes, or a
##   message nested whole (a law's phrase inside a reason), or an Array of
##   those (a list the screen joins). Never a float (a
##   message may be saved, and saved state holds no floats) and never a
##   finished name: the screen looks a name up from its id in the current
##   language.
##
## A plain Dictionary, not a class: it goes into the save and into the
## kernel's outcome dictionaries as it is, and GameState.to_dict / from_dict
## round-trip it with no code of their own.

## The key of an English sentence an older save holds where a message now
## stands. The screen shows params.text as it is.
const LEGACY := "legacy.text"


## A message with `key` and `params`. Asserts that every param is a whole
## number, a bool, a String (an id or a code), a message, or an Array of them.
static func make(key: String, params: Dictionary = {}) -> Dictionary:
	for k: Variant in params:
		assert(_plain(params[k]),
			"Msg %s: param %s must be an int, bool, id, message or a list of them, not %s" % [
				key, str(k), type_string(typeof(params[k]))])
	return {"key": key, "params": params}


static func _plain(v: Variant) -> bool:
	if v is Array:
		return (v as Array).all(func(x: Variant) -> bool: return _plain(x))
	return v is int or v is bool or v is String or v is StringName or is_message(v)


## Whether `v` is a message ({key, params}).
## A person named by id: the screen words their name in the current language.
static func person(id: String) -> Dictionary:
	return make("words.person", {"character": id})


static func is_message(v: Variant) -> bool:
	return v is Dictionary and (v as Dictionary).has("key") and (v as Dictionary).has("params")


## Nothing to say: a legal order.
static func ok() -> Dictionary:
	return {"key": "", "params": {}}


## The key prefix of a developer diagnostic (I18N.md §5).
const DIAG := "diag."


## A developer diagnostic: an integrity or migration reason the player reads
## only as a stable code with its raw params, after a translated sentence
## (CampaignMessages), for a bug report. Never translated: no language's
## table holds a `diag.` key. `code` is "<file>.<what>".
static func diag(code: String, params: Dictionary = {}) -> Dictionary:
	return make(DIAG + code, params)


## An older save's English sentence as a message; "" is ok().
static func legacy(text: String) -> Dictionary:
	return ok() if text == "" else {"key": LEGACY, "params": {"text": text}}


## The key of words a language model wrote (I18N.md §6): a typed order's world
## delta reason. Shown as written, in the language it was written in.
const MODEL := "model.text"


## Words the model wrote, kept as written; "" (or blank) is ok(), so a
## reasonless model delta is still refused (WorldLedger, Msg.is_blank).
static func model(text: String) -> Dictionary:
	return ok() if text.strip_edges() == "" else {"key": MODEL, "params": {"text": text}}


## Whether `v` gives no reason: Msg.ok(), or a blank sentence. A change the kernel records never goes without one.
static func is_blank(v: Variant) -> bool:
	return is_ok(v) if v is Dictionary else String(v).strip_edges() == ""


## Whether `m` says nothing (a legal order). Takes a message, or a
## String, where "" is nothing.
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


## A whole number as every text writes it: 12,500.
static func num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## A whole number with its thousands grouped: 1240 → "1,240", -5000 → "-5,000".
static func grouped(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out
