class_name CampaignMessages
extends RefCounted
## The player's words for the kernel's campaign Results (Kernel.Result): the
## kernel returns codes and its reason (Kernel.last_error_detail, passed in
## as `detail`); what the menus and the pause screen print is decided here.

static func text(result: int, detail: String) -> String:
	if result == Kernel.Result.OK:
		return ""
	if result == Kernel.Result.OUTDATED:
		return "The army's organisation has changed since this realm was saved; begin a new reign."
	if result == Kernel.Result.PERSONNEL:
		return "Cannot restore the army's personnel: " + detail
	if result == Kernel.Result.ORGANIZATION:
		return "Cannot restore the army's organization: " + detail
	if result == Kernel.Result.CAMPAIGN_INVALID:
		return detail
	return "No saved realm found."  # NO_SAVE, MAP_MISSING
