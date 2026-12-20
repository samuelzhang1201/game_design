extends GutTest
## The kernel hands over messages, never words (docs/design/I18N.md):
## nothing under scripts/kernel/ looks a translation up, and ActionSystem's
## validators return a Msg — never a sentence of their own. A sentence from a
## source not moved to keys yet goes through Msg.legacy, where it can be found.

const ENGINE_DIR := "res://scripts/kernel"
const ACTIONS := "res://scripts/kernel/action_system.gd"


## The line with its comment cut off; "" for a comment-only line.
static func _code_of(line: String) -> String:
	var s := line.strip_edges()
	if s.begins_with("#"):
		return ""
	var hash_at := line.find("#")
	return line if hash_at < 0 else line.substr(0, hash_at)


func test_the_engine_translates_nothing() -> void:
	var re := RegEx.create_from_string("\\btr(_n)?\\(|\\bTranslationServer\\b|\\batr(_n)?\\(")
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not f.ends_with(".gd"):
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			if re.search(_code_of(line)) != null:
				offences.append("%s:%d" % [f, n])
	assert_eq(offences, [], "only scripts/ui/ turns a message into words")


## The validators are validate, validate_place, every validate_* (ActionValidators'),
## the place refusal, the request replays and the prisoner commands' checks.
static func _is_validator(name: String) -> bool:
	return name.begins_with("validate") or name.begins_with("_validate") or name in ["_place_refusal", "place_refusal"] \
		or name.ends_with("_replay") or name == "_prisoner_action"


func test_the_validators_return_no_sentence() -> void:
	var func_re := RegEx.create_from_string("^(?:static\\s+)?func\\s+(\\w+)")
	# a sentence (a literal with a space in it) returned, or set as an "error"
	var re := RegEx.create_from_string("return\\s+\"[^\"]* [^\"]*\"|\"error\"\\]?\\s*[:=]\\s*\"[^\"]* [^\"]*\"")
	var offences: Array = []
	var seen: Array = []
	var current := ""
	for path: String in [ACTIONS, ENGINE_DIR + "/action_validators.gd"]:
		var n := 0
		for line: String in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var m := func_re.search(line)
			if m != null:
				current = m.get_string(1)
				if _is_validator(current):
					seen.append(current)
			if _is_validator(current) and re.search(_code_of(line)) != null:
				offences.append("%s:%d  %s" % [path.get_file(), n, line.strip_edges()])
	assert_has(seen, "validate")
	assert_gt(seen.size(), 10, "the scan finds the validators")
	assert_eq(offences, [], "a validator returns Msg.make(key, params) or Msg.legacy(text)")


## The refusals moved to keys outside ActionSystem (I18N.md §9, steps 15a to
## 15c; an assembly's pause, 19d), by file and function: none returns a sentence or sets one as a
## "reason" or an "error".
const MOVED := {
	"battle_task_system.gd": ["_format_error", "_refusal", "refusal_of"],
	"battle_formation.gd": ["refusal"],
	"battle_orders.gd": ["refusal", "preview"],
	"map_manors.gd": ["purchase_kind"],
	"manor_buildings.gd": ["building_blocked"],
	"supply_lines.gd": ["eligibility", "march_eligibility", "mark_ahead"],
	"recruitment_system.gd": ["normalize", "replay", "quote", "_progress_refusal"],
	"military_roster.gd": ["composition", "capacity_error"],
	"military_commanders.gd": ["candidate_error"],
	"military_population.gd": ["service_refusal"],
	"law_system.gd": ["prisoner_refusal"],
	"prisoner_disposition.gd": ["propose", "respond", "settle", "valuation_of", "_pay", "normalize", "inspect"],
	"prisoner_communications.gd": ["_capital", "_send"],
}

