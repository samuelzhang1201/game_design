extends SessionTest
## Final review 11: an old save is migrated as it loads (the kernel's load_campaign
## runs ArmySystem.ensure), not on the first day — its regiments read the
## carried load and no more than a train can carry the moment it is shown.

func test_an_old_save_reads_its_load_as_it_loads() -> void:
	session.run(&"start_campaign", [42])
	session.clock.set_speed(0)
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1":
			code = String(r["regiment_code"])
			break
	session.fixture(func(st: GameState) -> void:
		var entry: Dictionary = st.regiments[code]
		entry.erase("carry_days")   # as a save from before the carried load
		entry["supplies"] = 1000000)
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	assert_eq(session.run(&"load_campaign", [session.save_path]), Kernel.Result.OK)
	var back: Dictionary = session.kernel.state.regiments[code]
	assert_eq(int(back["carry_days"]), int(session.kernel.data.bal("army_carry_default_days")))
	var use := ArmyStores.supply_use(session.kernel.data, Units.row(session.kernel.data, code), session.kernel.state)
	assert_eq(int(back["supplies"]), ArmyStores.max_units(session.kernel.data, use), "no more than a train carries")
