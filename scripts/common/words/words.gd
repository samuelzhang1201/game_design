class_name Words
extends RefCounted
## The player's words for a message (Msg; docs/design/I18N.md). The kernel
## and the session hand over {key, params}; this looks the key up in the current
## language's table (locale/<lang>.po) and fills in the params, naming each
## id from the data in that language. The one place authored text becomes
## words: every screen, view and voice that shows a message calls it.
##
## A param's NAME says how it is shown:
##   regiment, manor, building, focus, flow, kingdom, market, town, province,
##     law — an id, shown as its name (a building's, a focus's and a law's in
##     lower case, as they stand mid-sentence in English);
##   character — a character id, shown as that person's name in the current
##     language (person_name);
##   prereq — a building id, shown like building (the one that must stand
##     first);
##   land — a building's land tokens ("coast|town|focus:<id>|<biome id>"), each
##     in words (manor.land.<token>, a focus's or a biome's name in lower
##     case), joined by words.or; "any" or nothing is manor.land.nothing;
##   stance — a reason's stance code (approves, opposes, favours, supports),
##     its word ("opinion.stance.<code>"); axis — an ideology axis, its word
##     ("ideology.axis.<code>", "realm" for the realm as a whole);
##   season — a season ("spring", any case), its word in lower case
##     ("calendar.season.<code>");
##   pool — a goods pool code, shown through the table ("goods.pool.<code>");
##   arm — an arm code, its word ("army.arm.<code>"); band — a supply band,
##     its word ("army.morale.<band>");
##   good — a good's code, its name in lower case (the map pack's goods.csv,
##     mirrored);
##   rate — a workshop rate, shown as its word; rates — "r1,r2,…", the words
##     joined;
##   law_label — a law's label as it stands; value_word — a law value's word
##     (law.value_<v>, else the value capitalised); channel — a law effect
##     channel's word (law.channel_<c>, else the code spaced); law_phrase —
##     "<law>:<value>", a law at a value in words (Words.law_phrase);
##   *_signed — a signed whole number, "+2", "−21" (a real minus sign);
##   *_tenths — a signed figure in tenths, "+0.4" (a real minus sign);
##     *_figure_tenths drops a whole figure's ".0" ("−2");
##   a message — its own words, nested; a list — each worded, joined by
##     words.sep (words.comma for a list named `items`, words.semi for
##     `clauses`, a line break for `lines`);
##   seat — a council seat's code, its name (council_seats.csv's label, in
##     the current language); trait — a character trait's code, its
##     name (character_traits.csv's label);
##   story_title, story_scene — an event id, its title / its scene from the
##     story documents in the current language (story_title, story_scene);
##   *_lower, *_upper — the name without the suffix, in lower / upper case;
##   *_from, *_to — shown as the name without the suffix, for a message that
##     names two of a kind (kingdom_from, kingdom_to; focus_from);
##   line_state — a supply line's state (SupplyLines), its word; dev_axis — a
##     development axis, its name; tick — a month by its tick, as its season,
##     place in the season and year (Calendar.month);
##   phase — how a unit is fighting (BattleOrderRule.PHASES), its word;
##   anything else — shown as it is (numbers, codes, raw ids such as code,
##     building_id, focus_id, market_id).
## A placeholder written with a capital first letter ({Flow}) gets the same
## name with its first letter in upper case, for a sentence that opens with it;
## one written with _lower ({kind_lower}) gets it in lower case, for a label
## that stands inside a sentence. One written with _as_days or _as_months
## ({days_as_days}) gets a number as a length of time: "1 day", "4 days".
## A message with a param `n` reads its key's plural form for n: the key must
## have one (msgid_plural in the table), or English shows the key.

## The words for `m` in the current language; "" for a message that says
## nothing. A String is a sentence a kernel source still writes itself
## (I18N.md, "Migration order"): it is shown as it is.
static func text(data: DataRepository, state: GameState, m: Variant) -> String:
	if not m is Dictionary:
		return m if m is String else str(m)
	var key := String((m as Dictionary).get("key", ""))
	if key == "":
		return ""
	var params: Dictionary = (m as Dictionary).get("params", {})
	if key.begins_with(Msg.DIAG):
		return diagnostic(data, state, key.trim_prefix(Msg.DIAG), params)
	var template := String(TranslationServer.translate_plural(key, key, int(params["n"]))) \
		if params.has("n") else String(TranslationServer.translate(key))
	var filled := args(data, state, params)
	if template.contains("_as_days}") or template.contains("_as_months}"):
		__add_spans(params, filled)
	if template.contains("_realm}"):   # a realm slot (invariant 5): the map pack's name
		var slots := data.realm_vars()
		for slot: String in slots:
			if not filled.has(slot):
				filled[slot] = slots[slot]
	return template.format(filled)


