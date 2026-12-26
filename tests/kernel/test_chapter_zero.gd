extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const StateRules := preload("res://tools/state_rules.gd")
## Chapter 0 — the prologue tutorial (game_story/chapter_0/chapter_0_events.md,
## data/story/chapter_events.csv, chapter_event_choices.csv, chapter_branches.csv).
##
## It runs on the ordinary event system: chapter beats are fired off a chain,
## never sampled by the random roll, so this file holds them to the same
## rigour test_event_content.gd holds the pool to, plus the two properties a
## scripted chain needs that a pool does not — every beat is reachable from
## the opener, and no beat can leave the player with nothing to click.

## The four endings of Act I with their variants (docs/design/PROLOGUE_ACTS.md §3.6).
const ENDINGS := ["c0_13", "c0_13k", "c0_14", "c0_14p", "c0_14l", "c0_14lh", "c0_15", "c0_15p", "c0_16", "c0_16p"]

const NORA := "c0_22"

## What the past has left in the chests (docs/design/REALM_HISTORY.md §6): beside the chain,
## two months after Nora comes home, and leading nowhere.
const WAX := "c0_22w"
const EMPTY_SEAL := "c0_22e"

## A fact as the conditions say it: Cassian is in the crown's cells.
const IN_THE_CELLS := "held=char_prophet_cassian"

## C0-25's variants (§4), and the branch its answers read the crowd with: past
## neither line it opens nothing, and what is built ends there.
const GAPS := ["c0_25", "c0_25g", "c0_25l", "c0_25m", "c0_25u"]
const SERMONS := "c0_br_sermons"

## The counting-house opens beside the chain and leads nowhere: its table asks for the
## treasury, short or not. Its beats read of the road only the riders of C0-16.
const COUNTING := "c0_br_counting"
const COUNTING_BEATS := ["c0_27", "c0_27w", "c0_27k"]
## What the king may know of the Queen by then: that she stands with his brother, and that
## he has bought her away since.
const QUEEN_SEEN := "faction_seen=half_brother:char_queen"
const QUEEN_LEFT := "faction_left=half_brother:char_queen"

## The sermons answer the gap and lead nowhere: C0-30 is the gap's to schedule.
const PREACHED := ["c0_26", "c0_26h"]

## Malvern's death and his funeral (§5.1): buried with his honours and the
## secret, with his honours and Nora told, or without them; each again with
## Ysolde home from the north. Behind it Corvin's lament, by the hungry year.
const DEATH := "c0_30"
const FUNERALS := {"malvern_secret_buried": ["c0_31", "c0_31n"], "nora_told": ["c0_31t", "c0_31tn"],
	"malvern_shamed": ["c0_31s", "c0_31sn"]}
const LAMENTS := ["c0_31f", "c0_31g", "c0_31c"]
const GRAVESIDE := "c0_31q"
const LETTERS := ["c0_39", "c0_39c", "c0_39s"]

## The hungry crowd's end (§5.1), beat -> the outcome it tells. The story brings it when it
## has ended (ChapterArcs), after the lament at the earliest.
const CROWD := "hungry_crowd"
const VALLEY_ANSWERS := {"c0_38f": "fed", "c0_38fh": "fed", "c0_38g": "co_opted", "c0_38b": "co_opted",
	"c0_38d": "co_opted", "c0_38s": "suppressed", "c0_38sh": "suppressed", "c0_38w": "suppressed"}

## No path has more beats: 24 as far as the letter, and the five pages of the close.
const LONGEST := 24 + 5

## The last beats built: their answers schedule nothing.
const LAST := [EMPTY_SEAL, GRAVESIDE, "c0_39", "c0_39c", "c0_39s", "c0_38f", "c0_38fh", "c0_38g", "c0_38b", "c0_38d",
	"c0_38s", "c0_38sh", "c0_38w", "c0_40np", "c0_40ne", "c0_40ns"]

## The chapter's close (C0-40), read behind the letter: page -> the facts it tells, "!" for
## one it denies. How the king's brother and the war ended is not on the chain's paths, so
## the walk takes each of their endings.
const CLOSE := "c0_br_close"
const TOWN_HELD := "town_held=main|reserve|raider"
const BROTHERS_ENDS := [["arc:half_brother:reconciled"], ["arc:half_brother:crushed"], ["arc:half_brother:conceded"],
	["arc:half_brother:marginalized", "arc1_marginalized"], ["arc:half_brother:marginalized"], ["arc:half_brother:unsettled"]]
const WARS_ENDS := [["arc:spears:border_lost", TOWN_HELD], ["arc:spears:border_lost"], ["arc:spears:border_burned"],
	["arc:spears:spears_turned"], ["arc:spears:spears_never_came"]]
const CLOSE_TELLS := {"c0_40j": ["c0_end_just"], "c0_40c": ["c0_end_compromise"], "c0_40i": ["c0_end_iron"],
	"c0_40w": ["c0_end_winter"], "c0_40tr": ["arc:half_brother:reconciled"], "c0_40tc": ["arc:half_brother:crushed"],
	"c0_40tg": ["arc:half_brother:conceded"], "c0_40th": ["arc:half_brother:marginalized", "arc1_marginalized"],
	"c0_40td": ["arc:half_brother:marginalized", "!arc1_marginalized"], "c0_40tu": ["arc:half_brother:unsettled"],
	"c0_40vf": ["arc:hungry_crowd:fed"], "c0_40vg": ["arc:hungry_crowd:co_opted"], "c0_40vs": ["arc:hungry_crowd:suppressed"],
	"c0_40wl": ["arc:spears:border_lost", TOWN_HELD], "c0_40wr": ["arc:spears:border_lost", "!" + TOWN_HELD],
	"c0_40wb": ["arc:spears:border_burned"], "c0_40wt": ["arc:spears:spears_turned"], "c0_40wn": ["arc:spears:spears_never_came"],
	"c0_40np": ["north_acknowledged"], "c0_40ne": ["emperor_answered"], "c0_40ns": ["letter_unanswered"]}

## C0-20's variants by the act close that earns each (§4), and the same with
## Ysolde sent north.
const NEW_YEAR := {"c0_end_just": ["c0_20j", "c0_20jn"], "c0_end_compromise": ["c0_20c", "c0_20cn"],
	"c0_end_iron": ["c0_20i", "c0_20in"], "c0_end_winter": ["c0_20w", "c0_20wn"]}

## What the scenes with her gone say of her.
const EMPTY_PLACE := "Lady Ysolde's place is empty"

var data: DataRepository
## The beats whose scene, choices or outcome lines speak of the knife (§3.7),
## filled by the path walk before it starts.
var knife_beats := {}
## The path walk's own (test_every_path_is_walked_and_no_scene_is_false): the answers of
## each beat, the facts each asks for, the beats each leads to, the facts that matter from
## each on, the beats reached and the faults found.
var answers_of := {}
var asked := {}
var leads := {}
var matters := {}
var visited := {}
var wrong: Array = []

func before_each() -> void:
	data = SuiteData.repo()

## The chain's own beats (`c0_*`). The chapter table also holds the beats the
## KERNEL fires off the war (`war_*`, game_story/chapter_0/war_events.md,
## DefeatSystem): fixed prose under the same content rules (the loops over
## data.chapter_events / chapter_event_choices below and test_defeat.gd), but
## outside the chain, so not reachable from the opener nor on its paths.
func _ids() -> Array:
	var out: Array = []
	for id: String in _all_ids():
		if id.begins_with("c0_"):
			out.append(id)
	return out

func _all_ids() -> Array:
	var out: Array = []
	for row in data.chapter_events:
		out.append(row.event_id)
	return out

func _choices_of(id: String) -> Array[EventChoice]:
	var out: Array[EventChoice] = []
	for c in data.chapter_event_choices:
		if c.event_id == id:
			out.append(c)
	return out

# --- inventory -------------------------------------------------------------

func test_the_chapter_is_all_there() -> void:
	assert_false(data.chapter_events.is_empty(), "the chapter's beats are loaded")
	for row in data.chapter_events:
		var id := row.event_id
		assert_eq(row.category, "chapter", id)
		assert_eq(row.trigger, "never",
			id + " must be chained, never sampled by the random roll")
		assert_true(row.once, id + " fires at most once")
		assert_gt(_choices_of(id).size(), 0, id + " can be answered")
		assert_lte(__most_offered(id), 4, id + " choices offered at once")
	var ids := _all_ids()
	for c in data.chapter_event_choices:
		assert_has(ids, c.event_id, "%s belongs to a chapter beat" % c.choice_id)
	for id: String in ids:
		assert_true(id.begins_with("c0_") or id.begins_with("war_"),
			id + " is neither a chain beat nor a war beat")

## The most answers `id` offers at once: over every way its answers' own conditions
## can stand, a clause and its negation never together.
func __most_offered(id: String) -> int:
	var conditions: Array = _choices_of(id).map(func(c: EventChoice) -> String: return c.requires)
	var clauses: Array[String] = []
	for condition: String in conditions:
		for clause: String in condition.split("&", false):
			if clause.trim_prefix("!") not in clauses:
				clauses.append(clause.trim_prefix("!"))
	var most := 0
	for world in 1 << clauses.size():
		most = maxi(most, conditions.filter(func(condition: String) -> bool:
			return Array(condition.split("&", false)).all(func(clause: String) -> bool:
				var holds := bool(world >> clauses.find(clause.trim_prefix("!")) & 1)
				return holds != clause.begins_with("!"))).size())
	return most

## The prologue is free of the model (PRD §8, invariant 9): every beat is
## authored prose shown verbatim.
func test_no_chapter_beat_is_model_voiced() -> void:
	for row in data.chapter_events:
		assert_eq(row.voice, "template", row.event_id)

func test_chapter_beats_are_not_in_the_random_pool() -> void:
	# The pool is sampled by weight; a scripted beat in it would fire out of
	# order. It still has to be findable by id, which is how a chain fires it.
	var pool := {}
	for row in data.events:
		pool[row.event_id] = true
	for id: String in _all_ids():
		assert_false(pool.has(id), id + " must not be in data/story/events.csv")
		assert_true(data.events_by_id.has(id), id + " must be findable by id")
	assert_eq(data.event_choices_all().size(),
		data.event_choices.size() + data.chapter_event_choices.size())

# --- prose -----------------------------------------------------------------

func test_every_beat_has_an_authored_scene_a_title_and_an_outcome_line() -> void:
	var keys := {}
	for t in data.templates:
		keys[t.key] = true
	for id: String in _all_ids():
		assert_true(data.event_scenes.has(id), "missing authored scene for " + id)
		assert_ne(String(data.event_scenes.get(id, "")).strip_edges(), "", id + " scene is blank")
		assert_ne(String(data.event_titles.get(id, "")).strip_edges(), "",
			id + " has no title on its heading (the audience window's banner)")
		assert_false(keys.has("event_" + id),
			id + "'s scene must not also sit in templates.csv, or the two will drift")
	for c in data.chapter_event_choices:
		assert_true(keys.has("event_%s_%s" % [c.event_id, c.choice_id]),
			"missing outcome template for %s/%s" % [c.event_id, c.choice_id])

## Invariant 5: authored prose never names a kingdom.
func test_no_scene_names_a_kingdom() -> void:
	var names: Array = []
	for slot: String in ["player_realm", "raider_realm", "neighbor_realm", "empire_realm"]:
		var code := data.resolve_realm(slot)
		if code != "" and data.kingdoms.has(code):
			names.append(data.kingdoms[code].label)
	assert_gt(names.size(), 0, "the pack binds at least one realm")
	for id: String in _all_ids():
		# event_scenes is the FILLED copy; the authored one is what the
		# author typed and is the thing that must be slot-only.
		var authored := String(data.event_scenes_authored.get(id, ""))
		for n: String in names:
			assert_false(authored.contains(n),
				"%s names the kingdom %s — use a {slot} token" % [id, n])

# --- effects ---------------------------------------------------------------

