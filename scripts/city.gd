class_name CityGen
extends RefCounted
## City generator: road networks in several layouts, buildings in many styles placed on lots
## along the roads, landmark centres for capitals and faction hubs, and walk-in shops.
##
## Everything is written into the surface's voxel accumulators (acc = lit, em = glowing),
## its 1 m collision grid (sf.grid = height per cell), sf.roadm (1 = street/sidewalk),
## sf.ceil_h (interior ceiling height, so the camera stays inside shops), sf.inter (street
## points for wandering) and sf.street_nodes / street_adj (graph for people and traffic).

const BuildingDetail = preload("res://scripts/building_detail.gd")
var skin
var relief = preload("res://scripts/relief.gd").new()
const ShopStyle = preload("res://scripts/shopstyle.gd")

var sf
var chorus := []
var cur_lot := {}       # lot and basis of the shop being built (for ShopStyle collision marks)
var cur_b := Basis.IDENTITY
var section := 0
var district_meshes := {}

func district(p:Vector2) -> void:
	if not chorus.is_empty(): return
	var cell := Vector2i(floori(p.x/72.0),floori(p.y/72.0))
	if not district_meshes.has(cell): district_meshes[cell]=[Vox.Acc.new(),Vox.Acc.new()]
	acc=district_meshes[cell][0]
	em=district_meshes[cell][1]

func choose_section(i:int) -> void:
	if chorus.is_empty(): return
	section = i
	acc = chorus[i][0]
	em = chorus[i][1]

func gather_signs(first:int) -> void:
	if chorus.is_empty(): return
	var group: Node3D = chorus[section][2]
	for child in sf.root.get_children().slice(first):
		if child is Node3D:
			child.reparent(group, false)

var r: RandomNumberGenerator
var acc
var em
var se: Dictionary
var pt: Dictionary
var half := 0.0
var layout := "grid"
var theme := "deco"
var segs = []          # {a:Vector2, b:Vector2, w:float}
var subs = []          # segments split at every crossing
var wall_cols := []
var accent := 0
var win_cols = [0xffe0a0, 0xbfe8ff, 0xffd27a]
var plaza_r := 26.0
var pad_x := []

const THEMES = {
	"deco": ["tower", "slab", "arcade", "tower"],
	"dome": ["dome", "hab", "arcade", "dome"],
	"industrial": ["works", "slab", "hab", "works"],
	"spire": ["spire", "tower", "zig", "slab"],
	"stack": ["hab", "slab", "dome", "hab"],
	"garden": ["arcade", "dome", "zig", "slab"],
}

# ------------------------------------------------------------------ entry
func build(sf_, acc_, em_) -> void:
	sf = sf_
	acc = acc_
	em = em_
	se = sf.se
	pt = sf.pt
	half = sf.half
	r = D.rng(int(se.seed) + 4242)
	wall_cols = pt.b
	accent = pt.acc
	pick_style()
	if se.sys == Game.honk_id:
		theme = ["dome", "deco", "garden"][se.pl]
		layout = ["radial", "grid", "organic"][se.pl]
		win_cols = [0xffeda3, 0x65ffed, 0xff65ce, 0xbcff63]
	if pt.get("ocean",false): build_quay()
	make_roads()
	split_roads()
	paint_roads()
	make_pads()
	# One mesh pair per phrase, independent of the number of buildings.
	for i in (8 if se.sys == Game.honk_id else 0):
		var stage = Vox.Swing.new("block", PI * (i % 2) + (i / 2) * 0.22)
		sf.root.add_child(stage)
		chorus.append([Vox.Acc.new(), Vox.Acc.new(), stage])
	choose_section(0)
	var first: int = sf.root.get_child_count()
	landmark()
	gather_signs(first)
	if sf.slice_due(): await sf.next_slice()
	await place_shops()
	await fill_lots()
	# Independent district bounds let the renderer skip buildings behind the camera.
	for pair in district_meshes.values():
		if sf.slice_due(): await sf.next_slice()
		sf.architecture_mesh(pair[0])
		Vox.mi([null,Vox.to_mesh(pair[1])],sf.root)
	district_meshes.clear()
	relief.flush()
	for pair in chorus:
		Vox.mi([Vox.to_mesh(pair[0]), Vox.to_mesh(pair[1])], pair[2])
	chorus.clear()
	acc = acc_
	em = em_
	street_lamps()
	await landscape()

func pick_style() -> void:
	var kind: String = se.kind
	var hub: String = se.hub
	if kind == "core":
		layout = "radial"
		theme = "spire"
		plaza_r = 44.0
	elif kind == "capital" and hub == "lumen":
		layout = "radial"
		theme = "garden"
		plaza_r = 40.0
		wall_cols = [0xeeeae0, 0xe2dccb, 0xf6f3ea, 0xd8d2c2]
		accent = 0xffc94a
		win_cols = [0xfff0b0, 0xffe08a]
	elif kind == "capital" and hub == "umbral":
		layout = "radial"
		theme = "spire"
		plaza_r = 52.0
		wall_cols = [0x2a2430, 0x1e1a24, 0x352c3a, 0x241c26]
		accent = 0x6a1a24
		win_cols = [0xff3a3a, 0xff6a2a, 0xc02040]
	elif kind == "village":
		layout = "organic"
		theme = "village"
		plaza_r = 18.0
	else:
		layout = ["grid", "radial", "organic", "grid"][r.randi_range(0, 3)]
		var opts = ["deco", "dome", "industrial", "spire", "stack", "garden"]
		match se.pt:
			"desert": opts = ["dome", "stack", "garden"]
			"ice": opts = ["dome", "stack", "deco"]
			"lava": opts = ["industrial", "spire", "stack"]
			"jungle": opts = ["garden", "dome", "zig_t"]
			"ocean": opts = ["stack", "deco", "dome"]
		theme = opts[r.randi_range(0, opts.size() - 1)]
		if theme == "zig_t":
			theme = "garden"
	if hub == "umbral" and kind == "city":
		win_cols = [0xff5a4a, 0xffb060]

# ------------------------------------------------------------------ roads
func add_seg(a:Vector2, b:Vector2, w:float) -> void:
	if a.distance_to(b) > 2.0:
		segs.append({"a": a, "b": b, "w": w})

func make_roads() -> void:
	var main_w = 16.0 if se.kind != "village" else 8.0
	var side_w = 10.0 if se.kind != "village" else 6.0
	match layout:
		"grid":
			# uneven blocks, with the north-south avenue at x = 0 leading to the pads
			var xs = [0.0]
			var x := 0.0
			while x < half - 30:
				x += r.randf_range(44, 70)
				if x < half - 10:
					xs.append(x)
					xs.append(-x)
			var zs := []
			var z = -half + r.randf_range(10, 30)
			while z < half - 10:
				zs.append(z)
				z += r.randf_range(44, 66)
			for xv in xs:
				add_seg(Vector2(xv, -half), Vector2(xv, half + 20), main_w if xv == 0.0 else side_w)
			for zv in zs:
				add_seg(Vector2(-half, zv), Vector2(half, zv), side_w)
			# a diagonal boulevard cutting through
			if r.randf() < 0.6:
				var s2 = 1.0 if r.randf() < 0.5 else -1.0
				add_seg(Vector2(-half * 0.95 * s2, -half * 0.95), Vector2(half * 0.6 * s2, half * 0.6), side_w)
		"radial":
			# Keep ring block depths buildable and leave gaps for the spoke junctions.
			var rings = [half * 0.37, half * 0.66, half * 0.96]
			if se.kind == "capital" and se.hub == "umbral":
				rings[0] = maxf(55.0, rings[0])
			if se.kind == "core":
				rings = [half * 0.29, half * 0.52, half * 0.75, half * 0.97]
			if se.kind == "village":
				rings = [half * 0.6, half * 0.95]
			var nseg := 16
			for rr in rings:
				var rad: float = rr
				for k in nseg:
					var a0 = k * TAU / nseg
					var a1 = (k + 1) * TAU / nseg
					add_seg(Vector2(cos(a0), sin(a0)) * rad, Vector2(cos(a1), sin(a1)) * rad, side_w)
			var spokes = 8 if se.kind != "village" else 5
			for k in spokes:
				var a = PI / 2 + k * TAU / spokes
				var end = half * 0.98 if k != 0 else half + 20.0
				add_seg(Vector2(cos(a), sin(a)) * (plaza_r - 2.0), Vector2(cos(a), sin(a)) * end, main_w)
		"organic":
			# a winding high street from north to south through the centre, two crossing lanes, then alleys
			var pts = winding(Vector2(r.randf_range(-20, 20), -half), Vector2(0, half + 20), 8, half * 0.12)
			for i in pts.size() - 1:
				add_seg(pts[i], pts[i + 1], main_w)
			for side in [-1.0, 1.0]:
				var zc = r.randf_range(-half * 0.35, half * 0.35)
				var p2 = winding(Vector2(0, zc), Vector2(side * half, zc + r.randf_range(-half * 0.3, half * 0.3)), 6, half * 0.1)
				for i in p2.size() - 1:
					add_seg(p2[i], p2[i + 1], side_w)
			if se.kind != "village":
				# Loop roads tie both ends of the high street into the outskirts.
				for side in [-1.0, 1.0]:
					var outer := Vector2(side * half * 0.76, 0)
					var north := Vector2(side * half * 0.48, -half * 0.69)
					var south := Vector2(side * half * 0.52, half * 0.63)
					add_seg(pts[1], north, side_w)
					add_seg(north, outer, side_w)
					add_seg(outer, south, side_w)
					add_seg(south, pts[pts.size() - 2], side_w)
			var base = segs.duplicate()
			for k in (10 if se.kind != "village" else 6):
				var s0: Dictionary = base[r.randi_range(0, base.size() - 1)]
				var t = r.randf_range(0.2, 0.8)
				var p0: Vector2 = s0.a.lerp(s0.b, t)
				var dir: Vector2 = (s0.b - s0.a).normalized().rotated(PI / 2 * (1.0 if r.randf() < 0.5 else -1.0)).rotated(r.randf_range(-0.5, 0.5))
				var L = r.randf_range(40, half * 0.7)
				var p1 = p0 + dir * L
				if p1.length() < half:
					add_seg(p0, p1, side_w * 0.8)
	# Paths to the concourse from both outer landing pads.
	if se.kind != "village":
		for side in [-1, 1]:
			var gate := Vector2(pad_span() * side, half + 20)
			var best := Vector2(0, half + 20)
			var nearest := INF
			for seg in segs:
				var end := Geometry2D.get_closest_point_to_segment(gate, seg.a, seg.b)
				if end.y > half - 5 or absf(end.x) < 10:
					continue
				if gate.distance_squared_to(end) < nearest:
					nearest = gate.distance_squared_to(end)
					best = end
			if nearest < INF:
				add_seg(gate, best, side_w)
	# connector across the pads
	add_seg(Vector2(-pad_span() - 14, half + 20), Vector2(pad_span() + 14, half + 20), main_w)

func winding(a:Vector2, b:Vector2, n:int, wob:float) -> Array:
	var out = [a]
	var nrm = (b - a).normalized().rotated(PI / 2)
	var ph = r.randf() * TAU
	for i in range(1, n):
		var t = float(i) / n
		var p = a.lerp(b, t) + nrm * sin(t * PI * 2.0 + ph) * wob * sin(t * PI)
		# pull the path through the plaza
		if absf(t - 0.5) < 0.2:
			p = p.lerp(Vector2.ZERO, 0.6 * (1.0 - absf(t - 0.5) / 0.2))
		out.append(p)
	out.append(b)
	return out

func pad_span() -> float:
	var np: int = {"village": 2, "city": 4, "capital": 4, "core": 6}.get(se.kind, 4)
	return (np - 1) * 36.0 / 2.0

## Cut every segment where it crosses another so the street graph has real junctions.
func split_roads() -> void:
	for i in segs.size():
		var s0: Dictionary = segs[i]
		var ts = [0.0, 1.0]
		for j in segs.size():
			if i == j:
				continue
			var s1: Dictionary = segs[j]
			var hit = Geometry2D.segment_intersects_segment(s0.a, s0.b, s1.a, s1.b)
			if hit != null:
				ts.append((hit - s0.a).length() / maxf(0.001, (s0.b - s0.a).length()))
			else:
				# T-junctions: an end of the other road touching this one
				for e in [s1.a, s1.b]:
					var cp = Geometry2D.get_closest_point_to_segment(e, s0.a, s0.b)
					if cp.distance_to(e) < 3.0:
						ts.append((cp - s0.a).length() / maxf(0.001, (s0.b - s0.a).length()))
		ts.sort()
		for k in ts.size() - 1:
			if ts[k + 1] - ts[k] < 0.01:
				continue
			subs.append({"a": s0.a.lerp(s0.b, ts[k]), "b": s0.a.lerp(s0.b, ts[k + 1]), "w": s0.w})
	# street graph
	var key = func(p:Vector2) -> Vector2i: return Vector2i(roundi(p.x / 3.0), roundi(p.y / 3.0))
	var nodes := {}
	var pos := []
	var adj := []
	for s1 in subs:
		var ids := []
		for p in [s1.a, s1.b]:
			var k = key.call(p)
			if not nodes.has(k):
				nodes[k] = pos.size()
				pos.append(p)
				adj.append([])
			ids.append(nodes[k])
		if ids[0] != ids[1] and not adj[ids[0]].has(ids[1]):
			adj[ids[0]].append(ids[1])
			adj[ids[1]].append(ids[0])
	sf.street_nodes = pos
	sf.street_adj = adj
	sf.inter.clear()
	for s2 in subs:
		var L: float = (s2.b - s2.a).length()
		var n = maxi(1, int(L / 18.0))
		for k in n + 1:
			sf.inter.append(s2.a.lerp(s2.b, float(k) / n))

func seg_xf(a:Vector2, b:Vector2, y:float) -> Transform3D:
	var d = (b - a).normalized()
	var bx := Basis(Vector3(d.x, 0, d.y), Vector3.UP, Vector3(-d.y, 0, d.x))
	var c = (a + b) / 2.0
	return Transform3D(bx, Vector3(c.x, y, c.y))