## A screen's own line: the table's `key` with `params`, worded as Words.text
## words a message. The kernel hands messages; a screen names its own lines
## (ui.<screen>.<what>) here.
static func say(data: DataRepository, state: GameState, key: String, params: Dictionary = {}) -> String:
	return text(data, state, Msg.make(key, params))


## A line of a letter: "label: what it says", or the sentence alone for a fact with no label.
static func fact_line(data: DataRepository, state: GameState, fact: Missive.Fact) -> String:
	var label := text(data, state, fact.label)
	var told := text(data, state, fact.told())
	return told if label == "" else "%s: %s" % [label, told]


## A developer diagnostic as the player reads it (Msg.diag): its code, then
## its params' values in their names' order, each as it is (a message nested
## worded) — "day_resolution.cursor_not_whole: substep_count". Never translated.
static func diagnostic(data: DataRepository, state: GameState, code: String, params: Dictionary) -> String:
	var names: Array = params.keys()
	names.sort()
	var values: Array = names.map(func(n: Variant) -> String: return text(data, state, params[n]))
	return code if values.is_empty() else "%s: %s" % [code, ", ".join(values)]


## A realm's name in the current language: a kingdom's is one in every language, that of a realm without a
## state behind it (Kingdom.named) is worded.
static func realm_name(data: DataRepository, code: String) -> String:
	var named: Variant = data.realm_named(code)
	return text(data, null, named) if Msg.is_message(named) else str(named)


## The word for a code from a table of code words: `prefix`.`code`
## ("army.arm", "infantry" → "foot").
static func word(prefix: String, code: String) -> String:
	return String(TranslationServer.translate(prefix + "." + code))


## A hazard's name in the current language: a message (one the kernel laid,
## hazard.label.*) worded; a map pack's label (Hazard.label holds it as a plain
## string) from the mirrored line of its zone (HazardZone); a label no zone
## holds as it stands.
static func hazard_name(data: DataRepository, state: GameState, label: Variant) -> String:
	if Msg.is_message(label):
		return text(data, state, label)
	for zone: HazardZone in data.zones.values():
		if zone.label == str(label):
			return text(data, state, zone.named())
	return str(label)


## A person's name in the current language. The authored name is a mirrored cell
## (data/words/words.csv), so a title or an epithet in it reads in the player's
## language; a name the state holds that the data did not author (an older
## save's, a fixture's) is shown as it stands; the id for someone neither holds.
static func person_name(data: DataRepository, state: GameState, id: String) -> String:
	var held: Character = state.characters.get(id) as Character if state != null else null
	var person := data.authored_person(id)
	if person != null and (held == null or held.display_name == person.display_name):
		return text(data, state, person.named())
	return held.display_name if held != null else id


## An event's title from the story documents in the current language: the
## language's document (game_story/<lang>/…, StorySource) when it holds the entry,
## else the English; "" for an event with no title.
static func story_title(data: DataRepository, event_id: String) -> String:
	var own := String(__story(TranslationServer.get_locale())["titles"].get(event_id, ""))
	return data.fill_realms(own) if own != "" else String(data.event_titles.get(event_id, ""))


## An event's scene from the story documents in the current language, as
## story_title.
static func story_scene(data: DataRepository, event_id: String) -> String:
	var own := String(__story(TranslationServer.get_locale())["scenes"].get(event_id, ""))
	return data.fill_realms(own) if own != "" else String(data.event_scenes.get(event_id, ""))


## A language's story documents read once ("zh_CN" reads "zh_CN", else "zh"):
## {scenes, titles}, both empty for a language with none. The files are the same
## for every campaign.
static var __stories: Dictionary = {}


static func __story(locale: String) -> Dictionary:
	if not __stories.has(locale):
		var lang := locale if DirAccess.dir_exists_absolute(StorySource.locale_root(locale)) else locale.get_slice("_", 0)
		var root := StorySource.locale_root(lang)
		__stories[locale] = {"scenes": StorySource.load_all_scenes(root), "titles": StorySource.load_all_titles(root)} \
			if lang != "" and DirAccess.dir_exists_absolute(root) else {"scenes": {}, "titles": {}}
	return __stories[locale]


## A resource's, a stat's or an arm's name from data/screens/ui/resource_icons.csv in
## the current language (mirrored); `fallback` (else the key) for a key the table lacks.
static func icon_label(data: DataRepository, key: String, fallback: String = "") -> String:
	var row: ResourceName = data.resource_icons.get(key)
	return text(data, null, row.named()) if row != null else (fallback if fallback != "" else key)


## A law's name in the current language (laws.csv's label, mirrored), the
## code for a law the data does not hold.
static func law_label(data: DataRepository, law: String) -> String:
	var d := LawSystem.def(data, law)
	return text(data, null, d.named()) if d != null else law


