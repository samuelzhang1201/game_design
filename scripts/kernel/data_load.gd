class_name DataLoad
extends RefCounted
## DataRepository's tables loaded into it, in five steps that _load runs in
## order (court and story; the cards and the ground; laws and the LEDGER;
## intelligence and battle; the army and the world). Each reads its tables
## through DataRepository.load_if_present and its sinks, and returns false with
## DataRepository.last_error set when one fails.


static func court_and_story(repo: DataRepository, dir: String) -> bool:
	if not __load_orders(repo, dir):
		return false
	if not __load_people(repo, dir):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "noble_quality"),
			["identity", "power_permille", "discipline_permille", "supply_permille", "wage_per_1000_per_month"],
			func(r): repo.noble_quality[r["identity"]] = r):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "relationships"), func(line: CsvLine) -> void:
			repo.relationships.append(AuthoredTie.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "world_rules"),
			["rule_code", "kind", "verdict"],
			func(r): repo.world_rules[r["rule_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "claim_types"), ["claim_type", "label"],
			func(r): repo.claim_types[r["claim_type"]] = r):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "facts"), func(line: CsvLine) -> void:
			repo.facts.append(AuthoredFact.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "regions"), func(line: CsvLine) -> void:
			var one := Region.of(line)
			repo.regions[one.region_code] = one):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "locations"), func(line: CsvLine) -> void:
			var one := Location.of(line)
			repo.locations[one.location_code] = one):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "templates"), func(line: CsvLine) -> void:
			repo.templates.append(TemplateLine.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "maps"),
			["map_id", "label", "index_texture", "data_dir"],
			func(r): repo.maps[r["map_id"]] = r):
		return false
	# Event prose is DataRepository.authored, not generated: it comes from the story
	# documents alone; templates.csv holds no copy that could drift from them.
	repo.event_scenes_authored = StorySource.load_all_scenes()
	repo.event_scenes = repo.event_scenes_authored.duplicate()
	repo.event_titles = StorySource.load_all_titles()
	if not __load_story(repo, dir):
		return false
	if not __load_factions(repo, dir):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "candidates"), func(line: CsvLine) -> void:
			repo.candidates.append(SeatCandidate.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "concerns"), func(line: CsvLine) -> void:
			repo.concerns.append(ConcernRule.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "world_schema"),
			["path", "type", "good_direction", "llm_cap"],
			func(r): repo.world_schema.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "metric_polarity"), ["metric", "good_direction"],
			func(r): repo.metric_polarity[r["metric"]] = int(float(r["good_direction"]))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "summons_answers"), func(line: CsvLine) -> void:
			repo.summons_answers.append(SummonsAnswer.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "standing_bands"), func(line: CsvLine) -> void:
			repo.standing_bands.append(StandingBand.of(line))):
		return false
	return true

## The orders, what each always costs and what the council thinks of it.
## The council's seats, the traits, the people the story has, and who of them may command. No
## campaign can be without the first two.
static func __load_people(repo: DataRepository, dir: String) -> bool:
	if not (DataCsv.read_lines(DataCsv.table_path(dir, "character_traits"), func(line: CsvLine) -> void:
			var one := CharacterTrait.of(line)
			repo.traits[one.trait_code] = one) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "council_seats"), func(line: CsvLine) -> void:
			var one := CouncilSeat.of(line)
			repo.seats[one.seat_code] = one) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "founding_council"), func(line: CsvLine) -> void:
			repo.founding.append(AuthoredPerson.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "roles"), func(line: CsvLine) -> void:
			repo.roles.append(AuthoredPerson.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "commanders"), func(line: CsvLine) -> void:
			var one := Commission.of(line)
			repo.commissions[one.character_id] = one)):
		return false
	if repo.traits.is_empty() or repo.seats.is_empty():
		DataRepository.last_error = "no traits or no seats of the council in " + dir
		return false
	return true


