class_name RevoltCommand
extends RefCounted
## The regiments that follow a person into a revolt, whatever house they belong to: a row of
## data/council/revolt_commands.csv. They go as far as that person will (Revolts).

var faction_id := ""
var person := ""
var requires := ""   ## TriggerDsl; the row counts while it holds
var command := ""    ## those raised in its provinces (DataRepository.commands); "" for the one regiment the person serves in


static func of(line: CsvLine) -> RevoltCommand:
	var out := RevoltCommand.new()
	out.faction_id = line.text("faction_id")
	out.person = line.text("person")
	out.requires = line.text("requires")
	out.command = line.text("command")
	return out