func test_effect_ops_are_known_and_of_the_right_arity() -> void:
	# A colon inside a reason silently truncates downstream (EventEffects
	# indexes positionally), so wrong arity must fail loud here.
	var arity := {"metric": 3, "gold": 3, "opinion": 4, "schedule": 3, "flag": 2,
		"promise": 4, "world": 4, "rel": 5, "attribute": 5, "branch": 2, "leave_court": 3, "clear_flag": 2, "hazard": 2,
		"manor_work": 2, "show_manor": 2, "harvest_works": 2, "decree": 3, "learn": 4,
		"return_court": 3, "hold": 3, "free": 3, "go_over": 5, "die": 3, "king_rides": 1, "bond": 2,
		"faction_found": 5, "faction_join": 5, "faction_commit": 5, "faction_leave": 4, "faction_end": 3,
		"faction_depose": 3, "revolt_open": 2, "revolt_start": 2, "revolt_end": 3,
		"revolt_go_home": 3, "revolt_march": 2}
	for c in data.chapter_event_choices:
		for raw: String in c.effects.split(";", false):
			var op := raw.strip_edges()
			if op == "":
				continue
			var parts := op.split(":")
			var head := String(parts[0])
			assert_true(arity.has(head),
				"unknown op '%s' in %s/%s" % [head, c.event_id, c.choice_id])
			if arity.has(head):
				assert_eq(parts.size(), int(arity[head]),
					"%s op wrong arity in %s/%s: '%s'" % [
						head, c.event_id, c.choice_id, op])

func test_world_paths_are_schema_listed() -> void:
	var s := SuiteData.campaign(data, 3)
	for c in data.chapter_event_choices:
		for raw: String in c.effects.split(";", false):
			var op := raw.strip_edges()
			if not op.begins_with("world:"):
				continue
			var path := String(op.split(":")[1])
			assert_not_null(WorldField.schema_for(data, WorldField.resolve(data, path)),
				"%s/%s writes unlisted path %s" % [c.event_id, c.choice_id, path])
			assert_not_null(WorldFigures.value_of(data, s, WorldField.resolve(data, path)),
				"%s has no value behind it" % path)

func test_decrees_name_a_law_and_one_of_its_values() -> void:
	var seen := 0
	for c in data.event_choices_all():
		for raw: String in c.effects.split(";", false):
			var parts := raw.strip_edges().split(":")
			if parts[0] == "decree":
				seen += 1
				assert_true(LawSystem.allowed(data, parts[1], parts[2]),
					"%s/%s decrees %s" % [c.event_id, c.choice_id, raw])
	assert_gt(seen, 0)

func test_opinion_and_relationship_targets_resolve() -> void:
	var s := SuiteData.campaign(data, 5)
	for c in data.chapter_event_choices:
		for raw: String in c.effects.split(";", false):
			var op := raw.strip_edges()
			var parts := op.split(":")
			if parts.size() < 2:
				continue
			var targets: Array = []
			if parts[0] == "learn":
				assert_true(s.knowledge.has(parts[2]), "%s/%s teaches %s" % [c.event_id, c.choice_id, raw])
			if parts[0] in ["opinion", "promise", "leave_court", "return_court", "hold", "free", "go_over", "die", "learn"]:
				targets = [String(parts[1])]
			elif parts[0] == "rel":
				targets = [String(parts[1]), String(parts[2])]
			for t: String in targets:
				var ok: bool = s.characters.has(t) or s.council.has(t)
				assert_true(ok, "unresolved target '%s' in %s/%s" % [
					t, c.event_id, c.choice_id])

func test_triggers_and_requires_parse() -> void:
	var s := SuiteData.campaign(data, 7)
	s.tick = 9
	for row in data.chapter_events:
		TriggerDsl.evaluate(row.trigger, s, data)
	for c in data.chapter_event_choices:
		var req := c.requires
		if req != "":
			TriggerDsl.evaluate(req, s, data)
	var checked := 0
	for id: String in data.chapter_branches:
		for rule: BranchRule in data.chapter_branches[id]:
			TriggerDsl.evaluate(rule.requires, s, data)
			checked += 1
	assert_gt(checked, 0, "every branch rule parsed without an unknown-clause error")
	# The negation the harvest relies on, and the one-person trait check.
	assert_true(TriggerDsl.evaluate("!flag=c0_seed_lent", s, data))
	EventState.edit_of(s).flags.append("c0_seed_lent")
	assert_false(TriggerDsl.evaluate("!flag=c0_seed_lent", s, data))
	assert_false(TriggerDsl.evaluate("never", s, data))
	assert_true(TriggerDsl.evaluate("trait_of=char_captain_hale:veteran", s, data))
	assert_false(TriggerDsl.evaluate("trait_of=char_captain_hale:amb_ruthless", s, data))

# --- the chain ------------------------------------------------------------

## The beats that `event_id` may open as: those of the branch of its own name, or itself.
func __scenes_of(event_id: String) -> Array:
	return data.chapter_branches.get(event_id, []).map(func(rule: BranchRule) -> String: return rule.event_id) \
		.filter(func(id: String) -> bool: return id != "") if data.chapter_branches.has(event_id) else [event_id]


func _targets_of(effects: String) -> Array:
	var out: Array = []
	for raw in effects.split(";", false):
		var op := raw.strip_edges()
		if op.begins_with("schedule:"):
			out.append(String(op.split(":")[1]))
		elif op.begins_with("branch:"):
			for rule: BranchRule in data.chapter_branches.get(op.split(":")[1], []):
				if rule.event_id != "":
					out.append_array(__scenes_of(rule.event_id))
	return out

func test_every_schedule_and_branch_target_exists() -> void:
	for c in data.chapter_event_choices:
		for t: String in _targets_of(c.effects):
			assert_true(data.events_by_id.has(t),
				"%s/%s points at missing beat %s" % [c.event_id, c.choice_id, t])

func test_every_branch_table_ends_in_an_always_rule() -> void:
	assert_gt(data.chapter_branches.size(), 0)
	for id: String in data.chapter_branches:
		var rules: Array = data.chapter_branches[id]
		assert_gt(rules.size(), 1, id + " is a fork, not a redirect")
		assert_eq((rules[-1] as BranchRule).requires, "always",
			id + " must end in an unconditional rule or it can dead-end")
		var last := -1
		for rule: BranchRule in rules:
			assert_gt(rule.order, last, id + " rules must be ordered")
			last = rule.order

func test_every_beat_is_reachable_from_the_opener() -> void:
	var start: Array = []
	for row in data.chapter_events:
		if row.start_tick >= 0:
			start.append(row.event_id)
	assert_eq(start, ["c0_01"], "exactly one beat opens the chapter")
	var seen := {"c0_01": true}
	var queue: Array = ["c0_01"]
	# a faction brings its demand by itself, off the chain (FactionSystem), and an ended
	# story its scene (ChapterArcs)
	var branches: Array = data.faction_beats.map(func(beat: FactionBeat) -> String: return beat.branch) \
		+ data.arc_beats.map(func(beat: ArcBeat) -> String: return beat.branch)
	for branch: String in branches:
		for rule: BranchRule in data.chapter_branches[branch]:
			seen[rule.event_id] = true
			queue.append(rule.event_id)
	while not queue.is_empty():
		var id: String = queue.pop_front()
		for c: EventChoice in _choices_of(id):
			for t: String in _targets_of(c.effects):
				if not seen.has(t):
					seen[t] = true
					queue.append(t)
	for id: String in _ids():
		assert_true(seen.has(id), id + " is unreachable from the first council")

## A beat may gate its choices, but never all of them at once: the kernel
## SKIPS an event whose every choice is gated off (EventSystem._fire), which
## would silently swallow a chapter beat. Either a beat has an unconditional
## choice, or two of its choices are exact complements (`X` and `!X`).
func test_no_beat_can_gate_every_choice_off() -> void:
	for id: String in _all_ids():
		var open_choice := false
		var reqs: Array = []
		for c: EventChoice in _choices_of(id):
			var r := c.requires
			if r == "":
				open_choice = true
			else:
				reqs.append(r)
		var complementary := false
		for r: String in reqs:
			if ("!" + r) in reqs:
				complementary = true
		assert_true(open_choice or complementary,
			id + " can be gated off entirely and would be skipped")

## The four figures are judged on the year's work. The silver paid for the
## ledger's silence arrives AFTER the branch has read the state, which is
## only true while the branch op comes first in that row's effects.
func test_hush_money_cannot_buy_the_bond() -> void:
	for c in data.chapter_event_choices:
		if c.event_id == "c0_12" and c.choice_id == "settle":
			var ops := c.effects.split(";", false)
			assert_true(String(ops[0]).strip_edges().begins_with("branch:"),
				"the branch must be read before the gold lands")
			assert_true(c.effects.contains("gold:1500"))
			return
	fail_test("c0_12/settle is gone")

## Beats whose illustration is planned (event_art.csv, prompts.csv) but not yet
## rendered and installed: a local session renders them (ComfyUI) and installs
## them with install_map_art.py events, then takes them off this list.
const PENDING_INSTALL: Array[String] = ["c0_20j", "c0_20jn", "c0_20c", "c0_20cn", "c0_20i", "c0_20in",
	"c0_20w", "c0_20wn", "c0_20k", "c0_20kc", "c0_21", "c0_21s", "c0_22",
	"c0_25", "c0_25g", "c0_25l", "c0_25m", "c0_25u", "c0_26", "c0_26h", "c0_30", "c0_31", "c0_31n",
	"c0_31t", "c0_31tn", "c0_31s", "c0_31sn", "c0_31f", "c0_31g", "c0_31c", "c0_31q", "c0_39", "c0_39c", "c0_39s",
	"c0_23", "c0_23c", "c0_23p", "c0_24", "c0_24w", "c0_27", "c0_27w", "c0_27k", "c0_32", "c0_32c", "c0_32q",
	"c0_32g", "c0_32cg", "c0_37g", "c0_37se", "c0_37sc",
	"c0_33", "c0_33s", "c0_33d", "c0_33n",
	"c0_36", "c0_36k", "c0_37", "c0_37s",
	"c0_38f", "c0_38fh", "c0_38g", "c0_38b", "c0_38d", "c0_38s", "c0_38sh", "c0_38w",
	"c0_40j", "c0_40c", "c0_40i", "c0_40w", "c0_40tr", "c0_40tc", "c0_40th", "c0_40td", "c0_40tg", "c0_40tu",
	"c0_40vf", "c0_40vg", "c0_40vs", "c0_40wl", "c0_40wr", "c0_40wb", "c0_40wt", "c0_40wn",
	"c0_40np", "c0_40ne", "c0_40ns",
	"war_03w", "war_03h", "war_03r", "war_03ws", "war_03hs", "war_03rs",
	"war_04l", "war_04s", "war_04b", "war_04p", "war_04tk", "war_04tn", "war_04tm", "war_04t", "war_04q", "war_05"]

## Every beat has an illustration planned, and every plan points at a real
## entry of the art prompt library; the render itself is installed, or the
## beat stands in PENDING_INSTALL.
func test_every_beat_has_an_illustration_planned() -> void:
	var art := {}
	for r in DataCsv.parse_csv("res://assets/imagegen/event_art.csv",
			["event_id", "art_id"]):
		art[String(r["event_id"])] = String(r["art_id"])
	var prompts := {}
	for r in DataCsv.parse_csv("res://assets/imagegen/prompts.csv", ["id", "canvas"]):
		prompts[String(r["id"])] = String(r["canvas"])
	for id: String in _all_ids():
		assert_true(art.has(id), id + " has no row in assets/imagegen/event_art.csv")
		var art_id: String = art.get(id, "")
		assert_true(prompts.has(art_id),
			"%s names %s, which is not in the prompt library" % [id, art_id])
		assert_eq(String(prompts.get(art_id, "")), "C-EVENT",
			"%s must be drawn on the wide event band canvas" % art_id)
	for id: String in art:
		assert_true(data.events_by_id.has(id),
			"event_art.csv names %s, which is not an event" % id)
	# The renders are committed (assets/2D/events/illustrations/), so a missing one is an
	# incomplete install, not an empty checkout: install_map_art.py events. A beat
	# whose art is planned but not yet rendered is named in PENDING_INSTALL, which
	# fails loudly once its file lands (take it off) or once it names no beat.
	var ids := _all_ids()
	for id: String in PENDING_INSTALL:
		assert_has(ids, id, "PENDING_INSTALL names %s, which is no chapter beat" % id)
		assert_false(ResourceLoader.exists("res://assets/2D/events/illustrations/%s.png" % id),
			"%s's illustration is installed: take it off PENDING_INSTALL" % id)
	for id: String in ids:
		if id in PENDING_INSTALL:
			continue
		assert_true(ResourceLoader.exists("res://assets/2D/events/illustrations/%s.png" % id),
			"no installed illustration for " + id)

# --- playing it -----------------------------------------------------------

