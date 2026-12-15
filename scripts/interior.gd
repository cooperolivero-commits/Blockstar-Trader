class_name InteriorGen
extends RefCounted
## Walkable interiors: space stations (hangar + promenade of shops), freighters you can board
## (cargo hold, crew, captain) and the deck of your own big ship (bridge, corridor, bay, bunks).
## They reuse the surface's on-foot systems: the collision grid, ceiling map, street graph, doors
## (shopkeepers) and props_i (things to use).

var sf
var r: RandomNumberGenerator
var acc
var em
var se: Dictionary
const H := 7.0          # ceiling height in corridors and rooms
const WALL := 0x4a5058
const WALL2 := 0x3a3f48
const FLOOR := 0x2a2e36
const TRIM := 0x6ff0ff
var door_h := 3.6       # doorway height; walls above it are filled with a lintel

func build(sf_, acc_, em_) -> void:
	sf = sf_
	acc = acc_
	em = em_
	se = sf.se
	r = D.rng(int(se.seed) + 777)
	sf.half = 120.0
	match se.kind:
		"station": build_station()
		"freighter": build_freighter()
		"deck": build_deck()
	# a star field outside every window
	stars_outside()

# ------------------------------------------------------------------ primitives
## A rectangular room or corridor: floor, ceiling, walls with optional gaps.
## gaps: array of [side, center_offset, width] where side is "n","s","e","w".
func room(x0:float, z0:float, w:float, d:float, h:float, gaps:Array, wc:int = WALL, windows:bool = false) -> void:
	Vox.box(acc, Vector3(x0, -0.2, z0), Vector3(w, 0.2, d), FLOOR)
	# floor seams
	var k := 2.0
	while k < w:
		Vox.box(acc, Vector3(x0 + k, 0.0, z0), Vector3(0.06, 0.02, d), 0x3a3f48)
		k += 4.0
	Vox.box(acc, Vector3(x0, h, z0), Vector3(w, 0.4, d), WALL2, true)
	# ceiling light strips
	var lz := z0 + 3.0
	while lz < z0 + d - 2.0:
		Vox.box(em, Vector3(x0 + w / 2.0 - 1.5, h - 0.08, lz), Vector3(3.0, 0.08, 0.4), 0xe8f4ff)
		lz += 8.0
	wall_side(x0, z0, w, true, h, gaps_for(gaps, "n"), wc, windows)
	wall_side(x0, z0 + d - 0.5, w, true, h, gaps_for(gaps, "s"), wc, windows)
	wall_side(x0, z0, d, false, h, gaps_for(gaps, "w"), wc, windows)
	wall_side(x0 + w - 0.5, z0, d, false, h, gaps_for(gaps, "e"), wc, windows)
	# camera ceiling everywhere inside
	ceil_rect(x0, z0, w, d, h - 0.3)

func gaps_for(gaps:Array, side:String) -> Array:
	var out := []
	for g in gaps:
		if g[0] == side:
			out.append([g[1], g[2], g[3] if g.size() > 3 else door_h])
	return out