func paint_roads() -> void:
	var rural: bool = se.kind == "village"
	var road_c: int = {"desert":0x74604c,"ice":0x556574,"lava":0x443735,"barren":0x544f4b,"core":0x414550}.get(se.pt,0x474b4d)
	var walk_c: int = {"desert":0xbe996b,"ice":0xb4c5cd,"lava":0x8d7263,"jungle":0x969982,"core":0x96959a}.get(se.pt,0xa49f91)
	if rural:
		road_c = {"ice":0xaebbc1,"lava":0x704b37,"desert":0xc89c62}.get(se.pt,0x997656)
		walk_c = D.shade(road_c,1.16)
	if se.hub == "umbral" and se.kind == "capital":
		road_c = 0x1a1618
	if se.hub == "lumen" and se.kind == "capital":
		road_c = 0xcfc6b0
	if se.kind == "capital": walk_c = D.shade(road_c, 1.32)
	var line_c: int = 0xcab895
	var k := 0
	for s1 in subs:
		var L: float = (s1.b - s1.a).length()
		var w: float = s1.w
		acc.xf = seg_xf(s1.a, s1.b, 0.0)
		acc.use_xf = true
		em.xf = acc.xf
		em.use_xf = true
		var y0 = 0.02 + (k % 7) * 0.003
		Vox.box(acc, Vector3(-L / 2 - w / 2, 0.0, -w / 2 - 3.0), Vector3(L + w, y0 + 0.1, w + 6.0), walk_c)
		Vox.box(acc, Vector3(-L / 2 - w / 2, 0.0, -w / 2), Vector3(L + w, y0 + 0.12, w), road_c)
		# Stone gutters stop before intersections. Dirt tracks have paired wheel ruts.
		var run := L-w-3.0
		if not rural and run>12.0:
			# Recessed service covers have stepped corners and alternating slots.
			var pit := Vector3(-run*0.22,0.163,-w*0.24)
			for row in 7:
				var width := 0.68+0.16*mini(2,3-absi(row-3))
				Vox.box(acc,pit+Vector3(-width/2,0,row*0.14),Vector3(width,0.019,0.139),0x313538 if row%2 else 0x5e5c56)
		if run > 3:
			for side in [-1,1]:
				var kerb: float = side*(w/2+0.19)
				# Roadside changes with the district. Flat details keep the navigation lane clear.
				var pieces := maxi(1,ceili(run/2.2))
				var step := run/pieces
				for seg in pieces:
					var along := -run/2+seg*step
					var seed_i := posmod(k*397+seg*43+int(se.seed),10)
					if rural:
						var extent := 0.26+seed_i*0.083
						Vox.box(acc,Vector3(along,0.119,kerb+side*1.43-extent/2),Vector3(step*0.93,0.03,extent),D.shade(walk_c,0.84+0.027*seed_i))
						for pebble in 3:
							Vox.box(acc,Vector3(along+step*pebble*0.29,0.147,kerb+side*(0.31+0.12*pebble)),Vector3(0.13+0.05*pebble,0.035,0.142),D.shade(road_c,1.24))
					else:
						var edging := 0x947457 if se.pt in ["barren","lava","desert"] else 0x546678
						Vox.box(acc,Vector3(along,0.14,kerb+side*0.49-0.16),Vector3(step-0.038,0.024,0.32),D.shade(edging,0.8+seed_i*0.036))
						Vox.box(acc,Vector3(along,0.14,kerb+side*1.51-0.81),Vector3(0.044,0.021,1.62),D.shade(walk_c,0.6))
						if seed_i%3==0:
							for stud in 3:
								Vox.box(acc,Vector3(along+0.13+stud*0.18,0.166,kerb+side*0.49-0.057),Vector3(0.095,0.024,0.114),0xe8b261)
				if rural:
					for offset in [0.0,0.34]:
						Vox.box(acc,Vector3(-run/2,0.154,side*(1.05+offset)),Vector3(run,0.014,0.29),D.shade(road_c,0.86+offset*0.8))
					continue
				Vox.box(acc,Vector3(-run/2,0.11,kerb-0.18),Vector3(run,0.115,0.36),D.shade(walk_c,1.15))
				Vox.box(acc,Vector3(-run/2,0.12,kerb-side*0.39-0.17),Vector3(run,0.046,0.34),D.shade(road_c,0.68))
				Vox.box(acc,Vector3(-run/2,0.113,kerb+side*2.39-0.09),Vector3(run,0.043,0.18),D.shade(walk_c,0.68))
				if run>13:
					for tooth in 7:
						Vox.box(acc,Vector3(-run/2+1.2+tooth*0.14,0.167,kerb-side*0.39-0.16),Vector3(0.063,0.02,0.32),0x838488)
		if not rural:
			if run>19.0:
				for side in [-1,1]:
					var direction: float = side*(run*0.5-4.3)
					for j in 5:
						var width := 0.9-0.162*j
						Vox.box(acc,Vector3(direction+j*side*0.185,0.167,side*w*0.25-width/2),Vector3(0.184,0.016,width),0xb7b5a6)
					Vox.box(acc,Vector3(direction-1.13 if side>0 else direction+0.18,0.167,side*w*0.25-0.097),Vector3(1.13,0.016,0.194),0xb7b5a6)
			var lane := 0xb3a990 if w >= 14 else 0xc89147
			if L > w + 4.0:
				for side in [-1, 1]:
					var z: float = side * (w / 2 - 0.42)
					Vox.box(acc, Vector3(-(L - w) / 2, 0.165, z), Vector3(L - w, 0.02, 0.19), 0xc4c2ad)
					var u := -L / 2 + w / 2
					while u < L / 2 - w / 2 - 2:
						Vox.box(acc, Vector3(u, 0.18, z), Vector3(1.4, 0.035, 0.21), lane)
						u += 12
			if L > w * 2.0 and w > 10:
				for j in 9:
					Vox.box(acc, Vector3(-L / 2 + w * 0.57, 0.17, (j - 4.3) * w / 10), Vector3(2.2, 0.02, w * 0.058), 0xc3cbd3)
			var t = -L / 2 + 2.0
			while t < L / 2 - 4.0:
				Vox.box(acc, Vector3(t, 0.0, -0.15), Vector3(3.0, y0 + 0.13, 0.3), line_c)
				t += 7.0
		k += 1
		raster_seg(s1.a, s1.b, w / 2 + 3.0)
	end_local()
	# plaza paving
	disc(acc, Vector3.ZERO, plaza_r, 0.16, D.shade(wall_cols[0], 0.9))
	if se.kind != "capital" or se.hub != "umbral":
		raster_disc(Vector2.ZERO, plaza_r)

func raster_seg(a:Vector2, b:Vector2, rad:float) -> void:
	var x0 = int(floor(minf(a.x, b.x) - rad))
	var x1 = int(ceil(maxf(a.x, b.x) + rad))
	var z0 = int(floor(minf(a.y, b.y) - rad))
	var z1 = int(ceil(maxf(a.y, b.y) + rad))
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2(x + 0.5, z + 0.5)
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= rad:
				set_road(x, z)

func raster_disc(c:Vector2, rad:float) -> void:
	for z in range(int(c.y - rad) - 1, int(c.y + rad) + 2):
		for x in range(int(c.x - rad) - 1, int(c.x + rad) + 2):
			if Vector2(x + 0.5, z + 0.5).distance_to(c) <= rad:
				set_road(x, z)

func set_road(x:int, z:int) -> void:
	var gx: int = x + sf.goff
	var gz: int = z + sf.goff
	if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
		sf.roadm[gx + gz * sf.gw] = 1

func is_road(x:int, z:int) -> bool:
	var gx: int = x + sf.goff
	var gz: int = z + sf.goff
	if gx < 0 or gx >= sf.gw or gz < 0 or gz >= sf.gw:
		return true
	return sf.roadm[gx + gz * sf.gw] != 0 or sf.grid[gx + gz * sf.gw] != 0 or sf.roofs[gx + gz * sf.gw] != 0

## Voxel disc (stacked rows), used for plazas, drums, domes and tanks.
func disc(a, c:Vector3, rad:float, h:float, col:int) -> void:
	var z = -rad
	var step = maxf(1.0, rad / 8.0) if skin==null else 2.0*rad/clampi(ceili(rad*7.0),12,52)
	while z < rad:
		var zm = z + step / 2.0
		var hw = sqrt(maxf(0.0, rad * rad - zm * zm))
		if hw > 0.2:
			Vox.box(a, Vector3(c.x - hw, c.y, c.z + z), Vector3(hw * 2.0, h, step), col)
		z += step

# ------------------------------------------------------------------ pads
# Quay follows the buildable radius with room for the southern port strip.
# Horizontal courses share edges without coincident top faces.
func build_quay() -> void:
	var radial := layout!="grid"
	var outer := half+27.0
	var rows := ceili((outer*2+52)/8.0)
	acc.pat=2
	for j in rows:
		var z := -outer+8*j
		var closest := maxf(0,absf(z+4)-4)
		var radius := sqrt(maxf(0,outer*outer-closest*closest)) if radial else maxf(0,outer-maxf(0,closest-half-5)*0.4)
		if closest>outer: radius=0
		if z>half-36: radius=maxf(radius,pad_span()+35.0)
		var width := ceilf(radius/8)*8.0
		if width<1: continue
		var n := ceili(width/12)
		var length := width/n
		for slab in range(-n,n):
			var color: int = [0x627483,0x536676,0x586c79,0x586777][posmod(slab*7+j*3,4)]
			Vox.box(acc,Vector3(slab*length,-1.45,z),Vector3(length,1.46,8),color)
			Vox.box(acc,Vector3(slab*length,-0.04,z),Vector3(0.14,0.071,8),0x324753)
		Vox.box(acc,Vector3(-width,0.012,z),Vector3(width*2,0.024,0.15),0x283d4b)
		for side in [-1,1]:
			var x: float=side*(width-1.26)
			Vox.box(acc,Vector3(x-1.23,-0.17,z+0.2),Vector3(2.46,0.32,7.6),0x334a52)
			for k in 5:
				Vox.box(acc,Vector3(x-0.86,0.15,z+0.53+k*1.45),Vector3(1.72,0.06,0.8),0xb18651 if k%2==0 else 0x738891)
			if j%3==0:
				for band in 4:
					Vox.box(acc,Vector3(x-0.49,0.21+band*0.42,z+3.5),Vector3(0.98,0.42,0.98),0xf3d295 if band%2 else 0x974f39)
				Vox.box(em,Vector3(x-0.27,1.89,z+3.72),Vector3(0.54,0.24,0.54),0xc0daef)
				sf.mark(x-0.49,z+3.5,0.98,0.98,2.1)
	acc.pat=-1

func make_pads() -> void:
	var np: int = {"village": 2, "city": 4, "capital": 4, "core": 6}.get(se.kind, 4)
	for i in np:
		var px = -pad_span() + i * 36.0
		var pz = half + 46.0
		pad_x.append(px)
		add_road_stub(Vector2(px, half + 20), Vector2(px, half + 32))
		Vox.box(acc, Vector3(px - 14, 0, pz - 14), Vector3(28, 0.5, 28), 0x50555e)
		Vox.box(acc, Vector3(px - 12, 0.5, pz - 12), Vector3(24, 0.05, 24), 0x3a3f48)
		# Inlaid service ring with indexing marks, radial seams and tie-down sockets.
		for k in 64:
			var angle := k*TAU/64.0
			var axis := Vector2.from_angle(angle)
			var center := Vector2(px,pz)+axis*9.6
			var tangent := axis.orthogonal()*0.426
			acc.xf=seg_xf(center-tangent,center+tangent,0)
			acc.use_xf=true
			Vox.box(acc,Vector3(-0.427,0.55,-0.12),Vector3(0.854,0.022,0.24),0xcf9c51 if k%8<3 else 0x85949c)
			if k%4==0:
				Vox.box(acc,Vector3(-0.073,0.55,0.16),Vector3(0.146,0.024,1.73),0x27343b)
				Vox.box(acc,Vector3(-0.206,0.56,-0.86),Vector3(0.412,0.077,0.41),0x202c36)
				Vox.box(acc,Vector3(-0.099,0.637,-0.77),Vector3(0.198,0.035,0.203),0xc79551)
		end_local()
		for kk in 8:
			var a = kk * TAU / 8.0
			Vox.box(em, Vector3(px + cos(a) * 11.5 - 0.4, 0.5, pz + sin(a) * 11.5 - 0.4), Vector3(0.8, 0.25, 0.8), 0xffc23a)
		# Corner markings and a segmented approach path.
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				var xx: float = px + sx * 10.6
				var zz: float = pz + sz * 10.6
				Vox.box(acc, Vector3(xx - 1.3, 0.552, zz - 0.17), Vector3(2.6, 0.018, 0.34), 0xf8b84d)
				Vox.box(acc, Vector3(xx + sx * 1.13 - 0.17, 0.552, zz - 1.3 - sz * 1.13), Vector3(0.34, 0.02, 2.6), 0xf8b84d)
			for j in 6:
				Vox.box(em, Vector3(px + sx * 1.6, 0.2, pz - 25 + j * 1.8), Vector3(0.16, 0.035, 1.0), 0x8cd7ff)
		# pad terminal: ships, upgrades, fuel and repair are all sold here
		Vox.box(acc, Vector3(px + 12.2, 0.5, pz - 13.2), Vector3(1.4, 1.6, 0.8), 0x2a2f38)
		Vox.box(em,Vector3(px+12.33,1.46,pz-13.23),Vector3(1.14,0.49,0.87),0x2c6b75)
		for side in [-1,1]:
			for k in 5:
				var z: float=pz-12.8+side*0.449
				Vox.box(acc,Vector3(px+12.41+0.206*k,1.46,z-0.03),Vector3(0.105,0.15+0.061*(k%4),0.06),0xd5b768)
				Vox.box(acc,Vector3(px+12.32,0.67+k*0.095,z-0.04),Vector3(1.16,0.045,0.08),0x5a7787)
		for j in 3:
			Vox.box(acc,Vector3(px+12.13+j*0.071,2.1+j*0.093,pz-13.38+j*0.074),Vector3(1.54-0.142*j,0.093,1.16-0.148*j),0xb58547 if j==1 else 0x465664)
		var lab := Label3D.new()
		lab.text = "PAD %d" % (i + 1)
		lab.font_size = 160
		lab.font = Game.pixel_font(true)
		lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		lab.pixel_size = 0.02
		lab.rotation_degrees = Vector3(-90, 0, 0)
		lab.position = Vector3(px, 0.6, pz + 6)
		lab.modulate = Color(1, 0.85, 0.3)
		sf.root.add_child(lab)
		sf.pads.append({"i": i, "pos": Vector3(px, 0.5, pz), "occ": i > 0 and r.randf() < 0.35, "node": null, "term": Vector3(px + 12.9, 0.5, pz - 12.0)})

func add_road_stub(a:Vector2, b:Vector2) -> void:
	acc.xf = seg_xf(a, b, 0.0)
	acc.use_xf = true
	var L = a.distance_to(b)
	Vox.box(acc, Vector3(-L / 2, 0.0, -5.0), Vector3(L, 0.14, 10.0), D.shade(pt.g2, 0.5))
	acc.use_xf = false
	raster_seg(a, b, 5.0)

# ------------------------------------------------------------------ lots
# Construction reserves the whole parcel, even where the player can walk
# through doors, beneath balconies or between the legs of a stilt house.
var parcels: Array[Dictionary] = []

func reserve_parcel(c:Vector2, ang:float, w:float, d:float) -> bool:
	var u := Vector2.from_angle(ang)
	var v := u.orthogonal()
	var x := u*(w*0.5+0.7)
	var z := v*(d*0.5+0.7)
	var radius := (x+z).length()
	for lot in parcels:
		var delta: Vector2 = c-lot.c
		if delta.length() > radius+lot.radius:
			continue
		var separate := false
		for axis in [u,v,lot.u,lot.v]:
			var limit := absf(x.dot(axis))+absf(z.dot(axis))+absf(lot.x.dot(axis))+absf(lot.z.dot(axis))
			if absf(delta.dot(axis)) >= limit:
				separate = true
				break
		if not separate:
			return false
	parcels.append({"c":c,"x":x,"z":z,"u":u,"v":v,"radius":radius})
	return true

## Find a free lot of size w x d beside a street. Returns {} if none fits.
func find_lot(w:float, d:float, near_center:bool, tries:int = 40) -> Dictionary:
	var pool = subs.duplicate()
	if near_center:
		var by_d = func(x, y): return ((x.a + x.b) / 2.0).length() < ((y.a + y.b) / 2.0).length()
		pool.sort_custom(by_d)
	for attempt in tries:
		var s1: Dictionary = pool[attempt % pool.size()] if near_center else pool[r.randi_range(0, pool.size() - 1)]
		var L: float = (s1.b - s1.a).length()
		if L < w + 4.0:
			continue
		var dir: Vector2 = (s1.b - s1.a) / L
		var nrm = dir.rotated(PI / 2)
		var side = 1.0 if r.randf() < 0.5 else -1.0
		var t = r.randf_range(w / 2 + 2.0, L - w / 2 - 2.0)
		var setback: float = s1.w / 2.0 + 3.6 + d / 2.0
		var c: Vector2 = s1.a + dir * t + nrm * side * setback
		var ang = atan2(dir.y, dir.x)
		if fits(c, ang, w, d) and reserve_parcel(c,ang,w,d):
			# the building's front (local -z) faces the street
			return {"c": c, "ang": ang, "flip": side < 0.0, "w": w, "d": d}
	return {}

func lot_basis(lot:Dictionary) -> Basis:
	var ang: float = lot.ang
	var xd := Vector3(cos(ang), 0, sin(ang))
	var zd := Vector3(-sin(ang), 0, cos(ang))
	if not lot.flip:
		# street is on the -nrm side: local -z must point toward it
		pass
	else:
		xd = -xd
		zd = -zd
	return Basis(xd, Vector3.UP, zd)

func fits(c:Vector2, ang:float, w:float, d:float) -> bool:
	if c.length() > half + 4.0 and c.y < half:
		return false
	if c.length() < plaza_r + maxf(w, d) * 0.5:
		return false
	if c.y > half - 4.0:
		return false
	var ca = cos(ang)
	var sa = sin(ang)
	var x = -w / 2.0
	while x <= w / 2.0:
		var z = -d / 2.0
		while z <= d / 2.0:
			var p = c + Vector2(x * ca - z * sa, x * sa + z * ca)
			if is_road(int(floor(p.x)), int(floor(p.y))):
				return false
			z += 1.5
		x += 1.5
	return true

## Mark a rotated rectangle in the collision grid.
func mark_rot(c:Vector2, ang:float, w:float, d:float, h:float, elevated:bool = false) -> void:
	# Test cell centres in the building frame. Keep narrow diagonal walls continuous.
	var u := Vector2.from_angle(ang)
	var v := u.orthogonal()
	var hw := maxf(w * 0.5, 0.56)
	var hd := maxf(d * 0.5, 0.56)
	var span := u.abs() * hw + v.abs() * hd
	var top := clampi(ceili(h), 1, 255)
	for z in range(floori(c.y - span.y), ceili(c.y + span.y)):
		for x in range(floori(c.x - span.x), ceili(c.x + span.x)):
			var delta := Vector2(x + 0.5, z + 0.5) - c
			if absf(delta.dot(u)) > hw or absf(delta.dot(v)) > hd:
				continue
			var gx: int = x + sf.goff
			var gz: int = z + sf.goff
			if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
				var idx: int = gx + gz * sf.gw
				sf.roofs[idx] = maxi(sf.roofs[idx], top)
				if not elevated:
					sf.grid[idx] = maxi(sf.grid[idx], top)

## Mark a rectangle given in a lot's local frame.
func mark_local(lot:Dictionary, b:Basis, x0:float, z0:float, w:float, d:float, h:float) -> void:
	var lc := Vector3(x0 + w / 2.0, 0, z0 + d / 2.0)
	var wc: Vector3 = b * lc
	var xa: Vector3 = b.x
	mark_rot(lot.c + Vector2(wc.x, wc.z), atan2(xa.z, xa.x), w, d, h)

