@abstract
class_name StateRecord
extends RefCounted
## The base of a record in GameState: a class with typed fields, held in one of the tables or
## lists GameState.RECORDS names (docs/architecture/KERNEL_INTERNALS.md §4). A class says once
## which of its fields are saved (`_always`, `_sometimes`); saving, reading, copying
## and fingerprinting follow from that.
##
##     class_name Siege extends StateRecord
##     const ALWAYS: Array[String] = ["town", "days"]
##     const SOMETIMES: Array[String] = ["breach"]
##     var town := ""
##     var days := 0
##     var breach := 0            # its value at rest is its "not there"
##     func _always() -> Array[String]: return ALWAYS
##     func _sometimes() -> Array[String]: return SOMETIMES
##     func pass_day() -> void:
##         touch()                # first, in every method that writes
##         days += 1
##
## SHARING. A copy of the state (GameState.copy: a transaction, a what-if, a state handed to a
## reader) holds the same records as the original, and a record that two states hold is never
## changed again. A writer takes the one to change with edit(table, key), which puts a clone in
## the table the first time and hands out that one afterwards:
##
##     (StateRecord.edit(state.sieges, id) as Siege).pass_day()
##
## A class writes that cast once (UnitRoster.edit_of). Whoever held the record before the edit
## still holds the old one: read it again. A field may be assigned by whoever took the record
## with edit (or its class's edit_of, which touches it), and by nobody else; a method of the
## record's own that writes calls touch() first, and touch() refuses a shared record. A new
## record, or an edited clone(), is put in its table as in any dictionary.
##
## PARTS. A field may hold a record, an Array[…] or a Dictionary[…, …] of them: a part, saved
## inside its owner and cloned with it. The typed container says the class. A part has no
## place in a table, so its owner's methods write it, after the owner's own touch().
##
## FLAT PARTS. A part may also write its keys into its owner's row instead of under a key of its
## own, where the save keeps a group of fields flat beside the owner's (`_flat` names those
## fields). Its own `_always` and `_sometimes` are its keys in the row. A class may make it with
## the record (Regiment's groups are always there) or leave it null until the row holds any of
## its keys. A key claimed twice, by the owner and a flat part or
## by two flat parts, is an error when the class's plan is made.
##
##     func _flat() -> Array[String]: return ["march"]
##     var march := March.new()   # March extends StateRecord; its fields are row keys
##
## A table or a list of records hashes by identity: what keys a cache on it adds revision_of(table)
## or revision_of_list(list).

## Set in the test suite, which fails the test that is running: told of every write to a record
## that more than one state holds. With it, a transaction that ends also finds a write that
## called no touch() (StateTx).
static var on_shared_write: Callable

## Moves with every write. A change key: never saved, never read by the simulation.
var revision := 0
## The saved keys the class does not know, kept as saved.
var extra: Dictionary = {}

## Whether more than one state may hold this record (GameState.copy). Never taken back.
var __shared := false
## The `_sometimes` fields saved although they are at rest (a save that has the key, `_hold`).
var __held: Dictionary[String, bool] = {}

## What is known of a class once for all its records, read off an untouched one.
class Plan:
	extends RefCounted
	var blank: StateRecord            ## every field at rest
	var always: Array[String] = []
	var sometimes: Array[String] = []
	var scalars: Array[String] = []   ## numbers, texts, flags: a value is its own copy
	var plain: Array[String] = []     ## arrays, dictionaries, and what may be either
	var parts: Array[String] = []     ## records and containers of them
	var flat: Array[String] = []      ## parts whose keys lie in the owner's row
	var flat_keys: Dictionary[String, Array] = {}   ## a flat part's row keys


static var __plans: Dictionary[Script, Plan] = {}


## The fields every save of this record carries.
@abstract func _always() -> Array[String]


## The fields saved only when they are not at rest, or held.
func _sometimes() -> Array[String]:
	return []


## The fields that hold a flat part: a record whose keys lie in this record's row.
func _flat() -> Array[String]:
	return []


