class_name BattleMapView
extends RefCounted
## What the 3D map is told of the crown's battles (BattlePresentation.map_snapshot), made new for
## each call.

## Unit code -> its battle's action (GARRISON, ATTACK, DEFEND): a foe the crown sees in a fought
## battle reads ATTACK whatever its order.
var map_units: Dictionary[String, String] = {}
var battle_signals: Array[Flag] = []
var duel_shows: Array[DuelShow] = []
var envoy_shows: Array[EnvoyShow] = []
var rite_shows: Array[RiteShow] = []
var fields: Array[Site] = []


## Whether two lists of sites say the same, battle for battle.
static func same_sites(a: Array[Site], b: Array[Site]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i].id != b[i].id or a[i].place != b[i].place or a[i].at_pack != b[i].at_pack or a[i].units != b[i].units:
			return false
	return true


## A signal that stands by a unit: a red flag ("refusal") or a herald ("herald").
class Flag:
	extends RefCounted
	var key := ""
	var kind := ""
	var unit_code := ""


## A champions' duel fought on this day, to be played once; `winner` and `crown_side` are sides.
class DuelShow:
	extends RefCounted
	var key := ""
	var crown_code := ""
	var enemy_code := ""
	var crown_side := ""
	var winner := ""
	var fate := ""
	var passes := 0


## Envoys that ride out while the king has a choice to make, each from a unit of his side.
class EnvoyShow:
	extends RefCounted
	var key := ""
	var crown_code := ""
	var enemy_code := ""
	var crown_realm := ""
	var enemy_realm := ""


## What the king did for his men on this day (BattleRite.KingsRite), to be played once.
class RiteShow:
	extends RefCounted
	var key := ""
	var kind := ""
	var king_code := ""  ## the unit before which he does it
	var man_code := ""  ## the banneret's, "" for another rite
	var realm := ""  ## the crown's, whose flag is unfurled
	var line_codes: Array[String] = []  ## every unit of the crown's there


## One battle of the crown's: where it is, and the units in it the crown sees.
class Site:
	extends RefCounted
	var id := -1
	var place: Variant = ""
	var at_pack := Vector2.ZERO
	var units: Array[String] = []
