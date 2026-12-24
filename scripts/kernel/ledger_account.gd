class_name LedgerAccount
extends RefCounted
## One account of a LEDGER line's flow: a figure or words, whose they are and
## how old. A line has as many as there are people who tell it differently.
## Made once and not changed afterwards but by `and_by`.

## `value` of a line that is a tie: it has no figure.
const TIE := -1
## `value` of a flow the crown has only in words (`text`).
const IN_WORDS := -2
## Intel's levels, the best first.
const LEVELS := ["full", "general", "basic"]

var value := TIE
var text: Variant = ""     ## the figure or the words, a String or a message
var source: Variant = ""   ## who says so, a String or a message
var day := 0               ## GameState.absolute_day of the telling
var level := "full"


func _init(p_value: int, p_text: Variant, p_source: Variant, p_day: int, p_level := "full") -> void:
	value = p_value
	text = p_text
	source = p_source
	day = p_day
	level = p_level


## A figure somebody of the crown's own gives.
static func figure(p_value: int, p_source: Variant, p_day: int) -> LedgerAccount:
	return LedgerAccount.new(p_value, Intel.num(p_value), p_source, p_day)


## The same figure told by `other` too.
func and_by(other: LedgerAccount) -> void:
	source = Msg.make("ledger.source.both", {"first": source, "next": other.source})


func is_worse_than(other: LedgerAccount) -> bool:
	return LEVELS.find(level) > LEVELS.find(other.level)


## This account and `other`'s as one, for two lines drawn as one: a figure
## only while both are figures at one level, else words at the worse level
## (never words added to numbers). The words bring their source with them;
## between two of one level this one's stays.
func plus(other: LedgerAccount) -> LedgerAccount:
	var words := value == IN_WORDS or other.value == IN_WORDS or level != other.level
	var worse := other if other.is_worse_than(self) else self
	var since := mini(day, other.day)
	if words:
		return LedgerAccount.new(IN_WORDS, worse.text, worse.source, since, worse.level)
	var sum := TIE if value < 0 and other.value < 0 else maxi(value, 0) + maxi(other.value, 0)
	return LedgerAccount.new(sum, Intel.num(sum) if sum >= 0 else "", source, since, level)
