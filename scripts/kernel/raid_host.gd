class_name RaidHost
extends RefCounted
## A host that makes war on the crown: a row of the pack's military/raid_hosts.csv, which the raider
## realm raises, or the rebels', made from GameState.revolt (HostMind.row_of).

## The roles (role).
const ROLE_MAIN := "main"
const ROLE_RAIDER := "raider"
const ROLE_RESERVE := "reserve"
const ROLE_REBEL := "rebel"
## The roles of the second wave, the invasion itself (HostMind.hosts_in).
const INVASION := ROLE_MAIN + "|" + ROLE_RESERVE

var host_code := ""
var regiments: Array[String] = []   ## a pack regiment, every land unit split from it, or one unit
var camp_day := 0                   ## the day it stands at its camp
var appear_day := 0                 ## the day it sets out
var role := ""                      ## main, raider, reserve or rebel: its AiDoctrine
var start_px := Vector2.ZERO        ## its camp, in pack px
var stays_if_flag := ""             ## the story's flag that keeps it home, "" for none


static func of(line: CsvLine) -> RaidHost:
	var out := RaidHost.new()
	out.host_code = line.text("host_code")
	out.regiments = line.parts("regiments")
	out.camp_day = line.whole("camp_day")
	out.appear_day = line.whole("appear_day")
	out.role = line.text("role")
	out.start_px = line.point("start_x", "start_y")
	if line.has("stays_if_flag"):
		out.stays_if_flag = line.text("stays_if_flag")
	return out
