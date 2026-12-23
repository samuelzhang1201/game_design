class_name Map3DPriority
extends RefCounted
## THE RENDER-PRIORITY TABLE — the one place the see-through layers' draw order is
## set; higher draws over lower. A marching unit's scouting fan and the house
## APRONS under everything, the towns' STREETS, the sea just over them; the river water
## under every line; the roads (a bridge over the water, under every border);
## the MANORS cell edges; the realm band, the seams, the kingdom border's pale
## halo, its ink, the hovered kingdom's outline, the clicked province's gold;
## then the march's DUST and the FLAMES, then the CLOUDS — over the lines, under the settlement rings — then the
## rings by tier from RING_BASE up, and the gold selection ring over all.
const SEA := -1
const RIVERS := 0
## The aprons at the houses' feet (Map3DLayerAprons): its own row below the sea,
## so it never ties with the rivers (equal-priority transparents
## sort by distance and would flip as the camera moves); under the roads too.
const APRONS := -3
## The settlements' own streets (Map3DLayerStreets): over the aprons, under the sea and the roads.
const STREETS := -2
const ROADS := 1
const MANOR_EDGES := 2
## A marching unit's scouting fan (Map3DUnitScout): a faint wash on the ground,
## under everything else on the ground (the aprons, the roads, the glow, the
## borders, the rings): a faint wash the lines read over; the pieces are opaque.
const SCOUT_FAN := -4
## A selected regiment's glow (Map3DUnitGlow): over the roads it stands on, so a
## road never covers it; under the borders and every ring.
const UNIT_GLOW := 2
## A flowing supply line (Map3DSupplyLines): faint, over the roads, under the borders.
const SUPPLY_LINES := 2
## The player's realm rim (Map3DLayerBorders, lines/realm_glow.tres): a pale
## wash under the realm bands, so the kingdom's own colour reads over it.
const REALM_GLOW := 2
const KINGDOM_BAND := 3
## A broken supply line's dark dashes and tick (Map3DSupplyBroken), over its
## pale halo (SUPPLY_LINES); the realm band's row — a band is a faint wash.
const SUPPLY_BROKEN := 3
const SEAMS := 4
const KINGDOM_HALO := 5
const KINGDOMS := 6
const HOVER := 7
const SELECTION := 8
## The dust a march raises (Map3DLayerDust), in the air over the ground and its lines — and over
## every see-through pass a figure wears (the tunic's unit_realm_tint*.tres, the shade at its
## feet): under one of them it would veil the body and leave the tunic bright.
const DUST := 9
## A flame (materials/fire_flame.tres), in the air with the dust: it writes no depth, so whatever
## see-through is drawn after it, a tunic's colour or a line on the ground, would wipe it out.
const FLAMES := 9
const CLOUDS := 10
## The lowest ring tier; the tiers (village lowest, capital highest — see
## Map3DLayerSettlements.build) and then the selection ring count up from here,
## one step each (data/screens/map3d/map3d_settlements.csv's groups).
const RING_BASE := 11