## One wall run along x (horiz) or z, split around door gaps.
func wall_side(x0:float, z0:float, L:float, horiz:bool, h:float, gaps:Array, wc:int, windows:bool) -> void:
	var cuts := [[0.0, L]]
	for g in gaps:
		var a: float = g[0] - g[1] / 2.0
		var b: float = g[0] + g[1] / 2.0
		var nxt := []
		for c in cuts:
			if b <= c[0] or a >= c[1]:
				nxt.append(c)
			else:
				if a > c[0]:
					nxt.append([c[0], a])
				if b < c[1]:
					nxt.append([b, c[1]])
		cuts = nxt
	for c in cuts:
		var s0: float = c[0]
		var ln: float = c[1] - c[0]
		if ln < 0.1:
			continue
		if horiz:
			Vox.box(acc, Vector3(x0 + s0, 0, z0), Vector3(ln, h, 0.5), wc)
			Vox.box(em, Vector3(x0 + s0, 0.9, z0 - 0.02), Vector3(ln, 0.08, 0.54), TRIM)
			mark(x0 + s0, z0, ln, 0.5, h)
			if windows and ln > 4.0:
				Vox.box(em, Vector3(x0 + s0 + 1.0, 2.4, z0 - 0.03), Vector3(ln - 2.0, 1.6, 0.56), 0x0a1020)
		else:
			Vox.box(acc, Vector3(x0, 0, z0 + s0), Vector3(0.5, h, ln), wc)
			Vox.box(em, Vector3(x0 - 0.02, 0.9, z0 + s0), Vector3(0.54, 0.08, ln), TRIM)
			mark(x0, z0 + s0, 0.5, ln, h)
			if windows and ln > 4.0:
				Vox.box(em, Vector3(x0 - 0.03, 2.4, z0 + s0 + 1.0), Vector3(0.56, 1.6, ln - 2.0), 0x0a1020)
	# door frames: metal posts and header, a thin warm light strip along the header's underside,
	# and a solid lintel filling the wall above
	for g in gaps:
		var gc: float = g[0]
		var gw: float = g[1]
		var dh: float = minf(g[2], h)
		if horiz:
			if dh < h:
				Vox.box(acc, Vector3(x0 + gc - gw / 2.0, dh, z0), Vector3(gw, h - dh, 0.5), wc, true)
			Vox.box(acc, Vector3(x0 + gc - gw / 2.0 - 0.2, 0, z0 - 0.06), Vector3(0.2, dh + 0.2, 0.62), 0x5a5e68)
			Vox.box(acc, Vector3(x0 + gc + gw / 2.0, 0, z0 - 0.06), Vector3(0.2, dh + 0.2, 0.62), 0x5a5e68)
			Vox.box(acc, Vector3(x0 + gc - gw / 2.0 - 0.2, dh, z0 - 0.06), Vector3(gw + 0.4, 0.2, 0.62), 0x5a5e68, true)
			Vox.box(em, Vector3(x0 + gc - gw / 2.0, dh - 0.04, z0 + 0.2), Vector3(gw, 0.04, 0.1), 0xffb04a, true)
		else:
			if dh < h:
				Vox.box(acc, Vector3(x0, dh, z0 + gc - gw / 2.0), Vector3(0.5, h - dh, gw), wc, true)
			Vox.box(acc, Vector3(x0 - 0.06, 0, z0 + gc - gw / 2.0 - 0.2), Vector3(0.62, dh + 0.2, 0.2), 0x5a5e68)
			Vox.box(acc, Vector3(x0 - 0.06, 0, z0 + gc + gw / 2.0), Vector3(0.62, dh + 0.2, 0.2), 0x5a5e68)
			Vox.box(acc, Vector3(x0 - 0.06, dh, z0 + gc - gw / 2.0 - 0.2), Vector3(0.62, 0.2, gw + 0.4), 0x5a5e68, true)
			Vox.box(em, Vector3(x0 + 0.2, dh - 0.04, z0 + gc - gw / 2.0), Vector3(0.1, 0.04, gw), 0xffb04a, true)

func mark(x0:float, z0:float, w:float, d:float, h:float) -> void:
	sf.mark(x0, z0, w, d, h)

func ceil_rect(x0:float, z0:float, w:float, d:float, h:float) -> void:
	for z in range(int(floor(z0)), int(ceil(z0 + d))):
		for x in range(int(floor(x0)), int(ceil(x0 + w))):
			var gx: int = x + sf.goff
			var gz: int = z + sf.goff
			if gx >= 0 and gx < sf.gw and gz >= 0 and gz < sf.gw:
				sf.ceil[gx + gz * sf.gw] = clampi(int(h), 1, 255)

func crate(x:float, z:float, s:float, c:int) -> void:
	Vox.box(acc, Vector3(x, 0, z), Vector3(s, s, s), c)
	Vox.box(acc, Vector3(x - 0.05, s * 0.45, z - 0.05), Vector3(s + 0.1, s * 0.1, s + 0.1), D.shade(c, 0.7))
	mark(x, z, s, s, s)

