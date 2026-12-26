class_name Revolts
extends RefCounted
## A faction in arms against the crown (COUNCIL_SYSTEM.md, "Open revolt"; GameState.revolt): who
## rises, which land and which regiments go over, who comes home before the end, and the end. No
## random number. Figures: the `revolt_*` rows of data/council/balance.csv; who follows a rebel:
## data/council/revolt_commands.csv and revolt_kin.csv.
##
## Their land is the rebel realm's (`rebel_realm` of the pack), so whatever asks which provinces are
## the king's leaves it out by itself; their regiments are foes (GameState.foes) under one host.

const __REALM := "rebel_realm"
const __OUR_REALM := "player_realm"
## The laws that hold a regiment to the crown, or loosen it, and at which value: the row
## `revolt_share_<key>` of the balance is what each is worth.
const __LAWS := {"obey_command": ["obey_command", "on"], "no_feuds": ["no_feuds", "on"],
	"desertion_hanging": ["desertion_penalty", "hanging"], "desertion_lenient": ["desertion_penalty", "lenient"]}


## `faction` takes up arms today. A hidden member who will go far (faction_moderate_commitment)
## comes into the open; each landed house with an open member goes over with its land and a share of
## its men; the open members leave the court, and their kin with them. False, and nothing done,
## where a revolt goes on already, the faction does not stand, or no landed house is in it.
static func open(repo: DataRepository, state: GameState, faction: String) -> bool:
	if (state.revolt != null and state.revolt.is_open()) or not FactionSystem.stands(state, faction):
		return false
	var far := int(repo.bal("faction_moderate_commitment"))
	var landed := HouseContract.houses(repo, state)
	var lands := {}   # family -> its provinces
	var rising: Array[String] = []
	for family in __families(state, faction, far):
		var held := __lands_of(repo, state, family) if family in landed else []
		if not held.is_empty():
			lands[family] = held
			rising.append(family)
	if rising.is_empty():
		return false
	var f := state.factions[faction]
	for who in f.member_ids():
		if f.members[who].hidden and f.members[who].commitment >= far:
			FactionCourse.find_out(repo, state, faction, who, Msg.make("faction.reason.rose_with_them"))
	state.revolt = Revolt.of(faction, repo.resolve_realm(__REALM), state.absolute_day(), rising, __chief_town(repo, lands[rising[0]]))
	state.ai_hosts[state.revolt.host] = HostMind.make(HostMind.MODE_ASSEMBLE, "", "", state.absolute_day())
	RevoltHostage.hold_back(repo, state)
	for code in __going(repo, state, __claims(repo, state)):
		__go_over(repo, state, code)
	__keep_the_loyal(repo, state)
	for family in rising:
		for province: String in lands[family]:
			MapOwnership.set_owner(repo, state, province, state.revolt.realm, Msg.make("territory.reason.rose", {"house": family}))
	var beside := __beside_rebels(repo, state)
	var parted := __part(repo, state, beside)
	__leave_the_court(repo, state)
	FactionCourse.rise(repo, state, faction, Msg.make("faction.reason.rose"),
		RealmLetters.beside_rebels(repo, state, beside.keys(), parted, state.absolute_day() + int(repo.bal("revolt_parting_days"))))
	return true


## The share of its regiments' men that `code` goes by, per mille, 0 to 1000, when the one it
## follows goes `commitment` far: more where the people are discontent, less under a law that holds
## the ranks together.
static func share_permille(repo: DataRepository, state: GameState, code: String, commitment: int) -> int:
	var share := commitment * int(repo.bal("revolt_share_commitment")) \
		+ (int(repo.bal("revolt_middle_contentment")) - roundi(float(state.metrics["peasant_contentment"]))) \
			* int(repo.bal("revolt_share_contentment"))
	for law: String in __LAWS:
		if CampLaws.value(repo, state, __LAWS[law][0], code) == __LAWS[law][1]:
			share += int(repo.bal("revolt_share_" + law))
	return clampi(share, 0, 1000)