## A law value's word (law.value_<v>: "On", "Protect"), else the value
## capitalised.
static func value_word(value: String) -> String:
	return __or("law.value_" + value, value.capitalize())


## A law at a value in words, for a reason line: law.phrase_<law>_<value>
## when the table has one; else a toggle's label ("register prisoners",
## "… off"), a choice's value and label ("allow plunder").
static func law_phrase(data: DataRepository, law: String, value: String) -> String:
	var own := "law.phrase_%s_%s" % [law, value]
	if __has(own):
		return String(TranslationServer.translate(own))
	var d := LawSystem.def(data, law)
	var p := {"law": law_label(data, law).to_lower(), "value": value_word(value).to_lower()}
	if d != null and d.kind == LawRule.TOGGLE:
		return String(TranslationServer.translate("law.phrase_toggle_on" if value == "on" else "law.phrase_toggle")).format(p)
	return String(TranslationServer.translate("law.phrase_choice")).format(p)


## A building's name in the current language, the code for one the data does not hold.
static func building_name(data: DataRepository, code: String) -> String:
	return text(data, null, data.manor_buildings[code].named()) if data.manor_buildings.has(code) else code


## The name of a manor's chief good's work, likewise.
static func focus_name(data: DataRepository, code: String) -> String:
	return text(data, null, data.manor_focus[code].named()) if data.manor_focus.has(code) else code


## A building's land tokens in words: "the coast or a town".
static func land(data: DataRepository, tokens: String) -> String:
	var parts: Array = []
	for raw: String in tokens.split("|"):
		var tok := raw.strip_edges()
		match tok:
			"", "any":
				continue
			"coast":
				parts.append(String(TranslationServer.translate("manor.land.coast")))
			"high":
				parts.append(String(TranslationServer.translate("manor.land.high")))
			"peak":
				parts.append(String(TranslationServer.translate("manor.land.peak")))
			"town":
				parts.append(String(TranslationServer.translate("manor.land.town")))
			_:
				if tok.begins_with("focus:"):
					parts.append(focus_name(data, tok.substr(6)).to_lower())
				else:
					parts.append(text(data, null, data.biomes[int(tok)].named()).to_lower() if data.biomes.has(int(tok)) else tok.to_lower())
	if parts.is_empty():
		return String(TranslationServer.translate("manor.land.nothing"))
	return String(TranslationServer.translate("words.or")).join(parts)


## A copy of `value` with every message inside it in words: a presentation
## builder's card or snapshot, worded once by the screen that shows it. Arrays
## and Dictionaries are walked; anything else is kept as it is.
static func worded(data: DataRepository, state: GameState, value: Variant) -> Variant:
	if Msg.is_message(value):
		return text(data, state, value)
	if value is Array:
		return (value as Array).map(func(v: Variant) -> Variant: return worded(data, state, v))
	if value is Dictionary:
		var out := {}
		for k: Variant in value:
			out[k] = worded(data, state, value[k])
		return out
	return value