func node_path(pts:Array) -> void:
	# a simple walk graph along corridors for crew and passengers
	var base: int = sf.street_nodes.size()
	for i in pts.size():
		sf.street_nodes.append(pts[i])
		sf.street_adj.append([])
		sf.inter.append(pts[i])
	for i in pts.size() - 1:
		sf.street_adj[base + i].append(base + i + 1)
		sf.street_adj[base + i + 1].append(base + i)

## A shop room off a corridor: counter, keeper, decor, sign. door_side is where the corridor is.
func shop_room(kind:String, x0:float, z0:float, w:float, d:float, door_side:String) -> void:
	var dc := (w if door_side in ["n", "s"] else d) / 2.0
	room(x0, z0, w, d, H, [[door_side, dc, 3.6]], D.shade(sf.shop_col(kind), 0.45))
	var c: int = sf.shop_col(kind)
	# counter at the far wall
	var far: String = {"n": "s", "s": "n", "e": "w", "w": "e"}[door_side]
	var cx := x0 + w / 2.0
	var cz := z0 + d / 2.0
	var face := Vector3.ZERO
	var keeper := Vector3.ZERO
	var front := Vector3.ZERO
	match far:
		"s":
			Vox.box(acc, Vector3(cx - 3, 0, z0 + d - 3.4), Vector3(6, 1.1, 1.0), 0x5a5e68)
			mark(cx - 3, z0 + d - 3.4, 6, 1.0, 1)
			keeper = Vector3(cx, 0, z0 + d - 1.6)
			front = Vector3(cx, 0, z0 + d - 4.6)
			face = Vector3(0, 0, -1)
		"n":
			Vox.box(acc, Vector3(cx - 3, 0, z0 + 2.4), Vector3(6, 1.1, 1.0), 0x5a5e68)
			mark(cx - 3, z0 + 2.4, 6, 1.0, 1)
			keeper = Vector3(cx, 0, z0 + 1.6)
			front = Vector3(cx, 0, z0 + 4.6)
			face = Vector3(0, 0, 1)
		"e":
			Vox.box(acc, Vector3(x0 + w - 3.4, 0, cz - 3), Vector3(1.0, 1.1, 6), 0x5a5e68)
			mark(x0 + w - 3.4, cz - 3, 1.0, 6, 1)
			keeper = Vector3(x0 + w - 1.6, 0, cz)
			front = Vector3(x0 + w - 4.6, 0, cz)
			face = Vector3(-1, 0, 0)
		"w":
			Vox.box(acc, Vector3(x0 + 2.4, 0, cz - 3), Vector3(1.0, 1.1, 6), 0x5a5e68)
			mark(x0 + 2.4, cz - 3, 1.0, 6, 1)
			keeper = Vector3(x0 + 1.6, 0, cz)
			front = Vector3(x0 + 4.6, 0, cz)
			face = Vector3(1, 0, 0)
	Vox.box(em, Vector3(cx - 2.0, H - 1.6, cz - 0.1), Vector3(4.0, 0.3, 0.2), c)
	var door_p := Vector3(x0 + (w / 2.0 if door_side in ["n", "s"] else (0.0 if door_side == "w" else w)), 0, z0 + (d / 2.0 if door_side in ["e", "w"] else (0.0 if door_side == "n" else d)))
	sf.doors.append({"kind": kind, "pos": front, "name": sf.shop_name(kind), "front": door_p, "keeper": keeper, "face": face})
	var to_w = func(lp:Vector3) -> Vector3: return Vector3(cx, 0, cz) + lp
	sf.shop_rooms.append({"kind": kind, "c": Vector2(cx, cz), "w": w, "d": d, "keeper": keeper, "face": face, "to_w": to_w, "h": H})
	var lab := Label3D.new()
	lab.text = sf.shop_name(kind).to_upper()
	lab.font = Game.pixel_font(true)
	lab.font_size = 96
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.pixel_size = 0.006
	lab.outline_size = 12
	lab.modulate = D.col(c)
	# corridor side of the doorway: the shop's door wall faces out toward door_side
	var outn: Vector3 = {"n": Vector3(0, 0, -1), "s": Vector3(0, 0, 1), "e": Vector3(1, 0, 0), "w": Vector3(-1, 0, 0)}[door_side]
	# the corridor's own wall is 0.5 m thick on the other side of ours
	lab.position = door_p + outn * 0.56 + Vector3(0, door_h + 0.9, 0)
	lab.rotation.y = atan2(outn.x, outn.z)
	sf.root.add_child(lab)
	if kind == "cantina":
		sf.props_i.append({"pos": Vector3(cx + 3.5, 0, cz), "id": "drink", "txt": "Order a drink (5 cr)", "shop": kind})
		sf.props_i.append({"pos": Vector3(cx - 3.5, 0, cz), "id": "jukebox", "txt": "Play the jukebox", "shop": kind})
	elif kind == "bounty":
		sf.props_i.append({"pos": Vector3(cx, 0, cz), "id": "board", "txt": "Read the bounty board", "shop": kind})