func test_the_moved_refusals_return_no_sentence() -> void:
	var func_re := RegEx.create_from_string("^(?:static\\s+)?func\\s+(\\w+)")
	var re := RegEx.create_from_string("return\\s+\"[^\"]* [^\"]*\"|\\bwhy\\s*=\\s*\"[^\"]* [^\"]*\"|\"(reason|error)\"\\s*:\\s*\"[^\"]* [^\"]*\"")
	var offences: Array = []
	for file: String in MOVED:
		var seen: Array = []
		var current := ""
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + file).split("\n"):
			n += 1
			var m := func_re.search(line)
			if m != null:
				current = m.get_string(1)
				if current in MOVED[file]:
					seen.append(current)
			if current in MOVED[file] and re.search(_code_of(line)) != null:
				offences.append("%s:%d  %s" % [file, n, line.strip_edges()])
		assert_eq(seen, MOVED[file], "%s declares the moved functions" % file)
	assert_eq(offences, [], "a moved refusal returns Msg.make(key, params)")


## After step 15 no kernel source hands over a sentence as legacy.text of its
## own: Msg.legacy wraps only a value that may still be a String — one an older
## save stored, or one from a source a later step moves (WorldLedger, the
## saved promise reasons) — so every call stands on a line that tests for it.
func test_legacy_wraps_only_a_string_it_tested_for() -> void:
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not f.ends_with(".gd") or f == "msg.gd":
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			var code := _code_of(line)
			if code.contains("Msg.legacy(") and not (code.contains(" is String") or code.contains("Msg.is_message(")):
				offences.append("%s:%d  %s" % [f, n, line.strip_edges()])
	assert_eq(offences, [], "Msg.legacy wraps only a value tested to be a String (I18N.md §9, step 15)")


## An opinion or attribute change's reason is a message (I18N.md §9, step 16),
## and so is a manor's or a province's move (step 17), a world ledger
## change (step 18), an army group's or a development axis's change (step
## 19a), a regiment's personnel or command change (step 19b) and a unit task's
## transition (step 19d): no call in the kernel
## hands one a sentence of its own.
func test_opinion_and_attribute_reasons_are_never_sentences() -> void:
	var sentence := RegEx.create_from_string("\"[^\"\\n]*\"")   # each string literal, left to right
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not f.ends_with(".gd"):
			continue
		var lines := PackedStringArray()
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			lines.append(_code_of(line))
		var code := "\n".join(lines)
		for call: String in ["change_opinion(", "change_attribute(", "set_owner(", "annex(", "start_work(", "rush_work(", "demolish(", "set_focus(", "WorldLedger.apply(", "WorldLedger.set_enum(", "ArmyGroups.form(", "ArmyGroups.disband(", "ArmyGroups.leave(", "leave(repo, state, c,", "_log(repo, state, id,", "DevelopmentSystem.move(", "MilitaryRoster.mobilize(", "MilitaryRoster.transition(", "MilitaryRoster.transfer_units(", "MilitaryRoster.activate(", "assign_commander(", "Commanders.assign(", "clear_unfit(", ".vacate(", "_transition(state, record,", "_transition(state, previous,", "_note(state, task,", "_revise(state,"]:
			var at := code.find(call)
			while at >= 0:
				var depth := 0
				var i := at + call.length() - 1
				while i < code.length():
					var ch := code[i]
					if ch == "(":
						depth += 1
					elif ch == ")":
						depth -= 1
						if depth == 0:
							break
					i += 1
				var args := code.substr(at, i - at + 1)
				var made := args.find("Msg.make(")
				var bare := args if made < 0 else args.left(made)   # a message's params may hold words
				if not args.begins_with("change_opinion(delta: int") and not args.begins_with("change_attribute(name: String") \
						and sentence.search_all(bare).any(func(m: RegExMatch) -> bool: return m.get_string().contains(" ")):
					offences.append("%s: %s" % [f, args.strip_edges().left(80)])
				at = code.find(call, i)
	assert_eq(offences, [], "a reason is Msg.make(\"opinion.reason.<what>\", params)")


