class_name WarSupplyMarks
extends RefCounted
## The supply roads laid on the war room's sheet: the flowing ones and the
## broken (FRONT) ones, drawn dark dashed, read on a state change and laid from
## where the pieces stand. WarRoomView makes one (`supply_marks`) over its
## SupplyFlow and SupplyBroken meshes.

## The view whose sheet and pieces these follow.
var host: WarRoomView
var flow: MeshInstance3D
var broken: MeshInstance3D
## The flowing supply roads on this sheet (WarSupplyFlow.routes).
var routes: Array = []
## The broken (FRONT) ones.
var broken_routes: Array = []


func _init(view: WarRoomView, flow_mesh: MeshInstance3D, broken_mesh: MeshInstance3D) -> void:
	host = view
	flow = flow_mesh
	broken = broken_mesh


## The flowing supply roads on the laid sheet, found again (the state moved).
func read() -> void:
	routes = WarSupplyFlow.routes(host.st.repo, host.state(), host.st.rect) if host.st.sheet >= 0 else []
	broken_routes = WarSupplyFlow.routes(host.st.repo, host.state(), host.st.rect, SupplyLines.FRONT) if host.st.sheet >= 0 else []
	lay()


## The supply lines' gold ribbons, each ending where its piece stands NOW
## (mid-push included; one piece a unit), and the broken ones' dashes.
func lay() -> void:
	var at := host.piece_pack_positions()
	var ends := {}
	for r: Dictionary in routes + broken_routes:
		var code := String(r["code"])
		ends[code] = at[code] if at.has(code) else host.position_of(code)
	__lay_broken(ends)
	if routes.is_empty():
		flow.mesh = null
		return
	var lines: Array = []
	for l: Dictionary in WarSupplyFlow.lines(routes, ends, host.st.rect):
		var pts := PackedVector3Array()
		for p: Vector2 in l["poly"]:
			pts.append(host.table_point(p))
		lines.append(pts)
	flow.mesh = WarSupplyFlow.ribbon(lines)


## A broken (FRONT) line: dark dashes from its town along
## the road, stopping war_supply_broken_gap_mm of table short of its piece, a
## solid tick war_supply_broken_tick_mm each way across where it breaks.
func __lay_broken(ends: Dictionary) -> void:
	if broken_routes.is_empty():
		broken.mesh = null
		return
	var px_per_m := host.st.rect.size.x / maxf(host.st.table_w, 0.0001)   # pack px a table metre
	var lines: Array = []
	var starts: Array = []
	for l: Dictionary in WarSupplyFlow.broken_lines(broken_routes, ends, host.st.rect,
			host.st.repo.bal("war_supply_broken_gap_mm") / 1000.0 * px_per_m, host.st.repo.bal("war_supply_broken_tick_mm") / 1000.0 * px_per_m):
		var pts := PackedVector3Array()
		for p: Vector2 in (l["tick"] if l.has("tick") else l["poly"]):
			pts.append(host.table_point(p))
		lines.append(pts)
		starts.append(-1.0 if l.has("tick") else 0.0)   # the tick runs negative: drawn whole
	broken.mesh = WarSupplyFlow.ribbon(lines, starts)


## The broken supply lines' mesh now (tests read it).
func broken_mesh() -> ArrayMesh:
	return broken.mesh as ArrayMesh


## The broken lines' look (war_supply_broken.tres): the key slip draws its row from it.
func broken_look() -> ShaderMaterial:
	return broken.material_override as ShaderMaterial


## The supply lines' look (war_supply_flow.tres): the key slip draws its line from it.
func flow_look() -> ShaderMaterial:
	return flow.material_override as ShaderMaterial


## The supply lines' mesh now (tests read it).
func flow_mesh() -> ArrayMesh:
	return flow.mesh as ArrayMesh
