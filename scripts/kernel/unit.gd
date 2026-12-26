class_name Unit
extends StateRecord
## One unit of a kingdom's army: a row of GameState.army_roster, keyed by its code (the pack's
## regiments split into units once, ArmySplit). What a unit IS: its realm, its home province, its
## name, where the pack places it, its men by arm, whether it is a fleet or the royal household,
## the regiment it was split from, the town it camps by, and the pack rows its men came from.
## Where it stands and what it does now is its Regiment (GameState.regiments, foes).
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read with Units.row (null for none),
## assign after Unit.edit_of.
##
## Each field is saved as what it is. An old save wrote every value as text ("0"/"1" for the
## flags, "650" for men, "1314.160" for a coordinate); read takes it as the type of the field.

## The arms a unit counts its men in: the keys of military/unit_types.csv.
const ARMS: Array[String] = ["infantry", "archers", "cavalry", "artillery", "fleet", "axemen",
	"heavy_infantry", "militia"]
const ALWAYS: Array[String] = ["regiment_code", "kingdom_code", "province_code", "label", "x", "y",
	"infantry", "archers", "cavalry", "artillery", "fleet", "axemen", "heavy_infantry", "militia",
	"is_naval", "is_royal", "parent_code", "camp_town"]
## A unit split from another (MilitaryReorganization, TownMilitia, RecruitmentSystem), the figure a
## town's militia is drawn with, and its source parts: a save from before they were kept has no
## such key, and ArmySplit.saved_sources rebuilds them for it (`holds("source_parts")`). And the
## company for hire it is (Companies).
const SOMETIMES: Array[String] = ["organization_arm", "organization_parent", "organization_reason",
	"figure", "source_parts", "company"]

var regiment_code := ""
var kingdom_code := ""
var province_code := ""
var label := ""
## Where the pack places it, pack px.
var x := 0.0
var y := 0.0
var infantry := 0
var archers := 0
var cavalry := 0
var artillery := 0
var fleet := 0
var axemen := 0
var heavy_infantry := 0
var militia := 0
var is_naval := false
var is_royal := false
## The regiment of the pack it was split from; "" for a fleet or a whole regiment.
var parent_code := ""
var camp_town := ""
var source_parts: Array[Part] = []
## The arm it was raised in, the unit it was split from and why (a message).
var organization_arm := ""
var organization_parent := ""
var organization_reason: Variant = null
## The figure it is drawn with when not its arm's (TownMilitia.FIGURE); "" for its arm's.
var figure := ""
## Its company's code (data/army/companies.csv), "" for every other unit.
var company := ""


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## A unit from a row shaped as its save.
static func from_row(d: Dictionary) -> Unit:
	var u := Unit.new()
	u.read(d)
	return u


## A regiment the pack opens with, whole, as a unit.
static func of(opening: OpeningRegiment) -> Unit:
	var u := Unit.new()
	u.regiment_code = opening.regiment_code
	u.kingdom_code = opening.kingdom_code
	u.province_code = opening.province_code
	u.label = opening.label
	u.x = opening.x
	u.y = opening.y
	for arm in opening.men:
		u.set_men(arm, opening.men[arm])
	u.is_naval = opening.is_naval
	return u


## The unit `code` to write, or null when the state has no row for it. Its change key has
## moved already, so a plain assignment to a field after it is seen by every cache.
static func edit_of(state: GameState, code: String) -> Unit:
	if not state.army_roster.has(code):
		return null
	var u := StateRecord.edit(state.army_roster, code) as Unit
	u.touch()
	return u


## Its men in `arm` (one of ARMS); 0 for any other key.
func men(arm: String) -> int:
	return int(get(arm)) if arm in ARMS else 0


## Its men by arm, every arm of ARMS: the counts a battle or a matchup weighs.
func arms() -> Dictionary:
	var out := {}
	for arm: String in ARMS:
		out[arm] = get(arm)
	return out


## Its men in `arm` set to `count`. A writer, so it touches first.
func set_men(arm: String, count: int) -> void:
	touch()
	set(arm, count)


## Its source parts set from dictionaries shaped as a Part's save (ArmySplit.saved_sources).
func set_parts(parts: Array) -> void:
	touch()
	_hold("source_parts")
	source_parts.assign(parts.map(func(d: Dictionary) -> Part: return Part.of(d)))


## Where the pack places it, pack px.
func at_px() -> Vector2:
	return Vector2(x, y)


## Its place set to `px`, rounded to the thousandth of a pixel as a row of the pack is.
func put_px(px: Vector2) -> void:
	touch()
	x = ("%.3f" % px.x).to_float()
	y = ("%.3f" % px.y).to_float()


func clone() -> Unit:
	return super() as Unit


## One pack row its men came from: its code and province, the arm, how many pieces of
## equipment, and the crew a piece needs.
class Part:
	extends StateRecord
	const ALWAYS: Array[String] = ["regiment_code", "province_code", "arm", "equipment_count",
		"crew_per_element"]
	## A part an old save's migration estimated: why, and on what basis.
	const SOMETIMES: Array[String] = ["origin_basis", "origin_reason"]
	var regiment_code := ""
	var province_code := ""
	var arm := ""
	var equipment_count := 0
	var crew_per_element := 0
	var origin_basis := ""
	var origin_reason: Variant = null

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	static func of(d: Dictionary) -> Part:
		var p := Part.new()
		p.read(d)
		return p
