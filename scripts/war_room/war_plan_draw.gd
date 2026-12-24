class_name WarPlanDraw
extends RefCounted
## How the ink of the plans looks at one scale, and the drawing of it onto a
## CanvasItem from inside its _draw (style A): WarPlanInk's crayon polygons
## filled with the WAX TOOTH — a seamless noise whose alpha lets the paper show
## where the wax skipped — in the stroke's colour, the edge pressed a shade
## darker; pen lines plain; names in the room's lettering. The painter (into
## plan_tex) and the HUD (live, in screen px) both use it.

var colours: Dictionary[String, Color] = {}   ## a stroke's colour by its name
var edges: Dictionary[String, Color] = {}     ## an edge of its own, by the same name (a draft's graphite)
var tooth: Texture2D                          ## null draws the crayon flat
var tooth_uv := 0.01                          ## uv a px
var edge_dark := 0.78                         ## the edge's shade
var edge_px := 1.0                            ## the edge's width
var font: Font                                ## the names' lettering; null writes none
var caps: Font                                ## the names' small capitals; null writes them in `font`
var halo := Color(0.886, 0.788, 0.584, 0.85)  ## the paper round a letter


## The look at `mm` px a table millimetre, in the room's palette.
static func at_scale(repo: DataRepository, mm: float, p_font: Font, p_caps: Font) -> WarPlanDraw:
	var pal := repo.war_palette
	var d := WarPlanDraw.new()
	d.colours = {"blue": pal["plan_blue"], "red": pal["plan_red"], "ink": pal["ink"],
		"blue_draft": pal.get("plan_blue_draft", pal["plan_blue"])}
	d.edges = {"blue_draft": pal.get("pencil", Color.GRAY)}
	d.tooth = GameArt.table(GameArt.WAR_PLAN_ART).of("wax_tooth") as Texture2D
	var cells := float(d.tooth.get_width()) if d.tooth != null else 1.0
	d.tooth_uv = repo.bal("war_plan_tooth_scale") / maxf(mm, 0.0001) / cells
	d.edge_dark = repo.bal("war_plan_edge_dark")
	d.edge_px = maxf(repo.bal("war_plan_edge_mm") * mm, 1.0)
	d.font = p_font
	d.caps = p_caps
	d.halo = pal.get("parchment", Color.WHITE)
	return d


func paint(canvas: CanvasItem, ink: WarPlanInk) -> void:
	for fill in ink.crayon:
		__paint_crayon(canvas, fill)
	for line in ink.pen:
		canvas.draw_polyline(line.points, __colour(line.colour), maxf(line.width, 1.0), true)
	if font == null:
		return
	for name in ink.names:
		__paint_name(canvas, name)


func __colour(name: String) -> Color:
	return colours.get(name, Color.BLACK)


func __paint_crayon(canvas: CanvasItem, fill: WarPlanInk.Fill) -> void:
	if fill.poly.size() < 3:
		return
	var col := __colour(fill.colour)
	if tooth != null:
		var uvs := PackedVector2Array()
		for p in fill.poly:
			uvs.append(p * tooth_uv)
		canvas.draw_colored_polygon(fill.poly, col, uvs, tooth)
	else:
		canvas.draw_colored_polygon(fill.poly, Color(col, col.a * 0.85))
	var edge := fill.poly.duplicate()
	edge.append(fill.poly[0])
	var dark := col.darkened(1.0 - edge_dark)
	dark.a = col.a * 0.9
	canvas.draw_polyline(edge, edges.get(fill.colour, dark), edge_px, true)


func __paint_name(canvas: CanvasItem, name: WarPlanInk.Name) -> void:
	var f := caps if name.caps and caps != null else font
	var size := maxi(int(round(name.size)), 6)
	var w := f.get_string_size(name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(name.at.x - w * 0.5, name.at.y + size * 0.35)
	DrawText.halo(canvas, f, pos, name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(int(size * 0.18), 1), halo)
	DrawText.line(canvas, f, pos, name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, __colour(name.colour))