## The fields the class saves, copies and hashes itself, in its own to_dict, read, clone and
## fingerprint: a value no list can carry, such as a MapTarget, which is not a record.
func _by_hand() -> Array[String]:
	return []


## A new record for part `field`, for a field that is null at rest.
func _new_part(field: String) -> StateRecord:
	push_error("%s: no class for the part %s" % [(get_script() as Script).get_global_name(), field])
	return null


# --- Writing ---------------------------------------------------------------------

## The record to write in place of this one: itself, or a clone when it is shared. Its holder
## stores the answer; edit and edit_at do that for a table and a list.
func to_write() -> StateRecord:
	return clone() if __shared else self


static func edit(table: Dictionary, key: Variant) -> StateRecord:
	var record: StateRecord = (table[key] as StateRecord).to_write()
	table[key] = record
	return record


static func edit_at(list: Array, i: int) -> StateRecord:
	var record: StateRecord = (list[i] as StateRecord).to_write()
	list[i] = record
	return record


## A second holder for what a state field holds: its own table or list, the same records.
static func hand_out(value: Variant) -> Variant:
	for record: StateRecord in records_in(value):
		record.__shared = true
	return value.duplicate() if value is Dictionary or value is Array else value


func is_shared() -> bool:
	return __shared


## Called first by every method that writes: the change key moves. A shared record is refused.
func touch() -> void:
	if __shared:
		report_shared_write("%s: written while another state holds it; take it with StateRecord.edit" \
			% (get_script() as Script).get_global_name())
	revision += 1


static func report_shared_write(what: String) -> void:
	push_error(what)
	if on_shared_write.is_valid():
		on_shared_write.call(what)


## Save `field` although it is at rest: that it was set at all says something.
func _hold(field: String) -> void:
	__held[field] = true


func _let_go(field: String) -> void:
	__held.erase(field)


## Save `field` from now on although it may be at rest: for a writer outside the class whose
## write at rest says something (a Dictionary row whose key was set to "" or 0). Touches first.
func keep(field: String) -> void:
	touch()
	_hold(field)


## Put `field` back at rest and no longer held: the save no longer carries it (a Dictionary
## row's erase). A writer, so it touches first.
func unset(field: String) -> void:
	touch()
	set(field, __apart(__plan().blank.get(field)))
	_let_go(field)


## Whether the save carries `field`.
func holds(field: String) -> bool:
	return __held.has(field) or not __at_rest(field)


## One change key for a table of records: moves when any of them is written, added or removed.
static func revision_of(table: Dictionary) -> int:
	var h := table.size()
	for key: Variant in table:
		h = hash([h, key, (table[key] as StateRecord).revision])
	return h


## The same for a list of records.
static func revision_of_list(records: Array) -> int:
	var h := records.size()
	for record: StateRecord in records:
		h = hash([h, record.get_instance_id(), record.revision])
	return h


# --- Saving ----------------------------------------------------------------------

func to_dict() -> Dictionary:
	var plan := __plan()
	var d := {}
	for field in plan.always:
		var value: Variant = get(field)
		d[field] = value if typeof(value) < TYPE_OBJECT else __saved(value)   # a scalar is its own copy
	for field in plan.sometimes:
		if holds(field):
			d[field] = __saved(get(field))
	for field in plan.flat:
		var part: StateRecord = get(field)
		if part != null:
			d.merge(part.to_dict())
	for key: Variant in extra:
		d[key] = __apart(extra[key])
	return d


## Take the fields of a saved record. For a fresh record; a missing key leaves its field at rest.
func read(d: Dictionary) -> void:
	var plan := __plan()
	var known := 0
	for field in plan.always:
		if d.has(field):
			known += 1
			__take(field, d[field])
	for field in plan.sometimes:
		if d.has(field):
			known += 1
			__take(field, d[field])
			if __at_rest(field) and not (field in plan.parts and get(field) == null):
				_hold(field)
	for field in plan.flat:
		var own := {}
		for key: String in plan.flat_keys[field]:
			if d.has(key):
				own[key] = d[key]
		if own.is_empty():
			continue
		known += own.size()
		var part: StateRecord = get(field)
		set(field, __loaded(part if part != null else _new_part(field), own))
	if known == d.size():
		return
	for key: Variant in d:
		if not (key in plan.always or key in plan.sometimes or __flat_has(plan, key)):
			extra[key] = __apart(d[key])


