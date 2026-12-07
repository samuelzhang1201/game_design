class_name OrderWords
extends RefCounted
## The player's words for a message (Msg; docs/design/I18N.md): why an order
## was refused, today. The engine and Game hand over {key, params}; this looks
## the key up in the current language's table (locale/<lang>.po) and fills in
## the params, naming each id from the data in that language.
##
## A param's NAME says how it is shown:
##   regiment, manor, building, focus, flow, kingdom, market, town — an id,
##     shown as its name (a building's and a focus's in lower case, as they
##     stand mid-sentence in English);
##   pool — a goods pool code, shown through the table ("goods.pool.<code>");
##   rate — a workshop rate, shown as its word; rates — "r1,r2,…", the words
##     joined;
##   anything else — shown as it is (numbers, codes, raw ids such as code,
##     building_id, focus_id, market_id).
## A placeholder written with a capital first letter ({Flow}) gets the same
## name with its first letter in upper case, for a sentence that opens with it.

## The words for `m` in the current language; "" for a message that says
## nothing. A String is a sentence an engine source still writes itself
## (I18N.md, "Migration order"): it is shown as it is.
static func text(data: DataRepository, state: GameState, m: Variant) -> String:
	if not m is Dictionary:
		return String(m)
	var key := String((m as Dictionary).get("key", ""))
	if key == "":
		return ""
	var params: Dictionary = (m as Dictionary).get("params", {})
	return String(TranslationServer.translate(key)).format(args(data, state, params))


## Whether `m` refuses (says something). Same as `not Msg.is_ok(m)`.
static func refuses(m: Variant) -> bool:
	return not Msg.is_ok(m)


## The placeholder values for `params`: every param by its own name and by
## its name with a capital first letter.
static func args(data: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in params:
		var name := String(k)
		var shown := __shown(data, state, name, params[k])
		out[name] = shown
		out[name.left(1).to_upper() + name.substr(1)] = shown.left(1).to_upper() + shown.substr(1)
	return out


static func __shown(data: DataRepository, state: GameState, name: String, value: Variant) -> String:
	var id := str(value)
	match name:
		"regiment":
			return String(Units.row(data, id, state).get("label", id))
		"manor":
			return MapManors.label_of(data, int(value))
		"building":
			return String((data.manor_buildings.get(id, {}) as Dictionary).get("label", id)).to_lower()
		"focus":
			return String((data.manor_focus.get(id, {}) as Dictionary).get("label", id)).to_lower()
		"flow":
			return String((data.ledger_governance.get(id, {}) as Dictionary).get("label", id))
		"kingdom":
			return MarketSystem.label_of(data, id)
		"market":
			var burg := String((data.world_table("economy", "markets").get(id, {}) as Dictionary).get("center_burg", ""))
			return String((data.burgs.get(burg, {}) as Dictionary).get("label", burg))
		"town":
			return String((data.burgs.get(id, {}) as Dictionary).get("label", id))
		"pool":
			return String(TranslationServer.translate("goods.pool." + id))
		"rate":
			return WorkshopSystem.rate_word(data, int(value))
		"rates":
			var words: Array = []
			for r: String in id.split(",", false):
				words.append(WorkshopSystem.rate_word(data, int(r)))
			return ", ".join(words)
	return id
