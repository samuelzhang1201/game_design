class_name OpeningNarration
extends RefCounted
## The opening background narration, cut into SEGMENTS: one
## topic a page, each in ONE audience-window box with no scrolling, the player
## pressing Continue to turn the page. The words are DATA in
## game_story/chapter_0/game_start.md: a `## left` / `## right` heading opens
## a segment and names the side of the box whose portrait speaks (left = Lord
## Malvern, right = the player's king); text before the first heading is
## ignored. {player_realm}-style tokens are filled from the loaded pack.

const PATH := "res://game_story/chapter_0/game_start.md"
const LEFT_ID := "char_lord_malvern"
const RIGHT_ID := "you"


## One page of it, as the stage plays it: nameless, its side's portrait lit.
class Page extends ConversationBeats.Beat:
	var side := ""     ## "left" or "right"
	var text := ""
	var number := 1    ## which page it is, from 1
	var count := 1     ## of how many
	var path := ""     ## the document it is read from

	func _init() -> void:
		speaker = ""

	func is_authored() -> bool:
		return true

	func is_last() -> bool:
		return number >= count

	## Reads its words again, in the current language.
	func reword(data: DataRepository) -> void:
		var pages := OpeningNarration.pages(data, path)
		if number <= pages.size():
			text = pages[number - 1].text


## The pages in reading order. Empty when the file is absent.
static func pages(data: DataRepository, path: String = PATH) -> Array[Page]:
	var out: Array[Page] = []
	var told := StorySource.path_for(path, TranslationServer.get_locale())
	if not FileAccess.file_exists(told):
		return out
	var lines: Array[String] = []
	for raw in FileAccess.get_file_as_string(told).split("\n"):
		var l := raw.strip_edges()
		if l.begins_with("## "):
			__fill(out, lines, data)
			var page := Page.new()
			page.side = l.substr(3).strip_edges().to_lower()
			page.path = path
			page.number = out.size() + 1
			out.append(page)
			lines.clear()
		elif not l.begins_with("#"):
			lines.append(l.replace("**", ""))
	__fill(out, lines, data)
	for page in out:
		page.count = out.size()
	return out


## The pages as the stage takes them.
static func beats(data: DataRepository) -> Array[ConversationBeats.Beat]:
	var out: Array[ConversationBeats.Beat] = []
	out.assign(pages(data))
	return out


## The lines read under a heading are its page's; those before the first are nobody's.
static func __fill(out: Array[Page], lines: Array[String], data: DataRepository) -> void:
	if not out.is_empty():
		out[-1].text = data.fill_realms("\n".join(lines).strip_edges())
