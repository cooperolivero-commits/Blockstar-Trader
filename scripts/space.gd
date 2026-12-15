extends Node3D
## Space: star systems, flight, combat, AI ships, missiles, flares, random events, landing and jumps.
## Ships fly along their local +Z axis.

var main
var sys_i := -1
var root: Node3D
var planets := []
var star_node: Node3D
var stars: MultiMeshInstance3D
var dust: MultiMeshInstance3D
var dust_pos := []
var ship: Node3D
var pos = Vector3.ZERO
var bas = Basis.IDENTITY
var speed := 0.0
var thr := 0.3
var shield := 0.0
var auto := false
var nav := -1
var enemies := []
var shots := []
var missiles := []
var flares := []
var crates := []
var fxs := []
var target = null
var lock_k := 0.0
var spawn_t := 25.0
var ev = null
var ev_t := 40.0
var warp_t := 0.0
var warp_to := -1
var fire_cd := 0.0
var flare_cd := 0.0
var gun_i := 0
var shake := 0.0
var cam_q = Quaternion.IDENTITY
var cam_p = Vector3.ZERO
var cam_off = Vector3.ZERO
var land_pl := -1
var quest_spawned := false
var title_t := 0.0
var noise := FastNoiseLite.new()
var mis_warn_t := 0.0
var cruise := 1.0
var boost_k := 0.0

func _ready() -> void:
	root = Node3D.new()
	add_child(root)
	make_stars()
	eng_light = OmniLight3D.new()
	eng_light.light_color = Color(0.6, 0.85, 1.0)
	eng_light.omni_range = 40.0
	eng_light.light_energy = 0.0
	add_child(eng_light)

# ------------------------------------------------------------------ helpers
static func bfwd(f:Vector3, up:Vector3 = Vector3.UP) -> Basis:
	var z = f.normalized()
	if absf(z.dot(up)) > 0.98:
		up = Vector3.RIGHT
	var x = up.cross(z).normalized()
	var y = z.cross(x).normalized()
	return Basis(x, y, z)

func fwd() -> Vector3:
	return bas.z

func clear_list(arr:Array) -> void:
	for o in arr:
		if o is Dictionary and o.has("node") and is_instance_valid(o.node):
			o.node.queue_free()
	arr.clear()

func make_stars() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	mm.instance_count = 5100
	var r = D.rng(4242)
	for i in mm.instance_count:
		var d = Vector3(r.randf_range(-1, 1), r.randf_range(-1, 1), r.randf_range(-1, 1)).normalized()
		# Dense, dim stellar band behind the brighter navigation stars.
		if i >= 2600:
			var az := r.randf() * TAU
			d = Vector3(cos(az), 0.31 * sin(az + 0.9) + r.randfn(0.0, 0.075), sin(az)).normalized()
		var s = r.randf_range(140, 420) if i < 2600 else r.randf_range(90, 240)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), d * 150000.0))
		var b = r.randf_range(0.5, 1.6)
		var tintc = [Color(1, 1, 1), Color(0.8, 0.9, 1.2), Color(1.2, 1.0, 0.8)][r.randi_range(0, 2)]
		mm.set_instance_color(i, tintc * b if i < 2600 else Color(0.28, 0.33, 0.59) * b)
	stars = MultiMeshInstance3D.new()
	stars.multimesh = mm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	stars.material_override = m
	stars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(stars)
	# speed dust
	var dm := MultiMesh.new()
	dm.transform_format = MultiMesh.TRANSFORM_3D
	var db := BoxMesh.new()
	db.size = Vector3(0.6, 0.6, 0.6)
	dm.mesh = db
	dm.instance_count = 160
	for i in dm.instance_count:
		dust_pos.append(Vector3(r.randf_range(-400, 400), r.randf_range(-400, 400), r.randf_range(-400, 400)))
	dust = MultiMeshInstance3D.new()
	dust.multimesh = dm
	dust.material_override = Vox.glow(0xaab8d0, 0.8)
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dust)

# ------------------------------------------------------------------ system building
func build_system(i:int) -> void:
	if main.mode == "space":
		handoff()
	was_auth = true
	for c in root.get_children():
		c.queue_free()
	planets.clear()
	enemies.clear()
	shots.clear()
	missiles.clear()
	flares.clear()
	crates.clear()
	fxs.clear()
	target = null
	ev = null
	nav = -1
	quest_spawned = false
	nav_city = ""
	sys_i = i
	Game.s.sys = i
	Vox.Swing.intensity = 1.0 if Game.in_honk() else 0.0
	var sy: Dictionary = Game.gal[i]
	var scol: int = 0xff66ad if i == Game.honk_id else D.STARS[sy.star].c
	star_node = Node3D.new()
	star_node.add_child(voxel_star(2600.0, scol))
	var halo := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 3600
	hs.height = 7200
	halo.mesh = hs
	halo.material_override = Vox.glow_alpha(scol, 0.11, 1.15)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	star_node.add_child(halo)
	root.add_child(star_node)
	for pl in sy.planets:
		var node = planet_node(pl)
		node.position = Game.pvec(pl)
		root.add_child(node)
		planets.append({"d": pl, "node": node, "pos": Game.pvec(pl), "R": float(pl.R)})
	station = null
	var sid = str(sy.get("station", ""))
	if sid != "" and Game.st.has(sid):
		var sst: Dictionary = Game.st[sid]
		var pp: Dictionary = planets[clampi(int(sst.pl), 0, planets.size() - 1)]
		var o = float(sst.get("orbit", 0.0))
		var spos = pp.pos + Vector3(cos(o), 0.15, sin(o)) * (pp.R * 2.6 + 600.0)
		var sn = station_model()
		sn.position = spos
		root.add_child(sn)
		station = {"se": sst, "pos": spos, "node": sn}
	if ship != null and is_instance_valid(ship) and str(ship.get_meta("sid", "")) != str(Game.s.get("ship", "")):
		refresh_ship_model()
	if ship == null or not is_instance_valid(ship):
		refresh_ship_model()
	spawn_t = 12.0
	ev_t = 30.0 + randf() * 30.0

func refresh_ship_model() -> void:
	if ship and is_instance_valid(ship):
		ship.queue_free()
	ship = Vox.ship(Game.ship().v, 1.0)
	ship.set_meta("sid", str(Game.s.get("ship", "")))
	add_child(ship)

static var planet_cache := {}

static func c2i(c:Color) -> int:
	var v = (clampi(int(c.r * 255.0), 0, 255) << 16) | (clampi(int(c.g * 255.0), 0, 255) << 8) | clampi(int(c.b * 255.0), 0, 255)
	return maxi(v, 0x010101)

## A planet built from blocks: oceans sit at the base radius, land rises one to
## three blocks, poles get ice caps, gas giants are banded block balls.
func voxel_planet(pl:Dictionary, R:float, pt:Dictionary) -> Node3D:
	var key: String = "%d_%d_%s" % [int(pl.seed), int(R), pl.type]
	var meshes: Array
	if pl.has("candy"):
		key += "_honk"
	if planet_cache.has(key):
		meshes = planet_cache[key]
	else:
		var N := 56
		var cell = R * 2.0 / (N - 6)
		var half = N * cell / 2.0
		noise.seed = int(pl.seed) % 100000
		noise.frequency = 1.6
		noise.fractal_octaves = 4
		var c: Array = pt.c
		var sea: float = float(pt.get("sea", 0.4))
		var gas: bool = pt.get("gas", false)
		var A := PackedInt32Array()
		A.resize(N * N * N)
		var inner = R - cell * 2.5
		for z in N:
			for y in N:
				for x in N:
					var p := Vector3((x + 0.5) * cell - half, (y + 0.5) * cell - half, (z + 0.5) * cell - half)
					var d = p.length()
					if d < inner or d > R + cell * 3.2:
						continue
					var v = p / d
					var h = noise.get_noise_3dv(v) * 0.5 + 0.5
					var top = R
					var col: Color
					var em := false
					if gas:
						var band = snappedf(sin(v.y * 17.0 + noise.get_noise_3dv(v * 1.2) * 2.4) * 0.5 + 0.5, 0.16)
						col = D.col(c[0]).lerp(D.col(c[1]), band).lerp(D.col(c[2]), clampf(h - 0.4, 0, 1))
					elif h < sea:
						col = D.col(c[0]).lerp(D.col(c[0]).darkened(0.3), (sea - h) * 2.0)
						if pl.type == "lava":
							em = true
					else:
						var up = clampf((h - sea) / maxf(0.05, 1.0 - sea), 0.0, 1.0)
						top = R + cell * (1.0 + floorf(up * 2.99))
						col = D.col(c[1]).lerp(D.col(c[2]), clampf((h - sea) * 3.0, 0, 1))
						if up > 0.7:
							col = col.lerp(D.col(c[3]), 0.5)
					if not gas and h > sea and absf(v.y) <= 0.86:
						var region = floorf(noise.get_noise_3dv(v * 2.2) * 5.0)
						col = col.lightened(region * 0.045) if region > 0 else col.darkened(-region * 0.055)
					if absf(v.y) > 0.86 and not gas:
						col = col.lerp(D.col(c[3]), 0.85)
						em = false
					if d > top:
						continue
					if pl.has("candy"):
						# Frosting spirals, confetti diamonds and pickle stripes.
						var a := atan2(v.z, v.x)
						var stripe := sin(14.0 * v.y + 4.0 * a)
						if pl.i == 1:
							stripe = cos(16 * a) * sin(21 * v.y)
						elif pl.i == 2:
							stripe = sin(9 * a + 1.5 * sin(v.y * 8))
						if stripe > 0.60:
							col = col.lerp(D.col(c[3]), 0.76)
						if D.ih(x,y,z,36) < 0.033:
							col = D.col(pt.b[(x+y+z)%6])
							em = true
					# darker blocks underneath read as cliffs/shore edges
					if d < top - cell:
						col = col.darkened(0.25)
					A[x + N * (y + N * z)] = c2i(col) | (Vox.EM if em else 0)
		meshes = Vox.mesh_grid(A, N, N, N, cell, Vector3(-half, -half, -half), 0.06)
		planet_cache[key] = meshes
	var node = Vox.mi(meshes, null, false)
	if pl.type == "lava":
		for ch in node.get_children():
			if ch.material_override == Vox.ME:
				ch.material_override = Vox.glow(0xff5a1f, 1.2)
	return node

