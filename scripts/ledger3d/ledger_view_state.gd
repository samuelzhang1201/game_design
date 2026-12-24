class_name LedgerViewState
extends RefCounted
## What LedgerView3D and its components share about the galaxy now: the data and
## palette, the picture and its stars, the stars' order, sizes and drawn places,
## the links drawn, the selection, hover and lineage, the cluster in view.

var repo: DataRepository
var pal: Dictionary = {}
var cluster_col: Dictionary = {}   # cluster -> Color
var picture: LedgerPicture           # null until one is shown
var stars: Dictionary[String, LedgerPicture.Star] = {}
var order: Array[String] = []
var size: Dictionary = {}
var drawn: Dictionary = {}
var segs: Array = []                 # the links drawn now: every styled strand whose two ends are apart
var title_font: Font
var near: Dictionary = {}           # the selected star's lineage: id -> LedgerLineage.FULL / FAR
var lineage_links: Dictionary = {}  # and its links: link id -> LedgerLineage.FULL / FAR
var hub_type: Dictionary = {}        # type -> whether its stars may be hubs (`hub` not 0), read once a picture
var cluster := "all"
var selected := ""
var hovered := ""
