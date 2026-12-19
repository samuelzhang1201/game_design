# House Service and Pay Implementation Plan (economy stage 2)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A house's regiments are its own until the king summons them; summoned men serve forty free days, then the crown pays, and a crown that cannot pay loses morale, men and finally the houses' regiments.

**Architecture:** Two new kernel classes. `HouseLevies` owns whose a regiment is, its service, its free days and what a house's men do at home. `HouseSummons` owns the summons, its answer and the counter-offer. `ArmyPay` replaces the wage half of `MilitaryQuality.settle_month`: pay is counted by days and by payer, and the crown's arrears drive §8 steps 2 to 4. Every order to a regiment already passes `ActionSystem.validate`; the owner check goes there once.

**Tech Stack:** Godot 4.7, typed GDScript, GUT, CSV tables, gettext `.po`.

**Spec:** `docs/design/ECONOMY_SYSTEM.md` §5, §8 steps 1–4, §9 (the men on the house page), §10, §11 stage 2, §12.

**Branch:** `samuel/house-service`, from `origin/main` once PR #695 has merged. Issue #691.

## Decisions this plan adds to the spec

Task 1 writes each into the spec. They are the points to check in review.

1. **A house pays its men after its household.** §4.1 lists pay before the household. Pay is counted by the day and known only at the month's end, while `RealmEconomy.purses` is the month's split read by the page and by `TownStores`. So `HouseContract.settle_month` runs as today, and `ArmyPay.settle_month` then takes each house's pay from its purse, never below 0. A house whose purse cannot pay its men owes nothing: the purse stops at 0.
2. **Headcount at the month's end, days by kind.** Each regiment counts its days at home and in the field and who paid them. The month's pay is its men at the month's end × the rate × those days ÷ 30, floored once per payer.
3. **The reply needs no ride back.** The house answers the day the summons arrives, and its letter is filed that day. A counter-offer is answered at once.
4. **At home, a house's men eat its own stock first, free.** When its towns have none, they draw as every regiment does today.
5. **The half answer takes whole regiments in `ArmySystem.ordered` order**, the first half rounded up, then trims from the end while the purse cannot keep them for the free days.
6. **Militia, fleets, the royal household and the royal train are the king's.** So is every regiment raised in a crown province and every regiment the crown recruited.
7. **The house regiments' answer to an enemy** reads `BattleRounds.side_power` / `odds_permille`, as `EnemyAi.engages` does, against `house_engage_odds_permille`.

## Global Constraints

- `CLAUDE.md` binds: layers, only the kernel writes state, `__name` private, no campaign state in a `static var`, no `KNOWN` entries added to any guard, no private wheels.
- Whole gold. Each payment is floored once; the remainder stays with the payer; no purse or treasury below zero. What the crown cannot pay is **owed**, per regiment.
- The kernel returns `Msg` codes. Every new key gets a line in `locale/en.po` **and** `locale/zh.po`. Data cells in mirrored tables are mirrored with `python3 tools/data_words.py`. Prose names no kingdom.
- Design values are rows in `data/realm/balance.csv` unless named otherwise, exactly:
  `house_free_days` 40, `army_pay_home_permille` 200, `house_memory_kept_late` -3, `house_memory_unpaid` -8, `house_memory_sent_early` 5, `summons_enemy_realm` 20, `summons_enemy_house` 20, `summons_owed` -20, `summons_cooldown_days` 90, `summons_shield_permille` 1500, `summons_counter_days` 30, `summons_counter_gold_max` 20, `summons_counter_manor_max` 30, `house_engage_odds_permille` 600, `army_morale_unpaid_mark` -15, `army_unpaid_desert_months` 2, `army_unpaid_leave_months` 3, `steward_treasury_warn_months` 3, `house_sell_keep_regard` 50, `house_sell_keep_dues_months` 12, `recruit_house_min_regard` 0.