## A LEDGER node's name is a message or a data table's label (I18N.md §9, step
## 21, #547): LedgerResolvers._label_of_raw returns no sentence of its own — no
## string literal with a space, no "%"-format, no words joined with "+".
func test_ledger_labels_are_never_sentences() -> void:
	var offences: Array = []
	var inside := false
	var n := 0
	for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/ledger_resolvers.gd").split("\n"):
		n += 1
		if line.begins_with("static func ") or line.begins_with("func "):
			inside = line.contains("_label_of_raw(")
			continue
		var code := _code_of(line)
		if inside and code.contains("return") and (RegEx.create_from_string("\"[A-Za-z][^\"]* [^\"]*\"").search(code) != null \
				or code.contains("\" %") or code.contains("\" +") or code.contains("+ \"")):
			offences.append("ledger_resolvers.gd:%d  %s" % [n, line.strip_edges()])
	assert_eq(offences, [], "a ledger label is Msg.make(\"ledger.label.<what>\", params) or a data label")


## A letter's title and a fact's label are messages (I18N.md §9, step 20a),
## and so is a fact's text (step 20b): no MissiveLog.make (its 5th argument),
## MissiveLog.words (its 2nd and 3rd) or exact / span (its 2nd) in the kernel
## hands over a sentence of its own: a string literal
## with a space, or a "%"-format. A data table's label is a variable, so it passes.
func test_letter_titles_and_labels_are_never_sentences() -> void:
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not f.ends_with(".gd") or f == "missive_log.gd":
			continue
		var lines := PackedStringArray()
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			lines.append(_code_of(line))
		var code := "\n".join(lines)
		for call: String in ["MissiveLog.make(", "MissiveLog.words(", "MissiveLog.exact(", "MissiveLog.span(", "_fact(", "_sighting_letter("]:
			var which := 4 if call == "MissiveLog.make(" else (5 if call == "_sighting_letter(" else 1)
			var at := code.find(call)
			while at >= 0:
				var args := _args_of(code, at + call.length())
				# a fact's text (MissiveLog.words' 3rd argument) too, since step 20b
				var checked: Array = [which, 2] if call == "MissiveLog.words(" else [which]
				for k: int in checked:
					if args.size() <= k:
						continue
					var arg := String(args[k]).strip_edges()
					# letter_words builds a letter.battle.* message (step 20c)
					if not arg.begins_with("Msg.make(") and not arg.begins_with("letter_words(") \
							and ((arg.begins_with("\"") and arg.contains(" ")) or arg.contains("\" %") or arg.contains("\" +")):
						offences.append("%s: %s" % [f, arg.left(80)])
				at = code.find(call, at + call.length())
	assert_eq(offences, [], "a letter's title or label is Msg.make(\"letter.title|label.<what>\", params)")


## The top-level arguments of the call whose "(" ends just before `from`.
static func _args_of(code: String, from: int) -> Array:
	var out: Array = []
	var depth := 0
	var start := from
	var quoted := false
	var i := from
	while i < code.length():
		var ch := code[i]
		if ch == "\"":
			quoted = not quoted
		elif not quoted:
			if ch in "([{":
				depth += 1
			elif ch in ")]}":
				if depth == 0:
					out.append(code.substr(start, i - start))
					return out
				depth -= 1
			elif ch == "," and depth == 0:
				out.append(code.substr(start, i - start))
				start = i + 1
		i += 1
	return out


## The map's cards are messages (I18N.md §9, step 21a; the LEDGER's cards since
## 21d): MapObjects and LedgerCards build no sentence of their own — no
## "%"-format or "{…}" string holding words. A card field's name
## (fact_card_sections.csv's key), a data label and a data row's fallback stand
## as they are.
const CARD_BUILDERS := ["map_objects.gd", "map_cards.gd", "map_regiments.gd", "ledger_cards.gd"]


func test_map_cards_build_no_sentences() -> void:
	var words := RegEx.create_from_string("\"([^\"]*)\"")
	var two_words := RegEx.create_from_string("[A-Za-z]{2,} [A-Za-z]{2,}")
	var offences: Array = []
	for f: String in CARD_BUILDERS:
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			for m: RegExMatch in words.search_all(_code_of(line)):
				var s := m.get_string(1)
				if two_words.search(s) != null and (s.contains("%") or s.contains("{")):
					offences.append("%s:%d  %s" % [f, n, s])
	assert_eq(offences, [], "a card's words are Msg.make(\"card.<what>\", params)")


