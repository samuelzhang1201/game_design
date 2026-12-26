class_name RegimentLetters
extends RefCounted
## The letters of the crown's regiments and the houses': pay missed, a house's men leaving, cut off or near
## the end of their free days, a house's answer to a summons, a levy that ended unfinished.

## The label of each part of a summons score (HouseSummons.score).
const SUMMONS_PART_LABELS := {"regard": "letter.label.summons_regard",
	"enemy_realm": "letter.label.summons_enemy_realm", "enemy_house": "letter.label.summons_enemy_house",
	"owed": "letter.label.summons_owed", "faction": "letter.label.summons_faction"}
## The words of each answer of data/realm/summons_answers.csv.
const SUMMONS_ANSWER_WORDS := {"all": "letter.summons.all", "all_late": "letter.summons.all_late",
	"half": "letter.summons.half", "money": "letter.summons.money", "refuse": "letter.summons.refuse"}
## The words of an answer short of all that pays no shield money.
const SUMMONS_UNPAID_WORDS := {"half": "letter.summons.half_unpaid", "money": "letter.summons.money_unpaid"}


## The marshal's letter while the crown owes its men pay (ArmyPay.settle_arrears):
## the gold owed, the regiments owed it and, when given, the day the houses
## take theirs home (`home_day`, a date). Then what is spent for nothing: the regiments paid as in the
## field with no enemy near (IdleRegiments), what a month of them costs there and at home, and the dearest
## by name. About the realm's home province.
static func pay_missed(repo: DataRepository, state: GameState, owed: int, regiments: int,
		home_day: Dictionary) -> Missive:
	var facts: Array[Missive.Fact] = [Missive.Exact.new("owed", Msg.make("letter.label.pay_owed"), owed),
		Missive.Exact.new("regiments", Msg.make("letter.label.pay_regiments"), regiments)]
	if not home_day.is_empty():
		facts.append(Missive.Said.new("home_day", Msg.make("letter.label.pay_home_day"), home_day))
	facts.append_array(__idle_facts(repo, state))
	return Missive.new("pay_missed", "truth", state.absolute_day(), MapManors.home_target(repo, state),
		Msg.make("letter.title.pay_missed"), facts)


static func __idle_facts(repo: DataRepository, state: GameState) -> Array[Missive.Fact]:
	var idle := IdleRegiments.of(repo, state)
	var out: Array[Missive.Fact] = []
	if idle.is_empty():
		return out
	var here := 0
	var at_home := 0
	for one in idle:
		here += one.here
		at_home += one.at_home
	out.append(Missive.Said.new("idle", "", Msg.make("letter.pay.idle",
		{"n": idle.size(), "here": Msg.num(here), "home": Msg.num(at_home)})))
	for one in idle.slice(0, int(repo.bal("pay_letter_regiments"))):
		out.append(Missive.Said.new("idle@" + one.code, Msg.make("words.regiment", {"regiment": one.code}),
			Msg.make("letter.pay.idle_one", {"here": Msg.num(one.here), "home": Msg.num(one.at_home)})))
	return out


## A house's letter as it takes home the regiments the crown left unpaid
## (ArmyPay.unpaid_leave): how many go and the pay the crown owes them.
static func left_unpaid(repo: DataRepository, state: GameState, family: String, sent: Array) -> Missive:
	var house := {"house": family}
	var owed := 0
	for code: String in sent:
		owed += state.regiments[code].house_service.owed
	return Missive.new("left_unpaid", "truth", state.absolute_day(),
		RealmLetters.house_subject(repo, state, family), Msg.make("letter.title.left_unpaid", house),
		[Missive.Exact.new("regiments@" + family, Msg.make("letter.label.left_regiments", house), sent.size()),
		Missive.Exact.new("owed@" + family, Msg.make("letter.label.left_owed", house), owed)])