func set_ceil_local(lot:Dictionary, b:Basis, x0:float, z0:float, w:float, d:float, h:float) -> void:
	var x = x0
	while x <= x0 + w:
		var z = z0
		while z <= z0 + d:
			var p: Vector3 = b * Vector3(x, 0, z)
			var gx: int = int(floor(lot.c.x + p.x)) + sf.goff
			var gz: int = int(floor(lot.c.y + p.z)) + sf.goff
			if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
				sf.ceil_h[gx + gz * sf.gw] = clampi(int(h), 1, 255)
			z += 0.5
		x += 0.5

func begin(lot:Dictionary) -> Basis:
	var b = lot_basis(lot)
	var xf := Transform3D(b, Vector3(lot.c.x, 0, lot.c.y))
	acc.xf = xf
	acc.use_xf = true
	em.xf = xf
	em.use_xf = true
	return b

func end_local() -> void:
	acc.use_xf = false
	em.use_xf = false

func fill_lots() -> void:
	var styles: Array = THEMES.get(theme, THEMES.deco)
	var target: int = {"village": 26, "city": 140, "capital": 150, "core": 210}.get(se.kind, 120)
	var placed := 0
	var fails := 0
	while placed < target and fails < 260:
		if sf.slice_due(): await sf.next_slice()
		var st: String
		var w: float
		var d: float
		if theme == "village":
			st = village_style()
			w = r.randf_range(9, 13)
			d = r.randf_range(9, 13)
		else:
			st = styles[r.randi_range(0, styles.size() - 1)]
			w = r.randf_range(14, 24)
			d = r.randf_range(12, 22)
			if st in ["works", "arcade"]:
				w += 6
		var lot = find_lot(w, d, false, 6)
		if lot.is_empty():
			fails += 1
			continue
		# Low port district, mixed midtown, distinctive skyline clusters to the north.
		if theme != "village":
			if lot.c.y > half * 0.52:
				st = "works" if se.pt in ["lava", "barren"] else ("arcade" if placed % 3 == 0 else "hab")
			elif lot.c.y < -half * 0.23 and theme in ["spire", "deco"] and placed % 3 == 0:
				st = "spire"
			elif lot.c.x < -half * 0.4 and placed % 3 == 1:
				st = "dome"
			elif lot.c.x > half * 0.38 and placed % 4 == 0:
				st = "zig"
		build_style(st, lot)
		placed += 1
	# parks in the gaps of garden and village towns
	if theme in ["garden", "village"]:
		for k in 30:
			var p := Vector2(r.randf_range(-half, half), r.randf_range(-half, half * 0.9))
			if p.length() < half and not is_road(int(p.x), int(p.y)) and p.length() > plaza_r and sf.hgt(p.x, p.y) == 0 and sf.ceil_at(p.x, p.y) == 0:
				# Large crowns must not obstruct a storefront or the approach to its lift.
				var clear := true
				for door in sf.doors:
					if p.distance_to(Vector2(door.front.x,door.front.z))<6.5:
						clear=false
						break
				if clear: sf.tree_at(Vector3(p.x, 0, p.y))

func village_style() -> String:
	match se.pt:
		"desert": return "adobe"
		"ice": return "igloo"
		"jungle", "ocean": return "stilt"
		"lava", "barren": return "bunker"
	return "hut"

func wall() -> int:
	return wall_cols[r.randi_range(0, wall_cols.size() - 1)]

func height_for(st:String) -> float:
	var big: float = {"core": 1.8, "capital": 1.3, "city": 1.0, "village": 0.6}.get(se.kind, 1.0)
	# taller toward the centre
	return big

# Independent of the parcel RNG. Shape changes don't move streets, pads or shops.
var elevation := 0
var elevation_counts := {}

func next_elevation(st:String) -> int:
	var n: int = elevation_counts.get(st,0)
	elevation_counts[st]=n+1
	return posmod(int(se.seed)+st.hash()+n*7,10)

func dress_block(st:String,w:float,d:float,col:int) -> void:
	# Find a real support surface. This also works with offset stacked apartments.
	var cap := AABB()
	for rect in acc.solids:
		if rect.size.x<1.18 or rect.size.z<0.65: continue
		if rect.end.y>cap.end.y: cap=rect
	var small := st in ["adobe","igloo","hut","stilt","bunker"]
	var trim := D.col(accent).lerp(Color("aa8056"),0.58).to_rgba32()>>8
	var frame := D.col(col).lerp(Color("243440"),0.72).to_rgba32()>>8
	var cladding := D.shade(col,0.7)
	var glass := 0x334959
	var round_wall := st in ["dome","igloo","hut"]
	var face := -d*0.5
	if round_wall:
		face=-minf(w,d)*float({"dome":0.48,"igloo":0.45,"hut":0.42}[st])
	if st=="igloo": face-=1.6
	var base := 3.4 if st=="stilt" else 0.0
	if st=="stilt": face+=1.0
	if st=="arcade": face+=3.0
	var span := minf(w*(0.31 if small else 0.286),5.48)
	if st=="igloo": span=1.25
	if st=="works": span=w*0.16
	var height := 2.51 if small else 3.86
	if st=="igloo": height=1.81
	skin.frontage(st,w,d,face,base,height,span)
	var projection := 0.54+0.111*(elevation%4)
	var courses := 9 if small else 13
	var rib := 2.0*span/courses
	# Recessed entrance soffits follow the roof's geometry.
	for j in courses:
		var u := j*2.0/(courses-1)-1.0
		var rise := 0.0
		match elevation:
			0: rise=1.0-u*u
			1: rise=1-absf(u)
			2: rise=absf(u)
			3: rise=0.5+0.5*cos(TAU*u)
			4: rise=0.5+0.5*u
			5: rise=1 if absf(u)<0.5 else 0
			6: rise=absf(sin(u*PI*1.5))
			7: rise=0.21 if j%3 else 0.68
			8: rise=1-pow(absf(u),4)
			9: rise=fposmod(u+1.0,0.75)
		var x := -span+j*rib-(w*0.2 if st=="works" else 0.0)
		var y := base+height+rise*(0.46 if small else 0.92)
		var depth := projection+0.27*rise
		var inset := 1.38 if round_wall else 0.44
		Vox.box(acc,Vector3(x,base+height,face-depth),Vector3(rib,y-base-height+0.19,depth+inset),frame,true)
		Vox.box(acc,Vector3(x,y+0.19,face-depth-0.047),Vector3(rib,0.109,depth+inset),trim if j%3==0 else cladding,true)
		skin.stamp("frieze" if not small else "shingle",x+rib*0.5,base+height,rib,y-base-height+0.25,depth+0.05,0.119)
		if j%3==1:
			Vox.box(acc,Vector3(x+rib*0.4,y-0.09,face-depth),Vector3(0.086,0.1,depth),trim,true)
	for sign_x in [-1,1]:
		var x: float = sign_x*(span-0.24)-(w*0.2 if st=="works" else 0.0)
		Vox.box(acc,Vector3(x-0.142,base,face-projection),Vector3(0.284,height+0.35,0.32),frame)
		skin.stamp("pier",x,base+0.16,0.35,height-0.17,projection+0.037,0.13)
		for y in [0.18,0.4,height-0.29,height]:
			Vox.box(acc,Vector3(x-0.19,base+y,face-projection-0.057),Vector3(0.38,0.13,0.432),trim)
		if st=="stilt":
			Vox.box(acc,Vector3(sign_x*0.62-0.053,0,face-1.46),Vector3(0.106,3.66,0.122),frame)
		if not small and not round_wall and st not in ["arcade","hab","zig"]:
			var z: float = -d*0.19
			# Paired flues and vented access panels on the street corners.
			for i in 3:
				Vox.box(acc,Vector3(sign_x*w*0.5-0.132,0.14,z+i*0.29),Vector3(0.264,4.16+i*0.35,0.177),trim if i==1 else frame)
			for i in 5:
				Vox.box(acc,Vector3(sign_x*w*0.5-0.095,0.73+i*0.194,z+0.82),Vector3(0.19,0.091,1.65),glass)
	if cap.size.x==0: return
	var c := cap.get_center()
	var rad := minf(1.83,minf(cap.size.x*0.47,cap.size.z*0.79))
	var foot := Vector3(c.x,cap.end.y,c.z)
	if elevation in [0,1,3,5,7]:skin.roof_detail(st,foot,rad)
	var unit := 0.57 if small else 1.0
	# Cistern, lantern, paired stacks, terraces, ridge, cupola, split crown,
	# grille, weather mast and offset sawtooth skylights.
	for i in 6:
		var frac := i/6.0
		var radius := rad
		var offset := 0.0
		var tint := cladding
		var count := 1
		match elevation:
			0:
				radius*=0.87 if i in [0,5] else 1.0
				tint=trim if i in [1,4] else frame
			1:
				radius*=0.72 if i in [1,2,3] else 1.0-frac*0.34
				tint=glass if i in [1,2,3] else trim
			2:
				count=2
				radius*=0.24 if i%3 else 0.33
				tint=frame if i<5 else trim
			3: radius*=1.0-frac*0.84
			4:
				radius*=1-frac*0.75
				offset=frac*rad*0.54
				tint=trim if i==5 else frame
			5:
				radius*=sqrt(1.0-frac*frac)
				tint=D.shade(trim,0.74+frac*0.31)
			6:
				count=2
				radius*=0.44-frac*0.35
			7:
				radius*=0.8 if i%2 else 1.0
				tint=frame if i%2 else cladding
			8:
				radius*=0.13 if i>1 else 0.6
				tint=trim if i==5 else frame
			9:
				count=3
				radius*=0.29-frac*0.14
				offset=rad*frac*0.15
				tint=glass if i%2 else cladding
		for n in count:
			var dx := offset+rad*(n-(count-1)*0.5)*2.0/count
			Vox.box(acc,foot+Vector3(dx-radius,i*0.34*unit,-rad*0.46),Vector3(2*radius,0.34*unit,rad*0.92),tint,true)

func build_style(st:String, lot:Dictionary) -> void:
	elevation=next_elevation(st)
	district(lot.c)
	choose_section(posmod(roundi(lot.c.x / 24) + roundi(lot.c.y / 21) * 3, 8))
	var b = begin(lot)
	var w: float = lot.w
	var d: float = lot.d
	var hb: float = height_for(st)
	var dc: float = lot.c.length() / maxf(1.0, half)
	var skyline: float = 0.5 + 0.5 * sin(lot.c.x * 0.043 + lot.c.y * 0.026)
	var ridge: float = sin(lot.c.x*0.021-lot.c.y*0.037+float(int(se.seed)%53))
	var tall := lerpf(1.2,0.48,smoothstep(0.23,1.0,dc))*hb*(0.83+skyline*0.34+ridge*0.19)
	var col = wall()
	if theme != "village" and chorus.is_empty():
		# Group neighboring facades in the same clay, limestone or slate family.
		var wash: int = 0xc0865e if ridge>0.39 else (0x536c71 if ridge < -0.23 else 0xc1af8e)
		col = D.col(col).lerp(D.col(wash),0.13 if se.kind=="capital" else 0.32).to_rgba32() >> 8
		var paving: int = D.shade(col,0.75)
		Vox.box(acc,Vector3(-w/2-0.48,-0.12,-d/2-0.76),Vector3(w+0.96,0.215,d+1.24),paving)
		for edge in [-1,1]:
			Vox.box(acc,Vector3(-w/2,0.095,edge*d/2-0.13),Vector3(w,0.11,0.26),D.shade(paving,0.77))
	skin=BuildingDetail.new(acc,em,elevation,col,accent,win_cols[elevation%win_cols.size()])
	skin.relief=relief
	skin.parent=sf.root if chorus.is_empty() else chorus[section][2]
	acc.record_solids = true
	var hmax := 6.0
	match st:
		"tower":
			hmax = s_tower(w, d, r.randf_range(24, 60) * tall, col)
		"slab":
			hmax = s_slab(w, d, r.randf_range(12, 26) * tall, col)
		"arcade":
			hmax = s_arcade(w, d, r.randf_range(6, 9), col)
		"dome":
			hmax = s_dome(w, d, r.randf_range(8, 16) * tall, col)
		"hab":
			hmax = s_hab(w, d, col)
		"zig":
			hmax = s_zig(w, d, r.randf_range(12, 26) * tall, col)
		"spire":
			hmax = s_spire(w, d, r.randf_range(40, 90) * tall, col)
		"works":
			hmax = s_works(w, d, col)
		"hut":
			hmax = s_hut(w, d, col)
		"adobe":
			hmax = s_adobe(w, d, col)
		"igloo":
			hmax = s_igloo(w, d)
		"stilt":
			hmax = s_stilt(w, d, col)
		"bunker":
			hmax = s_bunker(w, d, col)
	if not chorus.is_empty() and st in ["slab", "tower", "hab", "zig", "spire"]:
		var top := 0.0
		for solid in acc.solids:
			top = maxf(top,solid.end.y)
		# Spring necks and pom-poms above the skyline.
		for j in 6:
			var dx := 0.57 * sin(j * 1.4)
			Vox.box(acc,Vector3(dx-0.64,top-2+j*0.85,-0.64),Vector3(1.28,0.85,1.28),0xfff9bf if j%2 else pt.acc,true)
		for j in 5:
			var rad := 2.4 - 0.62 * absf(j-2)
			facet(em if j == 2 else acc,Vector3(-rad,top+3.1+j*0.79,-rad),Vector3(rad*2,0.79,rad*2),win_cols[(section + j) % win_cols.size()])
		hmax = top + 7
	if st in ["spire", "slab", "tower", "works"]:
		var strip: int = 0x54787b if lot.c.x > 0 else 0xb7834f
		if se.hub != "":
			strip = D.FAC[se.hub].col
		var entry_x := -w * 0.2 if st == "works" else 0.0
		var span := w * (0.36 if st == "works" else 0.58)
		var face := -d / 2
		Vox.box(acc, Vector3(entry_x - span / 2, 0, face - 0.16), Vector3(span, 4.28, 0.2), 0x253042)
		Vox.box(acc, Vector3(entry_x - span / 2, 3.9, face - 1.35), Vector3(span, 0.5, 1.42), D.shade(col, 0.76), true)
		Vox.box(acc, Vector3(entry_x - span / 2, 3.92, face - 1.41), Vector3(span, 0.12, 0.07), strip)
		for wing in [-1, 1]:
			for j in 3:
				var bx: float = entry_x + wing * lerpf(1.98, span / 2 - 0.26, j / 2.0)
				Vox.box(acc, Vector3(bx - 0.25, 0, face - 0.34), Vector3(0.5, 3.9, 0.25), col)
				Vox.box(acc, Vector3(bx - 0.1, 1, face - 0.38), Vector3(0.2, 1.62, 0.05), strip)
		Vox.box(acc, Vector3(entry_x - 1.7, 0, face - 0.22), Vector3(3.4, 3.25, 0.09), 0x48596d)
		for wing in [-1,1]:
			var dx: float = entry_x+wing*1.24
			Vox.box(acc,Vector3(dx-0.066,0.22,face-0.315),Vector3(0.132,2.95,0.06),0x374351)
			for pin in 5:
				Vox.box(acc,Vector3(dx-0.032,0.31+pin*0.64,face-0.337),Vector3(0.064,0.064,0.024),0xc59964)
		for j in 5:
			Vox.box(acc, Vector3(entry_x - 1.64, 0.58 + j * 0.5, face - 0.26), Vector3(3.28, 0.08, 0.05), 0x202936)
	dress_block(st,w,d,col)
	skin=null
	end_local()
	acc.record_solids = false
	for solid in acc.solids:
		var center: Vector3 = b * solid.get_center()
		mark_rot(lot.c + Vector2(center.x, center.z), atan2(b.x.z, b.x.x), solid.size.x, solid.size.z, minf(hmax + 8, solid.end.y), solid.position.y >= 2.45)
	acc.solids.clear()

# ------------------------------------------------------------------ building styles (local frame, front = -z)
# Slice the volume itself so the ground mask follows the stepped corners.
func facet(a, o:Vector3, s:Vector3, tint:int) -> void:
	var cut := minf(s.x, s.z) * 0.22
	Vox.box(a, o + Vector3.BACK * cut, Vector3(s.x, s.y, s.z - 2 * cut), tint)
	for i in 2:
		var dx := cut * (1.0 - i * 0.5)
		for z in [i * cut / 2, s.z - (i + 1) * cut / 2]:
			Vox.box(a, o + Vector3(dx, 0, z), Vector3(s.x - 2 * dx, s.y, cut / 2), tint)

func windows(x0:float, z0:float, w:float, d:float, y0:float, h:float, dens:float = 0.62) -> void:
	# Keep the original layout random sequence independent of the facade pattern.
	var lit_index := r.randi_range(0,win_cols.size()-1)
	skin.night=D.shade(win_cols[lit_index],0.5)
	skin.windows(x0,z0,w,d,y0,h,dens,r.randi())