## The war room's builders are messages (I18N.md §9, step 21b; BattlePresentation
## since 21c, OrderPipeline since 21d): CourierCard, WarFolio, WarGround,
## WarPieceSlip, WarRoom, BattlePresentation and OrderPipeline hold no string of two words
## or more outside a comment, but a courier card's field names (its card's
## keys, as a map card's are: step 21a). Their words are Msg.make keys.
const WAR_ROOM_BUILDERS := ["courier_card.gd", "war_folio.gd", "war_ground.gd", "war_piece_slip.gd", "war_room.gd",
	"battle_presentation.gd", "order_pipeline.gd", "action_system.gd", "action_validators.gd", "king_system.gd",
	"courier_system.gd", "war_plans.gd", "prisoner_communications.gd", "siege_tactics.gd", "siege_blockade.gd",
	"siege_record.gd", "battle_report.gd", "battle_rules.gd", "battle_command.gd", "family_losses.gd",
	"law_effects.gd", "development_system.gd"]


## A mirrored data cell (data/words/words.csv; I18N.md §4, "Data") never enters
## the kernel's messages as its English: the kernel hands the row's code, or
## the cell as DataRepository.authored. So no kernel script but the loader reads
## the label of a mirrored table's row.
const MIRRORED_READS := ["manor_buildings", "manor_focus", "ledger_governance", "repo.seats", "data.seats",
	"repo.traits", "data.traits", "LawSystem.def(", "resource_icons", "manor_estates", "card_sections",
	"war_marks", "war_equipment", "war_folio_sections", "war_drills", "army_training_grades", "army_carry_loads", "battle_stances",
	"battle_formations", "repo.battle_orders", "battle_behaviors", "parley_clauses",
	"weather_kinds", "hazard_kinds", "intel_facts", "data.actions",
	"\"goods\"", "biomes", "workshop_rates"]


func test_the_kernel_never_reads_a_mirrored_label() -> void:
	var offences: Array = []
	for path: String in DirAccess.get_files_at(ENGINE_DIR):
		if not path.ends_with(".gd") or path in ["data_repository.gd", "data_load.gd", "map_pack_loader.gd"]:
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + path).split("\n"):
			n += 1
			var code := _code_of(line)
			if code.contains("\"label\"") and MIRRORED_READS.any(func(s: String) -> bool: return code.contains(s)):
				offences.append("%s:%d  %s" % [path, n, code.strip_edges()])
	assert_eq(offences, [], "hand the code (a building, focus, flow, law, seat or trait param), not the label")


func test_the_war_room_builders_write_no_words() -> void:
	var words := RegEx.create_from_string("\"([^\"]*)\"")
	var two_words := RegEx.create_from_string("[A-Za-z]{2,} [A-Za-z]{2,}")
	var offences: Array = []
	for f: String in WAR_ROOM_BUILDERS:
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			var code := _code_of(line)
			if code.contains("push_error(") or code.contains("assert("):
				continue
			for m: RegExMatch in words.search_all(code):
				if two_words.search(m.get_string(1)) != null:
					offences.append("%s:%d  %s" % [f, n, m.get_string(1)])
	assert_eq(offences, [], "a war room builder's words are Msg.make(\"<domain>.<what>\", params)")


## A battle's own reasons are messages (I18N.md §9, step 21c): no battle_*.gd
## file sets a "reason" or a "*_reason" to a sentence of its own. Its integrity
## errors ("error", push_error) are step 22's.
func test_battle_reasons_are_messages() -> void:
	var set_reason := RegEx.create_from_string("(\"\\w*reason\"\\]?\\s*[:=]\\s*)\"[^\"]*[A-Za-z]{2,} [A-Za-z]{2,}")
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not (f.begins_with("battle_") and f.ends_with(".gd")):
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			if set_reason.search(_code_of(line)) != null:
				offences.append("%s:%d" % [f, n])
	assert_eq(offences, [], "a battle's reason is Msg.make(\"battle.reason.<what>\", params)")


