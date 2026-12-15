class_name CityGen
extends RefCounted
## City generator: road networks in several layouts, buildings in many styles placed on lots
## along the roads, landmark centres for capitals and faction hubs, and walk-in shops.
##
## Everything is written into the surface's voxel accumulators (acc = lit, em = glowing),
## its 1 m collision grid (sf.grid = height per cell), sf.roadm (1 = street/sidewalk),
## sf.ceil (interior ceiling height, so the camera stays inside shops), sf.inter (street
## points for wandering) and sf.street_nodes / street_adj (graph for people and traffic).

var sf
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
	make_roads()
	split_roads()
	paint_roads()
	make_pads()
	landmark()
	place_shops()
	fill_lots()
	street_lamps()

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
		layout = "organic"
		theme = "spire"
		plaza_r = 40.0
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
	var main_w = 14.0 if se.kind != "village" else 8.0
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
			var rings = [half * 0.36, half * 0.68, half * 0.97]
			if se.kind == "village":
				rings = [half * 0.6, half * 0.95]
			var nseg := 18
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
		if ids[0] != ids[1]:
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
	var road_c: int = D.shade(pt.g2, 0.5) if not pt.get("ocean", false) else 0x4a5058
	if se.hub == "umbral" and se.kind == "capital":
		road_c = 0x1a1618
	if se.hub == "lumen" and se.kind == "capital":
		road_c = 0xcfc6b0
	var walk_c: int = D.shade(road_c, 1.4)
	var line_c: int = D.shade(road_c, 1.9)
	var k := 0
	for s1 in subs:
		var L: float = (s1.b - s1.a).length()
		var w: float = s1.w
		acc.xf = seg_xf(s1.a, s1.b, 0.0)
		acc.use_xf = true
		var y0 = 0.02 + (k % 7) * 0.003
		Vox.box(acc, Vector3(-L / 2 - w / 2, 0.0, -w / 2 - 3.0), Vector3(L + w, y0 + 0.1, w + 6.0), walk_c)
		Vox.box(acc, Vector3(-L / 2 - w / 2, 0.0, -w / 2), Vector3(L + w, y0 + 0.12, w), road_c)
		if se.kind != "village":
			var t = -L / 2 + 2.0
			while t < L / 2 - 4.0:
				Vox.box(acc, Vector3(t, 0.0, -0.15), Vector3(3.0, y0 + 0.13, 0.3), line_c)
				t += 7.0
		k += 1
		raster_seg(s1.a, s1.b, w / 2 + 3.0)
	acc.use_xf = false
	# plaza paving
	disc(acc, Vector3.ZERO, plaza_r, 0.16, D.shade(wall_cols[0], 0.9))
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
	return sf.roadm[gx + gz * sf.gw] != 0 or sf.grid[gx + gz * sf.gw] != 0

## Voxel disc (stacked rows), used for plazas, drums, domes and tanks.
func disc(a, c:Vector3, rad:float, h:float, col:int) -> void:
	var z = -rad
	var step = maxf(1.0, rad / 8.0)
	while z < rad:
		var zm = z + step / 2.0
		var hw = sqrt(maxf(0.0, rad * rad - zm * zm))
		if hw > 0.2:
			Vox.box(a, Vector3(c.x - hw, c.y, c.z + z), Vector3(hw * 2.0, h, step), col)
		z += step