static func save_table(table: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in table:
		out[key] = (table[key] as StateRecord).to_dict()
	return out


static func save_list(list: Array) -> Array:
	return list.map(func(record: StateRecord) -> Dictionary: return record.to_dict())


## Fill the empty typed `table` from a saved one.
static func load_table(saved: Dictionary, table: Dictionary) -> void:
	var of: Script = table.get_typed_value_script()
	for key: Variant in saved:
		table[type_convert(key, table.get_typed_key_builtin())] = __loaded(of.new(), saved[key])


## Fill the empty typed `list` from a saved one.
static func load_list(saved: Array, list: Array) -> void:
	var of: Script = list.get_typed_script()
	for d: Dictionary in saved:
		list.append(__loaded(of.new(), d))


## Points as the save has them: [[x, y], …] whole numbers.
static func to_pairs(points: Array) -> Array:
	var out: Array = []
	for p: Vector2i in points:
		out.append([p.x, p.y])
	return out


## Points back from the save (a JSON number may come back a float).
static func from_pairs(pairs: Array) -> Array:
	var out: Array = []
	for p: Array in pairs:
		out.append(Vector2i(int(p[0]), int(p[1])))
	return out


# --- Copying ---------------------------------------------------------------------

## A record of its own with the same fields: neither sees the other's writes.
func clone() -> StateRecord:
	var c: StateRecord = (get_script() as Script).new()
	__give(c)
	c.revision = revision
	return c


## A clone of a part: a record, a table or a list of them.
static func __clone_of(value: Variant) -> Variant:
	if value is StateRecord:
		return (value as StateRecord).clone()
	if value is Dictionary:
		var table: Dictionary = value.duplicate()   # typed as it was
		for key: Variant in table:
			table[key] = (table[key] as StateRecord).clone()
		return table
	if value is Array:
		var list: Array = value.duplicate()
		for i in list.size():
			list[i] = (list[i] as StateRecord).clone()
		return list
	return value


## A hash of every saved field, read in place (GameState.fingerprints).
func fingerprint() -> int:
	var plan := __plan()
	var values: Array = [extra, __held]
	for field in plan.scalars:
		values.append(get(field))
	for field in plan.plain:
		values.append(get(field))
	for field in plan.parts + plan.flat:
		values.append(fingerprint_of(get(field)))
	return hash(values)


static func fingerprint_of(value: Variant) -> int:
	if value is StateRecord:
		return (value as StateRecord).fingerprint()
	var out: Array = []
	if value is Dictionary:
		for key: Variant in value:
			out.append(key)
			out.append((value[key] as StateRecord).fingerprint())
	elif value is Array:
		for record: StateRecord in value:
			out.append(record.fingerprint())
	return hash(out)


## The records in what a state field holds.
static func records_in(value: Variant) -> Array:
	if value is Dictionary:
		return (value as Dictionary).values()
	return value if value is Array else [value] if value != null else []


## Whether `value` is a record, or a container typed to hold them.
static func holds_records(value: Variant) -> bool:
	match typeof(value):
		TYPE_OBJECT:
			return value is StateRecord
		TYPE_ARRAY:
			return (value as Array).get_typed_builtin() == TYPE_OBJECT
		TYPE_DICTIONARY:
			return (value as Dictionary).get_typed_value_builtin() == TYPE_OBJECT
	return false


# --- Fields, one at a time -------------------------------------------------------

func __plan() -> Plan:
	var script: Script = get_script()
	var plan: Plan = __plans.get(script)
	if plan == null:
		plan = Plan.new()
		__plans[script] = plan
		plan.blank = script.new()
		plan.always = _always()
		plan.sometimes = _sometimes()
		var types := {}
		for p: Dictionary in script.get_script_property_list():
			types[p["name"]] = p["type"]
		for field: String in plan.always + plan.sometimes:
			if types[field] == TYPE_OBJECT or holds_records(plan.blank.get(field)):
				plan.parts.append(field)
			elif types[field] in [TYPE_NIL, TYPE_ARRAY, TYPE_DICTIONARY]:
				plan.plain.append(field)
			else:
				plan.scalars.append(field)
		plan.flat = _flat()
		for field in plan.flat:
			var part: StateRecord = _new_part(field)
			plan.flat_keys[field] = part.row_keys()
		for clash in __clashes(plan):
			push_error("%s: %s" % [script.get_global_name(), clash])
	return plan


## The keys this record writes into a row: its own fields, and those of its flat parts, theirs
## included.
func row_keys() -> Array[String]:
	var plan := __plan()
	var out: Array[String] = plan.always + plan.sometimes
	for field in plan.flat:
		out.append_array(plan.flat_keys[field])
	return out


## The row keys this class claims twice, by its own fields and its flat parts: none, for a
## class whose save can be read back.
func clashes() -> Array[String]:
	return __clashes(__plan())


static func __clashes(plan: Plan) -> Array[String]:
	var out: Array[String] = []
	var claimed: Dictionary[String, String] = {}
	for field in plan.always + plan.sometimes:
		claimed[field] = "its own field"
	for field in plan.flat:
		for key: String in plan.flat_keys[field]:
			if claimed.has(key):
				out.append("the key %s is claimed by the flat part %s and by %s" % [key, field, claimed[key]])
			claimed[key] = "the flat part " + field
	return out


static func __flat_has(plan: Plan, key: Variant) -> bool:
	for field in plan.flat:
		if key in plan.flat_keys[field]:
			return true
	return false


func __at_rest(field: String) -> bool:
	var rest: Variant = __plan().blank.get(field)
	var now: Variant = get(field)
	return typeof(now) == typeof(rest) and now == rest


## Put a copy of every field into `other`, a record of the same class.
func __give(other: StateRecord) -> void:
	var plan := __plan()
	for field in plan.scalars:
		other.set(field, get(field))
	for field in plan.plain:
		other.set(field, __apart(get(field)))
	for field in plan.parts + plan.flat:
		other.set(field, __clone_of(get(field)))
	if not (extra.is_empty() and other.extra.is_empty()):
		other.extra = extra.duplicate(true)
	if not (__held.is_empty() and other.__held.is_empty()):
		other.__held = __held.duplicate()


## Set `field` from its saved value, as the type the field is. A flag is saved as what it is,
## true or false; an old save's 0 and 1, or "0" and "1", read as the flag too.
func __take(field: String, saved: Variant) -> void:
	var now: Variant = get(field)
	if field in __plan().parts:
		if saved == null or (now == null and saved is Dictionary and (saved as Dictionary).is_empty()):
			return   # a part saved empty is none
		if now is Dictionary:
			load_table(saved, now)
		elif now is Array:
			load_list(saved, now)
		else:
			set(field, __loaded(now if now != null else _new_part(field), saved))
		return
	match typeof(now):
		TYPE_BOOL:
			set(field, saved if saved is bool else int(saved) != 0)
		TYPE_INT:
			set(field, int(saved))
		TYPE_FLOAT:
			set(field, float(saved))
		TYPE_ARRAY:
			if saved is Array:
				(now as Array).assign((saved as Array).duplicate(true))
		TYPE_DICTIONARY:
			if saved is Dictionary:
				(now as Dictionary).assign((saved as Dictionary).duplicate(true))
		TYPE_STRING when not saved is Dictionary:   # a text, or a message in its place
			set(field, String(saved))
		_:
			set(field, __apart(saved))


static func __loaded(record: StateRecord, d: Dictionary) -> StateRecord:
	record.read(d)
	return record


static func __saved(value: Variant) -> Variant:
	if not holds_records(value):
		return __apart(value)
	if value is Dictionary:
		return save_table(value)
	return save_list(value) if value is Array else (value as StateRecord).to_dict()


## A plain value that shares nothing with `value`.
static func __apart(value: Variant) -> Variant:
	return value.duplicate(true) if value is Dictionary or value is Array else value
