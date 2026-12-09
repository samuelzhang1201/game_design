class_name NewsDate
extends RefCounted
## The date a headline carries (owner 2026-10-06: 顶栏日期滞后一天): what a
## day's END brings is dated the day that ended while GameRoot tells of it
## (it pins Session.news_day, then sets it back to -1); anything else is dated
## the day running. A screen concern: the kernel holds none of it, and the pin
## is the session's, not the process's (#513 step 2).

## The absolute day a headline published now is dated: `pinned` when it is a
## day (> 0), else `state`'s (0 with no reign).
static func day(state: GameState, pinned := -1) -> int:
	if pinned > 0:
		return pinned
	return state.absolute_day() if state != null else 0
