extends SessionTest
## The rebels are a realm of the pack without land (data/maps/<id>/political/landless_realms.csv): nobody
## meets them before a revolt gives them a province or a host (MapOwnership.realms_in_play). One test
## goes over every list of realms, and one over the source, so that a new list is seen.

const RunDir := preload("res://tests/run_dir.gd")
const SourceCode := preload("res://tests/source_code.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}

## The scripts that go over the pack's kingdoms themselves, and why each may.
const OVER_ALL: Dictionary[String, String] = {
	"res://scripts/kernel/map_pack_loader.gd": "adds the realms without land behind the others",
	"res://scripts/kernel/map_ownership.gd": "says which are in play",
	"res://scripts/kernel/foreign_courts.gd": "leaves the rebels out by their slot: they are no court even with land",
	"res://scripts/kernel/battle_presentation.gd": "a name for any party of a prisoners' agreement, looked up by its code",
	"res://scripts/common/art/house_arms.gd": "deals out the arms once, for whoever comes",
	"res://scripts/common/art/map_palette.gd": "deals out the colours once, for whoever comes",
	"res://scripts/map3d/map3d_name_cuts.gd": "cuts the letters ahead, shown to nobody",
}

var _fixture := RunDir.dir("realms_in_play").path_join("realms_in_play_world.tscn")
var _rebels := ""


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()


func before_each() -> void:
	session.run(&"start_campaign", [42])
	_rebels = session.kernel.data.resolve_realm("rebel_realm")


## The lists that name the rebels, each by its name.
func _met_in() -> Array[String]:
	var repo := session.kernel.data
	var state := session.kernel.state
	var out: Array[String] = []
	var lists := {
		"in play": MapOwnership.realms_in_play(repo, state),
		"borders": RealmBorders.of(repo, state).realms(),
		"war sheet": __sheet_realms(),
		"supposed hosts": WarGround.sides(repo, state),
		"map names": __map_names(),
		"foreign courts": state.realms.keys(),
		"trade": MarketSystem.routes(repo, state).map(func(r: Dictionary) -> String: return String(r["kingdom"])),
		"lenders": [CrownLoans.find_lender(repo, state, _rebels)],
		"pages": [_rebels] if RealmCards.has_page(repo, state, _rebels) else [],
	}
	for list: String in lists:
		if _rebels in lists[list]:
			out.append(list)
	var told := PromptBuilder.realm_facts(state) + WorldLedger.prompt_catalog(repo, state)
	if told.contains(_rebels) or told.contains(repo.realm_label(_rebels)):
		out.append("the model")
	return out


func __sheet_realms() -> Array:
	var out: Array = []
	var repo := session.kernel.data
	var state := session.kernel.state
	var whole := WarSheets.union(repo, range(WarSheets.series(repo).size()))
	for border: Dictionary in WarSheetInk.strokes(repo, state, whole, 512)["borders"]:
		out.append(border["kingdom"])
	return out


func __map_names() -> Array:
	var v := map_view(_fixture)
	v.size = Vector2(800, 450)
	add_child_autofree(v)
	v.activate()
	return v._hud.labels()._ground_anchors().keys()


func test_nobody_meets_the_rebels_before_they_have_land_or_a_host() -> void:
	assert_true(session.kernel.data.kingdoms.has(_rebels), "the pack has their row")
	assert_eq(_met_in(), [] as Array[String])


func test_with_a_province_they_are_on_every_map_and_at_no_court() -> void:
	var repo := session.kernel.data
	var province := MapOwnership.provinces_of(repo, session.kernel.state, repo.resolve_realm("player_realm"))[0]
	session.fixture(func(s: GameState) -> void:
		MapOwnership.set_owner(repo, s, province, _rebels, "a test")
		ForeignCourts.ensure(repo, s))
	assert_eq(_met_in(), ["in play", "borders", "war sheet", "supposed hosts", "map names"] as Array[String])
	session.fixture(func(s: GameState) -> void:
		MapOwnership.set_owner(repo, s, province, repo.resolve_realm("player_realm"), "a test"))
	assert_eq(_met_in(), [] as Array[String], "and gone again with their last province")


func test_a_host_without_land_is_in_play_and_on_no_map() -> void:
	session.fixture(func(s: GameState) -> void:
		var code: String = s.regiments.keys()[0]
		s.foes[code] = s.regiments[code]
		s.regiments.erase(code)
		s.army_roster[code].kingdom_code = _rebels)
	assert_eq(_met_in(), ["in play", "supposed hosts"] as Array[String])


func test_the_crown_and_the_rebels_are_at_war_and_the_raiders_are_not() -> void:
	var repo := session.kernel.data
	var feuds := RealmFeuds.new(repo)
	assert_true(feuds.at_war(repo.resolve_realm("player_realm"), _rebels))
	assert_false(feuds.at_war(repo.resolve_realm("raider_realm"), _rebels))


func test_no_other_script_goes_over_all_kingdoms() -> void:
	var all := RegEx.create_from_string("\\.kingdoms(:|\\.keys\\(\\)|\\.values\\(\\))")
	var found: Array[String] = []
	for path: String in SourceCode.scripts():
		if all.search(SourceCode.of(path)) != null:
			found.append(path)
	found.sort()
	var listed: Array = OVER_ALL.keys()
	listed.sort()
	assert_eq(found, listed, "a list of realms is made from MapOwnership.realms_in_play or RealmBorders.realms: " + ", ".join(found))
