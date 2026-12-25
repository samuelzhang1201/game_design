class_name TitleCard
extends WordedRow
## A full-screen card of the chapter: a row of data/story/chapter_cards.csv (ChapterCards).

var card_id := ""
var variant := ""    ## one of several texts of the same card, or ""
var requires := ""   ## TriggerDsl
var to_tick := 0     ## the last month it may still come, 0 for no end
var title := ""
var line := ""
var picture := ""    ## a file under assets/2D/; a card with none is not shown


static func of(row: CsvLine) -> TitleCard:
	var out := TitleCard.new()
	out.card_id = row.text("card_id")
	out.variant = row.text("variant")
	out.requires = row.text("requires")
	out.to_tick = row.whole("to_tick") if row.text("to_tick") != "" else 0
	out.title = row.text("title")
	out.line = row.text("line")
	out.picture = row.text("picture")
	return out


func titled() -> Variant:
	return said("title", title)


func told() -> Variant:
	return said("line", line)
