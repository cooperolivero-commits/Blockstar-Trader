class_name InteriorGen
extends RefCounted
const ShopStyleI = preload("res://scripts/shopstyle.gd")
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
		"sanctuary":
			build_sanctuary()
			return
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
		# Low service vents on solid wall intervals only, away from doorways.
		var axis := Vector3.RIGHT if horiz else Vector3.BACK
		var depth := Vector3.BACK if horiz else Vector3.RIGHT
		for n in int(ln/4.4):
			var vent := Vector3(x0,0.18,z0)+axis*(s0+2.2+4.4*n-0.52)
			Vox.box(acc,vent-depth*0.038,axis*1.04+Vector3.UP*0.49+depth*0.576,0x232e37)
			for rib in 4:
				Vox.box(acc,vent+axis*0.064+Vector3.UP*(0.064+0.099*rib)-depth*0.051,axis*0.918+Vector3.UP*0.043+depth*0.602,0x596978)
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
	# Stepped bezels, screw heads and a status rail around every terminal.
	for side in [0,1]:
		Vox.box(acc,Vector3(x-0.032,y+h*side-0.032,z+0.072),Vector3(w+0.064,0.064,0.092),0x687583)
		Vox.box(acc,Vector3(x+w*side-0.032,y,z+0.07),Vector3(0.064,h,0.09),0x38485a)
		for bottom in [0,1]:
			Vox.box(acc,Vector3(x+w*side-0.017,y+h*bottom-0.017,z+0.164),Vector3(0.034,0.034,0.018),0xdac59c)
	for led in 3:
		Vox.box(acc,Vector3(x+w*(0.76+0.066*led),y+h*0.91,z+0.132),Vector3(w*0.042,h*0.036,0.012),[0xac6046,0xe2af55,0x78c8a4][led])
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
				sf.ceil_h[gx + gz * sf.gw] = clampi(int(h), 1, 255)

