class_name FactCardSection
extends WordedRow
## A heading of a map card and the facts under it: a row of
## data/screens/ui/fact_card_sections.csv.

const EACH_ON_A_LINE := 1   ## `list`: a fact's items one a line
const SENTENCES := 2        ## `list`: a fact's words across the whole card
const AT_THE_FOOT := 3      ## `list`: the same, last on the card, below its orders and its log

var section := ""
var label := ""
var fields: Array[String] = []   ## its facts' codes, or their labels' message keys, in order
var list := 0
var cards: Array[String] = []    ## the kinds of card it stands on


static func of(line: CsvLine) -> FactCardSection:
	var out := FactCardSection.new()
	out.section = line.text("section")
	out.label = line.text("label")
	out.fields = line.parts("fields")
	out.list = line.whole("list")
	out.cards = line.parts("cards")
	return out


func named() -> Variant:
	return said("label", label)
