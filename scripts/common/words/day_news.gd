class_name DayNews
extends RefCounted
## The news bar's lines (messages) for one completed day, from the
## kernel's advance_day result, in the order they are said: works completed, the
## columns that arrived (they march before the couriers ride, TickEngine), the attacks that ended,
## the couriers, the supply lines, buildings newly idle, the month's hazards,
## the raids. The works' milestones are ShellDay's (announce_milestones).

static func lines(data: DataRepository, state: GameState, out: Dictionary) -> Array:
	var said: Array = []
	for w: Dictionary in out["finished"]:
		said.append(Msg.make("ui.news.built", {"building": String(w["building"]), "manor": int(w["cell"])}))
	for code: String in out.get("arrived", []):
		var arrived: Variant = ArmyMarch.arrival_headline(data, state, code)
		if not Msg.is_blank(arrived):
			said.append(arrived)
	said.append_array(out.get("attacks_ended", []))
	said.append_array(CourierSystem.news(data, out.get("couriers", [])))
	# a supply line broken because its town now lies ahead of the column,
	# and flowing again (checked daily): said once each
	said.append_array(SupplyLines.news(data, state, out.get("supply", [])))
	# A building that first stands idle for want of inputs, once.
	for w: Dictionary in out.get("idled", []):
		said.append(Msg.make("ui.news.stands_idle", {"building": String(w["building"]), "manor": int(w["cell"]),
			"how": IndustrySystem.idle_words(w["missing"] as Array)}))
	# a plague's toll, a flood's end
	said.append_array(out.get("hazards", []))
	# A raid begun or a beaten raider's spoils: the letter
	# carries the whole story, the bar its one line.
	said.append_array(RaidSystem.headlines(out.get("raids", [])))
	return said
