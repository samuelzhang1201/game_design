class_name Map3DImpact
extends RefCounted
## The felt contact of a duel's blow (spec 2026-11-21-infantry-melee-scrum-design.md;
## 交战的时候能够有碰撞感). Pure: read over the seconds since
## the contact instant (Map3DDuel.timing's `contact_at`): the hit-stop both
## figures hold. The struck figure is never moved: its HIT or BLOCK clip is the
## whole reaction. View-only.


## Whether the pair still holds its hit-stop `since_contact` seconds after the blow met.
static func held(since_contact: float, hold_s: float) -> bool:
	return since_contact >= 0.0 and since_contact < hold_s


static func tune_of(repo: DataRepository) -> Dictionary:
	return {"hitstop": repo.bal("map3d_melee_hitstop_s"), "close_back": repo.bal("map3d_melee_close_back_s"),
		"swing_lead": repo.bal("map3d_swing_lead_s")}