# ------------------------------------------------------------------ pads
func make_pads() -> void:
	var np: int = {"village": 2, "city": 4, "capital": 4, "core": 6}.get(se.kind, 4)
	for i in np:
		var px = -pad_span() + i * 36.0
		var pz = half + 46.0
		pad_x.append(px)
		add_road_stub(Vector2(px, half + 20), Vector2(px, half + 32))
		Vox.box(acc, Vector3(px - 14, 0, pz - 14), Vector3(28, 0.5, 28), 0x50555e)
		Vox.box(acc, Vector3(px - 12, 0.5, pz - 12), Vector3(24, 0.05, 24), 0x3a3f48)
		for kk in 8:
			var a = kk * TAU / 8.0
			Vox.box(em, Vector3(px + cos(a) * 11.5 - 0.4, 0.5, pz + sin(a) * 11.5 - 0.4), Vector3(0.8, 0.25, 0.8), 0xffc23a)
		# pad terminal: ships, upgrades, fuel and repair are all sold here
		Vox.box(acc, Vector3(px + 12.2, 0.5, pz - 13.2), Vector3(1.4, 1.6, 0.8), 0x2a2f38)
		Vox.box(em, Vector3(px + 12.3, 1.5, pz - 13.3), Vector3(1.2, 0.5, 0.1), 0x6ff0ff)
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
		if fits(c, ang, w, d):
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
func mark_rot(c:Vector2, ang:float, w:float, d:float, h:float) -> void:
	var ca = cos(ang)
	var sa = sin(ang)
	var x = -w / 2.0
	while x <= w / 2.0:
		var z = -d / 2.0
		while z <= d / 2.0:
			var p = c + Vector2(x * ca - z * sa, x * sa + z * ca)
			var gx: int = int(floor(p.x)) + sf.goff
			var gz: int = int(floor(p.y)) + sf.goff
			if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
				sf.grid[gx + gz * sf.gw] = maxi(sf.grid[gx + gz * sf.gw], clampi(int(ceil(h)), 1, 255))
			z += 0.5
		x += 0.5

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
				sf.ceil[gx + gz * sf.gw] = clampi(int(h), 1, 255)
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
		build_style(st, lot)
		placed += 1
	# parks in the gaps of garden and village towns
	if theme in ["garden", "village"]:
		for k in 30:
			var p := Vector2(r.randf_range(-half, half), r.randf_range(-half, half * 0.9))
			if p.length() < half and not is_road(int(p.x), int(p.y)) and p.length() > plaza_r:
				sf.tree_at(Vector3(p.x, 0, p.y))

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

func build_style(st:String, lot:Dictionary) -> void:
	var b = begin(lot)
	var w: float = lot.w
	var d: float = lot.d
	var hb: float = height_for(st)
	var dc: float = lot.c.length() / maxf(1.0, half)
	var tall = lerpf(1.6, 0.6, clampf(dc, 0.0, 1.0)) * hb
	var col = wall()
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
	end_local()
	mark_rot(lot.c, lot.ang, w, d, hmax)

# ------------------------------------------------------------------ building styles (local frame, front = -z)
func windows(x0:float, z0:float, w:float, d:float, y0:float, h:float, dens:float = 0.62) -> void:
	var wc: int = win_cols[r.randi_range(0, win_cols.size() - 1)]
	var y = y0 + 1.8
	var seed_i = r.randi()
	while y < y0 + h - 1.4:
		for side in 4:
			var horiz = side < 2
			var span = w if horiz else d
			var k := 1.0
			while k < span - 1.6:
				if D.ih(seed_i, int(y * 3), int(k * 5), side) < dens:
					var ww := 1.3
					match side:
						0: Vox.box(em, Vector3(x0 + k, y, z0 - 0.06), Vector3(ww, 1.4, 0.06), wc)
						1: Vox.box(em, Vector3(x0 + k, y, z0 + d), Vector3(ww, 1.4, 0.06), wc)
						2: Vox.box(em, Vector3(x0 - 0.06, y, z0 + k), Vector3(0.06, 1.4, ww), wc)
						3: Vox.box(em, Vector3(x0 + w, y, z0 + k), Vector3(0.06, 1.4, ww), wc)
				k += 2.4
		y += 3.6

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
		Vox.box(acc, Vector3(x0, y, z0), Vector3(ww, th, dd), D.shade(col, 1.0 - t * 0.06))
		windows(x0, z0, ww, dd, y, th)
		# ledge
		Vox.box(acc, Vector3(x0 - 0.3, y + th, z0 - 0.3), Vector3(ww + 0.6, 0.5, dd + 0.6), accent)
		y += th + 0.5
		var sh = r.randf_range(0.15, 0.28)
		x0 += ww * sh / 2
		z0 += dd * sh / 2
		ww *= 1.0 - sh
		dd *= 1.0 - sh
	# crown: vertical fins + beacon
	for f in 4:
		var fx = x0 + ww * (0.2 + f * 0.2)
		Vox.box(acc, Vector3(fx, y, z0 + dd * 0.3), Vector3(0.4, 4.0, dd * 0.4), accent)
	beacon(0, y + 4.0, 0)
	return y + 10.0