## The day of the revolt, after the day's fighting and with its clock (RevoltClock): a house whose open members have all left the
## faction goes home with its land, a revolt without a house or a leader is over, and so is one that a
## line of data/council/revolt_ends.csv has decided, and each column
## that follows nobody any longer comes back to the crown once it is out of battle. Their host goes
## with the last of them.
static func step_day(repo: DataRepository, state: GameState) -> void:
	if state.revolt == null:
		return
	if state.revolt.is_open():
		__lose_houses(repo, state)
	if state.revolt.is_open():
		__kin_go_over(repo, state)
		RevoltHostage.step_day(repo, state)
	if state.revolt.is_open():
		RevoltClock.step_day(repo, state)
		__judge(repo, state)
	if state.revolt.verdict != Revolt.LOST:
		__bring_home(repo, state)


## The war is over with `verdict` (Revolt.WON, LOST, TERMS). Won or on terms, the rebels' land is
## the crown's again today, their hosts leave what they besiege or hold, and their columns follow by
## step_day; lost, nothing moves.
static func end(repo: DataRepository, state: GameState, verdict: String, reason: Variant) -> void:
	var revolt := Revolt.edit_of(state)
	revolt.ended_day = state.absolute_day()
	revolt.verdict = verdict
	revolt.reason = reason
	MissiveLog.add(repo, state, RealmLetters.revolt_over(repo, state))
	if verdict == Revolt.LOST:
		return
	for province in __rebel_lands(repo, state):
		__land_home(repo, state, province, Msg.make("territory.reason.revolt_over"))
	for host in __hosts(state):
		HostMind.set_mode(state, host, HostMind.MODE_WITHDRAW, "the revolt is over", [])


## The king lost `days` before he could answer them: they rose so much earlier, and their host has
## gathered since.
static func give_start(state: GameState, days: int) -> void:
	if state.revolt == null or not state.revolt.is_open():
		return
	Revolt.edit_of(state).day -= days
	var mind := HostMind.edit_of(state, state.revolt.host)
	mind.think_on(mind.think_day - days)


## The house of `who` leaves the revolt today with its land and its men, everyone of it who stands with the
## faction: an exchange of the king's. Where that house is not in arms, it is the one that goes least far.
## The house, "" where nothing is done: no revolt is open, or one house alone is left in arms.
static func send_home(repo: DataRepository, state: GameState, who: String, reason: Variant) -> String:
	if state.revolt == null or not state.revolt.is_open() or state.revolt.houses.size() < 2:
		return ""
	var house: String = (state.characters[who] as Character).family_name if state.characters.has(who) else ""
	if not house in state.revolt.houses:
		house = __families(state, state.revolt.faction, 101).keys().filter(
			func(family: String) -> bool: return family in state.revolt.houses).back()
	for id in state.factions[state.revolt.faction].member_ids():
		if (state.characters[id] as Character).family_name == house:
			FactionSystem.leave(repo, state, state.revolt.faction, id, reason)
	__lose_houses(repo, state)
	return house


## How many houses are in arms today; 0 with no revolt open.
static func houses_in_arms(state: GameState) -> int:
	return state.revolt.houses.size() if state.revolt != null and state.revolt.is_open() else 0


## Whether `faction`'s revolt stands so (`how`: "open", or its verdict), for `months` at least: since
## they rose, or since it ended.
static func stands(state: GameState, faction: String, how: String, months: int) -> bool:
	var revolt := state.revolt
	if revolt == null or revolt.faction != faction or how != ("open" if revolt.is_open() else revolt.verdict):
		return false
	return state.absolute_day() - (revolt.day if revolt.is_open() else revolt.ended_day) >= months * Calendar.DAYS_PER_TICK


## The towns the rebels took from the crown and have held for `days` at least, sorted.
static func towns_taken(repo: DataRepository, state: GameState, days: int) -> Array[String]:
	var out: Array[String] = []
	if state.revolt == null:
		return out
	for town: String in state.occupations:
		var held := state.occupations[town]
		if held.occupier == state.revolt.realm and held.from == repo.resolve_realm(__OUR_REALM) \
				and state.absolute_day() - held.day >= days:
			out.append(town)
	out.sort()
	return out


## Whether the crown has held the rebels' seat for `days` at least.
static func seat_is_taken(repo: DataRepository, state: GameState, days: int) -> bool:
	return state.revolt != null and __crown_has(repo, state, state.revolt.seat, days)