# ------------------------------------------------------------------ station
func build_station() -> void:
	# hangar in the south, promenade running north, shops on both sides
	var hx := -32.0
	var hz := 40.0
	room(hx, hz, 64, 56, 22, [["n", 32, 10, 6.0], ["s", 32, 44, 16.0]], WALL, true)
	# hangar mouth: an open bay in the south wall held by a see-through force field,
	# with a lit collar on the station's outer hull so ships fly in and out through it
	var mz := hz + 56.0
	var fld := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(44, 16, 0.1)
	fld.mesh = fb
	fld.material_override = Vox.glow_alpha(0x3a8aff, 0.07, 0.9)
	fld.position = Vector3(0, 8, mz - 0.25)
	sf.root.add_child(fld)
	mark(-22, mz - 0.5, 44, 0.5, 40)
	Vox.box(acc, Vector3(-70, -14, mz), Vector3(48, 54, 2.0), 0x3a3f48, true)
	Vox.box(acc, Vector3(22, -14, mz), Vector3(48, 54, 2.0), 0x3a3f48, true)
	Vox.box(acc, Vector3(-22, 16, mz), Vector3(44, 24, 2.0), 0x3a3f48, true)
	Vox.box(acc, Vector3(-22, -14, mz), Vector3(44, 13.8, 2.0), 0x3a3f48, true)
	for kk in 2:
		var sx2 := -1.0 if kk == 0 else 1.0
		for j in 6:
			Vox.box(em, Vector3(sx2 * 23.5 - 0.4, 1.0 + j * 2.6, mz + 1.9), Vector3(0.8, 0.8, 0.3), 0xffc23a)
	Vox.box(em, Vector3(-22, 16.4, mz + 1.9), Vector3(44, 0.4, 0.3), 0x6ff0ff)
	# the landing pad
	var pz := hz + 30.0
	Vox.box(acc, Vector3(-14, 0, pz - 14), Vector3(28, 0.5, 28), 0x50555e)
	for kk in 8:
		var a = kk * TAU / 8.0
		Vox.box(em, Vector3(cos(a) * 11.5 - 0.4, 0.5, pz + sin(a) * 11.5 - 0.4), Vector3(0.8, 0.25, 0.8), 0xffc23a)
	Vox.box(acc, Vector3(12.2, 0.5, pz - 13.2), Vector3(1.4, 1.6, 0.8), 0x2a2f38)
	Vox.box(em, Vector3(12.3, 1.5, pz - 13.3), Vector3(1.2, 0.5, 0.1), 0x6ff0ff)
	sf.pads.append({"i": 0, "pos": Vector3(0, 0.5, pz), "occ": false, "node": null, "term": Vector3(12.9, 0.5, pz - 12.0)})
	# hangar clutter
	for i in 10:
		crate(hx + 3 + r.randf() * 8, hz + 4 + i * 5.0, r.randf_range(1.2, 2.0), [0x8a6a3a, 0x5a6a7a, 0x7a3a3a][i % 3])
	# promenade
	var pw := 14.0
	var shops := ["market", "cantina", "armory", "service", "tailor", "bounty"]
	var gaps := []
	for i in 3:
		gaps.append(["w", 8.0 + i * 20.0, 3.6])
		gaps.append(["e", 8.0 + i * 20.0, 3.6])
	gaps.append(["s", pw / 2.0, 10.0, 6.0])
	room(-pw / 2.0, -22, pw, 62, H + 3, gaps, WALL, true)
	sf.dock_mouth = Vector3(0, 8, hz + 56.0)
	for i in 3:
		shop_room(shops[i * 2], -pw / 2.0 - 16, -22 + i * 20.0 + 1, 16, 14, "e")
		shop_room(shops[i * 2 + 1], pw / 2.0, -22 + i * 20.0 + 1, 16, 14, "w")
	# observation window at the north end
	Vox.box(em, Vector3(-pw / 2.0 + 1, 1.5, -22.03), Vector3(pw - 2, 6, 0.56), 0x0a1020)
	sf.props_i.append({"pos": Vector3(0, 0, -19.5), "id": "window", "txt": "Look out of the window", "shop": ""})
	node_path([Vector2(0, -18), Vector2(0, -2), Vector2(0, 14), Vector2(0, 30), Vector2(0, 44), Vector2(-20, 52), Vector2(20, 52)])
	sf.plaza = Vector2(0, 0)

