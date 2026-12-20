class_name Map3DQualityView
extends RefCounted
## The graphics tier the 3D map wears, for the parts whose look or cost follows
## it (docs/architecture/MAP3D.md): its row (Map3DQuality.row; {} reads as
## high's, today's look) and the resampling steps it scales. The view sets the
## row; a part that reads it gets this at bind, nothing else of the map's.

var repo: DataRepository
## The tier's row (Map3DQuality.merged / row); {} reads as high's.
var row: Dictionary = {}


func _init(p_repo: DataRepository, p_row: Dictionary = {}) -> void:
	repo = p_repo
	row = p_row


## The tier's row: the view's, or high's (today's look) when none is set.
func q() -> Dictionary:
	return row if not row.is_empty() else Map3DQuality.row(repo, "high")


## The graphics tier's share of the window's pixels the 3D view renders at.
func render_scale() -> float:
	return Map3DQuality.num(q(), "render_scale")


## The borders', roads' and rivers' resampling steps in metres: balance.csv's
## times the tier's multiplier (graphics_quality *_step_mul).
func line_step() -> float:
	return repo.bal("map3d_line_step_m") * Map3DQuality.num(q(), "line_step_mul")


func road_step() -> float:
	return repo.bal("map3d_road_step_m") * Map3DQuality.num(q(), "road_step_mul")


func river_step() -> float:
	return repo.bal("map3d_river_mesh_step_m") * Map3DQuality.num(q(), "river_step_mul")