## Whether the crown has held the chief town of every province that rose for `days` at least. One that
## the invader holds is out of the count.
static func chief_towns_are_taken(repo: DataRepository, state: GameState, days: int) -> bool:
	if state.revolt == null:
		return false
	var sides := [state.revolt.realm, repo.resolve_realm(__OUR_REALM)]
	var towns := __rebel_lands(repo, state).map(func(province: String) -> String: return repo.provinces[province].capital_burg) \
		.filter(func(town: String) -> bool: return repo.burgs.has(town) and MapOwnership.town_holder(repo, state, town) in sides)
	return not towns.is_empty() and towns.all(func(town: String) -> bool: return __crown_has(repo, state, town, days))


static func __crown_has(repo: DataRepository, state: GameState, town: String, days: int) -> bool:
	var held: Occupation = state.occupations.get(town)
	return held != null and held.occupier == repo.resolve_realm(__OUR_REALM) and state.absolute_day() - held.day >= days


## Whether the rebels have a column left that can fight.
static func is_in_arms(repo: DataRepository, state: GameState) -> bool:
	return state.revolt != null and HostMind.columns_of(state, state.revolt.host).any(func(code: String) -> bool:
		return ArmySystem.fit_count(repo, state, code) > 0 and Units.can_fight(repo, state, code))


## Whether the rebels' host lost a field to the crown since it last set out.
static func is_beaten(state: GameState) -> bool:
	return state.revolt != null and state.ai_hosts.has(state.revolt.host) and state.ai_hosts[state.revolt.host].field_lost_day >= 0


static func __judge(repo: DataRepository, state: GameState) -> void:
	for line in repo.revolt_ends:
		if TriggerDsl.evaluate(line.requires, state, repo):
			end(repo, state, line.verdict, Msg.make("revolt.reason." + line.end_code))
			return


## The families with a member in `faction`, each with the commitment of its most committed one, the
## most committed first, then by name. A member the king does not see counts from `hidden_from` on.
static func __families(state: GameState, faction: String, hidden_from: int) -> Dictionary[String, int]:
	var goes: Dictionary[String, int] = {}
	var f := state.factions[faction]
	for who in f.member_ids():
		var member := f.members[who]
		var family := (state.characters[who] as Character).family_name
		if family != "" and family != MapManors.crown(state) and (not member.hidden or member.commitment >= hidden_from):
			goes[family] = maxi(goes.get(family, 0), member.commitment)
	var order: Array[String] = goes.keys()
	order.sort_custom(func(a: String, b: String) -> bool:
		return a < b if goes[a] == goes[b] else goes[a] > goes[b])
	var out: Dictionary[String, int] = {}
	for family in order:
		out[family] = goes[family]
	return out


## Whether `who` stands in the rebels' faction for all to see.
static func __is_rebel(state: GameState, who: String) -> bool:
	var f := state.factions[state.revolt.faction]
	return f.members.has(who) and not f.members[who].hidden


## The provinces of the realm that go with `family`: those it controls, and those of its name that
## an enemy controls. Sorted.
static func __lands_of(repo: DataRepository, state: GameState, family: String) -> Array:
	var realm := repo.resolve_realm(__OUR_REALM)
	var lords := HouseContract.houses(repo, state) + [MapManors.crown(state)]
	var out: Array = repo.provinces.keys().filter(func(province: String) -> bool:
		if MapOwnership.owner_of(repo, state, province) != realm:
			return false
		var holder := MapManors.controller_of(repo, state, province)
		return holder == family or (not holder in lords and MapManors.province_house(repo, state, province) == family))
	out.sort()
	return out


static func __rebel_lands(repo: DataRepository, state: GameState) -> Array:
	var out: Array = repo.provinces.keys().filter(func(province: String) -> bool:
		return MapOwnership.owner_of(repo, state, province) == state.revolt.realm)
	out.sort()
	return out


## The rebel house `province` belongs to: the one that controls it, else the one of its name.
static func __lord_of(repo: DataRepository, state: GameState, province: String) -> String:
	var holder := MapManors.controller_of(repo, state, province)
	return holder if holder in state.revolt.houses else MapManors.province_house(repo, state, province)