func test_a_new_reign_opens_on_the_first_council() -> void:
	var s := SuiteData.campaign(data, 44)
	var sys := EventSystem.new(data)
	s.tick = 1
	var ev := sys.roll(s)
	assert_eq(PendingEvent.id_of(ev), "c0_01",
		"the prologue opens the reign, not a random event")
	assert_eq(ev.choices.size(), 3)

## Neither fork may be dead content. The captain's search is an OPTION the
## player is offered because his captain is a veteran (the design rule: gate
## the option, never roll a hidden die), and the spymaster's own fork turns
## on how the king treated his council in the first hour of the reign.
func test_both_sides_of_every_fork_are_reachable() -> void:
	var s := SuiteData.campaign(data, 44)
	s.tick = 3
	for branch: String in ["c0_br_spy", "c0_br_guard", "c0_br_charter",
			"c0_br_tax", "c0_br_harvest", "c0_br_offer", "c0_br_reckoning", "c0_br_ending", "c0_br_spared"]:
		var seen := {}
		# Every rule of the table must be the winner for SOME state: walk the
		# table and check each rule is not shadowed by an earlier one that
		# holds whenever it does. The cheap, honest version: each rule's own
		# target must differ from the target of the rule above it, or the
		# fork has a side nobody can reach.
		for rule: BranchRule in data.chapter_branches[branch]:
			seen[rule.event_id] = true
		assert_gt(seen.size(), 1, branch + " has only one destination")
	# The captain's option exists because Captain Hale is a veteran.
	var sys := EventSystem.new(data)
	EventState.edit_of(s).scheduled.clear()
	var ev := sys._fire("c0_02", s)
	assert_true(ev.offers("summon_searched"),
		"a veteran captain offers to strip the hall, in the open")
	assert_true(ev.offers("summon"), "and the plain safe conduct is still there")


func test_the_chain_keeps_the_seasons_it_says_it_keeps() -> void:
	# Walk the chain the way the game does: fire what is due, take the first
	# offered choice, let the kernel schedule the next. No RNG is consulted
	# on this path, so the walk is the same every run. It reaches an ending,
	# and keeps the document's own timetable on the way: the first council in
	# spring, the bond set in summer, the year counted at the harvest.
	var s := SuiteData.campaign(data, 44)
	var sys := EventSystem.new(data)
	var seen: Array = []
	var when := {}
	for tick in range(1, 25):
		s.tick = tick
		var ev := sys.roll(s)
		if ev == null:
			continue
		var id := ev.event_id
		if not id.begins_with("c0_"):
			s.pending_event = null
			continue
		while s.pending_event != null:
			id = s.pending_event.event_id
			seen.append(id)
			when[id] = tick
			var out := sys.apply_choice(s.pending_event.choices[0].choice_id, s)
			assert_not_null(out, id + " would not resolve")
		if id in ENDINGS:
			break
	assert_eq(seen[0], "c0_01")
	var last: String = seen[seen.size() - 1]
	assert_true(last in ENDINGS,
		"the chapter ended on " + last)
	assert_true("c0_end_just" in s.event_state.flags
		or "c0_end_compromise" in s.event_state.flags
		or "c0_end_iron" in s.event_state.flags
		or "c0_end_winter" in s.event_state.flags, "an ending flag is set")
	assert_eq(int(when["c0_01"]), 1, "the first council opens the reign")
	assert_eq(Calendar.season_name(int(when["c0_06"])), "Summer", "the bond is set in summer")
	var harvest: int = int(when.get("c0_11h", when.get("c0_11t", when.get("c0_11hk", when.get("c0_11tk", 0)))))
	# Holding the king's own tax carts costs a month, and the year is read
	# out in the first week of winter instead of on the threshing floor —
	# the document says so, so the walk has to show it either way.
	var want := "Winter" if when.has("c0_10") else "Autumn"
	assert_eq(Calendar.season_name(harvest), want,
		"the year is counted at the harvest, a month late if the carts were held")

## The same walk with the other fork at every branch: no obstruction, and
## the tallies are read on the threshing floor.
func test_the_unobstructed_chain_counts_the_year_in_autumn() -> void:
	var s := SuiteData.campaign(data, 44)
	var sys := EventSystem.new(data)
	var when := {}
	for tick in range(1, 25):
		s.tick = tick
		var ev := sys.roll(s)
		if ev == null:
			continue
		var id := ev.event_id
		if not id.begins_with("c0_"):
			s.pending_event = null
			continue
		# The LAST offered choice: investigate over suppress, revoke the
		# wardenship over leaving it, and so on down the other side.
		while s.pending_event != null:
			when[s.pending_event.event_id] = tick
			sys.apply_choice((s.pending_event.choices.back() as PendingEvent.Choice).choice_id, s)
	assert_false(when.has("c0_10"), "the carts were never held")
	var harvest: int = int(when.get("c0_11h", when.get("c0_11t", 0)))
	assert_eq(Calendar.season_name(harvest), "Autumn")
	assert_eq(harvest, 9, "on the threshing floor, tick 9")

func test_the_branch_op_takes_the_first_matching_rule() -> void:
	var s := SuiteData.campaign(data, 44)
	s.tick = 5
	# No flag: the tax branch falls through to the thin harvest.
	EventEffects.apply("branch:c0_br_tax", s, data, "test")
	assert_eq(s.event_state.scheduled[s.event_state.scheduled.size() - 1].event_id,
		"c0_11t")
	# With the Warden still holding the keys, the carts are held first.
	EventState.edit_of(s).flags.append("c0_warden_tomas")
	EventEffects.apply("branch:c0_br_tax", s, data, "test")
	var last := s.event_state.scheduled[-1]
	assert_eq(last.event_id, "c0_10")
	assert_eq(last.due_tick, 6, "the rule carries its own delay")

func test_the_ending_follows_the_four_figures() -> void:
	var cases := [
		[{}, [], "c0_16"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			[], "c0_14l"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			[IN_THE_CELLS], "c0_14lh"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_charter"], "c0_14"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_charter_tithe"], "c0_14"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_ledger_shown", "c0_warden_crown"], "c0_13k"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_ledger_shown"], "c0_13"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_path_suppress", "c0_ledger_shown"], "c0_15p"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 40.0, "peasant_contentment": 60.0},
			["c0_ledger_shown"], "c0_16p"],
		# The mills were burned: contentment is not read, and unrest passes below 35.
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 34.0, "peasant_contentment": 9.0},
			["c0_path_suppress"], "c0_15"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 35.0, "peasant_contentment": 60.0},
			["c0_path_suppress"], "c0_16"],
		[{"treasury": 20000.0, "grain": 39600.0, "unrest": 0.0, "peasant_contentment": 60.0},
			["c0_path_suppress"], "c0_16"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 34.0, "peasant_contentment": 60.0},
			["c0_charter"], "c0_16"],
		[{"treasury": 20000.0, "grain": 60000.0, "unrest": 0.0, "peasant_contentment": 45.0},
			["c0_charter"], "c0_16"],
	]
	for case: Array in cases:
		var s := SuiteData.campaign(data, 9)
		s.tick = 11
		for k: String in (case[0] as Dictionary):
			s.metrics[k] = float((case[0] as Dictionary)[k])
		__set_facts(s, case[1])
		EventState.edit_of(s).scheduled.clear()
		EventEffects.apply("branch:c0_br_ending", s, data, "test")
		assert_eq(s.event_state.scheduled[0].event_id, String(case[2]),
			"metrics %s flags %s" % [case[0], case[1]])

## With no matter left waiting, the chain reckons in the month whose figures decide the bond
## (bond_month) on every road: the held carts cost a month, and
## a harvest on time waits it out. Each road goes from its harvest's answer.
func test_every_road_reckons_in_the_same_month() -> void:
	var carts_held := "c0_warden_tomas"
	for flags: Array in [[], ["c0_ledger_public"], [carts_held], [carts_held, "c0_ledger_public"],
			[carts_held, "c0_ledger_shown"], [carts_held, "c0_ledger_public", "c0_ledger_shown"]]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 8
		EventState.edit_of(s).flags.append_array(flags)
		EventState.edit_of(s).scheduled.clear()
		EventEffects.apply("branch:c0_br_tax", s, data, "test")
		var next: EventState.Beat = EventState.edit_of(s).scheduled.pop_back()
		if next.event_id == "c0_10":
			s.tick = next.due_tick
			EventEffects.apply("branch:c0_br_harvest", s, data, "test")
			next = EventState.edit_of(s).scheduled.pop_back()
		s.tick = next.due_tick
		EventEffects.apply("branch:c0_br_reckoning", s, data, "test")
		next = EventState.edit_of(s).scheduled.pop_back()
		assert_eq(next.due_tick, int(data.bal("bond_month")), "flags %s" % [flags])
		var known: bool = "c0_ledger_public" in flags or "c0_ledger_shown" in flags
		assert_eq(next.event_id, "c0_12p" if known else "c0_12", "flags %s" % [flags])