func s_slab(w:float, d:float, h:float, col:int) -> float:
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, h, d), col)
	windows(-w / 2, -d / 2, w, d, 0, h, 0.5)
	# balconies on the front every floor
	var y := 3.6
	while y < h - 2:
		Vox.box(acc, Vector3(-w / 2 + 1, y, -d / 2 - 1.2), Vector3(w - 2, 0.3, 1.2), D.shade(col, 0.8))
		Vox.box(acc, Vector3(-w / 2 + 1, y + 0.3, -d / 2 - 1.2), Vector3(w - 2, 0.8, 0.15), D.shade(accent, 0.9))
		y += 3.6 * (2 if r.randf() < 0.5 else 1)
	# rooftop units and a water tank
	Vox.box(acc, Vector3(-w / 2 + 1, h, -d / 2 + 1), Vector3(w * 0.3, 1.8, d * 0.3), D.shade(col, 0.7))
	disc(acc, Vector3(w * 0.2, h, d * 0.1), 1.8, 3.0, 0x8a9099)
	return h + 3.0

func s_arcade(w:float, d:float, h:float, col:int) -> float:
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2 + 3.0), Vector3(w, h, d - 3.0), col)
	# colonnade with an overhang along the street
	var x = -w / 2 + 0.6
	while x < w / 2 - 0.5:
		Vox.box(acc, Vector3(x, 0, -d / 2 + 0.4), Vector3(0.7, h - 0.6, 0.7), D.shade(col, 1.15))
		x += 3.2
	Vox.box(acc, Vector3(-w / 2 - 0.3, h - 0.6, -d / 2), Vector3(w + 0.6, 0.6, d), accent)
	windows(-w / 2, -d / 2 + 3.0, w, d - 3.0, 0, h, 0.8)
	# roof garden
	for k in 4:
		Vox.box(acc, Vector3(-w / 2 + 1 + k * (w - 2) / 4.0, h, -d / 2 + 2), Vector3((w - 2) / 4.0 - 0.8, 0.9, d - 4), D.shade(0x3f8a3a, 0.9 + k * 0.05))
	return h + 1.0

func s_dome(w:float, d:float, h:float, col:int) -> float:
	var rad = minf(w, d) * 0.48
	disc(acc, Vector3(0, 0, 0), rad, h, col)
	# window ring
	for k in 12:
		var a = k * TAU / 12.0
		Vox.box(em, Vector3(cos(a) * (rad + 0.02) - 0.5, h * 0.55, sin(a) * (rad + 0.02) - 0.5), Vector3(1.0, 1.2, 1.0), win_cols[0])
	# stepped dome
	var y = h
	var rr = rad
	while rr > 1.0:
		disc(acc, Vector3(0, y, 0), rr, 1.2, D.shade(accent, 1.0 + (rad - rr) * 0.03))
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
		Vox.box(acc, Vector3(ox, y, oz), Vector3(hw, lh, hd), D.shade(col, 0.9 + l * 0.05))
		windows(ox, oz, hw, hd, y, lh, 0.45)
		# a stripe and a pipe run
		Vox.box(acc, Vector3(ox - 0.1, y + lh - 0.5, oz - 0.1), Vector3(hw + 0.2, 0.3, hd + 0.2), accent)
		Vox.box(acc, Vector3(ox + hw - 0.5, 0, oz - 0.3), Vector3(0.3, y + lh, 0.3), 0x7a808a)
		y += lh
	return y + 1.0

func s_zig(w:float, d:float, h:float, col:int) -> float:
	var steps = r.randi_range(4, 6)
	var sh = h / steps
	for k in steps:
		var f = 1.0 - float(k) / steps * 0.75
		Vox.box(acc, Vector3(-w / 2 * f, k * sh, -d / 2 * f), Vector3(w * f, sh, d * f), D.shade(col, 1.0 - k * 0.04))
		Vox.box(em, Vector3(-w / 2 * f - 0.05, k * sh + sh - 0.4, -d / 2 * f - 0.05), Vector3(w * f + 0.1, 0.2, 0.1), win_cols[0])
	return h + 1.0