static func __chief_town(repo: DataRepository, provinces: Array) -> String:
	for province: String in provinces:
		if repo.burgs.has(repo.provinces[province].capital_burg):
			return repo.provinces[province].capital_burg
	return ""


## The regiments that somebody in arms can call on, and how far each would go: the commitment of
## its house's most committed member, or of the person whose command it is in, whichever is more.
## On either side of the war; never one that is the crown's for good.
static func __claims(repo: DataRepository, state: GameState) -> Dictionary[String, int]:
	var goes := __families(state, state.revolt.faction, 101)   # nobody hidden goes that far
	var commands := __commands(repo, state)
	var out: Dictionary[String, int] = {}
	var codes: Array = state.regiments.keys() + HostMind.columns_of(state, state.revolt.host)
	codes.sort()
	for code: String in codes:
		var family := Regiment.of(state, code).house_service.house
		var far := maxi(goes.get(family, 0) if family in state.revolt.houses else 0, commands.get(code, 0))
		if far > 0 and not HouseMen.is_pinned(repo, state, code):
			out[code] = far
	return out


## The regiments of the rebels' commands (revolt_commands.csv) -> the commitment of whose they are.
static func __commands(repo: DataRepository, state: GameState) -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for row in repo.revolt_commands:
		if row.faction_id != state.revolt.faction or not __is_rebel(state, row.person) \
				or not TriggerDsl.evaluate(row.requires, state, repo):
			continue
		var codes: Array = []
		if row.command == "":
			for id: String in MilitaryIndex.cohorts_of(state, row.person):
				var place := state.military_cohorts[id]
				if place.fit + place.wounded > 0:
					codes.append(place.unit_code)
		else:
			codes = state.army_roster.keys().filter(func(code: String) -> bool:
				return Units.province_of(repo, code, state) in repo.commands.get(row.command, []))
		for code: String in codes:
			out[code] = maxi(out.get(code, 0), state.factions[row.faction_id].members[row.person].commitment)
	return out


## Of the regiments `claims` names, those that go. House by house a share of the men goes over
## (share_permille), each regiment whole and each while more than half of it fits into what is left of
## the share: those at home before those that serve the king, the nearest to the rebels' seat first. A
## regiment that fights, besieges or is besieged, or that the king rides with, stays.
static func __going(repo: DataRepository, state: GameState, claims: Dictionary[String, int]) -> Array[String]:
	var by_house := {}
	for code in claims:
		if ArmySystem.living_count(repo, state, code) > 0:
			(by_house.get_or_add(Regiment.of(state, code).house_service.house, [] as Array[String]) as Array[String]).append(code)
	var from := MapManors.town_point_m(repo, state.revolt.seat)
	var out: Array[String] = []
	var families := by_house.keys()
	families.sort()
	for family: String in families:
		var codes: Array[String] = by_house[family]
		var share := 0   # in thousandths of a man
		var place := {}  # code -> [serves the king, square of the way to the seat, code]
		for code in codes:
			share += ArmySystem.living_count(repo, state, code) * share_permille(repo, state, code, claims[code])
			var entry := state.regiments[code]
			place[code] = [int(entry.house_service.service != null and not entry.house_service.going_home),
				(entry.at() - from).length_squared(), code]
		codes.sort_custom(func(a: String, b: String) -> bool: return place[a] < place[b])
		for code in codes:
			var men := ArmySystem.living_count(repo, state, code) * 1000
			if men <= share * 2 and not __is_held(repo, state, code):
				out.append(code)
				share -= men
	return out


## Whether `code` cannot go where it would.
static func __is_held(repo: DataRepository, state: GameState, code: String) -> bool:
	return state.king_state.follow_code == code or state.regiments[code].tie.captured \
		or HouseLevies.engaged(repo, state, code) or SiegeGround.crown_record_of(state, code) != null