- `data/army/noble_quality.csv` `wage_per_1000_per_month` becomes the **field** rate: commoner 125, noble 625 (five times, as today).
- `data/realm/summons_answers.csv` (indexed in `data/tables.csv`), columns `min_score,answer,delay_days,men_permille`, rows in this order: `20,all,0,1000` / `0,all_late,15,1000` / `-25,half,0,500` / `-60,money,0,0` / `-100,refuse,0,0`. The first row whose `min_score` the score reaches is the answer.
- New orders, each with a row in `order_costs.csv`, `action_signatures.csv` and `policy_actions_court_additions.csv`, and a line in `KERNEL_INTERFACE.md`'s action list: `HOUSE_SUMMON` (params `house`, optional `regiments`; the ordinary courier's fee), `HOUSE_COUNTER` (params `house`, `offer` = `gold`|`manor`|`forgive`, `gold` or `manor`), `HOUSE_SEND_HOME` (params `house`, optional `regiments`). No adviser suggests them in this stage.
- House service, pay owed and memory get **no** row in `data/realm/world_schema.csv`.
- The word "owner" never means a person; in code a regiment's house is `house`. Comments state the rule now.
- Test command: `./run_tests.sh --test <file>`. Category runs: `./run_tests.sh --category <name>`. A fresh worktree first needs `/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --import` once.
- Commits end `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **The opening:** 82% of the men are the houses'. Every chapter-0 beat that asks the player to move a regiment must name one of the king's, and the foray of day 105 must be beatable by the king's own regiments alone. (Task 10)
2. **A save from before this change** loads: every regiment gets its house, those away from their house's provinces or under a march order count as summoned that day, with full free days. (Task 2)
3. **A house regiment in a battle or a besieged town** keeps fighting; nothing (send home, arrears, a province changing hands) pulls it out mid-fight. (Tasks 6, 8)
4. **A province changes hands at the month's end while its regiment serves:** the regiment's house changes only between houses of the realm, and its service and free days stay. (Task 2)
5. **Two summonses in flight or a summons arriving after the house lost all its land:** the second is refused at the order; one arriving at a landless house is answered "refuse" with the score shown. (Task 5)

## Files

- Create `scripts/kernel/house_levies.gd` (whose a regiment is, service, free days, at home), `scripts/kernel/house_summons.gd` (summons, answer, counter), `scripts/kernel/army_pay.gd` (pay by days and payer, arrears), `data/realm/summons_answers.csv`.
- Modify `scripts/kernel/military_quality.gd` (drop the wage settlement), `army_system.gd` (calls; the unpaid morale mark), `desertion.gd` (fourth cause), `action_system.gd`, `action_validators.gd`, `courier_system.gd`, `supply_lines.gd`, `tick_engine.gd`, `kernel.gd`, `recruitment_system.gd`, `concern_scanner.gd`, `missive_writer.gd`, `missive_log.gd`, `map_cards.gd`, `house_contract.gd` (`foe_provinces` made public), `data_repository.gd` (the new table).
- Modify `scripts/ui/map/map_detail_panel.gd`, `scripts/ui/missive_screen.gd` (letter buttons).
- Data: `data/realm/balance.csv`, `data/army/noble_quality.csv`, `data/tables.csv`, `order_costs.csv`, `action_signatures.csv`, `policy_actions_court_additions.csv`, `data/council/templates.csv`, `locale/en.po`, `locale/zh.po`.
- Tests: `tests/kernel/test_house_levies.gd`, `test_house_summons.gd`, `test_army_pay.gd`; `tests/simulation/test_house_service_run.gd`; touched suites as each task names.
- Docs: `ECONOMY_SYSTEM.md`, `GAME_RULES.md`, `MANOR_SYSTEM.md`, `DATA_ARCHITECTURE.md`, `KERNEL_INTERFACE.md`, `CHAPTER_0.md`, `how_to_play.md`.

---

### Task 1: The spec's decisions and the data

**Files:** `docs/design/ECONOMY_SYSTEM.md`, `data/realm/balance.csv`, `data/army/noble_quality.csv`, `data/realm/summons_answers.csv`, `data/tables.csv`, `scripts/kernel/data_repository.gd`; test `tests/kernel/test_data_repository.gd` (or the suite that checks table loading).

**Produces:** `repo.summons_answers: Array` of `{min_score:int, answer:String, delay_days:int, men_permille:int}` in file order; every balance key of the Global Constraints readable by `repo.bal`.

- [ ] Write a failing test: `repo.summons_answers.size() == 5`, the first row is `{20, "all", 0, 1000}`, the last `{-100, "refuse", 0, 0}`; `repo.bal("house_free_days") == 40`; `repo.noble_quality["commoner"]["wage_per_1000_per_month"] == 125`.
- [ ] Run it: FAIL.
- [ ] Add the rows, the CSV and its index line; load it the way `data_repository.gd` loads the other `data/realm` tables. Write the seven decisions above into the spec (§4.1 for 1, §5.3 for 3 and 5, §5.2 for 4 and 7, §5.1 for 6, §5.5 for 2).
- [ ] Run it: PASS. `python3 tools/check_doc_links.py` exits 0.
- [ ] Commit "Stage 2's numbers and the decisions it adds to the spec".

### Task 2: Whose regiment it is

**Files:** create `scripts/kernel/house_levies.gd`; modify `kernel.gd` (load), `tick_engine.gd` (month), `recruitment_system.gd`, `campaign_factory.gd`; test `tests/kernel/test_house_levies.gd`.

**Consumes:** `MapManors.controller_of`, `MapManors.crown`, `HouseContract.houses`, `Units.row` fields `province_code`, `is_royal`, `parent_code`, `is_naval`; `state.regiments[code]["militia_town"]`.

**Produces:**
- `state.regiments[code]` gains `house: String` (a family; the crown's is `MapManors.crown(state)`), `free_days: int`, and while summoned `service: {from_day: int}`; `going_home: bool` only while marching home.
- `HouseLevies.house_of(repo, state, code) -> String`
- `HouseLevies.is_kings(repo, state, code) -> bool` — the crown's house, or serving with `today >= service.from_day` and not going home.
- `HouseLevies.regiments_of(repo, state, family) -> Array` — its living, uncaptured land regiments, in `ArmySystem.ordered` order.
- `HouseLevies.ensure(repo, state) -> void` — gives a house to every regiment without one; a regiment away from its house's provinces or with a march order starts serving today with `house_free_days`.
- `HouseLevies.settle_owners(repo, state) -> void` — at the month's end each house regiment's house becomes its raising province's controller, only when that controller is a house of the realm or the crown.

- [ ] Write failing tests: the royal household, the royal train, a fleet, a militia unit and a regiment raised in a crown province are the crown's; a regiment raised in Harrow's province is Harrow's and `is_kings` is false; after `MapManors.set_owner` gives the crown control of that province and `settle_owners`, it is the crown's; when the enemy controls it, it stays Harrow's; a regiment the crown recruited in Harrow's province is the crown's; `ensure` on a state stripped of `house` keys restores them and marks a marching house regiment serving with 40 free days; `GameState.to_dict`/`from_dict` round-trips the new fields bit-exact.
- [ ] Run: FAIL.
- [ ] Implement. Call `ensure` where `kernel.gd` calls `HouseContract.ensure` on load and from `campaign_factory.gd`; `settle_owners` in `TickEngine._settle_month` before `ArmySystem.settle_month`. `RecruitmentSystem._complete` sets the new regiment's house to the crown, and a recruited regiment never changes house (mark it `crown_raised: true`).
- [ ] Run: PASS; `./run_tests.sh --category kernel-military` green.
- [ ] Commit "A regiment belongs to the house that controls the province it was raised from".

### Task 3: The king orders only his own

**Files:** `action_system.gd`, `action_validators.gd`, `army_groups.gd`; locale; test `tests/kernel/test_house_levies.gd`, plus the suites of every touched validator.

**Consumes:** `HouseLevies.is_kings`, `house_of`.

- [ ] Write failing tests: `ARMY_MARCH`, `ARMY_GARRISON`, `ARMY_SEAT`, `ARMY_STANCE`, `ARMY_TASK`, `BATTLE_ORDER`, `BATTLE_TASK`, `BATTLE_FORMATION`, `SUPPLY_POINT_SET` and `validate_place` on a house regiment at home return `order.refused.house_regiment` with params `{regiment, house}`; on a summoned one arrived they pass; on one summoned late, before `from_day`, they return `order.refused.house_regiment_late` `{regiment, house, day}`; `ArmyGroups.eligible` is false for a house regiment at home; a regiment going home returns `order.refused.going_home`.
- [ ] Run: FAIL.
- [ ] Implement the check once at the top of `ActionSystem.validate` and of `validate_place`, beside the `regiment_surrendered` refusal, for every request carrying `regiment` or `unit_codes`; `ArmyGroups.eligible` asks `is_kings`.
- [ ] Run: PASS; kernel-military and kernel-core categories green.
- [ ] Commit "The king gives orders only to his own regiments and to the summoned".

### Task 4: Pay by the day and by who pays

**Files:** create `scripts/kernel/army_pay.gd`; modify `military_quality.gd`, `army_system.gd`, `tick_engine.gd`, `house_contract.gd` (none of its formulas); test `tests/kernel/test_army_pay.gd`, `tests/kernel/test_military_quality.gd`.

**Consumes:** `HouseLevies.house_of`, `is_kings`, `MilitaryQuality.profile(...)["wage_milli"]` (now the field rate), `HouseContract.pay_out`.

**Produces:**
- `state.regiments[code]["pay_days"]: {crown_home, crown_field, house_home, house_field}` counted daily, cleared at the month's end; `owed: int` gold and `owed_months: int`.
- `ArmyPay.step_day(repo, state) -> void` — one day for each living land regiment: the crown pays its own (home in crown provinces, field elsewhere) and a house regiment serving with `free_days == 0`; the house pays a regiment at home (home inside its provinces, field outside) and one serving with free days left (field).
- `ArmyPay.settle_month(repo, state) -> Dictionary` — `{crown, houses: {family: gold}, owed}`; the crown pays its own men first, then the houses' men past their free days, in `ArmySystem.ordered` order within each, never below zero; what it cannot pay adds to `owed` and `owed_months += 1`; a regiment paid in full, arrears included, sets `owed_months = 0`. Treasury lines through `WorldLedger.apply` with reason `world.reason.military_wages`, idempotent by the `military_wages:<tick>` event as today.
- `ArmyPay.month_bill(repo, state) -> int` — what this month costs the crown at today's state, for the Steward (Task 9).

- [ ] Write failing tests: 1,000 commoners of the crown at home for 30 days cost 25 gold, in the field 125; 15 days in the field cost 62; a Harrow regiment at home for 30 days takes 25 from Harrow's purse and nothing from the treasury; summoned with 40 free days, the first 30 days are Harrow's at 125, and after the free days the crown pays; a treasury of 100 against a bill of 300 pays the crown's own first, leaves 0 and records the rest owed with `owed_months == 1`; a second unpaid month makes 2; a month paid in full makes 0; a house purse of 10 against 25 pays 10 and is 0; repeating `settle_month` in one tick changes nothing.
- [ ] Run: FAIL.
- [ ] Implement. `MilitaryQuality.settle_month` goes; `ArmySystem.settle_month` calls `ArmyPay.settle_month` in its place. `ArmyPay.step_day` runs in `DAILY_ECONOMY` beside `HouseContract.step_day`. Update the `military_bootstrap.gd` receipt check if its `military_wages` shape changes.
- [ ] Run: PASS; kernel-economy, kernel-military green.
- [ ] Commit "Soldiers are paid by the day, by the house or the crown that keeps them".

### Task 5: The summons and its answer

**Files:** create `scripts/kernel/house_summons.gd`; modify `action_system.gd` (validate, execute), `courier_system.gd` (routing), `missive_writer.gd`, `house_contract.gd` (rename `__foe_provinces` to public `foe_provinces`); data rows; locale; test `tests/kernel/test_house_summons.gd`.

**Consumes:** `HouseContract.regard`, `foe_provinces`, `provinces_of`, `pay_out`, `pay_in`; `HouseLevies.regiments_of`; `ArmyPay` field rate; `repo.summons_answers`; `CourierSystem.dispatch_to` and `fee_gold`.

**Produces:**
- `state.houses[family]` gains `summons: {sent_day, regiments: Array, answer: String, answered_day, countered: bool}` (absent until the first summons).
- `HouseSummons.score(repo, state, family) -> Dictionary` — `{total:int, parts: Array of {key: String, value: int}}`, keys `regard`, `enemy_realm`, `enemy_house`, `owed`.
- `HouseSummons.answer(repo, state, family, wanted: Array) -> Dictionary` — `{answer, delay_days, sent: Array, shield_gold: int, score, next_gap: int}`; pure.
- `HouseSummons.arrive(repo, state, family) -> void` — applies the answer: the sent regiments start serving (`from_day` = today + delay); shield money moves purse → treasury; files the letter.
- `MissiveWriter.summons_answer(repo, state, family, result) -> Dictionary` — kind `summons`, column `truth`, an exact fact per score part, a words fact for the answer, an exact `gap@<family>` fact for the points to the next band.

- [ ] Write failing tests on `answer`, from a fixture with Harrow's regard set: regard 25 → `all`, delay 0; regard 5 → `all_late`, delay 15; regard 5 with an enemy in the realm → 25 → `all`; regard −10 with four regiments → `half`, the first two in `ordered` order, shield money for the men of the other two at 1.5 × field pay for 40 days, capped by the purse; regard −40 → `money` for all; regard −70 → `refuse`, no gold; a purse that keeps only one regiment for 40 days sends one; a purse of 0 with answer `all` still sends one; `wanted` excludes a regiment on a town's seat by default; `next_gap` for regard 5 is 15. Order tests: `HOUSE_SUMMON` with a crown courier rides, and on arrival `arrive` runs; a second within 90 days is refused `order.refused.summons_too_soon` unless `foe_provinces` is not empty; a summons to an unknown house is `order.refused.no_such_house`; a landless house's answer is `refuse`.
- [ ] Run: FAIL.
- [ ] Implement. The courier: an ordinary courier whose first order is `{action_code: "HOUSE_SUMMON", house}`, aimed at the town of the house's first province (as `MissiveWriter.dues_withheld` centres its subject); `CourierSystem.deliver` routes that code to `HouseSummons.arrive`. Use `dispatch_to` with an empty regiment code, as a spy courier does; if `reaim`/`joinable` cannot take an empty code, extend them there, not beside them.
- [ ] Run: PASS; kernel-core, kernel-military green.
- [ ] Commit "The king may summon a house; it answers by its regard and the danger".

### Task 6: Service, the counter-offer and sending home

**Files:** `house_levies.gd`, `house_summons.gd`, `action_system.gd`, `tick_engine.gd`; data rows; locale; tests `test_house_levies.gd`, `test_house_summons.gd`.

**Consumes:** Task 5's summons record, `HouseContract.forgive`, `HouseContract.remember`, `MapManors.set_owner`, the march effect `CourierSystem.deliver_one` applies for `ARMY_MARCH`.

**Produces:**
- `HouseLevies.step_day(repo, state) -> void` — a serving regiment that has arrived spends a free day; on the first day of spring every regiment at home gets `house_free_days`, and one serving gets them when it is home again; a regiment going home that reaches its home town stops serving.
- `HouseLevies.send_home(repo, state, family, codes: Array, early_ok: bool) -> Array` — marches them to their row's `camp_town`, sets `going_home`; returns those sent. With `early_ok`, +`house_memory_sent_early` once if any had free days left.
- `HouseLevies.settle_month(repo, state) -> void` — `house_memory_kept_late` once for each house with a serving regiment at 0 free days; `house_memory_unpaid` once for each house with a regiment `owed_months > 0`.
- `HouseSummons.counter_preview(repo, state, family, offer: Dictionary) -> Dictionary` — the new `answer(...)` with the offer's memory added; `HouseSummons.counter(repo, state, family, offer)` applies it once.

- [ ] Write failing tests: 40 arrived days leave `free_days == 0`; a late regiment's days before `from_day` do not count; the march home does not count; spring gives 40 to one at home and none to one serving until it is home; sending home on day 10 gives +5 once; a regiment in a battle or a besieged town is refused `order.refused.regiment_engaged` and not sent; kept at 0 free days for a month gives −3; owed for a month gives −8; a counter of gold worth 10% of the house's yearly tax adds 10 memory and the new answer is shown before paying; gold is capped at 20, a manor at 30, forgive adds what `HouseContract.forgive` gives; a second counter, a counter to an `all` answer, or one past `summons_counter_days` is refused `order.refused.counter_not_open`.
- [ ] Run: FAIL.
- [ ] Implement `HOUSE_COUNTER` and `HOUSE_SEND_HOME` (validate and execute); `HouseLevies.step_day` in `DAILY_ECONOMY`, `HouseLevies.settle_month` at the month's end after `ArmyPay.settle_month`.
- [ ] Run: PASS; kernel-core, kernel-military green.
- [ ] Commit "Summoned men serve forty free days and may be sent home; a short answer may be bargained once".

### Task 7: A house's men at home

**Files:** `house_levies.gd`, `supply_lines.gd`, `tick_engine.gd`; test `test_house_levies.gd`, `tests/kernel/test_supply_lines.gd`.

**Consumes:** `BattleRounds.side_power`, `BattleRounds.odds_permille`, the visible-foe set the player sees (`Sighting`), the march effect of Task 6.

**Produces:** `HouseLevies.defend_day(repo, state) -> void`, in `AI_AND_SCOUT` after the enemy thinks: for each house, its regiments at home, not seated and not in battle, march on the nearest foe the realm can see inside the house's provinces when their `odds_permille` against it reaches `house_engage_odds_permille`; with no such foe, one away from its home town marches back.

- [ ] Write failing tests: a seen foe in Harrow's province, weaker than Harrow's two free regiments, draws them toward it; a stronger one does not; a foe in the crown's province does not; an unseen foe does not; a seated regiment stays; after the foe leaves they march home. Supply: a Harrow regiment at home draws Harrow's town stock first, and the treasury pays nothing; with that stock empty it draws as today; a summoned Harrow regiment draws as today.
- [ ] Run: FAIL.
- [ ] Implement; the change to feeding is inside `SupplyLines._refill_in_town`.
- [ ] Run: PASS; kernel-military, simulation categories green.
- [ ] Commit "A house's men defend its land by themselves and eat its stock".

### Task 8: When the pay runs out (§8 steps 1–4)

**Files:** `army_system.gd` (morale mark), `desertion.gd`, `army_pay.gd`, `concern_scanner.gd`, `missive_writer.gd`, `data/council/templates.csv`; locale; tests `test_army_pay.gd`, `tests/kernel/test_desertion.gd`, `tests/kernel/test_concern_scanner.gd`.

- [ ] Write failing tests: step 1, a treasury that `ArmyPay.month_bill` and the month's income empty within 3 months raises a `steward` concern `treasury_months` with the month it runs dry; step 2, `owed_months == 1` lowers the month's morale mark by 15 and files the marshal's letter `pay_missed`, naming the day the houses go home; step 3, `owed_months >= 2` is a fourth desertion condition; step 4, at `owed_months >= 3` every owed house regiment is sent home (no +5) and its house files `left_unpaid`; a regiment in battle leaves when the battle ends; none of these ends the campaign.
- [ ] Run: FAIL.
- [ ] Implement. The concern is a scan path beside `ConcernScanner.RULES` that reads `ArmyPay.month_bill`, worded by a `concern_treasury_months` template row (mirrored).
- [ ] Run: PASS; kernel-core, kernel-military green.
- [ ] Commit "Unpaid men lose heart, desert, and the houses take theirs home".

### Task 9: Land and recruits under the contract (§5.1)

**Files:** `action_validators.gd` (`MANOR_BUY`), `recruitment_system.gd` (`quote`); locale; tests `tests/kernel/test_manor_purchase.gd` (or the suite of `MANOR_BUY`), `tests/kernel/test_recruitment_system.gd`.

- [ ] Write failing tests: buying the manor that would take Harrow's control of its province is refused `order.refused.house_keeps_province` at regard 49, allowed at 50, and allowed when its unpaid dues pass 12 months of its dues; a manor that leaves control unchanged is bought as today; recruiting in Harrow's province is refused `order.refused.recruit_house_regard` at regard −1 and allowed at 0; recruiting in a crown province is as today.
- [ ] Run: FAIL. Implement. Run: PASS.
- [ ] Commit "A house will not sell the land its soldiers stand on".

### Task 10: The page, the letters' buttons, the prologue

**Files:** `map_cards.gd` (`house_card`, the regiment card), `missive_log.gd` (an `actions` field), `missive_writer.gd` (`raid_rumour`, `summons_answer`), `scripts/ui/map/map_detail_panel.gd`, `scripts/ui/missive_screen.gd`; locale; tests `tests/kernel/test_house_page.gd`, `tests/ui/test_missive_screen.gd`, `tests/simulation/test_raid.gd`.

**Produces:** a letter may carry `actions: Array` of `{action_code, params, label: Msg}`; the screen draws each as a button that issues the order through the session the way `map_detail_panel._give_order` does, disabled with the refusal as its tooltip.

- [ ] Write failing tests: the house page lists `men` (count and regiments), `serving`, `free_days` and the actions `HOUSE_SUMMON` and `HOUSE_SEND_HOME`, each with its validation error; a house regiment's card says whose it is and carries `HOUSE_SUMMON` for its house; the summons letter carries one `HOUSE_COUNTER` per offer while the counter is open; the raid rumour carries `HOUSE_SUMMON` for the house of the threatened march; a letter's button issues its order through real input (`tests/ui`), and a refused one is disabled.
- [ ] Run: FAIL. Implement. Run: PASS; ui category green.
- [ ] Measure the prologue on beria, seed 44: a run where the player summons no one and meets the foray with the king's own regiments wins it (add it to `tests/simulation/test_raid.gd`); check every chapter-0 beat that names a regiment names one of the king's.
- [ ] Commit "The house page and the letters offer the summons".

### Task 11: The 36 months and the documents

**Files:** `tests/simulation/test_house_service_run.gd`; `ECONOMY_SYSTEM.md` (status: stage 2 built), `GAME_RULES.md`, `MANOR_SYSTEM.md`, `DATA_ARCHITECTURE.md` (the new fields of `state.regiments` and `state.houses`), `KERNEL_INTERFACE.md`, `CHAPTER_0.md` §6, `how_to_play.md`.

- [ ] Write the run test (beria, seed 44): a king who does nothing sees no arrears and no desertion for pay in Year 1, and every house purse stays above 0; a king who summons every house in month 4 and never sends them home reaches `owed_months >= 1` within nine months and the houses' regiments leave soon after; with every house's memory set so its regard is 20 or more, a summons of all puts at least 80% of the realm's men in the king's hands; at −30, only his own; two runs of one save give the same state.
- [ ] Run it; tune only rows marked *(tune)* in the spec if a line fails, and write the new value into the spec.
- [ ] Measure the treasury at month 12 with no order and set the bond's gold line in `CHAPTER_0.md` §6 again if it moved by more than 500.
- [ ] Update the documents. `parse_all.gd`, `check_doc_links.py`, `check_attribution_wording.py`, `data_words.py --check` all exit 0; `tools/state_golden.gd -- --days 20` hashes differ from main only in the new fields.
- [ ] Commit "Stage 2's run, the bond's gold line and the documents".
