extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The LEDGER's ontology is data.

var data: DataRepository

func before_all() -> void:
	data = SuiteData.repo()
	assert_not_null(data, DataRepository.last_error)

func test_the_tables_load_in_file_order() -> void:
	var f := FileAccess.open("res://data/screens/ledger/ledger_lenses.csv", FileAccess.READ)
	f.get_csv_line()  # the header
	assert_eq(String(data.ledger_lenses[0].lens), String(f.get_csv_line()[0]), "the file's first row first")
	assert_gt(data.ledger_types.size(), 20)
	assert_gt(data.ledger_links.size(), 30)
	assert_gt(data.ledger_actions.size(), 5)
	assert_gt(data.ledger_loops.size(), 0)

func test_a_type_row_carries_its_layer_and_its_list() -> void:
	var row := Ledger.type_row(data, "regiment")
	assert_eq(row.layer, "things")
	assert_eq(row.instances, "regiments")

func test_every_court_relation_type_has_a_link_row() -> void:
	var links := {}
	for r in data.ledger_links:
		links[r.link_id] = r
	for e: Dictionary in data.relationships:
		var t := String(e["rel_type"])
		assert_true(links.has(t), "relationships.csv type %s has a ledger link row" % t)
		assert_eq(links[t].resolver, "court_relations")

func test_the_palette_is_colours() -> void:
	assert_true(data.ledger_palette["thread_live"] is Color)
	assert_true(data.ledger_palette.has("sky_top"))

func test_the_look_numbers_are_balance() -> void:
	for key in ["ledger_galaxy_passes", "ledger_camera_distance",
			"ledger_link_max_px", "ledger_star_max"]:
		assert_true(data.balance.has(key), key)

## An order that needs the map promises only what it does —
## it shows the place on the map; the order itself is given there.
func test_an_order_that_needs_the_map_says_it_shows_the_map() -> void:
	for a in data.ledger_actions:
		if a.needs_map:
			assert_true(a.label.begins_with("Show on the map to "), a.label)
