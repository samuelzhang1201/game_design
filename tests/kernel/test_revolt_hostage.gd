extends GutTest
## The Duke's son in the king's hands when his father rises (RevoltHostage; COUNCIL_SYSTEM.md, "Open revolt"),
## and what the scene "The Son" pulls: a house sent home, the host let loose.

const SuiteData := preload("res://tests/suite_data.gd")
const StateRules := preload("res://tools/state_rules.gd")

const PARTY := "half_brother"
const AYMER := "char_aymer"
const CORINA := "char_lady_corina"
const EDGAR := "char_lord_edgar"

var repo: DataRepository
var s: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	__new()


func __new() -> void:
	s = SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 1
	FactionSystem.found(repo, s, PARTY, "conspiracy", 70, [CORINA, EDGAR])


func __rise(held: bool) -> void:
	if held:
		EventEffects.apply("hold:%s:for his father's sake" % AYMER, s, repo)
	assert_true(Revolts.open(repo, s, PARTY))


func __pass(days: int) -> void:
	s.day += days
	while s.day > Calendar.DAYS_PER_TICK:
		s.day -= Calendar.DAYS_PER_TICK
		s.tick += 1


func __gathers() -> bool:
	return EnemyMuster.gathers(repo, s, s.revolt.host)


func test_the_host_waits_a_month_while_the_king_holds_him() -> void:
	__rise(true)
	__pass(29)
	Revolts.step_day(repo, s)
	assert_true(__gathers())
	__pass(1)
	assert_false(__gathers(), "a month, answered or not")
	__new()
	__rise(false)
	__pass(10)
	assert_false(__gathers(), "with nobody held it waits its muster_days")


func test_let_go_he_goes_to_his_father_and_the_host_sets_out() -> void:
	__rise(true)
	__pass(3)
	EventEffects.apply("free:%s:let go" % AYMER, s, repo)
	Revolts.step_day(repo, s)
	assert_false(__gathers())
	assert_true(Character.WENT_OVER in (s.characters[AYMER] as Character).flags)


## Held at court, not in a cell, he can be let go from his page although the story has scenes for him.
func test_the_king_can_let_him_go() -> void:
	__rise(true)
	assert_true(StoryPeople.needed(repo, s, AYMER))
	assert_true(Msg.is_ok(Punishments.free_refusal(repo, s, AYMER)))


func test_the_host_is_let_loose_once() -> void:
	__rise(true)
	__pass(5)
	assert_eq(EventEffects.apply("revolt_march:he keeps the boy", s, repo).size(), 1)
	assert_false(__gathers())
	assert_true((s.characters[AYMER] as Character).is_held())
	assert_eq(EventEffects.apply("revolt_march:again", s, repo), [] as Array[Effect])


## A host that came home later gathers as ever, whoever is held.
func test_only_the_first_muster_waits() -> void:
	__rise(true)
	__pass(60)
	HostMind.edit_of(s, s.revolt.host).think_on(s.absolute_day())
	assert_eq(EventEffects.apply("revolt_march:nobody waits", s, repo), [] as Array[Effect])
	__pass(9)
	assert_true(__gathers())
	__pass(1)
	assert_false(__gathers())


func test_a_house_is_sent_home() -> void:
	__rise(true)
	assert_true(TriggerDsl.evaluate("rebel_houses>=2", s, repo))
	var edgars: String = (s.characters[EDGAR] as Character).family_name
	var out := EventEffects.apply("revolt_go_home:%s:for the boy" % EDGAR, s, repo)
	assert_eq([out.size(), (out[0] as Effect.Deed).about], [1, edgars])
	assert_false(edgars in s.revolt.houses)
	assert_true(FactionSystem.at_court(s, EDGAR))
	assert_true(s.revolt.is_open())
	assert_false(TriggerDsl.evaluate("rebel_houses>=2", s, repo))
	assert_eq(EventEffects.apply("revolt_go_home:%s:for the boy" % CORINA, s, repo), [] as Array[Effect], "the last house stays")
	Revolts.step_day(repo, s)
	assert_eq(StateRules.broken(repo, s, false), [] as Array[String])


## Asked for somebody whose house is not in arms, it is the house that goes least far.
func test_the_least_committed_house_goes() -> void:
	__rise(false)
	FactionSystem.commit(s, PARTY, CORINA, -20, "a test")
	EventEffects.apply("revolt_go_home:char_princess:for the boy", s, repo)
	assert_false((s.characters[CORINA] as Character).family_name in s.revolt.houses)


func test_a_party_that_ends_without_a_war_lets_him_go() -> void:
	EventEffects.apply("hold:%s:for his father's sake" % AYMER, s, repo)
	FactionCourse.settle_month(repo, s)
	assert_true((s.characters[AYMER] as Character).is_held(), "while it stands")
	FactionSystem.end(repo, s, PARTY, "it broke up")
	FactionCourse.settle_month(repo, s)
	assert_false((s.characters[AYMER] as Character).is_held())
	assert_eq(Msg.key_of(s.missives[-1].title), "letter.title.kin_let_go")
	var letters := s.missives.size()
	FactionCourse.settle_month(repo, s)
	assert_eq(s.missives.size(), letters, "told once")
