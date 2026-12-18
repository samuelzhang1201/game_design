class_name DayNews
extends RefCounted
## The news bar's lines for one completed day, from its
## the kernel's advance_day result, in the order they are said: works completed, the
## columns that arrived (they march before the couriers ride, TickEngine),
## the couriers, the supply lines, buildings newly idle, the month's hazards,
## the raids. The works' milestones are GameRoot's (announce_milestones).

static func lines(data: DataRepository, state: GameState, out: Dictionary) -> Array[String]:
	var said: Array[String] = []
	for w: Dictionary in out["finished"]:
		said.append(Words.say(data, state, "ui.news.built", {"what": __building(data, w), "where": MapManors.label_of(data, int(w["cell"]))}))
	for code: String in out.get("arrived", []):
		var arrived: Variant = ArmyMarch.arrival_headline(data, state, code)
		if not Msg.is_blank(arrived):
			said.append(Words.text(data, state, arrived))
	said.append_array(Words.each(data, state, CourierSystem.news(data, out.get("couriers", []))))
	# a supply line broken because its town now lies ahead of the column,
	# and flowing again (ruling 20 kept daily): said once each
	said.append_array(Words.each(data, state, SupplyLines.news(data, state, out.get("supply", []))))
	# A building that first stands idle for want of inputs (M5), once.
	for w: Dictionary in out.get("idled", []):
		said.append(Words.say(data, state, "ui.news.stands_idle", {"what": __building(data, w),
			"where": MapManors.label_of(data, int(w["cell"])), "how": IndustrySystem.idle_words(w["missing"] as Array)}))
	# a plague's toll, a flood's end (spec 2026-10-07-war-room-p2 §2.3)
	said.append_array(Words.each(data, state, out.get("hazards", [])))
	# A raid begun or a beaten raider's spoils: the letter
	# carries the whole story, the bar its one line.
	said.append_array(Words.each(data, state, RaidSystem.headlines(out.get("raids", []))))
	return said

static func __building(data: DataRepository, w: Dictionary) -> String:
	return Words.data_line(data, data.manor_buildings.get(String(w["building"]), {"label": w["building"]}), "label").to_lower()
