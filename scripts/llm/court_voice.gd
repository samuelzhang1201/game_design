class_name CourtVoice
extends Node
## The kernel's LLM seam: the OpenAIClient and the Voicer wrapped around it,
## made on first use and torn down with each reign. The session owns one as its
## child and asks it for the voicer; nothing else holds the client.
## Kept out of the kernel so it holds the campaign, not network Nodes.

var __client: Node
var __voicer: Voicer


## The voicer, made on first use: a real OpenAIClient unless a fake was given
## (use_client).
func voicer() -> Voicer:
	if __voicer == null:
		__client = OpenAIClient.new()
		add_child(__client)
		__voicer = Voicer.new(__client)
		add_child(__voicer)
	return __voicer


## Tears down whatever seam the last reign left, real or fake, so the next
## call makes a clean one. Without this, a session that outlives one reign (a
## test file's, shared by its tests) could keep a Voicer wrapping a client a previous test freed, and
## the next order would connect a signal on a freed object.
func reset() -> void:
	if __voicer != null:
		__voicer.queue_free()
		__voicer = null
	if __client != null:
		__client.queue_free()
		__client = null


## Test seam: a fake client (the OpenAIClient signal and method surface), so
## tests run Voicer's real parsing and validation with no network call. The
## fake stays the caller's Node.
func use_client(fake: Node) -> void:
	reset()
	__voicer = Voicer.new(fake)
	add_child(__voicer)


## GUT can tear the SceneTree down between full runs; the seam's Nodes go
## with it, or GUT's ObjectDB leak check fires at exit.
func _exit_tree() -> void:
	reset()