static func __load_story(repo: DataRepository, dir: String) -> bool:
	var loaded := DataCsv.read_lines(DataCsv.table_path(dir, "events"), func(line: CsvLine) -> void:
			repo.events.append(StoryEvent.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "chapter_events"), func(line: CsvLine) -> void:
			repo.chapter_events.append(StoryEvent.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "event_choices"), func(line: CsvLine) -> void:
			repo.event_choices.append(EventChoice.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "chapter_event_choices"), func(line: CsvLine) -> void:
			repo.chapter_event_choices.append(EventChoice.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "chapter_branches"), func(line: CsvLine) -> void:
			var rule := BranchRule.of(line)
			(repo.chapter_branches.get_or_add(rule.branch_id, [] as Array[BranchRule]) as Array[BranchRule]).append(rule)) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "chapter_arcs"), func(line: CsvLine) -> void:
			repo.chapter_arcs.append(ArcEnding.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "arc_beats"), func(line: CsvLine) -> void:
			repo.arc_beats.append(ArcBeat.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "chapter_cards"), func(line: CsvLine) -> void:
			repo.chapter_cards.append(TitleCard.of(line)))
	for event in repo.events + repo.chapter_events:
		repo.events_by_id[event.event_id] = event
	for id in repo.chapter_branches:
		repo.chapter_branches[id].sort_custom(func(a: BranchRule, b: BranchRule) -> bool: return a.order < b.order)
	return loaded


static func __load_factions(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(DataCsv.table_path(dir, "faction_escalation"), func(line: CsvLine) -> void:
			var stage := FactionStage.of(line)
			repo.faction_stages[stage.stage_code] = stage) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "factions"), func(line: CsvLine) -> void:
			var faction := FactionRule.of(line)
			repo.factions[faction.faction_id] = faction) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "faction_leverage"), func(line: CsvLine) -> void:
			repo.faction_leverage.append(FactionLeverage.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "faction_demands"), func(line: CsvLine) -> void:
			repo.faction_demands.append(FactionDemand.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "faction_beats"), func(line: CsvLine) -> void:
			repo.faction_beats.append(FactionBeat.of(line)))


static func __load_orders(repo: DataRepository, dir: String) -> bool:
	if not DataCsv.read_lines(DataCsv.table_path(dir, "policy_actions_court_additions"), func(line: CsvLine) -> void:
			var rule := ActionRule.of(line)
			rule.personal = line.text("personal") == "yes"   # the realm's orders have no such column
			repo.actions[rule.action_code] = rule):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "policy_actions_domain"), func(line: CsvLine) -> void:
			var rule := ActionRule.of(line)
			repo.actions[rule.action_code] = rule):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "order_costs"), func(line: CsvLine) -> void:
			var cost := OrderCost.of(line)
			repo.order_costs[cost.action_code] = cost):
		return false
	return DataCsv.read_lines(DataCsv.table_path(dir, "action_signatures"), func(line: CsvLine) -> void:
		repo.signatures.append(ActionSignature.of(line)))


## Every table that says something of an arm, onto one ArmRule. army_speed.csv has every arm and
## is read first: its order is the arms' order, in the lists and in a regiment's split.
static func __load_arm_rules(repo: DataRepository, dir: String) -> bool:
	return __read_arms(repo, dir, "army_speed", func(rule: ArmRule, line: CsvLine) -> void:
			rule.km_per_day = line.whole("km_per_day")) \
		and __read_arms(repo, dir, "army_split", func(rule: ArmRule, line: CsvLine) -> void:
			rule.split = ArmRule.Split.of(line)) \
		and __read_arms(repo, dir, "army_clearance", func(rule: ArmRule, line: CsvLine) -> void:
			rule.clear_m = line.whole("clear_m")) \
		and __read_arms(repo, dir, "army_scouting", func(rule: ArmRule, line: CsvLine) -> void:
			rule.scout_km = line.whole("scout_km")
			rule.arc_deg = line.whole("arc_deg")) \
		and __read_arms(repo, dir, "recruitment", func(rule: ArmRule, line: CsvLine) -> void:
			rule.hire = ArmRule.Hire.of(line))


static func __read_arms(repo: DataRepository, dir: String, table: String, read: Callable) -> bool:
	return DataCsv.read_lines(DataCsv.table_path(dir, table), func(line: CsvLine) -> void:
		var arm := line.text("arm")
		if not repo.arm_rules.has(arm):
			repo.arm_rules[arm] = ArmRule.new()
		read.call(repo.arm_rules[arm], line))