func beacon(x:float, y:float, z:float, c:int = 0xff4040) -> void:
	Vox.box(acc, Vector3(x - 0.2, y, z - 0.2), Vector3(0.4, 6.0, 0.4), 0x8a9099)
	Vox.box(em, Vector3(x - 0.4, y + 6.0, z - 0.4), Vector3(0.8, 0.8, 0.8), c)

func s_tower(w:float, d:float, h:float, col:int) -> float:
	var tiers = r.randi_range(1, 3)
	var x0 = -w / 2
	var z0 = -d / 2
	var ww = w
	var dd = d
	var y := 0.0
	var th = h / (tiers + 0.0)
	for t in tiers:
		facet(acc, Vector3(x0, y, z0), Vector3(ww, th, dd), D.shade(col, 1.0 - t * 0.06))
		windows(x0, z0, ww, dd, y, th)
		for side in [-1, 1]:
			var fx: float = side * (ww * 0.5 - 0.18)
			var rise: float = th * (0.62 if side == 1 else 0.89)
			for j in 3:
				Vox.box(acc, Vector3(fx - 0.42, y, -dd * 0.26 + j * dd * 0.16), Vector3(0.84, rise * (1.0 - j * 0.18), dd * 0.13), accent)
		facet(acc, Vector3(x0 - 0.3, y + th, z0 - 0.3), Vector3(ww + 0.6, 0.5, dd + 0.6), accent)
		y += th + 0.5
		var sh = r.randf_range(0.15, 0.28)
		x0 += ww * sh / 2
		z0 += dd * sh / 2
		ww *= 1.0 - sh
		dd *= 1.0 - sh
	# Each profile has a distinct crest, from split horns to a pitched lantern.
	var crest := 0.0
	for i in 9:
		var u := (i-4)*0.25
		var a := absf(u)
		var rise: float = [1.0-a, a, 1.0-a*a, 0.5+0.5*u, absf(sin(u*PI)), 1.0 if a<=0.5 else 0.0, 1.0 if i%2==0 else 0.35, 0.5-0.5*u, 1.0-a**4, 0.3 if a<0.75 else 0.86][elevation]
		rise=1.1+rise*4.8
		if i==4: crest=rise
		var fx:float=x0+ww*i/9.0
		var depth:float=dd*(0.42+0.25*(1.0-a))
		Vox.box(acc,Vector3(fx,y,-depth/2),Vector3(ww/9.0,rise,depth),skin.rim)
		for side in [-1,1]:
			skin.frame(0 if side<0 else 1,Vector3(fx+ww/18,y,0),ww/9,depth)
			skin.stamp("pier",0,0,ww*0.104,rise,0.071,0.28)
			Vox.box(acc,Vector3(fx+ww/27.0,y,side*depth/2-0.07),Vector3(ww/27.0,rise,0.14),skin.trim)
		Vox.box(acc,Vector3(fx,y+rise,-depth/2),Vector3(ww/9.0,0.19,depth),skin.plaster)
	beacon(0,y+crest,0)
	return y + 10.0

func s_slab(w:float, d:float, h:float, col:int) -> float:
	facet(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, h, d), col)
	windows(-w / 2, -d / 2, w, d, 0, h, 0.5)
	# Projecting terraces sweep from one side to the other.
	var y := 4.6
	while y < h - 1:
		var cx := sin(y * 0.32) * w * 0.16
		for j in 3:
			var bw := w * (0.44 - j * 0.09)
			var bz := -d / 2 - 0.46 * (j + 1)
			Vox.box(acc, Vector3(cx - bw / 2, y, bz), Vector3(bw, 0.42, 0.48), accent)
			Vox.box(acc, Vector3(cx - bw / 2, y + 0.42, bz), Vector3(bw, 0.1, 0.08), win_cols[0])
		y += 3.6 * (2 if r.randf() < 0.5 else 1)
	# rooftop units and a water tank
	facet(acc, Vector3(-w / 2 + 1, h, -d / 2 + 1), Vector3(w * 0.3, 1.8, d * 0.3), D.shade(col, 0.7))
	disc(acc, Vector3(w * 0.2, h, d * 0.1), 1.8, 3.0, 0x8a9099)
	return h + 3.0

func s_arcade(w:float, d:float, h:float, col:int) -> float:
	facet(acc, Vector3(-w / 2, 0, -d / 2 + 3.0), Vector3(w, h, d - 3.0), col)
	# colonnade with an overhang along the street
	var x = -w / 2 + 0.6
	skin.frame(0,Vector3.ZERO,w,d)
	while x < w / 2 - 0.5:
		Vox.box(acc, Vector3(x, 0, -d / 2 + 0.4), Vector3(0.7, h - 0.6, 0.7), D.shade(col, 1.15))
		for i in 3:
			var half := 0.55 + i * 0.36
			Vox.box(acc, Vector3(x + 0.35 - half, h - 2.1 + i * 0.49, -d / 2 + 0.31), Vector3(half * 2, 0.51, 0.91), accent, true)
		for tier in 2:
			skin.stamp("pier",x+0.35,tier*(h-1.8)/2,0.72,(h-1.8)/2,-0.4,0.32)
		skin.stamp("clock",x+0.35,h-1.77,1.17,1.17,-0.31,0.23)
		x += 3.2
	for j in 6:
		skin.stamp("lintel",w*((j+0.5)/6.0-0.5),h-0.59,w/6,0.59,0,0.27)
		skin.stamp("garden",w*((j+0.5)/6.0-0.5),h,w/6,1.1,-0.3,0.46)
	Vox.box(acc, Vector3(-w / 2 - 0.3, h - 0.6, -d / 2), Vector3(w + 0.6, 0.6, d), accent)
	windows(-w / 2, -d / 2 + 3.0, w, d - 3.0, 0, h, 0.8)
	# roof garden
	for k in 4:
		Vox.box(acc, Vector3(-w / 2 + 1 + k * (w - 2) / 4.0, h, -d / 2 + 2), Vector3((w - 2) / 4.0 - 0.8, 0.9, d - 4), D.shade(0x3f8a3a, 0.9 + k * 0.05))
	return h + 1.0

func s_dome(w:float, d:float, h:float, col:int) -> float:
	var rad = minf(w, d) * 0.48
	disc(acc, Vector3(0, 0, 0), rad, h, col)
	skin.banded_round(rad,h)
	# stepped dome
	var y = h
	var rr = rad
	while rr > 1.0:
		disc(acc, Vector3(0, y, 0), rr, 1.2, D.shade(accent, 1.0 + (rad - rr) * 0.03))
		if rr>1.7:skin.belt(rr,y,1.17,"frieze" if rr==rad else "shingle",maxi(8,ceili(rr*2.72)))
		y += 1.2
		rr *= 0.8
	Vox.box(em, Vector3(-0.4, y, -0.4), Vector3(0.8, 1.2, 0.8), win_cols[0])
	return y + 1.0

func s_hab(w:float, d:float, col:int) -> float:
	var y := 0.0
	var levels = r.randi_range(2, 5)
	for l in levels:
		var hw = r.randf_range(w * 0.5, w * 0.9)
		var hd = r.randf_range(d * 0.5, d * 0.9)
		var ox = r.randf_range(-w / 2, w / 2 - hw)
		var oz = r.randf_range(-d / 2, d / 2 - hd)
		var lh = r.randf_range(3.6, 5.4)
		if l==0:
			# Continuous vertical core carries the offset housing pods.
			facet(acc,Vector3(-w*0.19,0,-d*0.16),Vector3(w*0.38,levels*3.55,d*0.32),skin.rim)
			facet(acc,Vector3(-w*0.33,0,-d*0.5),Vector3(w*0.66,3.4,d*0.5),skin.dark)
		if l>0:
			for corner in [-1,1]:
				var cx:float=ox+hw*(0.5+0.24*corner)
				for j in 4:
					Vox.box(acc,Vector3(cx-0.18,y-0.22*(j+1),oz+hd*0.11*j),Vector3(0.36,0.22,hd*(1.0-0.22*j)),skin.rim if j%2 else skin.trim,true)
		for side in [-1,1]:
			var zz: float=oz+hd*(0.5+side*0.23)
			Vox.box(acc, Vector3(ox-0.134,y,zz),Vector3(hw+0.268,0.28,0.31),skin.trim,true)
		facet(acc, Vector3(ox, y, oz), Vector3(hw, lh, hd), D.shade(col, 0.9 + l * 0.05))
		windows(ox, oz, hw, hd, y, lh, 0.45)
		# a stripe and a pipe run
		facet(acc, Vector3(ox - 0.1, y + lh - 0.5, oz - 0.1), Vector3(hw + 0.2, 0.3, hd + 0.2), accent)
		Vox.box(acc, Vector3(ox + hw * 0.69, 0, oz - 0.3), Vector3(0.3, y + lh, 0.3), 0x7a808a)
		y += lh
	return y + 1.0

func s_zig(w:float, d:float, h:float, col:int) -> float:
	var steps = r.randi_range(4, 6)
	var sh = h / steps
	for k in steps:
		var f = 1.0 - float(k) / steps * 0.75
		facet(acc, Vector3(-w / 2 * f, k * sh, -d / 2 * f), Vector3(w * f, sh, d * f), D.shade(col, 1.0 - k * 0.04))
		skin.terraces(w*f,d*f,sh,col,k*sh)
	return h + 1.0

func s_spire(w:float, d:float, h:float, col:int) -> float:
	var pod = r.randf_range(6, 10)
	facet(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, pod, d), D.shade(col, 0.85))
	windows(-w / 2, -d / 2, w, d, 0, pod)
	var nw = minf(w, d) * (0.36+0.023*(elevation%5))
	facet(acc, Vector3(-nw / 2, pod, -nw / 2), Vector3(nw, h, nw), col)
	windows(-nw / 2, -nw / 2, nw, nw, pod, h, 0.4)
	# fins up the needle
	for s2 in [-1.0, 1.0]:
		Vox.box(acc, Vector3(s2 * nw / 2 - (0.4 if s2 < 0 else 0.0), pod, -0.2), Vector3(0.4, h * 0.85, 0.4), accent)
	# Tapered side wings and stepped caps break up the shaft.
	for side in [-1,1]:
		var rise: float = h * (0.49 + 0.21*sin(elevation*1.8+side*1.3))
		for j in 3:
			var dx: float = side*(nw*0.5 + j*nw*0.16)
			var wing_h := rise * (1.0 - j*0.21)
			Vox.box(acc,Vector3(dx-nw*0.105,pod,-nw*0.26),Vector3(nw*0.21,wing_h,nw*0.52),D.shade(col,0.54+j*0.11))
			Vox.box(acc,Vector3(dx-nw*0.105,pod+wing_h,-nw*0.27),Vector3(nw*0.21,0.64,nw*0.54),accent)
			for sign_z in [-1,1]:
				var fz:float=sign_z*nw*0.26
				skin.frame(0 if sign_z<0 else 1,Vector3(dx,pod,0),0,nw*0.52)
				var stories:=maxi(1,roundi(wing_h/3.86))
				for story in stories:
					skin.stamp("pier",0,story*wing_h/stories,nw*0.148,wing_h/stories,0.09,0.24)
				Vox.box(acc,Vector3(dx-0.13,pod,fz-0.09),Vector3(0.26,wing_h,0.18),skin.dark)
				for clip in range(1,int(wing_h/3.6)):
					Vox.box(acc,Vector3(dx-0.21,pod+clip*3.6,fz-0.14),Vector3(0.42,0.19,0.28),skin.trim,true)
	for j in 3:
		var radius: float = nw*(0.44-j*0.105)
		facet(acc,Vector3(-radius,pod+h+j*1.2,-radius),Vector3(radius*2,1.2,radius*2),D.shade(accent,0.83+j*0.08))
	var y = pod + h * (0.22+0.046*(elevation%4))
	while y < pod + h - 4:
		facet(acc, Vector3(-nw / 2 - 1.0, y, -nw / 2 - 1.0), Vector3(nw + 2.0, 0.6, nw + 2.0), accent)
		facet(acc, Vector3(-nw / 2 - 1.05, y + 0.6, -nw / 2 - 1.05), Vector3(nw + 2.1, 0.12, nw + 2.1), win_cols[0])
		# A glazed observation gallery with a metal fascia beneath each projecting deck.
		facet(acc,Vector3(-nw/2-0.62,y-1.72,-nw/2-0.62),Vector3(nw+1.24,1.72,nw+1.24),skin.pane)
		facet(acc,Vector3(-nw/2-0.78,y-1.91,-nw/2-0.78),Vector3(nw+1.56,0.19,nw+1.56),skin.trim)
		y += h * (0.22+0.055*(elevation%3))
	beacon(0, pod + h + 3.6, 0, win_cols[0] if se.hub == "umbral" else 0xff4040)
	return pod + h + 10.4

func s_works(w:float, d:float, col:int) -> float:
	facet(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w * 0.6, 7, d), D.shade(col, 0.85))
	# saw-tooth roof
	var x = -w / 2
	while x < -w / 2 + w * 0.6 - 2:
		for j in 4:
			Vox.box(acc, Vector3(x + j * 0.55, 7, -d * 0.39), Vector3(0.55, 0.6 + j * 0.55, d * 0.78), D.shade(col, 0.75))
		Vox.box(acc, Vector3(x + 2.2, 7, -d * 0.39), Vector3(0.1, 2.25, d * 0.78), skin.pane)
		skin.frame(3,Vector3(x+2.3,7,0),0,0)
		for idx in 5:
			skin.stamp("stall",(idx-2)*d*0.156,0,d*0.156,2.25,0,0.19)
		skin.frame(0,Vector3(x+1.1,7,-d*0.39),0,0)
		skin.stamp("grille",0.53,0,1.05,1.53,0,0.23)
		x += 3.0
	# tanks and a chimney
	disc(acc, Vector3(w * 0.25, 0, -d * 0.2), minf(3.5, d * 0.2), 9.0, 0x9aa0a8)
	disc(acc, Vector3(w * 0.25, 0, d * 0.25), minf(3.0, d * 0.18), 7.0, 0x8a9099)
	Vox.box(acc, Vector3(-w / 2 + 1, 0, d / 2 - 3), Vector3(1.6, 18, 1.6), 0x5a5a62)
	Vox.box(em, Vector3(-w / 2 + 1, 18, d / 2 - 3), Vector3(1.6, 0.6, 1.6), 0xff8a3a)
	Vox.box(acc, Vector3(-w / 2 + w * 0.6, 4, -0.4), Vector3(w * 0.4, 0.8, 0.8), 0x7a808a)
	skin.works(w,d)
	return 19.0

func s_hut(w:float, d:float, col:int) -> float:
	var rad = minf(w, d) * 0.42
	disc(acc, Vector3.ZERO, rad, 3.4, col)
	skin.banded_round(rad,3.4)
	var y := 3.4
	var rr = rad + 0.8
	var thatch: int = D.shade(accent, 0.9)
	while rr > 0.6:
		disc(acc, Vector3(0, y, 0), rr, 0.7, thatch)
		skin.belt(rr,y,0.69,"shingle",maxi(8,ceili(rr*3.3)))
		y += 0.7
		rr -= 0.9
	Vox.box(acc, Vector3(-0.8, 0, -rad - 0.05), Vector3(1.6, 2.4, 0.15), 0x3a2a22)
	Vox.box(em, Vector3(rad * 0.5, 1.6, -rad * 0.8), Vector3(0.6, 0.6, 0.1), 0xffc070)
	return y

func s_adobe(w:float, d:float, col:int) -> float:
	var h = r.randf_range(4, 7)
	facet(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, h, d), col)
	facet(acc, Vector3(-w / 2 - 0.2, h, -d / 2 - 0.2), Vector3(w + 0.4, 0.8, d + 0.4), D.shade(col, 1.1))
	skin.cottage(w,d,h,0.0,false)
	# roof beams poking out
	for k in 5:
		Vox.box(acc, Vector3(-w * 0.26 + k * w * 0.12, h - 1.0, -d / 2 - 0.8), Vector3(0.35, 0.35, 0.8), 0x6a4a2a)
	var rr = minf(w, d) * 0.25
	var y = h + 0.8
	while rr > 0.6:
		disc(acc, Vector3(w * 0.15, y, 0), rr, 0.7, D.shade(col, 1.15))
		y += 0.7
		rr *= 0.75
	Vox.box(acc, Vector3(-0.8, 0, -d / 2 - 0.05), Vector3(1.6, 2.4, 0.15), 0x5a3a22)
	Vox.box(em, Vector3(w * 0.25, 2.0, -d / 2 - 0.06), Vector3(1.0, 1.0, 0.06), 0xffc070)
	return y

func s_igloo(w:float, d:float) -> float:
	var rr = minf(w, d) * 0.45
	var y := 0.0
	while rr > 0.8:
		disc(acc, Vector3(0, y, 0), rr, 0.9, 0xe8f0f8 if int(y) % 2 == 0 else 0xd8e4f0)
		y += 0.9
		rr *= 0.86
	skin.banded_round(minf(w,d)*0.45,y,true)
	Vox.box(acc, Vector3(-1.0, 0, -minf(w, d) * 0.45 - 1.6), Vector3(2.0, 2.0, 2.0), 0xe0eaf4)
	Vox.box(em, Vector3(-0.5, 0.2, -minf(w, d) * 0.45 - 1.65), Vector3(1.0, 1.4, 0.06), 0xffc070)
	return y