## The marshal's letter as a house's serving regiments near the end of their
## free days (HouseLevies.step_day): the fewest free days any has left and
## how many serve. About the house's province (house_province).
static func free_days_ending(repo: DataRepository, state: GameState, family: String, fewest: int,
		regiments: int) -> Missive:
	var house := {"house": family}
	return Missive.new("free_days", "truth", state.absolute_day(),
		RealmLetters.house_subject(repo, state, family), Msg.make("letter.title.free_days_ending", house),
		[Missive.Exact.new("free_days@" + family, Msg.make("letter.label.free_days_left", house), fewest),
		Missive.Exact.new("regiments@" + family, Msg.make("letter.label.free_days_regiments", house), regiments)])


## A house's letter the day an enemy shuts its men's way home (HouseWayHome.step_day): a line for each of
## `cut`, {regiment, foe (who stands in the way), and with an enemy at its home, town (where it goes to
## wait, "" for where it stands)}; without `town` it goes round him.
## About the first of them, where it stands.
static func cut_off(repo: DataRepository, state: GameState, family: String, cut: Array) -> Missive:
	var facts: Array[Missive.Fact] = []
	for one: Dictionary in cut:
		var code := String(one["regiment"])
		var words := {"regiment": code, "foe": ArmyAttack.name_of(repo, state, String(one["foe"])),
			"place": MapManors.place_label(repo, state, Units.position_of(repo, state, Units.row(repo, code, state)))}
		var text := Msg.make("letter.cut_off.waits_here" if one.has("town") else "letter.cut_off.goes_round", words)
		if String(one.get("town", "")) != "":
			words["town"] = String(one["town"])
			text = Msg.make("letter.cut_off.waits_at", words)
		facts.append(Missive.Said.new("cut_off@" + code, Msg.make("letter.label.report"), text))
	var first := String((cut[0] as Dictionary)["regiment"])
	return Missive.new("cut_off", "truth", state.absolute_day(),
		MapTargets.on_map(repo, MapTarget.regiment(first), state),
		Msg.make("letter.title.cut_off", {"house": family}), facts)


## A house's reply to a summons (HouseSummons.answer's `result`), filed the day
## it arrives: each part of its score exactly (`summons_<part>@<family>`), the
## answer in words (`answer@<family>`), the shield money it pays
## (`shield@<family>`) and the points to the next better answer (`gap@<family>`);
## while the king may counter it, the counter-offers (HouseSummons.counter_offers).
static func summons_answer(repo: DataRepository, state: GameState, family: String, result: HouseSummons.Reply) -> Missive:
	var house := {"house": family}
	var facts: Array[Missive.Fact] = []
	for part: String in result.score:
		facts.append(Missive.Exact.new("summons_%s@%s" % [part, family],
			Msg.make(String(SUMMONS_PART_LABELS[part]), house), result.score[part]))
	facts.append(Missive.Said.new("answer@" + family, Msg.make("letter.label.summons_answer", house),
		summons_said(state, family, result)))
	facts.append(Missive.Exact.new("shield@" + family, Msg.make("letter.label.summons_shield", house), result.shield_gold))
	facts.append(Missive.Exact.new("gap@" + family, Msg.make("letter.label.summons_gap", house), result.next_gap))
	var actions: Array[OrderOffer] = []
	if Msg.is_ok(HouseSummons.counter_refusal(repo, state, family)):
		actions = HouseSummons.counter_offers(repo, state, family, result.next_gap)
	return Missive.new("summons", "truth", state.absolute_day(),
		RealmLetters.house_subject(repo, state, family), Msg.make("letter.title.summons", house), facts, actions)