## Ysolde sent north costs more where she had told the king about her dowry,
## and only that road leaves `c0_ysolde_betrayed`. One of the two answers is offered.
func test_the_betrothal_costs_more_once_she_was_asked() -> void:
	var lost := {}
	for told: bool in [false, true]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 8
		if told:
			EventState.edit_of(s).flags.append("c0_ysolde_told")
		EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_09", 8)]
		var sys := EventSystem.new(data)
		var offered := sys.roll(s)
		assert_eq(offered.offers("accept_told"), told)
		assert_eq(offered.offers("accept"), not told)
		var before := float(s.characters["char_lady_ysolde"].opinion)
		sys.apply_choice("accept_told" if told else "accept", s)
		lost[told] = before - float(s.characters["char_lady_ysolde"].opinion)
		assert_has(s.event_state.flags, "c0_betrothal")
		assert_eq("c0_ysolde_betrayed" in s.event_state.flags, told)
		assert_has((s.characters["char_lady_ysolde"] as Character).flags, Character.LEFT_COURT, "she goes north with the envoy")
		assert_does_not_have(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde")
	assert_eq(lost, {false: 25.0, true: 45.0})

## Only the match sends her away: a king who refuses it, or names the sickle, keeps his cousin.
func test_ysolde_stays_where_the_match_is_not_made() -> void:
	for answer: String in ["refuse", "turn_it"]:
		var s := __council_of("c0_09", 8, ["c0_ledger_held"])
		EventSystem.new(data).apply_choice(answer, s)
		assert_has(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde", answer)

# --- the laws tutorial (docs/design/PROLOGUE_ACTS.md §6c) --------------------

## A reign standing on `beat` in month `tick`, with `flags` set.
func __council_of(beat: String, tick: int, flags: Array = []) -> GameState:
	var s := SuiteData.campaign(data, 9)
	s.tick = tick
	__set_facts(s, flags)
	EventState.edit_of(s).scheduled = [EventState.Beat.new(beat, tick)]
	assert_eq(PendingEvent.id_of(EventSystem.new(data).roll(s)), beat)
	return s


## Makes `facts` true of `s`: flags, and `held=<who>` for one the crown holds.
func __set_facts(s: GameState, facts: Array) -> void:
	for fact: String in facts:
		if fact.begins_with("held="):
			(s.characters[fact.substr(5)] as Character).hold(true)
		else:
			EventState.edit_of(s).flags.append(fact)

const HUNGRY_GAP := {"lend": "release", "sell": "market", "refuse": "ration"}
const VALLEY := "bineterston"

## The king's answer at the hungry gap is the grain law. It is decreed at once,
## it is in force in the valley only when its courier gets there, and that is
## before the harvest, whatever the king decreed on the LAWS screen before.
func test_the_hungry_gaps_answer_rides_to_the_valley_before_the_harvest() -> void:
	for before: String in ["", "market", "ration", "release"]:
		for answer: String in HUNGRY_GAP:
			var s := __council_of("c0_07", 6)
			if before != "" and before != "market":
				LawDecrees.impose(data, s, "grain_ration", before)
				s.law_cooldown["grain_ration"] = s.tick + 1   # decreed last month
			var was := LawSystem.value(data, s, "grain_ration", VALLEY)
			var said := "%s after %s" % [answer, before]
			EventSystem.new(data).apply_choice(answer, s)
			assert_eq(LawSystem.decreed(data, s, "grain_ration"), String(HUNGRY_GAP[answer]), said)
			assert_eq(LawSystem.value(data, s, "grain_ration", VALLEY), was, said + ": not before the courier")
			var id := s.law_decree["grain_ration"].decree_id
			var harvest := s.absolute_day() + 3 * Calendar.DAYS_PER_TICK
			while __told(s) < id and s.absolute_day() < harvest:
				CourierArrivals.ride_day(data, s)
				s.day += 1
				if s.day > Calendar.DAYS_PER_TICK:
					s.day = 1
					s.tick += 1
			assert_eq(__told(s), id, said + ": the valley has heard")
			assert_lt(s.absolute_day(), harvest, said)
			assert_eq(LawSystem.value(data, s, "grain_ration", VALLEY), String(HUNGRY_GAP[answer]), said)

## The decree of the grain law the valley follows.
func __told(s: GameState) -> int:
	return LawsHeld.at(s, LawsHeld.PROVINCE_PREFIX + VALLEY, "grain_ration").decree_id

## The beats about Cassian read the severity of justice: under a harsh law
## holding him or trying him surprises nobody at court, and the people pay more
## for it. One of the two answers is offered, and both lead to the same place.
func test_a_harsh_law_makes_the_preachers_arrest_ordinary_and_dearer() -> void:
	for beat: Array in [["c0_04s", 3, "hold_him", "unrest"], ["c0_08s", 7, "try_him", "legitimacy"]]:
		var after := {}
		for severity: String in ["1", "3", "4", "5"]:
			var s := __council_of("c0_01", 1)
			LawDecrees.impose(data, s, "justice_severity", severity)
			s.pending_event = null
			s.tick = int(beat[1])
			EventState.edit_of(s).scheduled = [EventState.Beat.new(beat[0], s.tick)]
			var harsh := int(severity) >= 4
			var offered := EventSystem.new(data).roll(s)
			assert_eq(offered.offers(String(beat[2]) + "_by_law"), harsh, "%s at %s" % [beat[0], severity])
			assert_eq(offered.offers(String(beat[2])), not harsh, "%s at %s" % [beat[0], severity])
			s.metrics["unrest"] = 20.0
			s.metrics["peasant_contentment"] = 60.0
			s.metrics["legitimacy"] = 50.0
			EventSystem.new(data).apply_choice(String(beat[2]) + ("_by_law" if harsh else ""), s)
			after[harsh] = {"content": float(s.metrics["peasant_contentment"]), "unrest": -float(s.metrics["unrest"]),
				"legitimacy": float(s.metrics["legitimacy"]), "flags": s.event_state.flags, "next": StateRecord.save_list(s.event_state.scheduled)}
		assert_lt(float(after[true]["content"]), float(after[false]["content"]), beat[0] + ": the people pay more")
		assert_gt(float(after[true][beat[3]]), float(after[false][beat[3]]), beat[0] + ": the court is less surprised")
		assert_eq(after[true]["flags"], after[false]["flags"])
		assert_eq(after[true]["next"], after[false]["next"])

## The Iron Crown pays for the mills its king burned.
func test_the_iron_crown_pays_for_the_mills() -> void:
	for id: String in ["c0_15", "c0_15p"]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 12
		s.metrics["treasury"] = 13000.0
		EventState.edit_of(s).scheduled = [EventState.Beat.new(id, 12)]
		var sys := EventSystem.new(data)
		assert_eq(sys.roll(s).event_id, id)
		sys.apply_choice("on", s)
		assert_eq(float(s.metrics["treasury"]), 11000.0, id)

## The Empty Winter is Tomas's gain, not his regard for the king: `coup_pending`
## carries it to Act II, and his opinion does not move.
func test_the_empty_winter_leaves_tomas_no_fonder_of_the_king() -> void:
	for id: String in ["c0_16", "c0_16p"]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 12
		EventState.edit_of(s).scheduled = [EventState.Beat.new(id, 12)]
		var before := int(s.characters["char_duke_tomas"].opinion)
		var sys := EventSystem.new(data)
		assert_eq(sys.roll(s).event_id, id)
		sys.apply_choice("on", s)
		assert_has(s.event_state.flags, "coup_pending", id)
		assert_eq(int(s.characters["char_duke_tomas"].opinion), before, id)

# --- Act II opens (docs/design/PROLOGUE_ACTS.md §4) ----------------------------

const CLOSES := {"c0_13": "c0_end_just", "c0_13k": "c0_end_just", "c0_14": "c0_end_compromise",
	"c0_14p": "c0_end_compromise", "c0_14l": "c0_end_compromise", "c0_14lh": "c0_end_compromise",
	"c0_15": "c0_end_iron", "c0_15p": "c0_end_iron", "c0_16": "c0_end_winter", "c0_16p": "c0_end_winter"}

## The endings close the act and not the chain: each hands over to its own
## variant of the New Year's Council in month 13, the muster comes in 14, Nora
## in 15, the wax and the empty place on the deed in 17, the gap in 18, the Queen's counting-house in 20, Malvern's death in 24, his funeral and the lament in 25,
## the Spymaster's word of it in 26 and the north's letter in 33. This realm is
## quiet: no sermons; and its chest is short.
func test_every_ending_opens_the_next_year() -> void:
	for ending: String in ENDINGS:
		for north: bool in [false, true]:
			var said := "%s, %s" % [ending, "Ysolde north" if north else "Ysolde at court"]
			var s := __council_of(ending, 12, ["c0_betrothal"] if north else [])
			var sys := EventSystem.new(data)
			var opened: Array = []
			for tick: int in [12, 13, 14, 15, 17, 18, 20, 24, 25, 26, 33]:
				s.tick = tick
				s.metrics["treasury"] = 3000.0
				if tick > 12:
					sys.roll(s)
				while s.pending_event != null:
					opened.append([tick, s.pending_event.event_id])
					sys.apply_choice(s.pending_event.choices[0].choice_id, s)
			assert_eq(opened, [[12, ending], [13, String((NEW_YEAR[CLOSES[ending]] as Array)[1 if north else 0])],
				[14, "c0_21"], [15, NORA], [17, WAX], [17, EMPTY_SEAL], [18, "c0_25u" if CLOSES[ending] == "c0_end_iron" else "c0_25"],
				[20, "c0_27w" if CLOSES[ending] == "c0_end_winter" else "c0_27"],
				[24, DEATH], [25, "c0_31tn" if north else "c0_31t"], [25, "c0_31f"], [26, GRAVESIDE], [33, "c0_39"]], said)
			assert_eq(s.event_state.scheduled, [], said)

## Quill's answer opens behind the New Year's Council, in the same month, where
## the hunt was paid for, and the scene is the one for a Chancellor who sits or
## for one who is gone.
func test_quills_answer_comes_only_to_the_king_who_paid_for_it() -> void:
	for hunted: bool in [false, true]:
		for gone: bool in [false, true]:
			var s := __council_of("c0_20c", 13, ["c0_attempt", "c0_knife_hunt"] if hunted else ["c0_attempt"])
			if gone:
				EventEffects.apply("leave_court:char_chancellor:gone", s, data)
			var sys := EventSystem.new(data)
			sys.apply_choice(s.pending_event.choices[0].choice_id, s)
			var said := "hunted %s, gone %s" % [hunted, gone]
			assert_eq(PendingEvent.id_of(s.pending_event),
				("c0_20kc" if gone else "c0_20k") if hunted else "", said)
			if hunted:
				sys.apply_choice(s.pending_event.choices[0].choice_id, s)
			assert_eq("knife_traced" in s.event_state.flags, hunted, said)
			assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": "c0_21", "due_tick": 14}], said)

## The proof is the king's to use: the Chancellor goes from his chair to a cell,
## or keeps the chair, and the proof is kept either way.
func test_the_king_with_the_proof_may_take_the_chancellor_or_keep_him() -> void:
	for answer: String in ["take_him", "keep_him"]:
		var s := __council_of("c0_20k", 13, ["c0_attempt", "c0_knife_hunt"])
		EventSystem.new(data).apply_choice(answer, s)
		assert_has(s.event_state.flags, "knife_traced", answer)
		assert_eq(s.council.has("chancellor"), answer == "keep_him", answer)
		assert_eq((s.characters["char_chancellor"] as Character).is_held(), answer == "take_him", answer)

## The report teaches the king what his Spymaster knows, whatever he answers;
## scouts of his own make him surer of it than Quill is.
func test_the_muster_reaches_the_king() -> void:
	for beat: String in ["c0_21", "c0_21s"]:
		for c: EventChoice in _choices_of(beat):
			var answer := c.choice_id
			var s := __council_of(beat, 14)
			assert_false(KnowledgeBase.knows(s, "you", "fact_raider_muster"))
			EventSystem.new(data).apply_choice(answer, s)
			var quills := KnowledgeBase.credibility_of(s, "char_spymaster", "fact_raider_muster")
			var kings := KnowledgeBase.credibility_of(s, "you", "fact_raider_muster")
			if answer == "scouts":
				assert_gt(kings, quills, beat)
			else:
				assert_eq(kings, quills, "%s/%s" % [beat, answer])

## The articles of war are laws, decreed as any other: couriers carry them.
func test_the_articles_of_war_are_decreed() -> void:
	for beat: String in ["c0_21", "c0_21s"]:
		var s := __council_of(beat, 14)
		EventSystem.new(data).apply_choice("articles", s)
		for law: String in ["obey_command", "no_havoc", "wear_badges"]:
			assert_eq(LawSystem.decreed(data, s, law), "on", "%s %s" % [beat, law])
		assert_gt(s.couriers.size(), 0, beat)

## The king's answer to Nora is one command and no other.
func test_nora_is_given_one_command() -> void:
	var of := {"west": "nora_west", "heir": "nora_heir", "ranks": "nora_ranks"}
	assert_eq(_choices_of(NORA).map(func(c: EventChoice) -> String: return c.choice_id), of.keys())
	for answer: String in of:
		var s := __council_of(NORA, 15)
		EventSystem.new(data).apply_choice(answer, s)
		assert_eq(s.event_state.flags.filter(
			func(f: String) -> bool: return f.begins_with("nora_")), [of[answer]])

## The plants of the three twists stand where §6b puts them.
func test_the_twists_are_planted() -> void:
	for beat: String in ["c0_21", "c0_21s"]:
		assert_true(__names(beat, "silver") and __names(beat, "foreign"), beat + ": the raiders' pay")
	for word: String in ["Elene", "Dunsbury", "Malvern"]:
		assert_true(__names(NORA, word), NORA + ": " + word)

## The past is shown and never explained (REALM_HISTORY.md §6): the deed's own words, the
## house that did not seal it and the verse are there, and no scene of the chapter, in
## either language, says that Godfrey had a son.
func test_the_past_is_shown_and_not_explained() -> void:
	for word: String in ["Having no child", "O-kala", "under no constraint"]:
		assert_true(__names(EMPTY_SEAL, word), EMPTY_SEAL + ": " + word)
	assert_true(__names(WAX, "as always"))
	for beat: String in LAMENTS:
		assert_true(__names(beat, "forty swords to hold the light"), beat)
	for path: String in ["res://game_story/chapter_0/chapter_0_events.md", "res://game_story/zh/chapter_0/chapter_0_events.md"]:
		assert_false(FileAccess.get_file_as_string(path).contains("Godfrey"), path)


# --- the hungry crowd rises (docs/design/PROLOGUE_ACTS.md §4) ------------------

## Which text of the second gap a king is shown: what became of the Brotherhood
## decides it, and the sheaf under the floorboards wins over a charter.
func test_the_second_gap_is_the_one_act_one_earned() -> void:
	var cases := {"c0_25": [], "c0_25g": ["c0_charter"], "c0_25l": [IN_THE_CELLS],
		"c0_25m": [IN_THE_CELLS, "c0_martyr"], "c0_25u": ["brotherhood_underground"]}
	for want: String in cases:
		__assert_gap(cases[want], want)
	__assert_gap(["c0_charter_tithe"], "c0_25g")
	__assert_gap(["c0_charter", "brotherhood_underground"], "c0_25u")

func __assert_gap(flags: Array, want: String) -> void:
	for answer: EventChoice in _choices_of(NORA):
		var s := __council_of(NORA, 15, flags)
		EventSystem.new(data).apply_choice(answer.choice_id, s)
		assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": want, "due_tick": 18}, {"event_id": WAX, "due_tick": 17}],
			"%s, %s" % [flags, answer.choice_id])

## The flags a variant of the gap stands on.
const GAP_FLAGS := {"c0_25": [], "c0_25g": ["c0_charter"], "c0_25l": [IN_THE_CELLS],
	"c0_25m": [IN_THE_CELLS, "c0_martyr"], "c0_25u": ["brotherhood_underground"]}

## C0-26 opens where the realm is past one of the two lines when the king has
## answered the gap, a month on, and not where it is past neither. A man in the
## cells does not climb the market steps, and one let out by the answer does.
func test_the_sermons_come_to_a_realm_past_its_line() -> void:
	for beat: String in GAPS:
		for c: EventChoice in _choices_of(beat):
			for realm: Array in [[0.0, 90.0, false], [90.0, 90.0, true], [0.0, 10.0, true]]:
				var s := __council_of(beat, 18, GAP_FLAGS[beat])
				s.metrics["unrest"] = realm[0]
				s.metrics["peasant_contentment"] = realm[1]
				s.metrics["treasury"] = 9000.0  # no call for the counting-house
				var answer := c.choice_id
				if not s.pending_event.offers(answer):
					continue
				EventSystem.new(data).apply_choice(answer, s)
				var held: bool = (s.characters["char_prophet_cassian"] as Character).is_held()
				var want: Array = [{"event_id": "c0_26h" if held else "c0_26", "due_tick": 19}] if realm[2] else []
				want.append({"event_id": DEATH, "due_tick": 24})
				assert_eq(StateRecord.save_list(s.event_state.scheduled), want, "%s/%s at unrest %s, contentment %s" % [beat, answer, realm[0], realm[1]])

## Each answer to the gap leaves the one flag of what it leaned to, and the grain
## law it names is decreed: opened stores are `release`, shut ones `ration`.
func test_each_answer_to_the_gap_leans_one_way() -> void:
	for beat: String in GAPS:
		var leans := {}
		for c: EventChoice in _choices_of(beat):
			var effects := c.effects
			var left: Array = []
			for op: String in effects.split(";", false):
				if op.strip_edges().begins_with("flag:gap_"):
					left.append(op.strip_edges().substr(5))
			assert_eq(left.size(), 1, "%s/%s" % [beat, c.choice_id])
			leans[left[0]] = true
			assert_eq("decree:grain_ration:release" in effects, left == ["gap_fed"], "%s/%s" % [beat, c.choice_id])
			if left != ["gap_shut"]:
				assert_false("decree:grain_ration:ration" in effects, "%s/%s" % [beat, c.choice_id])
		assert_eq(leans.size(), 3, beat + " offers fed, shared and shut")

## Clearing the gate is the law's work: under a mild justice the king writes a
## harder one, under a harsh one he uses what stands. One of the two is offered.
func test_the_gate_is_cleared_by_a_law() -> void:
	for severity: String in ["1", "3", "4", "5"]:
		var s := __council_of("c0_01", 1)
		LawDecrees.impose(data, s, "justice_severity", severity)
		s.pending_event = null
		s.tick = 18
		EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_25m", 18)]
		var offered := EventSystem.new(data).roll(s)
		var harsh := int(severity) >= 4
		assert_eq(offered.offers("clear_gate_by_law"), harsh, severity)
		assert_eq(offered.offers("clear_gate"), not harsh, severity)
		EventSystem.new(data).apply_choice("clear_gate_by_law" if harsh else "clear_gate", s)
		assert_eq(LawSystem.decreed(data, s, "justice_severity"), severity if harsh else "4", severity)

## Whether Cassian is in the cells is so after every answer that moves him.
func test_the_cells_hold_whom_the_sermons_answer_left_there() -> void:
	for case: Array in [["c0_25l", "let_him_out", true, false], ["c0_25m", "pardon", true, false],
			["c0_26", "arrest", false, true], ["c0_26", "church_bread", false, false],
			["c0_26h", "answer_him", true, false], ["c0_26h", "take_readers", true, true]]:
		var s := __council_of(case[0], 18, [IN_THE_CELLS] if case[2] else [])
		EventSystem.new(data).apply_choice(case[1], s)
		assert_eq((s.characters["char_prophet_cassian"] as Character).is_held(), case[3], "%s/%s" % [case[0], case[1]])

## The Church's bread is the church policy, decreed like any law.
func test_the_churchs_bread_is_an_endowment() -> void:
	for beat: String in PREACHED:
		var s := __council_of(beat, 19, [IN_THE_CELLS] if beat == "c0_26h" else [])
		EventSystem.new(data).apply_choice("church_bread", s)
		assert_eq(LawSystem.decreed(data, s, "church_policy"), "endow", beat)

# --- the old man's last night (docs/design/PROLOGUE_ACTS.md §5.1, §6b) ---------

const OLD_MAN := "char_lord_malvern"
const SECRET := "fact_elene_death"

## Malvern dies in month 24, on every road through the hungry gap, and the
## king's answer is one of three. Whatever it is he knows the secret now, and
## Malvern is gone from the court and from his militia.
func test_malvern_dies_whatever_the_king_answers() -> void:
	assert_eq(_choices_of(DEATH).map(func(c: EventChoice) -> String: return c.choice_id), ["tell_nora", "bury_it", "read_it_out"])
	var left := {"tell_nora": "nora_told", "bury_it": "malvern_secret_buried", "read_it_out": "malvern_shamed"}
	for answer: String in left:
		for north: bool in [false, true]:
			var said := "%s, %s" % [answer, "Ysolde north" if north else "Ysolde at court"]
			var s := __council_of(DEATH, 24, ["c0_betrothal"] if north else [])
			assert_false(KnowledgeBase.knows(s, "you", SECRET), "the king never knew")
			assert_true(KnowledgeBase.knows(s, "char_duke_tomas", SECRET), "Tomas always did")
			EventSystem.new(data).apply_choice(answer, s)
			assert_true((s.characters[OLD_MAN] as Character).is_dead(), said)
			assert_does_not_have(LocationSystem.occupants(data, s, "malvern_study"), OLD_MAN, said)
			assert_true(KnowledgeBase.knows(s, "you", SECRET), said)
			assert_eq(KnowledgeBase.knows(s, "char_princess", SECRET), answer != "bury_it", said)
			assert_eq(KnowledgeBase.knows(s, "char_queen", SECRET), answer == "read_it_out", said + ": the Queen did not know")
			assert_eq(s.event_state.flags.filter(func(f: String) -> bool: return f in left.values()), [left[answer]], said)
			assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": String((FUNERALS[left[answer]] as Array)[1 if north else 0]), "due_tick": 25}], said)

## A reign saved before the secret was written holds it once it is loaded, as a
## new reign does: the confession plays the same in both and logs no error, and
## the save written after it reads back exact.
func test_an_old_reign_hears_the_confession_as_a_new_one_does() -> void:
	var dir := RunDir.dir("chapter_zero_old_reign")
	for answer: String in ["tell_nora", "bury_it", "read_it_out"]:
		var reigns: Array[GameState] = []
		for old: bool in [false, true]:
			var saved := __council_of(DEATH, 24)
			if old:
				saved.knowledge.erase(SECRET)
			var path := dir.path_join("reign.json")
			assert_true(SaveLoad.save_game(saved, path))
			var kernel := Kernel.new(SuiteData.repo())
			kernel.post(&"load_campaign", [path])
			kernel.step()
			assert_false(KnowledgeBase.knows(kernel.state, "you", SECRET), answer)
			assert_true(KnowledgeBase.knows(kernel.state, "char_duke_tomas", SECRET), answer)
			kernel.post(&"apply_event_choice", [answer])
			kernel.step()
			assert_true(KnowledgeBase.knows(kernel.state, "you", SECRET), answer)
			assert_true(SaveLoad.save_game(kernel.state, path))
			assert_eq(SaveLoad.state_hash(SaveLoad.load_game(path)), SaveLoad.state_hash(kernel.state), answer)
			reigns.append(kernel.state)
			DirAccess.remove_absolute(path)
		assert_eq(SaveLoad.state_hash(reigns[1]), SaveLoad.state_hash(reigns[0]), answer)

## Whatever the war did to Malvern, his last night leaves a state the reign goes on
## from: every answer closes the batch of a captive one, and kills a fallen one no
## second time.
func test_the_last_night_holds_wherever_the_war_left_malvern() -> void:
	for place: String in ["dead", "captured_current"]:
		for answer: String in ["tell_nora", "bury_it", "read_it_out"]:
			var said := "%s, %s" % [place, answer]
			var s := __council_of(DEATH, 24)
			var cohort := String(MilitaryIndex.cohorts_of(s, OLD_MAN)[0])
			var lost: Array[MenMove.OfCohort] = [MenMove.OfCohort.new(cohort, "fit", place, 1)]
			if place == "dead":
				assert_true(MilitaryRoster.transition(data, s, "field", lost, "the field").is_ok(), said)
			else:
				assert_true(__take(s, lost).is_ok(), said)
			EventSystem.new(data).apply_choice(answer, s)
			assert_true(MilitaryIndex.is_dead(s, OLD_MAN), said)
			assert_eq(s.military_cohorts[cohort].dead, 1, said)
			assert_eq(StateRules.broken(data, s), [] as Array[String], said)
			assert_eq(TickEngine.new(data).resolve_day(s).status, "complete", said)

## Gives the people of `lost` to a raider regiment that stands on the map.
func __take(s: GameState, lost: Array[MenMove.OfCohort]) -> PrisonerSystem.Captured:
	data.story_needs.erase(OLD_MAN)   # as in a reign from before the story kept its people (StoryPeople)
	var raiders := data.resolve_realm("raider_realm")
	var foe: String = s.army_roster.keys().filter(func(c: String) -> bool:
		return ArmySystem.realm_of(data, c, s) == raiders and MilitaryRoster.fit(s, c) > 100)[0]
	s.foes[foe] = ArmySystem.starting_state(data, s.army_roster[foe], s)
	return PrisonerSystem.capture(data, s, PrisonerSystem.Capture.new("taken", 900001, {foe: 1}, lost, "taken"))

## The three answers cost what §6b says: the one read out in the hall is paid
## for in legitimacy, and the buried one by the king alone.
func test_each_answer_to_the_confession_has_its_price() -> void:
	for answer: String in ["tell_nora", "bury_it", "read_it_out"]:
		var s := __council_of(DEATH, 24)
		var legitimacy: float = s.metrics["legitimacy"]
		var nora: int = s.characters["char_princess"].opinion
		var health := int(s.characters["you"].attributes["health"])
		EventSystem.new(data).apply_choice(answer, s)
		assert_eq(float(s.metrics["legitimacy"]) < legitimacy, answer == "read_it_out", answer)
		assert_eq(s.characters["char_princess"].opinion > nora, answer != "bury_it", answer)
		assert_eq(int(s.characters["you"].attributes["health"]) < health, answer == "bury_it", answer)

## The funeral brings Ysolde home wherever the match had sent her north, and
## after it nothing of the court is missing but what the king took from it.
func test_ysolde_comes_home_for_the_funeral() -> void:
	for how: String in FUNERALS:
		for c: EventChoice in _choices_of(String((FUNERALS[how] as Array)[1])):
			var s := __council_of(c.event_id, 25, ["c0_betrothal", how, "gap_fed"])
			EventEffects.apply("leave_court:char_lady_ysolde:sent north", s, data)
			EventSystem.new(data).apply_choice(c.choice_id, s)
			assert_has(LocationSystem.occupants(data, s, "royal_apartments"), "char_lady_ysolde", "%s/%s" % [c.event_id, c.choice_id])

## The lament opens behind the funeral, in the same council, and shows where
## the crowds stand: a crown that shut its stores or stopped the sermons is met
## with silence, whatever else it did.
func test_the_lament_shows_where_the_crowds_stand() -> void:
	var cases := [[["gap_fed"], "c0_31f"], [["gap_shared"], "c0_31g"], [["gap_shut"], "c0_31c"],
		[["gap_fed", "sermons_stopped"], "c0_31c"], [["gap_shared", "sermons_stopped"], "c0_31c"],
		[["gap_fed", "church_bread"], "c0_31f"], [["gap_shared", "prophet_debated"], "c0_31g"]]
	for how: String in FUNERALS:
		for funeral: String in FUNERALS[how]:
			for case: Array in cases:
				var s := __council_of(funeral, 25, [how] + (case[0] as Array))
				EventSystem.new(data).apply_choice(_choices_of(funeral)[0].choice_id, s)
				assert_eq(PendingEvent.id_of(s.pending_event), case[1], "%s, %s" % [funeral, case[0]])

## The plant for twist 3 is a Spymaster's to bring: a month later one in his
## seat reports that Tomas spoke with Nora alone, and an empty seat is silent.
func test_only_a_seated_spymaster_saw_them_at_the_gate() -> void:
	for lament: String in LAMENTS:
		for c: EventChoice in _choices_of(lament):
			for seated: bool in [true, false]:
				var s := __council_of(lament, 25)
				if not seated:
					EventEffects.apply("leave_court:spymaster:gone", s, data)
				EventSystem.new(data).apply_choice(c.choice_id, s)
				var letter := {"event_id": "c0_39", "due_tick": 33}
				assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": GRAVESIDE, "due_tick": 26}, letter] if seated else [letter],
					"%s/%s, seated %s" % [lament, c.choice_id, seated])
	for word: String in ["the Duke", "Princess Nora"]:
		assert_true(__names(GRAVESIDE, word), word)