func s_stilt(w:float, d:float, col:int) -> float:
	var deck := 3.0
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		Vox.box(acc, Vector3(p.x * (w / 2 - 0.6) - 0.3, 0, p.y * (d / 2 - 0.6) - 0.3), Vector3(0.6, deck, 0.6), 0x5a4030)
	Vox.box(acc, Vector3(-w / 2, deck, -d / 2), Vector3(w, 0.4, d), 0x7a5a3a)
	facet(acc, Vector3(-w / 2 + 1, deck + 0.4, -d / 2 + 1), Vector3(w - 2, 3.2, d - 2), col)
	var y = deck + 3.6
	for k in 4:
		facet(acc, Vector3(-w / 2 + k * 0.9, y + k * 0.7, -d / 2), Vector3(w - k * 1.8, 0.7, d), D.shade(accent, 0.9 - k * 0.05))
	skin.cottage(w-2,d-2,3.2,3.4,false)
	# ladder
	for k in 9:
		Vox.box(acc, Vector3(-0.6, k * 0.36, -d / 2 - 0.4), Vector3(1.2, 0.15, 0.3), 0x6a4a2a)
	return y + 3.0

func s_bunker(w:float,d:float,col:int) -> float:
	skin.cottage(w,d,3.6,0,true)
	facet(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, 3.6, d), D.shade(col, 0.8))
	facet(acc, Vector3(-w / 2 + 1, 3.6, -d / 2 + 1), Vector3(w - 2, 1.2, d - 2), D.shade(col, 0.7))
	Vox.box(em, Vector3(-w * 0.26, 2.0, -d / 2 - 0.06), Vector3(w * 0.52, 0.4, 0.06), win_cols[0])
	Vox.box(acc, Vector3(w / 2 - 2, 4.8, 0), Vector3(0.3, 4.0, 0.3), 0x8a9099)
	return 5.0

# ------------------------------------------------------------------ the centre of town
func landmark() -> void:
	sf.plaza = Vector2.ZERO
	var kind: String = se.kind
	if kind == "core":
		var observatory=BuildingDetail.new(acc,em,0,0x9b8972,0x304953,0xcfa670)
		observatory.relief=relief
		observatory.parent=sf.root
		# Core observatory: three stepped sky decks around a fluted spindle.
		for j in 12:
			var rad := 15.8 - sqrt(float(j))*3.15
			var height := 14.0 + j*0.45
			var y := 14.0*j + 0.225*j*(j-1)
			for row in 4:
				observatory.belt(rad,y+row*height/4,height/4,"stall" if row<3 else "frieze",36)
			disc(acc, Vector3(0,y,0),rad,height,0x585156 if j%3==0 else 0x9b8972)
			for k in 12:
				var a := TAU*k/12
				var p := Vector3(cos(a)*rad,y,sin(a)*rad)
				observatory.out=Vector3(cos(a),0,sin(a))
				observatory.along=Vector3.UP.cross(observatory.out)
				observatory.origin=p
				for row in 4:observatory.stamp("pier",0,row*height/4,1.22,height/4,0.72,0.47)
				Vox.box(acc,p-Vector3(0.65,0,0.65),Vector3(1.3,height,1.3),0xcfa670 if k%3 else 0x304953)
			if j%4 == 2:
				for band in 5:
					var ring := rad+2.0+2.6*sin(band*PI/4)
					disc(acc,Vector3(0,y+band*1.4,0),ring,1.4,[0x734438,0xaf7046,0x253b4b,0x4f7b83,0xc6975d][band])
				for k in 24:
					var a := k*TAU/24
					Vox.box(em,Vector3(cos(a)*(rad+4.62)-0.37,y+3,sin(a)*(rad+4.62)-0.37),Vector3(0.74,0.66,0.74),0x886741)
		for j in 6:
			disc(acc,Vector3(0,197+j*2.5,0),5.8-j*0.93,2.5,0x356268 if j%2 else 0x925834)
		beacon(0,212,0)
		mark_disc(Vector2.ZERO, 17, 215)
		ring_trees(30.0, 8)
	elif kind == "capital" and se.hub == "lumen":
		# the Lumen Citadel: white terraces, a golden dome and a pillar of light
		var fc: int = D.FAC.lumen.col
		# Open nave facing the southern landing pads.
		for section in [Rect2(-15,-21,30,2),Rect2(-15,-19,2,28),Rect2(13,-19,2,28),Rect2(-13,7,10,2),Rect2(3,7,10,2),Rect2(-3,-16,6,2)]:
			var ht := 1.15 if section.position.y == -16 else 6.0
			Vox.box(acc, Vector3(section.position.x,0,section.position.y),Vector3(section.size.x,ht,section.size.y),0xeee9da)
			mark_rot(section.get_center(),0,section.size.x,section.size.y,ht)
		Vox.box(acc,Vector3(-15,5.7,-21),Vector3(30,0.3,30),0xc4d3db,true)
		Vox.box(acc,Vector3(-2.7,0.17,-14),Vector3(5.4,0.06,23),0x255779)
		for side in [-1,1]:
			Vox.box(acc,Vector3(side*2.6,0.24,-14),Vector3(0.12,0.07,40),fc)
			for z in [-15,-8,-1,6]:
				var x: float = side*8
				Vox.box(acc,Vector3(x-0.8,0,z-0.8),Vector3(1.6,5.7,1.6),0xebdfbd)
				mark_rot(Vector2(x,z),0,1.6,1.6,6)
				for y in [0.2,4.95]:
					Vox.box(acc,Vector3(x-1,y,z-1),Vector3(2,0.55,2),0xd39d46)
				Vox.box(acc,Vector3(x-0.18,0.8,z+0.81),Vector3(0.36,4.1,0.1),fc)
			for j in 5:
				Vox.box(em,Vector3(side*12.95-0.08,1,-17+j*5),Vector3(0.16,3.5,2),0x8bcbff)
		for j in 12:
			var a := j*TAU/12.0
			Vox.box(em,Vector3(cos(a)*1.8-0.31,3+sin(a)*1.8,-18.9),Vector3(0.62,0.62,0.2),0xffca57)
		for k in 6:
			Vox.box(acc,Vector3(-15,0.2+k*0.84,8.99),Vector3(12,0.16,0.22),0xe6b150)
			Vox.box(acc,Vector3(3,0.2+k*0.84,8.99),Vector3(12,0.16,0.22),0xe6b150)
		set_ceil_local({"c":Vector2.ZERO},Basis.IDENTITY,-15,-21,30,30,5)
		mark_rot(Vector2(0,-6),0,30,30,6,true)
		for st in range(2,5):
			var s2 = 30.0 - st * 5.0
			facet(acc, Vector3(-s2 / 2, st * 3.0, -s2 / 2 - 6), Vector3(s2, 3.0, s2), D.shade(0xf2eee4, 1.0 - st * 0.03))
			facet(acc, Vector3(-s2 / 2 - 0.05, st * 3.0 + 2.5, -s2 / 2 - 6.05), Vector3(s2 + 0.1, 0.25, s2 + 0.1), fc)
		var y := 15.0
		var rr := 6.0
		while rr > 0.8:
			disc(acc, Vector3(0, y, -6), rr, 1.0, 0xe8b840)
			y += 1.0
			rr *= 0.82
		Vox.box(em, Vector3(-0.8, y, -6.8), Vector3(1.6, 60, 1.6), 0xfff0a0)
		mark_rot(Vector2(0,-6),0,20,20,10,true)
		mark_rot(Vector2(0,-6),0,12,12,23,true)
		# reflecting pools and gardens
		for s3 in [-1.0, 1.0]:
			Vox.box(em, Vector3(s3 * 24 - 5, 0.17, 8), Vector3(10, 0.05, 20), 0x6fd0ff)
		ring_trees(34.0, 12)
		temple_altar(9.0,fc)
	elif kind == "capital" and se.hub == "umbral":
		# the Umbral Maw: a black jagged pyramid veined with red, spikes all round
		# Recessed nave with a six metre opening on the south axis.
		for wall_part in [Rect2(-17,-23,34,3), Rect2(-17,-20,3,31), Rect2(14,-20,3,31), Rect2(-14,8,11,3), Rect2(3,8,11,3), Rect2(-4,-16,8,2)]:
			var o: Vector2 = wall_part.position
			var s: Vector2 = wall_part.size
			var wh := 1.3 if o.y == -16 else 8.0
			Vox.box(acc, Vector3(o.x,0,o.y), Vector3(s.x,wh,s.y), 0x382634)
			mark_rot(wall_part.get_center(), 0, s.x, s.y, wh)
		for side in [-1,1]:
			for z in [-15,-7,1,9]:
				var x: float = side * (3.9 if z == 9 else 8.0)
				Vox.box(acc, Vector3(x-1,0,z-1), Vector3(2,8,2), 0x1e1725)
				Vox.box(acc, Vector3(x-0.18,0.2,z+1.01), Vector3(0.36,7,0.1), 0xff4258)
				mark_rot(Vector2(x,z),0,2,2,8)
			Vox.box(acc,Vector3(side*2.65,0.19,-14),Vector3(0.15,0.06,48),0xf33a47)
		Vox.box(acc,Vector3(-3,0.192,-14),Vector3(6,0.024,25),0x751935)
		Vox.box(acc,Vector3(-17,7,-23),Vector3(34,1,34),0x221521,true)
		Vox.box(acc,Vector3(-3,6.8,10.6),Vector3(6,0.3,0.5),0xff7744)
		for j in 5:
			var breadth := 0.6 + (2 - absi(2-j)) * 0.9
			Vox.box(em,Vector3(-breadth,1.8+j*0.82,-19.9),Vector3(2*breadth,0.66,0.3),0xff3851)
		set_ceil_local({"c": Vector2.ZERO}, Basis.IDENTITY, -17,-23,34,34,7)
		for st in range(2,7):
			var s2 = 34.0 - st * 4.6
			facet(acc, Vector3(-s2 / 2 + r.randf_range(-0.6, 0.6), st * 4.0, -s2 / 2 - 6), Vector3(s2, 4.0, s2), D.shade(0x1a1418, 1.0 + st * 0.03))
			facet(acc,Vector3(-s2/2-0.18,st*4.0+3.42,-s2/2-6.18),Vector3(s2+0.36,0.48,s2+0.36),0x764137)
		Vox.box(em, Vector3(-0.6, 28, -6.6), Vector3(1.2, 50, 1.2), 0xff2030)
		mark_rot(Vector2(0, -6), 0.0, 34, 34, 8, true)
		for tier in range(2,7):
			mark_rot(Vector2(0,-6),0,34-tier*4.6,34-tier*4.6,4*(tier+1),true)
		for k in 14:
			var a = k * TAU / 14.0
			spike(Vector3(cos(a) * 36, 0, sin(a) * 36), r.randf_range(6, 16))
		temple_altar(11.0,0xff4258)
	else:
		var f = Vox.mi(Vox.prop("fountain"))
		f.position = Vector3(0, 0.15, 0)
		sf.root.add_child(f)
		mark_disc(Vector2.ZERO, 3.0, 2)
		ring_trees(plaza_r - 6.0, 6 if kind != "village" else 4)

func temple_altar(front:float, tint:int) -> void:
	var altar := Vector3(0,0,-12.4)
	var bright: bool = se.hub=="lumen"
	var stone := 0xd7dbda if bright else 0x302233
	var edge := 0xb57727 if bright else 0x6f1e33
	var tile := 0x6a8394 if bright else 0x332b39
	var top := 5.7 if bright else 7.0
	# Inlaid paving, a band of suspended lights, and a recessed portal.
	for i in range(-4,5):
		for j in range(-6,3):
			var x := i*2.8
			var z := j*2.8
			Vox.box(acc,Vector3(x-1.36,0.165,z-1.36),Vector3(2.72,0.025,2.72),D.shade(tile,0.95 if (i+j)%2 else 1.04))
	for side in [-1,1]:
		for j in 5:
			var x: float = side*(4.2+j*2.36)
			var h: float = (5.9 if bright else 7.8)-j*0.53
			Vox.box(acc,Vector3(x-0.84,0,front),Vector3(1.68,h,0.68),stone)
			Vox.box(acc,Vector3(x-0.93,h-0.38,front-0.03),Vector3(1.86,0.38,0.79),edge)
			for flute in 4:
				var dx: float = x+(flute-1.5)*0.39
				Vox.box(acc,Vector3(dx-0.13,0.41,front+0.65),Vector3(0.26,h-0.9,0.18),0xf4dfad if bright else 0x704052)
			for tier in 3:
				var span := 0.98-tier*0.1
				Vox.box(acc,Vector3(x-span,tier*0.19,front),Vector3(span*2,0.18,0.95),edge if tier==1 else stone)
				Vox.box(acc,Vector3(x-span,h+tier*0.23,front),Vector3(span*2,0.22,0.95),stone if tier==1 else edge)
			# Layered finials and pointed tracery above the colonnade.
			var rise := (5-j)*(0.59 if bright else 1.14)
			for step in 6:
				var span := 0.91-step*0.137
				Vox.box(acc,Vector3(x-span,h+0.69+step*rise/6,front-0.84),Vector3(span*2,rise/6,1.65),edge if step==4 else stone)
			Vox.box(em,Vector3(x-0.13,h+0.7+rise,front-0.18),Vector3(0.26,0.39,0.36),0xc48942 if bright else 0xc34236)
			mark_rot(Vector2(x,front),0,1.84,1.7,h+rise+1.1,true)
			mark_rot(Vector2(x,front+0.34),0,1.68,0.68,h)
		for j in 6:
			var z := 5.0-j*4.1
			Vox.box(acc,Vector3(side*4.5-0.7,top-0.35,z-0.7),Vector3(1.4,0.36,1.4),edge,true)
			Vox.box(em,Vector3(side*4.5-0.48,top-0.48,z-0.48),Vector3(0.96,0.14,0.96),tint,true)
		for j in 3:
			var z := 2.0-j*5.0
			var x: float = side*5.05
			Vox.box(acc,Vector3(x-1.14,0.2,z-0.5),Vector3(2.28,0.55,1.0),stone)
			Vox.box(acc,Vector3(x-1.18,0.75,z-0.52),Vector3(2.36,0.15,1.04),edge)
			mark_rot(Vector2(x,z),0,2.28,1.0,1)
	# Broad sandstone arch and a sun wheel or a faceted obsidian crest.
	for side in [-1,1]:
		for k in 6:
			var x: float = side*(3.04-k*0.51)
			var lift := sqrt(1.0-pow(x/3.1,2))*2.15 if bright else 0.46*k
			Vox.box(acc,Vector3(x-0.28,top-2.27+lift,front+0.24),Vector3(0.56,2.46,1.17),stone,true)
			Vox.box(acc,Vector3(x-0.29,top-2.32+lift,front+0.25),Vector3(0.58,0.32,1.28),edge,true)
	for i in 17:
		var x := (i-8)*0.25
		var half := sqrt(4.3-x*x) if bright else 2.72-absf(x)*1.3
		Vox.box(acc,Vector3(x-0.125,top+3-half,front-1.62),Vector3(0.25,2*half,2.24),edge,true)
		Vox.box(acc,Vector3(x-0.115,top+3.16-half,front+0.62),Vector3(0.23,2*half-0.32,0.18),0x285976 if bright else 0x2e192d,true)
		var ray := 0.15 + (0.96 if i%2 else 0.51)*half
		Vox.box(acc,Vector3(x-0.08,top+3-ray,front+0.8),Vector3(0.16,2*ray,0.22),0xeab955 if bright else 0xb64938,true)
	Vox.box(acc,Vector3(-3.95,top-0.14,front+1.42),Vector3(7.9,1.25,0.44),edge,true)
	Vox.box(acc,Vector3(-3.77,top-0.06,front+1.86),Vector3(7.54,1.08,0.1),0x283647 if bright else 0x231626,true)
	mark_rot(Vector2(0,front),0,8,3.8,top+6,true)
	sf.doors.append({"kind":"hub","pos":altar,"name":D.FAC[se.hub].cap,"front":Vector3(0,0,front+1)})
	# the way up to the sanctuary's halls
	var lift_p := altar + Vector3(4.2, 0, 0.8)
	for k in 12:
		var a := k * TAU / 12.0
		Vox.box(em, lift_p + Vector3(cos(a) * 1.4 - 0.12, 0.2, sin(a) * 1.4 - 0.12), Vector3(0.24, 0.04, 0.24), D.FAC[se.hub].col)
	sf.props_i.append({"pos": lift_p, "id": "sanctum", "txt": "Ascend to the sanctuary halls", "shop": ""})
	put_sign(Vector3(0,top+0.48,front+2.0),Vector3.BACK,D.FAC[se.hub].cap.to_upper(),0xe3c595)
	for z in [-9,2]:
		var light := OmniLight3D.new()
		light.position = Vector3(0,4,z)
		light.light_color = D.col(tint).lightened(0.56)
		light.light_energy = 4.5
		light.omni_range = 15
		sf.root.add_child(light)
	var seal := MeshInstance3D.new()
	var gem := BoxMesh.new()
	gem.size = Vector3.ONE*0.88
	seal.mesh = gem
	seal.material_override = Vox.glow(tint,1.7)
	seal.position = Vector3(0,2.45,-15)
	seal.rotation.z = PI/4
	sf.root.add_child(seal)
	seal.create_tween().set_loops().tween_property(seal,"rotation:y",TAU,6.0).as_relative()