## The star as a ball of glowing blocks: hotter spots and darker sunspots.
func voxel_star(R:float, scol:int) -> Node3D:
	var key = "star_%d" % scol
	var meshes: Array
	if planet_cache.has(key):
		meshes = planet_cache[key]
	else:
		var N = 30
		var cell = R * 2.0 / (N - 2)
		var half = N * cell / 2.0
		var nz = FastNoiseLite.new()
		nz.seed = scol % 9999
		nz.frequency = 2.2
		var base = D.col(scol)
		var A = PackedInt32Array()
		A.resize(N * N * N)
		for z in N:
			for y in N:
				for x in N:
					var p = Vector3((x + 0.5) * cell - half, (y + 0.5) * cell - half, (z + 0.5) * cell - half)
					var d = p.length()
					if d > R or d < R - cell * 2.2:
						continue
					var n = nz.get_noise_3dv(p / d)
					var c = base.lerp(Color(1, 1, 0.95), clampf(n, 0.0, 1.0) * 0.6)
					if n < -0.35:
						c = base.darkened(0.45)
					c = c * 0.55
					A[x + N * (y + N * z)] = c2i(c) | Vox.EM
		meshes = Vox.mesh_grid(A, N, N, N, cell, Vector3(-half, -half, -half), 0.08)
		planet_cache[key] = meshes
	return Vox.mi(meshes, null, false)

var station = null   # {se, pos, node}

func station_model() -> Node3D:
	var acc = Vox.Acc.new()
	var em = Vox.Acc.new()
	var R = 160.0
	# the ring
	for k in 48:
		if k in [10,11,12,13,14]: continue
		var a = k * TAU / 48.0
		acc.xf = Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * R, 0, sin(a) * R))
		acc.use_xf = true
		Vox.box(acc, Vector3(-16, -9, -10), Vector3(32, 18, 20), 0x8a94a4 if k % 2 == 0 else 0x9aa4b4)
		em.xf = acc.xf
		em.use_xf = true
		# Alternating armored bays and inset portholes around the habitat ring.
		for side in [-1,1]:
			var z: float = side * 10.16
			Vox.box(acc,Vector3(-15,-3,z-0.22),Vector3(30,5,0.44),0x1d2939)
			for j in 7:
				Vox.box(em,Vector3(-13+j*4,-1.75,z-0.26),Vector3(2.16,1.48,0.52),0x8d6a43 if (j+k)%4 else 0x314357)
			Vox.box(acc,Vector3(-16,side*7.6-0.54,-10.5),Vector3(32,1.08,21),0x495264)
			for i in 3:
				var dx: float = (i-1)*9
				Vox.box(acc,Vector3(dx-3.6,side*9.5-1,-8),Vector3(7.2,2,16),0xbab7ac if i!=1 else 0x8a684b)
		# The outer face is what pilots see on approach.
		Vox.box(acc,Vector3(15.95,-2.7,-9.7),Vector3(0.38,5.4,19.4),0x283544)
		for bay in 5:
			var z0 := -8.9+bay*3.68
			Vox.box(acc,Vector3(16.32,-1.8,z0),Vector3(0.36,3.6,2.81),0x101926)
			for row in 2:
				Vox.box(em,Vector3(16.67,-1.25+row*1.52,z0+0.21),Vector3(0.11,0.83,2.39),0x996f44 if (bay+row+k)%3 else 0x354557)
			for y in [-6.5,3.7]:
				Vox.box(acc,Vector3(15.9,y,z0-0.15),Vector3(0.86,2.81,3.1),0x846249 if bay==2 else 0x627183)
		if k % 6 == 0:
			for i in 5:
				var rise := 24.0 - 2.0*absf(i-2)
				Vox.box(acc,Vector3(-5+i*7,-rise,-7),Vector3(7,rise*2,14),0x35465a if i%2 else 0x7e858a,true)
			for i in 6:
				Vox.box(acc,Vector3(29,-14+i*5,-5.2),Vector3(2,3.8,10.4),0xb4763c if i%2 else 0x344154)
			Vox.box(em,Vector3(10,24,-1.2),Vector3(2.4,1.7,2.4),0xe8522a)
	acc.use_xf = false
	em.use_xf = false
	# spokes and hub
	for k in 4:
		if k == 1: continue
		var a2 = k * TAU / 4.0
		var d2 = Vector3(cos(a2), 0, sin(a2))
		# The aft spoke ends at the hull. Beyond -92 it would cut through
		# the promenade when both meshes are visible during docking.
		if k == 3:
			Vox.box(acc, Vector3(-10.5, -5, -141), Vector3(21, 10, 49), 0x6a7480)
			continue
		for t in range(2,6):
			var c = d2 * (30.0 + t * 20.0)
			Vox.box(acc, c - Vector3(10.5, 5, 10.5), Vector3(21, 10, 21), 0x6a7480)
	# Open collar around a 44 m aperture at z=30. Interior extends to z=-88.
	for side in [-1,1]:
		var x: float = -70 if side < 0 else 34
		for i in 6:
			var inset := i * i * 0.58
			var mx: float = x + (5 - i if side < 0 else i) * 6
			var nose := 29 - 0.72 * i * i
			Vox.box(acc, Vector3(mx, -22 + inset, -92 + inset), Vector3(6, 54 - 2 * inset, nose + 92 - inset), 0x45536b if i % 2 == 0 else 0x506584, true)
			Vox.box(acc,Vector3(mx+0.31,3,nose-0.11),Vector3(5.38,6.78,0.46),0x233341)
			for slat in 8:
				Vox.box(acc,Vector3(mx+0.58,3.42+0.778*slat,nose+0.35),Vector3(4.84,0.38,0.43),0x67778c)
			for u in [0.26,5.39]:
				Vox.box(acc,Vector3(mx+u,-4+inset*0.25,nose),Vector3(0.36,16.0-inset*0.25,0.68),0xb18b61)
			Vox.box(acc,Vector3(mx+0.13,17.5-inset*0.45,nose),Vector3(5.74,2.71,0.41),0x26354b)
			for window in 3:
				Vox.box(em,Vector3(mx+0.49+1.8*window,18.2-inset*0.45,nose+0.41),Vector3(1.37,1.21,0.19),0x6d989e)
			Vox.box(em, Vector3(mx + 1, -6 + inset * 0.35, nose), Vector3(4, 0.82, 0.42), 0xffb652)
		for z in [50,85,120,155]:
			Vox.box(em,Vector3(side*36,-9,z),Vector3(2,4,4),0x66ebff)
	Vox.box(acc,Vector3(-34,-24,-92),Vector3(68,14,121),0x4b5975,true)
	for i in 4:
		Vox.box(acc, Vector3(-34 + i * 5, 16 + 6 * i, -92 + i * 3), Vector3(68 - i * 10, 6, 121 - i * 7), 0x70819b if i % 2 == 0 else 0x39465c, true)
	Vox.box(acc,Vector3(-34,-10,-96),Vector3(68,26,4),0x39465c,true)
	# Keep the full docking clearance while stepping the fairing out from the hull.
	for side in [-1, 1]:
		for i in 4:
			var x: float = side * (23.5 + i * 3)
			var depth := 11.0 - i * 2.25
			var height := 13.0 + i * 2.9
			Vox.box(acc, Vector3(x - 1.5, -height, 28), Vector3(3, height * 2, depth), 0x273348 if i % 2 == 0 else 0x5a6983, true)
			for j in 6:
				Vox.box(em, Vector3(x - 0.62, -7.0 + j * 2.6, 28 + depth), Vector3(1.24, 0.92, 0.3), 0xffb652 if i == 0 else 0x3d839c)
		for i in 3:
			var y: float = side * (10 + i * 4)
			Vox.box(acc, Vector3(-22, y - 2, 28), Vector3(44, 4, 11 - i * 3), 0x35455f if i != 1 else 0x192738, true)
			for j in 14:
				var lamp := i == 0 and j%3 == 2
				Vox.box(em if lamp else acc,Vector3(-21+j*3,y-0.68,39-i*3),Vector3(2.65,1.36,0.4),0x7ebdcc if lamp else (0xca8a44 if j%2 else 0x172538))
	for i in 4:
		Vox.box(acc, Vector3(-9 + i * 2, 40 + i * 8, -10 + i * 2), Vector3(18 - i * 4, 8, 20 - i * 4), 0x364560, true)
		Vox.box(em, Vector3(-8 + i * 2, 44 + i * 8, 10 - i * 2), Vector3(16 - i * 4, 1, 0.4), 0xffc476)
	Vox.box(em, Vector3(-2, 40, -2), Vector3(4, 40, 4), 0xff4040)
	return Vox.mi([Vox.to_mesh(acc), Vox.to_mesh(em)], null, false)

func exit_station(st:Dictionary) -> void:
	if sys_i != int(Game.s.sys):
		build_system(int(Game.s.sys))
	var sp = station.pos if station != null else Vector3(0, 0, 20000)
	place_at(sp + Vector3(0, 0, 420), Vector3(0, 0, 1))
	speed = Game.stats().spd * 1.2
	thr = 0.4
	visible = true
	main.set_space_env()
	ship.visible = true