## The regiment lets go of all that binds it to the crown, and is a column of the rebels' host. An
## officer the story knows who is no rebel goes home from it.
static func __go_over(repo: DataRepository, state: GameState, code: String) -> void:
	var why := Msg.make("army.task.went_over")
	ArmyTasks.release(state, code, why)
	BattleTaskSystem.clear(state, code, why)
	SupplyLines.retire(state, code)
	ArmyGroups.leave(repo, state, code, why)
	ArmyGround.leave(repo, state, code)
	__send_loyal_officers_home(repo, state, code)
	Regiment.go_over(state, code, state.revolt.realm, state.revolt.host).order = ArmySystem.ORDER_STANDBY


static func __send_loyal_officers_home(repo: DataRepository, state: GameState, code: String) -> void:
	var why := Msg.make("army.personnel.would_not_rebel")
	for id: String in UnitRoster.cohort_ids_of(state, code).duplicate():
		var who := state.military_cohorts[id].person_id
		if who == "" or __is_rebel(state, who) or not repo.commissions.has(who) or not repo.commissions[who].story_cast:
			continue
		if UnitRoster.commander_of(state, code) == who:
			MilitaryCommanders.relieve(state, who, why)
		var gone := MilitaryRoster.person_goes_home(repo, state, "would_not_rebel:%d" % state.absolute_day(), who, why)
		if not gone.is_ok():
			push_error("Revolts: %s" % [gone.error])


## What stays of a rebel house's regiments is the crown's while the war lasts, for its house is no
## longer the realm's. HouseLevies.settle_owners gives it back once the province is.
static func __keep_the_loyal(repo: DataRepository, state: GameState) -> void:
	var codes := state.regiments.keys()
	codes.sort()
	for code: String in codes:
		if state.regiments[code].house_service.house in state.revolt.houses:
			var service := Regiment.edit_of(state, code).house_service
			service.house = MapManors.crown(state)
			service.service = null
			service.unset("going_home")
			service.unset("cut_off")


## The crown's regiments that stand within a battle's reach of rebels -> the columns they stand beside, in
## code order.
static func __beside_rebels(repo: DataRepository, state: GameState) -> Dictionary[String, Array]:
	var reach := roundi(repo.bal("battle_contact_km") * 1000.0)
	var rebels := HostMind.columns_of(state, state.revolt.host)
	var codes := state.regiments.keys()
	codes.sort()
	var out: Dictionary[String, Array] = {}
	for code: String in codes:
		if state.regiments[code].tie.captured or not Units.can_fight(repo, state, code) or Units.is_naval(repo, code, state) \
				or Regiment.militia_town_of(state, code) != "":
			continue
		var here := state.regiments[code].at()
		var near := rebels.filter(func(r: String) -> bool: return MapCoords.within_m(here, state.foes[r].at(), reach))
		if not near.is_empty():
			out[code] = near
	return out


## Who was one army this morning does not fall upon itself tonight: a loyal regiment that camps `beside`
## rebels marches out for the nearest town of the crown's, and is let go for `revolt_parting_days`. One on
## the march goes on, and so does whoever is in a battle or a siege. The regiments that march out.
static func __part(repo: DataRepository, state: GameState, beside: Dictionary[String, Array]) -> Array[String]:
	var out: Array[String] = []
	for code in beside:
		var entry := state.regiments[code]
		if entry.order == ArmySystem.ORDER_MARCH or HouseLevies.engaged(repo, state, code):
			continue
		BattleRetreat.march_out(repo, state, code, entry.at())
		BattleBreak.let_go(repo, state, code, beside[code], int(repo.bal("revolt_parting_days")))
		out.append(code)
	return out


## The rebels leave the court and their seats, and their kin with them; a command in a regiment that
## stayed with the crown falls vacant.
static func __leave_the_court(repo: DataRepository, state: GameState) -> void:
	for who in state.factions[state.revolt.faction].member_ids():
		if not __is_rebel(state, who):
			continue
		if state.regiments.keys().any(func(code: String) -> bool: return UnitRoster.commander_of(state, code) == who):
			MilitaryCommanders.relieve(state, who, Msg.make("army.personnel.rebelled"))
		CouncilSeats.go_over(state, who)
	__kin_go_over(repo, state)