func spike(p:Vector3, h:float) -> void:
	var y := 0.0
	var wv := 2.4
	while wv > 0.3:
		Vox.box(acc, Vector3(p.x - wv / 2, y, p.z - wv / 2), Vector3(wv, h / 6.0, wv), 0x1c1418)
		y += h / 6.0
		wv *= 0.72
	Vox.box(em, Vector3(p.x - 0.2, y, p.z - 0.2), Vector3(0.4, 0.4, 0.4), 0xff3030)
	mark_disc(Vector2(p.x, p.z), 1.4, int(h))

func ring_trees(rad:float, n:int) -> void:
	for k in n:
		var a = k * TAU / n + 0.2
		sf.tree_at(Vector3(cos(a) * rad, 0.15, sin(a) * rad))

func mark_disc(c:Vector2, rad:float, h:float) -> void:
	for z in range(int(c.y - rad) - 1, int(c.y + rad) + 2):
		for x in range(int(c.x - rad) - 1, int(c.x + rad) + 2):
			if Vector2(x + 0.5, z + 0.5).distance_to(c) <= rad:
				var gx: int = x + sf.goff
				var gz: int = z + sf.goff
				if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
					sf.grid[gx + gz * sf.gw] = maxi(sf.grid[gx + gz * sf.gw], clampi(int(h), 1, 255))

func hub_door(p:Vector3, face:Vector3) -> void:
	sf.doors.append({"kind": "hub", "pos": p + face * 1.6, "name": D.FAC[se.hub].cap, "front": p})

# ------------------------------------------------------------------ walk-in shops
const SHOP_ORDER = ["service", "market", "cantina", "armory", "tailor", "dealer", "bounty", "hub", "sage", "relic"]

func place_shops() -> void:
	for k in SHOP_ORDER:
		if sf.slice_due(): await sf.next_slice()
		if not se.shops.get(k, false):
			continue
		if k == "hub" and se.kind == "capital":
			continue
		var big = k in ["hub", "cantina"]
		var w = 22.0 if big else 18.0
		var d = 20.0 if big else 16.0
		var lot = find_lot(w, d, true, 160)
		if lot.is_empty():
			lot = find_lot(w, d, false, 200)
		if lot.is_empty():
			continue
		build_shop(k, lot)

# Facade details use local street coordinates. Keep protruding awnings
# above the walking clearance, and window boxes outside the entry lane.
func frontage(kind:String, w:float, h:float, z:float, wall_c:int) -> void:
	var trade := kind in ["market","tailor","cantina"]
	var civic := kind in ["hub","relic","sage"]
	var iron := 0x283238
	var brass := 0xc39155
	var cream := 0xf4d7a5
	var paint: int = {"market":0xaf432c, "tailor":0x28696a, "dealer":0x395c79,
		"service":0xc17c32, "cantina":0x755069, "bounty":0x9d5634}.get(kind,0x45736b)
	var frame := 0x603d32 if trade else (0x795842 if civic else iron)
	var stone := D.shade(wall_c,0.76)
	for side in [-1,1]:
		var cx: float = side * 3.95
		# Deep bays with stepped voussoirs, mullions and a raised sill.
		Vox.box(acc, Vector3(cx-1.62,0.36,z-0.26), Vector3(3.24,3.44,0.29),frame)
		for j in 5:
			var x := cx + (j-2)*0.58
			var rise := 2.38 - pow(absf(j-2),2)*0.13
			Vox.box(acc,Vector3(x-0.245,1.08,z-0.31),Vector3(0.49,rise,0.06),0x314454)
			Vox.box(acc,Vector3(x-0.245,1.18,z-0.36),Vector3(0.49,0.12,0.08),brass)
			Vox.box(em,Vector3(x-0.215,1.12+rise*0.61,z-0.325),Vector3(0.43,rise*0.26,0.02),0x57402a if trade else 0x213846)
			Vox.box(acc,Vector3(x-0.29,1.14+rise,z-0.46),Vector3(0.56,0.26,0.48),cream if j==2 else stone,true)
			if trade:
				var goods_h := 0.27 + posmod(j * 7 + int(side), 4)*0.13
				Vox.box(acc, Vector3(x-0.17,1.27,z-0.47),Vector3(0.34,goods_h,0.18),[0xae6544,0xdaa445,0x50886a][j%3])
				Vox.box(acc,Vector3(x-0.13,1.27+goods_h,z-0.45),Vector3(0.26,0.1,0.14),cream)
		for j in 3:
			Vox.box(acc,Vector3(cx-1.7,0.13+j*0.29,z-0.51),Vector3(3.4,0.27,0.54),D.shade(stone,0.79+j*0.09))
		Vox.box(acc,Vector3(cx-1.76,0.98,z-0.63),Vector3(3.52,0.16,0.66),cream)
		var post: float = side*2.045
		Vox.box(acc,Vector3(post-0.21,0,z-0.56),Vector3(0.42,4.4,0.6),frame)
		for j in [0.12,0.51,2.88,3.16,3.44]:
			Vox.box(acc,Vector3(post-0.24,j,z-0.62),Vector3(0.48,0.13,0.68),brass)
		# A single pair of caged lamps, below the fascia.
		Vox.box(acc,Vector3(post-0.08,2.71,z-1.03),Vector3(0.16,0.13,0.48),iron)
		for j in 3:
			var width := 0.27 if j==1 else 0.42
			Vox.box(em if j==1 else acc,Vector3(post-width/2,2.14+j*0.23,z-0.92-width/2),Vector3(width,0.23,width),0xffc37c if j==1 else iron,true)
		if not trade:
			for j in 6:
				Vox.box(acc,Vector3(cx-1.47,1.51+j*0.27,z-0.52),Vector3(2.94,0.115,0.21),paint if j%3 == 0 else frame)
		# Corner plinths, downspouts and upper window screens.
		for j in 3:
			var x: float = side * (w/2-2.8+j)
			for yy in [0.22,0.65,h-1.56,h-0.85]:
				Vox.box(acc, Vector3(x-0.89,yy,z+j-0.09), Vector3(1.78,0.32,1.78),stone)
			Vox.box(acc,Vector3(x-0.19,0.8,z+j-0.19),Vector3(0.38,h-1.3,0.27),frame)
			Vox.box(acc,Vector3(x-0.095,0.85,z+j-0.24),Vector3(0.19,h-1.39,0.1),brass)
		for j in 7:
			var height := 0.42 + 0.13 * (3-absf(j-3))
			Vox.box(acc,Vector3(cx-1.37+j*0.4,5.02,z-0.16),Vector3(0.31,height,0.19),iron)
	# Fabric awnings, solid machine-shop hoods and a carved stone lintel.
	for i in 21:
		var x := (i-10.5)*0.56
		var dye := (cream if i%2 else paint) if trade else (stone if civic else frame)
		for j in 4:
			var drop := j*0.155 if trade else j*0.06
			var reach := 0.51 if trade else 0.36
			Vox.box(acc,Vector3(x,4.34-drop,z-(j+1)*reach),Vector3(0.56,0.19,reach+0.018),dye,true)
		if trade:
			Vox.box(acc,Vector3(x,3.68,z-2.06),Vector3(0.56,0.23,0.11),dye,true)
			Vox.box(acc,Vector3(x+0.09,3.55,z-2.06),Vector3(0.38,0.13,0.11),dye,true)
		else:
			Vox.box(acc,Vector3(x,3.91,z-1.48),Vector3(0.55,0.31,0.2),paint if i%4==0 else stone,true)
	if not trade and not civic and chorus.is_empty():
		for side in [-1,1]:
			var vx: float = side*4.95
			var lift := 4.2 if side == (1 if kind == "dealer" else -1) else 2.7
			facet(acc,Vector3(vx-1.1,h,z+0.15),Vector3(2.2,lift,2.1),iron)
			for band in 5:
				facet(acc,Vector3(vx-1.19,h+lift-1.54+band*0.28,z+0.03),Vector3(2.38,0.14,2.33),paint if band else brass)
			facet(acc,Vector3(vx-1.32,h+lift,z-0.06),Vector3(2.64,0.27,2.52),brass)
			facet(acc,Vector3(vx-1.05,h+lift+0.27,z+0.2),Vector3(2.1,0.23,2.0),iron)
	# Painted name board with inset enamel, corner bolts and brackets.
	Vox.box(acc,Vector3(-3.38,4.65,z-0.49),Vector3(6.76,1.52,0.53),frame,true)
	Vox.box(acc,Vector3(-3.21,4.78,z-0.54),Vector3(6.42,1.26,0.06),cream)
	for side in [-1,1]:
		for yy in [4.88,5.84]:
			Vox.box(acc,Vector3(side*3.04-0.055,yy,z-0.58),Vector3(0.11,0.11,0.08),iron)
	for j in 2:
		Vox.box(acc,Vector3(-5.96,6.24+j*0.34,z-0.45-j*0.16),Vector3(11.92,0.18,0.52+j*0.16),frame if j==0 else stone,true)
	for j in 19:
		Vox.box(acc,Vector3(-5.75+j*0.62,6.39,z-0.44),Vector3(0.32,0.21,0.47),brass if j%3==0 else stone)

func build_shop(kind:String, lot:Dictionary) -> void:
	district(lot.c)
	if chorus.is_empty():
		build_shop_styled(kind, lot)
		return
	choose_section(posmod(SHOP_ORDER.find(kind), 8))
	var first: int = sf.root.get_child_count()
	var b = begin(lot)
	var w: float = lot.w
	var d: float = lot.d
	var h: float = 7.0 if kind != "hub" else 10.0
	var col: int = wall()
	var c: int = sf.shop_col(kind)
	if kind == "hub":
		col = 0xeeeae0 if se.hub == "lumen" else 0x241c26
	var t := 0.6
	var door_w := 3.6
	var floor_c: int = D.shade(col, 0.55)
	# A continuous stepped perimeter. Mark the same pieces for walking and flight.
	var shell := []
	var front_z := -d / 2
	var ink := 0x202c40
	facet(acc, Vector3(-w / 2, 0, front_z), Vector3(w, 0.2, d), floor_c)
	for side in [-1, 1]:
		var edge: float = side * (w / 2 - 0.3)
		shell.append(Rect2(edge - 0.3, front_z + 3, t, d - 6))
		var span := w / 2 - 3 - door_w / 2
		shell.append(Rect2(side * (door_w + span) / 2 - span / 2, front_z, span, t))
		for end in [-1, 1]:
			for i in 3:
				var x: float = side * (w / 2 - 2.8 + i)
				var z: float = end * (d / 2 - 0.8 - i)
				shell.append(Rect2(x - 0.8, z - 0.8, 1.6, 1.6))
				Vox.box(acc, Vector3(x - 0.84, 0.24, z - 0.84), Vector3(1.68, h - 0.72, 1.68), ink)
	frontage(kind,w,h,front_z,col)
	shell.append(Rect2(-w / 2 + 3, d / 2 - t, w - 6, t))
	for rect in shell:
		Vox.box(acc, Vector3(rect.position.x, 0, rect.position.y), Vector3(rect.size.x, h, rect.size.y), col)
		mark_local(lot, b, rect.position.x, rect.position.y, rect.size.x, rect.size.y, h)
	Vox.box(acc, Vector3(-door_w / 2, 3.4, front_z), Vector3(door_w, h - 3.4, t), col, true)
	# Roof lanterns, double barrel vaults and receding terraces.
	var twin := kind in ["yard", "dealer", "repair", "tailor"]
	var high := kind in ["hub", "sage", "market"]
	var step_h := 0.76 if high else 0.48
	facet(acc, Vector3(-w / 2 - 0.35, h, front_z - 0.35), Vector3(w + 0.7, 0.45, d + 0.7), ink)
	for i in 5:
		var width := w * (0.93 - i * (0.16 if high else 0.12))
		var depth := d * (0.92 - i * (0.15 if high else 0.06))
		var y: float = h + 0.45 + i * step_h
		for axis in ([-1, 1] if twin else [0]):
			var rw := width * (0.47 if twin else 1.0)
			var x: float = axis * w * 0.24
			facet(acc, Vector3(x - rw / 2, y, -depth / 2), Vector3(rw, step_h, depth), 0x956648 if i == 3 else D.shade(col, 0.54 + 0.085 * i))
			mark_rot(lot.c + Vector2(b.x.x, b.x.z) * x, lot.ang, rw, depth, y + step_h, true)
	if not chorus.is_empty():
		# Each storefront wears a different hat above a pair of googly eyes.
		var face := -d * 0.5
		var ink_eye := 0x211532
		var brim := h + 2.2
		var hat: int = pt.b[(SHOP_ORDER.find(kind) + 1) % 6]
		for side in [-1,1]:
			var x: float = side * 1.47
			Vox.box(acc,Vector3(x-1.18,h-1,face-0.28),Vector3(2.36,3.15,2.4),ink_eye,true)
			Vox.box(em,Vector3(x-1.03,h-0.88,face-0.34),Vector3(2.06,2.88,0.09),0xfff4cc,true)
			Vox.box(acc,Vector3(x-0.57-side*0.29,h-0.53,face-0.47),Vector3(1.14,1.89,0.2),ink_eye,true)
			Vox.box(em,Vector3(x-0.38-side*0.29,h+0.65,face-0.49),Vector3(0.39,0.41,0.05),0xffffff,true)
		facet(acc, Vector3(-4.1,brim,face-1.1),Vector3(8.2,0.53,5.1),ink_eye)
		for j in 5:
			var hw: float = 2.84 - j * [0.43,0.12,0.29][int(se.pl)]
			var dx := sin(float(j)*0.52) * (1.0 if kind == "market" else -1.0)
			facet(acc,Vector3(dx-hw,brim+0.53+j*0.58,face+1.2-hw*0.65),Vector3(hw*2,0.58,hw*1.3),hat if j%2 else 0xffcb36)
		facet(em, Vector3(-0.32,brim+3.43,face+0.7),Vector3(1.1,0.95,1.1),0xff5289)
		mark_rot(lot.c + Vector2(b.z.x,b.z.z)*(face+1.4),lot.ang,8.2,5.1,brim+4.4,true)
	if chorus.is_empty() and kind not in ["market","tailor","cantina","sage","relic","hub"]:
		for side in [-1,1]:
			var lift := 4.7 if side == (1 if kind == "dealer" else -1) else 3.2
			mark_rot(lot.c+Vector2(b.z.x,b.z.z)*(front_z+1.2)+Vector2(b.x.x,b.x.z)*side*4.95,lot.ang,2.64,2.52,h+lift,true)
	# the counter across the back, shopkeeper behind it
	var cz = d / 2 - 4.2
	facet(acc, Vector3(-4, 0, cz), Vector3(8, 1.1, 1.2), D.shade(accent, 0.8))
	facet(acc, Vector3(-4.1, 1.1, cz - 0.1), Vector3(8.2, 0.12, 1.4), D.shade(col, 1.2))
	shop_fitout(kind, w, d, h, cz)
	shop_decor(kind, w, d, h, c)
	end_local()
	# collision: walls (not the doorway), counter; ceiling map for the camera
	mark_rot(lot.c, lot.ang, w, d, h + 0.45, true)
	mark_local(lot, b, -4, cz, 8, 1.2, 1)
	set_ceil_local(lot, b, -w / 2 + t, -d / 2 + t, w - t * 2, d - t * 2, h - 0.3)
	var to_w = func(lp:Vector3) -> Vector3:
		var wp: Vector3 = b * lp
		return Vector3(lot.c.x + wp.x, 0, lot.c.y + wp.z)
	var front: Vector3 = to_w.call(Vector3(0, 0, -d / 2 - 2.0))
	var keeper: Vector3 = to_w.call(Vector3(0, 0, cz + 2.2))
	var counter_front: Vector3 = to_w.call(Vector3(0, 0, cz - 1.0))
	var fwd: Vector3 = b * Vector3(0, 0, -1)
	sf.doors.append({"kind": kind, "pos": counter_front, "name": sf.shop_name(kind), "front": front, "keeper": keeper, "face": fwd})
	sf.shop_rooms.append({"kind": kind, "c": lot.c, "basis": b, "w": w, "d": d, "keeper": keeper, "face": fwd, "to_w": to_w, "h": h})
	put_sign(front + Vector3(0, 5.41, 0) - fwd * 1.41, fwd, sf.shop_name(kind).to_upper(), 0x30232a)
	gather_signs(first)
	# things to use inside
	var props = {"cantina": [[Vector3(w / 2 - 1.5, 0, d / 2 - 4.4), "jukebox", "Play the jukebox"], [Vector3(-2.5, 0, cz - 1.0), "drink", "Order a drink (5 cr)"],
			[Vector3(-w / 2 + 4, 0, -d / 2 + 5.4), "seat", "Sit down"], [Vector3(w / 2 - 4, 0, -d / 2 + 5.4), "seat", "Sit down"]],
		"market": [[Vector3(-2.6, 0, cz - 1.85), "haggle", "Haggle with the stall owner"]],
		"armory": [[Vector3(w / 2 - 2.4, 0, -d / 2 + 6), "rack", "Browse the weapon rack"]],
		"bounty": [[Vector3(-w / 2 + 1.8, 0, -d / 2 + 4), "board", "Read the bounty board"]],
		"sage": [[Vector3(0, 0, -1.0), "meditate", "Meditate with the sage"]],
		"hub": [[Vector3(0, 0, -1.0), "meditate", "Meditate in the circle"]]}
	for pr in props.get(kind, []):
		sf.props_i.append({"pos": to_w.call(pr[0]), "id": pr[1], "txt": pr[2], "shop": kind if kind != "yard" else "ship"})