func planet_node(pl:Dictionary) -> Node3D:
	var n := Node3D.new()
	var R: float = pl.R
	var pt: Dictionary = D.PT[pl.type]
	if pl.has("candy"):
		pt = Game.candy_palette(pl.type, pl.candy)
	n.add_child(voxel_planet(pl, R, pt))
	if pl.type in ["core", "terran", "ocean", "ice", "jungle"]:
		var clouds := Vox.Acc.new()
		var wind := D.rng(int(pl.seed) + 113)
		for i in 65:
			var lon := wind.randf() * TAU
			var lat := wind.randf_range(-1.14, 1.14)
			for j in wind.randi_range(3, 9):
				lon += 0.053
				lat += wind.randf_range(-0.028, 0.028)
				var p := Vector3(cos(lon) * cos(lat), sin(lat), sin(lon) * cos(lat)) * R * 1.135
				Vox.box(clouds, p, Vector3.ONE * R * wind.randf_range(0.034, 0.065), 0xe5f1ff, true)
		var shell := Vox.mi([Vox.to_mesh(clouds), null], n, false)
		var flow := shell.create_tween().set_loops()
		flow.tween_property(shell, "rotation:y", TAU, 285.0).as_relative()
	var at := MeshInstance3D.new()
	var asm := SphereMesh.new()
	asm.radius = R * 1.16
	asm.height = R * 2.32
	at.mesh = asm
	at.material_override = Vox.glow_alpha(pt.sky, 0.045, 0.8)
	at.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(at)
	if pl.get("ring", false):
		# Offset belts of broken ice, batched to one mesh per ringed planet.
		var belt := Vox.Acc.new()
		var gen := D.rng(int(pl.seed) + 88)
		for i in 1350:
			var a := gen.randf() * TAU
			var dist := R * (gen.randf_range(1.38, 1.61) if i % 3 else gen.randf_range(1.72, 2.03))
			var span := R * gen.randf_range(0.012, 0.052)
			var p := Vector3(cos(a) * dist, gen.randf_range(-0.018, 0.018) * R, sin(a) * dist)
			Vox.box(belt, p, Vector3(span, span * 0.48, span), (pt.b[i % 6] if pl.has("candy") else [pt.c[1], 0xe9d6be, 0x95afc8][i % 3]), true)
		var arc := Vox.mi([Vox.to_mesh(belt), null], n, false)
		arc.rotation = Vector3(0.34, 0, 0.22)
		var turn := arc.create_tween().set_loops()
		turn.tween_property(arc, "rotation:y", TAU, 890.0).as_relative()
	# little settlement beacons
	for id in pl.st:
		var se: Dictionary = Game.st[id]
		var b := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(6, 6, 6)
		b.visibility_range_begin = 480.0
		b.mesh = bx
		var dirv = city_axis(id)
		b.position = dirv * R * 1.164
		b.material_override = Vox.glow(D.FAC[se.hub].col if se.hub != "" else 0xffd27a, 2.0)
		n.add_child(b)
	return n

# The same vector drives the physical beacon, the HUD and the descent resolver.
func city_axis(id:String) -> Vector3:
	return Vector3(D.ih(D.hs(id),1,0,0)-0.5, D.ih(D.hs(id),2,0,0)*0.6-0.3, D.ih(D.hs(id),3,0,0)-0.5).normalized()

func beacon_pos(p:Dictionary,id:String) -> Vector3:
	return p.pos + city_axis(id)*p.R*1.164

func approach_city(p:Dictionary) -> String:
	if auto and nav_city in p.d.st: return nav_city
	var best := ""
	var top := -INF
	var normal: Vector3 = (pos-p.pos).normalized()
	for id in p.d.st:
		var toward := (beacon_pos(p,id)-pos).normalized()
		var facing := city_axis(id).dot(normal)
		var alignment := fwd().dot(toward)
		var score := facing + alignment*0.68
		if alignment > 0.999 and facing > 0.0: score += 3.0
		if score > top:
			top = score
			best = id
	return best

# ------------------------------------------------------------------ entering / leaving
func place_at(p:Vector3, f:Vector3) -> void:
	descending = false
	pos = p
	bas = bfwd(f)
	speed = 0.0
	thr = 0.25
	shield = Game.stats().shield if not Game.s.is_empty() else 0.0
	ship.position = pos
	Vox.orient(ship, bas)
	cam_p = pos - f * 40.0 + bas.y * 12.0
	cam_q = Quaternion(Basis(-bas.x, bas.y, -bas.z))

func exit_planet(pl_i:int) -> void:
	if sys_i != int(Game.s.sys):
		build_system(int(Game.s.sys))
	var p: Dictionary = planets[clampi(pl_i, 0, planets.size() - 1)]
	# leave on the night side, heading away from the star
	var away: Vector3 = p.pos.normalized()
	away = (away + Vector3(randf() - 0.5, 0.2, randf() - 0.5) * 0.6).normalized()
	place_at(p.pos + away * p.R * 1.55, away)
	speed = Game.stats().spd * 1.5
	thr = 0.5
	visible = true
	main.set_space_env()
	ship.visible = true
	Sfx.music("space")

func arrive(i:int) -> void:
	build_system(i)
	var a = randf() * TAU
	var p = Vector3(cos(a), 0.1, sin(a)) * 30000.0
	place_at(p, -p.normalized())
	speed = Game.stats().spd * 2.0
	main.set_space_env()
	var sy: Dictionary = Game.gal[i]
	main.ui.toast("Arrived in %s · %s · %s" % [sy.name, D.STARS[sy.star].n, D.DANGER[sy.danger]], "g")
	# point the player at the next hop / objective
	var objs: Array = Game.objectives()
	for o in objs:
		if int(o.sys) == i and o.st != "":
			var se: Dictionary = Game.st[o.st]
			nav = int(se.pl)
			main.ui.toast("Your objective %s is on %s. Press F for autopilot." % [se.name, planets[nav].d.name], "g")
			break

func title_scene() -> void:
	Game.gen_galaxy(1234)
	build_system(0)
	main.set_space_env()
	place_at(Vector3(0, 300, 22000), Vector3(0, 0, -1))
	ship.visible = true

func title_update(dt:float) -> void:
	title_t += dt
	pos += fwd() * 60.0 * dt
	ship.position = pos
	Vox.orient(ship, bas)
	Vox.set_thrust(ship, 0.5)
	var a = title_t * 0.12
	main.cam.global_position = pos + Vector3(cos(a) * 60.0, 18.0, sin(a) * 60.0)
	main.cam.look_at(pos, Vector3.UP)
	update_sky()

func update_sky() -> void:
	stars.global_position = main.cam.global_position
	var sd = (pos - Vector3.ZERO)
	if sd.length() > 1.0:
		main.sun.global_transform = Transform3D(Basis.looking_at(sd.normalized(), Vector3.UP if absf(sd.normalized().y) < 0.95 else Vector3.RIGHT), Vector3.ZERO)

# ------------------------------------------------------------------ main update
func update(dt:float) -> void:
	var st: Dictionary = Game.stats()
	var maxs: float = st.spd * 3.0
	if warp_t > 0.0:
		update_warp(dt, maxs)
		return
	# throttle
	if main.key(KEY_W): thr = minf(1.0, thr + dt * 0.7)
	if main.key(KEY_S): thr = maxf(0.0, thr - dt * 0.9)
	if main.pad.on:
		if main.pad.rt > 0.05: thr = maxf(thr, main.pad.rt)
		if main.pad.lt > 0.05: thr = maxf(0.0, thr - dt * 1.2 * main.pad.lt)
	var boosting: bool = main.key(KEY_SHIFT) or main.held("b")
	# steering
	var sens: float = Game.cfg.get("sens", 1.0)
	var inv = -1.0 if Game.s.get("inv", false) else 1.0
	var turn: float = st.turn * 1.25
	var yaw := 0.0
	var pitch := 0.0
	var roll := 0.0
	if main.key(KEY_LEFT): yaw += 1.0
	if main.key(KEY_RIGHT): yaw -= 1.0
	if main.key(KEY_UP): pitch -= 1.0 * inv
	if main.key(KEY_DOWN): pitch += 1.0 * inv
	if main.key(KEY_D): roll += 1.0
	if main.key(KEY_A): roll -= 1.0
	if main.pad.on:
		yaw -= main.pad.lx
		roll += main.pad.lx * 0.6 + main.pad.rx
		pitch += main.pad.ly * inv
	var ang := Vector3(pitch * turn * dt, yaw * turn * dt, roll * 2.2 * dt)
	ang.y += -main.mouse.x * 0.0022 * sens
	ang.x += main.mouse.y * 0.0022 * sens * inv
	if auto and (nav >= 0 or nav == -2):
		ang = autopilot(dt, turn, ang)
	bas = bas * Basis(Vector3.RIGHT, ang.x) * Basis(Vector3.UP, ang.y) * Basis(Vector3.BACK, ang.z)
	bas = bas.orthonormalized()
	# speed
	var hostile_near = threat()
	cruise = move_toward(cruise, 8.0 if (auto and not hostile_near and nav_dist() > 6000.0) else 1.0, dt * 3.0)
	boost_k = move_toward(boost_k, 1.0 if boosting else 0.0, dt * (1.6 if boosting else 1.2))
	var want = maxf(thr, 0.7 * boost_k) * maxs * (1.0 + 3.5 * boost_k) * cruise
	speed = move_toward(speed, want, maxs * dt * (4.0 if boosting else (1.5 if want > speed else 2.0)))
	if boost_k > 0.5:
		shake = maxf(shake, 0.06 * boost_k)
	pos += fwd() * speed * dt
	if station != null:
		var local: Vector3 = pos - station.pos
		if auto and nav == -2 and local.length()<530:
			dock_station()
			return
		if local.z > 30 and local.z < 145 and absf(local.x) < 24 and absf(local.y) < 14 and fwd().z < -0.65:
			dock_station()
			return
	# keep out of planets and the star
	for p in planets:
		var d: float = pos.distance_to(p.pos)
		# Begin generating the destination while there is still room to fly.
		var normal: Vector3 = (pos-p.pos).normalized()
		var inward := -fwd().dot(normal)
		var can_land: bool = not auto or nav_city=="" or (nav_city in p.d.st and city_axis(nav_city).dot(normal)>0.93)
		var entry: float = p.R*1.25 + minf(speed*1.9,p.R*0.24)
		if not descending and can_land and not p.d.st.is_empty() and d < entry and inward > 0.12 and (not auto or nav_city!="") and speed>0.5:
			descending = true
			descend(Game.st[approach_city(p)])
			return
		if d < p.R*1.205:
			# Uninhabited worlds and grazing passes stay in orbit.
			pos = p.pos + normal*p.R*1.205
			if inward>0 and not auto:
				speed = move_toward(speed,0,maxs*dt*inward)
	if pos.length() < 3000.0:
		pos = pos.normalized() * 3000.0
		hurt(20.0 * dt)
	ship.position = pos
	Vox.orient(ship, bas)
	var inner: Node3D = ship.get_meta("inner")
	inner.rotation.z = lerpf(inner.rotation.z, clampf(-yaw * 0.35 - main.mouse.x * 0.003, -0.56, 0.56), 1.0 - exp(-dt * 5.0))
	inner.rotation.x = lerpf(inner.rotation.x, -pitch * 0.085 + boost_k * 0.045, 1.0 - exp(-dt * 6.0))
	inner.position.y = sin(main.game_t * 1.8) * 0.09 * (1.0 - boost_k)
	Vox.set_thrust(ship, clampf(speed / maxs, 0.0, 1.6) + boost_k * 1.4)
	# afterburner: a trail of hot blocks, an engine light, and a shimmer ring when it kicks in
	if boost_k > 0.15:
		trail_t -= dt
		if trail_t <= 0.0:
			trail_t = 0.025
			for f in ship.get_meta("flames"):
				if f.has_meta("core"):
					continue
				var m := MeshInstance3D.new()
				var bm := BoxMesh.new()
				var sz = randf_range(0.5, 1.1) * (1.0 + boost_k)
				bm.size = Vector3(sz, sz, sz)
				m.mesh = bm
				m.material_override = Vox.glow([0x9ee7ff, 0xffffff, 0x5ab8ff, 0xffd27a][randi() % 4], 3.0)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(m)
				m.global_position = f.global_position - fwd() * randf_range(1.0, 4.0) + Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), randf_range(-0.4, 0.4))
				fxs.append({"node": m, "life": 0.45, "max": 0.45, "size": 0.1, "grow": false})
	if boost_k > 0.05 and not boost_was:
		boost_was = true
		ring_burst()
	elif boost_k < 0.05:
		boost_was = false
	eng_light.light_energy = lerpf(eng_light.light_energy, 0.5 + boost_k * 6.0, minf(1.0, dt * 6.0))
	eng_light.global_position = pos - fwd() * 6.0
	Sfx.set_engine(0.18 + 0.2 * clampf(speed / maxs, 0, 1.0), 0.6 + 0.45 * clampf(speed / maxs, 0, 1.0) + 0.1 * boost_k)
	Sfx.set_boost(boost_k)
	# shields regen
	shield = minf(st.shield, shield + dt * 4.0)
	# weapons
	fire_cd -= dt
	flare_cd -= dt
	var firing: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if main.key(KEY_SPACE) or (main.pad.on and main.held("a")):
		firing = true
	if firing and fire_cd <= 0.0:
		fire_player(st)
	update_lock(dt)
	update_ai(dt)
	update_shots(dt)
	update_missiles(dt)
	update_crates(dt)
	update_events(dt)
	update_fx(dt)
	update_dust(dt)
	update_camera(dt, boosting)
	update_sky()
	land_check()

