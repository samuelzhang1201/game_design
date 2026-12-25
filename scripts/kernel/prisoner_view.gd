class_name PrisonerView
extends RefCounted
## The captives and the agreements about them as `player_realm`'s crown knows them
## (BattlePresentation.prisoner_view).

var player_realm := ""
## The batches that still hold somebody.
var batches: Array[KingReport.CustodyReading] = []
var proposals: Array[Proposal] = []
var current_count := 0
var historical_captured := 0
## Realm code -> its name.
var realm_labels: Dictionary[String, Variant] = {}
var next_proposal_id := ""


class Proposal:
	extends RefCounted
	var id := ""
	## As the king has it (PrisonerCommunications.projection), as are `reason`, `consents` and `result`.
	var status := ""
	var reason: Variant = ""
	var request: PrisonerProposal.Terms = null
	var required_parties: Array[String] = []
	var consents: Dictionary[String, bool] = {}
	## What was done; null until he knows of it.
	var result: PrisonerProposal.Settlement = null
	## Of a ransom; null for the rest.
	var valuation: PrisonerProposal.Valuation = null
	## Holder code -> its name, for the holders `result` pays.
	var holder_labels: Dictionary[String, Variant] = {}