func s_spire(w:float, d:float, h:float, col:int) -> float:
	var pod = r.randf_range(6, 10)
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, pod, d), D.shade(col, 0.85))
	windows(-w / 2, -d / 2, w, d, 0, pod)
	var nw = minf(w, d) * 0.4
	Vox.box(acc, Vector3(-nw / 2, pod, -nw / 2), Vector3(nw, h, nw), col)
	windows(-nw / 2, -nw / 2, nw, nw, pod, h, 0.4)
	# fins up the needle
	for s2 in [-1.0, 1.0]:
		Vox.box(acc, Vector3(s2 * nw / 2 - (0.4 if s2 < 0 else 0.0), pod, -0.2), Vector3(0.4, h * 0.85, 0.4), accent)
	# rings
	var y = pod + h * 0.3
	while y < pod + h - 4:
		Vox.box(acc, Vector3(-nw / 2 - 1.0, y, -nw / 2 - 1.0), Vector3(nw + 2.0, 0.6, nw + 2.0), accent)
		Vox.box(em, Vector3(-nw / 2 - 1.05, y + 0.6, -nw / 2 - 1.05), Vector3(nw + 2.1, 0.12, nw + 2.1), win_cols[0])
		y += h * 0.25
	beacon(0, pod + h, 0, win_cols[0] if se.hub == "umbral" else 0xff4040)
	return pod + h + 8.0

func s_works(w:float, d:float, col:int) -> float:
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w * 0.6, 7, d), D.shade(col, 0.85))
	# saw-tooth roof
	var x = -w / 2
	while x < -w / 2 + w * 0.6 - 2:
		Vox.box(acc, Vector3(x, 7, -d / 2), Vector3(2.0, 2.0, d), D.shade(col, 0.75))
		Vox.box(em, Vector3(x + 2.0, 7, -d / 2), Vector3(0.1, 2.0, d), win_cols[0])
		x += 3.0
	# tanks and a chimney
	disc(acc, Vector3(w * 0.25, 0, -d * 0.2), minf(3.5, d * 0.2), 9.0, 0x9aa0a8)
	disc(acc, Vector3(w * 0.25, 0, d * 0.25), minf(3.0, d * 0.18), 7.0, 0x8a9099)
	Vox.box(acc, Vector3(-w / 2 + 1, 0, d / 2 - 3), Vector3(1.6, 18, 1.6), 0x5a5a62)
	Vox.box(em, Vector3(-w / 2 + 1, 18, d / 2 - 3), Vector3(1.6, 0.6, 1.6), 0xff8a3a)
	Vox.box(acc, Vector3(-w / 2 + w * 0.6, 4, -0.4), Vector3(w * 0.4, 0.8, 0.8), 0x7a808a)
	return 19.0

func s_hut(w:float, d:float, col:int) -> float:
	var rad = minf(w, d) * 0.42
	disc(acc, Vector3.ZERO, rad, 3.4, col)
	var y := 3.4
	var rr = rad + 0.8
	var thatch: int = D.shade(accent, 0.9)
	while rr > 0.6:
		disc(acc, Vector3(0, y, 0), rr, 0.7, thatch)
		y += 0.7
		rr -= 0.9
	Vox.box(acc, Vector3(-0.8, 0, -rad - 0.05), Vector3(1.6, 2.4, 0.15), 0x3a2a22)
	Vox.box(em, Vector3(rad * 0.5, 1.6, -rad * 0.8), Vector3(0.6, 0.6, 0.1), 0xffc070)
	return y

func s_adobe(w:float, d:float, col:int) -> float:
	var h = r.randf_range(4, 7)
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, h, d), col)
	Vox.box(acc, Vector3(-w / 2 - 0.2, h, -d / 2 - 0.2), Vector3(w + 0.4, 0.8, d + 0.4), D.shade(col, 1.1))
	# roof beams poking out
	for k in 5:
		Vox.box(acc, Vector3(-w / 2 + 1 + k * (w - 2) / 4.0, h - 1.0, -d / 2 - 0.8), Vector3(0.35, 0.35, 0.8), 0x6a4a2a)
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
	Vox.box(acc, Vector3(-1.0, 0, -minf(w, d) * 0.45 - 1.6), Vector3(2.0, 2.0, 2.0), 0xe0eaf4)
	Vox.box(em, Vector3(-0.5, 0.2, -minf(w, d) * 0.45 - 1.65), Vector3(1.0, 1.4, 0.06), 0xffc070)
	return y