## Whoever goes with a rebel of the faction and is at court without the king holding or having won them
## goes after him: on the day they rise, and on the day the king lets one go while the war lasts.
static func __kin_go_over(repo: DataRepository, state: GameState) -> void:
	for kin in repo.revolt_kin:
		if kin.faction_id == state.revolt.faction and __is_rebel(state, kin.goes_with) \
				and FactionSystem.at_court(state, kin.person) and TriggerDsl.evaluate(kin.requires, state, repo):
			MilitaryCommanders.relieve(state, kin.person, Msg.make("army.personnel.rebelled"))
			CouncilSeats.go_over(state, kin.person)


static func __lose_houses(repo: DataRepository, state: GameState) -> void:
	if not FactionSystem.stands(state, state.revolt.faction):
		end(repo, state, Revolt.WON, Msg.make("revolt.reason.leaderless"))
		return
	var goes := __families(state, state.revolt.faction, 101)
	for family in state.revolt.houses.duplicate():
		if goes.has(family):
			continue
		var why := Msg.make("territory.reason.came_home", {"house": family})
		for province in __rebel_lands(repo, state).filter(func(p: String) -> bool: return __lord_of(repo, state, p) == family):
			__land_home(repo, state, province, why)
		__strike_out(repo, state, family)
		__court_home(state, family)
	if state.revolt.houses.is_empty():
		end(repo, state, Revolt.WON, Msg.make("revolt.reason.nobody_left"))


## `family` is in arms no longer; the rebels sit where the first of those left does.
static func __strike_out(repo: DataRepository, state: GameState, family: String) -> void:
	var revolt := Revolt.edit_of(state)
	var led := revolt.houses[0] == family
	revolt.houses.erase(family)
	if led:
		revolt.seat = "" if revolt.houses.is_empty() else __chief_town(repo, __rebel_lands(repo, state).filter(
			func(province: String) -> bool: return __lord_of(repo, state, province) == revolt.houses[0]))


static func __land_home(repo: DataRepository, state: GameState, province: String, why: Dictionary) -> void:
	MapOwnership.set_owner(repo, state, province, repo.resolve_realm(__OUR_REALM), why)


## The rebels' host and the garrisons it left, in code order.
static func __hosts(state: GameState) -> Array[String]:
	var out: Array[String] = []
	out.assign(HostMind.host_codes(state).filter(func(host: String) -> bool:
		return HostMind.is_rebels(state, host)))
	return out


## Those of `family` who had left the court for the rebels are found there again.
static func __court_home(state: GameState, family: String) -> void:
	for who: String in state.characters:
		var c: Character = state.characters[who]
		if c.family_name == family and Character.WENT_OVER in c.flags and not __is_rebel(state, who) \
				and not MilitaryIndex.is_dead(state, who):
			CouncilSeats.come_back(state, who)


## The columns nobody in arms can call on any longer are the crown's again, where they stand,
## without a commander who is still away from the court. Whom they and the crown hold of each other goes free.
static func __bring_home(repo: DataRepository, state: GameState) -> void:
	var called: Dictionary[String, int] = {}
	if state.revolt.is_open():
		called = __claims(repo, state)
	for code in HostMind.columns_of(state, state.revolt.host):
		if called.has(code) or Battle.of(state, code) != null:
			continue
		var freed := PrisonerSystem.make_peace(repo, state, code, repo.resolve_realm(__OUR_REALM), Msg.make("army.personnel.war_over"))
		if not freed.is_ok():
			push_error("Revolts: %s" % [freed.error])
		Regiment.go_over(state, code, repo.resolve_realm(__OUR_REALM), "").order = ArmySystem.ORDER_STANDBY
		var leader := UnitRoster.commander_of(state, code)
		if leader != "" and Character.LEFT_COURT in (state.characters[leader] as Character).flags:
			MilitaryCommanders.relieve(state, leader, Msg.make("army.personnel.rebelled"))
		ArmyGround.settle(repo, state, code)
	if state.revolt.is_open() or not HostMind.columns_of(state, state.revolt.host).is_empty():
		return
	for host in __hosts(state):   # it goes once it holds and besieges nothing (HostSieges)
		if HostMind.of(state, host).siege_id == "" and SiegeSystem.occupation_of_host(state, host) == null:
			state.ai_hosts.erase(host)
