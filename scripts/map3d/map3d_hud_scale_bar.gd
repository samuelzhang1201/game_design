class_name Map3DHudScaleBar
extends Map3DHudPiece
## The scale bar, bottom-right: ScaleBar, the 2D map's own
## drawing, in the 2D map's own measure (Map3DView.map_units_per_metre), over
## a pale halo so it reads over snow and sea.


func _draw() -> void:
	if not bound():
		return
	ScaleBar.draw(self, ctx.repo, Map3DHud.scale_bar_for(cam.metres_per_pixel() * Map3DGeometry.map_units_per_metre(ctx.repo.map_info, ctx.meta),
		ctx.repo.bal("map_scale_bar_max_px"), Map3DGeometry.map_unit(ctx.repo.map_info, ctx.meta)), size, (get_parent() as Map3DHud).halo())