## A house's answer to a summons (HouseSummons.answer's `result`) in words: the
## regiments it sends now and the gold it pays for the rest. A house with no
## regiment left to ask says so, unless it refuses; one that pays nothing says no gold.
static func summons_said(state: GameState, family: String, result: HouseSummons.Reply) -> Dictionary:
	var answer := result.answer
	var sent := result.sent.size()
	var gold := result.shield_gold
	if answer != "refuse" and result.asked == 0:
		return Msg.make("letter.summons.none_left", {"house": family})
	var said := {"house": family, "day": Calendar.date_of_day(state.absolute_day() + result.delay_days)}
	if sent > 0:
		said["n"] = sent
	if gold == 0 and SUMMONS_UNPAID_WORDS.has(answer):
		return Msg.make(String(SUMMONS_UNPAID_WORDS[answer]), said)
	said["gold"] = gold
	return Msg.make(String(SUMMONS_ANSWER_WORDS[answer]), said)


## The marshal's letter as a levy ends unfinished (RecruitmentSystem): the
## regiment and why, the men gone home (`home`), the price of the gear
## (`gear`) and whether the stores have it (`kept`), and the gold that is not
## coming back. About the muster town.
static func levy_ended(repo: DataRepository, state: GameState, project: RecruitmentProject, home: int, gear: int,
		kept: bool) -> Missive:
	var town := project.request.assembly_town
	var facts: Array[Missive.Fact] = []
	if state.army_roster.has(project.quote.unit_code):
		facts.append(Missive.Said.new("regiment", Msg.make("letter.label.levy_regiment"),
			Msg.make("letter.levy.regiment", {"regiment": project.quote.unit_code})))
	facts.append(Missive.Said.new("why", Msg.make("letter.label.levy_why"), project.pause_reason))
	facts.append(Missive.Exact.new("home", Msg.make("letter.label.levy_home", {"province": project.request.source_province}), home))
	if gear > 0:
		facts.append(Missive.Exact.new("gear", Msg.make("letter.label.levy_gear", {"town": town}), gear) if kept \
			else Missive.Said.new("gear", Msg.make("letter.label.levy_gear_lost"), Msg.make("letter.levy.gear_lost", {"town": town})))
	facts.append(Missive.Exact.new("gold", Msg.make("letter.label.levy_gold"), project.quote.gold))
	return Missive.new("levy", "truth", state.absolute_day(),
		MapTargets.on_map(repo, MapTarget.burg(town)),
		Msg.make("letter.title.levy_ended", {"town": town}), facts)


## A hired company stands at the capital: its men and what a month of them costs.
static func company_came(repo: DataRepository, state: GameState, company: String, code: String) -> Missive:
	var rule := repo.companies[company]
	return Missive.new("company", "truth", state.absolute_day(),
		MapTargets.on_map(repo, MapTarget.burg(state.army_roster[code].camp_town)),
		Msg.make("letter.title.company_came", {"company": rule.named()}),
		[Missive.Exact.new("men", Msg.make("letter.label.company_men"), rule.men),
		Missive.Exact.new("month", Msg.make("letter.label.company_month"), Companies.month_gold(repo, rule))])


## Its captain's warning at the first month's end that leaves pay owing: what is owed, and the month
## at whose end the company goes if any still is.
static func company_unpaid(repo: DataRepository, state: GameState, company: String, code: String) -> Missive:
	var last := Calendar.date(state.tick + int(repo.bal("company_unpaid_leave_months")) - 1)
	return Missive.new("company", "truth", state.absolute_day(), MapManors.home_target(repo, state),
		Msg.make("letter.title.company_unpaid", {"company": repo.companies[company].named()}),
		[Missive.Said.new("captain", "", Msg.make("letter.company.unpaid", {"date": last})),
		Missive.Exact.new("owed", Msg.make("letter.label.company_owed"), state.regiments[code].house_service.owed)])


## The company goes unpaid, with what the crown still owed it.
static func company_left(repo: DataRepository, state: GameState, company: String, code: String) -> Missive:
	return Missive.new("company", "truth", state.absolute_day(), MapManors.home_target(repo, state),
		Msg.make("letter.title.company_left", {"company": repo.companies[company].named()}),
		[Missive.Said.new("captain", "", Msg.make("letter.company.left")),
		Missive.Exact.new("owed", Msg.make("letter.label.company_owed"), state.regiments[code].house_service.owed)])
