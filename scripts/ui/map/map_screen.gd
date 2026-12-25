class_name MapScreen
extends RefCounted
## The map screen's wiring: it hands the 3D map view what
## to draw (Map3DView.feed, from the session) and connects the panels that open
## on the view's signals: the fact card (MapDetailPanel), the hovered country
## (CountryPanel) and the order menus (ArmyOrderMenu). The view itself names
## no screen and reads no session; a click on the map is a signal, and the
## panels decide what opens.

## Put a map view in `panel`: `given` (the title's, already loaded) or a new
## one, fed from the panel's session, with card, country, order and hover
## wired. Returns the view.
static func attach(panel: Control, detail: MapDetailPanel = null, country: CountryPanel = null,
		on_hover: Callable = Callable(), orders: ArmyOrderMenu = null, given: Map3DView = null) -> Map3DView:
	var session := Session.of(panel)
	var view := given if given != null else feed_from(Map3DView.create(session.kernel.data), session)
	panel.add_child(view)
	view.visible = false
	if detail != null:
		detail.follow(view)
		detail.closed.connect(view.clear_selection)
		detail.armies_requested.connect(view.select_armies)
	if country != null:
		country.follow(view)
	if orders != null:
		orders.follow(view)
	if on_hover.is_valid():
		view.country_hovered.connect(func(_code: String) -> void: on_hover.call())
	return view


## `view` fed the session's reign, clock speed, day progress, kernel revision,
## whether a day is part-way through and the frame's share.
static func feed_from(view: Map3DView, session: Session) -> Map3DView:
	return view.feed(func() -> GameState: return session.kernel.state,
		func() -> int: return session.clock.speed,
		func() -> float: return session.clock.banked(),
		func() -> int: return session.kernel.revision,
		func() -> bool: return session.clock.settling,
		session.frame_share)
