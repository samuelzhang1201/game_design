class_name TriggerDsl
extends RefCounted
## Deterministic trigger evaluator for events.csv, a choice's `requires` and
## a chapter branch's rule. No RNG.
##
## An expression is clauses joined by `&`; a clause may be negated with a
## leading `!`. `always` is true, `never` is false — a chapter beat is fired
## off its chain, never sampled, and says so in its own trigger column.

## One figure of the realm held against a line: the clause `<metric>>n` or `<metric><n`.
class MetricLine extends RefCounted:
	var metric := ""
	## Whether the figure must stand above the line; below it otherwise.
	var above := true
	var bound := 0.0

	## `figures` (metric -> figure) stands before the realm's own of today.
	func now(state: GameState, figures: Dictionary[String, float] = {}) -> float:
		return figures[metric] if figures.has(metric) else float(state.metrics.get(metric, 0.0))

	func holds(state: GameState, figures: Dictionary[String, float] = {}) -> bool:
		return now(state, figures) > bound if above else now(state, figures) < bound


## The clause as a MetricLine, null when it asks something else.
static func metric_line(clause: String) -> MetricLine:
	var c := clause.strip_edges()
	var sign_at := maxi(c.find(">"), c.find("<"))
	if sign_at <= 0 or "=" in c:
		return null
	var out := MetricLine.new()
	out.metric = c.substr(0, sign_at)
	out.above = c[sign_at] == ">"
	out.bound = float(c.substr(sign_at + 1))
	return out


## `figures` (metric -> figure): what a metric's line is held against in place of the realm's figure
## of today (Bond.figures_for).
static func evaluate(expr: String, state: GameState, data: DataRepository,
		figures: Dictionary[String, float] = {}) -> bool:
	var e := expr.strip_edges()
	if e == "always":
		return true
	if e == "never":
		return false
	for clause in e.split("&"):
		var c := clause.strip_edges()
		if c.begins_with("!"):
			if _clause(c.substr(1).strip_edges(), state, data, figures):
				return false
		elif not _clause(c, state, data, figures):
			return false
	return true