func nav_dist() -> float:
	if nav == -2 and station != null:
		return pos.distance_to(station.pos)
	if nav < 0 or nav >= planets.size():
		return 0.0
	return pos.distance_to(planets[nav].pos) - planets[nav].R

func autopilot(dt:float, turn:float, ang:Vector3) -> Vector3:
	if nav == -2 and station != null:
		var to2: Vector3 = station.pos + Vector3(0, 0, 380) - pos
		if to2.length() < 90.0:
			auto = false
			nav = -1
			thr = 0.1
			main.ui.toast("Arrived at %s. Press E or Y to dock." % station.se.name, "g")
			return ang
		bas = Basis(Quaternion(bas).slerp(Quaternion(bfwd(to2.normalized(), bas.y)), minf(1.0, turn * dt * 1.2)))
		thr = clampf(to2.length() / 3000.0, 0.2, 1.0)
		return ang
	var p: Dictionary = planets[nav]
	var to: Vector3 = p.pos - pos
	var dist = to.length() - p.R
	if nav_city != "" and nav_city in p.d.st:
		var axis := city_axis(nav_city)
		var radial: Vector3 = (pos-p.pos).normalized()
		var arc := radial.angle_to(axis)
		# Round the limb first. A chord straight to a far-side beacon intersects the planet.
		if arc > 0.29:
			var pole := radial.cross(axis)
			if pole.length_squared()<0.00001: pole = radial.cross(Vector3.UP)
			var direction := radial.rotated(pole.normalized(),minf(0.52,arc))
			to = p.pos+direction*p.R*1.52-pos
		else:
			to = beacon_pos(p,nav_city)-pos
		var turn_goal := bfwd(to.normalized(),bas.y)
		bas = bas.slerp(turn_goal,minf(1.0,turn*dt*1.6)).orthonormalized()
		thr = clampf(to.length()/1800.0,0.23,1.0) * clampf(bas.z.dot(to.normalized()),0.06,1.0)
		return Vector3.ZERO
	if dist < p.R * 0.5:
		auto = false
		thr = 0.15
		main.ui.toast("Arrived at %s. Press E or Y to land." % p.d.name, "g")
		return ang
	var want = bfwd(to.normalized(), bas.y)
	var q = Quaternion(bas).slerp(Quaternion(want), minf(1.0, turn * dt * 1.2))
	bas = Basis(q)
	thr = clampf(dist / 4000.0, 0.25, 1.0)
	return Vector3.ZERO

func update_camera(dt:float, boosting:bool) -> void:
	var slen: float = ship.get_meta("len")
	var back = 2.2 * slen + 14.0 + 6.0 * boost_k
	# follow in the ship's frame so the camera never falls behind at boost speed
	var want_off = -fwd() * back + bas.y * (slen * 0.5 + 4.0)
	if cam_off.length() > back * 4.0 or cam_off.length() < 1.0:
		cam_off = want_off
	cam_off = cam_off.lerp(want_off, minf(1.0, dt * 8.0))
	cam_p = pos + cam_off
	var want_q = Quaternion(Basis(-bas.x, bas.y, -bas.z))
	cam_q = cam_q.slerp(want_q, minf(1.0, dt * 7.0))
	var sh = Vector3.ZERO
	if shake > 0.0:
		shake -= dt
		sh = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * shake * 6.0
	main.cam.global_transform = Transform3D(Basis(cam_q), cam_p + sh)
	main.cam.fov = lerpf(main.cam.fov, 70.0 + 22.0 * boost_k + (cruise - 1.0) * 3.0, minf(1.0, dt * 3.0))

func update_dust(dt:float) -> void:
	var c: Vector3 = main.cam.global_position
	var mm = dust.multimesh
	var stretch = clampf(speed / 200.0, 1.0, 60.0)
	var b = bfwd(fwd(), bas.y) * Basis.from_scale(Vector3(1, 1, stretch))
	for i in dust_pos.size():
		var p: Vector3 = dust_pos[i]
		var rel = p - c
		rel = Vector3(fposmod(rel.x + 400.0, 800.0) - 400.0, fposmod(rel.y + 400.0, 800.0) - 400.0, fposmod(rel.z + 400.0, 800.0) - 400.0)
		dust_pos[i] = c + rel
		mm.set_instance_transform(i, Transform3D(b, c + rel))

## Jump cutscene: spool up (stars stretch), the hyperspace tunnel, then drop out with a flash.
const WARP_LEN := 5.0
func update_warp(dt:float, maxs:float) -> void:
	warp_t -= dt
	var el = WARP_LEN - warp_t
	if el < 1.3:
		speed = maxs * (1.0 + el * el * 20.0)
		shake = maxf(shake, el * 0.15)
		main.ui.hyper_k = 0.0
	elif warp_t > 0.9:
		main.ui.hyper_k = minf(1.0, (el - 1.3) * 2.5)
		speed = maxs * 40.0
	else:
		main.ui.hyper_k = warp_t / 0.9
	pos += fwd() * speed * dt
	ship.position = pos
	Vox.set_thrust(ship, 3.0)
	update_dust(dt)
	update_camera(dt, true)
	main.cam.fov = lerpf(70.0,94.0,minf(smoothstep(0,1.5,el),smoothstep(0,1,warp_t)))
	update_sky()
	if warp_t <= 0.9 and warp_to >= 0:
		var to = warp_to
		warp_to = -1
		arrive(to)
		cam_off = Vector3.ZERO
		update_camera(0.0,false)
		update_sky()
		main.ui.flash(Color(0.8, 0.95, 1.0), 0.2)
		Sfx.play("boom", 0.4)
		speed = maxs * 6.0
	if warp_t <= 0.0:
		warp_t = 0.0
		main.ui.hyper_k = 0.0
		main.cam.fov = 70.0

# ------------------------------------------------------------------ player actions
func action(a:String) -> void:
	match a:
		"use", "space":
			if a == "use" and ev != null and ev.near and not ev.done:
				open_event()
			elif a == "use" and near_station:
				dock_station()
			elif a == "use" and land_pl < 0 and Game.ship().get("walk", false) and not threat():
				main.enter_interior({"id": "deck", "name": Game.ship().n, "kind": "deck", "pt": "station", "seed": 5, "sys": sys_i, "pl": 0, "hub": "", "shops": {}})
			elif a == "use":
				land_request()
		"auto": toggle_auto()
		"missile": fire_missile()
		"q": pop_flares()
		"target": cycle_target()
		"fire": pass

func toggle_auto() -> void:
	if nav == -2 and station != null:
		auto = not auto
		main.ui.toast(("Autopilot · "+station.se.name) if auto else "Autopilot off","g")
		return
	if nav < 0:
		# pick the planet of the first objective in this system, else the nearest with a settlement
		for o in Game.objectives():
			if int(o.sys) == sys_i and o.st != "":
				nav = int(Game.st[o.st].pl)
		if nav < 0:
			var best = 1e12
			for k in planets.size():
				if planets[k].d.st.size() > 0:
					var d: float = pos.distance_to(planets[k].pos)
					if d < best:
						best = d
						nav = k
	if nav < 0:
		main.ui.toast("Nothing to fly to. Open the System map (N) to pick a destination.", "w")
		return
	auto = not auto
	main.ui.toast(("Autopilot: heading to " + planets[nav].d.name) if auto else "Autopilot off", "g")

func set_nav(k:int, city_id:String = "") -> void:
	nav_city = city_id
	nav = k
	auto = true
	if k == -2:
		main.ui.toast("Autopilot: heading to " + station.se.name, "g")
		return
	main.ui.toast("Autopilot · " + (Game.st[city_id].name if city_id != "" else planets[k].d.name), "g")

