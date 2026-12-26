class_name SightLetters
extends RefCounted
## The letters of what was seen or heard of an enemy: the scouts', the sight of him close by, the rumour
## from the border and the Marshal's word that a wave is in the realm.


## A scouts' letter: each of `rows` ({foe, unit}: a foe unit in one of our marching
## units' sectors, and that unit) as a fact (`letter.battle.scout_line`) — which
## of ours saw it, the foe's unit and arm, where, what it is doing, and ABOUT
## how many men (Sight.about). Kind `scout`, column `credible`: our own men's
## word from a distance. About the first foe's place.
static func scout_report(repo: DataRepository, state: GameState, rows: Array) -> Missive:
	return __sighting_letter(repo, state, rows, "scout", "credible", Msg.make("letter.label.scouts"))


## A contact letter: the same facts for a foe within contact of one of ours, seen
## at close range with our own eyes — kind `contact`, column `truth`; the men still ABOUT.
static func contact_report(repo: DataRepository, state: GameState, rows: Array) -> Missive:
	return __sighting_letter(repo, state, rows, "contact", "truth", Msg.make("letter.label.contact"))


static func __sighting_letter(repo: DataRepository, state: GameState, rows: Array, kind: String, column: String,
		label: Variant) -> Missive:
	var q := int(repo.bal("player_sight_estimate_quality"))
	var facts: Array[Missive.Fact] = []
	var first_at := Vector2.ZERO
	for row: Dictionary in rows:
		var foe := String(row["foe"])
		var unit := String(row["unit"])
		if Units.row(repo, foe, state) == null:
			continue
		var at := MapCoords.metres_to_pack(repo, Sight.unit_at_m(repo, state, foe))
		if facts.is_empty():
			first_at = at
		var doing := MissiveLog.letter_words("scout_doing_stand", {})
		if ArmyRoute.order_of(repo, state, foe) == ArmySystem.ORDER_MARCH:
			var heading := ArmyRoute.heading_of(repo, state, foe)
			if heading != Vector2.ZERO:
				doing = MissiveLog.letter_words("scout_doing_march",
					{"compass": MapCoords.compass_words(MapCoords.facing_deg(heading))})
		facts.append(Missive.Said.new("%s@%s" % [kind, foe], label, MissiveLog.letter_words(kind + "_line", {
			"unit": Units.label_of(repo, unit, state, unit),
			"foe": Units.label_of(repo, foe, state, foe), "foe_arm": __arm_word(repo, state, foe), "realm": __realm_word(repo, state, foe),
			"place": MapManors.place_label(repo, state, at), "doing": doing,
			"men": Msg.num(Sight.about(repo, Sight.men_of(repo, state, foe), q, 0))})))
	if facts.is_empty():
		return null
	return Missive.new(kind, column, state.absolute_day(), MapTarget.point(first_at),
		MissiveLog.letter_words(kind + "_title", {}), facts)


## The label of the kingdom a unit serves (its own realm slot, not a fixed one).
static func __realm_word(repo: DataRepository, state: GameState, code: String) -> String:
	var k := Units.realm_of(repo, code, state)
	return repo.realm_label(k)


## A unit's arm as a word ("foot", "horse", "guns"), a message.
static func __arm_word(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	return Msg.make("army.arm." + Units.arm_of(repo, Units.row(repo, code, state)))


## The border rumour (EnemyAi.warnings): men gathering beyond the border near
## `at_m` (a host's assembly point, whole metres), under the raider realm's
## banners — no figure, column and source `rumour`. Fixed prose, the
## `letter.battle.raid_rumour*` lines. It offers the summons of the house that
## controls the threatened march: the province of the realm's town nearest
## `at_m`; none when the crown controls it.
static func raid_rumour(repo: DataRepository, state: GameState, at_m: Vector2i) -> Missive:
	var at := MapCoords.metres_to_pack(repo, at_m)
	var place: Variant = MapManors.place_label(repo, state, at)
	var town := TownStores.nearest(repo, at, TownStores.realm_towns(repo, state))
	var march := MapManors.controller_of(repo, state, repo.province_of_burg(town))
	var actions: Array[OrderOffer] = []
	if march in HouseContract.houses(repo, state):
		actions.append(OrderOffer.make(CourierOrder.Summons.ACTION, {"house": march},
			Msg.make("letter.order.summon", {"house": march})))
	return Missive.new("rumour", "rumour", state.absolute_day(), MapTarget.point(at),
		MissiveLog.letter_words("raid_rumour_title", {}),
		[Missive.Said.new("word", Msg.make("letter.label.border_word"), MissiveLog.letter_words("raid_rumour", {"place": place}))],
		actions)


## The Marshal's word that `wave` (BorderWatch.WAVES) is in the realm, first seen at `at_m` (whole
## metres): our own men saw it, so it stands among what is known. With no Marshal it is word from the
## border.
static func border_crossed(repo: DataRepository, state: GameState, wave: String, at_m: Vector2i) -> Missive:
	var marshal := String(state.council.get("marshal", ""))
	return Missive.new(MissiveLog.BORDER, "truth", state.absolute_day(), MapTarget.point(MapCoords.metres_to_pack(repo, at_m)),
		MissiveLog.letter_words("border_crossed_title", {}),
		[Missive.Said.new(wave, Msg.person(marshal) if marshal != "" else Msg.make("letter.label.border_word"),
			MissiveLog.letter_words("border_crossed", {}))])