## Shops in every town except the novelty system: architecture from ShopStyle (by planet,
## faction and city), the counter and fit-out shared with the classic storefront.
func build_shop_styled(kind:String, lot:Dictionary) -> void:
	var first: int = sf.root.get_child_count()
	var b = begin(lot)
	cur_lot = lot
	cur_b = b
	var ss = ShopStyle.new(self)
	var style: String = ss.choose(kind)
	var w: float = lot.w
	var d: float = lot.d
	var h: float = ShopStyle.STYLE_H[style] + (1.6 if kind == "hub" else 0.0)
	var c: int = sf.shop_col(kind)
	var ex: Dictionary = ss.exterior(w, d, h)
	for rect in ex.rects:
		mark_local(lot, b, rect.position.x, rect.position.y, rect.size.x, rect.size.y, h)
	# the counter across the back, shopkeeper behind it
	var cz = d / 2 - 4.2
	var counter_c: int = {"neon": 0xe8eaee, "temple": 0xeae6dc, "container": 0x5a6068, "bunker": 0x4a4c52,
		"frost": 0x8a6a4a, "dome": ss.P.trim, "tent": 0x8a6a3a, "adobe": D.shade(ss.P.wall, 0.85)}.get(style, D.shade(ss.P.wood, 0.9))
	facet(acc, Vector3(-4, 0, cz), Vector3(8, 1.1, 1.2), counter_c)
	facet(acc, Vector3(-4.1, 1.1, cz - 0.1), Vector3(8.2, 0.12, 1.4), ss.P.trim if style in ["temple", "neon", "dome"] else D.shade(ss.P.wood, 1.25))
	if style == "neon":
		Vox.box(em, Vector3(-4, 0.05, cz - 0.08), Vector3(8, 0.06, 0.06), ss.P.accent, true)
	shop_fitout(kind, w, d, h, cz, ss)
	shop_decor(kind, w, d, h, c)
	ss.interior_props(w, d, h, cz)
	if kind == "hub":
		# a lift up to the sanctuary's halls, in the back corner
		var lp := Vector3(-7.0, 0, d / 2 - 3.0)
		for k in 12:
			var a := k * TAU / 12.0
			Vox.box(em, lp + Vector3(cos(a) * 1.2 - 0.12, 0.22, sin(a) * 1.2 - 0.12), Vector3(0.24, 0.04, 0.24), D.FAC[se.hub].col)
		Vox.box(acc, lp + Vector3(-1.3, 0.2, 1.2), Vector3(2.6, 3.6, 0.3), ss.P.trim)
		Vox.box(em, lp + Vector3(-0.8, 1.0, 1.15), Vector3(1.6, 2.2, 0.04), D.FAC[se.hub].col)
	end_local()
	var roof_extra: float = {"dome": 4.6, "tent": 4.2, "timber": 4.0, "temple": 3.6, "neon": 3.4, "bunker": 1.2, "frost": 1.6, "adobe": 0.9, "container": 1.6}.get(style, 0.6)
	if kind == "hub":
		roof_extra = 24.0
	mark_rot(lot.c, lot.ang, w, d, h + roof_extra, true)
	mark_local(lot, b, -4, cz, 8, 1.2, 1)
	set_ceil_local(lot, b, -w / 2 + 0.6, -d / 2 + 0.6, w - 1.2, d - 1.2, h - 0.95)
	var to_w = func(lp:Vector3) -> Vector3:
		var wp: Vector3 = b * lp
		return Vector3(lot.c.x + wp.x, 0, lot.c.y + wp.z)
	var front: Vector3 = to_w.call(Vector3(0, 0, -d / 2 - 2.0))
	var keeper: Vector3 = to_w.call(Vector3(0, 0, cz + 2.2))
	var counter_front: Vector3 = to_w.call(Vector3(0, 0, cz - 1.0))
	var fwd: Vector3 = b * Vector3(0, 0, -1)
	sf.doors.append({"kind": kind, "pos": counter_front, "name": sf.shop_name(kind), "front": front, "keeper": keeper, "face": fwd, "style": style})
	sf.shop_rooms.append({"kind": kind, "c": lot.c, "basis": b, "w": w, "d": d, "keeper": keeper, "face": fwd, "to_w": to_w, "h": h, "style": style})
	var sign_at: Vector3 = to_w.call(Vector3(0, 0, ex.sign_z)) + Vector3(0, ex.sign_y, 0) + fwd * 0.04
	put_sign(sign_at, fwd, sf.shop_name(kind).to_upper(), ex.sign_c)
	gather_signs(first)
	var props = {"cantina": [[Vector3(w / 2 - 1.5, 0, d / 2 - 4.4), "jukebox", "Play the jukebox"], [Vector3(-2.5, 0, cz - 1.0), "drink", "Order a drink (5 cr)"],
			[Vector3(-w / 2 + 4, 0, -d / 2 + 5.4), "seat", "Sit down"], [Vector3(w / 2 - 4, 0, -d / 2 + 5.4), "seat", "Sit down"]],
		"market": [[Vector3(-2.6, 0, cz - 1.85), "haggle", "Haggle with the stall owner"]],
		"armory": [[Vector3(w / 2 - 2.4, 0, -d / 2 + 6), "rack", "Browse the weapon rack"]],
		"bounty": [[Vector3(-w / 2 + 1.8, 0, -d / 2 + 4), "board", "Read the bounty board"]],
		"sage": [[Vector3(0, 0, -1.0), "meditate", "Meditate with the sage"]],
		"hub": [[Vector3(0, 0, -1.0), "meditate", "Meditate in the circle"], [Vector3(-7.0, 0, d / 2 - 3.0), "sanctum", "Ride up to the sanctuary halls"]]}
	for pr in props.get(kind, []):
		sf.props_i.append({"pos": to_w.call(pr[0]), "id": pr[1], "txt": pr[2], "shop": kind if kind != "yard" else "ship"})

func put_sign(p:Vector3, fwd:Vector3, txt:String, c:int) -> void:
	var lab := Label3D.new()
	lab.text = txt
	lab.font = Game.pixel_font(true)
	lab.font_size = 96
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.pixel_size = minf(0.0076, 5.8 / maxf(1, lab.font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 96).x + 24))
	lab.outline_size = 0 if c == 0x30232a else 8
	lab.modulate = D.col(c)
	lab.position = p
	lab.rotation.y = atan2(fwd.x, fwd.z)
	sf.root.add_child(lab)

# Both station and city shops use local +Z from entrance to counter.
func shop_label(txt:String, at:Vector3, normal:Vector3, color:int, size:float) -> Label3D:
	var lab := Label3D.new()
	lab.font = Game.pixel_font(true)
	lab.font_size = 80
	lab.pixel_size = minf(size / 80.0, 2.52 / maxf(1,lab.font.get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,80).x))
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.text = txt
	lab.outline_size = 8
	lab.modulate = D.col(color)
	var direction: Vector3 = acc.xf.basis * normal
	lab.rotation.y = atan2(direction.x, direction.z)
	lab.position = acc.xf * at
	sf.root.add_child(lab)
	return lab

func shop_fitout(kind:String, w:float, d:float, h:float, cz:float, ss = null) -> void:
	var c: int = sf.shop_col(kind)
	var back := d / 2 - 0.82
	var lot := {"c": Vector2(acc.xf.origin.x, acc.xf.origin.z)}
	var b: Basis = acc.xf.basis
	var trade := kind in ["market","tailor","cantina","sage","relic"]
	var wood := 0x965333 if trade else 0x4c6470
	var edge := 0xd19857 if trade else 0xb67039
	var panel := 0x222a3b
	if ss != null:
		wood = ss.P.wood
		edge = ss.P.trim
		panel = D.shade(ss.P.lo, 0.55)
	# Repeated curved trusses over the shop floor (the classic storefront; styled shops have their own ceiling).
	for bay in (3 if ss == null else 0):
		var z := (bay - 1) * (d - 5) / 2
		for side in [-1, 1]:
			for i in 5:
				var x: float = side * (w / 2 - 1.5 - i * (w / 2 - 2) / 5)
				var drop := 0.36 + 1.96 * pow(1.0 - i / 5.0, 2)
				Vox.box(acc, Vector3(x - w * 0.045, h - drop, z), Vector3(w * 0.09, drop, 0.56), panel, true)
				Vox.box(acc, Vector3(x - w * 0.045, h - drop - 0.09, z + 0.08), Vector3(w * 0.09, 0.11, 0.4), wood, true)
		Vox.box(acc, Vector3(-1.7,h-0.35,z),Vector3(3.4,0.34,0.56),wood,true)
		for side in [-1,1]:
			var x: float = side * 2.3
			Vox.box(acc,Vector3(x-0.045,h-1.52,z+0.17),Vector3(0.09,1.32,0.09),panel)
			for i in 3:
				var span := 0.56+i*0.27
				Vox.box(acc,Vector3(x-span/2,h-1.47-i*0.14,z+0.21-span/2),Vector3(span,0.15,span),edge if i==2 else wood,true)
			Vox.box(em,Vector3(x-0.28,h-1.92,z-0.07),Vector3(0.56,0.19,0.56),0xffd297,true)
	# Tall shelves behind the counter with a round, divided transom.
	Vox.box(acc,Vector3(-5,0.2,back),Vector3(10,h-0.2,0.18),panel)
	for i in 15:
		var dx := (i-7)*0.26
		var rise := sqrt(4.0 - dx*dx) if trade else 1.78-0.6*maxf(0,absf(dx)-1)
		Vox.box(acc,Vector3(dx-0.13,4.33-rise,back-0.11),Vector3(0.26,rise*2,0.14),edge)
		Vox.box(em,Vector3(dx-0.118,4.47-rise,back-0.13),Vector3(0.236,rise*2-0.28,0.04),0x483c30 if trade else 0x234253)
	for i in [-1,0,1]:
		Vox.box(acc,Vector3(i*0.92-0.055,2.51,back-0.21),Vector3(0.11,3.65,0.12),wood)
		Vox.box(acc,Vector3(-1.88,4.3+i*0.86,back-0.22),Vector3(3.76,0.12,0.14),wood)
	for side in [-1,1]:
		var cx: float = side*3.65
		for j in 4:
			var yy := 1.36 + j*1.04
			Vox.box(acc,Vector3(cx-1.43,yy,back-0.65),Vector3(2.86,0.12,0.71),wood,true)
			for i in 5:
				var rise := 0.28+posmod(i*7+j*3,5)*0.13
				var xx := cx-1.3+i*0.53
				Vox.box(acc,Vector3(xx,yy+0.12,back-0.55),Vector3(0.46,rise,0.52),[0xb66439,0x567c77,0xdca257,0x905149][(j+i)%4])
				Vox.box(acc,Vector3(xx+0.1,yy+0.2,back-0.58),Vector3(0.24,0.11,0.04),0xe0c695)
		for j in 5:
			var x: float = side * (5.3+j*0.34)
			Vox.box(acc,Vector3(x-0.10,0.2,back-0.2),Vector3(0.20,h-0.2,0.33),wood if j%2==0 else panel)
	# Tiled runner and inlaid brass borders. Both deck and city floors are supported.
	var fy := 0.035 if sf.is_interior() else 0.206
	var start := -d/2+0.78
	for i in (floori((cz-start)/0.7) if ss == null else 0):
		for j in 6:
			var xx := (j-3)*0.68
			var tile := 0x974830 if trade else 0x344959
			if j==0 or j==5: tile = edge if i%3==0 else panel
			Vox.box(acc,Vector3(xx,fy,start+i*0.7),Vector3(0.659,0.016,0.68),D.shade(tile,0.85+0.08*((i+j)%3)))
		Vox.box(acc,Vector3(-0.15,fy+0.02,start+i*0.7+0.15),Vector3(0.3,0.01,0.3),edge)
	for i in 15:
		Vox.box(acc,Vector3(-3+i*0.4,0.1,cz-0.1),Vector3(0.38,0.97,0.13),D.shade(wood,0.76+0.1*(i%3)))
	for y in [0.22,0.93]:
		Vox.box(acc,Vector3(-3.05,y,cz-0.14),Vector3(6.1,0.09,0.16),edge)
	Vox.box(acc,Vector3(1.55,1.1,cz+0.2),Vector3(0.88,0.72,0.38),panel)
	Vox.box(em,Vector3(1.64,1.4,cz+0.18),Vector3(0.7,0.32,0.03),0x457270)
	# Mechanical till keys, receipt slot and brass pulls on the counter.
	for j in 7:
		for k in 2:
			Vox.box(acc,Vector3(1.63+j*0.109,1.16+k*0.083,cz+0.137),Vector3(0.083,0.069,0.071),0xc46541 if j==6 else 0xe5cfac)
	for line in 3:
		Vox.box(acc,Vector3(1.7,1.442+line*0.078,cz+0.168),Vector3(0.21+line*0.14,0.026,0.014),0xd4e6b4)
	for i in 5:
		Vox.box(acc,Vector3(-2.64+i*1.2,0.61,cz-0.158),Vector3(0.47,0.122,0.062),0x422d27)
		Vox.box(acc,Vector3(-2.58+i*1.2,0.65,cz-0.2),Vector3(0.35,0.046,0.057),edge)
	var lamp := OmniLight3D.new()
	lamp.position = acc.xf * Vector3(0, 4.8, 0)
	lamp.omni_range = 12.0
	lamp.light_color = Color(1.0,0.80,0.60) if trade else Color(0.87,0.93,1.0)
	if ss != null:
		lamp.light_color = ss.P.light
	lamp.light_energy = 5.2
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 25.0
	sf.root.add_child(lamp)
	if kind in ["market", "tailor", "service", "dealer"]:
		for side in [-1, 1]:
			var x: float = side * (w / 2 - 1.7)
			for bay in 3:
				var z := -4.5 + 3.25 * bay
				mark_local(lot, b, x - 0.75, z - 1.35, 1.5, 2.7, 3.6)
				Vox.box(acc, Vector3(x - 0.85, 0.0, z - 1.44), Vector3(1.7, 0.65, 2.88), panel)
				Vox.box(acc, Vector3(x + side * 0.7 - 0.1, 0.65, z - 1.44), Vector3(0.2, 3.55, 2.88), panel)
				Vox.box(acc, Vector3(x - 0.85, 3.6, z - 1.44), Vector3(1.7, 0.6, 2.88), panel)
				Vox.box(acc, Vector3(x - 0.85, 3.54, z - 1.44), Vector3(1.7, 0.06, 2.88), edge)
				for end in [-1,1]:
					Vox.box(acc,Vector3(x-side*0.74-0.07,0.21,z+end*1.38-0.07),Vector3(0.14,4,0.14),wood)
				for shelf in 3:
					Vox.box(acc,Vector3(x-0.88,0.58+shelf*0.98,z-1.38),Vector3(1.76,0.081,2.76),wood)
				var use_pos: Vector3 = acc.xf * Vector3(x - side * 2.35, 0, z)
				var caption := ""
				var idx := bay + (3 if side > 0 else 0)
				match kind:
					"market":
						var good: Dictionary = D.GOODS[idx]
						caption = good.n
						for tier in 3:
							var y := 0.65 + tier * 0.92
							Vox.box(acc, Vector3(x - 0.85, y, z - 1.44), Vector3(1.7, 0.12, 2.88), 0x926646)
							for j in 5:
								var p := Vector3(x - 0.46, y + 0.12, z - 1.28 + j * 0.53)
								var tag_x: float = x-side*0.893
								Vox.box(acc,Vector3(tag_x-0.02,y+0.008,p.z+0.06),Vector3(0.04,0.105,0.246),0xd6c29b)
								Vox.box(acc,Vector3(tag_x-side*0.024-0.007,y+0.045,p.z+0.1),Vector3(0.014,0.034,0.137),0x55392f)
								match good.id:
									"water":
										Vox.box(acc, p, Vector3(0.68, 0.54, 0.36), good.c)
										Vox.box(acc, p + Vector3(0.2, 0.54, 0.06), Vector3(0.28, 0.16, 0.24), 0xeffaff)
									"metal", "tex":
										for layer in 3:
											Vox.box(acc, p + Vector3(0, 0.2 * layer, 0), Vector3(0.95, 0.17, 0.45), D.shade(good.c, 0.72 + 0.18 * layer))
									_:
										Vox.box(acc, p, Vector3(0.92, 0.48 + 0.1 * ((tier + j) % 3), 0.42), good.c)
										Vox.box(acc, p + Vector3(-0.02, 0.19, 0.06), Vector3(0.96, 0.12, 0.3), 0xffefc0)
										if good.id == "med":
											Vox.box(acc, p + Vector3(-0.02, 0.07, 0.15), Vector3(0.96, 0.36, 0.12), 0xffefc0)
						sf.props_i.append({"pos": use_pos, "id": "quote", "txt": "Check " + good.n.to_lower() + " prices", "good": good.id})
					"tailor":
						var outfit: String = Vox.OUTFITS.keys()[idx]
						caption = Vox.OUTFITS[outfit].n
						var model := Vox.hero({"b": outfit})
						model.transform = acc.xf * Transform3D(Basis(Vector3.UP, -side * PI / 2), Vector3(x, 0.66, z))
						sf.root.add_child(model)
						sf.props_i.append({"pos": use_pos, "id": "fitting", "txt": "Try on " + caption, "outfit": outfit})
					"dealer":
						var id: String = D.SKIMS.keys()[idx]
						caption = D.SKIMS[id].n
						var mini_ride := Vox.skim_model(id)
						mini_ride.transform = acc.xf * Transform3D(Basis(Vector3.UP, -side * 0.38).scaled(Vector3.ONE * 0.33), Vector3(x, 1.94, z))
						Vox.skim_thrust(mini_ride, 0, 0, 0)
						sf.root.add_child(mini_ride)
						sf.props_i.append({"pos": use_pos, "id": "catalog", "txt": "Browse skimmers", "shop": "dealer"})
					"service":
						caption = ["Cells", "Motors", "Pumps"][bay]
						if bay == 1:
							sf.props_i.append({"pos": use_pos, "id": "diagnostics", "txt": "Run ship diagnostics"})
						for j in 3:
							var p := Vector3(x - 0.5, 0.65, z - 1.24 + j * 0.86)
							var ht := 1.1 + 0.32 * ((idx + j) % 5)
							Vox.box(acc, p, Vector3(1, ht, 0.72), 0x607488)
							Vox.box(acc, p + Vector3(-0.03, ht - 0.4, -0.03), Vector3(1.06, 0.16, 0.78), c)
							for j2 in 6:
								Vox.box(acc,p+Vector3(0.5-side*0.523-0.029,0.14+j2*0.089,0.112),Vector3(0.058,0.047,0.502),0x22303d)
							for band in [0.07,0.61]:
								Vox.box(acc,p+Vector3(0.5-side*0.56-0.037,0.04,band),Vector3(0.074,ht-0.11,0.057),0xa58052)
							Vox.box(acc, p + Vector3(0.23, ht, 0.12), Vector3(0.54, 0.26, 0.48), panel)
				shop_label(caption.to_upper(), Vector3(x - side * 0.87, 3.9, z), Vector3.LEFT * side, 0xffefd6, minf(0.34, 3.4 / caption.length()))
	if kind == "dealer":
		var pivot := Node3D.new()
		pivot.transform = acc.xf * Transform3D(Basis(Vector3.UP, 1.0), Vector3(0, 1.55, -1))
		sf.root.add_child(pivot)
		var model := Vox.skim_model("dart")
		Vox.skim_thrust(model, 0, 0, 0)
		pivot.add_child(model)
		var spin := pivot.create_tween().set_loops()
		spin.tween_property(pivot, "rotation:y", TAU, 18.0).as_relative()
		var lab := shop_label("DART GT", Vector3(0, 0.53, -4.1), Vector3.FORWARD, c, 0.38)
		sf.props_i.append({"pos": acc.xf * Vector3(0, 0, -4.9), "id": "turntable", "txt": "Show next skimmer", "pivot": pivot, "model": model, "index": D.SKIMS.keys().find("dart"), "label": lab})
		mark_local(lot, b, -1.65, -2.65, 3.3, 3.3, 2)

