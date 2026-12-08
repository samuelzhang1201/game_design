class_name CardArt
extends RefCounted
## The art a map card wears. The kernel's cards carry only what decides it —
## an army's `piece`, a manor's `estate` ("<focus>_<tier>"), a courier's
## `courier_kind` and `foul_weather`, a production row's `good` — and this
## finds the painting or icon in GameArt's tables (docs/architecture/
## ARCHITECTURE_CHANGES.md step 11: no art path is made in scripts/kernel/).


## The card's painting path, or "" when it has none or none is installed.
static func painting(card: Dictionary) -> String:
	match String(card.get("kind", "")):
		"army":
			var piece := String(card.get("piece", ""))
			return GameArt.path(GameArt.ARMY_PAINTINGS, piece) if piece != "" else ""
		"manor":
			var estate := String(card.get("estate", ""))
			return GameArt.path(GameArt.ESTATE_PAINTINGS, estate) if estate != "" else ""
		"courier":
			return courier_painting(String(card.get("courier_kind", "")), bool(card.get("foul_weather", false)))
	return ""


## A courier's painting: the foul-weather one when the weather is foul and
## that art is installed, else the kind's own (spec 2026-09-28-courier-art §4).
static func courier_painting(kind: String, foul_weather: bool) -> String:
	var foul := GameArt.path(GameArt.COURIER_PAINTINGS, "foul")
	if foul_weather and foul != "":
		return foul
	return GameArt.path(GameArt.COURIER_PAINTINGS, kind)


## A good's colour icon on the cards, or "" when it is not installed.
static func good_icon(good: String) -> String:
	return GameArt.path(GameArt.GOODS_ICONS, good)


## A good's mark on the map's badges (the grey art), or "".
static func good_mark(good: String) -> String:
	return GameArt.path(GameArt.GOODS_MARKS, good)