func crate(x:float, z:float, s:float, c:int) -> void:
	Vox.box(acc, Vector3(x, 0, z), Vector3(s, s, s), c)
	Vox.box(acc, Vector3(x - 0.05, s * 0.45, z - 0.05), Vector3(s + 0.1, s * 0.1, s + 0.1), D.shade(c, 0.7))
	for q in [0.09,0.84]:
		Vox.box(acc,Vector3(x+s*q,0,z-0.025),Vector3(s*0.07,s+0.035,s+0.05),0x26313f)
		Vox.box(acc,Vector3(x-0.025,0,z+s*q),Vector3(s+0.05,s+0.04,s*0.07),0x303643)
	Vox.box(acc,Vector3(x+s*0.27,s*0.61,z-0.03),Vector3(s*0.31,s*0.14,0.04),0xddc99b)
	for j in 9:
		Vox.box(acc,Vector3(x+s*(0.29+j*0.03),s*0.64,z-0.043),Vector3(s*(0.011 if j%3 else 0.024),s*0.085,0.015),0x413d39)
	for j in [0.12,0.87]:
		for face in [z-0.055,z+s+0.02]:
			Vox.box(acc,Vector3(x+s*j-0.063,s*0.45,face),Vector3(0.126,s*0.12,0.04),0xb78b54)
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
	# each station shop gets its own interior style (finish, floor, ceiling, light)
	fit.se = sf.se
	fit.pt = sf.pt
	fit.theme = "deco"
	var ss = ShopStyleI.new(fit)
	ss.choose(kind)
	ss.floor_y = 0.0
	fit.shop_fitout(kind, across, depth, H, depth / 2 - 3.4, ss)
	ss.lining(across, depth, H, -depth / 2.0, 0.5)
	ss.interior_props(across, depth, H, depth / 2 - 3.4)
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
	# Distinct transit halls retain the same shop coordinates for navigation.
	var district_id := posmod(int(se.seed)+int(se.sys)*3,10)
	var paint: int = [0x35717a,0x99543b,0x78709a,0xaf834e,0x61845b,0x8a4658,0x4c698a,0x9e7156,0x366469,0x73608c][district_id]
	var pitch := 8.0+1.5*(district_id%4)
	var bay_z := -19.0
	while bay_z<39.0:
		for side in [-1,1]:
			for k in 12:
				var u := k/11.0
				var dz := 0.0
				match district_id:
					0,5: dz=pow(u,2)
					1,6: dz=u
					2,7: dz=absf(sin(u*PI*1.45))
					3,8: dz=1.0-sqrt(1.0-u*u)
					_: dz=floorf(u*4)*0.25
				var depth := 0.82+dz*(2.08 if district_id<5 else 3.13)
				var x: float = side*(k*0.52+0.26)-0.26
				Vox.box(acc,Vector3(x,9.75-depth,bay_z),Vector3(0.52,depth,0.38),0x314052,true)
				Vox.box(acc,Vector3(x,9.64-depth,bay_z-0.09),Vector3(0.52,0.16,0.56),paint if k%4 else 0xcba672,true)
			for j in 3:
				Vox.box(acc,Vector3(side*2.34-0.15,0.025,bay_z+j*0.24),Vector3(0.3,0.026,0.146),paint)
		bay_z+=pitch
	for side in [-1,1]:
		Vox.box(acc,Vector3(side*2.34-0.057,0.018,-21),Vector3(0.114,0.02,60.7),paint)
		for z in [-8,0,12,20,30]:
			Vox.box(acc,Vector3(side*6.16-0.166,0.1,z-0.4),Vector3(0.332,7.45,0.8),0x1e303d)
			for j in 8:
				Vox.box(acc,Vector3(side*6.07-0.164,0.32+j*0.89,z-0.314),Vector3(0.328,0.77,0.628),paint if j%3 else 0x596878)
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
	# Sealed airlock with a central seal, locking teeth and inset glazing.
	for side in [-1,1]:
		var x: float=side*1.09
		Vox.box(acc,Vector3(x-1.07,0,39.03),Vector3(2.14,4.85,0.41),0x243243)
		for j in 8:
			Vox.box(acc,Vector3(x-0.99,0.14+j*0.57,38.91),Vector3(1.98,0.508,0.18),0x526174)
		for j in 7:
			var extent:=0.62-0.113*maxi(0,absi(3-j)-1)
			Vox.box(acc,Vector3(x-extent,2.47+0.181*j,38.85),Vector3(extent*2,0.181,0.116),0x132534)
			Vox.box(acc,Vector3(side*2.31-0.17,0.12+j*0.65,38.89),Vector3(0.34,0.6,0.6),0xd28a39 if j%2 else 0x263241)
		for j in 3:
			Vox.box(acc,Vector3(x-0.76,0.69+j*0.201,38.83),Vector3(1.52,0.117,0.16),0x2a3e49)
		Vox.box(em,Vector3(x-0.73,4.08,38.87),Vector3(1.46,0.09,0.061),0xffc976)
	placard("AIRLOCK",Vector3(0,5.21,39.21),0xe7c68b,0.49,PI)
	room(-18, -2, 36, 32, 12, [["s", 18, 4], ["n", 18, 4]], WALL2)
	for side in [-1, 1]:
		for j in 10:
			Vox.box(em, Vector3(side * 1.51, 0.03, -1 + 3 * j), Vector3(0.1, 0.02, 1.6), 0xffb957)
	Vox.box(acc, Vector3(13, 0, 11.65), Vector3(0.72, 1.05, 4.7), 0x223345)
	Vox.box(em, Vector3(12.94, 0.73, 11.7), Vector3(0.08, 0.08, 4.6), TRIM)
	mark(13, 11.65, 0.72, 4.7, 1)
	placard("CARGO EXCHANGE", Vector3(15.1, 3.6, 14), 0xffc777, 0.56, -PI / 2)
	for side in [-1,1]:
		for row in 5:
			var z := 2.0+row*5.9
			var x: float=side*16.97
			for j in 6:
				Vox.box(acc,Vector3(x-side*j*0.53-0.32,6.13+j*0.67,z),Vector3(0.64,5.77-j*0.67,0.67),0x664c3a if j%2 else 0x31394a,true)
			Vox.box(acc,Vector3(x-side*0.86-0.19,5.6,z-0.15),Vector3(0.38,0.36,5.98),0xb68b57,true)
		for row in 6:
			for pipe in 3:
				Vox.box(acc,Vector3(side*(1.7+pipe*0.218)-0.075,4.06+pipe*0.263,-21.8+row*3.27),Vector3(0.15,0.16,3.28),0x996645 if pipe==1 else 0x415769,true)
			Vox.box(acc,Vector3(side*2.1-0.38,3.94,-21.79+row*3.27),Vector3(0.76,0.94,0.16),0x2e3946,true)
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
		var cx := -8.0+k*4.4
		screen(cx+0.37,1.1,-36.45,2.46,0.84,[0x69a9ba,0x75ab8f,0xdaa658,0xc06556][k])
		for j in 12:
			Vox.box(acc,Vector3(cx+0.2+j*0.229,0.17,-35.34),Vector3(0.165,0.56,0.096),0x192431)
			for row in 3:
				Vox.box(acc,Vector3(cx+0.19+j*0.231,1.1,-36.07+row*0.187),Vector3(0.166,0.085,0.122),0xb1865d if j%5==0 else 0x557384)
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
		for j in 9:
			var key_x := x-0.56+j*0.132
			Vox.box(acc,Vector3(key_x,0.86,-18.89),Vector3(0.123,0.047,0.27),0x151d27)
			for k in 3:
				Vox.box(acc,Vector3(key_x+0.017,0.907,-18.87+k*0.082),Vector3(0.089,0.031,0.06),0xc76a43 if j==0 else (0xb0b6ac if k==2 else 0x657683))
			Vox.box(acc,Vector3(x-0.49+j*0.114,0.17,-18.046),Vector3(0.075,0.33,0.072),0x0e1722)
		for lever in [-1,1]:
			Vox.box(acc,Vector3(x+lever*0.71-0.062,0.855,-18.81),Vector3(0.124,0.19,0.102),0x8394a1)
			Vox.box(acc,Vector3(x+lever*0.71-0.089,1.045,-18.83),Vector3(0.178,0.062,0.142),0xbf653a)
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
	for sign_x in [-1,1]:
		var rail: float = sign_x*0.457
		Vox.box(acc,Vector3(rail-0.044,0.48,-17.99),Vector3(0.088,0.86,0.087),0xa48152)
		for pin in 3:
			Vox.box(acc,Vector3(rail-0.025,0.57+pin*0.333,-17.902),Vector3(0.05,0.05,0.04),0xd5ceba)
		for pad in 5:
			Vox.box(acc,Vector3(sign_x*0.615-0.083,0.84,-18.82+pad*0.15),Vector3(0.166,0.054,0.138),0x8f4934)
	for rib in 5:
		Vox.box(acc,Vector3(-0.346,0.64+rib*0.086,-17.99),Vector3(0.692,0.064,0.047),0x253041)
	for band in [-1,1]:
		Vox.box(acc,Vector3(band*0.186-0.027,1.38,-18.24),Vector3(0.054,0.242,0.282),0x703d32)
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
		# Quilted covers, a folded hem and a pair of under-bunk drawers.
		for row in 6:
			for col in 5:
				var dye := 0x397889 if k else 0x9b5349
				Vox.box(acc,Vector3(-6.66+row*0.273,0.789,z+0.02+col*0.28),Vector3(0.26,0.018+0.012*((row+col)%2),0.264),D.shade(dye,1.1 if row%2 else 0.94))
		Vox.box(acc,Vector3(-6.71,0.8,z+0.016),Vector3(0.18,0.047,1.388),0xd5bd90)
		for drawer in 2:
			Vox.box(acc,Vector3(-5.03,0.07,z+0.05+drawer*0.69),Vector3(0.055,0.33,0.626),0x4c5964)
			Vox.box(acc,Vector3(-4.975,0.282,z+0.24+drawer*0.69),Vector3(0.05,0.041,0.24),0xc5955b)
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
		for y in [0.09,2.23]:
			var face_z := -10.45 if y<1 else -10.79
			Vox.box(acc,Vector3(x,y,face_z),Vector3(0.858,0.79,0.064),0x50647a if y<1 else 0x7d8a90)
			Vox.box(acc,Vector3(x+0.27,y+0.65 if y<1 else y+0.11,face_z+0.063),Vector3(0.32,0.047,0.06),0xceaa73)
		Vox.box(acc,Vector3(x-0.021,1.45+i*0.09,-11.21),Vector3(0.442,0.055,0.475),0x293948)
		Vox.box(acc,Vector3(x+0.046,1.21,-10.754),Vector3(0.31,0.112,0.02),0xf4dfb8)
	for cup in 2:
		var cx := 3.32+cup*0.34
		Vox.box(acc,Vector3(cx,1.07,-10.695),Vector3(0.188,0.211,0.193),0xf5dab8)
		Vox.box(acc,Vector3(cx+0.021,1.281,-10.674),Vector3(0.146,0.006,0.151),0x532c1d)
		for y in [1.11,1.23]:
			Vox.box(acc,Vector3(cx+0.185,y,-10.622),Vector3(0.074,0.03,0.036),0xf5dab8)
		Vox.box(acc,Vector3(cx+0.244,1.12,-10.622),Vector3(0.028,0.128,0.036),0xf5dab8)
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