static func cards_and_ground(repo: DataRepository, dir: String) -> bool:
	if not repo.load_if_present(DataCsv.table_path(dir, "manor_card_sections"), ["section", "label", "keys", "rates"],
			func(r): repo.manor_card_sections.append({"section": String(r["section"]),
				"label": String(r["label"]), "keys": String(r["keys"]).split("|", false),
				"rates": int(float(r["rates"])) == 1,
				"per_month": int(float(r.get("per_month", "0"))) == 1,
				"drop_if_rates": String(r.get("drop_if_rates", "")).split("|", false)})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "fact_card_sections"), ["section", "label", "fields", "list", "cards"],
			func(r): repo.fact_card_sections.append({"section": String(r["section"]),
				"label": String(r["label"]), "fields": String(r["fields"]).split("|", false),
				"list": int(float(r["list"])) == 1, "sentences": int(float(r["list"])) == 2, "cards": String(r["cards"]).split("|", false)})):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "talk_poses"), func(line: CsvLine) -> void:
			var one := PoseRule.of(line)
			repo.talk_poses[one.pose] = one):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "talk_pose_bands"), func(line: CsvLine) -> void:
			repo.talk_pose_bands.append(PoseBand.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "talk_pose_traits"), func(line: CsvLine) -> void:
			repo.talk_pose_traits.append(PoseTrait.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "goods_palette"), ["tag", "color"],
			func(r): repo.goods_palette[String(r["tag"])] = String(r["color"])):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "goods_economy"), func(line: CsvLine) -> void:
			repo.goods_economy[line.text("good_code")] = GoodWorth.of(line)):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "goods_economy_defaults"), func(line: CsvLine) -> void:
			repo.goods_economy_defaults[line.text("tag")] = GoodWorth.of(line)):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "manor_buildings"), func(line: CsvLine) -> void:
			var building := BuildingRule.of(line)
			repo.manor_buildings[building.building_code] = building):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "building_inputs"), func(line: CsvLine) -> void:
			var eater: BuildingRule = repo.manor_buildings.get(line.text("building_code"))
			if eater == null:
				line.wrong("building_code", "no manor raises a \"%s\"" % line.text("building_code"))
			else:
				eater.eat(line)):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "manor_focus"), func(line: CsvLine) -> void:
			var focus := FocusRule.of(line)
			repo.manor_focus[focus.focus_code] = focus):
		return false
	if not DataCsv.read_lines(DataCsv.table_path("res://data", "manor_estates"), func(line: CsvLine) -> void:
			repo.manor_estates.append(ManorEstate.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_settlements"),
			["group", "dot_px", "ring_px", "line_px", "color", "max_view_m"],
			func(r): repo.map3d_settlements[String(r["group"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_aprons"),
			["kind", "margin_m", "lift_px", "grid_n"],
			func(r): repo.map3d_aprons[String(r["kind"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_fire_room"),
			["type", "clear_m", "great_clear_m"],
			func(r): repo.map3d_fire_room[String(r["type"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_ground_kinds"),
			["id", "texture", "calm", "blade_h", "cover", "corn", "dry", "ridges", "clods", "stones", "loose", "dust", "tread"],
			func(r): repo.map3d_ground_kinds[int(r["id"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_sward"),
			["level", "gap_m", "from_m", "to_m", "blades", "segments", "half_m", "min_grain", "min_blade_h"],
			func(r): repo.map3d_sward.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_houses"),
			["type", "role", "weight", "footprint_m", "height_m", "roof", "min_group"],
			func(r): repo.map3d_houses[String(r["type"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_animation"),
			["situation", "arm", "action", "priority", "blend_s"],
			func(r): (repo.map3d_animation.get_or_add(String(r["situation"]), []) as Array).append({
				"situation": String(r["situation"]), "arm": String(r["arm"]), "action": String(r["action"]),
				"priority": int(r["priority"]), "blend_s": float(r["blend_s"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "tactic_places"),
			["tactic", "slot", "file", "rank", "across", "back", "turn_deg"],
			func(r): (repo.tactic_places.get_or_add(String(r["tactic"]), []) as Array).append({
				"file": int(r["file"]), "rank": int(r["rank"]), "across": float(r["across"]),
				"back": float(r["back"]), "turn_deg": int(r["turn_deg"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_tree_crowns"), ["cell", "kind"],
			func(r): repo.map3d_tree_crowns.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_tree_species"),
			["kind", "enabled", "form", "cells", "crowns", "spread_m", "size", "tint_lo", "tint_hi", "sway"],
			func(r): repo.map3d_tree_species.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_bake"), ["key", "value"],
			func(r): repo.map3d_bake[String(r["key"])] = float(r["value"])):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "graphics_quality"), ["tier", "render_scale"],
			func(r): repo.graphics_quality[String(r["tier"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_art"), ["piece", "stand_deg"],
			func(r): repo.army_art[String(r["piece"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_terrain_biomes"), ["biome_id", "terrain"],
			func(r): repo.army_terrain_biomes[int(r["biome_id"])] = String(r["terrain"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_town_reach"), ["group", "reach_km"],
			func(r): repo.army_town_reach[String(r["group"])] = float(r["reach_km"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_ground_speed"), ["key", "permille"],
			func(r): repo.army_ground_speed[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_matchups"), ["arm", "vs_arm", "attack_permille", "defense_permille"],
			repo.add_matchup):
		return false
	if not __load_arm_rules(repo, dir):
		return false
	return true


static func laws_and_ledger(repo: DataRepository, dir: String) -> bool:
	if not DataCsv.read_lines(DataCsv.table_path(dir, "laws"), func(line: CsvLine) -> void:
			var law := LawRule.of(line)
			repo.laws[law.law_code] = law):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "law_effects"), func(line: CsvLine) -> void:
			repo.law_effects.append(LawEffect.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "development_axes"), func(line: CsvLine) -> void:
			repo.development_axes.append(DevelopmentTier.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "development_tier_effects"), func(line: CsvLine) -> void:
			repo.development_tier_effects.append(TierEffect.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "honour_bound_options"), ["law_code", "value", "notes"],
			func(r): repo.honour_bound_options[String(r["law_code"])] = repo.honour_bound_options.get(String(r["law_code"]), []) + [String(r["value"])]):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_lenses"), func(line: CsvLine) -> void:
			repo.ledger_lenses.append(LedgerLens.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_clusters"), func(line: CsvLine) -> void:
			repo.ledger_clusters.append(LedgerCluster.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_static_nodes"), func(line: CsvLine) -> void:
			repo.ledger_static_nodes.append(LedgerStaticNode.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_static_links"), func(line: CsvLine) -> void:
			repo.ledger_static_links.append(LedgerStaticLink.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_object_types"), func(line: CsvLine) -> void:
			repo.ledger_types.append(LedgerType.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_link_types"), func(line: CsvLine) -> void:
			repo.ledger_links.append(LedgerLinkType.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_actions"), func(line: CsvLine) -> void:
			repo.ledger_actions.append(LedgerOrder.of(line))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_loops"), func(line: CsvLine) -> void:
			repo.ledger_loops.append(LedgerLoop.of(line))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_palette"), ["key", "color"],
			func(r): repo.ledger_palette[String(r["key"])] = Color(String(r["color"]))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "ledger_governance"), func(line: CsvLine) -> void:
			var flow := GovernedFlow.of(line)
			repo.ledger_governance[flow.flow_type] = flow):
		return false
	return true


static func intel_and_battle(repo: DataRepository, dir: String) -> bool:
	if not repo.load_if_present(DataCsv.table_path(dir, "courier_art"), ["kind", "size"],
			func(r): repo.courier_art[String(r["kind"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "road_speed"), ["key", "permille"],
			func(r): repo.road_speed[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "spy_difficulty"), ["key", "permille"],
			func(r): repo.spy_difficulty[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "event_presenters"), ["key", "seat"],
			func(r): repo.event_presenters[String(r["key"])] = String(r["seat"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_hostile_stances"), ["stance"],
			func(r): repo.army_hostile_stances.append(String(r["stance"]))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "battle_outcomes"),
			["tier", "eff_min", "eff_max", "attacker_loss_permille", "defender_loss_permille",
			"wounded_share_permille", "attacker_morale", "defender_morale", "rout"],
			func(r): repo.battle_outcomes.append({"tier": String(r["tier"]),
				"eff_min": int(r["eff_min"]), "eff_max": int(r["eff_max"]),
				"attacker_loss_permille": int(r["attacker_loss_permille"]),
				"defender_loss_permille": int(r["defender_loss_permille"]),
				"wounded_share_permille": int(r["wounded_share_permille"]),
				"attacker_morale": int(r["attacker_morale"]),
				"defender_morale": int(r["defender_morale"]), "rout": String(r["rout"]),
				"siege": String(r.get("siege", ""))})):
		return false
	repo.battle_outcomes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["eff_min"]) < int(b["eff_min"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "formations"),
			["formation", "label", "frontage_m", "narrow_terrains", "narrow_width_m", "required_arms",
			"min_morale", "min_training", "centre_required", "attack_permille", "defence_permille",
			"flank_permille", "missile_permille", "change_progress", "disorder_days", "disorder_permille"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in row:
					if not key in ["formation", "label", "narrow_terrains", "required_arms"]:
						row[key] = int(row[key])
				repo.battle_formations[String(r["formation"])] = row):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "orders"),
			["kind", "label", "reserve_gold_per_1000", "morale_gain", "king_morale_bonus", "cooldown_days",
			"attack_permille", "defence_permille", "extra_supply_permille", "morale_decay_permille", "inspire_duration_days", "inspire_morale_decay_permille"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in row:
					if not key in ["kind", "label"]:
						row[key] = int(row[key])
				repo.battle_orders[String(r["kind"])] = row):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "behaviors"), ["task", "label", "legal_action"],
			func(r): repo.battle_behaviors[String(r["task"])] = r.duplicate()):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "tactics"),
			["tactic", "arm", "stance", "attack_permille", "defence_permille", "flanked_permille", "needs_open_side", "rest_days", "bold_lean"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in ["attack_permille", "defence_permille", "flanked_permille", "rest_days", "bold_lean"]:
					row[key] = int(row[key])
				row["needs_open_side"] = String(row["needs_open_side"]) == "1"
				repo.battle_tactics[String(r["tactic"])] = row):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "tactic_matchups"), ["tactic", "vs_tactic", "attack_permille"],
			func(r): repo.battle_tactic_matchups.get_or_add(String(r["tactic"]), {})[String(r["vs_tactic"])] = int(r["attack_permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "battle_events"),
			["event_id", "trigger", "art_key", "phase", "weight", "chance_permille", "cooldown_days", "threshold"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in ["weight", "chance_permille", "cooldown_days", "threshold"]:
					row[key] = int(row[key])
				repo.battle_events[String(row["event_id"])] = row):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "battle_event_choices"),
			["event_id", "choice_id", "label", "action", "gold", "morale", "power_permille", "duration_days",
			"effect", "amount", "score", "boldness", "martial", "compassion", "effects_text", "reason", "material", "material_units", "progress_loss", "risk_permille", "risk_text"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in ["gold", "morale", "power_permille", "duration_days", "amount", "score", "boldness", "martial", "compassion", "material_units", "progress_loss", "risk_permille"]:
					row[key] = int(row[key])
				repo.battle_event_choices.append(row)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "battle_stances"),
			["stance", "label", "defence_permille", "morale_decay_permille",
			"retreat_odds_permille", "retreats_on_contact"],
			func(r): repo.battle_stances[String(r["stance"])] = {"stance": String(r["stance"]), "label": String(r["label"]),
				"defence_permille": int(r["defence_permille"]),
				"morale_decay_permille": int(r["morale_decay_permille"]),
				"retreat_odds_permille": int(r["retreat_odds_permille"]),
				# its 3D piece's standing clip is map3d_animation's stance_<stance> row
				"retreats_on_contact": int(r["retreats_on_contact"]) == 1}):
		return false
	if not __load_war_rules(repo, dir):
		return false
	if duel_fates_error(repo.duel_fates) != "":
		DataRepository.last_error = duel_fates_error(repo.duel_fates)
		return false
	return true


## What rides, marches and fights goes by: the weather, the hazards, the couriers, what can be
## learned, a regiment's tasks, the sieges, the enemy's doctrines and the terms between two sides.
static func __load_war_rules(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(DataCsv.table_path(dir, "weather"), func(line: CsvLine) -> void:
			var kind := WeatherKind.of(line)
			repo.weather_kinds[kind.kind] = kind) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "weather_odds"), repo.add_weather_odds) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "hazard_kinds"), func(line: CsvLine) -> void:
			var kind := HazardKind.of(line)
			repo.hazard_kinds[kind.kind] = kind) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_mark_hazards"), func(line: CsvLine) -> void:
			var toll := MarkHazard.of(line)
			repo.war_mark_hazards[toll.type] = toll) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "courier_kinds"), func(line: CsvLine) -> void:
			var kind := CourierKind.of(line)
			repo.courier_kinds[kind.kind] = kind) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "intel_facts"), func(line: CsvLine) -> void:
			var fact := IntelFact.of(line)
			repo.intel_facts[fact.key] = fact) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "task_kinds"), func(line: CsvLine) -> void:
			var kind := TaskKind.of(line)
			repo.task_kinds[kind.kind] = kind) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "siege_tactics"), func(line: CsvLine) -> void:
			var works := TownWorks.of(line)
			repo.siege_tactics[works.works] = works) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "town_militia"), func(line: CsvLine) -> void:
			repo.town_militia.append(MilitiaRule.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "ai_doctrines"), func(line: CsvLine) -> void:
			var doctrine := AiDoctrine.of(line)
			repo.ai_doctrines[doctrine.role] = doctrine) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "prisoner_terms"), func(line: CsvLine) -> void:
			var term := PrisonerTerm.of(line)
			repo.prisoner_terms[term.kind] = term) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "parley_clauses"), func(line: CsvLine) -> void:
			var clause := ParleyClause.of(line)
			repo.parley_clauses[clause.clause] = clause) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "duel_fates"), func(line: CsvLine) -> void:
			repo.duel_fates.append(DuelFate.of(line)))


static func army_and_world(repo: DataRepository, dir: String) -> bool:
	if not __load_army(repo, dir) or not __load_war_room(repo, dir):
		return false
	repo.siege_entries.clear()
	if not repo.load_if_present(DataCsv.table_path(dir, "siege_entries"), ["group", "entry_share"],
			func(r): repo.siege_entries[String(r["group"])] = int(r["entry_share"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "unit_footprints"),
			["arm", "radius_m", "pitch_m", "width_m", "depth_m", "files", "ranks"],
			func(r):
				var row: Dictionary = r.duplicate()
				for key: String in ["radius_m", "pitch_m", "width_m", "depth_m", "files", "ranks"]:
					row[key] = int(r[key])
				repo.unit_footprints[String(r.arm)] = row):
		return false
	# unit_locomotion.csv: each arm's locomotion policy, read by
	# Map3DLocomotionPolicy.policy (the 3D map) as footprint.locomotion.
	var bad: Array[String] = []
	var seen: Dictionary = {}
	if not repo.load_if_present(DataCsv.table_path(dir, "unit_locomotion"), DataRepository.LOCOMOTION_COLUMNS,
			func(r):
				var arm := String(r.arm)
				var row := DataRepository.locomotion_row(r)
				if not repo.unit_footprints.has(arm) or seen.has(arm) or row.is_empty():
					bad.append(arm)
				else:
					seen[arm] = true
					repo.unit_footprints[arm].locomotion = row):
		return false
	if not bad.is_empty():
		DataRepository.last_error = "unit_locomotion.csv rows unknown, repeated or malformed: %s" % ", ".join(bad)
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_camp_blocked"), ["terrain"],
			func(r): repo.army_camp_blocked[String(r["terrain"])] = true):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_palette"), ["key", "color"],
			func(r): repo.war_palette[String(r["key"])] = Color(String(r["color"]))):
		return false
	if not DataCsv.read_lines(DataCsv.table_path(dir, "workshop_rates"), func(line: CsvLine) -> void:
			repo.workshop_rates.append(WorkshopRate.of(line))):
		return false
	repo.workshop_rates.sort_custom(func(a: WorkshopRate, b: WorkshopRate) -> bool:
		return a.rate_permille < b.rate_permille)
	if not repo.load_if_present(DataCsv.table_path(dir, "landmark_names"), ["kind", "pattern"],
			func(r):
				var k := String(r["kind"])
				if not repo.landmark_names.has(k):
					repo.landmark_names[k] = []
				(repo.landmark_names[k] as Array).append(String(r["pattern"]))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "terrain_palette"), ["key", "color"],
			func(r): repo.terrain_palette[r["key"]] = r["color"]):
		return false
	return true


## What a regiment stands on, eats, carries and shows. Of the bands, the first that is reached
## holds: the carried loads and the formations go up, the heights and the morale down.
static func __load_army(repo: DataRepository, dir: String) -> bool:
	var loaded := DataCsv.read_lines(DataCsv.table_path(dir, "army_terrain"), func(line: CsvLine) -> void:
			repo.army_terrain["%s|%s" % [line.text("terrain"), line.text("arm")]] = FightFactor.of(line)) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_town_defence"), func(line: CsvLine) -> void:
			repo.army_town_defence["%s|%s" % [line.text("works"), line.text("arm")]] = FightFactor.of(line)) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_height_supply"), func(line: CsvLine) -> void:
			repo.army_height_supply.append(HeightTier.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_morale_bands"), func(line: CsvLine) -> void:
			repo.army_morale_bands.append(MoraleBand.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_training_grades"), func(line: CsvLine) -> void:
			repo.army_training_grades.append(TrainingGrade.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_carry_loads"), func(line: CsvLine) -> void:
			repo.army_carry_loads.append(CarryLoad.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_formations"), func(line: CsvLine) -> void:
			repo.army_formations.append(PieceFormation.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_group_names"), func(line: CsvLine) -> void:
			repo.army_group_names.append(line.text("name"))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "army_orders"), func(line: CsvLine) -> void:
			repo.army_orders.append(MenuOrder.of(line)))
	repo.army_height_supply.sort_custom(func(a: HeightTier, b: HeightTier) -> bool: return a.min_height > b.min_height)
	repo.army_morale_bands.sort_custom(func(a: MoraleBand, b: MoraleBand) -> bool: return a.min_score > b.min_score)
	repo.army_carry_loads.sort_custom(func(a: CarryLoad, b: CarryLoad) -> bool: return a.days < b.days)
	repo.army_formations.sort_custom(func(a: PieceFormation, b: PieceFormation) -> bool:
		return a.min_fit_permille < b.min_fit_permille)
	return loaded


## What the WAR ROOM inks, and what its folio says of a regiment.
static func __load_war_room(repo: DataRepository, dir: String) -> bool:
	return DataCsv.read_lines(DataCsv.table_path(dir, "war_marks"), func(line: CsvLine) -> void:
			var mark := MarkKind.of(line)
			repo.war_marks[mark.type] = mark) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_plan_kinds"), func(line: CsvLine) -> void:
			var stroke := StrokeKind.of(line)
			repo.war_plan_kinds[stroke.kind] = stroke) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_works"), func(line: CsvLine) -> void:
			repo.war_works[line.text("good_code")] = WorksGood.of(line)) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_drills"), func(line: CsvLine) -> void:
			repo.war_drills.append(DrillKind.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_equipment"), func(line: CsvLine) -> void:
			repo.war_equipment.append(KitPiece.of(line))) \
		and DataCsv.read_lines(DataCsv.table_path(dir, "war_folio_sections"), func(line: CsvLine) -> void:
			repo.war_folio_sections.append(FolioSection.of(line)))


## Why the loser's fate cannot be drawn from `fates`, "" when it can.
static func duel_fates_error(fates: Array[DuelFate]) -> String:
	var total := 0
	for some in fates:
		total += some.weight
	return "" if total > 0 else "duel_fates.csv weights total 0"