# ------------------------------------------------------------------ freighter
func build_freighter() -> void:
	# airlock (where you came aboard) -> cargo hold -> corridor -> bridge
	room(-6, 30, 12, 10, H, [["n", 6, 4]], WALL)
	sf.props_i.append({"pos": Vector3(0, 0, 37), "id": "airlock", "txt": "Return to your ship", "shop": ""})
	Vox.box(em, Vector3(-2, 1, 39.4), Vector3(4, 4, 0.2), 0xffc23a)
	room(-18, -2, 36, 32, 12, [["s", 18, 4], ["n", 18, 4]], WALL2)
	# stacked cargo
	for i in 14:
		var cx = -16 + (i % 7) * 4.6
		var cz = 2 + (i / 7) * 18.0
		crate(cx, cz, 2.2, [0x8a6a3a, 0x5a6a7a, 0x7a3a3a, 0x3a6a4a][i % 4])
		if i % 3 == 0:
			Vox.box(acc, Vector3(cx + 0.2, 2.2, cz + 0.2), Vector3(1.8, 1.8, 1.8), 0x6a5a3a)
	room(-3, -22, 6, 20, H, [["s", 3, 4], ["n", 3, 4]], WALL)
	room(-10, -38, 20, 16, H, [["s", 10, 4]], WALL, true)
	# bridge consoles
	for k in 4:
		Vox.box(acc, Vector3(-8 + k * 4.4, 0, -36.5), Vector3(3.2, 1.1, 1.2), 0x2a2f38)
		Vox.box(em, Vector3(-7.8 + k * 4.4, 1.1, -36.4), Vector3(2.8, 0.1, 0.9), [0x6ff0ff, 0x7dff6a, 0xffc23a, 0xff5a5a][k])
		mark(-8 + k * 4.4, -36.5, 3.2, 1.2, 1)
	Vox.box(em, Vector3(-8, 2, -37.97), Vector3(16, 4, 0.56), 0x0a1020)
	# the onboard trader (a market keeper in the hold)
	sf.doors.append({"kind": "market", "pos": Vector3(12, 0, 14), "name": "Cargo trader", "front": Vector3(12, 0, 14), "keeper": Vector3(14, 0, 14), "face": Vector3(-1, 0, 0)})
	sf.shop_rooms.append({"kind": "market", "c": Vector2(14, 14), "w": 6, "d": 6, "keeper": Vector3(14, 0, 14), "face": Vector3(-1, 0, 0), "to_w": func(lp:Vector3) -> Vector3: return Vector3(14, 0, 14) + lp, "h": 12})
	node_path([Vector2(0, 34), Vector2(0, 26), Vector2(0, 14), Vector2(-10, 10), Vector2(0, 0), Vector2(0, -12), Vector2(0, -28)])
	sf.plaza = Vector2(0, 14)
	sf.start_p = Vector3(0, 0, 36)