# ------------------------------------------------------------------ faction sanctuary
## A faction's upper halls, three floors joined by lifts (laid out side by side, each its own
## sealed hall): the Hall of Trials (sparring and drills), the Commons (library, meditation,
## long tables) and, at the top, the council chamber (Lumen) or throne room (Umbral).
const SANCT_X := [-90.0, 0.0, 90.0]
const SANCT_NAMES := ["Hall of Trials", "The Commons", "Council chamber"]

func sanct_pal() -> Dictionary:
	if se.hub == "lumen":
		return {"wall": 0xd6cfbf, "wall2": 0xc4bba6, "trim": 0xd8b040, "floor_a": 0xd2cab8, "floor_b": 0x8f887c,
			"inlay": 0x6ff0ff, "accent": 0x6ff0ff, "dark": 0x8a7a5a, "glass": [0xbfe8ff, 0xffe8a0, 0x9ee7ff, 0xfff4d0], "cloth": 0xe8e2d0, "light": 0xfff0d0}
	return {"wall": 0x2a2230, "wall2": 0x1e1a24, "trim": 0x6a1a24, "floor_a": 0x1a1418, "floor_b": 0x302233,
		"inlay": 0xff2040, "accent": 0xff2040, "dark": 0x0e0a10, "glass": [0x5a0a1a, 0x2a0a2a, 0x7a1020, 0x3a0814], "cloth": 0x1a1418, "light": 0xff7060}

