extends GutTest
## Properties every change to GameState's in-memory form must keep, checked on
## tests/state_corpus.gd: a save reads back bit-exact, and a reloaded game goes
## on exactly as the game it was saved from.

const Corpus := preload("res://tests/state_corpus.gd")


func test_the_corpus_has_what_it_names() -> void:
	assert_false(Corpus.build("battle").battles.is_empty(), "battle: a battle is under way")
	assert_false(Corpus.build("paused_day").day_resolution.is_empty(), "paused_day: a day is open")


func test_every_corpus_state_reads_back_bit_exact() -> void:
	for name: String in Corpus.NAMES:
		var s := Corpus.build(name)
		var h := SaveLoad.state_hash(s)
		assert_eq(SaveLoad.state_hash(GameState.from_dict(s.to_dict())), h, name + ": from_dict(to_dict())")
		assert_eq(SaveLoad.state_hash(Corpus.through_save_text(s)), h, name + ": through the save text")


func test_a_reloaded_game_goes_on_as_the_one_it_was_saved_from() -> void:
	for name: String in ["opening", "battle"]:
		var repo := Corpus.repo_for(name)
		var kept := Corpus.build(name)
		var reloaded := Corpus.through_save_text(kept)
		var a := TickEngine.new(repo)
		var b := TickEngine.new(repo)
		for i in 3:
			a.resolve_day(kept)
			b.resolve_day(reloaded)
		assert_eq(SaveLoad.state_hash(reloaded), SaveLoad.state_hash(kept), name + ": 3 days after a reload")


func test_a_day_saved_mid_way_finishes_as_if_never_saved() -> void:
	var repo := Corpus.repo_for("paused_day")
	var kept := Corpus.build("paused_day")
	var reloaded := Corpus.through_save_text(kept)
	var token := String(kept.day_resolution["pending_decision"]["token"])
	TickEngine.new(repo).resolve_decision(kept, token, "continue")
	TickEngine.new(repo).resolve_decision(reloaded, token, "continue")
	assert_eq(SaveLoad.state_hash(reloaded), SaveLoad.state_hash(kept), "the rest of the day")
