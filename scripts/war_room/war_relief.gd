class_name WarRelief
extends RefCounted
## The laid sheet's relief, worked out in the background (FrameJob): its heights, the
## collar's taper, the shore and the mesh's arrays (WarRoomTable), about a tenth
## of a second. The view asks for it (`begin`) as soon as it knows the sheet, a
## roll's first half ahead of the lay, and takes it (`take`) when it lays. The
## work reads the pack and its bake only, never the campaign.

var __share: FrameShare
var __draft: Draft
var __job: FrameJob


func _init(share: FrameShare = null) -> void:
	__share = share


## Sends a thread for `sheet`'s relief (WarSheets.union), unless that is the one
## already asked for. `relief` is the pack's bitmap, read when no bake is built.
func begin(repo: DataRepository, sheet: Dictionary, relief: Image) -> void:
	if __draft != null and __draft.key == String(sheet["key"]):
		return
	if __job != null:
		__job.drop()
	__draft = Draft.new(repo, sheet, relief)
	__job = FrameJob.new(FrameWork.For.NOW, __draft, __on_drawn, "war_relief")
	FrameShare.soon(__share, __job)


## The relief asked for last, waited for; its holder's from now on.
func take() -> Draft:
	if __job != null:
		__job.finish()
		__job = null
	var draft := __draft
	__draft = null
	return draft


## The draft holds what the thread made: it waits for `take`.
func __on_drawn(_made: Variant) -> void: pass


## One sheet's relief: the measures are set on the main thread, the arrays by
## `work` on the thread.
class Draft extends FrameLabour:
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

	func work() -> Variant:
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
		return null

	func mesh() -> ArrayMesh:
		return WarRoomTable.mesh_of(__arrays)