func build_sanctuary() -> void:
	var P := sanct_pal()
	var lumen: bool = se.hub == "lumen"
	acc.pat = 3          # dressed stone everywhere
	for f in 3:
		var X: float = SANCT_X[f]
		var h := 15.0 if f == 2 else 10.0
		hall(X, h, P, f != 2)
		# lift platform on the south side of every floor
		var lp := Vector3(X, 0, 17.0)
		for j in 17:
			var a0 := j*TAU/17
			var ring := Vector3(cos(a0)*2.14,0.035,sin(a0)*2.14)
			Vox.box(acc,lp+ring-Vector3(0.23,0,0.23),Vector3(0.46,0.083,0.46),P.dark if j%2 else P.trim)
		for side in [-1,1]:
			for j in 9:
				var radius := 0.43 if j in [0,1,7,8] else 0.32
				Vox.box(acc,lp+Vector3(side*2.3-radius,0.2+j*0.44,1.25-radius),Vector3(radius*2,0.36,radius*2),P.wall2 if j%3 else P.dark)
		for k in 12:
			var a := k * TAU / 12.0
			Vox.box(em, lp + Vector3(cos(a) * 1.8 - 0.15, 0.02, sin(a) * 1.8 - 0.15), Vector3(0.3, 0.04, 0.3), P.accent)
		# two pillars and a glowing lintel (open, so the camera never gets trapped behind a wall)
		for sx in [-1.0, 1.0]:
			Vox.box(acc, lp + Vector3(sx * 2.3 - 0.25, 0.0, 1.0), Vector3(0.5, 4.2, 0.5), P.trim)
			mark(lp.x + sx * 2.3 - 0.25, lp.z + 1.0, 0.5, 0.5, 4)
		Vox.box(acc, lp + Vector3(-2.55, 4.2, 1.0), Vector3(5.1, 0.4, 0.5), P.trim, true)
		Vox.box(em, lp + Vector3(-2.0, 4.0, 1.05), Vector3(4.0, 0.12, 0.4), P.accent)
		placard(SANCT_NAMES[f].to_upper() if f < 2 or lumen else "THRONE ROOM", Vector3(X, 5.2, 21.2), P.accent, 1.0, PI)
		sf.props_i.append({"pos": lp, "id": "lift", "txt": "Ride the lift", "shop": "", "floor": f})
		match f:
			0: floor_trials(X, P)
			1: floor_commons(X, P)
			2: floor_council(X, P, lumen)
	acc.pat = -1
	sf.plaza = Vector2(0, 0)
	sf.start_p = Vector3(SANCT_X[0], 0, 13.0)

