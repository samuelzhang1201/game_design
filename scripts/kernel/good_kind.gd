class_name GoodKind
extends WordedRow
## A good of the world: a row of a map pack's economy/goods.csv. What it is worth is its GoodWorth
## (DataRepository.goods_economy_of).

const FOOD := "food"

var good_code := ""
var label := ""
var tags: Array[String] = []   ## what it is filed under, the first above all


static func of(line: CsvLine) -> GoodKind:
	var out := GoodKind.new()
	out.good_code = line.text("good_code")
	out.label = line.text("label")
	out.tags = line.parts("tags")
	return out


func named() -> Variant:
	return said("label", label)


func first_tag() -> String:
	return tags[0] if not tags.is_empty() else ""


func is_food() -> bool:
	return tags.has(FOOD)
