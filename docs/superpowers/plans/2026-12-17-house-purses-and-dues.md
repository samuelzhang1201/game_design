# House Purses and Dues Implementation Plan (economy stage 1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every house of the player's realm has its own purse, owes the crown dues, withholds them when its regard is low, and can be read and answered on a house page.

**Architecture:** One new kernel class, `HouseContract`, owns the per-house record (`GameState.houses`) and every rule about it. `RealmEconomy.purses` stays the one split of the month and now splits tax by the house that holds the manor. The screens read a `house_card` and give two new orders through `ActionSystem`.

**Tech Stack:** Godot 4.7, typed GDScript, GUT, CSV tables, gettext `.po`.

**Spec:** `docs/design/ECONOMY_SYSTEM.md` §4, §9 (house page), §10, §11 stage 1, §12.

## Decisions this plan adds to the spec

Task 1 writes each into the spec. They are the points to check in review.

1. **Hoard rate 80‰, not 50‰.** At 50‰, four of the sixteen houses pass twelve months of income within 36 months (Rothbridbu 13.0) and three more stand at 12.0, against §12. At 80‰ the highest is 10.9. Projected on beria, seed 44, constant tax, no orders.
2. **Land is paid for out of a purse.** The gold the king pays for a realm house's manor enters its purse; a house buying a manor back pays from its purse, and cannot buy what it cannot pay. Today that gold goes nowhere and comes from nowhere.
3. **When a purse is exact.** The Steward's letter on a house that starts to withhold states its purse; a spy in its land brings an estimate. The page shows the newest report with its date. With no report it shows a word.
4. **A raid on a house's manor** costs the crown its fifth, as today, and the house the rest.
5. **Moved to stage 2:** the house that will not sell the manor that keeps its province (§5.1). Its reason is that soldiers follow land, which starts there.
6. **Left out:** advisers suggesting press or forgive (§9 says "may").

## Global Constraints

- `CLAUDE.md` binds: layers, only the kernel writes state, `__name` private, no campaign state in a `static var`, no `KNOWN` entries added to any guard.
- Whole gold. Each payment is floored once; the remainder stays with the payer; no purse below zero.
- The kernel returns `Msg` codes. Every new key gets a line in `locale/en.po` **and** `locale/zh.po`. Prose names no kingdom.
- Design values are rows in `data/realm/balance.csv`, exactly: `dues_withhold_permille_per_point` 6, `dues_withhold_max_permille` 600, `house_household_permille` 500, `house_hoard_permille` 80, `house_hoard_months` 6, `house_memory_fade` 1, `house_memory_press` -10, `house_memory_forgive` 8, `house_memory_undefended` -5, `house_undefended_days` 30, `house_log_keep` 24, `house_purse_poor_months` 2, `house_purse_rich_months` 8. Dues stay `crown_share_permille` (200).
- House purses and memory get **no** row in `data/realm/world_schema.csv`: the model may not move them.
- The word "owner" never means a person. Comments state the rule now: no dates, no history.
- Test command: `./run_tests.sh --test <file>`. A fresh worktree first needs its class cache: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --import` (once, several minutes).
- Commits end `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A save from before this change** loads with seeded purses, no debts, no memory, and plays on. (Task 1)
2. **An enemy holds some of a house's manors:** their tax reaches neither the house nor the crown, and comes back with the land. (Task 2)
3. **The player renamed the royal house at character creation:** it stays the crown's purse and never appears as a house that owes dues. (Task 1)
4. **A house that owes more than it has:** press takes what is there, the rest stays owed, the purse is 0 and not negative. (Task 4)
5. **A typed order names the house loosely** ("house harrow") or names one that does not exist: the first works, the second is refused with a reason. (Task 4)

## Files

