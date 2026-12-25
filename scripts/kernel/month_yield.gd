class_name MonthYield
extends RefCounted
## What a month brings, in whole gold: the tax, the strategic goods and the civil goods of a
## province, of the realm, or of one purse's share of it (RealmEconomy). Derived, not saved.

var tax := 0
var strategic := 0
var civil := 0


func _init(p_tax := 0, p_strategic := 0, p_civil := 0) -> void:
	tax = p_tax
	strategic = p_strategic
	civil = p_civil


func add(other: MonthYield) -> void:
	tax += other.tax
	strategic += other.strategic
	civil += other.civil


## One of the three by its name, as a table names it.
func of(pool: String) -> int:
	match pool:
		"tax": return tax
		"strategic": return strategic
		"civil": return civil
	return 0


func same_as(other: MonthYield) -> bool:
	return tax == other.tax and strategic == other.strategic and civil == other.civil


func _to_string() -> String:
	return "tax %d, strategic %d, civil %d" % [tax, strategic, civil]