func s_stilt(w:float, d:float, col:int) -> float:
	var deck := 3.0
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		Vox.box(acc, Vector3(p.x * (w / 2 - 0.6) - 0.3, 0, p.y * (d / 2 - 0.6) - 0.3), Vector3(0.6, deck, 0.6), 0x5a4030)
	Vox.box(acc, Vector3(-w / 2, deck, -d / 2), Vector3(w, 0.4, d), 0x7a5a3a)
	Vox.box(acc, Vector3(-w / 2 + 1, deck + 0.4, -d / 2 + 1), Vector3(w - 2, 3.2, d - 2), col)
	var y = deck + 3.6
	for k in 4:
		Vox.box(acc, Vector3(-w / 2 + k * 0.9, y + k * 0.7, -d / 2), Vector3(w - k * 1.8, 0.7, d), D.shade(accent, 0.9 - k * 0.05))
	# ladder
	for k in 4:
		Vox.box(acc, Vector3(-0.6, k * 0.8, -d / 2 - 0.4), Vector3(1.2, 0.15, 0.3), 0x6a4a2a)
	return y + 3.0

func s_bunker(w:float, d:float, col:int) -> float:
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, 3.6, d), D.shade(col, 0.8))
	Vox.box(acc, Vector3(-w / 2 + 1, 3.6, -d / 2 + 1), Vector3(w - 2, 1.2, d - 2), D.shade(col, 0.7))
	Vox.box(em, Vector3(-w / 2 + 1, 2.0, -d / 2 - 0.06), Vector3(w - 2, 0.4, 0.06), win_cols[0])
	Vox.box(acc, Vector3(w / 2 - 2, 4.8, 0), Vector3(0.3, 4.0, 0.3), 0x8a9099)
	return 5.0

# ------------------------------------------------------------------ the centre of town
func landmark() -> void:
	sf.plaza = Vector2.ZERO
	var kind: String = se.kind
	if kind == "core":
		# the Core Spire: a needle visible from orbit, ringed by light
		var b = Vector3.ZERO
		disc(acc, b, 16, 12, 0x9aa4b4)
		disc(acc, b + Vector3(0, 12, 0), 11, 40, 0xb8c2d0)
		Vox.box(acc, Vector3(-4, 52, -4), Vector3(8, 160, 8), 0xd0d8e4)
		var y := 60.0
		while y < 200:
			disc(acc, Vector3(0, y, 0), 9.0 - (y - 60) * 0.03, 1.0, 0x8a94a4)
			disc(em, Vector3(0, y + 1.0, 0), 9.2 - (y - 60) * 0.03, 0.3, 0x9ee7ff)
			y += 22.0
		Vox.box(em, Vector3(-1.5, 212, -1.5), Vector3(3, 3, 3), 0x9ee7ff)
		for k in 4:
			var a = k * TAU / 4.0 + PI / 4
			Vox.box(em, Vector3(cos(a) * 15.5 - 0.5, 0.2, sin(a) * 15.5 - 0.5), Vector3(1, 30, 1), 0x9ee7ff)
		mark_disc(Vector2.ZERO, 17, 215)
		ring_trees(30.0, 8)
	elif kind == "capital" and se.hub == "lumen":
		# the Lumen Citadel: white terraces, a golden dome and a pillar of light
		var fc: int = D.FAC.lumen.col
		for st in 5:
			var s2 = 30.0 - st * 5.0
			Vox.box(acc, Vector3(-s2 / 2, st * 3.0, -s2 / 2 - 6), Vector3(s2, 3.0, s2), D.shade(0xf2eee4, 1.0 - st * 0.03))
			Vox.box(em, Vector3(-s2 / 2 - 0.05, st * 3.0 + 2.5, -s2 / 2 - 6.05), Vector3(s2 + 0.1, 0.25, s2 + 0.1), fc)
		var y := 15.0
		var rr := 6.0
		while rr > 0.8:
			disc(acc, Vector3(0, y, -6), rr, 1.0, 0xe8b840)
			y += 1.0
			rr *= 0.82
		Vox.box(em, Vector3(-0.8, y, -6.8), Vector3(1.6, 60, 1.6), 0xfff0a0)
		mark_rot(Vector2(0, -6), 0.0, 30, 30, 22)
		# reflecting pools and gardens
		for s3 in [-1.0, 1.0]:
			Vox.box(em, Vector3(s3 * 24 - 5, 0.17, 8), Vector3(10, 0.05, 20), 0x6fd0ff)
		ring_trees(34.0, 12)
		hub_door(Vector3(0, 0, 9.5), Vector3(0, 0, 1))
	elif kind == "capital" and se.hub == "umbral":
		# the Umbral Maw: a black jagged pyramid veined with red, spikes all round
		for st in 7:
			var s2 = 34.0 - st * 4.6
			Vox.box(acc, Vector3(-s2 / 2 + r.randf_range(-0.6, 0.6), st * 4.0, -s2 / 2 - 6), Vector3(s2, 4.0, s2), D.shade(0x1a1418, 1.0 + st * 0.03))
			Vox.box(em, Vector3(-s2 / 2 - 0.05, st * 4.0 + 1.2, -s2 / 2 - 6.05), Vector3(0.3, 2.0, s2 * 0.6), 0xff2a2a)
		Vox.box(em, Vector3(-0.6, 28, -6.6), Vector3(1.2, 50, 1.2), 0xff2030)
		mark_rot(Vector2(0, -6), 0.0, 34, 34, 30)
		for k in 14:
			var a = k * TAU / 14.0
			spike(Vector3(cos(a) * 36, 0, sin(a) * 36), r.randf_range(6, 16))
		hub_door(Vector3(0, 0, 11.5), Vector3(0, 0, 1))
	else:
		var f = Vox.mi(Vox.prop("fountain"))
		f.position = Vector3(0, 0.15, 0)
		sf.root.add_child(f)
		mark_disc(Vector2.ZERO, 3.0, 2)
		ring_trees(plaza_r - 6.0, 6 if kind != "village" else 4)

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