| File | Responsibility |
|---|---|
| Create `scripts/kernel/house_contract.gd` | record, seeding, regard, the month's arithmetic, payments in and out, press, forgive, the undefended count, what is known of a purse |
| Modify `game_state.gd`, `campaign_factory.gd`, `kernel.gd`, `world_ledger.gd` | the `houses` field, its save, its seeding |
| Modify `realm_economy.gd`, `tick_engine.gd` | the split by holder; the settlement |
| Modify `supply_lines.gd`, `raid_system.gd`, `action_system.gd`, `action_validators.gd` | other gold that touches a house; the two orders |
| Modify `missive_writer.gd`, `spy_system.gd` | the Steward's letter; the spy's estimate |
| Modify `map_cards.gd`, `ledger_cards.gd`, `ledger_flows.gd`, `ledger_resolvers.gd` (kernel); `scripts/ui/map/map_detail_panel.gd`, `card_stats.gd` | the page, its links, the LEDGER thread |
| Create `tests/kernel/test_house_contract.gd`, `tests/ui/test_house_page.gd`, `tests/simulation/test_house_contract_run.gd` | |

---

### Task 1: The house's record, seed and regard

**Files:** Create `scripts/kernel/house_contract.gd`, `tests/kernel/test_house_contract.gd`. Modify `scripts/kernel/{game_state,campaign_factory,kernel,world_ledger,map_manors}.gd`, `data/realm/balance.csv`, `docs/design/ECONOMY_SYSTEM.md`.

**Interfaces — produces:**
- `GameState.houses: Dictionary`: family → `{"purse": int, "unpaid": int, "memory": int, "enemy_days": int, "log": Array}`; a log entry is `{"tick": int, "kind": "memory"|"dues", "delta": int, "reason": Msg}`.
- `HouseContract.houses(repo, state) -> Array`: sorted families of the provinces the player's realm owns now (`MapManors.default_owner`), without the crown's and "".
- `HouseContract.ensure(repo, state) -> void`: seeds each such family that has no record; leaves the others alone.
- `HouseContract.regard(repo, state, family) -> int`
- `HouseContract.remember(repo, state, family, delta: int, reason: Dictionary) -> void`: moves memory, clamped to ±100, and logs it; keeps the newest `house_log_keep` entries.
- `WorldLedger.town_treasury(data, state, provinces: Array) -> float`: replaces the body of `crown_town_treasury`, which calls it.
- `MapManors.house_voice(state, family) -> String`: the character id whose opinion speaks for the house, "" without one. `house_opinion` now reads it; its answers do not change.

- [ ] **Step 1: Write the failing tests** in `test_house_contract.gd` (`before_each`: `data = SuiteData.repo()`, `s = SuiteData.campaign(data, 44)`):

```gdscript
func test_every_house_of_the_realm_but_the_crowns_has_a_purse() -> void:
	assert_eq(s.houses.size(), 16)
	assert_false(s.houses.has(MapManors.crown(s)))
	assert_eq(int(s.houses["Harrow"]["purse"]), 1507)
	assert_eq(int(s.houses["Ashvale"]["purse"]), 2274)
	assert_eq(int(s.houses["Harrow"]["unpaid"]), 0)

func test_regard_is_opinion_plus_memory_clamped() -> void:
	var was := MapManors.house_opinion(data, s, "Harrow")
	HouseContract.remember(data, s, "Harrow", -15, Msg.make("house.reason.pressed", {"gold": 40}))
	assert_eq(HouseContract.regard(data, s, "Harrow"), was - 15)
	assert_eq((s.houses["Harrow"]["log"] as Array).back()["delta"], -15)
	s.houses["Harrow"]["memory"] = -100
	assert_eq(HouseContract.regard(data, s, "Harrow"), maxi(was - 100, -100))

func test_an_old_save_is_seeded_on_load() -> void:
	var d := s.to_dict()
	d.erase("houses")
	var old := GameState.from_dict(d)
	assert_eq(old.houses, {})
	HouseContract.ensure(data, old)
	assert_eq(old.houses, s.houses)

func test_a_save_keeps_the_houses() -> void:
	HouseContract.remember(data, s, "Harrow", -5, Msg.make("house.reason.undefended"))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.houses, s.houses)

func test_a_renamed_royal_house_owes_nothing() -> void:
	var was := MapManors.crown(s)
	s.player_setup["house_was"] = was
	(s.characters["you"] as Character).family_name = "Newname"
	MapManors.invalidate()
	var all := HouseContract.houses(data, s)
	assert_false(was in all)
	assert_false("Newname" in all)
```