func fire_player(st:Dictionary) -> void:
	fire_cd = 0.16
	var guns: int = st.guns
	var slen: float = ship.get_meta("len")
	var spread = 2.5 + guns
	var off = Vector3((gun_i % 2 * 2 - 1) * spread * (0.5 if guns == 1 else 1.0), -0.5, slen * 0.35)
	gun_i += 1
	var o = pos + bas * off
	var dir = fwd()
	# gentle aim assist toward the lead point of the target
	if main.use_pad and target != null and enemies.has(target):
		var to: Vector3 = target.pos - pos
		var t = to.length() / 1600.0
		var lead: Vector3 = target.pos + target.vel * t
		var ld = (lead - o).normalized()
		if ld.dot(dir) > cos(deg_to_rad(7.0)):
			dir = ld
	spawn_shot(o, dir * 1600.0 + fwd() * speed, "p", st.dmg, 0x6ff0ff)
	if Net.active:
		Net.p_shot.rpc(sys_i, o, dir * 1600.0 + fwd() * speed)
	Sfx.play("laser", 0.7)

func spawn_shot(o:Vector3, v:Vector3, by:String, dmg:float, c:int) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.5, 14.0)
	m.mesh = bm
	m.material_override = Vox.glow(c, 3.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	m.global_transform = Transform3D(bfwd(v.normalized()), o)
	shots.append({"node": m, "pos": o, "vel": v, "life": 1.6, "owner": by, "dmg": dmg})

func cycle_target() -> void:
	if enemies.is_empty():
		target = null
		return
	var list = enemies.duplicate()
	var _ln1 = func(a, b): return pos.distance_to(a.pos) < pos.distance_to(b.pos)
	list.sort_custom(_ln1)
	var i: int = list.find(target)
	target = list[(i + 1) % list.size()]
	lock_k = 0.0
	Sfx.play("tick")

func update_lock(dt:float) -> void:
	if target != null and not enemies.has(target):
		target = null
	if target == null:
		# auto-pick the nearest hostile
		var best := 4000.0
		for e in enemies:
			if e.hostile:
				var d: float = pos.distance_to(e.pos)
				if d < best:
					best = d
					target = e
	if target == null:
		lock_k = 0.0
		return
	var to: Vector3 = target.pos - pos
	var ok = to.length() < 3500.0 and to.normalized().dot(fwd()) > cos(deg_to_rad(16.0))
	var pk = lock_k
	lock_k = clampf(lock_k + (dt / 1.2 if ok else -dt), 0.0, 1.0)
	if lock_k >= 1.0 and pk < 1.0:
		Sfx.play("lock")

func fire_missile() -> void:
	if Game.s.mis <= 0:
		main.ui.toast("No missiles. Restock at any Fuel & repair.", "w")
		return
	if target == null or lock_k < 1.0:
		main.ui.toast("Keep a target in front of you until it locks on.", "w")
		return
	Game.s.mis -= 1
	launch_missile(pos + bas * Vector3(0, -2, 4), bas, target, "p")
	if Net.active:
		Net.p_missile.rpc(sys_i, pos + bas * Vector3(0, -2, 4), bas, str(target.eid))

## owner: "p" mine, "e" an AI ship's (aimed at pilot tgt_peer; 0 means me), "r" another pilot's (just for show).
func launch_missile(o:Vector3, b:Basis, tgt, by:String, tgt_peer:int = 0) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 1.2, 5.0)
	m.mesh = bm
	m.material_override = Vox.glow(0xffffff if by == "p" else 0xff5040, 2.0)
	root.add_child(m)
	var mine: bool = by == "e" and (tgt_peer == 0 or tgt_peer == Net.my_id())
	missiles.append({"node": m, "pos": o, "vel": b.z * (speed + 200.0), "life": 9.0, "owner": by, "target": tgt, "decoy": null, "at_me": mine, "tp": tgt_peer})
	if o.distance_to(pos) < 3000.0:
		Sfx.play("missile")
	if mine:
		main.ui.toast("Missile incoming! Pop flares: Q, RB or D-pad down.", "b")

func remote_missile(o:Vector3, b:Basis, eid:String) -> void:
	launch_missile(o, b, find_enemy(eid), "r")

func pop_flares() -> void:
	if flare_cd > 0.0:
		return
	if Game.s.flr <= 0:
		main.ui.toast("No flares left. Restock at any Fuel & repair.", "w")
		return
	Game.s.flr -= 1
	flare_cd = 1.1
	var made := []
	for i in 6:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(5, 5, 5)
		m.mesh = bm
		m.material_override = Vox.glow(0xfff0b0, 4.0)
		root.add_child(m)
		var side = (1.0 if i % 2 == 1 else -1.0) * randf_range(120, 280)
		var v = fwd() * speed * 0.35 + bas.x * side - bas.y * randf_range(80, 260) - fwd() * randf_range(150, 250)
		var f = {"node": m, "pos": pos - fwd() * 10.0, "vel": v, "life": 2.6}
		flares.append(f)
		made.append(f)
	var n := 0
	for ms in missiles:
		if ms.owner == "e" and ms.at_me and ms.decoy == null and ms.pos.distance_to(pos) < 3200.0 and randf() < 0.88:
			ms.decoy = made[randi() % made.size()]
			n += 1
	Sfx.play("flare")
	main.ui.toast("Flares! %d missile%s fooled." % [n, "" if n == 1 else "s"] if n > 0 else "Flares!", "g")

func hurt(n:float) -> void:
	n *= Game.diff_in()
	if Game.cheat("god"):
		n = 0.0
	shake = 0.35
	if shield > 0.0:
		var a = minf(shield, n)
		shield -= a
		n -= a
	if n > 0.0:
		Game.s.hull = float(Game.s.hull) - n
		main.ui.flash_hit()
		Sfx.play("shiphurt", 0.6)
	if float(Game.s.hull) <= 0.0:
		Game.s.hull = 0
		boom(pos, 40.0)
		ship.visible = false
		main.die("Your ship was destroyed.")

func update_dead(dt:float) -> void:
	update_fx(dt)

# ------------------------------------------------------------------ AI ships
# In co-op, one pilot per system runs these ships (Net.space_auth) and the others mirror
# them from snapshots. Every ship has an id ("eid") so hits and kills can be matched up.
var eid_n := 0
var was_auth := true

## Ships that jobs need. Runs for every pilot: the spawn goes to whoever runs this system.
func quest_spawns() -> void:
	var q = Game.s.quest
	if q != null and q.t in ["pirates", "raid"] and q.state == "go" and int(q.tsys) == sys_i and not quest_spawned:
		quest_spawned = true
		if q.t == "pirates":
			spawn_ship("pirate", true, q.target)
			spawn_ship("pirate", false)
			spawn_ship("pirate", false)
			main.ui.toast("%s is here! Their ship is marked in gold." % q.target, "b")
		else:
			spawn_ship("freighter", true, q.target)
			spawn_ship("escort", false)
			spawn_ship("escort", false)
			main.ui.toast("The freighter is here, with a hired escort. Its ship is marked in gold.", "b")

func spawner(dt:float) -> void:
	spawn_t -= dt
	var sy: Dictionary = Game.gal[sys_i]
	if spawn_t > 0.0 or enemies.size() >= 7 + 2 * Net.others_in(sys_i).size():
		return
	spawn_t = randf_range(25, 45) - sy.danger * 5
	var d: int = sy.danger
	var r = randf()
	if Game.bounty_total() > 0 and d <= 1 and r < 0.4:
		for i in 2:
			spawn_ship("police", false)
		main.ui.toast("Police patrol inbound. They know about your bounty!", "b")
	elif r < 0.12 + d * 0.22:
		var n = 1 + randi() % (1 + d + Net.others_in(sys_i).size())
		for i in n:
			spawn_ship("pirate", false)
		main.ui.toast("Pirates! %d hostile ship%s inbound." % [n, "s" if n > 1 else ""], "b")
	else:
		spawn_ship("trader", false)

## The voxel design behind a model key ["pir"|"pol"|"ship", index].
static func model_v(mk:Array) -> Dictionary:
	match str(mk[0]):
		"pir": return D.PIRV[clampi(int(mk[1]), 0, D.PIRV.size() - 1)]
		"pol": return D.POLV
	return D.SHIPS[clampi(int(mk[1]), 0, D.SHIPS.size() - 1)].v

## Spawn an AI ship near `near` (default: me). quest ships remember who they belong to (qo).
func spawn_ship(kind:String, quest:bool, name_s:String = "", near = null, qo:int = -1) -> void:
	if near == null:
		near = pos
	if qo < 0:
		qo = Net.my_id()
	if not Net.space_auth(sys_i):
		Net.req_spawn.rpc_id(Net.space_auth_id(sys_i), sys_i, kind, quest, name_s, near)
		return
	var mk: Array
	var hp := 60.0
	var nm := ""
	match kind:
		"pirate":
			mk = ["pir", randi() % D.PIRV.size()]
			hp = 50.0 + Game.gal[sys_i].danger * 15.0
			nm = "Pirate " + D.nm(D.rng(randi()), 2, 2)
		"police":
			mk = ["pol", 0]
			hp = 90.0
			nm = "Patrol " + str(randi() % 90 + 10)
		"escort":
			# private guns hired by the freighter's owner, not the law: shooting them isn't a crime
			mk = ["ship", randi() % D.SHIPS.size()]
			hp = 80.0
			nm = "Escort " + D.nm(D.rng(randi()), 2, 2)
		"freighter":
			mk = ["ship", 12]
			hp = 260.0
			nm = name_s
		_:
			mk = ["ship", randi() % D.SHIPS.size()]
			hp = 70.0
			nm = "Trader " + D.nm(D.rng(randi()), 2, 2)
	if quest and name_s != "":
		nm = name_s
		hp *= 1.8
	var a = randf() * TAU
	var p: Vector3 = near + Vector3(cos(a), randf_range(-0.3, 0.3), sin(a)).normalized() * randf_range(3000, 4500)
	var hostile = kind in ["pirate", "escort"] or (kind == "police" and Game.bounty_total() > 0)
	eid_n += 1
	make_enemy({"eid": "%d_%d" % [Net.my_id(), eid_n], "mk": mk, "pos": p, "bas": bfwd(near - p), "hp": hp, "max": hp, "sh": hp * 0.4, "kind": kind,
		"hostile": hostile, "name": nm, "spd": 200.0 + randf() * 90.0 if kind != "freighter" else 110.0,
		"turn": 1.4 if kind != "freighter" else 0.5, "quest": quest, "qo": qo})