## One grand hall: inlaid floor, pilasters, coffered ceiling, tall coloured windows, lamps.
func hall(X:float, h:float, P:Dictionary, emblem:bool = true) -> void:
	var x0 := X - 25.0
	var z0 := -22.0
	var w := 50.0
	var d := 44.0
	# floor: big checker with a border band
	Vox.box(acc, Vector3(x0, -0.2, z0), Vector3(w, 0.2, d), P.floor_b)
	var t := 2.0
	for i in 25:
		for j in 22:
			var c: int = P.floor_a if (i + j) % 2 == 0 else P.floor_b
			if i == 0 or j == 0 or i == 24 or j == 21:
				c = P.trim
			Vox.box(acc, Vector3(x0 + i * t + 0.03, 0.0, z0 + j * t + 0.03), Vector3(t - 0.06, 0.02, t - 0.06), c)
	# central emblem: concentric rings with rays (not in the throne room, where the carpet
	# runs through the middle and the two flickered against each other)
	for ring in (3 if emblem else 0):
		var rr := 3.0 + ring * 2.2
		for k in 32:
			var a := k * TAU / 32.0
			Vox.box(em if ring == 1 else acc, Vector3(X + cos(a) * rr - 0.2, 0.03, sin(a) * rr - 0.2), Vector3(0.4, 0.02, 0.4), P.inlay if ring == 1 else P.trim)
	for k2 in (8 if emblem else 0):
		var a2 := k2 * TAU / 8.0
		for s2 in 6:
			var rr2 := 0.8 + s2 * 0.4
			Vox.box(acc, Vector3(X + cos(a2) * rr2 - 0.15, 0.035, sin(a2) * rr2 - 0.15), Vector3(0.3, 0.02, 0.3), P.trim)
	# walls (collision) with a base course and cornice
	for side in [[x0, z0, w, 0.6], [x0, z0 + d - 0.6, w, 0.6]]:
		Vox.box(acc, Vector3(side[0], 0, side[1]), Vector3(side[2], h, side[3]), P.wall)
		mark(side[0], side[1], side[2], side[3], h)
	for side2 in [[x0, z0, 0.6, d], [x0 + w - 0.6, z0, 0.6, d]]:
		Vox.box(acc, Vector3(side2[0], 0, side2[1]), Vector3(side2[2], h, side2[3]), P.wall)
		mark(side2[0], side2[1], side2[2], side2[3], h)
	Vox.box(acc, Vector3(x0 + 0.6, 0, z0 + 0.6), Vector3(w - 1.2, 0.8, 0.12), P.wall2)
	Vox.box(acc, Vector3(x0 + 0.6, 0, z0 + d - 0.72), Vector3(w - 1.2, 0.8, 0.12), P.wall2)
	Vox.box(acc, Vector3(x0 + 0.6, 0, z0 + 0.6), Vector3(0.12, 0.8, d - 1.2), P.wall2)
	Vox.box(acc, Vector3(x0 + w - 0.72, 0, z0 + 0.6), Vector3(0.12, 0.8, d - 1.2), P.wall2)
	Vox.box(acc, Vector3(x0 + 0.6, h - 0.9, z0 + 0.6), Vector3(w - 1.2, 0.5, 0.3), P.trim, true)
	Vox.box(acc, Vector3(x0 + 0.6, h - 0.9, z0 + d - 0.9), Vector3(w - 1.2, 0.5, 0.3), P.trim, true)
	# pilasters and tall stained windows along the long walls
	for sx in [-1.0, 1.0]:
		var wx: float = X + sx * (w / 2 - 0.6)
		var k3 := 0
		var z := z0 + 3.0
		while z < z0 + d - 3.0:
			var inward: float = -sx * 0.35
			Vox.box(acc, Vector3(wx + (inward if sx < 0 else inward - 0.35) + (0.0 if sx < 0 else 0.0), 0, z - 0.45), Vector3(0.35, h - 1.0, 0.9), P.wall2)
			Vox.box(acc, Vector3(wx + (0.0 if sx < 0 else -0.5), h - 1.6, z - 0.6), Vector3(0.5, 0.5, 1.2), P.trim, true)
			if k3 % 2 == 1:
				# stained glass: a grid of coloured panes in a gold frame
				var gx: float = wx + (0.02 if sx < 0 else -0.07)
				for row in 6:
					for col in 3:
						Vox.box(em, Vector3(gx, 2.0 + row * (h - 4.5) / 6.0, z - 2.1 + col * 1.0 + 0.6), Vector3(0.05, (h - 4.5) / 6.0 - 0.08, 0.92), P.glass[(row + col + k3) % 4])
				Vox.box(acc, Vector3(gx - 0.02, 1.85, z - 1.6), Vector3(0.09, 0.15, 3.2), P.trim, true)
				Vox.box(acc, Vector3(gx - 0.02, h - 2.5, z - 1.6), Vector3(0.09, 0.15, 3.2), P.trim, true)
			k3 += 1
			z += 3.6
	# coffered ceiling
	Vox.box(acc, Vector3(x0, h, z0), Vector3(w, 0.4, d), P.wall2, true)
	var cx := x0 + 2.0
	while cx < x0 + w - 1:
		Vox.box(acc, Vector3(cx - 0.2, h - 0.5, z0 + 0.6), Vector3(0.4, 0.5, d - 1.2), P.wall2, true)
		cx += 4.0
	var cz := z0 + 2.0
	while cz < z0 + d - 1:
		Vox.box(acc, Vector3(x0 + 0.6, h - 0.5, cz - 0.2), Vector3(w - 1.2, 0.5, 0.4), P.wall2, true)
		cz += 4.0
	# Progressively higher vaults around the three ceremonial spaces.
	var bright: bool = se.hub=="lumen"
	var bronze := 0x93703e if bright else 0x9a5145
	var stone := 0x6a6969 if bright else 0x443844
	var blue := 0x254b5c if bright else 0x492035
	var floor_i := SANCT_X.find(X)
	for bay in 5:
		var z := -16.0+bay*8
		for side in [-1,1]:
			for j in 16:
				var across_arch := (j+0.5)/16.0
				var curve := 1.0-sqrt(1.0-across_arch*across_arch) if bright else pow(across_arch,1.26)
				var drop := 0.89+curve*h*(0.49 if floor_i==2 else 0.41)
				var dx: float = X+side*1.5*(j+0.5)-0.75
				Vox.box(acc,Vector3(dx,h-drop,z-0.36),Vector3(1.5,drop,0.72),stone,true)
				Vox.box(acc,Vector3(dx,h-drop-0.102,z-0.44),Vector3(1.5,0.122,0.88),bronze if j%4 else P.trim,true)
			for j in 5:
				var span := 1.73-j*0.27
				var pos := Vector3(X+side*12-span/2,h-2.52-j*0.29,z-span/2)
				Vox.box(acc,pos,Vector3(span,0.31,span),P.trim if j%2 else P.wall2,true)
			# Faction pennants hang from the ribs on either side of the procession.
			var anchor: float=X+side*8.4
			Vox.box(acc,Vector3(anchor-1.32,h-1.81,z-0.1),Vector3(2.64,0.19,0.2),bronze,true)
			for j in 11:
				var length := 2.1+0.16*(5-absf(j-5))+0.16*((bay+floor_i)%3)
				var dx: float=anchor-1.155+j*0.21
				Vox.box(acc,Vector3(dx,h-1.79-length,z-0.054),Vector3(0.21,length,0.106),bronze if j in [0,10] else blue,true)
				for edge in [-1,1]:
					Vox.box(acc,Vector3(dx,h-3.44+edge*0.167*(4-absf(j-5)),z-0.071),Vector3(0.21,0.163,0.14),P.trim,true)
		Vox.box(acc,Vector3(X-0.75,h-1.38,z-0.57),Vector3(1.5,0.57,1.14),bronze,true)
	for side in [-1,1]:
		for j in 12:
			var x: float = X+side*(3.37+j*1.65)
			var top := h-2.2-1.31*absf(sin(j*0.7))
			Vox.box(acc,Vector3(x-0.66,1.32,-21.28),Vector3(1.32,top-1.32,0.17),stone)
			for slit in 3:
				Vox.box(acc,Vector3(x-0.52+slit*0.37,2.03,-21.1),Vector3(0.28,top-2.52,0.15),blue if slit!=1 else bronze)
			for band in [1.24,1.63,top]:
				Vox.box(acc,Vector3(x-0.746,band,-21.37),Vector3(1.492,0.17,0.51),bronze)
	# hanging lanterns
	for lx in [-12.0, 0.0, 12.0]:
		for lz in [-10.0, 6.0]:
			Vox.box(acc, Vector3(X + lx - 0.04, h - 2.6, lz - 0.04), Vector3(0.08, 2.1, 0.08), P.dark, true)
			Vox.box(acc, Vector3(X + lx - 0.4, h - 3.2, lz - 0.4), Vector3(0.8, 0.12, 0.8), P.trim, true)
			Vox.box(em, Vector3(X + lx - 0.3, h - 3.6, lz - 0.3), Vector3(0.6, 0.45, 0.6), P.light)
	downlight(Vector3(X, h - 2.0, -6), P.light, 26.0)
	downlight(Vector3(X, h - 2.0, 10), P.light, 22.0)
	ceil_rect(x0, z0, w, d, h - 0.6)
	# hanging banners on the north wall
	for bx in [-8.0, 8.0]:
		for k4 in 10:
			Vox.box(acc, Vector3(X + bx - 1.0 + (0.1 if k4 > 8 else 0.0), h - 2.0 - k4 * 0.55, z0 + 0.75), Vector3(2.0 - (0.2 if k4 > 8 else 0.0), 0.56, 0.06), P.accent if k4 % 4 == 1 else P.cloth, true)
		Vox.box(em, Vector3(X + bx - 0.35, h - 4.5, z0 + 0.7), Vector3(0.7, 0.7, 0.04), P.accent)

