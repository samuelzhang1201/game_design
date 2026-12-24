class_name Map3DTreeCards
extends RefCounted
## The woods as PHOTO CARDS (below a 20 km scale the 3D crowns of Map3DTreeMesh read fake): a clump
## is a few crowns, each one card turned to the camera by tree_card.gdshaderinc and wearing a cell
## of the crown atlas. How a clump's crowns stand is its LAYOUT; every layout of every species lies
## in one small texture (`book`), and a clump says in its instance's colour which it is. So clumps
## of any species and layout with as many crowns share one mesh (`mesh`) and one MultiMesh.
## Deterministic: a (species, variant) pair is always the same layout. Pure: no scene, no autoload.

## Texels a crown takes in the book: its centre and half size, then its atlas cell and its sway.
const TEXELS := 2


class Layout:
	extends RefCounted
	var centres := PackedVector3Array()  ## each crown's centre, metres from the clump's foot
	var halves := PackedFloat32Array()  ## each card's half size, metres
	var cells := PackedInt32Array()  ## each crown's atlas cell
	var sway := 1.0  ## how far it moves in the wind (0 a stone, 1 a tree)
	var reach := 0.0  ## how far a card reaches from the foot, metres, over the ground


	## The middle height of its trees, metres: a crown's centre stands halfway up its tree.
	func middle_height() -> float:
		var sum := 0.0
		for c in centres:
			sum += c.y * 2.0
		return sum / centres.size()


## Layout `variant` of a species (its data/screens/map3d/map3d_tree_species.csv row): its form,
## atlas cells, crowns, spread, size and sway, seeded by its kind so no two species share one. A
## species with `row` 1 (a hedge) lays its crowns along local x instead of in a disc.
static func layout(species: Dictionary, variant: int) -> Layout:
	var out := Layout.new()
	out.sway = clampf(float(species["sway"]), 0.0, 1.0)
	var of_kind := PackedInt32Array()
	for c: String in String(species["cells"]).split("|", false):
		of_kind.append(int(c))
	var conifer := String(species.get("form", "")) == "conifer"
	var count := int(species["crowns"])
	var spread := float(species["spread_m"])
	var size := float(species["size"])
	var in_row := int(species.get("row", 0)) == 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * ((Map3DTreeMesh.CONIFER if conifer else Map3DTreeMesh.BROADLEAF) + 1) \
		+ 104729 * (variant + 64 * int(species["kind"]) + 1) + 31
	var placed: Array[Vector2] = []
	for i in count:
		var at := Vector2.ZERO
		if in_row:  # evenly along the line, a little off it; the bake turns the clump along its hedge
			at = Vector2(spread * ((i + 0.5) / count * 2.0 - 1.0) + rng.randf_range(-0.2, 0.2) * spread / count,
				rng.randf_range(-0.12, 0.12) * spread)
		for _t in (0 if in_row else 12):   # in a disc, kept apart: a clump is trees side by side
			at = Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * spread
			if placed.all(func(p: Vector2) -> bool: return p.distance_to(at) >= 6.5 * size):
				break
		placed.append(at)
		var half: float
		var high: float
		if conifer:
			var h := rng.randf_range(22.0, 32.0) * size
			half = h * 0.55
			high = h * 0.5
		else:
			var r := rng.randf_range(4.2, 7.4) * size
			var trunk := rng.randf_range(4.0, 7.0) * size
			half = (trunk + 2.0 * r) * 0.62
			high = (trunk + 2.0 * r) * 0.5
		out.centres.append(Vector3(at.x, high, at.y))
		out.halves.append(half)
		out.cells.append(of_kind[rng.randi() % of_kind.size()] if not of_kind.is_empty() else 0)
		out.reach = maxf(out.reach, at.length() + half * 1.5)
	return out


## The mesh of every clump of `crowns` crowns: a card each, two triangles, whose corners carry (corner
## x, corner y, the crown's number) for the shader to place. `reach`: the farthest any layout drawn
## with it reaches; the box holds that, since no vertex lies where it is drawn.
static func mesh(crowns: int, reach: float) -> ArrayMesh:
	var corners := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in crowns:
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(Vector3(c.x, c.y, i))
		for k: int in [0, 2, 1, 0, 3, 2]:
			idx.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = idx
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.custom_aabb = AABB(Vector3(-reach, -4.0, -reach), Vector3(reach * 2.0, 40.0 + reach, reach * 2.0))
	return out


## Every layout, a line each: tree_card.gdshaderinc's `layouts`, read by the line a clump names.
static func book(layouts: Array[Layout]) -> ImageTexture:
	var most := 1
	for one in layouts:
		most = maxi(most, one.centres.size())
	var page := Image.create_empty(most * TEXELS, maxi(layouts.size(), 1), false, Image.FORMAT_RGBAF)
	for y in layouts.size():
		var one := layouts[y]
		for i in one.centres.size():
			var c := one.centres[i]
			page.set_pixel(i * TEXELS, y, Color(c.x, c.y, c.z, one.halves[i]))
			page.set_pixel(i * TEXELS + 1, y, Color(one.cells[i], one.sway, 0.0, 0.0))
	return ImageTexture.create_from_image(page)