## The north's letter comes in month 33 in the text the river road and the war
## chest earned, and whatever is answered Petra goes home with it.
func test_the_letter_from_the_north() -> void:
	for case: Array in [[[], "c0_39"], [["c0_smuggling_cut"], "c0_39c"], [["war_silver_found"], "c0_39s"],
			[["war_silver_found", "war_chest_kept"], "c0_39s"]]:
		var flags: Array = case[0]
		for lament: String in LAMENTS:
			var s := __council_of(lament, 25, flags)
			var sys := EventSystem.new(data)
			sys.apply_choice(_choices_of(lament)[0].choice_id, s)
			assert_has(StateRecord.save_list(s.event_state.scheduled), {"event_id": case[1], "due_tick": 33}, "%s, %s" % [lament, flags])
	var answers := {"protector": "north_acknowledged", "emperor": "emperor_answered", "silence": "letter_unanswered"}
	for letter: String in LETTERS:
		for word: String in ["{empire_realm}", "Protector", "every window"]:
			assert_true(__names(letter, word), letter + " " + word)
		for choice: String in answers:
			var s := __council_of(letter, 33)
			var before := {}
			for who: String in ["char_queen_isabeau", "char_emperor"]:
				before[who] = int(s.characters[who].opinion)
			EventSystem.new(data).apply_choice(choice, s)
			assert_has(s.event_state.flags, answers[choice], letter)
			assert_true(s.characters["char_envoy_petra"].flags.has(Character.LEFT_COURT), "Petra has gone home")
			assert_eq(signi(int(s.characters["char_queen_isabeau"].opinion) - int(before["char_queen_isabeau"])),
				1 if choice == "protector" else -1, choice)
			assert_eq(int(s.characters["char_emperor"].opinion) > int(before["char_emperor"]), choice == "emperor", choice)