func floor_trials(X:float, P:Dictionary) -> void:
	# sparring ring, training dummies, weapon racks, benches
	for k in 40:
		var a := k * TAU / 40.0
		Vox.box(acc, Vector3(X + cos(a) * 9.0 - 0.3, 0.0, -3 + sin(a) * 9.0 - 0.3), Vector3(0.6, 0.3, 0.6), P.trim)
	for i in 6:
		var dx: float = X - 20.0 + (i % 2) * 40.0
		var dz: float = -14.0 + (i / 2) * 8.0
		Vox.box(acc, Vector3(dx - 0.1, 0, dz - 0.1), Vector3(0.2, 1.1, 0.2), 0x6a4a2a)
		Vox.box(acc, Vector3(dx - 0.35, 1.1, dz - 0.3), Vector3(0.7, 0.8, 0.6), 0xb89a6a)
		Vox.box(acc, Vector3(dx - 0.2, 1.9, dz - 0.2), Vector3(0.4, 0.4, 0.4), 0xb89a6a)
		Vox.box(acc, Vector3(dx - 0.7, 1.4, dz - 0.08), Vector3(1.4, 0.15, 0.16), 0x6a4a2a)
		mark(dx - 0.4, dz - 0.4, 0.8, 0.8, 2)
	for sx in [-1.0, 1.0]:
		var rx: float = X + sx * 22.5
		for k2 in 3:
			var rz := 4.0 + k2 * 3.5
			Vox.box(acc, Vector3(rx - 0.3, 0, rz - 1.2), Vector3(0.6, 2.4, 2.4), P.dark)
			for k3 in 4:
				Vox.box(em, Vector3(rx - (0.32 if sx > 0 else -0.28), 0.5, rz - 0.9 + k3 * 0.6), Vector3(0.05, 1.5, 0.08), P.accent)
			mark(rx - 0.3, rz - 1.2, 0.6, 2.4, 2)
	for k4 in 4:
		var bx2: float = X - 12.0 + k4 * 8.0
		Vox.box(acc, Vector3(bx2 - 1.5, 0, 12.0), Vector3(3.0, 0.48, 0.7), P.dark)
		mark(bx2 - 1.5, 12.0, 3.0, 0.7, 1)
	node_path([Vector2(X - 15, 10), Vector2(X, 9), Vector2(X + 15, 10)])

