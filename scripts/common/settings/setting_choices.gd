class_name SettingChoices
extends RefCounted
## The choices of a settings row that steps through numbers: `<key>_choice_1`, `_2`, … of
## screens/ui/balance.csv, in their cycling order (FrameCap, EffectsLoudness).


static func read(balance: Dictionary, key: String) -> Array[int]:
	var out: Array[int] = []
	var i := 1
	while balance.has("%s_choice_%d" % [key, i]):
		out.append(int(balance["%s_choice_%d" % [key, i]]))
		i += 1
	return out


## The one after `current`; the last wraps to the first, and an unknown value starts the cycle.
static func next(current: int, order: Array[int]) -> int:
	if order.is_empty():
		return current
	return order[(order.find(current) + 1) % order.size()]
