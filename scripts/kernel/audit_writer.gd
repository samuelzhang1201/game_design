class_name AuditWriter
extends RefCounted
## An audit's letter: the month's TRUE figures of a governed flow, one fact
## per instance keyed by its LEDGER node id, and the total. Each fact also
## carries `claimed` (Missive.Audited), what the governor reported for it on the audit day:
## the LEDGER sets the audit beside his account only while his word still
## stands where the audit found it (Ledger._audit_figure).


static func facts(repo: DataRepository, state: GameState, flow: String) -> Array[Missive.Fact]:
	var out: Array[Missive.Fact] = []
	var total := 0
	var said := 0
	match flow:
		"workshop":
			for row: Dictionary in WorkshopSystem.plan(repo, state):
				out.append(Missive.Audited.new("workshop:%d" % int(row["cell"]),
					Msg.make("letter.label.audit_workshop", {"manor": int(row["cell"])}), int(row["make"]),
					int(row["claimed"])))
				total += int(row["make"])
				said += int(row["claimed"])
		"supply_line":
			for month: SupplyRoad.Month in SupplyRoad.months(repo, state):
				out.append(Missive.Audited.new("supply_line:" + month.code,
					Msg.make("letter.label.audit_supply_line", {"regiment": month.code}), month.delivered,
					month.claimed))
				total += month.delivered
				said += month.claimed
		"trade_route":
			# The true toll that reached the treasury, beside the steward's
			# word (the toll he collected, whole) — per route.
			for row: Dictionary in MarketSystem.routes(repo, state):
				var k := String(row["kingdom"])
				out.append(Missive.Audited.new("trade_route:" + k, Msg.make("letter.label.audit_trade", {"kingdom": k}),
					int(row["toll"]), int(row["claimed"])))
				total += int(row["toll"])
				said += int(row["claimed"])
		_:
			# `works` never reaches here: it keeps no books, and LEDGER_AUDIT
			# refuses it (data/ledger/ledger_governance.csv `books`).
			push_error("AuditWriter: no books for flow '%s'" % flow)
			return []
	out.append(Missive.Audited.new("total", Msg.make("letter.label.audit_total"), total, said))
	return out
