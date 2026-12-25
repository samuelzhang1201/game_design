class_name DebateLines
extends RefCounted
## The model's words for a council debate, both speeches of one reply (Voicer.debate). Words
## only: who argues, about what and what a ruling does are the kernel's (CouncilDebates).

var favours := ""   ## what the one who approves says
var opposes := ""   ## what the other answers
var heard: Array[String] = []   ## which of the two has said theirs before the king, so it is remembered once


## What `who`, one of the two of `debate`, says.
func of(debate: CouncilDebate, who: String) -> String:
	return favours if who == debate.favours else opposes