func floor_commons(X:float, P:Dictionary) -> void:
	# library walls, long tables with benches, a meditation circle, a fountain or brazier
	for sx in [-1.0, 1.0]:
		var lx: float = X + sx * 23.3
		var z := -18.0
		while z < 12.0:
			Vox.box(acc, Vector3(lx + sx*0.38-0.07, 0, z), Vector3(0.14, 4.4, 2.6), P.dark)
			for row in 5:
				Vox.box(acc,Vector3(lx-0.51,0.18+row,z),Vector3(1.02,0.12,2.6),P.dark)
			for end in [0.0,2.5]:
				Vox.box(acc,Vector3(lx-0.51,0,z+end),Vector3(1.02,4.4,0.1),P.trim)
			for shelf in 4:
				for b in 6:
					var bc: int = [0x8a3a2a, 0x2a4a7a, 0x3a6a3a, 0xc8a040, 0x5a3a6a, 0x7a5a3a][(b + shelf + int(z)) % 6]
					Vox.box(acc, Vector3(lx - 0.42 + (0.0 if sx < 0 else 0.0), 0.3 + shelf * 1.0, z + 0.15 + b * 0.39), Vector3(0.84, 0.6 + (b % 3) * 0.08, 0.32), bc)
					Vox.box(acc,Vector3(lx-sx*0.427-0.016,0.44+shelf,z+0.19+b*0.39),Vector3(0.032,0.086,0.239),0xe4c692)
			mark(lx - 0.5, z, 1.0, 2.6, 4)
			z += 3.4
	for k in 2:
		var tz: float = -12.0 + k * 9.0
		for sx2 in [-1.0, 1.0]:
			var tx: float = X + sx2 * 11.0
			Vox.box(acc, Vector3(tx - 4.0, 0, tz - 0.8), Vector3(8.0, 0.95, 1.6), P.dark)
			Vox.box(acc, Vector3(tx - 4.1, 0.95, tz - 0.9), Vector3(8.2, 0.1, 1.8), P.trim)
			for side in [-1.0, 1.0]:
				Vox.box(acc, Vector3(tx - 4.0, 0, tz + side * 1.5 - 0.3), Vector3(8.0, 0.46, 0.6), P.wall2)
			mark(tx - 4.0, tz - 0.8, 8.0, 1.6, 1)
			for c in 3:
				Vox.box(em, Vector3(tx - 2.5 + c * 2.5 - 0.1, 1.05, tz - 0.1), Vector3(0.2, 0.3, 0.2), P.light)
	# centrepiece
	if se.hub == "lumen":
		for ring in 4:
			var rr := 3.2 - ring * 0.7
			Vox.box(acc, Vector3(X - rr, ring * 0.35, -rr), Vector3(rr * 2, 0.35, rr * 2), P.wall if ring % 2 == 0 else P.trim)
		Vox.box(em, Vector3(X - 1.2, 1.2, -1.2), Vector3(2.4, 0.08, 2.4), 0x9ee7ff)
		Vox.box(em, Vector3(X - 0.15, 1.2, -0.15), Vector3(0.3, 2.6, 0.3), 0xbfe8ff)
	else:
		for ring in 3:
			var rr2 := 2.4 - ring * 0.5
			Vox.box(acc, Vector3(X - rr2, ring * 0.4, -rr2), Vector3(rr2 * 2, 0.4, rr2 * 2), P.dark if ring % 2 == 0 else P.trim)
		Vox.box(em, Vector3(X - 1.0, 1.2, -1.0), Vector3(2.0, 0.6, 2.0), 0xff5a2a)
	mark(X - 3.2, -3.2, 6.4, 6.4, 2)
	downlight(Vector3(X, 3.0, 0.0), 0x9ee7ff if se.hub == "lumen" else 0xff5a2a, 12.0)
	node_path([Vector2(X - 16, 8), Vector2(X, 8), Vector2(X + 16, 8), Vector2(X + 16, -6), Vector2(X - 16, -6), Vector2(X - 16, 8)])