## The screens word their own lines from the table (I18N.md §9, step 22d): no
## script of the UI layer, the flow, Words or the settings holds a string of
## two words or more outside a comment or a developer call. Its lines are
## ui.<screen>.<what> keys, said with Words.say. A string with no lower-case
## letter is a code (a tab, "WAR ROOM"). The map views' own strings are
## developer notices (a missing model, a stale bake), but for the king's card
## and his pick label; two files hold no player text, each with its reason.
const WORDED_UI_DIRS := ["res://scripts/ui", "res://scripts/app", "res://scripts/war_room",
	"res://scripts/common/words", "res://scripts/common/settings"]
const WORDED_UI_FILES := ["res://scripts/map3d/map3d_king.gd", "res://scripts/map3d/map3d_picker.gd"]
const NOT_WORDED := {
	"res://scripts/app/user_dir_migration.gd": "names an old user folder on disk",
	"res://scripts/common/settings/map3d_quality.gd": "matches graphics adapters by their names",
}


func test_the_worded_screens_write_no_words() -> void:
	var words := RegEx.create_from_string("\"([^\"]*)\"")
	var two_words := RegEx.create_from_string("[A-Za-z]{2,} [A-Za-z]{2,}")
	var lower := RegEx.create_from_string("[a-z]")
	var offences: Array = []
	var paths: Array = WORDED_UI_FILES.duplicate()
	var dirs: Array = WORDED_UI_DIRS.duplicate()
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			dirs.append(dir + "/" + sub)
		for f: String in DirAccess.get_files_at(dir):
			if f.ends_with(".gd") and not NOT_WORDED.has(dir + "/" + f):
				paths.append(dir + "/" + f)
	for path: String in paths:
		var n := 0
		for line: String in FileAccess.get_file_as_string(path).split("\n"):
			n += 1
			var code := _code_of(line)
			if code.contains("push_error(") or code.contains("push_warning(") or code.contains("assert("):
				continue
			for m: RegExMatch in words.search_all(code):
				var s := m.get_string(1)
				if two_words.search(s) != null and lower.search(s) != null:
					offences.append("%s:%d  %s" % [path, n, s])
	assert_eq(offences, [], "a screen's line is Words.say(data, state, \"ui.<screen>.<what>\", params)")


## A field that carries a message is never read as text (#593): `String()` on
## a reason, a why, a said, an error or a headline fails at run time when the
## value is a message, and nothing earlier catches it. A read is allowed where
## the value is plain text by construction: a data table's row (`row`, `r`), a
## line that tests `is String` first, the model's words (`Msg.model`), an older
## save's text (`Msg.legacy`), or one of READ_AS_TEXT, each with its reason.
const READ_AS_TEXT := {
	"kernel/battle_events.gd|String(modifier.reason)": "an event modifier's reason is its data row's",
	"kernel/belief.gd|String(veto[\"reason\"])": "a belief's veto is the model's own words",
	"kernel/military_bootstrap.gd|String(receipt.get(\"reason\", \"\"))": "the line before refuses a reason that is not a String",
	"kernel/missive_writer.gd|String(departure[\"why\"])": "a departure's why is a code",
	"kernel/missive_writer.gd|String(l[\"why\"])": "a departure's why is a code",
	"kernel/missive_writer.gd|String(e[\"why\"])": "a battle end's why is a code",
	"kernel/prisoner_disposition.gd|String(request.reason)": "the reason the player typed for the terms",
	"kernel/prisoner_disposition.gd|String(row.reason)": "a disposition's data row",
	"kernel/raid_system.gd|String(l.get(\"why\", \"\"))": "a host's why is a code",
	"llm/response_validator.gd|String(imp.get(\"reason\", \"\"))": "the model's own words, before they become a message",
	"ui/map/army_order_menu.gd|String(fit[\"why\"])": "_fit_route's why is the screen's worded String",
	"ui/map/march_confirm_panel.gd|String(o.get(\"why\", \"\"))": "the menu's options carry worded Strings",
}


