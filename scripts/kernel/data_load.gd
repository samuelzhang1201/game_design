class_name DataLoad
extends RefCounted
## DataRepository's tables loaded into it, in five steps that _load runs in
## order (court and story; the cards and the ground; laws and the LEDGER;
## intelligence and battle; the army and the world). Each reads its tables
## through DataRepository.load_if_present and its sinks, and returns false with
## DataRepository.last_error set when one fails.


static func court_and_story(repo: DataRepository, dir: String) -> bool:
	var trait_rows := DataCsv.parse_csv(DataCsv.table_path(dir, "character_traits"), ["trait_code"])
	if trait_rows.is_empty():
		return false
	for r in trait_rows:
		repo.traits[r["trait_code"]] = r
	var seat_rows := DataCsv.parse_csv(DataCsv.table_path(dir, "council_seats"), ["seat_code"])
	if seat_rows.is_empty():
		return false
	for r in seat_rows:
		repo.seats[r["seat_code"]] = r
	var court_rows := DataCsv.parse_csv(DataCsv.table_path(dir, "policy_actions_court_additions"), ["action_code"])
	if court_rows.is_empty():
		return false
	for r in court_rows:
		repo.actions[r["action_code"]] = r
	if not repo.load_if_present(DataCsv.table_path(dir, "policy_actions_domain"), ["action_code"],
			func(r): repo.actions[r["action_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "founding_council"), ["id", "display_name", "seat"],
			func(r): repo.founding.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "roles"), ["id", "display_name", "seat"],
			func(r): repo.roles.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "commanders"),
			["character_id", "realm_slot", "eligible", "unit_kinds", "portrait_key", "reserve_priority"],
			func(r): repo.commanders[r["character_id"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "recruitment"),
			["arm", "commoner_gold", "noble_gold", "commander_gold", "equipment_gold_per_element", "build_days", "requires_port"],
			func(r): repo.recruitment[r["arm"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "noble_quality"),
			["identity", "power_permille", "discipline_permille", "supply_permille", "wage_per_1000_per_month"],
			func(r): repo.noble_quality[r["identity"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "relationships"),
			["from_id", "to_id", "rel_type", "sentiment", "reason"],
			func(r): repo.relationships.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "world_rules"),
			["rule_code", "kind", "verdict"],
			func(r): repo.world_rules[r["rule_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "claim_types"), ["claim_type", "label"],
			func(r): repo.claim_types[r["claim_type"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "facts"),
			["fact_code", "kind", "subject", "claim_type", "text", "truth"],
			func(r): repo.facts.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "regions"), ["region_code", "label"],
			func(r): repo.regions[r["region_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "locations"),
			["location_code", "region_code", "label", "kind", "occupants"],
			func(r): repo.locations[r["location_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "templates"), ["key", "trait", "text"],
			func(r): repo.templates.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "action_signatures"),
			["action_code", "variant", "centralism", "militarism", "orthodoxy",
			"tax_incidence", "expansionism"],
			func(r): repo.signatures.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "events"),
			["event_id", "category", "trigger", "weight", "cooldown_ticks", "once",
			"voice", "title_key"],
			func(r): repo.events.append(r)):
		return false
	for row in repo.events:
		repo.events_by_id[row["event_id"]] = row
	if not repo.load_if_present(DataCsv.table_path(dir, "chapter_events"),
			["event_id", "category", "trigger", "weight", "cooldown_ticks", "once",
			"voice", "title_key"],
			func(r): repo.chapter_events.append(r)):
		return false
	for row in repo.chapter_events:
		repo.events_by_id[row["event_id"]] = row
	if not repo.load_if_present(DataCsv.table_path(dir, "maps"),
			["map_id", "label", "index_texture", "data_dir"],
			func(r): repo.maps[r["map_id"]] = r):
		return false
	# Event prose is DataRepository.authored, not generated: it comes from the story
	# documents alone; templates.csv holds no copy that could drift from them.
	repo.event_scenes_authored = StorySource.load_all_scenes()
	repo.event_scenes = repo.event_scenes_authored.duplicate()
	repo.event_titles = StorySource.load_all_titles()
	if not repo.load_if_present(DataCsv.table_path(dir, "event_choices"),
			["event_id", "choice_id", "label", "centralism", "militarism", "orthodoxy",
			"tax_incidence", "expansionism", "effects", "requires"],
			func(r): repo.event_choices.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "chapter_event_choices"),
			["event_id", "choice_id", "label", "centralism", "militarism", "orthodoxy",
			"tax_incidence", "expansionism", "effects", "requires"],
			func(r): repo.chapter_event_choices.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "chapter_branches"),
			["branch_id", "order", "requires", "event_id", "ticks"],
			func(r): (repo.chapter_branches.get_or_add(r["branch_id"], []) as Array).append(r)):
		return false
	for id: String in repo.chapter_branches:
		(repo.chapter_branches[id] as Array).sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool: return int(a["order"]) < int(b["order"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "chapter_arcs"),
			["arc_id", "order", "outcome", "requires", "from_tick", "run_months", "reason"],
			func(r): repo.chapter_arcs.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "faction_escalation"),
			["stage", "stage_code", "label", "min_faction_power", "min_ticks_at_stage",
			"visible_without_spymaster", "admin_capacity",
			"dues_withheld_permille", "summons", "lays_decrees_aside", "escalates_to", "deescalates_to"],
			func(r): repo.faction_stages[r["stage_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "concerns"), ["metric", "seat", "way", "line", "unit", "warn",
			"from_tick", "to_tick", "by_tick", "requires", "told"], func(r): repo.concerns.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "factions"),
			["faction_id", "label", "leader", "stage_cap", "enforced_by", "bargain_after"],
			func(r): repo.factions[r["faction_id"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "faction_leverage"), ["faction_id", "requires", "power", "label"],
			func(r): repo.faction_leverage.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "faction_demands"), ["faction_id", "unmet", "law", "value"],
			func(r): repo.faction_demands.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "faction_beats"), ["faction_id", "stage", "branch", "from_tick", "to_tick", "secret"],
			func(r): repo.faction_beats.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "world_schema"),
			["path", "type", "good_direction", "llm_cap"],
			func(r): repo.world_schema.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "metric_polarity"), ["metric", "good_direction"],
			func(r): repo.metric_polarity[r["metric"]] = int(float(r["good_direction"]))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "order_costs"), ["action_code", "cost", "always"],
			func(r): repo.order_costs[r["action_code"]] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "summons_answers"),
			["min_score", "answer", "delay_days", "men_permille"],
			func(r): repo.summons_answers.append({"min_score": int(r["min_score"]), "answer": String(r["answer"]),
				"delay_days": int(r["delay_days"]), "men_permille": int(r["men_permille"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "standing_bands"),
			["band", "min_standing", "seed", "toll_permille"],
			func(r): repo.standing_bands.append({"band": String(r["band"]), "min_standing": int(r["min_standing"]),
				"seed": int(r["seed"]), "toll_permille": int(r["toll_permille"])})):
		return false
	return true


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
	if not repo.load_if_present(DataCsv.table_path(dir, "talk_poses"),
			["pose", "falls_back_to", "shift_x_px", "shift_y_px"],
			func(r): repo.talk_poses[String(r["pose"])] = {"falls_back_to": String(r["falls_back_to"]),
				"shift": Vector2(float(r["shift_x_px"]), float(r["shift_y_px"]))}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "talk_pose_bands"), ["pose", "min_change", "max_change"],
			func(r): repo.talk_pose_bands.append({"pose": String(r["pose"]),
				"min_change": int(r["min_change"]), "max_change": int(r["max_change"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "talk_pose_traits"), ["trait_code", "pose", "becomes"],
			func(r): repo.talk_pose_traits.append({"trait_code": String(r["trait_code"]),
				"pose": String(r["pose"]), "becomes": String(r["becomes"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "goods_palette"), ["tag", "color"],
			func(r): repo.goods_palette[String(r["tag"])] = String(r["color"])):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "goods_economy"),
			["good_code", "pool", "price_gold", "growth_permille"],
			func(r): repo.goods_economy[String(r["good_code"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "goods_economy_defaults"),
			["tag", "pool", "price_gold", "growth_permille"],
			func(r): repo.goods_economy_defaults[String(r["tag"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "manor_buildings"),
			["building_code", "label", "cost_gold", "civil_cost", "build_days", "tax_bonus", "output_bonus",
			"defence_bonus", "church_bonus", "gold_per_tick", "grain_per_tick",
			"contentment_per_tick", "unrest_per_tick", "produce_good", "produce_units"],
			func(r): repo.manor_buildings[String(r["building_code"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "manor_focus"),
			["focus_code", "label", "good_code", "biomes", "coast", "yield_per_1000",
			"switch_cost_gold", "transition_ticks"],
			func(r): repo.manor_focus[String(r["focus_code"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "manor_estates"),
			["focus_code", "tier", "min_people"],
			func(r): repo.manor_estates.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_settlements"),
			["group", "dot_px", "ring_px", "line_px", "color", "max_view_m"],
			func(r): repo.map3d_settlements[String(r["group"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path("res://data", "map3d_aprons"),
			["kind", "margin_m", "lift_px", "grid_n"],
			func(r): repo.map3d_aprons[String(r["kind"])] = r):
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
	if not repo.load_if_present(DataCsv.table_path(dir, "army_terrain"), ["terrain", "arm", "defend_permille", "attack_permille"],
			func(r): repo.army_terrain["%s|%s" % [r["terrain"], r["arm"]]] = {
				"defend": int(r["defend_permille"]), "attack": int(r["attack_permille"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_town_reach"), ["group", "reach_km"],
			func(r): repo.army_town_reach[String(r["group"])] = float(r["reach_km"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_marks"), ["type", "glyph", "layer", "note"],
			func(r): repo.war_marks[String(r["type"])] = {"type": String(r["type"]), "glyph": String(r["glyph"]), "layer": String(r["layer"]),
				"note": String(r["note"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_plan_kinds"), ["kind", "label", "tool_key", "gesture", "head", "teeth",
			"pen", "name_default", "cut"],
			func(r): repo.war_plan_kinds[String(r["kind"])] = {"label": String(r["label"]), "tool_key": String(r["tool_key"]),
				"gesture": String(r["gesture"]), "head": String(r["head"]) == "1", "teeth": String(r["teeth"]) == "1",
				"pen": String(r["pen"]) == "1", "name_default": String(r["name_default"]), "cut": int(r["cut"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_mark_hazards"), ["type", "reach_km", "supply_loss_permille"],
			func(r): repo.war_mark_hazards[String(r["type"])] = {"reach_km": float(r["reach_km"]),
				"permille": int(r["supply_loss_permille"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_works"), ["good_code", "family", "glyph"],
			func(r): repo.war_works[String(r["good_code"])] = {"family": String(r["family"]), "glyph": String(r["glyph"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "hazard_kinds"), ["kind", "label", "months", "public", "wounds_permille",
			"morale", "supply_loss_permille", "pace_permille", "ink", "yield_permille", "goods", "unrest", "contentment"],
			func(r): repo.hazard_kinds[String(r["kind"])] = {"kind": String(r["kind"]), "label": String(r["label"]), "months": int(r["months"]),
				"public": String(r["public"]) == "1", "wounds_permille": int(r["wounds_permille"]),
				"morale": int(r["morale"]), "supply_loss_permille": int(r["supply_loss_permille"]),
				"pace_permille": int(r["pace_permille"]), "ink": String(r["ink"]),
				"yield_permille": int(r["yield_permille"]), "goods": Array(String(r["goods"]).split("|", false)),
				"unrest": float(r["unrest"]), "contentment": float(r["contentment"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_town_defence"), ["works", "arm", "defend_permille", "attack_permille"],
			func(r): repo.army_town_defence["%s|%s" % [r["works"], r["arm"]]] = {
				"defend": int(r["defend_permille"]), "attack": int(r["attack_permille"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_ground_speed"), ["key", "permille"],
			func(r): repo.army_ground_speed[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_matchups"), ["arm", "vs_arm", "attack_permille", "defense_permille"],
			repo.add_matchup):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_training_grades"), ["above", "label"],
			func(r): repo.army_training_grades.append({"above": int(r["above"]), "label": String(r["label"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_speed"), ["arm", "km_per_day"],
			func(r): repo.army_speed[String(r["arm"])] = int(r["km_per_day"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "courier_kinds"), ["kind", "speed_permille", "fee_gold", "offered"],
			func(r): repo.courier_kinds[String(r["kind"])] = {"speed_permille": int(r["speed_permille"]),
				"fee_gold": int(r["fee_gold"]), "offered": int(r["offered"]) == 1}):
		return false
	return true


static func laws_and_ledger(repo: DataRepository, dir: String) -> bool:
	if not repo.load_if_present(DataCsv.table_path(dir, "laws"), ["law_code", "tab", "group", "label", "kind", "values", "default",
			"scope", "gold_cost", "cooldown_ticks", "cost_ops"], repo.add_law):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "law_effects"), ["law_code", "value", "channel", "target", "amount",
			"timing", "share", "reason"], func(r): repo.law_effects.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "development_axes"), ["axis", "tier", "min_score", "hysteresis",
			"label"], func(r): repo.development_axes.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "development_tier_effects"), ["axis", "tier", "channel", "target",
			"amount", "timing", "reason"], func(r): repo.development_tier_effects.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "honour_bound_options"), ["law_code", "value", "notes"],
			func(r): repo.honour_bound_options[String(r["law_code"])] = repo.honour_bound_options.get(String(r["law_code"]), []) + [String(r["value"])]):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_lenses"), ["lens", "label"],
			func(r): repo.ledger_lenses.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_clusters"), ["cluster", "label", "colour", "x", "y", "z", "lens"],
			func(r): repo.ledger_clusters.append({"cluster": String(r["cluster"]), "label": String(r["label"]),
				"colour": String(r["colour"]), "lens": String(r["lens"]),
				"at": Vector3(float(r["x"]), float(r["y"]), float(r["z"]))})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_static_nodes"), ["node_id", "type_id", "label", "note"],
			func(r): repo.ledger_static_nodes.append({"node_id": String(r["node_id"]), "type_id": String(r["type_id"]),
				"label": String(r["label"]), "note": String(r["note"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_static_links"), ["link_id", "from", "to", "flow", "note"],
			func(r): repo.ledger_static_links.append({"link_id": String(r["link_id"]), "from": String(r["from"]),
				"to": String(r["to"]), "flow": -1 if String(r["flow"]).strip_edges() == "" else int(r["flow"]),
				"note": String(r["note"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_object_types"),
			["type_id", "layer", "lenses", "label", "icon", "x", "z", "instances", "status", "milestone",
				"cluster", "fold_to", "star"],
			func(r): repo.ledger_types.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_link_types"),
			["link_id", "from_type", "to_type", "verb", "lenses", "status", "resolver",
				"governor_seat", "governor_kind", "milestone", "planned_note", "look"],
			func(r): repo.ledger_links.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_actions"),
			["target", "action_code", "label", "params", "needs_map"],
			func(r): repo.ledger_actions.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_loops"), ["loop_id", "links", "kind", "running", "label"],
			func(r): repo.ledger_loops.append(r)):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_palette"), ["key", "color"],
			func(r): repo.ledger_palette[String(r["key"])] = Color(String(r["color"]))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "ledger_governance"),
			["flow_type", "seat", "skill", "base_permille", "skill_mid", "skill_step_permille", "min_permille",
				"max_permille", "label", "books", "ledger_type"],
			func(r): repo.ledger_governance[String(r["flow_type"])] = {"flow_type": String(r["flow_type"]), "seat": String(r["seat"]),
				"skill": String(r["skill"]), "base_permille": int(r["base_permille"]),
				"skill_mid": int(r["skill_mid"]), "skill_step_permille": int(r["skill_step_permille"]),
				"min_permille": int(r["min_permille"]), "max_permille": int(r["max_permille"]),
				"label": String(r["label"]), "books": String(r["books"]) != "0",
				"ledger_type": String(r["flow_type"]) if String(r["ledger_type"]) == "" \
					else String(r["ledger_type"])}):
		return false
	return true


static func intel_and_battle(repo: DataRepository, dir: String) -> bool:
	if not repo.load_if_present(DataCsv.table_path(dir, "courier_art"), ["kind", "size"],
			func(r): repo.courier_art[String(r["kind"])] = r):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "road_speed"), ["key", "permille"],
			func(r): repo.road_speed[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "weather"), ["kind", "speed_permille", "icon", "label"],
			func(r): repo.weather_kinds[String(r["kind"])] = {"kind": String(r["kind"]), "speed_permille": int(r["speed_permille"]),
				"icon": String(r["icon"]), "label": String(r["label"]),
				"road_words": String(r.get("road_words", "")),
				"overcast": float(r.get("overcast", 0)), "wet": float(r.get("wet", 0)),
				"mud": float(r.get("mud", 0)), "snow": float(r.get("snow", 0)),
				"rainfall": float(r.get("rainfall", 0)), "snowfall": float(r.get("snowfall", 0)),
				"gust": float(r.get("gust", 0))}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "weather_odds"), ["season", "tier"], repo.add_weather_odds):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "intel_facts"), ["key", "label", "round_to", "tiers"],
			func(r): repo.intel_facts[String(r["key"])] = {"key": String(r["key"]), "label": String(r["label"]),
				"round_to": maxi(1, int(r["round_to"])),
				"tiers": String(r["tiers"]).split("|", false)}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "spy_difficulty"), ["key", "permille"],
			func(r): repo.spy_difficulty[String(r["key"])] = int(r["permille"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_orders"), ["action_code", "label", "hint"],
			func(r): repo.army_orders.append({"action_code": String(r["action_code"]),
				"label": String(r["label"]), "hint": String(r["hint"]),
				"params": DataRepository.order_params(String(r.get("params", "")))})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "event_presenters"), ["key", "seat"],
			func(r): repo.event_presenters[String(r["key"])] = String(r["seat"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_carry_loads"), ["days", "pace_permille", "label"],
			func(r): repo.army_carry_loads.append({"days": int(r["days"]),
				"pace_permille": int(r["pace_permille"]), "label": String(r["label"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_group_names"), ["name"],
			func(r): repo.army_group_names.append(String(r["name"]))):
		return false
	repo.army_carry_loads.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["days"]) < int(b["days"]))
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
	if not repo.load_if_present(DataCsv.table_path(dir, "prisoner_terms"),
			["kind", "label", "family_opinion", "reason", "base_gold", "wealth_gold_per_point", "unnamed_wealth"],
			func(r):
				var row: Dictionary = r.duplicate()
				for field: String in ["family_opinion", "base_gold", "wealth_gold_per_point", "unnamed_wealth"]:
					row[field] = int(row[field])
				repo.prisoner_terms[String(row["kind"])] = row):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "parley_clauses"),
			["clause", "label", "law", "scope", "policy_map"],
			func(r): repo.parley_clauses[String(r["clause"])] = r.duplicate()):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "duel_fates"), ["fate", "weight"],
			func(r): repo.duel_fates.append({"fate": String(r["fate"]), "weight": int(r["weight"])})):
		return false
	if duel_fates_error(repo.duel_fates) != "":
		DataRepository.last_error = duel_fates_error(repo.duel_fates)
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
	if not repo.load_if_present(DataCsv.table_path(dir, "ai_doctrines"),
			["role", "greed_permille", "caution_permille", "dist_cost", "engage_odds_permille",
			"retreat_morale", "town_bonus", "target_kinds", "leave_after_days", "hold_days", "garrison_permille"] + DataRepository.SIEGE_DOCTRINE,
			func(r):
				var row := {"greed_permille": int(r["greed_permille"]),
					"caution_permille": int(r["caution_permille"]), "dist_cost": int(r["dist_cost"]),
					"engage_odds_permille": int(r["engage_odds_permille"]),
					"retreat_morale": int(r["retreat_morale"]), "town_bonus": int(r["town_bonus"]),
					"target_kinds": Array(String(r["target_kinds"]).split("|", false)),
					"leave_after_days": int(r["leave_after_days"]),
					"hold_days": int(r["hold_days"]), "garrison_permille": int(r["garrison_permille"])}
				for k: String in DataRepository.SIEGE_DOCTRINE:
					row[k] = int(r[k])
				repo.ai_doctrines[String(r["role"])] = row):
		return false
	return true


static func army_and_world(repo: DataRepository, dir: String) -> bool:
	repo.town_militia.clear()
	if not repo.load_if_present(DataCsv.table_path(dir, "town_militia"), ["works", "arm", "men_permille", "men_cap"],
			func(r): repo.town_militia.append({"works": String(r["works"]), "arm": String(r["arm"]),
				"men_permille": int(r["men_permille"]), "men_cap": int(r["men_cap"])})):
		return false
	repo.siege_tactics.clear()
	if not repo.load_if_present(DataCsv.table_path(dir, "siege_tactics"), ["works", "stores_days", "bombard_damage"],
			func(r): repo.siege_tactics[String(r["works"])] = {"stores_days": int(r["stores_days"]),
				"bombard_damage": int(r["bombard_damage"])}):
		return false
	repo.siege_entries.clear()
	if not repo.load_if_present(DataCsv.table_path(dir, "siege_entries"), ["group", "entry_share"],
			func(r): repo.siege_entries[String(r["group"])] = int(r["entry_share"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_formations"), ["figures", "min_fit_permille", "slots"],
			func(r):
				var slots: Array = []
				for part: String in String(r["slots"]).split("|"):
					var xy := part.split(":")
					slots.append(Vector2(float(xy[0]), float(xy[1])))
				repo.army_formations.append({"figures": int(r["figures"]),
					"min_fit_permille": int(r["min_fit_permille"]), "slots": slots})):
		return false
	repo.army_formations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["min_fit_permille"]) < int(b["min_fit_permille"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "army_split"), ["arm", "start_ring", "code_word", "label_word", "pooled"],
			func(r): repo.army_split.append({"arm": String(r["arm"]), "start_ring": int(r["start_ring"]),
				"code_word": String(r["code_word"]), "label_word": String(r["label_word"]),
				"pooled": String(r["pooled"]) == "1"})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_scouting"), ["arm", "scout_km", "arc_deg"],
			func(r): repo.army_scouting[String(r["arm"])] = {"scout_km": int(r["scout_km"]), "arc_deg": int(r["arc_deg"])}):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "task_kinds"),
			["kind", "label", "needs_target", "default_encounter", "allowed_encounters"],
			func(r): repo.task_kinds[String(r["kind"])] = {"kind": String(r["kind"]), "label": String(r["label"]),
				"needs_target": String(r["needs_target"]) == "1",
				"default_encounter": String(r["default_encounter"]),
				"allowed_encounters": String(r["allowed_encounters"]).split("|"),
				# law:value:limit tokens joined by |: a received law at that value limits the kind,
				# worded locale order.limit.<limit>
				"law_limits": Array(String(r.get("law_limits", "")).split("|", false)).map(
					func(t: String) -> Array: return Array(t.split(":")))}):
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
	if not repo.load_if_present(DataCsv.table_path(dir, "army_clearance"), ["arm", "clear_m"],
			func(r): repo.army_clearance[String(r["arm"])] = int(r["clear_m"])):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_camp_blocked"), ["terrain"],
			func(r): repo.army_camp_blocked[String(r["terrain"])] = true):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_palette"), ["key", "color"],
			func(r): repo.war_palette[String(r["key"])] = Color(String(r["color"]))):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_drills"), ["key", "clip", "label", "arms"],
			func(r): repo.war_drills.append({"key": String(r["key"]), "clip": String(r["clip"]),
				"label": String(r["label"]), "arms": PackedStringArray(String(r["arms"]).split("|", false))})):
		return false
	# repo.war_equipment.csv: one row per piece of kit the folio's exploded view names;
	# part = the object's name in assets/3D/units/<arm>/<arm>_parts.glb; note is
	# SHOWN to the player, so it is a plain description, never empty, never a design note.
	if not repo.load_if_present(DataCsv.table_path(dir, "war_equipment"), ["arm", "part", "label", "note"],
			func(r): repo.war_equipment.append({"arm": String(r["arm"]), "part": String(r["part"]),
				"label": String(r["label"]), "note": String(r["note"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "war_folio_sections"), ["key", "label"],
			func(r): repo.war_folio_sections.append({"key": String(r["key"]), "label": String(r["label"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "army_height_supply"), ["tier", "min_height", "supply_permille"],
			func(r): repo.army_height_supply.append({"tier": String(r["tier"]),
				"min_height": int(r["min_height"]), "supply_permille": int(r["supply_permille"])})):
		return false
	repo.army_height_supply.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["min_height"]) > int(b["min_height"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "army_morale_bands"), ["min_score", "band"],
			func(r): repo.army_morale_bands.append({"min_score": int(r["min_score"]), "band": String(r["band"])})):
		return false
	repo.army_morale_bands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["min_score"]) > int(b["min_score"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "workshop_rates"), ["rate_permille", "word", "ledger_label"],
			func(r): repo.workshop_rates.append({"rate_permille": int(r["rate_permille"]), "word": String(r["word"]),
				"ledger_label": String(r["ledger_label"])})):
		return false
	repo.workshop_rates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["rate_permille"]) < int(b["rate_permille"]))
	if not repo.load_if_present(DataCsv.table_path(dir, "building_inputs"), ["building_code", "good_code", "units"],
			func(r):
				var code := String(r["building_code"])
				if not repo.building_inputs.has(code):
					repo.building_inputs[code] = []
				(repo.building_inputs[code] as Array).append({"good": String(r["good_code"]), "units": int(r["units"])})):
		return false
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
	return __opening(repo, dir)


## The opening's tables: its shots, their camera paths, layers and pushes
## (data/screens/opening), and the fields its map shots are staged on
## (data/battle/staged_fields.csv).
static func __opening(repo: DataRepository, dir: String) -> bool:
	if not __opening_layers(repo, dir):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "opening_shots"),
			["shot", "kind", "field", "hour", "weather", "seconds", "fade_in_s", "fade_out_s"],
			func(r): repo.opening_shots.append({"shot": String(r["shot"]), "kind": String(r["kind"]),
				"field": String(r["field"]), "hour": float(r["hour"]), "weather": String(r["weather"]),
				"seconds": float(r["seconds"]),
				"fade_in_s": float(r["fade_in_s"]), "fade_out_s": float(r["fade_out_s"])})):
		return false
	if not repo.load_if_present(DataCsv.table_path(dir, "opening_camera"),
			["shot", "at_s", "along_m", "across_m", "distance_m", "yaw_deg", "tilt_deg"],
			func(r): repo.opening_camera.append({"shot": String(r["shot"]), "at_s": float(r["at_s"]),
				"along_m": float(r["along_m"]), "across_m": float(r["across_m"]),
				"distance_m": float(r["distance_m"]), "yaw_deg": float(r["yaw_deg"]),
				"tilt_deg": float(r["tilt_deg"])})):
		return false
	return repo.load_if_present(DataCsv.table_path(dir, "staged_fields"), ["field", "side", "arm", "units"],
		func(r): repo.staged_fields.append({"field": String(r["field"]), "side": String(r["side"]),
			"arm": String(r["arm"]), "units": int(r["units"])}))


## The layers and the pushes of the opening's layered shots.
static func __opening_layers(repo: DataRepository, dir: String) -> bool:
	if not repo.load_if_present(DataCsv.table_path(dir, "opening_layers"),
			["shot", "layer", "kind", "art", "depth", "x", "y", "w", "h", "amount", "colour"],
			func(r): repo.opening_layers.append({"shot": String(r["shot"]), "layer": String(r["layer"]),
				"kind": String(r["kind"]), "art": String(r["art"]), "depth": float(r["depth"]),
				"x": float(r["x"]), "y": float(r["y"]), "w": float(r["w"]), "h": float(r["h"]),
				"amount": float(r["amount"]), "colour": String(r["colour"])})):
		return false
	return repo.load_if_present(DataCsv.table_path(dir, "opening_push"), ["shot", "at_s", "focus_x", "focus_y", "zoom"],
		func(r): repo.opening_push.append({"shot": String(r["shot"]), "at_s": float(r["at_s"]),
			"focus_x": float(r["focus_x"]), "focus_y": float(r["focus_y"]), "zoom": float(r["zoom"])}))


## Why duel_fates.csv cannot be drawn from, "" when it can: every fate known, no weight
## below 0, and the weights total more than 0 (BattleParley draws over them).
static func duel_fates_error(rows: Array) -> String:
	var total := 0
	for row: Dictionary in rows:
		if not String(row["fate"]) in ["unhorsed", "wounded", "captured", "killed"] or int(row["weight"]) < 0:
			return "duel_fates.csv row unknown or negative: %s" % String(row["fate"])
		total += int(row["weight"])
	return "" if total > 0 else "duel_fates.csv weights total 0"