- [ ] **Step 2: Run** `./run_tests.sh --test tests/kernel/test_house_contract.gd`. Expected: FAIL, `houses` not declared.
- [ ] **Step 3: Implement.** Seed = `roundf(town_treasury(provinces the family controls) × pack_treasury_scale × start_lord_gold_scale)`. Call `ensure` in `CampaignFactory` after `WorldLedger.seed_metrics`, and in `Kernel.__load_campaign` beside `TownStores.ensure`. Save `houses` through `encode_values` / `decode_values` as `manor_log` is, default `{}`, whole numbers restored as ints; `SAVE_VERSION` stays 12. Add the balance rows of Global Constraints.
- [ ] **Step 4: Run** the same file, then `tests/kernel/test_game_state.gd`, `tests/kernel/test_state_corpus.gd`, `tests/kernel/test_map_manors.gd`. Expected: PASS.
- [ ] **Step 5:** Write the six decisions above into the spec (§4.1, §5.1, §9, §12 "except by a manor sold, a plot or a loan repaid"). Run `python3 tools/check_doc_links.py` and `python3 tools/check_attribution_wording.py`: both exit 0.
- [ ] **Step 6: Commit** `Houses of the realm hold a purse and a memory`.

### Task 2: The month splits by who holds the manor

**Files:** Modify `scripts/kernel/{house_contract,realm_economy,tick_engine}.gd`; tests `test_house_contract.gd`, `test_realm_economy.gd`, `test_law_economy.gd`.

**Interfaces — consumes:** Task 1. **Produces:**
- `HouseContract.month(repo, tax: int, purse: int, regard: int) -> Dictionary`: pure; `{tax, dues, withheld, paid, household, change}`, all int.
- `RealmEconomy.realm()` gains `"by_house": {family: int tax}`: every realm manor's tax by `MapManors.owner_of`.
- `RealmEconomy.purses()` gains `"houses": {family: month(...)}`. `lord.tax` = the crown family's `by_house`; `realm_share.tax` = the sum of `paid`. `strategic` and `civil` are computed as today, by controlled province.
- `HouseContract.settle_month(repo, state, months: Dictionary) -> Array`: applies `purses()["houses"]`; returns the families that began to withhold (unpaid was 0).

- [ ] **Step 1: Write the failing tests:**

```gdscript
func test_the_months_arithmetic() -> void:
	assert_eq(HouseContract.month(data, 1504, 1507, 10),
		{"tax": 1504, "dues": 300, "withheld": 0, "paid": 300, "household": 602, "change": 602})
	assert_eq(HouseContract.month(data, 1504, 1507, -25),
		{"tax": 1504, "dues": 300, "withheld": 45, "paid": 255, "household": 624, "change": 625})
	assert_eq(HouseContract.month(data, 1504, 1507, -100)["withheld"], 180, "never past 600 permille")
	assert_eq(HouseContract.month(data, 1504, 12000, 10)["household"], 840, "a hoard is spent down")
	assert_eq(HouseContract.month(data, 0, 10, 0)["change"], 0)

func test_the_month_is_conserved_to_the_coin() -> void:
	HouseContract.remember(data, s, "Harrow", -60, Msg.make("house.reason.undefended"))
	var p := RealmEconomy.purses(data, s)
	var by: Dictionary = RealmEconomy.realm(data, s)["by_house"]
	var paid := 0
	for h: String in p["houses"]:
		var m: Dictionary = p["houses"][h]
		assert_eq(int(by[h]), int(m["paid"]) + int(m["household"]) + int(m["change"]), h)
		paid += int(m["paid"])
	assert_eq(paid, int(p["realm_share"]["tax"]))
	assert_eq(int(by[MapManors.crown(s)]), int(p["lord"]["tax"]))

func test_settling_moves_the_purses_and_writes_the_debt_down() -> void:
	HouseContract.remember(data, s, "Harrow", -60, Msg.make("house.reason.undefended"))
	var m: Dictionary = RealmEconomy.purses(data, s)["houses"]["Harrow"]
	var purse := int(s.houses["Harrow"]["purse"])
	TickEngine.new(data)._settle_economy(s, TickReport.new())
	assert_gt(int(m["withheld"]), 0)
	assert_eq(int(s.houses["Harrow"]["purse"]), purse + int(m["change"]))
	assert_eq(int(s.houses["Harrow"]["unpaid"]), int(m["withheld"]))
	assert_eq((s.houses["Harrow"]["log"] as Array).back()["kind"], "dues")
	assert_eq(int(s.houses["Harrow"]["memory"]), -59, "a month fades one point")

func test_land_an_enemy_holds_pays_nobody() -> void:
	var cell := int(MapManors.manors_of_house(data, s, "Harrow", data.resolve_realm("player_realm"))[0])
	var tax := int(RealmEconomy.line_of(data, s, cell)["tax"])
	var before: Dictionary = RealmEconomy.realm(data, s)["by_house"].duplicate()
	var enemy := MapObjects.house_name_of(data, String(data.provinces.keys().filter(func(c: String) -> bool:
		return MapOwnership.owner_of(data, s, c) == data.resolve_realm("raider_realm"))[0]))
	MapManors.set_owner(data, s, cell, enemy, Msg.make("manor.reason.taken_in_siege", {"by": "x", "town": "y"}))
	var p := RealmEconomy.purses(data, s)
	assert_eq(int(p["houses"]["Harrow"]["tax"]), int(before["Harrow"]) - tax)
	assert_false((p["houses"] as Dictionary).has(enemy))
```