func floor_council(X:float, P:Dictionary, lumen:bool) -> void:
	# carpet to the dais, two rows of columns, the dais itself, and the seats of power
	for k in 18:
		Vox.box(acc, Vector3(X - 1.6, 0.02, 15.0 - k * 1.8), Vector3(3.2, 0.03, 1.8), P.accent if k % 6 == 0 else (0x7a1a2a if not lumen else 0x2a4a7a))
	for sx in [-1.0, 1.0]:
		for k2 in 5:
			var cxp: float = X + sx * 9.0
			var czp: float = 12.0 - k2 * 6.0
			Vox.box(acc, Vector3(cxp - 0.8, 0, czp - 0.8), Vector3(1.6, 0.5, 1.6), P.trim)
			var y := 0.5
			while y < 13.4:
				Vox.box(acc, Vector3(cxp - 0.55, y, czp - 0.55), Vector3(1.1, 0.6, 1.1), P.wall if int(y * 2) % 2 == 0 else P.wall2)
				y += 0.6
			Vox.box(acc, Vector3(cxp - 0.9, 13.4, czp - 0.9), Vector3(1.8, 0.6, 1.8), P.trim, true)
			mark(cxp - 0.8, czp - 0.8, 1.6, 1.6, 15)
	# the dais: three broad steps
	for st in 3:
		var dw := 22.0 - st * 4.0
		Vox.box(acc, Vector3(X - dw / 2, 0, -20.6 + st * 0.0), Vector3(dw, 0.4 + st * 0.4, 7.0 - st * 1.4), P.wall2 if st % 2 == 0 else P.trim)
	mark(X - 11, -20.6, 22, 7.0, 1)
	# great emblem on the wall behind
	for ring in 4:
		var rr := 1.5 + ring * 1.3
		for k3 in 28:
			var a := k3 * TAU / 28.0
			Vox.box(em if ring % 2 == 0 else acc, Vector3(X + cos(a) * rr - 0.25, 8.5 + sin(a) * rr - 0.25, -21.35), Vector3(0.5, 0.5, 0.05), P.accent if ring % 2 == 0 else P.trim)
	if lumen:
		# a semicircle of five council seats
		for i in 5:
			var a2 := PI * (0.15 + 0.7 * i / 4.0)
			var sp := Vector3(X - cos(a2) * 7.5, 1.2, -16.0 - sin(a2) * 2.5)
			throne(sp, P, false)
	else:
		throne(Vector3(X, 1.2, -18.5), P, true)
		for sx2 in [-1.0, 1.0]:
			for k4 in 3:
				spike3(Vector3(X + sx2 * (4.5 + k4 * 1.3), 1.2, -19.5), 2.4 + k4 * 0.8, P)
	# light on the seats of power, and the spot where you stand to speak to them
	downlight(Vector3(X, 7.0, -14.0), 0xfff0d0 if lumen else 0xff6050, 12.0)
	sf.props_i.append({"pos": Vector3(X, 0, -12.6), "id": "audience", "txt": "Address the council" if lumen else "Kneel before the throne", "shop": ""})
	# the war table
	Vox.box(acc, Vector3(X - 2.5, 0, 2.0), Vector3(5.0, 0.95, 3.0), P.dark)
	Vox.box(em, Vector3(X - 2.3, 0.96, 2.2), Vector3(4.6, 0.04, 2.6), 0x0a2a3a if lumen else 0x2a0a10)
	# Plot the actual generated galaxy, including changes to system allegiance.
	for sy in Game.gal:
		var point := Vector3(X-2.22+sy.x*0.0444,1.01,2.23+sy.y*0.036)
		var dye := 0x98a6a9 if sy.fac=="" else (0x65b0bc if sy.fac=="lumen" else 0xdb5343)
		var extent := 0.091 if Game.s.sys==sy.i else 0.049
		Vox.box(em if sy.i==Game.s.sys else acc,point-Vector3(extent,0,extent),Vector3(2*extent,0.08+sy.danger*0.042,2*extent),dye)
	for side in [-1,1]:
		var dx: float=X+side*2.13
		Vox.box(acc,Vector3(dx-0.2,0.12,1.9),Vector3(0.4,0.84,3.2),P.trim)
		for j in 9:
			Vox.box(acc,Vector3(dx-0.112,0.96,2.27+j*0.275),Vector3(0.224,0.086,0.186),P.dark if j%2 else P.wall)
		for j in 5:
			Vox.box(acc,Vector3(X-1.8,0.13+j*0.155,5.0),Vector3(3.6,0.077,0.077),P.wall2 if j%2 else P.trim)
	mark(X - 2.5, 2.0, 5.0, 3.0, 1)
	sf.props_i.append({"pos": Vector3(X, 0, 3.5), "r": 4.2, "id": "war", "txt": "Study the war table", "shop": ""})
	node_path([Vector2(X - 5, 10), Vector2(X - 5, -10), Vector2(X + 5, -10), Vector2(X + 5, 10)])

func throne(p:Vector3, P:Dictionary, grand:bool) -> void:
	var s := 1.4 if grand else 1.0
	Vox.box(acc, p + Vector3(-0.6 * s, 0, -0.5 * s), Vector3(1.2 * s, 0.5, 1.0 * s), P.trim)
	Vox.box(acc, p + Vector3(-0.6 * s, 0.5, -0.65 * s), Vector3(1.2 * s, (2.2 if grand else 1.6) * s, 0.25 * s), P.dark if grand else P.wall)
	Vox.box(acc, p + Vector3(-0.75 * s, 0.5, -0.5 * s), Vector3(0.18 * s, 0.6, 1.0 * s), P.trim)
	Vox.box(acc, p + Vector3(0.57 * s, 0.5, -0.5 * s), Vector3(0.18 * s, 0.6, 1.0 * s), P.trim)
	Vox.box(em, p + Vector3(-0.2 * s, (2.3 if grand else 1.8) * s, -0.62 * s), Vector3(0.4 * s, 0.4 * s, 0.05), P.accent)
	for j in 7:
		var x := (j-3)*0.147
		var rise := 1.02+0.24*(3-absi(j-3))
		Vox.box(acc,p+Vector3((x-0.069)*s,0.55,-0.41*s),Vector3(0.138*s,rise*s,0.098*s),P.cloth)
		Vox.box(acc,p+Vector3((x-0.067)*s,0.54+rise*s,-0.422*s),Vector3(0.134*s,0.097*s,0.127*s),P.trim)
	if grand:
		for k in 5:
			Vox.box(acc, p + Vector3(-0.7 * s + k * 0.33 * s, 2.7 * s, -0.6 * s), Vector3(0.14, 0.5 + (k % 2) * 0.4, 0.14), P.trim)

func spike3(p:Vector3, h:float, P:Dictionary) -> void:
	var n := int(h / 0.4)
	for k in n:
		var r := 0.35 * (1.0 - float(k) / n)
		Vox.box(acc, p + Vector3(-r, k * 0.4, -r), Vector3(r * 2, 0.4, r * 2), P.trim if k % 3 == 0 else P.dark)
