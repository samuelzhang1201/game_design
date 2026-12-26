class_name DayNews
extends RefCounted
## The news bar's lines (messages) for one completed day, in the order they are said: works completed, the
## columns that arrived (they march before the couriers ride, TickEngine), the attacks that ended,
## the couriers, the supply lines, buildings newly idle, the month's hazards,
## the raids, the sieges. The works' milestones are ShellDay's (announce_milestones).

static func lines(data: DataRepository, state: GameState, out: DayReply) -> Array:
	var said: Array = []
	for w: Dictionary in out.finished:
		said.append(Msg.make("ui.news.built", {"building": String(w["building"]), "manor": int(w["cell"])}))
	for code: String in out.arrived:
		if __stopped_by_our_own(data, state, code):
			continue
		var arrived: Variant = ArmyMarch.arrival_headline(data, state, code)
		if not Msg.is_blank(arrived):
			said.append(arrived)
	said.append_array(out.attacks_ended)
	said.append_array(CourierNews.news(data, out.couriers))
	# a supply line broken because its town now lies ahead of the column,
	# and flowing again (checked daily): said once each
	said.append_array(SupplyLines.news(data, state, out.supply))
	# A building that first stands idle for want of inputs, once.
	for w: Dictionary in out.idled:
		said.append(Msg.make("ui.news.stands_idle", {"building": String(w["building"]), "manor": int(w["cell"]),
			"how": IndustrySystem.idle_words(w["missing"] as Array)}))
	# a plague's toll, a flood's end
	said.append_array(out.hazards)
	# A raid begun or a beaten raider's spoils: the letter
	# carries the whole story, the bar its one line.
	said.append_array(RaidSystem.headlines(out.raids))
	said.append_array(SiegeSystem.headlines(data, state, out.sieges))
	return said


## A column that came to rest only because another of the crown's stands in its way: our own
## regiments making way for each other is no news to the king.
static func __stopped_by_our_own(data: DataRepository, state: GameState, code: String) -> bool:
	var own := Regiment.of(state, code)
	if own == null:
		return false
	var by := own.march.road_blocked_by if own.march.road_blocked_by != "" else own.march.halted_by
	var blocker := Units.row(data, by, state) if by != "" else null
	return blocker != null and blocker.kingdom_code == data.resolve_realm("player_realm")