## Shelves, racks and props that make each shop look like what it is.
func shop_decor(kind:String, w:float, d:float, h:float, c:int) -> void:
	var sx = w / 2 - 1.6
	match kind:
		"armory":
			for s2 in [-1.0, 1.0]:
				Vox.box(acc, Vector3(s2 * sx - 0.3, 0, -d / 2 + 2), Vector3(0.6, 3.2, d - 8), 0x2a2f38)
				for k in 4:
					Vox.box(acc, Vector3(s2 * sx - 0.5, 1.0 + (k % 2) * 1.0, -d / 2 + 3 + k * 2.2), Vector3(0.3, 0.3, 1.6), 0x4a5058)
					Vox.box(em, Vector3(s2 * sx - 0.55, 1.15 + (k % 2) * 1.0, -d / 2 + 3 + k * 2.2), Vector3(0.1, 0.1, 0.4), 0xff5a5a)
			# a target dummy for the test range
			Vox.box(acc, Vector3(-0.4, 0, -d / 2 + 4), Vector3(0.8, 1.8, 0.8), 0xc9a06a)
		"cantina":
			for k in 4:
				var x = -w / 2 + 4 + (k % 2) * (w - 8)
				var z = -d / 2 + 4 + (k / 2) * 6
				disc(acc, Vector3(x, 0, z), 1.2, 1.0, 0x5a3a2a)
				Vox.box(em, Vector3(x - 0.15, 1.0, z - 0.15), Vector3(0.3, 0.3, 0.3), 0xff9a5a)
				# three stools round each table
				for j in 3:
					var sa: float = j * TAU / 3.0 + k
					var stx: float = x + cos(sa) * 1.5
					var stz: float = z + sin(sa) * 1.5
					Vox.box(acc, Vector3(stx - 0.08, 0.2, stz - 0.08), Vector3(0.16, 0.26, 0.16), 0x2a2a2e)
					Vox.box(acc, Vector3(stx - 0.25, 0.46, stz - 0.25), Vector3(0.5, 0.08, 0.5), 0x7a3a2a)
			# bar stools
			for j2 in 4:
				var sbx: float = -3.0 + j2 * 2.0
				var sbz: float = d / 2 - 4.2 - 0.95
				Vox.box(acc, Vector3(sbx - 0.08, 0.2, sbz - 0.08), Vector3(0.16, 0.26, 0.16), 0x2a2a2e)
				Vox.box(acc, Vector3(sbx - 0.25, 0.46, sbz - 0.25), Vector3(0.5, 0.08, 0.5), 0x7a3a2a)
			# the jukebox
			Vox.box(acc, Vector3(w / 2 - 2.2, 0, d / 2 - 3.0), Vector3(1.4, 2.2, 1.0), 0x3a2a4a)
			Vox.box(em, Vector3(w / 2 - 2.1, 0.8, d / 2 - 3.06), Vector3(1.2, 1.0, 0.06), 0xff5ad0)
		"dealer":
			# a skimmer on a turntable
			disc(acc, Vector3(0, 0, -1.0), 3.0, 0.3, 0x3a3f48)
			for k in 12:
				var a3 := k * TAU / 12.0
				Vox.box(em, Vector3(cos(a3) * 3.0 - 0.15, 0.3, -1.0 + sin(a3) * 3.0 - 0.15), Vector3(0.3, 0.06, 0.3), c)
		"bounty":
			for k in 6:
				Vox.box(acc, Vector3(-w / 2 + 0.7, 1.6 + (k % 2) * 1.2, -d / 2 + 2 + (k / 2) * 2.0), Vector3(0.08, 1.0, 0.8), 0xf0e0c0)
		"sage":
			disc(acc, Vector3(0, 0, -1.0), 2.4, 0.2, 0x6a5a8a)
			for k in 6:
				var a = k * TAU / 6.0
				Vox.box(em, Vector3(cos(a) * 3.0 - 0.1, 0.2, -1.0 + sin(a) * 3.0 - 0.1), Vector3(0.2, 0.6, 0.2), 0xffd27a)
		"relic":
			for k in 6:
				var cx: float = (1.0 if k>2 else -1.0)*(w/2-2.45)
				var center := Vector3(cx,0,-d/2+2.68+2.21*(k%3))
				for j in 5:
					var r := 0.38 if j in [1,2,3] else 0.61
					Vox.box(acc,center+Vector3(-r,0.21+j*0.19,-r),Vector3(2*r,0.19,2*r),0x6a483c if j%2 else 0xb58958)
				for j in 7:
					var r := 0.26-0.052*absf(3-j)
					Vox.box(em if j==3 else acc,center+Vector3(-r,1.16+j*0.106,-r),Vector3(2*r,0.106,2*r),[0x6798b5,0xc79643,0x9468a1,0x589469,0xb65962,0x81a299][k])
		"hub":
			var fc: int = D.FAC[se.hub].col
			for s2 in [-1.0, 1.0]:
				for k in 3:
					Vox.box(acc, Vector3(s2 * (w / 2 - 3) - 0.5, 0, -d / 2 + 3 + k * 5), Vector3(1.0, h, 1.0), D.shade(D.FAC[se.hub].robe, 0.9))
					Vox.box(em, Vector3(s2 * (w / 2 - 3) - 0.55, h - 2, -d / 2 + 3 + k * 5 - 0.05), Vector3(1.1, 0.3, 1.1), fc)
			disc(acc,Vector3(0,0.2,-1.0),2.2,0.065,0x344454 if se.hub=="lumen" else 0x431d32)
			for j in 32:
				var axis := Vector3(cos(j*TAU/32),0,sin(j*TAU/32))
				for ring in [0.91,1.84]:
					Vox.box(em if j%4==0 else acc,Vector3(-0.085,0.271,-1.085)+axis*ring,Vector3(0.17,0.034,0.17),fc if j%4==0 else 0xb28b55)

# Use an independent seed so decoration never shifts discoveries or shop locations.
func landscape() -> void:
	var plants: Array = pt.trees
	if plants.is_empty() or pt.get("ocean",false): return
	var rng = D.rng(int(se.seed)+84731)
	var groups := {}
	var brush := []
	var sparse: bool = se.pt in ["ice","lava","barren","desert"]
	for n in int(half*1.45):
		if sf.slice_due(): await sf.next_slice()
		var center := Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(plaza_r+5,half+18)
		for j in (3 if sparse else 6):
			var p := center+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(0,11)
			if p.length()<plaza_r+4 or p.length()>half+21 or p.y>half-12: continue
			var free := true
			for dz in range(-2,3):
				for dx in range(-2,3):
					if is_road(floori(p.x)+dx,floori(p.y)+dz):
						free=false
						break
				if not free: break
			if not free: continue
			for parcel in parcels:
				var delta: Vector2=p-parcel.c
				if absf(delta.dot(parcel.u))<parcel.x.length()+1.8 and absf(delta.dot(parcel.v))<parcel.z.length()+1.8:
					free=false
					break
			if not free: continue
			if not sparse and j>=2:
				var angle: float = rng.randf()*TAU
				for k in 3:
					var offset := Vector2.from_angle(angle+k*2.1)*0.66
					var size: float = rng.randf_range(0.57,1.19)
					brush.append(Transform3D(Basis(Vector3.UP,angle+k).scaled(Vector3.ONE*size),Vector3(p.x+offset.x,-0.08,p.y+offset.y)))
				continue
			var kind: String = plants[rng.randi_range(0,plants.size()-1)]
			var scale_factor: float = rng.randf_range(0.61,1.04) if j<2 else rng.randf_range(0.29,0.57)
			var height: float = {"pine":8,"snowpine":8,"bigtree":10,"oak":7,"rock":1.8,"shroom":4.5,"cactus":5}.get(kind,6)
			if not groups.has(kind): groups[kind]=[]
			var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_factor)
			groups[kind].append(Transform3D(basis,Vector3(p.x,-0.07,p.y)))
			sf.mark(p.x-0.55,p.y-0.55,1.1,1.1,ceili(height*scale_factor))
	if not brush.is_empty():
		var bush := Vox.Acc.new()
		for j in 9:
			var x := sin(j*4.1)*0.46
			var z := cos(j*4.1)*0.35
			var high := 0.29+0.126*(j%3)
			Vox.box(bush,Vector3(x-0.14,0,z-0.15),Vector3(0.29,high,0.32),[0x475936,0x54773a,0x789746][j%3])
			if j%2:
				Vox.box(bush,Vector3(x-0.055,high,z-0.055),Vector3(0.11,0.086,0.11),0xe6b854 if j%3 else 0xe69a83)
		sf.multi_regions([Vox.to_mesh(bush),null],brush)
	for kind in groups:
		sf.multi_regions(Vox.prop(kind,1),groups[kind])

func street_lamps() -> void:
	var tf := []
	var beds := []
	var foliage := []
	var species: String = {"desert":"cactus","lava":"spike","ice":"snowpine","barren":"crystal","ocean":"coral","jungle":"bigtree"}.get(se.pt,"oak")
	for s1 in subs:
		var L: float = (s1.b - s1.a).length()
		var dir: Vector2 = (s1.b - s1.a) / maxf(0.01, L)
		var nrm = dir.rotated(PI / 2)
		var t := 10.0
		while t < L - 6.0:
			var p: Vector2 = s1.a + dir * t + nrm * (s1.w / 2.0 + 2.2)
			var entry := p.length()<plaza_r+1
			for other in subs:
				if other.a==s1.a and other.b==s1.b: continue
				if Geometry2D.get_closest_point_to_segment(p,other.a,other.b).distance_to(p)<other.w*0.5+1:
					entry=true
					break
			for door in sf.doors:
				if p.distance_to(Vector2(door.front.x,door.front.z)) < 3.5:
					entry = true
					break
			if not entry and sf.hgt(p.x, p.y) == 0 and sf.ceil_at(p.x, p.y) == 0:
				tf.append(Transform3D(Basis.IDENTITY, Vector3(p.x, 0, p.y)))
			t += 28.0
		if se.kind=="village": continue
		# Opposite the lamps, inset the planters into the outer sidewalk.
		for idx in range(17,int(L)-12,26):
			var p: Vector2=s1.a+dir*idx-nrm*(s1.w*0.5+1.65)
			if p.length()<plaza_r+2 or p.y>half-8 or p.length()>half+2: continue
			var clear := true
			for other in subs:
				if other.a==s1.a and other.b==s1.b: continue
				if Geometry2D.get_closest_point_to_segment(p,other.a,other.b).distance_to(p)<other.w*0.5+3.6:
					clear=false
					break
			if not clear: continue
			for door in sf.doors:
				if p.distance_to(Vector2(door.front.x,door.front.z))<6: clear=false
			for step in [-2,0,2]:
				var q: Vector2 = p+dir*step
				if sf.hgt(q.x,q.y)>0 or sf.ceil_at(q.x,q.y)>0: clear=false
			if not clear: continue
			var rot := Basis(Vector3.UP,-dir.angle())
			beds.append(Transform3D(rot,Vector3(p.x,0.12,p.y)))
			var scale_tree := 0.61+0.13*sin(p.x+p.y)
			foliage.append(Transform3D(rot.scaled(Vector3.ONE*scale_tree),Vector3(p.x,0.53,p.y)))
			sf.mark(p.x-0.38,p.y-0.38,0.76,0.76,ceili(scale_tree*float({"bigtree":10,"snowpine":8,"cactus":5,"coral":3.5}.get(species,7))+0.6))
	sf.multi_regions(Vox.prop("lamp"), tf)
	if beds.is_empty(): return
	var bed := Vox.Acc.new()
	Vox.box(bed,Vector3(-1.76,0,-0.63),Vector3(3.52,0.41,1.26),0x534339)
	for side in [-1,1]:
		var z: float = side*0.64
		for j in 9:
			Vox.box(bed,Vector3(-1.8+j*0.4,0.05,z-0.102),Vector3(0.387,0.34,0.204),D.shade(0x806149,0.85+j%3*0.08))
		Vox.box(bed,Vector3(-1.84,0.39,z-0.128),Vector3(3.68,0.087,0.256),0xb69a71)
		Vox.box(bed,Vector3(side*1.71-0.093,0,-0.68),Vector3(0.186,0.44,1.36),0x4c504b)
		for k in 3:
			Vox.box(bed,Vector3(side*1.24-0.43,0.432,k*0.276-0.411),Vector3(0.86,0.068,0.25),0x9e6740)
		for k in 7:
			var x: float = side*(0.36+k*0.067)
			Vox.box(bed,Vector3(x,0.41,z*0.55),Vector3(0.108,0.13+0.064*(k%3),0.116),0x81904c if k%2 else 0x587448)
	sf.multi_regions([Vox.to_mesh(bed),null],beds)
	sf.multi_regions(Vox.prop(species,2),foliage)
