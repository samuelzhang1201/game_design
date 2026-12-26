class_name MissiveWriter
extends RefCounted
## The letters that gather a day's events for the king: the marshal's supply and conduct dispatches, the
## battle report with its sieges and raids, and the hosts' news. Any other letter is written by its own
## subject (KERNEL_INTERNALS.md §7); MissiveLog files them all.

## The day's event of a town's militia gone home (TownMilitia.stand_down).
const MILITIA_HOME := "militia_stood_down"


## A letter of supply news (ArmyLetters says which events go into one): a fact per event, or one for
## all the regiments that ran low, or out, on the same day at the same town, and for an empty town.
static func supply_dispatch(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var shared := __regiments_by(events.filter(func(e: Dictionary) -> bool: return e["type"] in ["low", "empty", "town_dry"]))
	for i in events.size():
		var e: Dictionary = events[i]
		var with: Array = shared.get(__sort_of(e), [])
		if with.size() > 1 and with[0] != e["regiment"]:
			continue
		if with.size() > 1 and e["type"] != "town_dry":
			facts.append(Missive.Said.new("supply_%d" % i, Msg.make("letter.label.supply_" + String(e["type"])),
				Msg.make("letter.supply.low_all" if e["type"] == "low" else "letter.supply.empty_all", {"regiments": names_of(with),
					"days": int(repo.bal("army_supply_low_days")), "fed": _fed_from(String(e.get("town", "")))})))
			continue
		var reg := String(e["regiment"])
		var town := String(e.get("town", ""))
		var words := {"regiment": reg, "town": town}
		var text: Variant = ""
		var fact: Variant = Msg.make("letter.label.supply_" + String(e["type"]))
		match String(e["type"]):
			"front", "front_cleared":
				# a line whose town lies ahead of its column:
				# order.supply.front_news / front_cleared_news
				var key := "front_news" if String(e["type"]) == "front" else "front_cleared_news"
				text = Msg.make("letter.supply.sentence", {"line": SupplyLines.event_words(repo, state, e, key)})
				fact = _data_label(repo, key, fact)
			"set_out":
				# a supply warrant delivered: the wagons leave the town
				text = Msg.make("letter.supply.sentence", {"line": SupplyLines.event_words(repo, state, e, "set_out_news")})
				fact = _data_label(repo, "set_out_news", fact)
			"cut":
				words["kingdom"] = String(e["by"])
				if e.has("at"):
					words["place"] = MapManors.place_label(repo, state, e["at"])
				text = Msg.make("letter.supply.cut_near" if e.has("at") else "letter.supply.cut", words)
			"town_low", "low":
				words["days"] = int(e["days"]) if String(e["type"]) == "town_low" else int(repo.bal("army_supply_low_days"))
				words["fed"] = _fed_from(town)
				text = Msg.make("letter.supply.town_low_today" if int(words["days"]) == 0 else "letter.supply." + String(e["type"]), words)
			"empty":
				words["fed"] = _fed_from(town)
				text = Msg.make("letter.supply.empty", words)
			"town_dry":
				words["from"] = SupplyLines.fed_from_words(repo, "" if bool(e.get("realm", false)) else String(e.get("depot", "")))
				text = Msg.make("letter.supply.town_dry", words)
			_:   # opened, restored, cancelled, order_lost
				text = Msg.make("letter.supply." + String(e["type"]), words)
		facts.append(Missive.Said.new("supply_%d" % i, fact, text))
	return __army_letter(repo, state, "truth", events, facts)


## The Marshal's letter of `facts` about `events`, as ArmyLetters titles it, places it and lets it grow.
static func __army_letter(repo: DataRepository, state: GameState, column: String, events: Array,
		facts: Array[Missive.Fact]) -> Missive:
	var about := ArmyLetters.about(events)
	var letter := Missive.new("supply", column, state.absolute_day(),
		ArmyLetters.subject(repo, state, about), ArmyLetters.title(about), facts)
	letter.supply = Missive.SupplyNews.new()
	letter.supply.about = about
	return letter


## What makes two of a day's events one line: the same kind at the same town.
static func __sort_of(e: Dictionary) -> String:
	return "%s@%s" % [e["type"], e.get("town", "")]


## The regiments of `events`, by `__sort_of`, in the events' order.
static func __regiments_by(events: Array) -> Dictionary:
	var out: Dictionary = {}
	for e: Dictionary in events:
		(out.get_or_add(__sort_of(e), []) as Array).append(String(e["regiment"]))
	return out


## "A, B and C" of regiments; one alone is its name.
static func names_of(codes: Array) -> Dictionary:
	var labels: Array = codes.map(func(code: String) -> Dictionary: return Msg.make("words.regiment", {"regiment": code}))
	if labels.size() == 1:
		return labels[0]
	return Msg.make("words.and", {"items": labels.slice(0, -1), "last": labels.back()})


## A conduct event's message key, by its type.
const CONDUCT_KEYS := {"forage_unlawful": "conduct.forage_unlawful", "forage_incident": "conduct.forage_incident",
	"forage_havoc": "conduct.forage_havoc", "stripped_bare": "conduct.stripped_bare",
	"deserting": "conduct.deserting", "deserting_big": "conduct.deserting_big"}


## A letter of the marshal's on desertion or plunder (ArmyLetters says which events go into
## one; each carries its regiment); each fact a message
## (conduct.<type>), the regiments men slipped away from all in one, and after the plunder that
## cost the crown's name, by how much and why (conduct.crown_answers).
static func conduct_dispatch(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var deserted: Array = __regiments_by(events).get("deserting@", [])
	for i in events.size():
		var e: Dictionary = events[i]
		var type := String(e["type"])
		if type == "deserting" and deserted.size() > 1:
			if deserted[0] == e["regiment"]:
				facts.append(Missive.Said.new("conduct_%d" % i, Msg.make("letter.label.conduct_deserting"),
					Msg.make("conduct.deserting_all", {"regiments": names_of(deserted)})))
			continue
		var reg := String(e["regiment"])
		var prov := String(e.get("province", ""))
		var params := {}
		match type:
			"forage_unlawful":
				params = {"regiment": reg, "province": prov}
			"forage_incident":
				params = {"regiment": reg, "province": prov, "kingdom": String(e.get("kingdom", ""))}
			"forage_havoc", "stripped_bare":
				params = {"province": prov}
			_:
				params = {"regiment": reg}
		facts.append(Missive.Said.new("conduct_%d" % i, Msg.make("letter.label.conduct_" + type),
			Msg.make(CONDUCT_KEYS.get(type, "conduct.deserting"), params)))
		if int(e.get("legitimacy", 0)) > 0:
			facts.append(Missive.Said.new("conduct_%d_crown" % i, Msg.make("letter.label.conduct_crown_answers"),
				Msg.make("conduct.crown_answers", {"regiment": reg, "legitimacy": int(e["legitimacy"])})))
	return __army_letter(repo, state, "credible", events, facts)


## A supply event's label: its row's (order.supply.<key>.label).
static func _data_label(_repo: DataRepository, key: String, _fallback: Variant) -> Variant:
	return SupplyLines.words(key, {}, "label")


static func _fed_from(town: String) -> Dictionary:
	return Msg.make("letter.supply.fed_from", {"town": town}) if town != "" else Msg.make("letter.supply.no_point")


## --- The battle report -------------


## What battles, sieges and raids did in ONE letter, like supply_dispatch (a fact
## per event, in the order they came): where they met, who joined, how the days
## of fighting went and what they cost (`_round_facts`), who broke, who left the
## field and how each battle ended. Which days a battle's letter covers is
## BattleLetters'. Numbers are the events' own; nothing is
## recomputed here. About the first of the player's regiments in the fights.
##
## The day's siege news (SiegeSystem.news: begin, starving, repulsed, fallen,
## lifted, liberated) rides in the same letter, a line each after the
## fighting, the town by name and the figures the events carry
## (`letter.battle.siege_*`); a letter of siege news alone is about the town.
## The day's raid news (RaidSystem.news: raid_begin, raid_spoils) follows the
## same way (`letter.battle.raid_*`, the place and the event's figures); a
## letter of raid news alone is about the first raid's place. A fall's cost
## (DefeatSystem: defeat_*) follows its siege_fallen line (`_defeat_fact`). A
## crown town's militia gone home is siege news too (`_militia_fact`).
static func battle_report(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var pick := state.absolute_day()   # names a declined fight's fact
	var at: Dictionary = {}       # battle id -> what carries its place: an event, else the battle
	var rounds: Dictionary = {}   # battle id -> its round event today
	var first_battle := -1
	var siege_town := ""
	var raid_at: Dictionary = {}  # the first raid line's event (its place)
	var declined_at: Dictionary = {}  # the first declined contact (battle id -1, its own place)
	for e: Dictionary in events:
		if String(e["kind"]) == "declined":
			declined_at = e if declined_at.is_empty() else declined_at
			continue
		if String(e["kind"]).begins_with("raid_"):
			raid_at = e if raid_at.is_empty() else raid_at
			continue
		if String(e["kind"]).begins_with("siege_") or String(e["kind"]).begins_with("defeat_") or String(e["kind"]) == MILITIA_HOME:
			siege_town = String(e["town"]) if siege_town == "" else siege_town
			continue
		var id := int(e["battle_id"])
		first_battle = id if first_battle < 0 else first_battle
		if not at.has(id):
			at[id] = BattleSystem.place_of(state, id)
		if e.has("place_x_m"):
			at[id] = e
		if String(e["kind"]) == "round":
			rounds[id] = e
	var facts: Array[Missive.Fact] = []
	var first_mine := ""
	var gone: Dictionary = {}     # the units whose leaving is told: a round and the end of one day both name them
	for e: Dictionary in events:
		if String(e["kind"]).begins_with("siege_"):
			facts.append(_siege_fact(repo, state, e))
			continue
		if String(e["kind"]).begins_with("defeat_"):
			facts.append(_defeat_fact(repo, e))
			continue
		if String(e["kind"]) == MILITIA_HOME:
			facts.append(_militia_fact(repo, state, e))
			continue
		if String(e["kind"]).begins_with("raid_"):
			facts.append(Missive.Said.new("%s@%s.%d" % [e["kind"], e["host"], int(e.get("day", 0))], Msg.make("letter.label.raid"),
				MissiveLog.letter_words(String(e["kind"]), {"place": e.get("place", ""),
					"spoils": int(e.get("spoils", 0)), "plunder": int(e.get("plunder", 0))})))
			continue
		var id := int(e["battle_id"])
		var place: Variant = battle_place(repo, state, at.get(id, {}))
		match String(e["kind"]):
			"battle_event":
				var receipt_row: Dictionary = e.get("receipt", {})
				# the choice's reason, then each metric it moved, nested in turn
				var text: Variant = receipt_row.get("reason", "")
				for effect: Dictionary in receipt_row.get("effects", []):
					if effect.has("metric") and int(effect.get("delta", 0)) != 0:
						text = Msg.make("letter.battle_event.metric", {"text": text, "metric": __metric_word(repo, String(effect.metric)), "delta_signed": int(effect.get("delta", 0))})
				facts.append(Missive.Said.new(String(e.token), StorySource.title_of(repo, String(e.event_id), Msg.make("letter.label.battlefield_decision")), text))
			"start":
				facts.append(Missive.Said.new("start@%d" % id, Msg.make("letter.label.contact"), MissiveLog.letter_words("battle_start",
					{"att": _battle_names(repo, state, e, e["att"]), "def": _battle_names(repo, state, e, e["def"]),
						"place": place})))
			"declined":
				facts.append(Missive.Said.new("declined@%d.%s.%s" % [pick, ",".join(e["att"]), ",".join(e["def"])], Msg.make("letter.label.no_battle"),
					MissiveLog.letter_words("battle_declined", {"att": _battle_names(repo, state, e, e["att"]), "def": _battle_names(repo, state, e, e["def"]),
						"place": battle_place(repo, state, e)})))
			"join":
				facts.append(Missive.Said.new("join@%d.%s" % [id, e["code"]], Msg.make("letter.label.joined"),
					MissiveLog.letter_words("battle_join_" + String(e["side"]), {"unit": _fighter_label(repo, state, e, String(e["code"])),
						"place": place})))
			BattleEnvoys.STEP:
				facts.append(Missive.Said.new("envoys@%d.%d" % [id, int(state.absolute_day())], Msg.make("letter.label.envoys"),
					BattleEnvoysView.letter(e, place)))
			BattleKingsRite.STEP:
				facts.append(Missive.Said.new("rite@%d.%d" % [id, int(state.absolute_day())], Msg.make("letter.label.rite"),
					BattleRiteView.letter(e, place)))
			"duel":
				facts.append(Missive.Said.new("duel@%d.%d" % [id, int(state.absolute_day())], Msg.make("letter.label.duel"), _duel_words(e, place)))
			"round":
				_round_facts(repo, state, e, place, facts)
				__left_facts(repo, state, e, int(e["round"]), gone, facts)
			"break":
				for code: String in e["codes"]:
					if gone.has(code):
						continue
					gone[code] = true
					facts.append(Missive.Said.new("break@%d.%s" % [id, code], Msg.make("letter.label.broke"),
						MissiveLog.letter_words("battle_left_rout", {"unit": _fighter_label(repo, state, e, code)})))
			"withdrawal":
				__left_facts(repo, state, e, int(e["day"]), gone, facts)
			"end":
				__left_facts(repo, state, e, int(e["rounds"]), gone, facts)
				facts.append(Missive.Said.new("end@%d" % id, Msg.make("letter.label.result"),
					MissiveLog.letter_words(_end_key(repo, state, e, rounds.get(id, {})),
						{"place": place, "rounds": int(e["rounds"])})))
		if first_mine == "":
			first_mine = _first_mine(repo, state, e)
	var head: Dictionary = at.get(first_battle, {})
	if head.is_empty() and siege_town != "":
		var town_m := MapManors.target_point_m(repo, HostMind.KIND_TOWN, siege_town)
		head = {"town": siege_town, "place_x_m": town_m.x, "place_y_m": town_m.y}
	if head.is_empty() and not raid_at.is_empty():
		head = {"town": "", "place_x_m": int(raid_at["place_x_m"]), "place_y_m": int(raid_at["place_y_m"])}
	if head.is_empty():
		head = declined_at
	var pack := MapCoords.metres_to_pack(repo, Vector2i(int(head.get("place_x_m", 0)), int(head.get("place_y_m", 0))))
	var subject := MapTarget.regiment(first_mine).placed(pack) if first_mine != "" else MapTarget.point(pack)
	return Missive.new("battle", "credible", state.absolute_day(), subject,
		MissiveLog.letter_words("battle_title", {"place": battle_place(repo, state, head)}), facts)


## The courier carries the authored battle facts, not a second empty report.
static func king_report_payload(repo: DataRepository, state: GameState, events: Array) -> KingReport:
	var letter := battle_report(repo, state, events)
	var payload := KingReport.new()
	payload.title = letter.title
	for fact in letter.facts:
		payload.facts.append(fact.clone() as Missive.Fact)
	var realm := repo.resolve_realm("player_realm")
	for event: Dictionary in events:
		var id := int(event.get("battle_id", -1))
		if id < 0: continue
		if event.get("kind", "") == "end" and state.battle_records.has(str(id)):
			payload.details = BattleReport.for_realm(repo, state.battle_records[str(id)], realm, KingSystem.attends_event(repo, state, event))
		if event.get("kind", "") == "raid_spoils":
			var spoils := KingReport.Settlement.new()
			spoils.battle_id = id
			spoils.kind = "spoils"
			spoils.strategic = int(event.get("spoils", 0))
			spoils.keep("strategic")
			spoils.reason = Msg.make("letter.battle_spoils_at", {"place": event.get("place", Msg.make("letter.the_field"))})
			payload.settlements.append(spoils)
		var active := Battle.by_id(state, id)
		var codes := {}
		var participants: Array = []
		if active != null and not active.book.unit_entries.is_empty():
			participants = active.book.unit_entries.values()
		elif state.battle_records.has(str(id)):
			participants = state.battle_records[str(id)].participants
		for row: BattleRecord.UnitEntry in participants:
			codes[row.code] = true
		for code: String in codes:
			if ArmySystem.realm_of(repo, code, state) != realm: continue
			var unit := Units.record_or_start(repo, state, code)
			var reading := KingReport.UnitReading.new()
			reading.fit = MilitaryRoster.fit(state, code)
			reading.wounded = MilitaryRoster.living(state, code) - reading.fit
			reading.morale = unit.morale if unit != null else 0
			reading.supplies = unit.supplies if unit != null else 0
			reading.day = state.absolute_day()
			payload.unit_readings[code] = reading
		payload.custody = BattlePresentation.custody_observations(repo, state, realm, id)
	return payload


## One line of a fall's cost (DefeatSystem.on_town_lost):
## `letter.battle.<kind>` (defeat_town_lost) with the town's name and the event's own
## figures: the gold the treasury lost and the contentment's points. A figure
## of 0 has no clause: `_gold` (only gold lost), `_people` (only contentment),
## `_bare` (neither).
static func _defeat_fact(repo: DataRepository, e: Dictionary) -> Missive.Fact:
	var kind := String(e["kind"])
	var gold := int(e.get("gold", 0)) > 0
	var people := int(e.get("morale", 0)) > 0
	var key := kind if gold and people else kind + ("_gold" if gold else ("_people" if people else "_bare"))
	var town := String(e["town"])
	var vars := {"town": repo.burg_label(town),
		"gold": int(e.get("gold", 0)), "morale": int(e.get("morale", 0))}
	return Missive.Said.new("%s@%s.%d" % [kind, town, int(e.get("day", 0))], Msg.make("letter.label.cost"),
		MissiveLog.letter_words(key, vars))


## A town's militia gone home (TownMilitia.stand_down): `letter.battle.militia_home`, and with
## prisoners on its hands who took them over (`_handed`), that they were let go (`_freed`) or that
## the enemy freed them (`_lost`). Of a town the crown has lost only the prisoners are told
## (`letter.battle.militia_fallen_*`): the fall has its own line.
static func _militia_fact(repo: DataRepository, state: GameState, e: Dictionary) -> Missive.Fact:
	var town := String(e["town"])
	var crown := repo.resolve_realm("player_realm")
	var to := String(e["to"])
	var key := "militia_home" if MapOwnership.town_holder(repo, state, town) == crown else "militia_fallen"
	if int(e["prisoners"]) > 0:
		key += "_freed" if to == "" else ("_handed" if ArmySystem.realm_of(repo, to, state) == crown else "_lost")
	return Missive.Said.new("%s@%s.%d" % [MILITIA_HOME, town, int(e.get("day", 0))], Msg.make("letter.label.siege"),
		MissiveLog.letter_words(key, {"town": repo.burg_label(town),
			"prisoners": int(e["prisoners"]), "unit": _unit_label(repo, state, to)}))


## One line of siege news: `letter.battle.<kind>` (siege_begin as siege_sat_down, siege_starving,
## siege_breached, siege_ladders, siege_repulsed (siege_repulsed_ladders when
## the besiegers lost theirs in it), siege_fallen (siege_fallen_slain when no one of the
## garrison marched out), siege_lifted, siege_liberated), the enemy's as told of his host
## (MissiveLog.told_of), with the town's name and the event's own figures.
static func _siege_fact(repo: DataRepository, state: GameState, e: Dictionary) -> Missive.Fact:
	var kind := String(e["kind"])
	if kind == "siege_fallen" and int(e.get("garrison_out", 1)) == 0:
		kind = "siege_fallen_slain"     # no one of the garrison left to march out
	if kind == "siege_repulsed" and bool(e.get("ladders", false)):
		kind = "siege_repulsed_ladders"
	if kind == "siege_begin":
		kind = "siege_sat_down"
	var town := String(e["town"])
	var vars := {"town": repo.burg_label(town), "defend": int(e.get("defend", 0)), "days": int(e.get("days", 0)),
		"ways": int(e.get("ways", 0)), "closed": int(e.get("closed", 0))}
	return Missive.Said.new("%s@%s.%d" % [kind, town, int(e.get("day", 0))], Msg.make("letter.label.siege"),
		MissiveLog.letter_words(kind if kind.begins_with(SiegeSystem.OURS) else MissiveLog.told_of(state, String(e["host"]), kind), vars))


## --- Scouts and contact ---


## --- Word of the enemy ---------------


## The hosts' day (EnemyAi.step_day / think_day events) in ONE letter, a line
## per host that crossed the border (`host_advance`) or changed its mode
## (`host_mode`: SIEGE, RAID, WITHDRAW, RETREAT — `letter.battle.host_news_*`),
## and one for a host that goes on from the town it holds (`left`, moves_on);
## null when none of them is news. Where: a siege's or a raid's target, else the
## host's first column. No figure and no kernel reason (the enemy's morale and
## stores are not the crown's to read). Column `credible` when a siege or a raid
## is in it (the crown's own people see it), else `rumour`.
static func host_news(repo: DataRepository, state: GameState, events: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	var seen_close := false
	var first_at := Vector2.ZERO
	for e: Dictionary in events:
		var host := String(e.get("host", ""))
		var mode := "ADVANCE" if String(e["type"]) == "host_advance" else String(e.get("mode", ""))
		if String(e["type"]) == "host_mode" and mode == "ADVANCE":
			if not e.has("left"):
				continue                # setting out again from a stripped manor is no crossing
			mode = "MOVES_ON"
		if not mode in ["ADVANCE", "DEPLOYING", "SIEGE", "RAID", "WITHDRAW", "RETREAT", "MOVES_ON"]:
			continue
		var mind := HostMind.of(state, host)
		var at_m := _host_at_m(repo, state, host)
		if mode in ["DEPLOYING", "SIEGE", "RAID"] and mind != null and mind.target_id != "":
			at_m = MapManors.target_point_m(repo, mind.target_kind, mind.target_id)
			seen_close = true
		elif mode == "MOVES_ON":
			at_m = MapManors.target_point_m(repo, HostMind.KIND_TOWN, String(e["left"]))
			seen_close = true
		var at := MapCoords.metres_to_pack(repo, at_m)
		if facts.is_empty():
			first_at = at
		facts.append(Missive.Said.new("host@%s.%s" % [host, mode.to_lower()], Msg.make("letter.label.enemy"),
			MissiveLog.letter_words(MissiveLog.told_of(state, host, "host_news_" + mode.to_lower()), {"place": MapManors.place_label(repo, state, at)})))
	if facts.is_empty():
		return null
	return Missive.new("host_news", "credible" if seen_close else "rumour", state.absolute_day(),
		MapTarget.point(first_at), MissiveLog.letter_words("host_news_title", {}), facts)


## A host's first foe's place in whole metres (code order); its home with none.
static func _host_at_m(repo: DataRepository, state: GameState, host: String) -> Vector2i:
	for c: String in HostMind.regiments_of(state, host):
		return state.foes[c].at()
	return HostMind.home_m(repo, state, host)


## Where a battle was fought, in words ("" with no event to ask).
static func battle_place(repo: DataRepository, state: GameState, e: Dictionary) -> Variant:
	return "" if e.is_empty() else BattleSystem.event_place_label(repo, state, e)


## The days a battle was fought, one or several made one (BattleLetters.fold), told through the fog:
## how the last of them went, OUR side's dead and wounded exactly, the enemy's together as our men
## count them (KnownStrength.fallen); no side's strength and no odds (they would give the enemy's
## strength away). Then a line for each regiment of OURS that lost men or changed its morale, never a
## foe's.
static func _round_facts(repo: DataRepository, state: GameState, e: Dictionary, place: Variant,
		facts: Array[Missive.Fact]) -> void:
	var id := int(e["battle_id"])
	var n := int(e["round"])
	var from := int(e.get("from_round", n))
	var results: Dictionary = e["results"]
	var own := [0, 0]
	var foe_men := 0
	var ours: Array = []
	for code: String in results:
		var r: Dictionary = results[code]
		if _is_theirs(repo, state, e, code):
			foe_men += int(r["dead"]) + int(r["wounded"])
			continue
		ours.append(code)
		own[0] += int(r["dead"])
		own[1] += int(r["wounded"])
	var fallen := KnownStrength.fallen(repo, foe_men)
	var told := {"round": n, "place": place, "tier": BattleSystem.outcome_word(repo, String(e["tier"])),
		"own_dead": own[0], "own_wounded": own[1], "foe_lo": int(fallen["lo"]), "foe_hi": int(fallen["hi"])}
	if from == n:
		facts.append(Missive.Said.new("round@%d.%d" % [id, n], Msg.make("letter.label.battle_day", {"day": n}), MissiveLog.letter_words("battle_round", told)))
	else:
		told["from"] = from
		facts.append(Missive.Said.new("round@%d.%d-%d" % [id, from, n], Msg.make("letter.label.battle_days", {"from": from, "to": n}),
			MissiveLog.letter_words("battle_rounds", told)))
	ours.sort()
	for code: String in ours:
		var r: Dictionary = results[code]
		var morale := int(r["morale"])
		if int(r["dead"]) + int(r["wounded"]) == 0 and morale == 0:
			continue
		facts.append(Missive.Said.new("loss@%d.%d.%s" % [id, n, code], Msg.make("letter.label.losses"), MissiveLog.letter_words("battle_loss", {
			"unit": _fighter_label(repo, state, e, code), "dead": int(r["dead"]), "wounded": int(r["wounded"]),
			"morale": ("%+d" % morale).replace("-", "−") if morale != 0 else "0"})))


## A line for each unit that left the field in event `e` and is not in `gone` yet. One that broke
## here was told on the day it broke.
static func __left_facts(repo: DataRepository, state: GameState, e: Dictionary, on: int, gone: Dictionary, facts: Array[Missive.Fact]) -> void:
	for departure: Dictionary in e.get("left", []):
		var code := String(departure["code"])
		if gone.has(code) or (bool(departure.get("broke", false)) and String(departure["why"]) == "rout"):
			continue
		gone[code] = true
		facts.append(Missive.Said.new("left@%d.%d.%s" % [int(e["battle_id"]), on, code], Msg.make("letter.label.left_field"),
			MissiveLog.letter_words("battle_left_" + String(departure["why"]), {"unit": _fighter_label(repo, state, e, code)})))


## How a battle ended, from the player's side: the template key.
static func _end_key(repo: DataRepository, state: GameState, e: Dictionary, round_ev: Dictionary) -> String:
	var winner := String(e["winner"])
	if String(e["why"]) == "rounds":
		return "battle_end_draw"
	if String(e["why"]) == "withdrawn":
		return _withdrawn_key(repo, state, e)
	if String(e["why"]) in BattleEnvoys.ENDS.values():
		return "battle_end_" + String(e["why"])
	if winner == "":
		return "battle_end_none"
	# who held the field: the winning side's regiments, as they fought (the
	# round's list) or, with no round today, as they stood at the end
	var codes: Array = round_ev.get(winner, e[winner])
	if codes.is_empty():
		return "battle_end_none"
	return __told_of_foe(repo, state, e, "battle_end_lost") if _is_theirs(repo, state, e, String(codes[0])) else "battle_end_won"


## `key` as it is told of the enemy in the battle `e` ends (MissiveLog.told_of).
static func __told_of_foe(repo: DataRepository, state: GameState, e: Dictionary, key: String) -> String:
	var rebels := repo.resolve_realm("rebel_realm")
	return MissiveLog.told_of(state, rebels, key) if (e["att"] + e["def"]).any(func(code: String) -> bool:
		return String(_fighter(repo, state, e, code)["realm"]) == rebels) else key


## The duel line as a message: who called and was refused, or who bested whom and the loser's fate.
static func _duel_words(e: Dictionary, place: Variant) -> Dictionary:
	if String(e.get("refused_by", "")) != "":
		var crown_refused: bool = String(e["refused_by"]) == String(e["crown_side"])
		return MissiveLog.letter_words("duel_refused_crown" if crown_refused else "duel_refused_foe",
			{"character": e["enemy"], "character_to": e["crown"], "place": place})
	var crown_won: bool = String(e["winner"]) == String(e["crown_side"])
	return MissiveLog.letter_words("duel_fought", {"character": e["crown"] if crown_won else e["enemy"],
		"character_to": e["enemy"] if crown_won else e["crown"], "fate": e["fate"], "place": place})


## A battle ended "withdrawn" (BattleSystem's quiet end) by who drew off,
## from the units that left it: the enemy alone, held not won; the king's men
## alone, the enemy left holding the field; both, broken off.
static func _withdrawn_key(repo: DataRepository, state: GameState, e: Dictionary) -> String:
	var ours := false
	var theirs := false
	for departure: Dictionary in e.get("left", []):
		if _is_theirs(repo, state, e, String(departure["code"])):
			theirs = true
		else:
			ours = true
	if ours and theirs:
		return "battle_end_draw"
	return __told_of_foe(repo, state, e, "battle_end_withdrawn_ours" if ours else "battle_end_withdrawn")


static func _first_mine(repo: DataRepository, state: GameState, e: Dictionary) -> String:
	var seen: Array = []
	for k: String in ["att", "def"]:
		seen.append_array(e.get(k, []))
	seen.append_array(e.get("codes", []))
	for departure: Dictionary in e.get("left", []):
		seen.append(departure["code"])
	if e.has("code"):
		seen.append(e["code"])
	if e.get("crown_code", "") != "":
		seen.append(e["crown_code"])
	for c: Variant in seen:
		if not _is_theirs(repo, state, e, String(c)):
			return String(c)
	return ""


static func _unit_label(repo: DataRepository, state: GameState, code: String) -> String:
	return Units.label_of(repo, code, state, code)


## Who a unit in battle event `e` is, {label, realm}: it may be off the roster since.
static func _fighter(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> Dictionary:
	var told: Dictionary = e.get("fighters", {})   # a declined contact's own
	return told[code] if told.has(code) else BattleReport.fighter(repo, state, int(e["battle_id"]), code)


static func _fighter_label(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> String:
	return String(_fighter(repo, state, e, code)["label"])


## Whether a unit in battle event `e` is the enemy's: in the field against us now, or
## off the roster since and another realm's when it fought.
static func _is_theirs(repo: DataRepository, state: GameState, e: Dictionary, code: String) -> bool:
	if Units.is_foe(state, code):
		return true
	if Units.row(repo, code, state) != null:
		return false
	return not String(_fighter(repo, state, e, code)["realm"]) in ["", repo.resolve_realm("player_realm")]


## "A", "A and B", "A, B and C", in code order.
static func _battle_names(repo: DataRepository, state: GameState, e: Dictionary, codes: Array) -> Variant:
	var sorted: Array = codes.duplicate()
	sorted.sort()
	var labels: Array = sorted.map(func(c: Variant) -> String: return _fighter_label(repo, state, e, String(c)))
	if labels.size() <= 1:
		return "" if labels.is_empty() else String(labels[0])
	return Msg.make("words.and", {"items": labels.slice(0, labels.size() - 1), "last": String(labels[labels.size() - 1])})


## What a battle choice moved: a regiment's morale or supplies, or a metric of the realm.
static func __metric_word(repo: DataRepository, metric: String) -> Variant:
	if metric in ["morale", "supplies"]:
		return Msg.make("letter.label." + metric)
	return WorldField.label_of(repo, "metrics." + metric)