# ------------------------------------------------------------------ your own big ship
func build_deck() -> void:
	# a corvette is cramped: low ceilings, narrow corridor, small rooms
	var dh := 3.4
	door_h = 2.6
	# bridge
	room(-4.5, -21, 9, 7, dh, [["s", 4.5, 2.6]], WALL, true)
	Vox.box(acc, Vector3(-0.6, 0, -19.0), Vector3(1.2, 0.6, 1.2), 0x3a2a22)
	Vox.box(acc, Vector3(-0.6, 0.6, -18.0), Vector3(1.2, 1.1, 0.25), 0x3a2a22)
	Vox.box(acc, Vector3(-3.5, 0, -20.4), Vector3(7, 1.0, 0.9), 0x2a2f38)
	Vox.box(em, Vector3(-3.3, 1.0, -20.3), Vector3(6.6, 0.08, 0.7), 0x6ff0ff)
	mark(-3.5, -20.4, 7, 0.9, 1)
	sf.props_i.append({"pos": Vector3(0, 0, -17.2), "id": "helm", "txt": "Take the helm", "shop": ""})
	# corridor with side doors
	room(-2, -14, 4, 12, dh, [["n", 2, 2.6], ["s", 2, 2.6], ["e", 5, 2.6], ["w", 5, 2.6]], WALL)
	# bunks
	room(-8, -12, 6, 5, dh, [["e", 3, 2.6]], WALL2)
	for k in 2:
		Vox.box(acc, Vector3(-7.6, 0, -11.7 + k * 2.6), Vector3(2.6, 0.6, 1.4), 0x5a3a4a)
		Vox.box(acc, Vector3(-7.6, 0.6, -11.7 + k * 2.6), Vector3(0.7, 0.25, 1.4), 0xe8e8e8)
		mark(-7.6, -11.7 + k * 2.6, 2.6, 1.4, 1)
	sf.props_i.append({"pos": Vector3(-3.8, 0, -9.5), "id": "rest", "txt": "Rest in your bunk", "shop": ""})
	# galley
	room(2, -12, 6, 5, dh, [["w", 3, 2.6]], WALL2)
	Vox.box(acc, Vector3(5.2, 0, -11.7), Vector3(2.4, 1.0, 0.9), 0x5a5e68)
	Vox.box(em, Vector3(6.0, 1.0, -11.6), Vector3(0.5, 0.4, 0.5), 0xff9a5a)
	mark(5.2, -11.7, 2.4, 0.9, 1)
	sf.props_i.append({"pos": Vector3(5.6, 0, -10.0), "id": "drink", "txt": "Brew some caf (free)", "shop": ""})
	# cargo bay showing what you're carrying
	room(-5, -2, 10, 8, 4.6, [["n", 5, 2.6]], WALL2)
	var i := 0
	for g in Game.s.cargo:
		for k in mini(4, int(Game.s.cargo[g])):
			if i >= 12:
				break
			crate(-4.4 + (i % 6) * 1.5, -1.2 + (i / 6) * 1.6, 1.1, [0x8a6a3a, 0x5a6a7a, 0x7a3a3a, 0x3a6a4a][i % 4])
			i += 1
	node_path([Vector2(0, -16), Vector2(0, -8), Vector2(0, 1)])
	sf.plaza = Vector2(0, -8)
	sf.start_p = Vector3(0, 0, -16.2)

func stars_outside() -> void:
	var tf := []
	for i in 400:
		var d := Vector3(r.randf_range(-1, 1), r.randf_range(-0.6, 1), r.randf_range(-1, 1)).normalized()
		tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * r.randf_range(1.5, 4.0)), d * r.randf_range(500, 900)))
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	mm.instance_count = tf.size()
	for k in tf.size():
		mm.set_instance_transform(k, tf[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = Vox.glow(0xffffff, 1.5)
	sf.root.add_child(mmi)
