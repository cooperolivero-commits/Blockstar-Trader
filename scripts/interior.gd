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
	# Vault spring lines stay above the door frames and the hangar mouth.
	var reach := minf(w * 0.34, h * 0.66)
	var rise := minf(h * 0.38, h - (16.4 if w > 50 else 2.52))
	for side in [-1, 1]:
		var edge: float = x0 + (0.49 if side < 0 else w - 0.49)
		for i in 5:
			var drop := rise * pow(1.0 - i * 0.18, 2)
			var x: float = edge - side * reach * (i + 0.5) / 5
			var step_w := reach / 5
			Vox.box(acc, Vector3(x - step_w / 2, h - drop, z0 + 0.51), Vector3(step_w, drop, d - 1.02), 0x233046 if i % 2 == 0 else WALL2, true)
			if i == 2:
				Vox.box(acc, Vector3(x - 0.045, h - drop - 0.045, z0 + 0.54), Vector3(0.09, 0.05, d - 1.08), 0x9a6944, true)
			var bay_z := z0 + 1.3
			while bay_z < z0 + d - 1:
				Vox.box(acc, Vector3(x - step_w / 2, h - drop - 0.11, bay_z), Vector3(step_w, 0.12, 0.29), 0x637489, true)
				bay_z += 3 if h < 4 else 6
	# Ribbed light housings, brass service lines and inset floor plates.
	var lz := z0 + 2.0
	var pitch := 3.5 if h < 5 else 6.0
	while lz < z0+d-0.9:
		var cx := x0+w/2.0
		var half := minf(w*0.18,1.4)
		Vox.box(acc,Vector3(cx-half-0.11,h-0.19,lz),Vector3(half*2+0.22,0.2,0.77),0x1a2532,true)
		for i in 5:
			Vox.box(em,Vector3(cx-half+i*half*0.4,h-0.215,lz+0.11),Vector3(half*0.36,0.04,0.51),0xc1b69b,true)
		for side in [-1,1]:
			var x: float = cx + side * minf(w*0.23,2.5)
			Vox.box(acc,Vector3(x-0.11,h-0.36,lz),Vector3(0.22,0.36,0.72),0x876448,true)
			if w<12:
				for slat in 4:
					Vox.box(acc,Vector3(cx-0.47,0.023,lz+slat*0.13),Vector3(0.94,0.01,0.075),0x121c27)
		lz += pitch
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
			Vox.box(acc, Vector3(x0 + s0, 0.9, z0 - 0.02), Vector3(ln, 0.08, 0.54), 0x202733)
			mark(x0 + s0, z0, ln, 0.5, h)
			if windows and ln > 4.0 and h > 4.5:
				Vox.box(em, Vector3(x0 + s0 + 1.0, 2.4, z0 - 0.03), Vector3(ln - 2.0, 1.6, 0.56), 0x0a1020)
		else:
			Vox.box(acc, Vector3(x0, 0, z0 + s0), Vector3(0.5, h, ln), wc)
			Vox.box(acc, Vector3(x0 - 0.02, 0.9, z0 + s0), Vector3(0.54, 0.08, ln), 0x202733)
			mark(x0, z0 + s0, 0.5, ln, h)
			if windows and ln > 4.0 and h > 4.5:
				Vox.box(em, Vector3(x0 - 0.03, 2.4, z0 + s0 + 1.0), Vector3(0.56, 1.6, ln - 2.0), 0x0a1020)
	# One face per jamb. Keep end caps inside their own wall section so
	# back-to-back room frames never draw coincident faces across the opening.
	for g in gaps:
		var width: float = g[1]
		var top := minf(g[2], h)
		var along := Vector3.RIGHT if horiz else Vector3.BACK
		var across := Vector3.BACK if horiz else Vector3.RIGHT
		var center: Vector3 = Vector3(x0, 0, z0) + along * g[0]
		var steel := 0x273749
		if top < h:
			Vox.box(acc, center - along * (width / 2) + Vector3.UP * top,
				along * width + across * 0.5 + Vector3.UP * (h - top), wc, true)
		for side in [-1, 1]:
			var edge: Vector3 = center + along * (side * (width / 2 + 0.11))
			if width < 5:
				for j in 3:
					var span := (j + 1) * width * 0.054
					var dy := minf(0.22, (top - 2.26) / 3)
					if dy > 0:
						Vox.box(acc, edge - along * (0.13 + (span if side > 0 else 0.0)) - across * 0.05 + Vector3.UP * (top - (3 - j) * dy), along * (0.26 + span) + across * 0.6 + Vector3.UP * dy, steel, true)
			Vox.box(acc, edge - along * 0.14 - across * 0.055, along * 0.28 + across * 0.61 + Vector3.UP * top, steel)
			for i in 3:
				Vox.box(acc, edge - along * 0.048 - across * 0.068 + Vector3.UP * (0.3 + i * 0.31),
					along * 0.096 + across * 0.636 + Vector3.UP * 0.19, 0xffb652)
		Vox.box(acc, center - along * (width / 2 + 0.25) - across * 0.06 + Vector3.UP * top,
			along * (width + 0.5) + across * 0.62 + Vector3.UP * 0.22, steel, true)
		Vox.box(acc, center - along * (width / 2 - 0.1) + across * 0.08 + Vector3.UP * (top - 0.045),
			along * (width - 0.2) + across * 0.34 + Vector3.UP * 0.05, TRIM, true)