func build_shop(kind:String, lot:Dictionary) -> void:
	var b = begin(lot)
	var w: float = lot.w
	var d: float = lot.d
	var h = 7.0 if kind != "hub" else 10.0
	var col: int = wall()
	var c: int = sf.shop_col(kind)
	if kind == "hub":
		col = 0xeeeae0 if se.hub == "lumen" else 0x241c26
	var t := 0.6
	var door_w := 3.6
	var floor_c: int = D.shade(col, 0.55)
	# floor, walls with a doorway in the front, roof
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w, 0.2, d), floor_c)
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(w / 2 - door_w / 2, h, t), col)
	Vox.box(acc, Vector3(door_w / 2, 0, -d / 2), Vector3(w / 2 - door_w / 2, h, t), col)
	Vox.box(acc, Vector3(-door_w / 2, 3.4, -d / 2), Vector3(door_w, h - 3.4, t), col, true)
	Vox.box(acc, Vector3(-w / 2, 0, d / 2 - t), Vector3(w, h, t), col)
	Vox.box(acc, Vector3(-w / 2, 0, -d / 2), Vector3(t, h, d), col)
	Vox.box(acc, Vector3(w / 2 - t, 0, -d / 2), Vector3(t, h, d), col)
	Vox.box(acc, Vector3(-w / 2 - 0.3, h, -d / 2 - 0.3), Vector3(w + 0.6, 0.7, d + 0.6), accent, true)
	# shop sign + awning over the door
	Vox.box(acc, Vector3(-door_w / 2 - 1.2, 3.6, -d / 2 - 1.6), Vector3(door_w + 2.4, 0.3, 1.6), D.shade(c, 0.7), true)
	Vox.box(em, Vector3(-door_w / 2 - 1.3, 3.5, -d / 2 - 1.65), Vector3(door_w + 2.6, 0.15, 0.08), c)
	# interior lighting strips and back-wall glow panel
	for k in 3:
		Vox.box(em, Vector3(-w / 2 + 2 + k * (w - 4) / 2.0 - 1.0, h - 0.25, -1.0), Vector3(2.0, 0.1, 2.0), 0xfff2d0)
	Vox.box(em, Vector3(-w / 2 + 3, 3.0, d / 2 - t - 0.06), Vector3(w - 6, 1.0, 0.06), c)
	# the counter across the back, shopkeeper behind it
	var cz = d / 2 - 4.2
	Vox.box(acc, Vector3(-4, 0, cz), Vector3(8, 1.1, 1.2), D.shade(accent, 0.8))
	Vox.box(acc, Vector3(-4.1, 1.1, cz - 0.1), Vector3(8.2, 0.12, 1.4), D.shade(col, 1.2))
	shop_decor(kind, w, d, h, c)
	end_local()
	# collision: walls (not the doorway), counter; ceiling map for the camera
	mark_local(lot, b, -w / 2, -d / 2, w / 2 - door_w / 2, t, h)
	mark_local(lot, b, door_w / 2, -d / 2, w / 2 - door_w / 2, t, h)
	mark_local(lot, b, -w / 2, d / 2 - t, w, t, h)
	mark_local(lot, b, -w / 2, -d / 2, t, d, h)
	mark_local(lot, b, w / 2 - t, -d / 2, t, d, h)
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
	put_sign(front + Vector3(0, 4.6, 0) - fwd * 0.4, fwd, sf.shop_name(kind).to_upper(), c)
	# things to use inside
	var props = {"cantina": [[Vector3(w / 2 - 1.5, 0, d / 2 - 4.4), "jukebox", "Play the jukebox"], [Vector3(-2.5, 0, cz - 1.0), "drink", "Order a drink (5 cr)"],
			[Vector3(-w / 2 + 4, 0, -d / 2 + 5.4), "seat", "Sit down"], [Vector3(w / 2 - 4, 0, -d / 2 + 5.4), "seat", "Sit down"]],
		"market": [[Vector3(-w / 2 + 2.6, 0, -d / 2 + 4.5), "haggle", "Haggle with the stall owner"]],
		"armory": [[Vector3(w / 2 - 2.4, 0, -d / 2 + 6), "rack", "Browse the weapon rack"]],
		"tailor": [[Vector3(-w / 2 + 3, 0, -d / 2 + 5.4), "mirror", "Try things on"]],
		"bounty": [[Vector3(-w / 2 + 1.8, 0, -d / 2 + 4), "board", "Read the bounty board"]],
		"sage": [[Vector3(0, 0, -1.0), "meditate", "Meditate with the sage"]],
		"dealer": [[Vector3(0, 0, -4.4), "turntable", "Look at the showroom skimmer"]],
		"hub": [[Vector3(0, 0, -1.0), "meditate", "Meditate in the circle"]]}
	for pr in props.get(kind, []):
		sf.props_i.append({"pos": to_w.call(pr[0]), "id": pr[1], "txt": pr[2], "shop": kind if kind != "yard" else "ship"})

