class_name NewsDate
extends RefCounted
## The date a headline carries (owner 2026-10-06: 顶栏日期滞后一天): what a
## day's END brings is dated the day that ended while GameRoot tells of it
## (dated_to(day) ... dated_to(-1)); anything else is dated the day running.
## A screen concern: the kernel (Game) holds none of it.

static var __day := -1

static func dated_to(abs_day: int) -> void:
	__day = abs_day

## The absolute day a headline published now is dated: the pinned day, else
## `state`'s (0 with no reign).
static func day(state: GameState) -> int:
	if __day > 0:
		return __day
	return state.absolute_day() if state != null else 0