func test_a_message_field_is_never_read_as_text() -> void:
	var read := RegEx.create_from_string("String\\(\\s*([A-Za-z_][\\w.]*?)\\s*(?:\\[\\s*\"(?:reason|why|said|error|headline)\"\\s*\\]|\\.get\\(\\s*\"(?:reason|why|said|error|headline)\"[^)]*\\)|\\.(?:reason|why|said|error|headline)\\b)\\)?")
	var offences: Array = []
	var dirs: Array = ["res://scripts"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub: String in DirAccess.get_directories_at(dir):
			dirs.append(dir + "/" + sub)
		for f: String in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			var rel := (dir + "/" + f).trim_prefix("res://scripts/")
			var n := 0
			for line: String in FileAccess.get_file_as_string(dir + "/" + f).split("\n"):
				n += 1
				var code := _code_of(line)
				if code.contains(" is String") or code.contains("Msg.model(") or code.contains("Msg.legacy("):
					continue
				for m: RegExMatch in read.search_all(code):
					var base := m.get_string(1).get_slice(".", m.get_string(1).get_slice_count(".") - 1)
					if base in ["row", "r"]:
						continue
					var listed := false
					for k: String in READ_AS_TEXT:
						if k.get_slice("|", 0) == rel and code.contains(k.get_slice("|", 1)):
							listed = true
					if not listed:
						offences.append("%s:%d  %s" % [rel, n, m.get_string(0)])
	assert_eq(offences, [], "word a message with Words.text, test it with Msg.is_blank; String() only a value that is text")


## A card's field names are codes (I18N.md §9, step 22d1): no card builder names a
## field in English, and fact_card_sections.csv lists codes, which the screens
## word as card.field.<code>.
func test_card_field_names_are_codes() -> void:
	var named := RegEx.create_from_string("(fields\\.append\\(\\[|\"fields\": \\[\\[|\\], \\[)\"[A-Z]")
	var offences: Array = []
	for f: String in ["map_objects.gd", "map_cards.gd", "map_regiments.gd", "courier_card.gd", "sighting.gd"]:
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			if named.search(_code_of(line)) != null:
				offences.append("%s:%d" % [f, n])
	var code := RegEx.create_from_string("^[a-z][a-z_]*$")
	for line: String in FileAccess.get_file_as_string("res://data/screens/ui/fact_card_sections.csv").split("\n").slice(1):
		for field: String in line.get_slice(",", 2).split("|", false):
			if code.search(field) == null:
				offences.append("fact_card_sections.csv: " + field)
	assert_eq(offences, [], "a card's field is [\"<code>\", value]; its words are card.field.<code>")
	assert_false(FileAccess.get_file_as_string(ENGINE_DIR + "/intel.gd").contains("\"the open sea\""), "intel.open_sea")


## A siege's reasons are messages (I18N.md §9, step 22c4): no siege_*.gd file sets a
## "reason", a "by" or a "*_reason" to a sentence of its own, and SiegeSystem's
## labels are Msg.make. An enemy host's "why" for a change of mode is an internal
## code the player never reads, so it is not checked here.
func test_siege_reasons_are_messages() -> void:
	var set_reason := RegEx.create_from_string("(\"(\\w*reason|by)\"\\]?\\s*[:=]\\s*|var (reason|back|by) := )\"[^\"]*[A-Za-z]{2,} [A-Za-z]{2,}")
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not (f.begins_with("siege_") and f.ends_with(".gd")):
			continue
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			if set_reason.search(_code_of(line)) != null or _code_of(line).contains("'s royal army"):
				offences.append("%s:%d" % [f, n])
	assert_eq(offences, [], "a siege's reason is Msg.make(\"siege.<what>\", params)")


## A month's reasons are messages (I18N.md §9, step 24a): TickEngine hands no
## sentence of its own to a metric's change (_apply, _set_metric, _drift_toward).
func test_the_months_reasons_are_messages() -> void:
	var said := RegEx.create_from_string("_(apply|set_metric|drift_toward)\\(.*\"[^\"]*[A-Za-z]{2,} [A-Za-z]{2,}[^\"]*\"\\)")
	var offences: Array = []
	var n := 0
	for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/tick_engine.gd").split("\n"):
		n += 1
		if said.search(_code_of(line)) != null:
			offences.append("tick_engine.gd:%d" % n)
	assert_eq(offences, [], "a month's reason is Msg.make(\"world.month.<what>\")")


## The news bar's lines and the sightings are messages (I18N.md §9, step 21c2):
## their words are lines of locale/en.po (news.*, sighting.*), not rows of
## templates.csv, and no kernel code formats a template row of its own.
func test_news_and_sightings_read_no_template_rows() -> void:
	var rows: Array = []
	for line: String in FileAccess.get_file_as_string("res://data/council/templates.csv").split("\n"):
		if line.begins_with("raid_news_") or line.begins_with("sighting_") or line.begins_with("army_"):
			rows.append(line.get_slice(",", 0))
	assert_eq(rows, [], "news and sighting words live in locale/en.po")
	var d := DirAccess.open(ENGINE_DIR)
	var offences: Array = []
	for f: String in d.get_files():
		if f.ends_with(".gd") and FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).contains("battle_words("):
			offences.append(f)
	assert_eq(offences, [], "MissiveWriter.battle_words is gone: a line is Msg.make")


