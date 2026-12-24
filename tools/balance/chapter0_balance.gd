extends SceneTree
## The hungry year measured (docs/design/PROLOGUE_ACTS.md §3.4): Act I played
## under each policy (tools/balance/chapter0_policies.gd, which names them), one CSV
## line each: the four figures when the last reckoning opens (C0-12 or C0-12P,
## whose answer reads the bond), the civil stores when C0-07 opens, the peak
## unrest before the harvest and the lean year's share of it, and the ending.
##   Godot --headless --path . -s tools/balance/chapter0_balance.gd [-- --policies first,last,random:1-8 --seed 44]
## `random:N` is random1 … randomN, `random:A-B` randomA … randomB. The default
## is the six named policies.

const Policies := preload("res://tools/balance/chapter0_policies.gd")


func _init() -> void:
	var names := "first,last,costliest,cheapest,aggressive,gentle"
	var seed_value := 44
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		if args[i] == "--policies":
			names = args[i + 1]
		if args[i] == "--seed":
			seed_value = int(args[i + 1])
	var repo := DataRepository.load_all("res://data")
	if repo == null:
		push_error("chapter0_balance: %s" % DataRepository.last_error)
		quit(1)
		return
	var policies: Array = []
	for n: String in names.split(",", false):
		if n.begins_with("random:"):
			var span := n.substr(7).split("-")
			for k in range(int(span[0]) if span.size() > 1 else 1, int(span[span.size() - 1]) + 1):
				policies.append("random%d" % k)
		else:
			policies.append(n)
	print("policy,ending,treasury,grain,unrest,content,c0_07_grain,peak_unrest,hunger_unrest,day,picked")
	var player := Policies.new(repo)
	for p: String in policies:
		var r: Dictionary = player.play(p, seed_value)
		if String(r["error"]) != "":
			print("%s,%s" % [p, r["error"]])
			continue
		var at: Dictionary = r["at_12"]
		var picked: Array = []
		for id: String in r["beats"]:
			picked.append("%s/%s" % [id, (r["picked"] as Dictionary).get(id, "")])
		print("%s,%s,%d,%d,%.1f,%.1f,%d,%.1f,%.1f,%d,%s" % [p, r["ending"], int(at.get("treasury", 0)),
			int(at.get("grain", 0)), float(at.get("unrest", 0)), float(at.get("content", 0)),
			int((r["at_07"] as Dictionary).get("grain", 0)), float(r["peak_unrest"]),
			float(r["hunger_unrest"]), int(r["day"]), " ".join(picked)])
	quit(0)
