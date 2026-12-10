class_name CampaignMessages
extends RefCounted
## The player's words for the kernel's campaign Results (Kernel.Result): the
## kernel returns codes and its reason (Kernel.last_error_detail, passed in
## as `detail`, a message or a String); what the menus and the pause screen
## print is decided here, in the current language.

static func text(data: DataRepository, state: GameState, result: int, detail: Variant) -> String:
	if result == Kernel.Result.OK:
		return ""
	if result == Kernel.Result.OUTDATED:
		return Words.text(data, state, Msg.make("campaign.outdated"))
	if result == Kernel.Result.PERSONNEL:
		return Words.text(data, state, Msg.make("campaign.personnel", {"why": detail}))
	if result == Kernel.Result.ORGANIZATION:
		return Words.text(data, state, Msg.make("campaign.organization", {"why": detail}))
	if result == Kernel.Result.CAMPAIGN_INVALID:
		return Words.text(data, state, Msg.make("campaign.invalid", {"why": detail}))
	return Words.text(data, state, Msg.make("campaign.no_save"))  # NO_SAVE, MAP_MISSING


## The news bar's line when the kernel stopped the day on an error (`why`: a
## message, or a String not moved yet).
static func day_stopped(data: DataRepository, state: GameState, why: Variant) -> String:
	return Words.text(data, state, Msg.make("campaign.day_stopped", {"why": why}))
