extends RefCounted
## The kernel's view classes against plain rows: a test compares two views by what they say
## (assert_eq compares objects by reference) and hands a screen a view it writes as a row.


## `value` with every object in it as the row of its fields.
static func of(value: Variant) -> Variant:
	if value is StateRecord:
		return (value as StateRecord).to_dict()
	if value is Array:
		return (value as Array).map(of)
	if value is Dictionary:
		var table := {}
		for key: Variant in value:
			table[key] = of(value[key])
		return table
	if value is RefCounted and (value as RefCounted).get_script() != null:
		var row := {}
		for property: Dictionary in (value as RefCounted).get_property_list():
			if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				row[property["name"]] = of((value as RefCounted).get(property["name"]))
		return row
	return value


## `view` with the fields `row` names set to what it says.
static func fill(view: Object, row: Dictionary) -> Object:
	for field: String in row:
		var held: Variant = view.get(field)
		# a typed list or table takes the row's plain one only by assign
		if held is Array and (held as Array).is_typed():
			(held as Array).assign(row[field])
		elif held is Dictionary and (held as Dictionary).is_typed():
			(held as Dictionary).assign(row[field])
		else:
			view.set(field, row[field])
	return view