func put_sign(p:Vector3, fwd:Vector3, txt:String, c:int) -> void:
	var lab := Label3D.new()
	lab.text = txt
	lab.font = Game.pixel_font(true)
	lab.font_size = 96
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.pixel_size = 0.01
	lab.outline_size = 12
	lab.modulate = D.col(c)
	lab.position = p
	lab.rotation.y = atan2(fwd.x, fwd.z)
	sf.root.add_child(lab)

## Shelves, racks and props that make each shop look like what it is.
func shop_decor(kind:String, w:float, d:float, h:float, c:int) -> void:
	var sx = w / 2 - 1.6
	match kind:
		"market":
			for s2 in [-1.0, 1.0]:
				for k in 3:
					var z = -d / 2 + 3 + k * 3.2
					Vox.box(acc, Vector3(s2 * sx - 0.6, 0, z), Vector3(1.2, 2.4, 2.4), 0x6a4a2a)
					for g in 3:
						Vox.box(acc, Vector3(s2 * sx - 0.5, 0.5 + g * 0.7, z + 0.2), Vector3(1.0, 0.45, 2.0), [0xd9a066, 0x7dd06a, 0xff9a5a, 0x9ee7ff][(k + g) % 4])
		"armory":
			for s2 in [-1.0, 1.0]:
				Vox.box(acc, Vector3(s2 * sx - 0.3, 0, -d / 2 + 2), Vector3(0.6, 3.2, d - 8), 0x2a2f38)
				for k in 4:
					Vox.box(acc, Vector3(s2 * sx - 0.5, 1.0 + (k % 2) * 1.0, -d / 2 + 3 + k * 2.2), Vector3(0.3, 0.3, 1.6), 0x4a5058)
					Vox.box(em, Vector3(s2 * sx - 0.55, 1.15 + (k % 2) * 1.0, -d / 2 + 3 + k * 2.2), Vector3(0.1, 0.1, 0.4), 0xff5a5a)
			# a target dummy for the test range
			Vox.box(acc, Vector3(-0.4, 0, -d / 2 + 4), Vector3(0.8, 1.8, 0.8), 0xc9a06a)
		"tailor":
			for k in 4:
				var x = -w / 2 + 3 + k * (w - 6) / 3.0
				Vox.box(acc, Vector3(x - 0.1, 0, -d / 2 + 4), Vector3(0.2, 1.2, 0.2), 0x8a9099)
				Vox.box(acc, Vector3(x - 0.5, 1.2, -d / 2 + 3.8), Vector3(1.0, 1.4, 0.6), [0xc58ae0, 0x3a7bd5, 0xe8e8e8, 0x2b2f3a][k])
		"cantina":
			for k in 4:
				var x = -w / 2 + 4 + (k % 2) * (w - 8)
				var z = -d / 2 + 4 + (k / 2) * 6
				disc(acc, Vector3(x, 0, z), 1.2, 1.0, 0x5a3a2a)
				Vox.box(em, Vector3(x - 0.15, 1.0, z - 0.15), Vector3(0.3, 0.3, 0.3), 0xff9a5a)
			# the jukebox
			Vox.box(acc, Vector3(w / 2 - 2.2, 0, d / 2 - 3.0), Vector3(1.4, 2.2, 1.0), 0x3a2a4a)
			Vox.box(em, Vector3(w / 2 - 2.1, 0.8, d / 2 - 3.06), Vector3(1.2, 1.0, 0.06), 0xff5ad0)
		"service":
			Vox.box(acc, Vector3(-w / 2 + 1.2, 0, -d / 2 + 2), Vector3(1.4, 2.0, 1.4), 0x7dd06a)
			Vox.box(acc, Vector3(w / 2 - 2.6, 0, -d / 2 + 2), Vector3(1.4, 2.0, 1.4), 0x7dd06a)
			for k in 3:
				Vox.box(acc, Vector3(-w / 2 + 1.2, 0, -d / 2 + 5 + k * 1.6), Vector3(1.0, 1.0, 1.0), 0xc9a06a)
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
			for k in 5:
				Vox.box(acc, Vector3(-w / 2 + 2 + k * 2.6, 0, -d / 2 + 3), Vector3(1.0, 1.1, 1.0), 0x4a3a2a)
				Vox.box(em, Vector3(-w / 2 + 2.3 + k * 2.6, 1.1, -d / 2 + 3.3), Vector3(0.4, 0.4, 0.4), [0x9ee7ff, 0xffd27a, 0xc58ae0, 0x7dd06a, 0xff5a5a][k])
		"hub":
			var fc: int = D.FAC[se.hub].col
			for s2 in [-1.0, 1.0]:
				for k in 3:
					Vox.box(acc, Vector3(s2 * (w / 2 - 3) - 0.5, 0, -d / 2 + 3 + k * 5), Vector3(1.0, h, 1.0), D.shade(D.FAC[se.hub].robe, 0.9))
					Vox.box(em, Vector3(s2 * (w / 2 - 3) - 0.55, h - 2, -d / 2 + 3 + k * 5 - 0.05), Vector3(1.1, 0.3, 1.1), fc)
			disc(em, Vector3(0, 0.2, -1.0), 2.2, 0.05, fc)

func street_lamps() -> void:
	var tf := []
	for s1 in subs:
		var L: float = (s1.b - s1.a).length()
		var dir: Vector2 = (s1.b - s1.a) / maxf(0.01, L)
		var nrm = dir.rotated(PI / 2)
		var t := 10.0
		while t < L - 6.0:
			var p: Vector2 = s1.a + dir * t + nrm * (s1.w / 2.0 + 2.2)
			if not sf.hgt(p.x, p.y) > 0:
				tf.append(Transform3D(Basis.IDENTITY, Vector3(p.x, 0, p.y)))
			t += 28.0
	sf.multi(Vox.prop("lamp"), tf)