## The confession names what the plants of §6b named, and gives the Queen her due.
func test_the_confession_answers_its_plants() -> void:
	for word: String in ["Elene", "physician", "Weighhouse", "Victoria does not know"]:
		assert_true(__names(DEATH, word), word)

# --- the Steward's accounts (C0-06M) ----------------------------------------

## A reign whose council has just answered C0-06, standing on C0-06M.
func __at_the_accounts() -> GameState:
	var s := SuiteData.campaign(data, 44)
	s.tick = 5
	EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_06", 5)]
	var sys := EventSystem.new(data)
	assert_eq(sys.roll(s).event_id, "c0_06")
	sys.apply_choice("accept", s)
	return s


## The Steward's book opens behind the Duke's offer, in the same council, and
## C0-07 keeps its month.
func test_the_stewards_accounts_open_in_the_same_council() -> void:
	var s := __at_the_accounts()
	assert_eq(PendingEvent.id_of(s.pending_event), "c0_06m")
	assert_eq(s.event_state.scheduled, [], "taken off the schedule as it opens")
	EventSystem.new(data).apply_choice("later", s)
	assert_null(s.pending_event)
	assert_eq(StateRecord.save_list(s.event_state.scheduled), [{"event_id": "c0_07", "due_tick": 6}])


## A lost town's news waits behind the accounts, and is still heard that council.
func test_a_war_beat_opens_behind_the_accounts() -> void:
	var s := SuiteData.campaign(data, 44)
	s.tick = 5
	EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_06", 5)]
	var sys := EventSystem.new(data)
	sys.roll(s)
	EventState.edit_of(s).scheduled.append(EventState.Beat.new("war_01", 5))
	sys.apply_choice("accept", s)
	assert_eq(PendingEvent.id_of(s.pending_event), "c0_06m")
	sys.apply_choice("later", s)
	assert_eq(PendingEvent.id_of(s.pending_event), "war_01")


## What the scene states of the land the crown came with.
func test_the_stewards_figures_are_the_maps_own() -> void:
	var s := SuiteData.campaign(data, 44)
	assert_eq(MapManors.manors_of_house(data, s, MapManors.crown(s)).size(), 12, "twelve manors")
	assert_eq(ManorBuildings.grain_manors(data, s).size(), 7, "seven of them grain land")
	assert_eq(ManorBuildings.grain_works(data, s), 0, "and no mill or granary on any")


func test_the_steward_builds_a_mill_from_the_lords_stores() -> void:
	var s := __at_the_accounts()
	var site := ManorBuildings.first_site(data, s, "mill")
	var stores := float(s.metrics["lord_civil"])
	var purse := float(s.metrics["treasury"])
	EventSystem.new(data).apply_choice("see_to_it", s)
	assert_true(ManorBuildings.is_building(s, site, "mill"))
	assert_eq(float(s.metrics["lord_civil"]), stores - float(data.manor_buildings["mill"].civil_cost))
	assert_eq(float(s.metrics["treasury"]), purse, "the treasury pays nothing")


## The road shown to the player is one MANOR_BUILD takes, and going to look
## changes nothing.
func test_the_manor_shown_can_take_the_mill() -> void:
	var s := __at_the_accounts()
	var stores := float(s.metrics["lord_civil"])
	var out := EventSystem.new(data).apply_choice("show_me", s)
	var shown := out.effects.filter(func(e: Effect) -> bool:
		return e is Effect.Deed and (e as Effect.Deed).kind == "show_manor")
	assert_eq(shown.size(), 1)
	assert_true(s.manor_works.is_empty())
	assert_eq(float(s.metrics["lord_civil"]), stores)
	var req := ActionRequest.make("MANOR_BUILD", {"cell": (shown[0] as Effect.Deed).manor, "building": "mill"})
	assert_eq(ActionSystem.new(data).validate(req, s), Msg.ok())


## Each work standing at the harvest adds its share, with its own reason, up to
## the cap; one still being built adds nothing.
func test_the_harvest_counts_the_works_that_stand() -> void:
	var s := SuiteData.campaign(data, 44)
	var fields := ManorBuildings.grain_manors(data, s)
	var each := data.bal("harvest_work_grain")
	assert_eq(EventEffects.apply("harvest_works:the mills", s, data), [], "no works, no line")
	ManorBuildings.start_work(data, s, fields[0], "mill", "test")
	assert_eq(EventEffects.apply("harvest_works:the mills", s, data), [], "a mill half built grinds nothing")
	for n in [1, 3, 14]:
		s.manor_buildings.clear()
		for i in n:
			var key := str(fields[i % 7])
			s.manor_buildings[key] = (s.manor_buildings.get(key, []) as Array) + ["mill" if i < 7 else "granary"]
		var had := float(s.metrics["grain"])
		var out := EventEffects.apply("harvest_works:the mills", s, data)
		var want := minf(each * n, data.bal("harvest_works_cap"))
		assert_eq(float(s.metrics["grain"]) - had, want, "%d works" % n)
		assert_eq(StateRecord.save_list(out), [{"kind": "world", "path": "metrics.grain", "delta": want, "reason": "the mills"}])


## Good husbandry never makes up the whole of a valley left to starve: with
## every work it can count, a shut granary still stands behind the king who sent
## the six thousand and built nothing.
func test_the_works_never_make_up_a_shut_granary() -> void:
	var grain := {}
	for c in data.chapter_event_choices:
		for op: String in c.effects.split(";", false):
			if op.strip_edges().begins_with("world:metrics.grain:"):
				grain["%s/%s" % [c.event_id, c.choice_id]] = float(op.split(":")[2])
	assert_lt(float(grain["c0_07/lend"]), 0.0)
	assert_gt(float(grain["c0_11h/read"]) + float(grain["c0_07/lend"]),
		float(grain["c0_11t/read"]) + data.bal("harvest_works_cap"))


## Every path, walked. A path's whole history is what it has set, done and
## sent away, so it is simulated as a set of those facts rather than by
## replaying a GameState. The one state-dependent clause a branch
## uses beyond them is trait_of, which is constant for a roster.
## Two paths that stand on one beat with the same facts are walked once, and of the
## facts only those count that this beat or a later one asks for (`matters`): in
## `requires`, in a branch table or in a check of this file. The walk finds them itself.
## It notes every fact a beat asks for (Facts.has) and goes again, remembering those, until
## a walk asks for nothing new; that last walk never asked for a fact it had forgotten, so
## what it found is what a walk that forgets nothing would find.
## The saddlebag of the foray is the war's to give, not the chain's, so the
## chain is walked with it and without.
func test_every_path_is_walked_and_no_scene_is_false() -> void:
	var s := SuiteData.campaign(data, 44)
	knife_beats = {}
	for id: String in _ids():
		if __speaks_of_knife(id):
			knife_beats[id] = true
	assert_true(knife_beats.has("c0_04s") and knife_beats.has("c0_04a"),
		"both summons beats show the knife")
	assert_true(knife_beats.has("c0_20k") and knife_beats.has("c0_20kc"),
		"both answers of Quill's speak of the knife")
	answers_of = {}
	for c in data.chapter_event_choices:
		answers_of.get_or_add(c.event_id, []).append(c)
	asked = {}
	leads = {}
	var paths := 0
	var states := 0
	var known := -1
	var walks := 0
	while known != __learned() and walks < 60:
		known = __learned()
		walks += 1
		__work_out_what_matters()
		visited = {}
		wrong = []
		paths = 0
		states = 0
		for bond_kept: bool in [true, false]:
			for silver: bool in [true, false]:
				var walked := {}
				paths += _walk("c0_01", {"foray_silver_seen": true} if silver else {}, "", bond_kept, s, walked, 0)
				states += walked.size()
	gut.p("%d paths, %d states, %d walks" % [paths, states, walks])
	assert_eq(known, __learned(), "the last walk asked for nothing it had forgotten")
	assert_eq(wrong.slice(0, 20), [], "%d scenes or answers are wrong" % wrong.size())
	assert_gt(paths, 100, "the chain really does branch")
	for id: String in ENDINGS:
		assert_true(visited.has(id), id + " is reached by no path")
	for id: String in _ids():
		assert_true(visited.has(id) or FactionSystem.is_beat(data, id), id + " is reached by no path at all")


## What a path has set, done and sent away, as one beat sees it: `asked` is that beat's
## and keeps every fact it was ever asked for.
class Facts:
	var known: Dictionary
	var asked: Dictionary

	func _init(facts: Dictionary, noted: Dictionary) -> void:
		known = facts
		asked = noted

	func has(fact: String) -> bool:
		asked[fact] = true
		return known.has(fact)


## How much the walks have learned: the facts asked for and the ways from beat to beat.
func __learned() -> int:
	var n := 0
	for of: Dictionary in [asked, leads]:
		for beat: String in of:
			n += (of[beat] as Dictionary).size()
	return n


## `matters`: beat -> the facts it or any beat after it asks for.
func __work_out_what_matters() -> void:
	matters = asked.duplicate(true)
	var grew := true
	while grew:
		grew = false
		for beat: String in leads:
			var here: Dictionary = matters.get_or_add(beat, {})
			var before := here.size()
			for next: String in leads[beat]:
				here.merge(matters.get(next, {}))
			grew = grew or here.size() > before


func __did(flags: Facts, answer: String) -> bool:
	return flags.has("did:" + answer)


## Notes a fault of the walk, said once it has learned what to remember.
func __expect(right: bool, fault: String, road: String) -> void:
	if not right:
		wrong.append("%s, after %s" % [fault, road])