## Build an AI ship from a description (a fresh spawn, a snapshot entry or a handed-over ship).
func make_enemy(i:Dictionary) -> Dictionary:
	var node = Vox.ship(model_v(i.mk), 1.5)
	root.add_child(node)
	var e = {"node": node, "eid": str(i.eid), "mk": i.mk, "pos": i.pos, "vel": i.get("vel", Vector3.ZERO), "bas": i.bas, "hp": float(i.hp), "max": float(i.max),
		"sh": float(i.sh), "kind": str(i.kind), "hostile": bool(i.hostile), "name": str(i.name), "cd": randf_range(1.0, 2.5), "spd": float(i.spd),
		"turn": float(i.turn), "ai_t": 0.0, "evade": Vector3.ZERO, "quest": bool(i.quest), "qo": int(i.qo), "mcd": randf_range(12, 20),
		"goal": randi() % maxi(1, planets.size()), "hit": false, "chase": Net.my_id(), "tpos": i.pos}
	node.position = e.pos
	Vox.orient(node, e.bas)
	enemies.append(e)
	return e

func enemy_info(e:Dictionary) -> Dictionary:
	return {"eid": e.eid, "mk": e.mk, "pos": e.pos, "vel": e.vel, "bas": e.bas, "hp": e.hp, "max": e.max, "sh": e.sh, "kind": e.kind,
		"hostile": e.hostile, "name": e.name, "spd": e.spd, "turn": e.turn, "quest": e.quest, "qo": e.qo}

func find_enemy(eid:String):
	for e in enemies:
		if e.eid == eid:
			return e
	return null

## The pilots an AI ship can chase in this system: [id, position, velocity].
func pilots() -> Array:
	var out := []
	if main.mode == "space":
		out.append([Net.my_id(), pos, fwd() * speed])
	for id in Net.others_in(sys_i):
		out.append([int(id), Net.remote_ship_pos(id), Net.remote_ship_vel(id)])
	return out

func nearest_pilot(p:Vector3, list:Array) -> Array:
	var best = null
	var bd := 1e12
	for pl in list:
		var d: float = p.distance_to(pl[1])
		if d < bd:
			bd = d
			best = pl
	return best if best != null else [Net.my_id(), pos, Vector3.ZERO]

## Run AI (if this system is mine) or follow the snapshots (if someone else runs it).
func update_ai(dt:float) -> void:
	var auth := Net.space_auth(sys_i)
	if was_auth and not auth:
		# someone with a lower id arrived: give them our ships
		handoff()
	was_auth = auth
	quest_spawns()
	if auth:
		update_enemies(dt)
		check_disengage()
		spawner(dt)
	else:
		update_mirrors(dt)

func update_enemies(dt:float) -> void:
	var dead := []
	var plist := pilots()
	for e in enemies:
		var tgt: Array = nearest_pilot(e.pos, plist)
		var tp: Vector3 = tgt[1]
		var tv: Vector3 = tgt[2]
		e.chase = tgt[0]
		var to: Vector3 = tp - e.pos
		var dist = to.length()
		var want_dir: Vector3
		var spd: float = e.spd
		if e.hostile and plist.size() > 0:
			var lead: Vector3 = tp + tv * (dist / 1500.0)
			want_dir = (lead - e.pos).normalized()
			e.ai_t -= dt
			if dist < 260.0 and e.ai_t <= 0.0:
				e.ai_t = randf_range(1.2, 2.2)
				e.evade = (Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 2.0 - to.normalized()).normalized()
			if e.ai_t > 0.0:
				want_dir = e.evade
			spd = e.spd * (1.15 if dist > 800.0 else 0.85)
			e.cd -= dt
			var aim: Vector3 = e.bas.z
			if e.cd <= 0.0 and dist < 1900.0 and aim.dot(to.normalized()) > cos(deg_to_rad(9.0)):
				e.cd = randf_range(0.5, 1.1)
				var o: Vector3 = e.pos + aim * 8.0
				var v: Vector3 = aim * 1300.0 + e.vel
				var dmg: float = 6.0 + Game.gal[sys_i].danger * 1.5
				spawn_shot(o, v, "e", dmg, 0xff5040)
				if Net.active:
					Net.e_shot.rpc(sys_i, o, v, dmg)
				if pos.distance_to(e.pos) < 1200.0:
					Sfx.play("elaser", 0.4)
			e.mcd -= dt
			if e.kind == "pirate" and e.mcd <= 0.0 and dist < 2600.0 and dist > 500.0:
				e.mcd = randf_range(12, 20)
				launch_missile(e.pos, e.bas, null, "e", int(e.chase))
				if Net.active:
					Net.e_missile.rpc(sys_i, e.pos, e.bas, int(e.chase))
		else:
			var gp: Vector3 = planets[e.goal].pos if planets.size() > 0 else Vector3.ZERO
			want_dir = (gp - e.pos).normalized()
			spd = e.spd * 0.6
			if e.pos.distance_to(gp) < planets[e.goal].R * 1.3 if planets.size() > 0 else false:
				dead.append(e)
				continue
		var wb = bfwd(want_dir, e.bas.y)
		e.bas = Basis(Quaternion(e.bas).slerp(Quaternion(wb), minf(1.0, e.turn * dt)))
		e.vel = e.bas.z * spd
		e.pos += e.vel * dt
		e.node.position = e.pos
		Vox.orient(e.node, e.bas)
		Vox.set_thrust(e.node, 0.7)
		if dist > 16000.0:
			dead.append(e)
	for e in dead:
		if is_instance_valid(e.node):
			e.node.queue_free()
		enemies.erase(e)

## Mirrored ships glide toward where the system's runner last said they were.
func update_mirrors(dt:float) -> void:
	var k := 1.0 - exp(-dt * 8.0)
	for e in enemies:
		e.tpos += e.vel * dt
		e.pos = e.pos.lerp(e.tpos, k) if e.pos.distance_to(e.tpos) < 600.0 else e.tpos
		e.node.position = e.pos
		Vox.orient(e.node, e.bas)
		Vox.set_thrust(e.node, 0.7)

# ---- co-op sync
func snapshot() -> Array:
	var out := []
	for e in enemies:
		out.append([e.eid, e.mk, e.name, e.kind, e.pos, Quaternion(e.bas), e.vel, e.hp, e.max, e.sh, e.hostile, e.quest, e.qo, e.spd, e.turn])
	return out

func apply_snapshot(list:Array) -> void:
	var seen := {}
	for a in list:
		var eid := str(a[0])
		seen[eid] = true
		var e = find_enemy(eid)
		if e == null:
			e = make_enemy({"eid": eid, "mk": a[1], "name": a[2], "kind": a[3], "pos": a[4], "bas": Basis(a[5]), "vel": a[6], "hp": a[7], "max": a[8],
				"sh": a[9], "hostile": a[10], "quest": a[11], "qo": a[12], "spd": a[13], "turn": a[14]})
		e.tpos = a[4]
		e.bas = Basis(a[5])
		e.vel = a[6]
		e.hp = float(a[7])
		e.sh = float(a[9])
		e.hostile = bool(a[10])
	for e in enemies.duplicate():
		if not seen.has(e.eid):
			if is_instance_valid(e.node):
				e.node.queue_free()
			enemies.erase(e)
			if target == e:
				target = null

## Give our ships to whoever runs this system next, then forget them.
func handoff() -> void:
	if not Net.active or enemies.is_empty():
		return
	var to := Net.space_auth_id(sys_i, false)
	if to >= (1 << 30) or to == Net.my_id():
		return
	var list := []
	for e in enemies:
		list.append(enemy_info(e))
	Net.adopt.rpc_id(to, sys_i, list)
	for e in enemies:
		if is_instance_valid(e.node):
			e.node.queue_free()
	enemies.clear()
	target = null

func adopt(list:Array) -> void:
	for i in list:
		if find_enemy(str(i.eid)) == null:
			make_enemy(i)

func remote_hit(eid:String, dmg:float, by:int) -> void:
	if not Net.space_auth(sys_i):
		return
	var e = find_enemy(eid)
	if e != null:
		apply_damage(e, dmg, by)

func remote_kill(eid:String, by:int, info:Dictionary) -> void:
	var e = find_enemy(eid)
	if e != null:
		if is_instance_valid(e.node):
			e.node.queue_free()
		enemies.erase(e)
		if target == e:
			target = null
	boom(info.pos, 30.0)
	if by == Net.my_id():
		rewards(info)
	elif by > 0:
		main.ui.toast("%s destroyed %s." % [Net.pname(by), str(info.name)], "g")
	if bool(info.quest) and int(info.qo) == Net.my_id() and Game.s.quest != null:
		Game.finish_quest(true)
	Game.changed.emit()

## I hit a ship. The karma and crime consequences are mine; the damage is applied by whoever runs the system.
func damage_enemy(e:Dictionary, n:float) -> void:
	if not e.hostile and not e.hit:
		e.hit = true
		if e.kind == "trader":
			Game.karma(-3, "attacked a peaceful ship")
		elif e.kind == "police":
			Game.karma(-5, "fired on the police")
			Game.crime("fired on the police", 1)
		main.ui.toast("%s is fighting back!" % e.name, "b")
	if Net.space_auth(sys_i):
		apply_damage(e, n, Net.my_id())
	else:
		e.hostile = true
		Net.e_hit.rpc_id(Net.space_auth_id(sys_i), sys_i, str(e.eid), n)

func apply_damage(e:Dictionary, n:float, by:int) -> void:
	if e.sh > 0.0:
		var a = minf(e.sh, n)
		e.sh -= a
		n -= a
	e.hp -= n
	e.hostile = true
	if e.hp <= 0.0:
		kill_enemy(e, by)

