extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

## Regression coverage for a verified Godot 4.7.1 engine bug:
## JSON.parse_string(JSON.stringify(x, "", true, true)) mis-decodes a
## meaningful fraction of float64 values by exactly 1 ULP. GameState.to_dict()
## must route every numeric value through a hex-encoded byte-exact round trip
## (GameState.float_to_hex / hex_to_float) instead of relying on JSON's
## own float formatting/parsing.

const RunDir := preload("res://tests/run_dir.gd")


func test_hex_round_trip_is_bit_exact_for_10k_random_doubles() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 10000:
		var v := (rng.randf() - 0.5) * pow(10.0, rng.randi_range(-3, 6))
		var back := GameState.hex_to_float(GameState.float_to_hex(v))
		assert_eq(var_to_bytes(back), var_to_bytes(v), "bit mismatch at %d: %.17f" % [i, v])

func test_save_load_bit_exact_for_adversarial_metric_values() -> void:
	var data := SuiteData.repo()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var s := SuiteData.campaign(data, 42)
	# all the values in one save: a whole campaign written and read is most of a second
	var values := {}
	for i in 30:
		values["treasury_%d" % i] = (rng.randf() - 0.5) * pow(10.0, rng.randi_range(-2, 5))
		values["unrest_%d" % i] = rng.randf() * 100.0
	s.metrics.merge(values)
	s.metrics["treasury"] = values["treasury_0"]
	s.metrics["unrest"] = values["unrest_0"]
	var path := RunDir.dir("float_precision").path_join("float_test.json")
	SaveLoad.save_game(s, path)
	var loaded := SaveLoad.load_game(path)
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s), "the hash diverged")
	for key: String in values.keys() + ["treasury", "unrest"]:
		assert_eq(var_to_bytes(loaded.metrics[key]), var_to_bytes(s.metrics[key]), "the bits of " + key)
