class_name CampaignMessages
extends RefCounted
## The player's words for the kernel's campaign Results (Kernel.Result): the
## kernel returns codes and its reason (Kernel.last_error_detail, passed in
## as `detail`, a message or a String); what the menus and the pause screen
## print is decided here, in the current language.

static func text(data: DataRepository, state: GameState, result: int, detail: Variant) -> String:
	return Words.text(data, state, message(result, detail))


## The same as a message, for a line that stays on screen: whoever shows it words
## it again when the language changes. Msg.ok() for OK.
static func message(result: int, detail: Variant) -> Dictionary:
	if result == Kernel.Result.OK:
		return Msg.ok()
	if result == Kernel.Result.OUTDATED:
		return Msg.make("campaign.outdated")
	if result == Kernel.Result.PERSONNEL:
		return Msg.make("campaign.personnel", {"why": detail})
	if result == Kernel.Result.ORGANIZATION:
		return Msg.make("campaign.organization", {"why": detail})
	if result == Kernel.Result.CAMPAIGN_INVALID:
		return Msg.make("campaign.invalid", {"why": detail})
	return Msg.make("campaign.no_save")  # NO_SAVE, MAP_MISSING


## The news bar's line when the kernel stopped the day on an error (`why`: a
## message, or a String not moved yet).
static func day_stopped(why: Variant) -> Dictionary:
	return Msg.make("campaign.day_stopped", {"why": why})