func kill_enemy(e:Dictionary, by:int = -1) -> void:
	if by < 0:
		by = Net.my_id()
	if is_instance_valid(e.node):
		e.node.queue_free()
	enemies.erase(e)
	if target == e:
		target = null
	var info := {"pos": e.pos, "kind": e.kind, "quest": e.quest, "qo": e.qo, "name": e.name}
	if Net.active:
		Net.e_kill.rpc(sys_i, str(e.eid), by, info)
	remote_kill(str(e.eid), by, info)

## Bounty, loot and karma for the pilot who made the kill.
func rewards(info:Dictionary) -> void:
	Game.s.kills = int(Game.s.get("kills", 0)) + 1
	var p: Vector3 = info.pos
	match str(info.kind):
		"pirate":
			var b = randi_range(150, 400)
			Game.s.credits += b
			main.ui.toast("Pirate destroyed. Bounty paid: %s" % D.cr(b), "g")
			if randf() < 0.4:
				drop_crate(p, D.GOODS[randi() % D.GOODS.size()].id, randi_range(1, 4))
		"trader", "freighter":
			if not bool(info.quest):
				Game.karma(-8, "destroyed a trader")
			for i in (4 if info.kind == "freighter" else 2):
				drop_crate(p + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 40.0, D.GOODS[randi() % D.GOODS.size()].id, randi_range(2, 6))
		"police":
			Game.karma(-10, "destroyed a police ship")

func threat() -> bool:
	for e in enemies:
		if e.hostile and e.pos.distance_to(pos) < 3000.0:
			return true
	return false

## Hostiles that fall far behind every pilot give up the chase and leave.
func check_disengage() -> void:
	var plist := pilots()
	for e in enemies.duplicate():
		var d: float = e.pos.distance_to(nearest_pilot(e.pos, plist)[1])
		if e.hostile and not e.get("quest", false) and d > 9000.0:
			e.hostile = false
			e.leaving = true
			main.ui.toast("%s lost track of you." % e.name, "g")
		if e.get("leaving", false) and d > 16000.0:
			if is_instance_valid(e.node):
				e.node.queue_free()
			enemies.erase(e)

# ------------------------------------------------------------------ projectiles
func update_shots(dt:float) -> void:
	var gone := []
	for s in shots:
		s.life -= dt
		s.pos += s.vel * dt
		s.node.position = s.pos
		var hit := false
		if s.owner == "p" or s.owner == "r":
			for e in enemies:
				var r: float = e.node.get_meta("len") * 0.55 + 4.0
				if s.pos.distance_to(e.pos) < r:
					if s.owner == "p":
						damage_enemy(e, s.dmg)
					spark(s.pos)
					hit = true
					break
		else:
			if main.mode == "space" and s.pos.distance_to(pos) < ship.get_meta("len") * 0.55 + 3.0:
				hurt(s.dmg)
				spark(s.pos)
				hit = true
		if hit or s.life <= 0.0:
			gone.append(s)
	for s in gone:
		s.node.queue_free()
		shots.erase(s)

func update_missiles(dt:float) -> void:
	var gone := []
	mis_warn_t -= dt
	for m in missiles:
		m.life -= dt
		var tp = null
		if m.owner == "p" or m.owner == "r":
			if m.target != null and enemies.has(m.target):
				tp = m.target.pos
		elif m.decoy != null:
			if m.decoy.life > 0.0:
				tp = m.decoy.pos
			else:
				m.life = minf(m.life, 1.0)
		elif not m.at_me:
			tp = Net.remote_ship_pos(int(m.tp))
		elif main.mode == "space":
			tp = pos
			if mis_warn_t <= 0.0:
				mis_warn_t = 0.55
				Sfx.play("warn", 0.7)
		var v: Vector3 = m.vel
		if tp != null:
			var want: Vector3 = (tp - m.pos).normalized() * 950.0
			v = v.lerp(want, minf(1.0, dt * 2.2))
		m.vel = v
		m.pos += v * dt
		m.node.global_transform = Transform3D(bfwd(v.normalized()), m.pos)
		var hit := false
		if m.owner == "p" or m.owner == "r":
			for e in enemies:
				if m.pos.distance_to(e.pos) < e.node.get_meta("len") * 0.6 + 8.0:
					if m.owner == "p":
						damage_enemy(e, 70.0)
					boom(m.pos, 15.0)
					hit = true
					break
		elif m.decoy != null:
			if m.decoy.life > 0.0 and m.pos.distance_to(m.decoy.pos) < 30.0:
				boom(m.pos, 12.0)
				Sfx.play("decoy")
				hit = true
		elif not m.at_me:
			if tp != null and m.pos.distance_to(tp) < 20.0:
				boom(m.pos, 14.0)
				hit = true
		elif main.mode == "space" and m.pos.distance_to(pos) < 20.0:
			hurt(18.0)
			boom(m.pos, 14.0)
			hit = true
		if hit or m.life <= 0.0:
			gone.append(m)
	for m in gone:
		m.node.queue_free()
		missiles.erase(m)
	var fg := []
	for f in flares:
		f.life -= dt
		f.vel *= 1.0 - dt * 0.6
		f.pos += f.vel * dt
		f.node.position = f.pos
		f.node.scale = Vector3.ONE * (0.8 + sin(f.life * 40.0) * 0.3)
		if f.life <= 0.0:
			fg.append(f)
	for f in fg:
		f.node.queue_free()
		flares.erase(f)

func drop_crate(p:Vector3, gid:String, qty:int) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(8, 8, 8)
	m.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = D.col(D.good_by_id(gid).c)
	mat.emission_enabled = true
	mat.emission = D.col(D.good_by_id(gid).c) * 0.6
	m.material_override = mat
	root.add_child(m)
	m.position = p
	crates.append({"node": m, "pos": p, "good": gid, "qty": qty, "life": 90.0})

func update_crates(dt:float) -> void:
	var gone := []
	for c in crates:
		c.life -= dt
		c.node.rotation += Vector3(0.7, 1.1, 0.3) * dt
		if c.pos.distance_to(pos) < 30.0:
			var space_left: int = Game.stats().cargo - Game.cargo_used()
			var n = mini(space_left, int(c.qty))
			if n > 0:
				Game.s.cargo[c.good] = int(Game.s.cargo.get(c.good, 0)) + n
				main.ui.toast("Scooped %d %s" % [n, D.good_by_id(c.good).n], "g")
				Sfx.play("coin")
			else:
				main.ui.toast("Cargo hold full!", "w")
			gone.append(c)
		elif c.life <= 0.0:
			gone.append(c)
	for c in gone:
		c.node.queue_free()
		crates.erase(c)

# ------------------------------------------------------------------ effects
func boom(p:Vector3, size:float) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 12
	sm.rings = 6
	m.mesh = sm
	m.material_override = Vox.glow_alpha(0xffa040, 0.9, 3.0)
	root.add_child(m)
	m.position = p
	fxs.append({"node": m, "life": 0.7, "max": 0.7, "size": size})
	Sfx.play("boom", clampf(size / 30.0, 0.4, 1.0))
	if p.distance_to(pos) < 600.0:
		shake = 0.5

func spark(p:Vector3) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3, 3, 3)
	m.mesh = bm
	m.material_override = Vox.glow(0xffe0a0, 3.0)
	root.add_child(m)
	m.position = p
	fxs.append({"node": m, "life": 0.18, "max": 0.18, "size": 2.0})

func update_fx(dt:float) -> void:
	var gone := []
	for f in fxs:
		f.life -= dt
		var k: float = 1.0 - f.life / f.max
		f.node.scale = Vector3.ONE * (0.3 + k) * f.size
		if f.life <= 0.0:
			gone.append(f)
	for f in gone:
		f.node.queue_free()
		fxs.erase(f)

# ------------------------------------------------------------------ landing & jumping
var near_station := false
var descending := false
var nav_city := ""
var trail_t := 0.0
var boost_was := false
var eng_light: OmniLight3D

func ring_burst() -> void:
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.0
	tm.outer_radius = 2.6
	m.mesh = tm
	m.material_override = Vox.glow(0xbff4ff, 2.5)
	root.add_child(m)
	m.global_transform = Transform3D(bfwd(fwd()) * Basis(Vector3.RIGHT, PI / 2), pos - fwd() * 4.0)
	fxs.append({"node": m, "life": 0.35, "max": 0.35, "size": 6.0, "grow": true})
	Sfx.play("missile", 0.35)
func land_check() -> void:
	land_pl = -1
	near_station = station != null and pos.distance_to(station.pos) < 700.0
	for k in planets.size():
		var p: Dictionary = planets[k]
		if p.d.st.size() == 0:
			continue
		if pos.distance_to(p.pos) < p.R * 1.6:
			land_pl = k
	if near_station:
		main.ui.prompt("E / Y: Dock with %s" % station.se.name)
	elif land_pl >= 0:
		main.ui.prompt("E / Y: Choose landing   ·   " + Game.st[approach_city(planets[land_pl])].name)
	elif ev != null and ev.near and not ev.done:
		main.ui.prompt("E / Y: Respond to the signal")
	elif Game.ship().get("walk", false) and not threat():
		main.ui.prompt("E / Y: Leave the helm", true)

## Docking hands the live chase camera to the bay approach.
func dock_station() -> void:
	if main.streaming: return
	auto = false
	var st2: Dictionary = station.se
	main.ui.toast("Docking clearance granted. Welcome to %s." % st2.name, "g")
	Sfx.play("door")
	main.enter_settlement(st2, "dock")

func land_request() -> void:
	if land_pl < 0:
		if nav >= 0 and nav < planets.size():
			main.ui.toast("Fly closer to %s to land (or press F for autopilot)." % planets[nav].d.name, "w")
		return
	var list: Array = planets[land_pl].d.st
	if list.size() == 1:
		descend(Game.st[list[0]])
	else:
		var opts := []
		for id in list:
			var se: Dictionary = Game.st[id]
			var cb = func(): descend(se)
			opts.append({"t": se.name, "sub": se.kind.capitalize() + ((" · " + D.FAC[se.hub].n) if se.hub != "" else ""), "fn": cb})
		main.ui.choice("Where to land?", "There is more than one settlement on %s." % planets[land_pl].d.name, opts)

