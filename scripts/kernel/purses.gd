class_name Purses
extends RefCounted
## The crown's three purses and the king's house's three. This is the only writer of their
## figures in GameState.metrics, so that none moves without a line that says why: each move is
## counted in GameState.purse_month until the month closes (KERNEL_INTERNALS.md §4). The founding
## of a campaign (WorldLedger.seed_metrics) is no move.

const ALL: Array[String] = ["treasury", "strategic", "grain", "lord_gold", "lord_strategic", "lord_civil"]


## Moves a metric by `delta`; a purse's move is counted. `by_king`: his own order or answer moved
## it, and the month did not.
static func move(state: GameState, metric: String, delta: float, reason: Variant, by_king := false) -> void:
	state.metrics[metric] = float(state.metrics.get(metric, 0.0)) + delta
	__count(state, metric, delta, reason, by_king)


## Sets a metric to `value`; a purse's difference is counted.
static func put(state: GameState, metric: String, value: float, reason: Variant, by_king := false) -> void:
	var delta := value - float(state.metrics.get(metric, 0.0))
	state.metrics[metric] = value
	__count(state, metric, delta, reason, by_king)


## The month's lines, purse by purse; the count begins again.
static func close_month(state: GameState) -> Dictionary[String, PurseMonth]:
	var closed := state.purse_month
	state.purse_month = {}
	return closed


static func __count(state: GameState, metric: String, delta: float, reason: Variant, by_king: bool) -> void:
	if delta == 0.0 or not metric in ALL:
		return
	if not state.purse_month.has(metric):
		state.purse_month[metric] = PurseMonth.new()
	(StateRecord.edit(state.purse_month, metric) as PurseMonth).count(metric, delta, reason, by_king)


## The crown's gold less what its battle orders have set aside.
static func available_gold(state: GameState) -> int:
	var gold := int(state.metrics.get("treasury", 0))
	for order: BattleOrder in state.battle_orders.values():
		gold -= order.reserved_gold
	return gold