- [ ] **Step 2: Run** the file. Expected: FAIL, `month` not found.
- [ ] **Step 3: Implement.** `dues = tax × crown_share_permille / 1000`; `withheld = dues × min(max(−regard, 0) × 6, 600) / 1000`; `paid = dues − withheld`; `rest = tax − paid`; `household = (rest × 500 + max(purse − 6 × tax, 0) × 80) / 1000`; `change = rest − household`. Integer division throughout, numbers from balance. `_settle_economy` calls `ensure`, then reads `purses()` once, applies the crown's lines as today, then `settle_month`; memory fades after the dues are computed. A family in `by_house` that is neither the crown nor in `houses()` is paid nothing.
- [ ] **Step 4:** In `test_law_economy.gd`, `expected` becomes the crown family's tax plus, per other holder, `tax × 200 / 1000` floored; same for `all_old`.
- [ ] **Step 5: Run** `test_house_contract.gd`, `test_realm_economy.gd`, `test_law_economy.gd`, `test_tick_engine.gd`, `test_town_stores_month.gd`, `test_markets.gd`, `test_ledger_resolvers.gd`, `tests/ui/test_top_bar.gd`. Expected: PASS. At the opening `realm_share.tax` is 1,590 (was 1,597: sixteen floors instead of one rounding).
- [ ] **Step 6: Commit** `The month's tax goes to the house that holds the manor`.

### Task 3: Other gold that touches a house

**Files:** Modify `scripts/kernel/{house_contract,supply_lines,raid_system,action_system,action_validators}.gd`; tests `test_house_contract.gd`, `test_action_system.gd`, `test_raid.gd`, `test_manor_purchase.gd`.