func descend(se:Dictionary) -> void:
	if main.streaming: return
	auto = false
	descending = true
	main.enter_settlement(se, "surf")

func can_jump(to:int) -> String:
	if main.mode != "space":
		return "You can only jump from space. Take off first."
	if to == sys_i:
		return "You're already here."
	var d = Game.dist_ly(sys_i, to)
	var cost = int(ceil(d / 5.0))
	if d > Game.jump_range():
		return "Out of range. Upgrade your fuel tanks or hop through a closer system."
	if Game.s.fuel < cost and not Game.cheat("jumps"):
		return "Not enough fuel (%d needed). Refuel at any Fuel & repair." % cost
	if threat():
		return "Can't jump with hostiles nearby."
	return ""

func jump(to:int) -> void:
	var why = can_jump(to)
	if why != "":
		main.ui.toast(why, "w")
		return
	if not Game.cheat("jumps"):
		Game.s.fuel -= int(ceil(Game.dist_ly(sys_i, to) / 5.0))
	warp_to = to
	warp_t = WARP_LEN
	auto = false
	Sfx.play("warp")
	main.ui.close_all()
	main.ui.toast("Jumping to %s..." % Game.gal[to].name, "g")

# ------------------------------------------------------------------ random events
func update_events(dt:float) -> void:
	if ev == null:
		ev_t -= dt
		if ev_t <= 0.0:
			ev_t = randf_range(70, 150)
			if randf() < 0.6 and not threat():
				spawn_event()
		return
	var d: float = ev.pos.distance_to(pos)
	ev.node.rotation.y += dt * 0.15
	if ev.k == "anomaly":
		ev.node.scale = Vector3.ONE * (26.0 + sin(main.game_t * 3.0) * 6.0)
	if d > 14000.0 or (ev.done and d > 2500.0):
		ev.node.queue_free()
		ev = null
		return
	ev.near = (not ev.done) and d < 320.0
	if ev.near and not ev.told:
		ev.told = true
		main.ui.toast("%s: press E or Y to respond" % ev.title, "g")
	if not ev.near:
		ev.told = false

func cheat_freighter() -> void:
	if main.mode != "space":
		main.ui.toast("Fly into space first.", "w")
		return
	if ev != null and is_instance_valid(ev.node):
		ev.node.queue_free()
	ev = null
	spawn_event("freighter")

func spawn_event(force:String = "") -> void:
	var kinds = ["freighter", "freighter", "pod", "hulk", "hulk", "trap", "merchant", "merchant", "anomaly"]
	var k: String = kinds[randi() % kinds.size()] if force == "" else force
	var a = randf() * TAU
	var d = randf_range(2600, 4400)
	var p = pos + Vector3(cos(a) * d, randf_range(-250, 250), sin(a) * d)
	var node: Node3D
	if k == "pod":
		node = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(8, 8, 14)
		node.mesh = bm
		node.material_override = Vox.tint(0xe8e8e8)
	elif k == "anomaly":
		node = MeshInstance3D.new()
		var bm2 := BoxMesh.new()
		bm2.size = Vector3.ONE
		node.mesh = bm2
		node.material_override = Vox.glow_alpha(0x9ff6ff, 0.75, 2.0)
	else:
		node = Vox.ship(D.SHIPS[randi() % D.SHIPS.size()].v, 1.5 * (1.4 if k == "merchant" else 1.0))
	root.add_child(node)
	node.position = p
	var r = D.rng(randi())
	var titles = {"freighter": "Distress signal", "trap": "Distress signal", "pod": "Escape pod", "hulk": "Derelict hulk", "merchant": "Traveling merchant", "anomaly": "Strange signal"}
	ev = {"k": k, "node": node, "pos": p, "done": false, "near": false, "told": false, "title": titles[k],
		"name": (D.nm(r, 2, 2) + "'s Rolling Bazaar") if k == "merchant" else ("The " + D.nm(r, 2, 2) + " " + D.pick(r, ["Tortoise", "Wanderer", "Mule", "Comet", "Dumpling"]))}
	main.ui.toast({"merchant": "A traveling merchant is broadcasting nearby.", "anomaly": "Strange readings nearby.", "hulk": "A derelict hulk is drifting nearby."}.get(k, "Distress signal detected!") + " Look for the gold diamond.", "g")
	Sfx.play("warn")

func ev_goods() -> void:
	var n = randi_range(2, 4)
	for i in n:
		drop_crate(ev.pos + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 40.0, D.GOODS[randi() % D.GOODS.size()].id, randi_range(2, 5))
	main.ui.toast("%d cargo crates spilled out. Fly through them to scoop them up." % n, "g")

func ev_trap() -> void:
	main.ui.toast("It's a trap! Pirates were hiding behind the signal.", "b")
	for i in 2 + randi() % 2:
		spawn_ship("pirate", false)
	ev.done = true

func open_event() -> void:
	if ev == null:
		return
	var k: String = ev.k
	var T: String = ev.title
	var Dtxt := ""
	var O := []
	var s: Dictionary = Game.s
	var st: Dictionary = Game.stats()
	var nop = func(): pass
	if k == "freighter" or k == "trap":
		Dtxt = "%s lost its reactor. Six crew and one very angry cat are stuck out here, and they're asking for fuel." % ev.name
		var give = func():
			if k == "trap":
				ev_trap()
				return
			s.fuel -= 1
			Game.karma(8, "helped a stranded crew")
			var c = randi_range(300, 700)
			s.credits += c
			main.ui.toast("They wire you %s as thanks" % D.cr(c), "g")
			ev.done = true
		var rob = func():
			if k == "trap":
				ev_trap()
				return
			Game.karma(-12, "robbed a stranded crew")
			Game.crime("piracy", 1)
			ev_goods()
			ev.done = true
		var aboard = func():
			if k == "trap":
				ev_trap()
				return
			main.enter_interior({"id": "fr_%d" % randi(), "name": ev.name, "kind": "freighter", "pt": "station", "seed": randi(), "sys": sys_i, "pl": 0, "hub": "", "shops": {"market": true}})
		O = [{"t": "Dock and go aboard", "sub": "Walk the ship, meet the crew, trade in the hold", "fn": aboard},
			{"t": "Give them 1 fuel", "sub": "Good deed · karma +8", "ok": int(s.fuel) >= 2, "fn": give},
			{"t": "Board them and take their cargo", "sub": "Bad deed · karma -12 · bounty", "fn": rob}, {"t": "Fly on", "fn": nop}]
	elif k == "pod":
		Dtxt = "A battered escape pod. Someone inside is knocking on the hatch in a rhythm that might be a song."
		var tow = func():
			Game.karma(6, "rescued a castaway")
			s.credits += 150
			ev.done = true
		var strip = func():
			Game.karma(-6, "stripped an escape pod")
			s.credits += 250
			ev.done = true
		O = [{"t": "Tow it to safety", "sub": "Good deed · karma +6 · they pay 150 cr", "fn": tow},
			{"t": "Strip the pod for parts", "sub": "Bad deed · karma -6 · +250 cr", "fn": strip}, {"t": "Leave it", "fn": nop}]
	elif k == "hulk":
		Dtxt = "Nobody's home. The hull is cold, but the cargo bay is still sealed."
		var cut = func():
			ev_goods()
			if randf() < 0.35:
				spawn_ship("pirate", false)
				spawn_ship("pirate", false)
				main.ui.toast("Scavengers were watching the wreck!", "b")
			ev.done = true
		O = [{"t": "Cut open the cargo bay", "sub": "Neutral · free cargo, but scavengers may be watching", "fn": cut}, {"t": "Leave it", "fn": nop}]
	elif k == "merchant":
		Dtxt = "%s hails you: \"Best prices this side of the nebula! No refunds, no questions, no pickles.\"" % ev.name
		var nm = mini(4, int(st.mis) - int(s.mis))
		var nf = mini(3, int(st.flr) - int(s.flr))
		var hull_cost = int((st.hull - float(s.hull)) * 8)
		var bm = func():
			s.credits -= 90 * nm
			s.mis += nm
			Sfx.play("coin")
		var bf = func():
			s.credits -= 30 * nf
			s.flr += nf
			Sfx.play("coin")
		var bu = func():
			s.credits -= 140
			s.fuel += 2
			Sfx.play("coin")
		var bh = func():
			s.credits -= hull_cost
			s.hull = st.hull
			Sfx.play("coin")
		O = [{"t": "Missiles × %d · %s" % [nm, D.cr(90 * nm)], "ok": nm > 0 and s.credits >= 90 * nm, "keep": true, "fn": bm},
			{"t": "Flares × %d · %s" % [nf, D.cr(30 * nf)], "ok": nf > 0 and s.credits >= 30 * nf, "keep": true, "fn": bf},
			{"t": "Fuel × 2 · %s" % D.cr(140), "ok": int(s.fuel) + 2 <= int(st.fuel) and s.credits >= 140, "keep": true, "fn": bu},
			{"t": "Hull patch · %s" % D.cr(hull_cost), "ok": hull_cost > 0 and s.credits >= hull_cost, "keep": true, "fn": bh},
			{"t": "Done", "fn": nop}]
	else:
		Dtxt = "A shimmering cloud of crystals hums against your hull."
		var scan = func():
			var x = randf()
			if x < 0.45:
				s.fuel = mini(int(st.fuel), int(s.fuel) + 2)
				main.ui.toast("Ice crystals! Your tanks soak up 2 fuel.", "g")
			elif x < 0.8:
				s.credits += 800
				main.ui.toast("The readings sell to a science guild for 800 cr.", "g")
			else:
				s.hull = maxf(1.0, float(s.hull) - 15.0)
				main.ui.flash_hit()
				main.ui.toast("The crystals discharge into your hull!", "b")
			ev.done = true
		O = [{"t": "Scan it", "sub": "Neutral · who knows?", "fn": scan}, {"t": "Leave it", "fn": nop}]
	O.append({"note": "Credits %s · Fuel %d · Karma %d" % [D.cr(s.credits), int(s.fuel), int(s.karma)]})
	var reopen = func():
		if ev != null and not ev.done and ev.k == "merchant":
			open_event()
	main.ui.choice(T, Dtxt, O, reopen)
	Sfx.play("open")