## A hazard the kernel makes is labelled by a message (I18N.md §9, step 21e):
## no Hazards.add in the kernel passes a label it writes itself — a "…"
## literal or a "%"-format. A map pack's label comes from its data row.
func test_a_kernel_made_hazard_is_labelled_by_a_message() -> void:
	var offences: Array = []
	var d := DirAccess.open(ENGINE_DIR)
	for f: String in d.get_files():
		if not f.ends_with(".gd"):
			continue
		var code := FileAccess.get_file_as_string(ENGINE_DIR + "/" + f)
		var at := code.find("Hazards.add(")
		while at >= 0:
			var args := _args_of(code, code.find("(", at) + 1)
			if args.size() > 3:
				var label := String(args[3]).strip_edges()
				if label.begins_with("\"") or label.contains("\" %") or label.contains("\" +"):
					offences.append("%s: %s" % [f, label])
			at = code.find("Hazards.add(", at + 1)
	assert_eq(offences, [], "a kernel-made hazard's label is Msg.make(\"hazard.label.<what>\", params)")


## The integrity and migration reasons are developer diagnostics (I18N.md §9,
## step 22b): a file moved returns no English reason — no `return "…"` and no
## `"error": "…"` holding words; it returns Msg.diag("<file>.<what>", params).
const DIAG_FILES := ["day_resolution.gd", "military_bootstrap.gd", "campaign_factory.gd", "battle_groups.gd", "battle_group_migration.gd", "battle_deployment.gd",
	"battle_group_geometry.gd", "battle_strength.gd", "battle_system.gd", "battle_rounds.gd", "battle_contacts.gd", "battle_retreat.gd", "military_reorganization.gd", "army_split.gd",
	"military_roster.gd", "prisoner_system.gd", "recruitment_system.gd", "siege_tactics.gd",
	"siege_blockade.gd", "siege_record.gd", "tick_engine.gd", "world_ledger.gd", "law_system.gd",
	"military_commanders.gd", "governance.gd", "workshop_system.gd", "market_system.gd", "industry_system.gd"]


func test_integrity_reasons_are_diagnostics() -> void:
	var said := RegEx.create_from_string("(\\breturn |\"error\":\\s*)\"[^\"]*[A-Za-z]{2,} [A-Za-z]{2,}")
	var offences: Array = []
	for f: String in DIAG_FILES:
		var n := 0
		for line: String in FileAccess.get_file_as_string(ENGINE_DIR + "/" + f).split("\n"):
			n += 1
			if said.search(_code_of(line)) != null:
				offences.append("%s:%d" % [f, n])
	assert_eq(offences, [], "an integrity reason is Msg.diag(\"<file>.<what>\", params)")
