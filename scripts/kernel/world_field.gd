class_name WorldField
extends WordedRow
## A field the world ledger can move (WorldLedger): a row of data/realm/world_schema.csv.

## The two fields of a province's people.
const PEOPLE: Array[String] = ["rural_population", "urban_population"]
const SEP := "."
const WILDCARD := "*"

var path := ""                        ## "*" for any code (schema_for)
var type := "float"                   ## "int", "float" or "enum"
var lowest := -INF
var highest := INF
var enum_values: Array[String] = []   ## the words an enum may hold; none given: any
var good_direction := 0               ## for the crown: 1 up, -1 down
var llm_cap := 0.0                    ## how far one answer of the model may move it, 0: not at all
var alias_to := ""                    ## the field that holds its value instead
var alias_scale_key := ""             ## balance.csv's: this much of that one a unit of this
var label := ""


static func of(line: CsvLine) -> WorldField:
	var out := WorldField.new()
	out.path = line.text("path")
	out.type = line.text("type")
	if line.text("min") != "":
		out.lowest = line.number("min")
	if line.text("max") != "":
		out.highest = line.number("max")
	out.enum_values = line.parts("enum_values")
	out.good_direction = line.whole("good_direction")
	out.llm_cap = line.number("llm_cap")
	out.alias_to = line.text("alias_to")
	out.alias_scale_key = line.text("alias_scale_key")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)


## Substitutes realm slots in any segment.
static func resolve(data: DataRepository, at: String) -> String:
	var parts := at.split(SEP)
	for i in parts.size():
		if data.realm_bindings.has(parts[i]):
			parts[i] = String(data.realm_bindings[parts[i]])
	return SEP.join(parts)

## The schema row governing a path: same segment count, every non-wildcard
## segment equal after slot resolution, fewest wildcards wins. Null if none.
## Kept on the repository: the answer is a pure function of the pack's schema
## table and realm bindings, and the search is a walk of the whole table
## (unkept, on every ledger read, that is 75 of the 87 us a manor's month
## costs). Code that rewrites `world_schema` after load drops the bucket.
static func schema_for(data: DataRepository, at: String) -> WorldField:
	var kept := data.derived_cache.bucket(&"world_field")   # path -> its row
	if kept.has(at):
		return kept[at]
	var row := __match_schema(data, at)
	# The pack's own paths are a few thousand; a caller inventing paths
	# without end starts over rather than growing without bound.
	if kept.size() > 8192:
		kept.clear()
	kept[at] = row
	return row

## A field's authored name (world_schema.csv), the field's code for a path no row governs.
static func label_of(data: DataRepository, at: String) -> Variant:
	var field := schema_for(data, at)
	return field.named() if field != null and field.label != "" else at.get_slice(SEP, at.get_slice_count(SEP) - 1).replace("_", " ")


static func __match_schema(data: DataRepository, at: String) -> WorldField:
	var parts := resolve(data, at).split(SEP)
	var best: WorldField = null
	var best_wild := 1 << 30
	for row: WorldField in data.world_schema:
		var pat := resolve(data, row.path).split(SEP)
		if pat.size() != parts.size():
			continue
		var wild := 0
		var ok := true
		for i in parts.size():
			if pat[i] == WILDCARD:
				wild += 1
			elif pat[i] != parts[i]:
				ok = false
				break
		if ok and wild < best_wild:
			best = row
			best_wild = wild
	return best

static func polarity_of(data: DataRepository, at: String) -> int:
	var field := schema_for(data, at)
	return field.good_direction if field != null else 0


static func people_path(province: String, field: String) -> String:
	return "economy.provinces.%s.%s" % [province, field]
