class_name CampaignMessages
extends RefCounted
## The player's words for the kernel's campaign Results (Game.Result): the
## kernel returns codes and the engine's reason (Game.last_error_detail);
## what the menus and the pause screen print is decided here.

static func text(result: int) -> String:
	var detail := Game.last_error_detail
	if result == Game.Result.OK:
		return ""
	if result == Game.Result.OUTDATED:
		return "The army's organisation has changed since this realm was saved; begin a new reign."
	if result == Game.Result.PERSONNEL:
		return "Cannot restore the army's personnel: " + detail
	if result == Game.Result.ORGANIZATION:
		return "Cannot restore the army's organization: " + detail
	if result == Game.Result.CAMPAIGN_INVALID:
		return detail
	return "No saved realm found."  # NO_SAVE, MAP_MISSING