# Pixel displays live in the room mesh. X and Y specify the lower left corner.
func screen(x:float, y:float, z:float, w:float, h:float, c:int) -> void:
	Vox.box(acc, Vector3(x, y, z), Vector3(w, h, 0.13), 0x141e2d, true)
	Vox.box(em, Vector3(x + w * 0.06, y + h * 0.8, z + 0.132), Vector3(w * 0.78, h * 0.065, 0.012), c)
	var cursor := MeshInstance3D.new()
	var line := BoxMesh.new()
	line.size = Vector3(w * 0.025, h * 0.58, 0.01)
	cursor.mesh = line
	cursor.position = Vector3(x + 0.06 * w, y + 0.40 * h, z + 0.154)
	cursor.material_override = Vox.glow(0xfff5bc, 1.5)
	cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sf.root.add_child(cursor)
	var scan := cursor.create_tween().set_loops()
	scan.tween_property(cursor, "position:x", x + 0.94 * w, 2.4)
	scan.tween_property(cursor, "position:x", x + 0.06 * w, 1.3)
	for i in 10:
		var bar := h * (0.12 + 0.48 * absf(sin(i * 0.72 + x)))
		Vox.box(em, Vector3(x + w * (0.07 + i * 0.087), y + h * 0.1, z + 0.132),
			Vector3(w * 0.06, bar, 0.014), c if i < 7 else 0xffab56)

func placard(txt:String, p:Vector3, color:int, scale_m:float, yaw:float = 0.0) -> void:
	var lab := Label3D.new()
	lab.font = Game.pixel_font(true)
	lab.font_size = 72
	lab.pixel_size = scale_m / 72.0
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.text = txt
	lab.outline_size = 6
	lab.modulate = D.col(color)
	lab.position = p
	lab.rotation.y = yaw
	sf.root.add_child(lab)

func downlight(p:Vector3, c:int, radius:float) -> void:
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = D.col(c)
	light.omni_range = radius
	light.light_energy = 1.7
	light.distance_fade_enabled = true
	light.distance_fade_begin = 22
	sf.root.add_child(light)

