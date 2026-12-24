class_name LedgerPicture
extends RefCounted
## What the LEDGER shows at one moment (Ledger.galaxy): its stars, the
## links between them, and the loops. Made afresh for each reading; who gets one only reads it.

var day := 0                 ## GameState.absolute_day of the reading
var stars: Array[Star] = []
var links: Array[LedgerLink] = []
var loops: Array[Loop] = []
## A folded instance's id -> its province's star's id. A folded instance has no star.
var folded: Dictionary[String, String] = {}


## One thing of the realm, or a type's own sphere (id "type:<type>").
class Star:
	extends RefCounted
	var id := ""
	var type := ""              ## data/ledger/ledger_types.csv's type_id
	var label: Variant = ""     ## a String or a message
	var planned := false        ## its type is not built yet: a ghost
	var cluster := ""           ## the galaxy's cluster it stands in
	var gauges: Array[Gauge] = []
	## How many of each type fold into this province's star: type -> count.
	var folds: Dictionary[String, int] = {}
	var home_id := ""           ## the province's star a manor, town or building stands round, "" for none

	## How many instances fold into it, of every type.
	func folded_count() -> int:
		var n := 0
		for of_type: int in folds.values():
			n += of_type
		return n


## A whole number drawn as a bar under a star.
class Gauge:
	extends RefCounted
	var key := ""
	var label: Variant = ""   ## a String or a message
	var value := 0
	var most := 0             ## the full bar

	func _init(p_key: String, p_label: Variant, p_value: int, p_most: int) -> void:
		key = p_key
		label = p_label
		value = p_value
		most = p_most


## A loop of link types (data/ledger/ledger_loops.csv).
class Loop:
	extends RefCounted
	var id := ""
	var kind := ""                     ## virtuous or vicious
	var link_types: Array[String] = []
	var running := false


## The star of that id, null for none.
func star(id: String) -> Star:
	for s in stars:
		if s.id == id:
			return s
	return null


## This picture with every label put through `say` (label -> String), for a view that draws
## words; the links and the loops are the same ones.
func relabelled(say: Callable) -> LedgerPicture:
	var p := LedgerPicture.new()
	p.day = day
	p.links = links
	p.loops = loops
	p.folded = folded
	for s in stars:
		var t := Star.new()
		t.id = s.id
		t.type = s.type
		t.label = say.call(s.label)
		t.planned = s.planned
		t.cluster = s.cluster
		t.folds = s.folds
		t.home_id = s.home_id
		for g in s.gauges:
			t.gauges.append(Gauge.new(g.key, say.call(g.label), g.value, g.most))
		p.stars.append(t)
	return p
