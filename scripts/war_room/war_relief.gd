class_name WarRelief
extends RefCounted
## The laid sheet's relief, worked out on a worker thread: its heights, the
## collar's taper, the shore and the mesh's arrays (WarRoomTable), about a tenth
## of a second. The view asks for it (`begin`) as soon as it knows the sheet, a
## roll's first half ahead of the lay, and takes it (`take`) when it lays. The
## work reads the pack and its bake only, never the campaign.

var __draft: Draft
var __job_id := -1


## Sends a worker for `sheet`'s relief (WarSheets.union), unless that is the one
## already asked for. `relief` is the pack's bitmap, read when no bake is built.
func begin(repo: DataRepository, sheet: Dictionary, relief: Image) -> void:
	if __draft != null and __draft.key == String(sheet["key"]):
		return
	__join()
	__draft = Draft.new(repo, sheet, relief)
	__job_id = WorkerThreadPool.add_task(__draft.work, false, "war room relief")


## The relief asked for last, waited for; its holder's from now on.
func take() -> Draft:
	__join()
	var draft := __draft
	__draft = null
	return draft


func __join() -> void:
	if __job_id >= 0:
		WorkerThreadPool.wait_for_task_completion(__job_id)
		__job_id = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and __job_id >= 0:   # no method of its own can be called here
		WorkerThreadPool.wait_for_task_completion(__job_id)


## One sheet's relief: the measures are set on the main thread, the arrays by
## `work` on the worker.
class Draft extends RefCounted:
	var key := ""
	var nx := 2
	var nz := 2
	var y_scale := 0.0
	## Metres a vertex, the collar lying flat: what everything on the table stands on.
	var heights := PackedFloat32Array()
	var __repo: DataRepository
	var __bake: WarBake
	var __relief: Image
	var __rect := Rect2()
	var __cell := Rect2()
	var __table_w := 1.0
	var __depth := 1.0
	var __arrays: Array = []

	func _init(repo: DataRepository, sheet: Dictionary, relief: Image) -> void:
		key = String(sheet["key"])
		__repo = repo
		__bake = WarBake.of(repo)
		__relief = relief
		__rect = sheet["rect"]
		__cell = sheet.get("cell", __rect)
		__table_w = WarRoomTable.width_for(repo, sheet)
		__depth = WarRoomTable.depth_m(__rect, __table_w)
		# the grid budget stands on the sheet's longer side, as the ink's does
		nx = maxi(2, roundi(repo.bal("war_relief_grid") * minf(1.0, __rect.size.x / __rect.size.y)))
		nz = WarRoomTable.rows_for(__rect, nx)
		y_scale = WarRoomTable.table_y(repo, __rect, __table_w, 1.0)

	func work() -> void:
		# the build's own heights (WarBake: what Terrain3D was built from), else the
		# pack's relief bitmap, else flat
		var raw := __bake.heights(__rect, nx, nz) if __bake != null \
			else (WarRoomTable.raw_heights(__repo, __relief, __rect, nx, nz) if __relief != null else WarRoomTable.flat(nx, nz))
		# the relief stands on the tapered field (the collar lies flat); the contours
		# and the shore keep the true one
		heights = WarRoomTable.clamp_sea(WarRoomTable.taper_collar(raw, nx, nz, __rect, __cell))
		var shore := WarRoomTable.shore_share(__repo, raw, nx, nz, __table_w, __depth)
		__arrays = WarRoomTable.mesh_arrays(WarRoomTable.clamp_sea(raw), nx, nz, __table_w, __depth, y_scale, raw, shore, heights)
		if __bake != null:
			__bake.read_woods()

	func mesh() -> ArrayMesh:
		return WarRoomTable.mesh_of(__arrays)