func viewport_mural(p:Vector3, w:float, h:float) -> void:
	var gen := D.rng(int(se.seed) + 1001)
	Vox.box(acc, p - Vector3(0.1, 0.1, 0.12), Vector3(w + 0.2, h + 0.2, 0.13), 0x192031, true)
	Vox.box(em, p, Vector3(w, h, 0.025), 0x050a1c)
	for i in 95:
		var sz := gen.randf_range(0.006, 0.022) * h
		var pos := p + Vector3(gen.randf() * (w - sz), gen.randf() * (h - sz), 0.03)
		Vox.box(em, pos, Vector3(sz, sz, 0.01), [0x608bc2, 0xffd7aa, 0xc0ddff][i % 3])
	# Curved horizon with discrete atmospheric bands.
	for i in 78:
		var x := float(i) / 78
		var ht := h * (0.53 - pow(x - 0.72, 2) * 1.7)
		if ht < 0.01:
			continue
		var q := p + Vector3(x * w, 0, 0.05)
		Vox.box(em, q, Vector3(w / 78, ht, 0.02), 0x1a4274)
		Vox.box(em, q + Vector3.UP * ht, Vector3(w / 78, h * 0.035, 0.02), 0x70d7ff)
		if i % 9 < 6:
			Vox.box(em, q + Vector3(0, ht * 0.67, 0.025), Vector3(w / 78, ht * 0.15, 0.01), 0x386aa2)
	for x in [0.18, 0.82]:
		Vox.box(acc, p + Vector3(w * x, 0, 0.09), Vector3(w * 0.018, h, 0.08), 0x253042, true)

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
	for q in [0.09,0.84]:
		Vox.box(acc,Vector3(x+s*q,0,z-0.025),Vector3(s*0.07,s+0.035,s+0.05),0x26313f)
		Vox.box(acc,Vector3(x-0.025,0,z+s*q),Vector3(s+0.05,s+0.04,s*0.07),0x303643)
	Vox.box(acc,Vector3(x+s*0.27,s*0.61,z-0.03),Vector3(s*0.31,s*0.14,0.04),0xddc99b)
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
	# Rotate into the same shop frame used by street storefronts.
	var fit := CityGen.new()
	fit.sf = sf
	fit.acc = acc
	fit.em = em
	var basis := Basis(Vector3.UP, atan2(-face.x, -face.z))
	var xf := Transform3D(basis, Vector3(cx, 0, cz))
	acc.xf = xf
	em.xf = xf
	acc.use_xf = true
	em.use_xf = true
	var across := d if door_side in ["e", "w"] else w
	var depth := w if door_side in ["e", "w"] else d
	fit.shop_fitout(kind, across, depth, H, depth / 2 - 3.4)
	fit.end_local()
	var door_p := Vector3(x0 + (w / 2.0 if door_side in ["n", "s"] else (0.0 if door_side == "w" else w)), 0, z0 + (d / 2.0 if door_side in ["e", "w"] else (0.0 if door_side == "n" else d)))
	sf.doors.append({"kind": kind, "pos": front, "name": sf.shop_name(kind), "front": door_p, "keeper": keeper, "face": face})
	var to_w = func(lp:Vector3) -> Vector3: return xf * lp
	sf.shop_rooms.append({"kind": kind, "c": Vector2(cx, cz), "w": across, "d": depth, "keeper": keeper, "face": face, "to_w": to_w, "h": H})
	var lab := Label3D.new()
	lab.text = sf.shop_name(kind).to_upper()
	lab.font = Game.pixel_font(true)
	lab.font_size = 96
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.pixel_size = minf(0.0053, 5.25 / maxf(1, lab.font.get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 96).x + 24))
	lab.outline_size = 0
	lab.modulate = D.col(0x272733)
	# corridor side of the doorway: the shop's door wall faces out toward door_side
	var outn: Vector3 = {"n": Vector3(0, 0, -1), "s": Vector3(0, 0, 1), "e": Vector3(1, 0, 0), "w": Vector3(-1, 0, 0)}[door_side]
	# the corridor's own wall is 0.5 m thick on the other side of ours
	lab.position = door_p + outn * 0.756 + Vector3(0, 4.54, 0)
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
	# The exterior collar stays on the orbital model throughout approach.
	# Port and starboard gantries clear the approach and pad.
	for side in [-1,1]:
		var rim: float = side*29.2
		Vox.box(acc,Vector3(rim-2.1,6.4,41),Vector3(4.2,0.62,53),0x222c39,true)
		for rail_y in [7.37,8.13]:
			Vox.box(acc,Vector3(rim-side*1.87-0.08,rail_y,41),Vector3(0.16,0.16,53),0xc88037)
		for i in 25:
			Vox.box(acc,Vector3(rim-side*1.87-0.08,7,41+i*2.18),Vector3(0.16,1.15,0.15),0x92613c)
		for bay in 6:
			var z := 42.0 + bay*8.62
			Vox.box(acc,Vector3(rim-1,0,z),Vector3(2,21.5,1.15),0x263141)
			mark(rim-1,z,2,1.15,21.5)
			for j in 5:
				Vox.box(acc,Vector3(rim-1.13,1.6+j*1.02,z-0.08),Vector3(2.26,0.56,1.31),0xb67734 if j%2 else 0x151f2e)
				var x: float = rim-side*(2.5+j*1.65)
				Vox.box(acc,Vector3(x-0.86,12+j*1.32,z),Vector3(1.72,2.4,1.03),0x344558,true)
			Vox.box(acc,Vector3(rim-0.52,9.3,z+1.4),Vector3(1.04,4.21,6.6),0x172432)
			for j in 6:
				Vox.box(em,Vector3(rim-0.57,10.2,z+1.85+j*1.0),Vector3(1.14,1.72,0.69),0x614a32 if bay%2 else 0x263846)
			Vox.box(acc,Vector3(-20,20.1,z),Vector3(40,1.09,1.05),0x2c3944,true)
			for j in 4:
				Vox.box(acc,Vector3(side*(3+j*4.8)-1.53,19.74,z),Vector3(3.06,0.38,1.3),0xa76b30,true)
				Vox.box(em,Vector3(side*(3+j*4.8)-1.21,19.66,z+0.07),Vector3(2.42,0.1,1.12),0xbba47b,true)
	var pz := hz + 30.0
	Vox.box(acc, Vector3(-14, 0, pz - 14), Vector3(28, 0.5, 28), 0x50555e)
	for kk in 8:
		var a = kk * TAU / 8.0
		Vox.box(acc,Vector3(cos(a)*11.5-0.59,0.5,pz+sin(a)*11.5-0.59),Vector3(1.18,0.11,1.18),0x1e2935)
		Vox.box(em,Vector3(cos(a)*11.5-0.26,0.61,pz+sin(a)*11.5-0.26),Vector3(0.52,0.09,0.52),0xd89d50)
	for j in 100:
		var angle := j*TAU/100
		Vox.box(acc,Vector3(cos(angle)*12.4-0.34,0.5,pz+sin(angle)*12.4-0.34),Vector3(0.68,0.022,0.68),0xbb8d44 if j%5 else 0x323845)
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
	# Scalloped observation bays between the shop entrances.
	for side in [-1, 1]:
		for z in [-4, 16, 34]:
			for i in 9:
				var ht := 2.7 - maxf(0, absf(i - 4) - 2) * 0.64
				var x: float = side * 6.39
				var at_z: float = z + (i - 4.5) * 0.72
				Vox.box(acc, Vector3(x - 0.09, 2.84 - ht / 2, at_z), Vector3(0.18, ht, 0.72), 0x172235)
				Vox.box(em, Vector3(x - 0.11, 3.05 - ht / 2, at_z + 0.04), Vector3(0.22, ht - 0.42, 0.64), 0x123659)
				Vox.box(acc, Vector3(x - 0.12, 2.79 - ht / 2, at_z), Vector3(0.24, 0.08, 0.72), 0x202733)
				for j in 3:
					var y := 2.84 + sin(i * 53.6 + j * 21.8) * ht * 0.29
					Vox.box(em, Vector3(x - 0.13, y, at_z + j * 0.19 + 0.1), Vector3(0.26, 0.035, 0.035), 0xffeabd)
	# Riveted bulkheads, split shutters and enamel plates on the promenade., each with a matching illuminated threshold.
	for i in 3:
		var z := -14.0 + 20 * i
		for j in 2:
			var side := -1.0 if j == 0 else 1.0
			var col: int = [0xaa5435,0x647c71,0x8c4733,0xc18a43,0x397477,0x7c5143][i*2+j]
			var x := side * 6.4
			Vox.box(acc,Vector3(x-0.09,3.92,z-3.05),Vector3(0.18,1.25,6.1),0x1c2831,true)
			Vox.box(acc,Vector3(x-side*0.105-0.028,4.08,z-2.84),Vector3(0.056,0.94,5.68),0xdbc59d,true)
			for edge in [-1,1]:
				var zz: float = z+edge*2.23
				Vox.box(acc,Vector3(x-0.18,0,zz-0.39),Vector3(0.36,4.1,0.78),0x25313b)
				for j2 in 9:
					Vox.box(acc,Vector3(x-side*0.16-0.09,0.15+j2*0.41,zz-0.29),Vector3(0.18,0.35,0.58),col if j2 in [1,2,6] else 0x687575)
				for k in [0.15,3.47]:
					Vox.box(acc,Vector3(x-0.29,k,zz-0.42),Vector3(0.58,0.26,0.84),0x171f2b)
				Vox.box(em,Vector3(x-side*0.26-0.04,2.67,zz-0.16),Vector3(0.08,0.16,0.32),0xf1b46d)
			for k in 9:
				Vox.box(acc,Vector3(x-0.32,0.026,z-1.72+0.39*k),Vector3(0.64,0.018,0.32),0xcd9049 if k%2==0 else 0x172333)
		downlight(Vector3(0, 5.4, z), 0xb5daff, 10)
	for z in [-19, -8, -1, 12, 19, 32, 37]:
		for side in [-1, 1]:
			for k in 8:
				var x: float = side * (6.02 - k * 0.8)
				var base := 3.76 + 4.88 * sqrt(1.0 - pow(1.0 - k / 7.0, 2))
				Vox.box(acc, Vector3(x - 0.41, base, z), Vector3(0.82, 10 - base, 0.76), 0x1a2436, true)
				Vox.box(acc, Vector3(x - 0.4, base - 0.065, z + 0.18), Vector3(0.8, 0.08, 0.4), 0x866246 if k%2==0 else 0x526171, true)
			Vox.box(acc, Vector3(side * 6.33 - 0.18, 0, z), Vector3(0.36, 4.5, 0.78), 0x20314a)
			Vox.box(acc, Vector3(side * 6.13 - 0.04, 0.34, z + 0.25), Vector3(0.08, 3.39, 0.29), 0xffb652)
	for side in [-1, 1]:
		for j in 14:
			Vox.box(acc, Vector3(side * 1.65 - 0.11, 0.023, -18 + j * 4.0), Vector3(0.22, 0.02, 3.68), 0xb7c7da)
	placard("PROMENADE", Vector3(0, 6.95, 40.66), TRIM, 0.84)
	placard("HANGAR", Vector3(0, 6.95, 39.36), 0xffbb54, 0.88, PI)
	viewport_mural(Vector3(-5.85, 1.45, -21.31), 11.7, 5.8)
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
	for side in [-1, 1]:
		for j in 10:
			Vox.box(em, Vector3(side * 1.51, 0.03, -1 + 3 * j), Vector3(0.1, 0.02, 1.6), 0xffb957)
	Vox.box(acc, Vector3(13, 0, 11.65), Vector3(0.72, 1.05, 4.7), 0x223345)
	Vox.box(em, Vector3(12.94, 0.73, 11.7), Vector3(0.08, 0.08, 4.6), TRIM)
	mark(13, 11.65, 0.72, 4.7, 1)
	placard("CARGO EXCHANGE", Vector3(15.1, 3.6, 14), 0xffc777, 0.56, -PI / 2)
	# stacked cargo
	for i in 16:
		var cx: float = [-16.2, -12.0, -7.9, -4.8, 2.6, 5.7, 9.8, 14.0][i % 8]
		var cz = 2 + (i / 8) * 18.0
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
	viewport_mural(Vector3(-8, 2, -37.31), 16, 4)
	downlight(Vector3(0, 5, -32), 0x90ccff, 11)
	placard("FREIGHT    02", Vector3(0, 5.3, -1.3), 0xffbf60, 0.88)
	for i in 4:
		Vox.box(acc, Vector3(-17.5, 10.9, 2 + i * 8), Vector3(35, 1.1, 0.9), 0x433943, true)
		Vox.box(em, Vector3(-5, 10.84, 2.1 + i * 8), Vector3(10, 0.08, 0.25), 0xffba65)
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
	var trim := 0xffb957 if Game.s.ship == "ark" else 0x60deff
	viewport_mural(Vector3(-3.8, 1.16, -20.38), 7.6, 1.89)
	downlight(Vector3(0, 2.8, -17.6), 0xa6dfff, 6)
	Vox.box(acc, Vector3(-3.85, 0, -20.38), Vector3(7.7, 0.86, 1.12), 0x242e43)
	mark(-3.85, -20.38, 7.7, 1.12, 1)
	for side in [-1, 1]:
		for i in 5:
			var xw: float = side * (3.65 - i * 0.24)
			var depth := 0.16 + (4 - i) * 0.13
			for bottom in [false, true]:
				var base := 1.03 if bottom else 3.12 - depth
				Vox.box(acc, Vector3(xw - 0.125, base, -20.24), Vector3(0.25, depth, 0.34), 0x172030, true)
			Vox.box(acc, Vector3(xw - 0.125, 0.85, -19.82), Vector3(0.25, 0.22, 0.65 + 0.12 * (4 - i)), WALL2)
			Vox.box(em, Vector3(xw - 0.09, 1.07, -19.38 + 0.12 * (4 - i)), Vector3(0.18, 0.02, 0.17), trim)
		var x: float = 2.67 * side
		for j in 4:
			var half := 0.94 - j * 0.1
			Vox.box(acc, Vector3(x - half, 0, -19.26 + j * 0.315), Vector3(half * 2, 0.86, 0.315), 0x263143)
			Vox.box(acc, Vector3(x - half, 0.69, -19.25 + j * 0.315), Vector3(half * 2, 0.035, 0.32), 0x986947)
		mark(x - 0.94, -19.26, 1.88, 1.26, 1)
		screen(x - 0.86, 0.86, -19.17, 1.72, 0.92, trim)
		for j in 7:
			Vox.box(em, Vector3(x - 0.8 + j * 0.23, 0.86, -18.52), Vector3(0.16, 0.064, 0.19), 0xff844e if j % 3 == 0 else trim)
		for j in 3:
			Vox.box(acc, Vector3(side * 3.88 - 0.1, 0, -19.8 + j * 2), Vector3(0.2, dh, 0.35), 0x233142)
		Vox.box(acc, Vector3(side * 3.7 - 0.05, 3.2, -20), Vector3(0.1, 0.1, 5), 0x986947)
	# Inlaid guidance stripes bend around the helm.
	for side in [-1, 1]:
		for i in 9:
			var x: float = side * (1.24 + 0.17 * mini(4, i))
			Vox.box(acc, Vector3(x - 0.36, 0.025, -18.02 + i * 0.38), Vector3(0.72, 0.022, 0.38), 0x182235)
			Vox.box(acc, Vector3(x - 0.05, 0.05, -17.98 + i * 0.38), Vector3(0.1, 0.012, 0.26), 0xc6a169 if i % 3 else 0xffb652)
	# Pilot chair, headrest, padded armrests and illuminated base.
	Vox.box(acc, Vector3(-0.3, 0, -18.9), Vector3(0.6, 0.4, 0.6), 0x121b2a)
	Vox.box(acc, Vector3(-0.54, 0.4, -19.15), Vector3(1.08, 0.2, 1.12), 0x99543e)
	Vox.box(acc, Vector3(-0.54, 0.6, -18.21), Vector3(1.08, 0.78, 0.22), 0x414b5b)
	Vox.box(acc, Vector3(-0.32, 1.38, -18.23), Vector3(0.64, 0.23, 0.26), 0xc0764d)
	Vox.box(acc, Vector3(-0.36, 1.09, -17.98), Vector3(0.72, 0.07, 0.04), 0x986947)
	for x in [-0.69, 0.54]:
		Vox.box(acc, Vector3(x, 0.42, -18.98), Vector3(0.15, 0.42, 0.94), 0x28354a)
	mark(-0.65, -19.1, 1.3, 1.05, 1)
	sf.props_i.append({"pos": Vector3(0, 0, -17.2), "id": "helm", "txt": "Take the helm", "shop": ""})
	# corridor with side doors
	room(-2, -14, 4, 12, dh, [["n", 2, 2.6], ["s", 2, 2.6], ["e", 5, 2.6], ["w", 5, 2.6]], WALL)
	placard("BRIDGE", Vector3(0, 2.94, -13.39), trim, 0.34)
	placard("CARGO", Vector3(0, 2.94, -2.62), 0xffb555, 0.34, PI)
	for side in [-1, 1]:
		for i in 12:
			var z := -13.66 + i * 0.96
			Vox.box(acc, Vector3(side * 0.91 - 0.13, 0.025, z), Vector3(0.26, 0.02, 0.84), 0x4e6373)
			Vox.box(acc, Vector3(side * 0.91 - 0.05, 0.048, z), Vector3(0.1, 0.01, 0.39), 0x95a0a8 if i < 6 else 0xffb957)
		# Recessed maintenance cabinets, pipes and pressure gauges.
		for j in 4:
			var bay_z: float = [-12.36,-10.91,-6.46,-4.11][j]
			var x: float = side*1.47
			Vox.box(acc,Vector3(x-0.087,0.23,bay_z-0.54),Vector3(0.174,2.2,1.08),0x212d3b)
			for y in [0.39,1.36]:
				Vox.box(acc,Vector3(x-side*0.084-0.042,y,bay_z-0.467),Vector3(0.084,0.82,0.934),0x856146 if j==1 else 0x596575)
				for k in 4:
					Vox.box(acc,Vector3(x-side*0.136-0.018,y+0.11+k*0.089,bay_z-0.33),Vector3(0.036,0.043,0.66),0x131e2b)
				Vox.box(acc,Vector3(x-side*0.151-0.022,y+0.61,bay_z-0.17),Vector3(0.044,0.075,0.34),0xe0bf87)
			Vox.box(em,Vector3(x-side*0.15-0.025,1.97,bay_z+0.24),Vector3(0.05,0.08,0.08),0x5fba84)
		for j in 2:
			Vox.box(acc,Vector3(side*(1.03+j*0.17)-0.07,2.65,-13.6),Vector3(0.14,0.14,11.2),0xb97545 if j==0 else 0x263346,true)
		for z in [-12.9, -11.1, -6.8, -4.4, -2.9]:
			Vox.box(acc, Vector3(side * 1.38 - 0.1, 0, z), Vector3(0.2, 3.4, 0.2), 0x1a2637)
			Vox.box(acc, Vector3(side * 1.27 - 0.025, 1.35, z), Vector3(0.05, 0.78, 0.2), 0x986947)
			Vox.box(acc, Vector3(-1.4, 3.1, z), Vector3(2.8, 0.3, 0.2), 0x253044, true)
	placard("CREW", Vector3(-1.39, 2.96, -9), 0xffce98, 0.32, PI / 2)
	placard("GALLEY", Vector3(1.39, 2.96, -9), 0x90ffd0, 0.32, -PI / 2)
	downlight(Vector3(0, 2.6, -9), 0xffd8bb, 6.5)
	# bunks
	room(-8, -12, 6, 5, dh, [["e", 3, 2.6]], WALL2)
	for k in 2:
		var z := -11.38 + k * 2.28
		Vox.box(acc, Vector3(-7.42, 0, z), Vector3(2.4, 0.48, 1.42), 0x283143)
		Vox.box(acc, Vector3(-7.42, 0.48, z), Vector3(2.4, 0.18, 1.42), 0xe7dac4)
		Vox.box(acc, Vector3(-7.36, 0.66, z + 0.11), Vector3(0.54, 0.16, 1.19), 0xfff2dc)
		Vox.box(acc, Vector3(-6.68, 0.66, z), Vector3(1.68, 0.13, 1.42), 0x397889 if k else 0x9b5349)
		Vox.box(em, Vector3(-7.42, 1.45, z), Vector3(0.09, 0.08, 1.42), 0xffc086)
		mark(-7.42, z, 2.4, 1.42, 1)
	screen(-4.82, 1.2, -11.4, 1.98, 1.15, 0xffc086)
	downlight(Vector3(-5.2, 2.4, -9.4), 0xffb576, 5.2)
	sf.props_i.append({"pos": Vector3(-3.8, 0, -9.5), "id": "rest", "txt": "Rest in your bunk", "shop": ""})
	# galley
	room(2, -12, 6, 5, dh, [["w", 3, 2.6]], WALL2)
	Vox.box(acc, Vector3(2.66, 0, -11.44), Vector3(4.72, 0.94, 1), 0x304459)
	Vox.box(acc, Vector3(2.61, 0.94, -11.44), Vector3(4.82, 0.13, 1.06), 0xd7b685)
	mark(2.66, -11.44, 4.72, 1, 1)
	for i in 5:
		var x := 2.72 + i * 0.94
		Vox.box(acc, Vector3(x, 2.18, -11.4), Vector3(0.88, 0.94, 0.62), 0x556679)
		Vox.box(em, Vector3(x, 2.12, -10.92), Vector3(0.86, 0.05, 0.12), 0xffdb8e)
		Vox.box(acc, Vector3(x, 1.07, -11.19), Vector3(0.4, 0.38 + i * 0.09, 0.44), [0xd8a34a, 0xab7450, 0x53b490, 0x324566, 0x8498b4][i])
	screen(5.43, 1.2, -10.78, 0.84, 0.58, 0xaaffbc)
	downlight(Vector3(5, 2.74, -9), 0xffdfab, 5.5)
	sf.props_i.append({"pos": Vector3(5.6, 0, -9.5), "id": "caf", "txt": "Brew some caf (free)", "shop": ""})
	room(-5, -2, 10, 8, 4.6, [["n", 5, 2.6]], WALL2)
	# Cargo is confined to the marked racks. Keep the centre clear even at capacity.
	# Sealed loading hatch, winch guides and manifest board.
	Vox.box(acc,Vector3(-2,0,5.38),Vector3(4,3.68,0.14),0x1e2836)
	for side in [-1,1]:
		Vox.box(acc,Vector3(side*0.85-0.8,0,5.30),Vector3(1.6,2.74,0.12),0x566373)
		for k in 6:
			Vox.box(acc,Vector3(side*0.85-0.71,0.25+k*0.38,5.22),Vector3(1.42,0.19,0.11),0x39434d)
		for k in 7:
			Vox.box(acc,Vector3(side*1.88-0.1,0.12+k*0.39,5.17),Vector3(0.2,0.33,0.25),0xbe8037 if k%2 else 0x152333)
		Vox.box(acc,Vector3(side*1.1-0.17,3.7,-1.4),Vector3(0.34,0.29,6.61),0x8c5a30,true)
	var occupied := 0
	for side in [-1, 1]:
		var x: float = 3.41 * side
		mark(x - 0.9, -1.2, 1.8, 6.4, 3.5)
		for y in [0.0, 1.6, 3.2]:
			Vox.box(acc, Vector3(x - 0.9, y, -1.2), Vector3(1.8, 0.14, 6.4), 0x1d283b)
			Vox.box(acc, Vector3(x - side * 0.92 - 0.03, y + 0.05, -1.2), Vector3(0.06, 0.06, 6.4), 0xffad49)
		for i in 5:
			Vox.box(acc, Vector3(x - 0.9, 0, -1.2 + i * 1.56), Vector3(1.8, 3.3, 0.1), 0x49576c)
		for i in 4:
			Vox.box(acc, Vector3(side * 1.91 - 0.09, 0.03, -1.3 + i * 1.61), Vector3(0.18, 0.03, 1.4), 0xffbc53)
	for good in D.GOODS:
		for k in mini(4, int(Game.s.cargo.get(good.id, 0))):
			var n := occupied
			if n >= 16:
				break
			var pos := Vector3((3.41 if n % 2 == 0 else -3.41) - 0.69, 0.14 + (n / 8) * 1.6, -1 + (n / 2 % 4) * 1.56)
			Vox.box(acc, pos, Vector3(1.38, 1.29, 1.26), good.c)
			for q in [0.12,1.16]:
				Vox.box(acc,pos+Vector3(q,0,-0.025),Vector3(0.09,1.33,1.31),0x2b3a49)
			Vox.box(acc, pos + Vector3(-0.02, 0.49, -0.02), Vector3(1.42, 0.22, 1.3), 0x263248)
			occupied += 1
	downlight(Vector3(0, 3.7, 2.5), 0xc3dcff, 8)
	placard("CARGO   %d / %d" % [Game.cargo_used(), Game.stats().cargo], Vector3(0, 3.14, 5.31), trim, 0.33, PI)
	sf.props_i.append({"pos": Vector3(0, 0, 4), "id": "manifest", "txt": "Check cargo manifest", "shop": ""})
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