**Produces:** `HouseContract.pay_in(repo, state, family, gold: int) -> void` (the crown's family → `lord_gold`; a realm house → its purse; any other → nothing) and `HouseContract.pay_out(repo, state, family, gold: int) -> int` (takes at most what the purse holds; returns what it took).

- [ ] **Step 1: Write the failing tests:**
  - `test_the_army_pays_the_house_it_buys_from`: with a town whose `crown` and `lord` stock is 0 and `house` stock is plenty, after `SupplyLines.day_step` the treasury's fall equals the sum of all house purses' rise, and is more than 0.
  - `test_a_bought_manor_pays_its_house`: after `MANOR_BUY` in the realm, seller's purse rose by exactly `price_of`; across the border no realm purse moved.
  - `test_a_house_buys_back_only_what_it_can_pay`: with the buyer's purse at `sell_price_of − 1`, `MANOR_SELL` is refused with key `order.refused.house_cannot_pay`; at `sell_price_of` it is legal and leaves the purse at 0.
  - `test_a_raid_takes_the_rest_from_the_house`: a raid taking `t` from a house's manor costs the treasury and the house together `t`, and the house never goes below 0.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** `SupplyLines._draw` pays `paid` to `MapManors.controller_of` of the town's province. `RaidSystem._debit` asks `MapManors.is_crowns(cell)` instead of `crown_controls(province)`; for a house's manor the crown's part is unchanged and `pay_out` takes `take − gold` from the holder. `MANOR_BUY` (kind not foreign) and `MANOR_SELL` use `pay_in` / `pay_out`.
- [ ] **Step 4:** In `test_action_system.gd`, set the buying house's purse to the sale price before the sell-back.
- [ ] **Step 5: Run** the four files plus `test_supply_lines.gd`, `test_map_objects.gd`. Expected: PASS.
- [ ] **Step 6: Commit** `Gold paid to a house reaches its purse`.

### Task 4: Press and forgive

**Files:** Modify `scripts/kernel/{house_contract,action_system,action_validators}.gd`, `data/council/policy_actions_court_additions.csv`, `data/realm/order_costs.csv`, `data/realm/action_signatures.csv`, both `.po` files; test `test_house_contract.gd`.

**Produces:** action codes `DUES_PRESS` and `DUES_FORGIVE`, params `{"house": String}`; `HouseContract.find(repo, state, text: String) -> String` (ignores case and a leading "House "; "" when none).

Rows (other columns as `TRADE_ROUTE_SET`'s):
```
DUES_PRESS,economy,Press a house for its unpaid dues,…,dues_press,…,"params: house"
DUES_FORGIVE,economy,Forgive a house its unpaid dues,…,dues_forgive,…,"params: house"
order_costs:  DUES_PRESS,gold:-2:the letter under the great seal,1,   (and DUES_FORGIVE the same)
signatures:   DUES_PRESS,,10,0,0,0,0,the crown's due is taken         DUES_FORGIVE,,-10,0,0,0,0,the crown lets its due go
```

- [ ] **Step 1: Write the failing tests** (`sys = ActionSystem.new(data)`; Harrow `unpaid` 90):

```gdscript
func test_press_takes_what_the_purse_holds() -> void:
	s.houses["Harrow"]["unpaid"] = 90
	s.houses["Harrow"]["purse"] = 60
	var gold: float = s.metrics["treasury"]
	var req := ActionRequest.make("DUES_PRESS", {"house": "house harrow"})
	assert_eq(sys.validate(req, s), Msg.ok())
	sys.execute(req, s)
	assert_eq([int(s.houses["Harrow"]["purse"]), int(s.houses["Harrow"]["unpaid"]), int(s.houses["Harrow"]["memory"])], [0, 30, -10])
	assert_eq(s.metrics["treasury"], gold + 60.0 - 2.0)

func test_forgive_strikes_the_debt_out() -> void:
	s.houses["Harrow"]["unpaid"] = 90
	sys.execute(ActionRequest.make("DUES_FORGIVE", {"house": "Harrow"}), s)
	assert_eq([int(s.houses["Harrow"]["unpaid"]), int(s.houses["Harrow"]["memory"])], [0, 8])

func test_what_cannot_be_pressed() -> void:
	for c: Array in [["Nobody", 90, 50, "order.refused.no_such_house"], [MapManors.crown(s), 90, 50, "order.refused.no_such_house"],
			["Harrow", 0, 50, "order.refused.nothing_owed"], ["Harrow", 90, 0, "order.refused.house_purse_empty"]]:
		s.houses["Harrow"]["unpaid"] = c[1]
		s.houses["Harrow"]["purse"] = c[2]
		assert_eq(Msg.key_of(sys.validate(ActionRequest.make("DUES_PRESS", {"house": c[0]}), s)), c[3])
```

- [ ] **Step 2: Run.** Expected: FAIL, unknown action.
- [ ] **Step 3: Implement**, with outcome effects `{"metric": "treasury", …}` and `{"metric": "regard", "delta": −10 | 8, "reason": Msg}`. Memory entries use `house.reason.pressed {gold}` and `house.reason.forgiven {gold}`.
- [ ] **Step 4: Run** the file, `test_opinion_drift.gd`, `test_order_costs.gd`, `test_message_guard.gd`, `test_data_csv_shape.gd`, `tests/ui/test_words.gd`. Expected: PASS.
- [ ] **Step 5: Commit** `The king may press a house for its dues or forgive them`.

### Task 5: An undefended province, the Steward's letter, what a spy sees

**Files:** Modify `scripts/kernel/{house_contract,tick_engine,missive_writer,spy_system}.gd`, both `.po`; tests `test_house_contract.gd`, `test_missive_writer.gd`, `test_spy_system.gd`.

**Produces:**
- `HouseContract.step_day(repo, state) -> void`, called in `TickEngine._after_battles` after `RealmEconomy.step_day`.
- `MissiveWriter.dues_withheld(repo, state, families: Array) -> Dictionary`: one letter, kind `dues`, column `truth`; per house the facts `withheld@<family>` (exact), `regard@<family>` (exact), `purse@<family>` (exact).
- `HouseContract.purse_known(repo, state, family) -> Dictionary`: `{"fact": Dictionary, "day": int, "column": String}` from the newest letter with the fact `purse@<family>`, or `{"band": "poor"|"sound"|"rich"}` with none. Bands by purse ÷ month's tax: under 2 poor, over 8 rich.

- [ ] **Step 1: Write the failing tests:**
  - `test_thirty_days_undefended_cost_five`: put one foe in a Harrow province with no crown regiment there; after 29 `step_day` calls memory is 0, after the 30th it is −5 and `enemy_days` is 0.
  - `test_a_kings_regiment_there_starts_the_count_again`: at day 20 a crown regiment enters; `enemy_days` is 0 the next day.
  - `test_the_first_withholding_sends_one_letter`: with Harrow and Haldock at memory −60, the month's end files exactly one `dues` letter naming both; the next month files none.
  - `test_a_purse_is_a_word_until_reported`: `purse_known("Harrow")` is `{"band": "poor"}` at the opening (1,507 against 1,504 a month), and after the letter carries an exact fact with its day.
  - `test_a_spy_estimates_the_purse_of_the_house_whose_land_he_is_in`: the report on a Harrow manor has a span `purse@Harrow`; on the raider realm's land it has none.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Skip the day's work when no foe stands in the realm. Read places through `LedgerLinks.province_now` / `regiment_provinces`; a province's house is `MapManors.controller_of`. The letter is filed beside the monthly one, only when `state.tick > 0`. The spy uses `SpySystem.estimate`; its rounding is a new `purse` row in the table behind `DataRepository.intel_facts`, the same `round_to` as `tax`.
- [ ] **Step 4: Run** the three files, `test_intel.gd`, `test_missive_log.gd`, `tests/ui/test_missive_screen.gd`, `tests/ui/test_missive_art.gd`. Expected: PASS.
- [ ] **Step 5: Commit** `A house remembers being left to the enemy, and the Steward writes of dues withheld`.

### Task 6: The house page

**Files:** Modify `scripts/kernel/map_cards.gd`, `scripts/ui/map/{map_detail_panel,card_stats}.gd`, `data/screens/ui/fact_card_sections.csv`, both `.po`. Create `tests/ui/test_house_page.gd`.

**Produces:**
- `MapCards.house_card(repo, state, family) -> Dictionary`: `{}` for a family with no record; else a card of `kind` "house" with `fields`, `actions` (`DUES_PRESS`, `DUES_FORGIVE`, each with its `error`), `known` "full".
- Cards gain `"links": {field or stat code: family}`: `held_by` and `controlled_by` on a province and a town, `manor_owner` on a manor, only for families with a record.
- `MapDetailPanel.show_house(family: String)`, and `show_entry` answers `obj.kind == "house"`.

Page rows, in order: voice (character name, or "no voice at court"), regard, opinion, memory, purse (word, or figure with its report's day), dues a month, owes you; then the newest six log entries, each its reason, signed change and month. The month's change of the purse shows only beside a reported figure.

- [ ] **Step 1: Write the failing tests** (`extends SessionTest`, `_panel()` as in `test_map_detail_panel.gd`):
  - `test_a_manors_house_is_a_way_to_its_page`: show a Harrow manor, press the holder's button; the title is the house's and the column is the same panel.
  - `test_the_page_hides_the_purse_until_reported`: the opening page contains the word for poor and no "1,507".
  - `test_press_from_the_page_redraws_it`: give Harrow unpaid dues through the session's `fixture` command, press `DUES_PRESS`; the page still shows Harrow, with nothing owed.
  - `test_nothing_owed_greys_both_orders`: both buttons disabled, each tooltip not empty.
  - `test_a_foreign_house_is_no_link`: the raider realm's province card has no button in its rows.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** A linked value is a flat `Button` in the row's place, named `HouseLink_<code>`, ellipsising within the fixed column. `_give_order` redraws the house when one is shown; showing any other card forgets it. Section rows: `contract,The Contract,…,0,house`. The arms come from `house_of_card`.
- [ ] **Step 4: Run** the file, `test_map_detail_panel.gd`, `test_fog_panels.gd`, `test_map_objects.gd`, `tests/test_layers.gd`. Expected: PASS.
- [ ] **Step 5:** Look at the page in the running game: click a manor, its house, Press. Attach the screenshot to the task's report.
- [ ] **Step 6: Commit** `Clicking a house opens its page`.

### Task 7: The LEDGER draws the dues

**Files:** Modify `scripts/kernel/{ledger_flows,ledger_resolvers,ledger_cards}.gd`, `data/ledger/ledger_link_types.csv`; tests `test_ledger_resolvers.gd`, `test_ledger_cards.gd`.

**Produces:** `LedgerFlows.dues(repo, state, id: String) -> Array`, shaped like `routes_to_gold`; the row `pays_dues,house,gold,pays dues to,economy|all,live,dues,,,,,flow,`.

- [ ] **Step 1: Write the failing tests:** the type-level flow equals `purses()["realm_share"]["tax"]`; `house:Harrow` has one link to `type:gold` of its `paid`; `LedgerCards.entry` for `house:Harrow` is `{"obj": {"kind": "house", "family": "Harrow"}}`, and a foreign house keeps its lines.
- [ ] **Step 2: Run.** Expected: FAIL. **Step 3: Implement.** **Step 4: Run** both files, `test_ledger_data.gd`, `test_ledger_schema.gd`, `test_ledger_galaxy.gd`, `tests/ui/test_ledger_screen.gd`. Expected: PASS.
- [ ] **Step 5: Commit** `The LEDGER draws each house's dues`.

### Task 8: The 36 months, the bond's gold line, the documents

**Files:** Create `tests/simulation/test_house_contract_run.gd`. Modify `tools/chapter0_numbers.gd` (a column of the houses' summed purses), `docs/design/{PRD,MANOR_SYSTEM,GAME_RULES,DATA_ARCHITECTURE,CHAPTER_0}.md`, `docs/architecture/KERNEL_INTERNALS.md`; `data/story/chapter_branches.csv` only by Step 3's rule.

- [ ] **Step 1: Write the run:** seed 44, 36 months, no orders, days played as `tools/chapter0_numbers.gd` plays them. Each month: the conservation sum of Task 2 holds and every purse is 0 or more. Months 1–12: no house has unpaid dues. Every month: no purse passes 12 × its month's tax, for houses no enemy has touched. Two runs from one save give equal `to_dict()` hashes.
- [ ] **Step 2: Run it.** If a bound fails, change only the *(tune)* rows, rerun, and write the new value in the spec.
- [ ] **Step 3: The bond.** Run `tools/chapter0_numbers.gd` for twelve months on `origin/main` and here. If the treasury at month 12 differs by 500 gold or less, `treasury>12000` stays. If by more, move the line by the difference, to the nearest 500, in every row that has it and in `CHAPTER_0.md` §6. Record both figures in the PR.
- [ ] **Step 4: Documents.** PRD §6: the two stages before Step 5, stage 3 after. `MANOR_SYSTEM.md` §5 and §5c: who a manor pays, who pays for land. `GAME_RULES.md`: dues, regard, the page. `DATA_ARCHITECTURE.md`: `GameState.houses`. `KERNEL_INTERNALS.md`: `HouseContract`. The spec's status line: stage 1 built.
- [ ] **Step 5: Gates.** `parse_all.gd`; the kernel-core, kernel-economy, kernel-military and ui categories; `test_raid.gd`; both document checks; `tools/state_golden.gd -- --days 20` here and on `main`. The hashes will differ, because the rule changes: confirm the differences are `houses`, gold, and what follows from them.
- [ ] **Step 6: Commit**, then the issue with this plan as its body, its architecture-review comment, and the PR (`prd_step:`, `player_outcome: the player sees who is rich, who withholds and why`, `wired:`).
