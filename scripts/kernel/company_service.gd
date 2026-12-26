class_name CompanyService
extends StateRecord
## A hired company's service with the crown: GameState.companies, by the company's code, from the day
## it is paid for. One hired again has a new record. Companies is the one that writes it.

const DISMISSED := "dismissed"
const UNPAID := "unpaid"
const LOST := "lost"

const ALWAYS: Array[String] = ["hired_day", "comes_day", "left_day", "left_why"]

var hired_day := 0
var comes_day := 0     ## the day it is due at the capital
var left_day := -1     ## the day its service ended, -1 until then
var left_why := ""     ## DISMISSED, UNPAID or LOST; "" while it lasts


static func of(today: int, days: int) -> CompanyService:
	var out := CompanyService.new()
	out.hired_day = today
	out.comes_day = today + days
	return out


static func edit_of(state: GameState, company: String) -> CompanyService:
	return edit(state.companies, company) as CompanyService


func lasts() -> bool:
	return left_day < 0


func end(today: int, why: String) -> void:
	touch()
	left_day = today
	left_why = why


func _always() -> Array[String]:
	return ALWAYS


func clone() -> CompanyService:
	return super() as CompanyService