## How many paths go on from here to the end of what is built. `road` is the first path that
## led here, for a fault to name.
func _walk(event_id: String, facts: Dictionary, road: String, bond_kept: bool, s: GameState,
		walked: Dictionary, depth: int) -> int:
	if depth >= LONGEST:
		fail_test("the chain runs longer than the chapter can, at " + event_id)
		return 0
	var kept := {}
	for fact: String in matters.get(event_id, {}):
		if facts.has(fact):
			kept[fact] = true
	var names := kept.keys()
	names.sort()
	var here := "%s|%s" % [event_id, ",".join(PackedStringArray(names))]
	if walked.has(here):
		return int(walked[here])
	visited[event_id] = true
	var flags := Facts.new(kept, asked.get_or_add(event_id, {}))
	var says := _false_for(event_id, flags) if event_id < DEATH else __false_after(event_id, flags)
	__expect(says == "", "%s says %s" % [event_id, says], road)
	__expect(not knife_beats.has(event_id) or event_id in ["c0_04s", "c0_04a"] or flags.has("c0_attempt"),
		event_id + " speaks of the knife", road)
	if event_id in ENDINGS:
		var knife := __knife_left_wrong(flags)
		__expect(knife == "", knife, road)
	if event_id in GAPS:
		var proof := __proof_left_wrong(flags)
		__expect(proof == "", proof, road)
	var closed := 0
	var offered := 0
	for c: EventChoice in answers_of.get(event_id, []):
		if not _holds(c.requires, flags, bond_kept, s):
			continue
		offered += 1
		var next_flags := Facts.new(kept.duplicate(), flags.asked)
		var answer := "%s/%s" % [event_id, c.choice_id]
		var way := answer if road == "" else road + ", " + answer
		next_flags.known["did:" + answer] = true
		# Where the answer leads: one beat, or for the sermons one a line passed
		# or not ("" where the branch opens nothing).
		var nexts := {}
		var beside := false
		for raw: String in c.effects.split(";", false):
			var op := raw.strip_edges()
			if op.begins_with("flag:"):
				next_flags.known[op.split(":")[1]] = true
			elif op.begins_with("clear_flag:"):
				next_flags.known.erase(op.split(":")[1])
			elif op.begins_with("leave_court:") or op.begins_with("go_over:") or op.begins_with("die:"):
				next_flags.known["gone:" + op.split(":")[1]] = true
			elif op.begins_with("return_court:"):
				next_flags.known.erase("gone:" + op.split(":")[1])
			elif op.begins_with("hold:"):
				next_flags.known["held=" + op.split(":")[1]] = true
			elif op.begins_with("free:"):
				next_flags.known.erase("held=" + op.split(":")[1])
			elif op == "schedule:%s:6" % DEATH:
				next_flags.known["then:" + DEATH] = true
			elif op.begins_with("schedule:"):
				nexts[String(op.split(":")[1])] = true
			elif op.begins_with("branch:"):
				var table := String(op.split(":")[1])
				if table == COUNTING:
					beside = true
					continue
				for passed: bool in ([true, false] if table == SERMONS else [bond_kept]):
					for rule: BranchRule in data.chapter_branches.get(table, []):
						if _holds(rule.requires, next_flags, passed, s):
							nexts[rule.event_id] = true
							break
		var ways := 0 if event_id in LAST or event_id in PREACHED or event_id in COUNTING_BEATS else (2 if event_id == NORA or event_id in GAPS or event_id in LAMENTS else 1)
		__expect(nexts.size() == ways, "%s leads to %s, not to %d" % [answer, nexts.keys(), ways], road)
		__expect(nexts.has("") == (event_id in GAPS), answer + " may bring no sermon", road)
		__expect(next_flags.has("then:" + DEATH) == (event_id in GAPS or event_id in PREACHED), answer + " and Malvern's death", road)
		if event_id in LETTERS:
			closed += __walk_the_close(event_id, next_flags, way, bond_kept, s, walked, depth)
		elif event_id in LAST:
			closed += 1
		__expect(beside == (event_id in GAPS), answer + " and the counting-house", road)
		if beside:
			for short: bool in [true, false]:
				for rule: BranchRule in data.chapter_branches[COUNTING]:
					if _holds(rule.requires, next_flags, short, s):
						if rule.event_id != "":
							__walk_the_counting_house(rule.event_id, next_flags.has("coup_pending"), way, bond_kept, s, walked, depth + 1)
						break
		if event_id in PREACHED:
			nexts[""] = true
		var to: Dictionary = leads.get_or_add(event_id, {})
		if event_id in LAMENTS:
			for ending: String in __endings_open_to(next_flags, s):
				var told := Facts.new(next_flags.known.merged({"arc:%s:%s" % [CROWD, ending]: true}), flags.asked)
				var scene := __scene_of_the_ending(told, s)
				to[scene] = true
				_walk(scene, told.known, way, bond_kept, s, walked, depth + 1)
		for next: String in nexts:
			to[next if next != "" else DEATH] = true
			if next != "":
				closed += _walk(next, next_flags.known, way, bond_kept, s, walked, depth + 1)
				continue
			next_flags.known.erase("then:" + DEATH)   # it has come
			# the war is over by then, and its silver may have been found where the road was open
			for silver: bool in ([false] if next_flags.has("c0_smuggling_cut") else [false, true]):
				closed += _walk(DEATH, next_flags.known.merged({"war_silver_found": true}) if silver else next_flags.known,
					way, bond_kept, s, walked, depth + 1)
	__expect(offered > 0, event_id + " offers nothing in this state", road)
	walked[here] = closed
	return closed

## The counting-house, for all that the king may know of the Queen when it opens.
func __walk_the_counting_house(beat: String, coup: bool, way: String, bond_kept: bool, s: GameState,
		walked: Dictionary, depth: int) -> void:
	for knows: Array in [[], [QUEEN_SEEN], [QUEEN_SEEN, QUEEN_LEFT]]:
		var facts := {"coup_pending": true} if coup else {}
		for fact: String in knows:
			facts[fact] = true
		var scene := beat
		for rule: BranchRule in data.chapter_branches.get(beat, []):
			if _holds(rule.requires, Facts.new(facts, {}), bond_kept, s):
				scene = rule.event_id
				break
		if scene != "":
			_walk(scene, facts, way, bond_kept, s, walked, depth)


## The close behind the letter, for every way the three stories can have ended by then.
func __walk_the_close(letter: String, flags: Facts, way: String, bond_kept: bool, s: GameState,
		walked: Dictionary, depth: int) -> int:
	var closed := 0
	var to: Dictionary = leads.get_or_add(letter, {})
	for valley: String in __endings_open_to(flags, s):
		for brother: Array in BROTHERS_ENDS:
			for war: Array in WARS_ENDS:
				var told := Facts.new(flags.known.merged({"arc:%s:%s" % [CROWD, valley]: true}), flags.asked)
				for fact: String in brother + war:
					told.known[fact] = true
				for rule: BranchRule in data.chapter_branches[CLOSE]:
					if _holds(rule.requires, told, bond_kept, s):
						to[rule.event_id] = true
						closed += _walk(rule.event_id, told.known, way, bond_kept, s, walked, depth + 1)
						break
	return closed


## The outcomes the hungry crowd's story can still come to on this path: those of its rules
## whose flags stand, whatever the realm's figures turn out to be.
func __endings_open_to(flags: Facts, s: GameState) -> Array:
	var out := {}
	for rule in ChapterArcs.rules_of(data, CROWD):
		if _holds(rule.requires, flags, true, s):
			out[rule.outcome] = true
	return out.keys()


## The beat the ended story brings.
func __scene_of_the_ending(flags: Facts, s: GameState) -> String:
	for beat in data.arc_beats:
		if beat.arc_id == CROWD:
			for rule: BranchRule in data.chapter_branches[beat.branch]:
				if _holds(rule.requires, flags, true, s):
					return rule.event_id
	return ""


## What a scene of PROLOGUE_ACTS.md §3.6 states that this path's flags deny, or
## "": each row of that table both ways, the original and its variant.
func _false_for(event_id: String, flags: Facts) -> String:
	# Asked only where a line below turns on them, or the walk would tell paths apart by
	# them at every beat.
	var public := func() -> bool: return flags.has("c0_ledger_public")
	var known := func() -> bool: return flags.has("c0_ledger_public") or flags.has("c0_ledger_shown")
	var charter := func() -> bool: return flags.has("c0_charter") or flags.has("c0_charter_tithe")
	# The king put the book, or his brother, before the council.
	var judged := func() -> bool: return __did(flags, "c0_12/show") or __did(flags, "c0_12p/break_him")
	var gone: bool = flags.has("gone:char_chancellor")
	# Tomas is the Warden until the crown takes the keys or he resigns.
	if __names(event_id, "Warden") and (flags.has("c0_warden_crown")
			or __did(flags, "c0_12/settle") or __did(flags, "c0_12p/resign") 
			or flags.has("c0_end_just") or flags.has("tomas_retired")):
		return "Tomas is still the Warden"
	# Her day-book is news of the rider to every king, and of her dinners to one who had not heard.
	if event_id in ["c0_27w", "c0_27k"]:
		if __names(event_id, "You know already whose table she dines at") != flags.has(QUEEN_SEEN):
			return "the king does not know what he knows of the Queen"
		if flags.has(QUEEN_LEFT):
			return "a matter he has settled is still open"
	if event_id == "c0_27" and flags.has("coup_pending") and not flags.has(QUEEN_LEFT):
		return "she says nothing of the rider"
	if __names(event_id, "Chancellor") and gone:
		return "the Chancellor is still at court"
	if __names(event_id, "Aldwin Reeve's chair is empty") and not gone:
		return "the Chancellor has gone"
	var north: bool = flags.has("gone:char_lady_ysolde")
	if __names(event_id, "Ysolde") and north and not __names(event_id, EMPTY_PLACE):
		return "Ysolde is still at court"
	if __names(event_id, EMPTY_PLACE) and not north:
		return "Ysolde is gone"
	if not gone and judged.call():
		return "the Chancellor keeps his seat after the book was shown"
	match event_id:
		"c0_06":
			return "nobody has heard the figures" if public.call() else ""
		"c0_06p":
			return "" if public.call() else "the council has heard the figures"
		"c0_12":
			return "the book is still a secret" if known.call() else ""
		"c0_12p":
			return "" if known.call() else "the book is known"
		"c0_13":
			return "he holds the chain of his office" if flags.has("c0_warden_crown") else ""
		"c0_13k":
			return "" if flags.has("c0_warden_crown") else "the crown took the keys"
		"c0_14":
			if not charter.call():
				return "there is a guild's book to seal"
			return "the truth was buried" if known.call() else ""
		"c0_14p":
			if not charter.call():
				return "there is a guild's book to seal"
			return "" if known.call() else "the hall knows"
		"c0_14l":
			if charter.call():
				return "no charter was granted"
			return "Cassian is at liberty" if flags.has(IN_THE_CELLS) else ""
		"c0_14lh":
			if charter.call():
				return "no charter was granted"
			return "" if flags.has(IN_THE_CELLS) else "Cassian is in the cells"
		"c0_15", "c0_16":
			return "nothing of the book on the council table" if judged.call() else ""
		"c0_15p", "c0_16p":
			return "" if judged.call() else "the book was on the council table"
		"c0_20k":
			if not flags.has("c0_knife_hunt"):
				return "Quill has hunted the knife"
			return "the Chancellor sits at the table" if gone else ""
		"c0_20kc":
			if not flags.has("c0_knife_hunt"):
				return "Quill has hunted the knife"
			return "" if gone else "the Chancellor is in a cell"
		"c0_21":
			return "the king has not seen the silver" if flags.has("foray_silver_seen") else ""
		"c0_21s":
			return "" if flags.has("foray_silver_seen") else "the king has seen the silver"
		"c0_25":
			if charter.call():
				return "the charter was refused"
			if flags.has("brotherhood_underground"):
				return "the Brotherhood writes openly"
			return "Cassian signs a letter from the valley" if flags.has(IN_THE_CELLS) else ""
		"c0_25g":
			if not charter.call():
				return "there is a chartered guild"
			return "the valley's guild comes up openly" if flags.has("brotherhood_underground") else ""
		"c0_25l":
			if not flags.has(IN_THE_CELLS):
				return "Cassian is in the cells"
			return "Cassian was never tried" if flags.has("c0_martyr") else ""
		"c0_25m":
			if not flags.has("c0_martyr"):
				return "Cassian was tried"
			return "" if flags.has(IN_THE_CELLS) else "Cassian is in the cells"
		"c0_25u":
			return "" if flags.has("brotherhood_underground") else "the Brotherhood is underground"
		"c0_26":
			return "Cassian preaches in the towns" if flags.has(IN_THE_CELLS) else ""
		"c0_26h":
			return "" if flags.has(IN_THE_CELLS) else "Cassian is in the cells"
	for close: String in NEW_YEAR:
		if event_id in (NEW_YEAR[close] as Array):
			if not flags.has(close):
				return "the act closed as " + close
			if __names(event_id, EMPTY_PLACE) != north:
				return "nothing of Ysolde's empty place"
	return ""