## The words for each of `ms`, in order.
static func each(data: DataRepository, state: GameState, ms: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for m: Variant in ms:
		out.append(text(data, state, m))
	return out


## Whether `m` refuses (says something). Same as `not Msg.is_ok(m)`.
static func refuses(m: Variant) -> bool:
	return not Msg.is_ok(m)


## Adds each whole number of `params` as a length of time, under its name with
## _as_days ("1 day", "4 days") and _as_months.
static func __add_spans(params: Dictionary, filled: Dictionary) -> void:
	for k: Variant in params:
		if str(params[k]).is_valid_int():
			var n := int(str(params[k]))
			filled["%s_as_days" % k] = String(TranslationServer.translate_plural("words.days", "words.days", n)).format({"n": n})
			filled["%s_as_months" % k] = String(TranslationServer.translate_plural("words.months", "words.months", n)).format({"n": n})


## The placeholder values for `params`: every param by its own name, by its
## name with a capital first letter, and by its name with _lower.
static func args(data: DataRepository, state: GameState, params: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in params:
		var name := String(k)
		var shown := __shown(data, state, name, params[k])
		out[name] = shown
		out[name.left(1).to_upper() + name.substr(1)] = shown.left(1).to_upper() + shown.substr(1)
		out[name + "_lower"] = shown.to_lower()
	return out


## The param names this formatter looks up or reformats by name (__shown's
## match): a value handed under one is read as that kind's code. A plain value
## takes another name (test_words checks the UI's own lines).
const RESERVED: Array[String] = ["regiment", "character", "manor", "building", "prereq", "land", "focus", "flow",
	"kingdom", "market", "town", "province", "law", "arm", "law_label", "value_word", "channel", "law_phrase",
	"band", "stance", "axis", "pool", "season", "rate", "rates", "seat", "trait", "column", "story_title", "story_scene", "good", "fate", "phase", "tactic",
	"line_state", "dev_axis", "tick", "hazard"]


static func __shown(data: DataRepository, state: GameState, name: String, value: Variant) -> String:
	# the case suffixes first, so a message under one is cased too
	if name.ends_with("_lower"):
		return __shown(data, state, name.trim_suffix("_lower"), value).to_lower()
	if name.ends_with("_upper"):
		return __shown(data, state, name.trim_suffix("_upper"), value).to_upper()
	if Msg.is_message(value):
		return text(data, state, value)
	if value is Array:
		var sep := "words.comma" if name == "items" else ("words.semi" if name == "clauses" else "words.sep")
		return ("\n" if name == "lines" else String(TranslationServer.translate(sep))).join(
			(value as Array).map(func(v: Variant) -> String: return __shown(data, state, "", v)))
	if name.ends_with("_from") or name.ends_with("_to"):
		return __shown(data, state, name.trim_suffix("_from").trim_suffix("_to"), value)
	var id := str(value)
	if name.ends_with("_signed"):
		return ("+%d" % int(value)) if int(value) >= 0 else "−%d" % absi(int(value))
	if name.ends_with("_figure_tenths"):
		return __signed_tenths(int(value), true)
	if name.ends_with("_tenths"):
		return __signed_tenths(int(value), false)
	match name:
		"regiment":
			var company := Companies.of_unit(data, state, id)
			return text(data, state, company.named()) if company != null else Units.label_of(data, id, state, id)
		"character":
			return person_name(data, state, id)
		"hazard":
			return hazard_name(data, state, id)
		"manor":
			return MapManors.label_of(data, int(value))
		"building", "prereq":
			return building_name(data, id).to_lower()
		"land":
			return land(data, id)
		"focus":
			return focus_name(data, id).to_lower()
		"flow":
			return text(data, null, data.ledger_governance[id].named()) if data.ledger_governance.has(id) else id
		"kingdom":
			return realm_name(data, id)
		"market":
			return data.burg_label(data.market_towns.get(id, ""))
		"town":
			return data.burg_label(id)
		"province":
			return data.province_label(id)
		"law":
			return law_label(data, id).to_lower()
		"arm":
			return String(TranslationServer.translate("army.arm." + id))
		"law_label":
			return law_label(data, id)
		"value_word":
			return value_word(id)
		"channel":
			return __or("law.channel_" + id, id.replace("_", " "))
		"law_phrase":
			var at := id.find(":")
			return law_phrase(data, id.left(at), id.substr(at + 1))
		"band":
			return String(TranslationServer.translate("army.morale." + id))
		"stance":
			return String(TranslationServer.translate("opinion.stance." + id))
		"axis":
			return String(TranslationServer.translate("ideology.axis." + id))
		"pool":
			return String(TranslationServer.translate("goods.pool." + id))
		"season":
			return String(TranslationServer.translate("calendar.season." + id.to_lower()))
		"column":
			return word("ui.missive.column", id)
		"rate":
			return text(data, state, WorkshopSystem.rate_word(data, int(value)))
		"good":
			return text(data, null, data.goods[id].named()).to_lower() if data.goods.has(id) else id
		"fate":
			return String(TranslationServer.translate("battle.duel.fate." + id))
		"tactic":
			return String(TranslationServer.translate("battle.tactic.name." + id))
		"phase":
			return String(TranslationServer.translate("battle.phase." + id))
		"line_state":
			return String(TranslationServer.translate("supply.line." + id))
		"dev_axis":
			return String(TranslationServer.translate("development.axis." + id))
		"tick":
			return text(data, state, Calendar.month(int(value)))
		"story_title":
			return story_title(data, id)
		"story_scene":
			return story_scene(data, id)
		"seat":
			return text(data, state, data.seats[id].named()) if data.seats.has(id) else id
		"trait":
			return text(data, state, data.traits[id].named()) if data.traits.has(id) else id
		"rates":
			var words: Array = []
			for r: String in id.split(",", false):
				words.append(text(data, state, WorkshopSystem.rate_word(data, int(r))))
			return String(TranslationServer.translate("words.comma")).join(words)
	return id


## A signed figure from tenths: "+0.4", "−2.0"; `drop_zero` gives a whole one
## without ".0" ("−2"). The minus is a real minus sign.
static func __signed_tenths(tenths: int, drop_zero: bool) -> String:
	var sign := "+" if tenths >= 0 else "−"
	var a := absi(tenths)
	if drop_zero and a % 10 == 0:
		return "%s%d" % [sign, a / 10]
	return "%s%d.%d" % [sign, a / 10, a % 10]


static func __has(key: String) -> bool:
	return String(TranslationServer.translate(key)) != key


## The table's words for `key`, or `fallback` when it has none.
static func __or(key: String, fallback: String) -> String:
	return String(TranslationServer.translate(key)) if __has(key) else fallback