static func _clause(c: String, state: GameState, data: DataRepository, figures: Dictionary[String, float]) -> bool:
	if c == "always":
		return true
	if c == "never":
		return false
	if c == "host_hungry":
		return ArmyStores.any_hungry(data, state)
	if c == "in_debt":
		# a loan its lender may call in (EV-18): one in default is past that
		return CrownLoans.to_call(state) != null
	if c == "loan_payable":
		var called := CrownLoans.to_call(state)
		return called != null and Msg.is_ok(CrownLoans.repay_refusal(data, state, called.id))
	if c == "loan_renewable":
		return CrownLoans.renewable(data, state, CrownLoans.to_call(state))
	if c == "faction_scene_waits":
		return FactionSystem.scene_waits(data, state, true)
	if c.begins_with("season="):
		return state.season() == c.substr(7)
	if c.begins_with("year>="):
		return state.year() >= int(c.substr(6))
	if c.begins_with("trait_at_court="):
		var t := c.substr(15)
		var present: Dictionary = {"you": true}
		for id: String in state.council.values():
			present[id] = true
		var ids: Array = present.keys()
		ids.sort()
		for id: String in ids:
			var person: Character = state.characters.get(id) as Character
			if person != null and t in person.traits:
				return true
		return false
	if c.begins_with("trait_of="):
		# trait_of=<seat or character id>:<trait> — ONE person's trait, which
		# is what a branch on "is your spymaster ambitious" actually asks.
		# An empty seat or an unknown id is false, never an error: a council
		# seat can be vacant and the chapter still has to go somewhere.
		var parts := c.substr(9).split(":")
		if parts.size() != 2:
			push_error("TriggerDsl: trait_of needs <who>:<trait>: " + c)
			return false
		var who := _resolve(String(parts[0]), state)
		if who == "":
			return false
		return String(parts[1]) in state.characters[who].traits
	if c.begins_with("seat_filled="):
		return state.council.has(c.substr(12))
	if c.begins_with("holds="):
		# holds=<seat>:<character id>: that very person sits there, for a scene that
		# means the person and not whoever has the seat
		return state.council.get(c.substr(6).get_slice(":", 0), "") == c.get_slice(":", 1)
	if c.begins_with("held="):
		# held=<character id>: the crown holds that person, in a cell or at court
		var prisoner: Character = state.characters.get(c.substr(5))
		return prisoner != null and prisoner.is_held()
	if c.begins_with("opinion>="):
		# opinion>=<seat or character id>:<n> — what that person thinks of the
		# king; false for an empty seat
		var asks := c.substr(9).split(":")
		var whose := _resolve(asks[0], state)
		return asks.size() == 2 and whose != "" and state.characters[whose].opinion >= int(asks[1])
	if c.begins_with("promises_kept="):
		# promises_kept=<seat or character id> — the king has broken no promise to
		# that person; one that is not due yet breaks nothing
		var promised := _resolve(c.substr(14), state)
		return promised != "" and not state.promises.any(func(p: RoyalPromise) -> bool:
			return p.to == promised and p.is_broken())
	if c.begins_with("faction_spent="):
		# faction_spent=<faction> — it stands in name only (FactionSystem.spent)
		return FactionSystem.spent(data, state, c.substr(14))
	if c.begins_with("faction_seen="):
		# faction_seen=<faction>:<character id> — the king has seen that person in it,
		# who may have left it since
		return FactionSystem.was_seen(state, c.substr(13).get_slice(":", 0), c.get_slice(":", 1))
	if c.begins_with("faction_left="):
		# faction_left=<faction>:<character id> — that person was bought out of it, or left
		# it by an answer of the king's, and is not back
		var once_in: Faction = state.factions.get(c.substr(13).get_slice(":", 0))
		return once_in != null and c.get_slice(":", 1) in once_in.left
	if c.begins_with("action_since="):
		var parts2 := c.substr(13).split(":")
		var last := state.event_state.last_action(parts2[0])
		return last >= state.tick - int(parts2[1])
	if c.begins_with("at_court="):
		# at_court=<character id> — that person lives and has not left the court
		return FactionSystem.at_court(state, c.substr(9))
	if c.begins_with("flag="):
		# flag=<flag>, flag=<flag>|<flag> — it stands, or one of them does
		return Array(c.substr(5).split("|")).any(func(flag: String) -> bool: return flag in state.event_state.flags)
	if c.begins_with("heard="):
		# heard=<event>|<event> — the king has answered one of these scenes; one that
		# waits before him, or with the councillor who brings it, he has not
		var waits := PendingEvent.id_of(state.pending_event)
		return Array(c.substr(6).split("|")).any(func(id: String) -> bool:
			return id in state.event_state.once and id != waits)
	if c.begins_with("faction_told="):
		# faction_told=<faction>:<stage> — the stage the king was last told of, whatever it
		# has come to since
		var heard_of: Faction = state.factions.get(c.substr(13).get_slice(":", 0))
		return heard_of != null and heard_of.told == c.get_slice(":", 1)
	if c.begins_with("faction>="):
		# faction>=<faction>:<stage> — it stands, at that stage or past it
		var reached := c.substr(9).split(":")
		if reached.size() != 2 or not data.faction_stages.has(reached[1]):
			push_error("TriggerDsl: no such stage: " + c)
			return false
		return FactionSystem.stands(state, reached[0]) \
			and data.faction_stages[state.factions[reached[0]].stage].rank >= data.faction_stages[reached[1]].rank
	if c.begins_with("arc="):
		# arc=<arc>:<outcome> — how one of the chapter's stories ended
		var ended := c.substr(4).split(":")
		return ended.size() == 2 and ended[1] != "" and ChapterArcs.outcome_of(state, ended[0]) == ended[1]
	if c.begins_with("law=") or c.begins_with("law>="):
		# law=<code>:<value>, law>=<code>:<value> — what the crown has decreed
		# (LawSystem.decreed), whether or not its couriers have arrived; `>=`
		# compares numbers (LawSystem.as_number)
		var asked := c.get_slice("=", 1).split(":")
		if asked.size() != 2 or not LawSystem.allowed(data, asked[0], asked[1]):
			push_error("TriggerDsl: no such law or value: " + c)
			return false
		var stands := LawSystem.decreed(data, state, asked[0])
		if c.begins_with("law="):
			return stands == asked[1]
		return LawSystem.as_number(data, asked[0], stands) >= LawSystem.as_number(data, asked[0], asked[1])
	if c.begins_with("host_beaten="):
		# host_beaten=<host role>: the crown beat a raid host of that role; in every
		# clause of a host role, "main|reserve" asks about both
		return EnemyAi.beaten(data, state, c.substr(12))
	if c.begins_with("host_plunder="):
		# host_plunder=<host role>:<gold>: its hosts carry at least that much
		var want := c.substr(13).split(":")
		return want.size() == 2 and EnemyAi.plunder_of(data, state, want[0]) >= int(want[1])
	if c.begins_with("host_came_on="):
		# host_came_on=<host role>: one of them fought, besieged or raided
		return HostMind.hosts_in(data, state, c.substr(13)).any(func(h: String) -> bool:
			return state.ai_hosts[h].came_on_day >= 0)
	if c.begins_with("host_out="):
		# host_out=<host role>: one of them crossed the border and is not gone
		return HostMind.hosts_in(data, state, c.substr(9)).any(func(h: String) -> bool:
			return state.ai_hosts[h].mode != HostMind.MODE_ASSEMBLE and not WarBeats.gone(data, state, h))
	if c.begins_with("town_lost="):
		# town_lost=<host role>: one of them took a town of the crown's, held still or not
		var takers := HostMind.hosts_in(data, state, c.substr(10))
		return state.town_losses.any(func(l: TownTake.Loss) -> bool: return l.host in takers)
	if c.begins_with("town_held="):
		# town_held=<host role>: a town one of them took is still the enemy's
		var holders := HostMind.hosts_in(data, state, c.substr(10))
		return state.occupations.values().any(func(o: Occupation) -> bool: return o.host in holders)
	if c.begins_with("field_held_by="):
		# field_held_by=<character id>:<host role>: that person led the crown on a
		# field one of them left ("you" is the king)
		var led := c.substr(14).split(":")
		return led.size() == 2 and HostMind.hosts_in(data, state, led[1]).any(func(h: String) -> bool:
			return led[0] in state.ai_hosts[h].field_held_by)
	if c.begins_with("revolt="):
		# revolt=<faction>:<open|won|lost|terms>[:<months>] — it is in arms, or its war
		# ended so, and that for so many months at least
		var war := c.substr(7).split(":")
		if war.size() < 2 or not war[1] in ["open", Revolt.WON, Revolt.LOST, Revolt.TERMS]:
			push_error("TriggerDsl: no such end of a revolt: " + c)
			return false
		return Revolts.stands(state, war[0], war[1], int(war[2]) if war.size() > 2 else 0)
	if c == "rebels_in_arms":
		return Revolts.is_in_arms(data, state)
	if c == "rebels_beaten":
		return Revolts.is_beaten(state)
	if c.begins_with("rebel_houses>="):
		return Revolts.houses_in_arms(state) >= int(c.substr(14))
	if c == "realm_waits_no_longer":
		return state.revolt != null and RevoltClock.days_left(data, state) <= 0
	if c == "rebels_hold=capital":
		var capital := data.capital_of(data.resolve_realm("player_realm"))
		return capital != null and capital.code in Revolts.towns_taken(data, state, 0)
	if c.begins_with("rebels_hold>="):
		# rebels_hold>=<n>[:<days>] — so many towns taken from the crown, each held so long
		var many := c.substr(13).split(":")
		return Revolts.towns_taken(data, state, int(many[1]) if many.size() > 1 else 0).size() >= int(many[0])
	if c.begins_with("crown_holds="):
		# crown_holds=<seat|chief_towns>[:<days>] — the rebels' seat, or the chief town of
		# every province that rose, taken by the crown and each held so long
		var what := c.substr(12).split(":")
		var for_days := int(what[1]) if what.size() > 1 else 0
		if what[0] == "seat":
			return Revolts.seat_is_taken(data, state, for_days)
		if what[0] == "chief_towns":
			return Revolts.chief_towns_are_taken(data, state, for_days)
	if c.begins_with("faction_in="):
		# faction_in=<faction>:<character id> — that person stands in it now, for all to see
		var joined: Faction = state.factions.get(c.substr(11).get_slice(":", 0))
		var person_in := c.get_slice(":", 1)
		return joined != null and joined.stands() and joined.members.has(person_in) and not joined.members[person_in].hidden
	if c.begins_with("at_court="):
		return FactionSystem.at_court(state, c.substr(9))
	if c == "king_with_army":
		return state.king_state.travel_state == King.FOLLOWING
	var line := metric_line(c)
	if line != null:
		return line.holds(state, figures)
	push_error("TriggerDsl: unknown clause: " + c)
	return false

## A seat code or a character id, resolved the same way EventEffects resolves
## an opinion op's target — one rule for who a row means.
static func _resolve(key: String, state: GameState) -> String:
	if state.characters.has(key):
		return key
	if state.council.has(key):
		return String(state.council[key])
	return ""