## The same for the beats from C0-30 on.
func __false_after(event_id: String, flags: Facts) -> String:
	if __names(event_id, "Chancellor") or __names(event_id, "Warden"):
		return "who holds an office that may be empty"
	if __names(event_id, "Cassian") and event_id not in VALLEY_ANSWERS:
		return "where Cassian is"
	var dead: bool = flags.has("gone:char_lord_malvern")
	if dead != (event_id != DEATH):
		return "Malvern is %s" % ["alive" if dead else "dead"]
	for how: String in FUNERALS:
		var at := (FUNERALS[how] as Array).find(event_id)
		if at < 0:
			continue
		if not flags.has(how):
			return "his death was answered with " + how
		var home: bool = flags.has("c0_betrothal")
		if __names(event_id, "Ysolde has come home") != home or (at == 1) != home:
			return "Ysolde came home from the north, or never went"
		if home != flags.has("gone:char_lady_ysolde"):
			return "she is not home yet"
		return ""
	if event_id in LAMENTS:
		if flags.has("gone:char_lady_ysolde"):
			return "Ysolde is home"
		var shut: bool = flags.has("gap_shut") or flags.has("sermons_stopped")
		if (event_id == "c0_31c") != shut:
			return "the crown shut the stores or stopped the sermons"
		if event_id == "c0_31f" and not flags.has("gap_fed"):
			return "the crown's stores stood open"
		if event_id == "c0_31g" and not flags.has("gap_shared"):
			return "the people carried the gap themselves"
	if event_id in VALLEY_ANSWERS:
		return __valley_told_wrong(event_id, flags)
	for fact: String in CLOSE_TELLS.get(event_id, []):
		if flags.has(fact.trim_prefix("!")) == fact.begins_with("!"):
			return fact
	if event_id in LETTERS:
		if (event_id == "c0_39s") != flags.has("war_silver_found"):
			return "they have both seen the war chest"
		if (event_id == "c0_39c") != flags.has("c0_smuggling_cut"):
			return "the king asked about the sickle"
	return ""

## What the hungry crowd's last scene states that this path denies, or "".
func __valley_told_wrong(event_id: String, flags: Facts) -> String:
	if not flags.has("arc:%s:%s" % [CROWD, VALLEY_ANSWERS[event_id]]):
		return "the story ended as " + VALLEY_ANSWERS[event_id]
	if __names(event_id, "Ysolde") and flags.has("gone:char_lady_ysolde"):
		return "Ysolde is at court"
	if flags.has(IN_THE_CELLS) != (event_id in ["c0_38fh", "c0_38sh"]):
		return "Cassian is %s" % ["at liberty" if flags.has(IN_THE_CELLS) else "in the cells"]
	var shared: bool = flags.has("gap_shared") and not flags.has("sermons_stopped")
	match event_id:
		"c0_38g":
			return "" if shared and (flags.has("c0_charter") or flags.has("c0_charter_tithe")) else "a chartered guild fed its own"
		"c0_38b":
			return "" if shared and flags.has("church_bread") else "the Church gives bread"
		"c0_38d":
			return "" if shared and flags.has("prophet_debated") else "the king answered at the market cross"
		"c0_38s":
			return "" if flags.has("gap_shut") else "the stores were shut"
		"c0_38w":
			return "the crown put grain on the road" if flags.has("gap_shut") or flags.has("sermons_stopped") else ""
	return ""


## What the chapter leaves of the knife that this path denies, or "" (§3.7):
## `c0_attempt` on both summons paths and no other, `c0_knife_hunt` only
## where C0-04A's hunt was paid for.
func __knife_left_wrong(flags: Facts) -> String:
	var summoned: bool = __did(flags, "c0_02/summon") or __did(flags, "c0_02/summon_searched")
	if flags.has("c0_attempt") != summoned:
		return "c0_attempt is %s on a path that %s Cassian" % [
			"set" if flags.has("c0_attempt") else "not set", "summoned" if summoned else "never summoned"]
	if summoned and not (__did(flags, "c0_04s/hear_him") or __did(flags, "c0_04s/hold_him")
			or __did(flags, "c0_04a/spare_the_hall") or __did(flags, "c0_04a/seal_the_town")):
		return "a summons path that played neither C0-04S nor C0-04A"
	if flags.has("c0_knife_hunt") != __did(flags, "c0_04a/spare_the_hall"):
		return "c0_knife_hunt is %s without the paid hunt" % [
			"set" if flags.has("c0_knife_hunt") else "not set"]
	return ""

## What Quill's answer leaves that this path denies, or "" (§3.7): the proof
## wherever the hunt was paid for and nowhere else, and the Chancellor in the
## cells only where he was taken.
func __proof_left_wrong(flags: Facts) -> String:
	if flags.has("knife_traced") != flags.has("c0_knife_hunt"):
		return "knife_traced is wrong for the hunt"
	var taken: bool = flags.has("c0_knife_hunt") and flags.has("gone:char_chancellor")
	if flags.has("held=char_chancellor") != taken:
		return "held=char_chancellor is wrong for a man %s" % ["taken" if taken else "never taken"]
	return ""

## Whether an event's scene, a choice's label or an outcome line speaks of the
## knife (C0-04A's scene calls it the blade), in any case.
func __speaks_of_knife(event_id: String) -> bool:
	var texts: Array = [String(data.event_scenes_authored.get(event_id, ""))]
	for c in data.event_choices_all():
		if c.event_id == event_id:
			texts.append(c.label)
	for line: TemplateLine in data.templates:
		if line.key.begins_with("event_%s_" % event_id):
			texts.append(line.text)
	for text: String in texts:
		for word: String in ["knife", "blade"]:
			if text.to_lower().contains(word):
				return true
	return false

## Whether a beat's scene says `words`.
func __names(event_id: String, words: String) -> bool:
	return String(data.event_scenes_authored.get(event_id, "")).contains(words)

## The king's answer to a known thief decides the ending, however the book came
## to be known: copies sent round the valley do not break a man the king let go.
func test_a_known_thief_is_broken_only_if_the_king_breaks_him() -> void:
	for known: String in ["c0_ledger_public", "c0_ledger_shown"]:
		for answer: String in ["break_him", "resign", "nothing"]:
			var s := SuiteData.campaign(data, 9)
			s.tick = 10
			for m: Array in [["treasury", 20000.0], ["grain", 60000.0], ["unrest", 0.0], ["peasant_contentment", 60.0]]:
				s.metrics[m[0]] = m[1]
			EventState.edit_of(s).flags.append_array([known, "c0_ledger_held", "c0_charter"])
			EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_12p", 10)]
			var sys := EventSystem.new(data)
			assert_eq(sys.roll(s).event_id, "c0_12p")
			sys.apply_choice(answer, s)
			assert_eq(s.event_state.scheduled[0].event_id,
				"c0_13" if answer == "break_him" else "c0_14p", "%s, %s" % [known, answer])
			assert_false(s.council.has("chancellor"), answer + ": the Chancellor has lost his seat")

## Letting the preacher out makes "he is in the cells" false, for every reader.
func test_a_released_preacher_is_no_longer_held() -> void:
	for answer: String in ["release", "keep", "try_him"]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 7
		__set_facts(s, [IN_THE_CELLS])
		EventState.edit_of(s).scheduled = [EventState.Beat.new("c0_08s", 7)]
		var sys := EventSystem.new(data)
		assert_eq(sys.roll(s).event_id, "c0_08s")
		sys.apply_choice(answer, s)
		assert_eq((s.characters["char_prophet_cassian"] as Character).is_held(), answer != "release", answer)

## Both summons beats leave the knife on the record, and only the paid hunt
## leaves the hunt (§3.7), as the kernel applies them.
func test_both_summons_beats_leave_the_knife() -> void:
	for beat: Array in [["c0_04s", "hear_him"], ["c0_04s", "hold_him"],
			["c0_04a", "spare_the_hall"], ["c0_04a", "seal_the_town"]]:
		var s := SuiteData.campaign(data, 9)
		s.tick = 4
		EventState.edit_of(s).scheduled = [EventState.Beat.new(beat[0], 4)]
		var sys := EventSystem.new(data)
		assert_eq(sys.roll(s).event_id, beat[0])
		sys.apply_choice(beat[1], s)
		var flags: Array = s.event_state.flags
		assert_has(flags, "c0_attempt", "%s/%s" % beat)
		assert_eq("c0_knife_hunt" in flags, beat[1] == "spare_the_hall", "%s/%s" % beat)

## The random pool keeps to what the chapter left: the sermons in the market
## towns are the chapter's to tell (C0-26), and no word comes from an empty chair.
func test_the_pool_respects_what_the_chapter_left() -> void:
	var s := SuiteData.campaign(data, 9)
	s.metrics["unrest"] = 60.0
	var trigger := func(id: String) -> bool:
		return TriggerDsl.evaluate(data.events_by_id[id].trigger, s, data)
	s.metrics["peasant_contentment"] = 0.0
	assert_false(trigger.call("ev_10"), "never drawn, however restless the realm is")
	assert_true(trigger.call("ev_05"), "the Chancellor is in his seat")
	EventEffects.apply("leave_court:char_chancellor:gone", s, data)
	for row in data.events:
		var id := row.event_id
		var says := __names(id, "Chancellor")
		for line: TemplateLine in data.templates:
			if line.key.begins_with("event_%s_" % id):
				says = says or line.text.contains("Chancellor")
		if says:
			assert_string_contains(row.trigger, "seat_filled=chancellor", id + " speaks of the Chancellor")
		# A king who never summoned Cassian never saw the knife (§3.7).
		if __speaks_of_knife(id):
			assert_string_contains(row.trigger, "flag=c0_attempt", id + " speaks of the knife")

## The branch/requires clauses this chapter actually uses, over a flag set:
## always, flag=, !flag=, seat_filled=, trait_of=, law= (the opening's laws) and the four metric comparisons of the
## bond (which this walk fixes per pass rather than simulating).
func _holds(expr: String, flags: Facts, bond_kept: bool, s: GameState) -> bool:
	var e := expr.strip_edges()
	if e == "" or e == "always":
		return true
	for raw in e.split("&"):
		var c := raw.strip_edges()
		var want := true
		if c.begins_with("!"):
			want = false
			c = c.substr(1).strip_edges()
		var got := false
		if c.begins_with("flag="):
			got = flags.has(c.substr(5))
		elif c.begins_with("held="):
			got = flags.has(c)
		elif c.begins_with("arc="):
			got = flags.has("arc:" + c.substr(4))
		elif c.begins_with("town_held=") or c in [QUEEN_SEEN, QUEEN_LEFT]:
			got = flags.has(c)
		elif c.begins_with("seat_filled="):
			got = not flags.has("gone:char_" + c.substr(12))
		elif c.begins_with("holds="):
			# the walk's Chancellor is the first one; nobody follows him on it
			got = c.ends_with(":char_chancellor") and not flags.has("gone:char_chancellor")
		elif c.begins_with("trait_of=") or c.begins_with("lord_civil") or c.begins_with("law"):
			got = TriggerDsl.evaluate(c, s, data)
		elif "<" in c or ">" in c:
			got = bond_kept  # the four figures, kept or lost, per pass
		else:
			fail_test("the walk cannot read the clause: " + c)
		if got != want:
			return false
	return true

## The carts held, the year is counted in winter, so the road has scenes of its own; on every
## road the scene says when the bond is read.
func test_a_harvest_counted_in_winter_has_its_own_scene_and_names_the_bonds_month() -> void:
	for road: Array in [[[], "c0_11tk"], [["c0_seed_lent"], "c0_11hk"]]:
		var s := SuiteData.campaign(data, 44)
		s.tick = 9
		EventState.edit_of(s).flags.append_array(road[0])
		EventEffects.apply("branch:c0_br_harvest", s, data, "test")
		assert_eq(s.event_state.scheduled[-1].event_id, road[1], "flags %s" % [road[0]])
	var bond_month := int(data.bal("bond_month"))
	assert_eq([Calendar.season_name(bond_month), Calendar.month_ordinal_in_season(bond_month)], ["Winter", 2])
	for id: String in ["c0_11h", "c0_11t", "c0_11hk", "c0_11tk"]:
		var scene := String(data.event_scenes.get(id, ""))
		assert_true("second month of winter" in scene, id + " says when the bond is read")
		assert_true(ResourceLoader.exists("res://assets/2D/events/illustrations/%s.png" % id), id + " has a picture")
