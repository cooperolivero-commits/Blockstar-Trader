extends Node3D
## A settlement on a planet: city generation, flying over it, landing, walking, the skimmer,
## NPCs, guards, job objectives and ground combat.

var main
var se = null
var pt: Dictionary
var r: RandomNumberGenerator
var root: Node3D
const BLOCK := 40.0
const STREET := 14.0
const CELL := 54.0
var N := 6
var size := 0.0
var half := 0.0
var grid := PackedByteArray()
var gw := 0
var goff := 0
var pads := []
var doors := []
var npcs := []
var bolts := []
var fxs := []
var pops := []
var inter := []
var roadm = PackedByteArray()      # 1 where there is street or sidewalk
var ceil_h = PackedByteArray()       # interior ceiling height (walk-in shops)
var street_nodes = []              # junction positions (Vector2)
var street_adj = []                # neighbours per junction
var shop_rooms := []
var props_i = []                   # things you can use inside shops {pos, id, txt}
var city = null
var map_tex: ImageTexture
var traffic := []
var start_p = null
var plaza = Vector2.ZERO
var dock_mouth = null   # stations: where the hangar bay opens to space
var tnoise: FastNoiseLite
var tnoise2: FastNoiseLite
var tamp := 60.0
var sea_y := -1000.0
var objective = null     # world objective for the current job
var waypoint = null      # player's own map marker (Vector3)

# player on foot
var me: Node3D
var mp = Vector3.ZERO
var vy := 0.0
var grounded := true
var cam_yaw := 0.0
var cam_pitch := -0.25
var aim_pitch := 0.0
var aim_cam := 0.0
var walk_ph := 0.0
var face_yaw := 0.0
var hp_regen_t := 0.0
var atk_t := 0.0
var combo := 0
var combo_t := 0.0
var swing_hit := false
var block := false
var block_t := 0.0
var dodge_t := 0.0
var dodge_v = Vector3.ZERO
var dodge_cd := 0.0
var power_cd := 0.0
var ward_t := 0.0
var parry_anim := 0.0
var fire_cd := 0.0
var blink_t := 3.0
var expr_t := 0.0
var weapon_node: Node3D = null
var aim_t := 0.0
var step_acc := 0.0
var prompt_txt := ""

# skimmer
var car: Node3D
var car_p = Vector3.ZERO
var scam_off = Vector3.ZERO
var car_spd := 0.0
var land_t := 0.0
var drunk_t := 0.0
var sitting := false
var hold_fire := false
var cast_t := 0.0
var vel_me = Vector3.ZERO
var boots_on := false
var grenades := []
var boot_v = Vector3.ZERO
var boot_fx_t := 0.0
var cast_kind := ""
var thrown := {}
var thrown_node: Node3D = null
var snap_cam := true
var car_boost := 0.0
var car_pitch := 0.0
var car_pitch_v := 0.0
var car_yaw := 0.0
var car_v = Vector3.ZERO
var car_h := 1.2
var car_hv := 0.0
var car_tilt = Vector2.ZERO

# ship
var ship: Node3D
var sp = Vector3.ZERO
var sbas = Basis.IDENTITY
var sspeed := 0.0
var sthr := 0.4
var home_i := 0
var anim := {}
var orbit_a := 0.0

func _ready() -> void:
	root = Node3D.new()
	add_child(root)

func clear() -> void:
	for c in root.get_children():
		c.queue_free()
	npcs.clear()
	traffic.clear()
	bolts.clear()
	fxs.clear()
	pads.clear()
	doors.clear()
	inter.clear()
	pops.clear()
	objective = null
	waypoint = null
	me = null
	car = null
	ship = null
	weapon_node = null
	se = null

# ------------------------------------------------------------------ city generation
var slice_start := 0

func slice_due() -> bool:
	if not main.streaming or Time.get_ticks_usec()-slice_start < 9500:
		return false
	return true

func next_slice() -> void:
	await get_tree().process_frame
	slice_start = Time.get_ticks_usec()

# Texture the built environment only. A shared material keeps the city batched.
var masonry: ShaderMaterial
func architecture_mesh(batch) -> void:
	var model := Vox.mi([Vox.to_mesh(batch), null],root)
	if model.get_child_count() == 0: return
	if masonry == null:
		masonry = ShaderMaterial.new()
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode cull_disabled;
varying vec3 local_p;
varying vec3 local_n;
uniform bool metal;
float grain(vec2 p){
	vec3 s=fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	s+=dot(s,s.yzx+33.33);
	return fract((s.x+s.y)*s.z);
}
void vertex(){ local_p=VERTEX; local_n=NORMAL; }
void fragment(){
	vec3 n=abs(local_n);
	vec2 p=n.y>0.5 ? local_p.xz : vec2(n.x>n.z ? local_p.z : local_p.x,local_p.y);
	// vertex alpha picks the surface: 1.0 = default brick (or metal indoors), else id/8
	int pat = COLOR.a > 0.97 ? (metal ? 2 : 1) : int(floor(COLOR.a * 8.0));
	bool panel = pat == 2;
	vec2 cellsz = panel ? vec2(1.64,1.08) : (pat == 3 ? vec2(1.2,0.6) : vec2(1.05,0.51));
	vec2 grid=p/cellsz;
	if(pat != 2 && n.y<0.5){grid.x+=mod(floor(grid.y),2.0)*0.5;}
	vec2 cell=fract(grid);
	float seam=min(min(cell.x,cell.y),min(1.0-cell.x,1.0-cell.y));
	float near_fade=1.0-smoothstep(8.0,45.0,length(VERTEX));
	float tile=grain(floor(grid));
	float value = pat == 0 ? 0.97 + tile * 0.04 : 0.93+tile*0.14;
	float seam_k = pat == 0 ? 0.0 : 0.28;
	value+=near_fade*((grain(floor(p*13.0))-0.5)*(pat == 0 ? 0.12 : 0.18) - (1.0-smoothstep(0.0,0.036,seam))*seam_k);
	if(panel && max(min(cell.x,1.0-cell.x),min(cell.y,1.0-cell.y))<0.066){value-=0.22*near_fade;}
	vec3 base=pow(COLOR.rgb,vec3(2.2))*value;
	ALBEDO=base;
	EMISSION=base*(metal ? 0.26 : 0.16);
	ROUGHNESS= panel ? 0.6 : 0.84;
}
"""
		masonry.shader = shader
	var mat: ShaderMaterial = masonry.duplicate()
	mat.set_shader_parameter("metal",is_interior())
	model.get_child(0).material_override = mat

func build(s_:Dictionary) -> void:
	slice_start = Time.get_ticks_usec()
	clear()
	se = s_
	pt = D.PT[se.pt]
	if se.get("sys",-1) == Game.honk_id and se.kind == "city":
		pt = Game.candy_palette(se.pt, se.pl)
	r = D.rng(int(se.seed))
	N = {"village": 3, "city": 6, "capital": 6, "core": 9}.get(se.kind, 6)
	size = N * CELL + STREET
	half = size / 2.0
	gw = int(size + 240)
	goff = gw / 2
	grid = PackedByteArray()
	grid.resize(gw * gw)
	roofs.resize(gw * gw)
	roofs.fill(0)
	if is_interior():
		await build_interior()
		return
	if not main.streaming:
		main.set_surface_env(D.col(pt.sky), D.col(pt.g))
		main.sun.rotation_degrees = Vector3(-55, 35, 0)
	# ground
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9000, 9000)
	gm.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = D.col(pt.g)
	gmat.roughness = 1.0
	gm.material_override = gmat
	root.add_child(gm)
	setup_terrain()
	if pt.get("water", false) and not pt.get("ocean", false):
		gmat.albedo_color = D.col(0x2a6ab8).lerp(D.col(pt.sky), 0.25)
		gmat.metallic = 0.25
		gmat.roughness = 0.25
		gm.position.y = sea_y
	if pt.get("ocean", false):
		gmat.albedo_color = D.col(0x2a6ab8)
		gm.position.y = sea_y
		gmat.metallic = 0.12
		gmat.roughness = 0.54
	var acc = Vox.Acc.new()
	var em = Vox.Acc.new()
	roadm = PackedByteArray()
	roadm.resize(gw * gw)
	ceil_h = PackedByteArray()
	ceil_h.resize(gw * gw)
	ceil_h.fill(0)
	shop_rooms.clear()
	props_i.clear()
	city = CityGen.new()
	await city.build(self, acc, em)
	# parked ships on occupied pads
	for p in pads:
		if p.occ:
			if slice_due(): await next_slice()
			var sh = Vox.ship(D.SHIPS[r.randi_range(0, D.SHIPS.size() - 1)].v, 1.0)
			root.add_child(sh)
			sh.position = p.pos + Vox.landing_offset(sh)
			sh.rotation.y = r.randf() * TAU
			Vox.park(sh)
	architecture_mesh(acc)
	var emn = Vox.mi([null, Vox.to_mesh(em)])
	root.add_child(emn)
	if slice_due(): await next_slice()
	scatter_props()
	await build_terrain()
	build_cloud_layer()
	landscape_details()
	await spawn_people()
	spawn_traffic()
	update_traffic(0.0)
	build_objective()
	await build_map_tex()

func is_interior() -> bool:
	return se != null and se.kind in ["station", "freighter", "deck", "sanctuary"]

## Stations, freighters and your own deck: built indoors, lit like a ship, stars outside.
func build_interior() -> void:
	main.set_space_env()
	main.env.ambient_light_energy = 0.9
	main.env.ambient_light_color = Color(0.55, 0.6, 0.72)
	main.sun.rotation_degrees = Vector3(-60, 30, 0)
	tamp = 0.0
	sea_y = -1000.0
	tnoise = null
	start_p = null
	var acc = Vox.Acc.new()
	var em = Vox.Acc.new()
	roadm = PackedByteArray()
	roadm.resize(gw * gw)
	ceil_h = PackedByteArray()
	ceil_h.resize(gw * gw)
	ceil_h.fill(0)
	shop_rooms.clear()
	props_i.clear()
	street_nodes.clear()
	street_adj.clear()
	inter.clear()
	dock_mouth = null
	ascension = {}
	if se.kind == "sanctuary":
		# warm temple light, or the Covenant's red gloom
		main.env.ambient_light_energy = 0.72 if se.hub == "lumen" else 0.8
		main.env.ambient_light_color = Color(0.95, 0.9, 0.8) if se.hub == "lumen" else Color(0.7, 0.45, 0.5)
	InteriorGen.new().build(self, acc, em)
	architecture_mesh(acc)
	root.add_child(Vox.mi([null, Vox.to_mesh(em)]))
	await spawn_people()
	await build_map_tex()

func teleport(p:Vector3) -> void:
	if main.mode == "car":
		exit_car()
	mp = Vector3(p.x, ground_at(p.x, p.z), p.z)
	me.position = mp
	snap_cam = true

## Cheat: stand back from the next shop and look at its front.
var tour_i := -1
func shop_tour() -> void:
	if doors.is_empty():
		return
	tour_i = (tour_i + 1) % doors.size()
	var dd: Dictionary = doors[tour_i]
	var face: Vector3 = dd.get("face", Vector3(0, 0, -1))
	var p: Vector3 = dd.front + face * 9.0
	teleport(p)
	cam_yaw = atan2(face.x, face.z)
	cam_pitch = -0.12
	main.ui.toast("%s (%s)" % [dd.name, dd.get("style", "classic")])

## Ride a sanctuary lift to another floor.
func lift_to(fl:int) -> void:
	var go = func():
		teleport(Vector3(InteriorGen.SANCT_X[fl], 0, 14.5))
		cam_yaw = 0.0
		main.ui.toast(InteriorGen.SANCT_NAMES[fl] if (fl < 2 or se.hub == "lumen") else "Throne room", "n")
	main.transition(go, Color(0, 0, 0))
	Sfx.play("door")

func start_foot_at(p:Vector3) -> void:
	ensure_me()
	me.visible = true
	mp = p
	me.position = mp
	cam_yaw = 0.0
	snap_cam = true
	ship = null
	main.set_mode("foot")

func street_x(k:int) -> float:
	return -half + clampi(k, 0, N) * CELL + STREET / 2.0

func road_x() -> float:
	return -half + (N / 2) * CELL + STREET / 2.0

func block_center(i:int, j:int) -> Vector2:
	return Vector2(-half + STREET + i * CELL + BLOCK / 2.0, -half + STREET + j * CELL + BLOCK / 2.0)

func mark(x0:float, z0:float, w:float, d:float, h:float) -> void:
	var hh = clampi(int(ceil(h)), 1, 255)
	for z in range(int(floor(z0)), int(ceil(z0 + d))):
		for x in range(int(floor(x0)), int(ceil(x0 + w))):
			var gx = x + goff
			var gz = z + goff
			if gx >= 0 and gx < gw and gz >= 0 and gz < gw:
				grid[gx + gz * gw] = maxi(grid[gx + gz * gw], hh)

var roofs := PackedByteArray()

func air_height(x:float, z:float) -> int:
	var ix := floori(x) + goff
	var iz := floori(z) + goff
	if ix < 0 or iz < 0 or ix >= gw or iz >= gw:
		return 0
	return maxi(hgt(x, z), maxi(roofs[ix + iz * gw], ceil_at(x, z)))

func hgt(x:float, z:float) -> int:
	var gx = int(floor(x)) + goff
	var gz = int(floor(z)) + goff
	if gx < 0 or gx >= gw or gz < 0 or gz >= gw:
		return 0
	return grid[gx + gz * gw]

# ------------------------------------------------------------------ voxel terrain
const TQ := 2.0   # height step: terrain rises in 2 m blocks

func setup_terrain() -> void:
	tnoise = FastNoiseLite.new()
	tnoise.seed = int(se.seed)
	tnoise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	tnoise.frequency = 0.0016
	tnoise.fractal_octaves = 4
	tnoise2 = FastNoiseLite.new()
	tnoise2.seed = int(se.seed) + 7
	tnoise2.frequency = 0.0058
	tnoise2.fractal_octaves = 2
	tamp = {"terran": 70.0, "desert": 45.0, "ice": 90.0, "lava": 80.0, "jungle": 60.0, "ocean": 0.0, "barren": 75.0, "gas": 0.0, "core": 50.0}.get(se.pt, 60.0)
	sea_y = -6.0 if pt.get("water", false) and not pt.get("ocean", false) else (-0.2 if pt.get("ocean", false) else -1000.0)

func city_flat(x:float, z:float) -> float:
	# 0 inside the city and its pad strip, rising to 1 over 220 m
	# Blend a circular settlement footprint with the rectangular port approach.
	var town := maxf(0.0, Vector2(x, z).length() - half - 25.0)
	var dx := maxf(0.0, absf(x) - 134.0)
	var dz := maxf(0.0, absf(z - half - 35.0) - 88.0)
	var d := minf(town, Vector2(dx, dz).length())
	return smoothstep(0.0, 220.0, d)

func terr_raw(x:float, z:float) -> float:
	if tnoise == null or tamp <= 0.0:
		return 0.0
	var blend := city_flat(x, z)
	if blend <= 0.0:
		return 0.0
	var n := tnoise.get_noise_2d(x, z)
	var detail := tnoise2.get_noise_2d(x, z)
	var ridge := 1.0 - absf(n + detail * 0.18)
	var rise := smoothstep(-0.48, 0.64, n)
	var h := 0.0
	match se.pt:
		"desert":
			var dunes := sin(z * 0.031 + x * 0.009 + n * 5.0)
			h = 0.22 + 0.16 * dunes + 0.98 * smoothstep(0.1, 0.38, n) + detail * 0.06
		"ice", "barren":
			h = pow(ridge, 4.0) * 1.54 + detail * 0.17 - 0.07
		"lava":
			h = 0.16 + smoothstep(0.075, 0.34, absf(n)) * 0.89 + detail * 0.24
		"jungle":
			h = rise * 1.38 + detail * 0.22 - 0.18
		_:
			h = rise * 0.75 + pow(ridge, 6.0) * 0.68 * rise + detail * 0.14 - 0.09
	return h * tamp * blend

# Mesh and collision sample the same column centres, including across the LOD seam.
func terr_at(x:float, z:float) -> float:
	if tnoise == null or tamp <= 0.0:
		return 0.0
	var offset: float = half * 0.3
	var cell := 8.0 if maxf(absf(x), absf(z - offset)) < 648.0 else 24.0
	var h := terr_raw((floorf(x / cell) + 0.5) * cell, (floorf((z - offset) / cell) + 0.5) * cell + offset)
	if h < -1.0 and sea_y > -100.0:
		return sea_y - 2.0
	return maxf(0.0, floorf(h / TQ) * TQ)

## Walkable floor: terrain, raised to the deck of any landing pad.
## True when (x, z) is inside the parked ship's hull footprint.
func in_ship(x:float, z:float, y:float = 0.0) -> bool:
	if ship == null or not is_instance_valid(ship) or not ship.visible:
		return false
	var slen: float = ship.get_meta("len")
	var h: float = ship.get_meta("h")
	if y > sp.y + h + 0.5:
		return false
	var lp: Vector3 = ship.global_transform.affine_inverse() * Vector3(x, sp.y + 0.5, z)
	var sc = float(ship.get_meta("sc", 1.0))
	lp *= sc
	return absf(lp.z) < slen * 0.5 and absf(lp.x) < maxf(1.5, slen * 0.16)

func ground_at(x:float, z:float) -> float:
	var g = terr_at(x, z)
	for p in pads:
		var pp: Vector3 = p.pos
		if absf(x - pp.x) < 14.0 and absf(z - pp.z) < 14.0:
			g = maxf(g, 0.55)
	return g

func terr_col(h:float, rr:RandomNumberGenerator) -> Color:
	var g = D.col(pt.g)
	var g2 = D.col(pt.g2)
	var rock = D.col(pt.g2).darkened(0.25).lerp(Color(0.45, 0.43, 0.42), 0.5)
	var c: Color
	var t = h / maxf(1.0, tamp * 1.6)
	if h <= 2.0 and pt.get("water", false):
		c = Color(0.86, 0.8, 0.6) if not se.pt in ["ice"] else Color(0.85, 0.9, 0.95)
	elif t < 0.35:
		c = g
	elif t < 0.6:
		c = g2
	elif t < 0.85:
		c = rock
	else:
		c = Color(0.95, 0.97, 1.0) if se.pt in ["terran", "ice", "jungle", "core", "barren"] else rock.lightened(0.2)
	if pt.get("lava", false) and t < 0.2:
		c = c.lerp(Color(0.5, 0.18, 0.08), 0.4)
	if se.pt == "desert":
		c = c.lerp(Color(0.86, 0.48, 0.23), 0.32)
	if se.pt == "ice":
		c = Color(0.30, 0.56, 0.75).lerp(Color(0.94, 0.98, 1.0), smoothstep(0.02, 0.68, t))
	if se.pt == "lava" and t < 0.105:
		c = Color(1.0, 0.34, 0.055)
	var j = rr.randf_range(-0.026, 0.026) + 0.038 * sin(floorf(h / 8.0) * 2.4)
	return Color(clampf(c.r + j, 0, 1), clampf(c.g + j, 0, 1), clampf(c.b + j, 0, 1))

# A single batched cloud layer leaves the approach to the pads open.
func build_cloud_layer() -> void:
	if se.pt in ["barren", "lava"]:
		return
	var gen := D.rng(int(se.seed) + 819)
	var blocks := Vox.Acc.new()
	for i in 94:
		var a := gen.randf_range(0, TAU)
		var radius := gen.randf_range(640, 3500)
		var origin := Vector3(cos(a) * radius, gen.randf_range(390, 570), sin(a) * radius)
		var span := gen.randf_range(85, 245)
		for j in 4:
			var p := origin + Vector3((j - 1.5) * span * 0.29, j * 8, gen.randf_range(-42, 42))
			Vox.box(blocks, p, Vector3(span * 0.57, 19 + j * 5, span * 0.62), 0xd7e3fa if j < 2 else 0xf5efff, true)
	var layer := Vox.mi([Vox.to_mesh(blocks), null], root, false)
	var drift := layer.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	drift.tween_property(layer, "position:x", 280.0, 110.0)
	drift.tween_property(layer, "position:x", 0.0, 110.0)

# Group props in seeded groves rather than scattering a uniform carpet.
func landscape_details() -> void:
	var gen := D.rng(int(se.seed) + 234)
	var rocks := Vox.Acc.new()
	var trees := []
	var ocean: bool = pt.get("ocean", false)
	for i in 80:
		var a := gen.randf() * TAU
		var center := Vector2.from_angle(a) * gen.randf_range(half + 18, half + 810)
		if center.y > half - 14 and absf(center.x) < 150:
			continue
		if ocean and (absf(center.x) < half + 110 and absf(center.y - 40) < half + 150):
			continue
		for j in 8:
			var p := center + Vector2(gen.randf_range(-38, 38), gen.randf_range(-38, 38))
			if p.length() < half + 8 or (p.y > half - 14 and absf(p.x) < 148):
				continue
			var y := terr_at(p.x, p.y)
			if y < sea_y:
				continue
			var pos := Vector3(p.x, y, p.y)
			if se.sys == Game.honk_id and j < 2:
				# Oversized striped candy trees with a scooped crown.
				var high := 8 + j * 3
				for band in high:
					Vox.box(rocks, pos + Vector3(-0.51, band-0.2, -0.51), Vector3(1.02,1,1.02), 0xfff9da if band%2 else pt.acc)
				var tint: int = pt.b[posmod(int(p.x),pt.b.size())]
				for layer in 7:
					var rad := 1.0 + sqrt(9.0 - pow(layer - 3.0,2))
					var at := pos + Vector3(0,high-0.2+layer,0)
					Vox.box(rocks, at - Vector3(rad,0,rad*0.62),Vector3(rad*2,1,rad*1.24), tint)
					Vox.box(rocks, at - Vector3(rad*0.62,0,rad),Vector3(rad*1.24,1,rad*2), tint if layer % 3 else 0xffedab)
				mark(p.x-0.51,p.y-0.51,1.02,1.02,y+high+7)
			elif not ocean and not pt.trees.is_empty() and j < 5:
				trees.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * gen.randf_range(0.85, 1.9)), pos))
				mark(p.x - 0.3, p.y - 0.3, 0.6, 0.6, y + 4.0)
			else:
				var sz := gen.randf_range(1.2, 4.7)
				var col: int = 0x4b5767 if ocean else pt.g2
				var height := sz * (1.7 if se.pt == "ice" or ocean else 0.64)
				mark(p.x - sz/2, p.y - sz/2, sz, sz, y + height + sz * 0.25)
				Vox.box(rocks, pos - Vector3(sz/2, 0.2, sz/2), Vector3(sz, height, sz), D.shade(col, 0.76))
				Vox.box(rocks, pos + Vector3(-sz*0.35, height - 0.24, -sz*0.35), Vector3(sz*0.7, sz*0.25, sz*0.7), 0xe0f2ff if se.pt == "ice" else col)
	if not trees.is_empty():
		multi(Vox.prop(pt.trees[0], 0), trees)
	if not rocks.v.is_empty():
		Vox.mi([Vox.to_mesh(rocks), null], root)

func build_terrain() -> void:
	if tamp <= 0.0:
		return
	var rr = D.rng(int(se.seed) + 99)
	var tiles := {}
	# two rings: fine 8 m columns near the city, coarse 24 m columns to the horizon
	for ring in [[8.0, 0.0, 648.0], [24.0, 648.0, 2688.0]]:
		var cs: float = ring[0]
		var r0: float = ring[1]
		var r1: float = ring[2]
		var n = int(r1 / cs)
		for iz in range(-n, n):
			if slice_due(): await next_slice()
			for ix in range(-n, n):
				var x = (ix + 0.5) * cs
				var z = (iz + 0.5) * cs + half * 0.3
				var ax = maxf(absf(x), absf(z - half * 0.3))
				if ax < r0 or ax >= r1:
					continue
				var h = terr_at(x, z)
				if h < 0.0:
					continue
				if h < 1.0:
					h = 0.0 if sea_y > -100.0 else -0.06
				var bot = sea_y - 4.0 if sea_y > -100.0 else -8.0
				var hh = h - bot
				var c = terr_col(h, rr)
				if h <= 0.0:
					var soil := D.col(pt.g).lerp(D.col(pt.g2), 0.12 + 0.09 * sin(x * 0.044 + z * 0.028))
					c = soil.lerp(c, 0.31 * city_flat(x, z))
				# transform rows: basis x, origin x / basis y, origin y / basis z, origin z
				var key := Vector3i(ix >> 5, iz >> 5, int(cs))
				if not tiles.has(key): tiles[key]=PackedFloat32Array()
				var buf: PackedFloat32Array=tiles[key]
				buf.append_array([cs, 0.0, 0.0, x, 0.0, hh, 0.0, bot + hh * 0.5, 0.0, 0.0, cs, z, c.r, c.g, c.b, 1.0])
	if tiles.is_empty(): return
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	# Dither in world coordinates so neighboring terrain columns share a continuous grain.
	var soil_shader := Shader.new()
	soil_shader.code = """
shader_type spatial;
varying vec3 wp;
void vertex(){wp=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;}
float speck(vec2 p){
	vec3 q=fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
void fragment(){
	vec2 p=wp.xz+wp.y*vec2(0.7);
	float fine=1.0-smoothstep(10.0,58.0,length(VERTEX));
	float fleck=speck(floor(p*9.0));
	float patch=speck(floor(p*1.6));
	float k=1.0+(patch-0.5)*0.14+fine*((fleck-0.5)*0.29+step(0.956,fleck)*0.21);
	ALBEDO=pow(COLOR.rgb,vec3(2.2))*k;
	ROUGHNESS=1.0;
}
"""
	var ground_material := ShaderMaterial.new()
	ground_material.shader=soil_shader
	# Keep the original transforms and colours. Only submit tiles inside the frustum.
	for buf_data in tiles.values():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = bm
		mm.instance_count = buf_data.size() >> 4
		mm.buffer = buf_data
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = ground_material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)

func free_at(x:float, z:float, rad:float, feet:float) -> bool:
	for o in [Vector2(rad, 0), Vector2(-rad, 0), Vector2(0, rad), Vector2(0, -rad), Vector2.ZERO]:
		if hgt(x + o.x, z + o.y) > feet + 0.6:
			return false
	return true

func building(acc, em, x0:float, z0:float, w:float, d:float, h:float, colr:int, windows:bool, roof:int) -> void:
	Vox.box(acc, Vector3(x0, 0, z0), Vector3(w, h, d), colr)
	mark(x0, z0, w, d, h)
	# roof trim + rooftop units
	Vox.box(acc, Vector3(x0 - 0.3, h, z0 - 0.3), Vector3(w + 0.6, 0.6, d + 0.6), roof)
	if w > 8:
		Vox.box(acc, Vector3(x0 + w * 0.2, h + 0.6, z0 + d * 0.3), Vector3(w * 0.25, 1.6, d * 0.25), D.shade(colr, 0.8))
	if h > 30 and r.randf() < 0.6:
		Vox.box(acc, Vector3(x0 + w / 2 - 0.2, h + 0.6, z0 + d / 2 - 0.2), Vector3(0.4, 8, 0.4), 0x8a9099)
		Vox.box(em, Vector3(x0 + w / 2 - 0.35, h + 8.6, z0 + d / 2 - 0.35), Vector3(0.7, 0.7, 0.7), 0xff4040)
	if windows:
		var wc: int = [0xffe0a0, 0xbfe8ff, 0xffd27a][r.randi_range(0, 2)]
		var fl := 3.6
		var y := 2.2
		while y < h - 1.5:
			for side in 4:
				var horiz = side < 2
				var span = w if horiz else d
				var k := 1.2
				while k < span - 1.6:
					if D.ih(int(x0 * 7 + z0), int(y * 3), int(k * 5), side) < 0.62:
						var ww := 1.4
						if side == 0: Vox.box(em, Vector3(x0 + k, y, z0 - 0.06), Vector3(ww, 1.5, 0.06), wc)
						elif side == 1: Vox.box(em, Vector3(x0 + k, y, z0 + d), Vector3(ww, 1.5, 0.06), wc)
						elif side == 2: Vox.box(em, Vector3(x0 - 0.06, y, z0 + k), Vector3(0.06, 1.5, ww), wc)
						else: Vox.box(em, Vector3(x0 + w, y, z0 + k), Vector3(0.06, 1.5, ww), wc)
					k += 2.6
			y += fl

func pal() -> int:
	return pt.b[r.randi_range(0, pt.b.size() - 1)]

func build_block(acc, em, bc:Vector2) -> void:
	var x0 = bc.x - BLOCK / 2
	var z0 = bc.y - BLOCK / 2
	match se.kind:
		"village":
			for k in 2:
				var w = r.randf_range(9, 14)
				var d = r.randf_range(9, 14)
				var hx = x0 + 3 + k * 20.0
				var hz = z0 + r.randf_range(3, BLOCK - d - 3)
				var h = r.randf_range(4, 7)
				var col = pal()
				building(acc, em, hx, hz, w, d, h, col, false, pt.acc)
				# a pitched roof made of stepped slabs
				for st in 3:
					Vox.box(acc, Vector3(hx + st * 1.2, h + 0.6 + st * 0.8, hz - 0.3), Vector3(w - st * 2.4, 0.8, d + 0.6), D.shade(pt.acc, 0.8 - st * 0.08))
				Vox.box(acc, Vector3(hx + w / 2 - 0.8, 0, hz + d - 0.01), Vector3(1.6, 2.4, 0.12), 0x3a2a22)
			if r.randf() < 0.5:
				tree_at(Vector3(bc.x + r.randf_range(-15, 15), 0, bc.y + r.randf_range(-15, 15)))
		"core":
			var podium = r.randf_range(8, 14)
			building(acc, em, x0 + 1, z0 + 1, BLOCK - 2, BLOCK - 2, podium, D.shade(pal(), 0.85), true, pt.acc)
			var tw = r.randf_range(14, 24)
			var th = r.randf_range(40, 110)
			var tx = bc.x - tw / 2 + r.randf_range(-4, 4)
			var tz = bc.y - tw / 2 + r.randf_range(-4, 4)
			building(acc, em, tx, tz, tw, tw, th, pal(), true, pt.acc)
			if r.randf() < 0.5:
				building(acc, em, tx + 2, tz + 2, tw - 4, tw - 4, th + r.randf_range(8, 20), D.shade(pal(), 1.05), true, pt.acc)
		_:
			for q in 4:
				if r.randf() < 0.15:
					continue
				var qx = x0 + (q % 2) * 20.0 + 1.0
				var qz = z0 + (q / 2) * 20.0 + 1.0
				var w2 = r.randf_range(12, 18)
				var d2 = r.randf_range(12, 18)
				var h2 = r.randf_range(8, 34) if se.kind != "capital" else r.randf_range(8, 22)
				building(acc, em, qx, qz, w2, d2, h2, pal(), true, pt.acc)

func build_plaza(acc, em, bc:Vector2) -> void:
	Vox.box(acc, Vector3(bc.x - BLOCK / 2, 0.12, bc.y - BLOCK / 2), Vector3(BLOCK, 0.06, BLOCK), D.shade(pt.b[0], 0.9))
	if se.kind == "capital":
		# the faction temple
		var fc: int = D.FAC[se.hub].col
		var base = D.shade(D.FAC[se.hub].robe, 1.0) if se.hub == "lumen" else 0x2a2430
		for st in 5:
			var s2 = 30.0 - st * 5.0
			Vox.box(acc, Vector3(bc.x - s2 / 2, st * 3.0, bc.y - s2 / 2 - 4), Vector3(s2, 3.0, s2), D.shade(base, 1.0 - st * 0.05))
			Vox.box(em, Vector3(bc.x - s2 / 2 - 0.05, st * 3.0 + 2.4, bc.y - s2 / 2 - 4.05), Vector3(s2 + 0.1, 0.3, s2 + 0.1), fc)
		mark(bc.x - 15, bc.y - 19, 30, 30, 15)
		Vox.box(em, Vector3(bc.x - 0.6, 15, bc.y - 4.6), Vector3(1.2, 14, 1.2), fc)
		doors.append({"kind": "hub", "pos": Vector3(bc.x, 0, bc.y + 11.5), "name": D.FAC[se.hub].cap})
		door_visual(acc, em, Vector3(bc.x, 0, bc.y + 11.0), Vector3(0, 0, 1), "hub")
		var lab := Label3D.new()
		lab.text = D.FAC[se.hub].cap
		lab.font_size = 140
		lab.font = Game.pixel_font(true)
		lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		lab.pixel_size = 0.03
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = Vector3(bc.x, 34, bc.y - 4)
		lab.modulate = D.col(fc)
		lab.outline_size = 12
		root.add_child(lab)
	else:
		var f = Vox.mi(Vox.prop("fountain"))
		f.position = Vector3(bc.x, 0.15, bc.y)
		root.add_child(f)
		mark(bc.x - 3, bc.y - 3, 6, 6, 2)
		for k in 4:
			tree_at(Vector3(bc.x + (14 if k % 2 == 0 else -14), 0.15, bc.y + (14 if k < 2 else -14)))

func shop_name(k:String) -> String:
	match k:
		"market": return "Market"
		"yard": return "Spaceport"
		"armory": return "Armory"
		"tailor": return "Tailor"
		"cantina": return "Cantina"
		"service": return "Fuel & repair"
		"dealer": return "Skimmer dealer"
		"bounty": return "Bounty office"
		"sage": return "Hermit sage"
		"relic": return "Relic stall"
		"hub": return D.FAC[se.hub].hub if se.hub != "" else "Hub"
	return k

const SHOPC = {"market": 0xd9a066, "yard": 0xc9d2dc, "armory": 0xff5a5a, "tailor": 0xc58ae0, "cantina": 0xff9a5a, "service": 0x7dd06a, "hub": 0x6ff0ff,
	"dealer": 0x5ad0ff, "bounty": 0xf0c060, "sage": 0xffd27a, "relic": 0xa0f0c0}
const SHOPL = {"market": "M", "yard": "S", "armory": "A", "tailor": "T", "cantina": "C", "service": "F", "hub": "H",
	"dealer": "D", "bounty": "B", "sage": "*", "relic": "R"}

func shop_col(k:String) -> int:
	return SHOPC.get(k, 0xffffff)

func build_shop(acc, em, bc:Vector2, kind:String) -> void:
	# door faces the plaza
	var dirv = (plaza - bc)
	var face = Vector3(signf(dirv.x), 0, 0) if absf(dirv.x) > absf(dirv.y) else Vector3(0, 0, signf(dirv.y))
	var w := 26.0
	var h = r.randf_range(9, 16) if se.kind != "core" else r.randf_range(18, 40)
	var colr = pal()
	if kind == "hub":
		colr = D.FAC[se.hub].robe if se.hub == "lumen" else 0x2a2430
	building(acc, em, bc.x - w / 2, bc.y - w / 2, w, w, h, colr, se.kind != "village", pt.acc)
	var dp = Vector3(bc.x, 0, bc.y) + face * (w / 2 + 0.05)
	door_visual(acc, em, dp, face, kind)
	doors.append({"kind": kind, "pos": dp + face * 1.6, "name": shop_name(kind)})
	if kind == "hub":
		Vox.box(em, Vector3(bc.x - 0.5, h, bc.y - 0.5), Vector3(1, 10, 1), D.FAC[se.hub].col)

func door_visual(acc, em, dp:Vector3, face:Vector3, kind:String) -> void:
	var c: int = SHOPC[kind]
	var side := Vector3(face.z, 0, -face.x)
	var o = dp - side * 1.6
	if absf(face.x) > 0.5:
		Vox.box(acc, Vector3(dp.x - 0.1, 0, dp.z - 1.6), Vector3(0.2, 3.2, 3.2), 0x1a1c22)
		Vox.box(em, Vector3(dp.x - 0.15, 3.2, dp.z - 1.9), Vector3(0.3, 0.3, 3.8), c)
	else:
		Vox.box(acc, Vector3(dp.x - 1.6, 0, dp.z - 0.1), Vector3(3.2, 3.2, 0.2), 0x1a1c22)
		Vox.box(em, Vector3(dp.x - 1.9, 3.2, dp.z - 0.15), Vector3(3.8, 0.3, 0.3), c)
	var lab := Label3D.new()
	lab.text = shop_name(kind).to_upper()
	lab.font_size = 120
	lab.font = Game.pixel_font(true)
	lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lab.pixel_size = 0.007
	lab.outline_size = 16
	lab.modulate = D.col(c)
	lab.position = dp + face * 0.3 + Vector3(0, 4.4, 0)
	lab.rotation.y = atan2(face.x, face.z)
	root.add_child(lab)

func tree_at(p:Vector3) -> void:
	var kinds: Array = pt.trees
	if kinds.is_empty():
		return
	var n = Vox.mi(Vox.prop(kinds[r.randi_range(0, kinds.size() - 1)], r.randi_range(0, 2)))
	n.position = p
	n.rotation.y = r.randf() * TAU
	root.add_child(n)
	mark(p.x - 1, p.z - 1, 2, 2, 6)

func scatter_props() -> void:
	var kinds: Array = pt.trees
	# CityGen already places lamps along the actual street network.
	if kinds.is_empty():
		return
	for kind in kinds:
		var mesh: Array = Vox.prop(kind, 0)
		var t2 := []
		for i in 420:
			var a = r.randf() * TAU
			var d = half + 60.0 + pow(r.randf(), 0.8) * 2000.0
			var p = Vector3(cos(a) * d, 0, sin(a) * d)
			if p.z > half and absf(p.x) < 160 and p.z < half + 120:
				continue
			p.y = terr_at(p.x, p.z)
			if p.y <= sea_y + 0.5:
				continue
			var s2 = r.randf_range(0.8, 1.6)
			t2.append(Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s2, s2, s2)), p))
		multi_regions(mesh,t2,320.0)
	# distant ridges for a horizon
	var acc = Vox.Acc.new()
	for i in 70:
		var a = i * TAU / 70.0 + r.randf() * 0.05
		var d = r.randf_range(2700, 3300)
		var w = r.randf_range(200, 420)
		var h = r.randf_range(tamp * 1.2, tamp * 3.5) if not pt.get("ocean", false) else r.randf_range(10, 40)
		var p = Vector3(cos(a) * d, 0, sin(a) * d)
		for st in 4:
			var ww = w * (1.0 - st * 0.22)
			Vox.box(acc, Vector3(p.x - ww / 2, st * h / 4.0, p.z - ww / 2), Vector3(ww, h / 4.0, ww), D.shade(pt.g2, 0.75 + st * 0.08))
	root.add_child(Vox.mi([Vox.to_mesh(acc), null], null, false))
	if pt.get("lava", false):
		var em = Vox.Acc.new()
		for i in 60:
			var a = r.randf() * TAU
			var d = half + 40 + r.randf() * 900
			Vox.box(em, Vector3(cos(a) * d, terr_at(cos(a) * d, sin(a) * d) + 0.02, sin(a) * d), Vector3(r.randf_range(2, 12), 0.05, r.randf_range(0.6, 2)), 0xff5a1f)
		root.add_child(Vox.mi([null, Vox.to_mesh(em)]))

# Keep instanced foliage local so the camera can cull whole groves behind it.
func multi_regions(meshes:Array,tfs:Array,span:float=108.0) -> void:
	var regions := {}
	for xf in tfs:
		var cell := Vector2i(floori(xf.origin.x/span),floori(xf.origin.z/span))
		if not regions.has(cell): regions[cell]=[]
		regions[cell].append(xf)
	for batch in regions.values(): multi(meshes,batch)

func multi(meshes:Array, tfs:Array) -> void:
	for k in 2:
		if meshes[k] == null or tfs.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[k]
		mm.instance_count = tfs.size()
		for i in tfs.size():
			mm.set_instance_transform(i, tfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if k == 0:
			mmi.material_override = Vox.ML
		else:
			mmi.material_override = Vox.ME
		root.add_child(mmi)

# ------------------------------------------------------------------ people
func rand_street() -> Vector3:
	var a: Vector2 = inter[r.randi_range(0, inter.size() - 1)]
	return Vector3(a.x + r.randf_range(-2, 2), 0, a.y + r.randf_range(-2, 2))

## Next stop for someone walking the streets: a neighbouring junction, so people follow roads.
func next_street(from:Vector3) -> Vector3:
	if street_nodes.is_empty():
		return rand_street()
	var best := 0
	var bd := INF
	for i in street_nodes.size():
		var d: float = street_nodes[i].distance_squared_to(Vector2(from.x, from.z))
		if d < bd:
			bd = d
			best = i
	var nb: Array = street_adj[best]
	var k: int = nb[randi() % nb.size()] if not nb.is_empty() else best
	var p: Vector2 = street_nodes[k]
	return Vector3(p.x + randf_range(-2.5, 2.5), 0, p.y + randf_range(-2.5, 2.5))

## Ceiling height above (x, z), or 0 outdoors.
func ceil_at(x:float, z:float) -> int:
	var gx = int(floor(x)) + goff
	var gz = int(floor(z)) + goff
	if gx < 0 or gx >= gw or gz < 0 or gz >= gw or ceil_h.is_empty():
		return 0
	return ceil_h[gx + gz * gw]

## A top-down picture of the town for the city map: roads, buildings, plaza.
func build_map_tex() -> void:
	var ext = half + 90.0
	var n := 470
	var img = Image.create(n, n, false, Image.FORMAT_RGB8)
	var ground := Color("0b1928")
	var road := Color("315870")
	for py in n:
		if slice_due(): await next_slice()
		for px in n:
			var x = float(px) / n * ext * 2.0 - ext
			var z = float(py) / n * ext * 2.0 - ext + 40.0
			var gx = int(floor(x)) + goff
			var gz = int(floor(z)) + goff
			var c = Color("132b3e") if px % 47 == 0 or py % 47 == 0 else ground
			if gx >= 0 and gx < gw and gz >= 0 and gz < gw:
				var hgt_v: int = grid[gx + gz * gw]
				if hgt_v > 0:
					c = Color("486478").lightened(clampf(hgt_v / 150.0, 0.0, 0.32))
					if ceil_h[gx + gz * gw] > 0:
						c = Color("c49353")
				elif ceil_h[gx + gz * gw] > 0:
					c = Color("6d5339")
				elif roadm[gx + gz * gw] != 0:
					c = road
			img.set_pixel(px, py, c)
	map_tex = ImageTexture.create_from_image(img)

func street_far(min_d:float, max_d:float) -> Vector3:
	for k in 60:
		var p = rand_street()
		var d = p.distance_to(Vector3(0, 0, half))
		if d >= min_d and d <= max_d and hgt(p.x, p.z) == 0:
			return p
	return rand_street()

# ------------------------------------------------------------------ ambient life
## A person doing something in place: drinking, dancing, sparring, reading, sitting on a throne...
func act_npc(kind:String, p:Vector3, yaw:float, act:String, opts:Dictionary) -> Dictionary:
	var n = add_npc(kind, p, opts)
	n.act = act
	n.yaw = yaw
	n.tgt = p
	n.node.rotation.y = yaw
	if act in ["drink", "bar"]:
		var cup := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.08, 0.13, 0.08)
		cup.mesh = cm
		cup.material_override = Vox.glow([0x6ff0ff, 0xffb04a, 0x7dff6a, 0xff5ad0][r.randi_range(0, 3)], 1.2)
		cup.position = Vox.FIST + Vector3(0, -0.02, 0.06)
		Vox.hand(n.node).add_child(cup)
	if act == "read":
		var book := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.24, 0.04, 0.18)
		book.mesh = bm
		book.material_override = Vox.tint([0x8a3a2a, 0x2a4a7a, 0x3a6a3a][r.randi_range(0, 2)])
		book.position = Vox.FIST + Vector3(-0.1, -0.03, 0.1)
		Vox.hand(n.node).add_child(book)
	return n

## Height offset for acts done sitting down (seat top ~0.48 m) or cross-legged on the floor,
## scaled with the body so small and tall species both land on the seat.
func act_y(act:String, sc:float = 1.0) -> float:
	match act:
		"drink", "sit", "throne": return 0.48 - Vox.HIP_Y * sc
		"meditate": return 0.15 - Vox.HIP_Y * sc
	return 0.0

func act_pose(n:Dictionary, p:Dictionary, dme:float) -> void:
	var t: float = main.game_t + float(n.seed) * 3.1
	match n.act:
		"drink", "sit", "throne":
			Anim.seated(p)
			p.eR = -0.6
			p.eL = -0.6
			if n.act == "throne":
				p.sR = -0.55
				p.sL = -0.55
				p.eR = -1.0
				p.eL = -1.0
				p.nx = -0.05
			elif n.act == "drink":
				var sip := smoothstep(0.55, 0.85, sin(t * 0.7))
				p.sR = lerpf(-0.9, -1.95, sip)
				p.eR = lerpf(-0.6, -1.85, sip)
				p.nx = lerpf(0.0, -0.22, sip)
			# laughing / talking with the table
			var laugh := smoothstep(0.7, 0.95, sin(t * 0.37 + 1.0))
			p.tx += laugh * 0.12 * (0.5 + 0.5 * sin(t * 14.0))
			p.ny = sin(t * 0.5) * 0.35
			p.sL -= laugh * 0.3
		"bar":
			p.tx = 0.14
			p.sL = -0.75
			p.eL = -1.25
			var sip2 := smoothstep(0.6, 0.9, sin(t * 0.6))
			p.sR = lerpf(-0.3, -1.95, sip2)
			p.eR = lerpf(-0.4, -1.85, sip2)
			p.nx = lerpf(0.0, -0.22, sip2)
			p.hR = 0.1
			p.kR = 0.25
		"dance":
			var beat := t * 4.2
			p.bob = -0.05 - 0.05 * absf(sin(beat))
			p.ty = sin(beat * 0.5) * 0.45
			p.tz = sin(beat * 0.5) * 0.08
			p.sR = -2.3 + sin(beat) * 0.6 if int(float(n.seed) * 3) % 2 == 0 else -0.6 + sin(beat) * 0.5
			p.sL = -2.3 - sin(beat) * 0.6
			p.eR = -0.6
			p.eL = -0.6
			p.zR = 0.3
			p.zL = 0.3
			p.kR = 0.25 + 0.25 * maxf(0.0, sin(beat))
			p.kL = 0.25 + 0.25 * maxf(0.0, -sin(beat))
			p.hR = -0.15 * maxf(0.0, sin(beat))
			p.hL = -0.15 * maxf(0.0, -sin(beat))
			p.nx = sin(beat) * 0.12
		"chat":
			var beat2 := t * 2.2
			var g := smoothstep(-0.2, 0.6, sin(beat2 * 0.31))
			p.sR -= g * (0.5 + sin(beat2) * 0.25)
			p.eR -= g * 0.9
			p.sL -= (1.0 - g) * 0.15
			p.nx = sin(beat2 * 0.8) * 0.06
			p.ny = sin(beat2 * 0.23) * 0.3
			var laugh2 := smoothstep(0.85, 1.0, sin(t * 0.29))
			p.tx += laugh2 * 0.1 * (0.5 + 0.5 * sin(t * 14.0))
		"spar":
			# partners are offset half a cycle: one attacks while the other blocks
			var cyc := fmod(t * 0.85, 2.0)
			if cyc < 1.0:
				Anim.swing(p, cyc, 1.0 if int(cyc * 7.0) % 2 == 0 else -1.0, false)
			else:
				Anim.block(p)
			p.kR += 0.25
			p.kL += 0.25
			p.bob = -0.06
		"kata":
			var cyc2 := fmod(t * 0.7, 1.6)
			if cyc2 < 1.0:
				Anim.swing(p, cyc2, 1.0 if int(t * 0.7 / 1.6) % 2 == 0 else -1.0, int(t) % 3 == 0)
			else:
				Anim.block(p)
		"meditate":
			p.hR = -1.45
			p.hL = -1.45
			p.kR = 2.5
			p.kL = 2.5
			p.sR = -0.35
			p.sL = -0.35
			p.eR = -0.7
			p.eL = -0.7
			p.zR = 0.3
			p.zL = 0.3
			p.nx = 0.12
			p.tx = 0.04 + sin(t * 0.8) * 0.015
		"read":
			p.sR = -0.75
			p.sL = -0.75
			p.eR = -1.15
			p.eL = -1.15
			p.zR = -0.15
			p.zL = -0.15
			p.nx = 0.28
		"stand":
			p.sR = 0.05
			p.sL = 0.05
			p.nx = 0.02
	# turn the head toward the player when they come close
	if dme < 4.0 and n.act not in ["spar", "kata", "dance"]:
		var to_me: Vector3 = mp - n.pos
		p.ny = clampf(angle_difference(n.yaw, atan2(to_me.x, to_me.z)), -0.7, 0.7)

## Pack a cantina: people at every table, a row at the bar, a few dancing by the jukebox.
func fill_cantina(room:Dictionary) -> void:
	var w: float = room.w
	var d: float = room.d
	var styled: bool = room.has("style")
	var tw = room.to_w
	var face: Vector3 = room.face
	var cz: float = d / 2 - 4.2 if styled else d / 2 - 3.4
	if styled:
		for k in 4:
			var tc := Vector3(-w / 2 + 4 + (k % 2) * (w - 8), 0, -d / 2 + 4 + (k / 2) * 6)
			var seats := r.randi_range(2, 3)
			for j in seats:
				var a := j * TAU / 3.0 + k
				var lp: Vector3 = tc + Vector3(cos(a) * 1.5, 0, sin(a) * 1.5)
				var wp: Vector3 = tw.call(lp)
				var wc: Vector3 = tw.call(tc)
				act_npc("patron", wp, atan2(wc.x - wp.x, wc.z - wp.z), "drink", {})
	# at the bar
	for j in 4:
		if r.randf() < 0.2:
			continue
		var bp: Vector3 = tw.call(Vector3(-3.0 + j * 2.0, 0, cz - 0.95))
		act_npc("patron", bp, atan2(-face.x, -face.z), "drink" if styled else "bar", {})
	# dancers
	var dc := Vector3(0, 0, -2.5 if styled else -1.0)
	for j in r.randi_range(2, 4):
		var a2 := j * TAU / 4.0 + r.randf() * 0.5
		var dp: Vector3 = tw.call(dc + Vector3(cos(a2) * 1.3, 0, sin(a2) * 1.3))
		act_npc("patron", dp, r.randf() * TAU, "dance", {})

## Faction members throughout the sanctuary's three floors, and its leaders on the top floor.
var ascension := {}
func spawn_sanctuary() -> void:
	var fac: String = se.hub
	var f: Dictionary = D.FAC[fac]
	var X: Array = InteriorGen.SANCT_X
	var ruler: bool = Game.s.get("leader", "") == fac
	var robe = func(): return {"robed": true, "shirt": f.robe if r.randf() < 0.7 else f.robe2, "role": fac}
	# floor 1: the Hall of Trials
	var X0: float = X[0]
	for c in [Vector3(-4, 0, -7), Vector3(4, 0, -7), Vector3(-4, 0, 1), Vector3(4, 0, 1)]:
		for side in [-1.0, 1.0]:
			var o: Dictionary = robe.call()
			o.blade = f.col
			var sp: Vector3 = Vector3(X0, 0, -3) + c + Vector3(side * 1.15, 0, 0)
			var n = act_npc("patron", sp, -side * PI / 2, "spar", o)
			n.seed = 1.0 if side > 0 else 1.0 + 0.379   # half a sparring cycle apart
	for i in 6:
		var o2: Dictionary = robe.call()
		o2.blade = f.col
		var dp := Vector3(X0 - 20.0 + (i % 2) * 40.0, 0, -14.0 + (i / 2) * 8.0)
		act_npc("patron", dp + Vector3(1.6 * (1 if i % 2 == 0 else -1), 0, 0), PI / 2 * (-1 if i % 2 == 0 else 1), "kata", o2)
	act_npc("patron", Vector3(X0, 0, -15), 0.0, "stand", {"robed": true, "shirt": f.robe2, "name": "Trainmaster", "role": fac})
	for k in 4:
		if r.randf() < 0.3:
			continue
		act_npc("patron", Vector3(X0 - 12.0 + k * 8.0 + r.randf_range(-0.8, 0.8), 0, 12.35), PI, "sit", robe.call())
	if slice_due(): await next_slice()
	# floor 2: the Commons
	var X1: float = X[1]
	for k2 in 2:
		var tz: float = -12.0 + k2 * 9.0
		for sx in [-1.0, 1.0]:
			for side2 in [-1.0, 1.0]:
				for c2 in 3:
					if r.randf() < 0.35:
						continue
					var p2 := Vector3(X1 + sx * 11.0 - 2.5 + c2 * 2.5, 0, tz + side2 * 1.5)
					act_npc("patron", p2, 0.0 if side2 < 0 else PI, "sit", robe.call())
	for m in 6:
		var a := m * TAU / 6.0
		var mpos := Vector3(X1 + cos(a) * 4.7, 0, sin(a) * 4.7)
		act_npc("patron", mpos, atan2(-cos(a), -sin(a)), "meditate", robe.call())
	for k3 in 4:
		var sx3: float = -1.0 if k3 % 2 == 0 else 1.0
		var rz: float = -16.0 + k3 * 6.0
		act_npc("patron", Vector3(X1 + sx3 * 21.6, 0, rz), PI / 2 * sx3, "read", robe.call())
	for k4 in 4:
		var wp := Vector3(X1 - 16.0 + k4 * 10.0, 0, 8.0)
		var wn = add_npc("adept", wp, robe.call())
		wn.tgt = wp
	for k5 in 3:
		var gc := Vector3(X1 + r.randf_range(-14, 14), 0, r.randf_range(5, 12))
		for j in 2:
			var gp := gc + Vector3(-0.9 + j * 1.8, 0, 0)
			act_npc("patron", gp, PI / 2 * (1 if j == 0 else -1), "chat", robe.call())
	if slice_due(): await next_slice()
	# floor 3: the leaders
	var X2: float = X[2]
	var names: Array = D.LEADERS[fac]
	if fac == "lumen":
		for i in 5:
			var a2 := PI * (0.15 + 0.7 * i / 4.0)
			var lp := Vector3(X2 - cos(a2) * 7.5, 1.22, -16.0 - sin(a2) * 2.5 + 0.15)
			var ln = act_npc("leader", lp, 0.0, "throne", {"robed": true, "shirt": 0xf4e8c0 if i != 2 else 0xffffff, "name": names[(i + 2) % 5] if i != 2 else names[0], "sp": D.SPECIES[[0, 3, 0, 6, 9][i]]})
			ln.leader = true
			ln.node.scale = Vector3.ONE * 1.1
	elif not ruler:
		var vn = act_npc("leader", Vector3(X2, 1.22, -18.35), 0.0, "throne", {"robed": true, "shirt": 0x8a1a2a, "name": names[0], "sp": D.SPECIES[2], "blade": 0xff2040})
		vn.leader = true
		vn.node.scale = Vector3.ONE * 1.3
	if ruler:
		props_i.append({"pos": Vector3(X2, 0, -11.0), "id": "rule", "txt": "Address your faction", "shop": ""})
	for sx4 in [-1.0, 1.0]:
		for k6 in 3:
			var gp2 := Vector3(X2 + sx4 * 4.5, 0, -9.0 + k6 * 6.0)
			var o3: Dictionary = robe.call()
			o3.blade = f.col
			o3.name = "Honour guard"
			act_npc("patron", gp2, -sx4 * PI / 2, "stand", o3)

## The Trial of Ascension: beat the faction's champion (Lumen) or its ruler (Umbral) in the top hall.
func start_ascension(fac:String) -> void:
	var X2: float = InteriorGen.SANCT_X[2]
	var foe_name := "Seraphine, Warden of Trials"
	var col := 0xffffff
	var p := Vector3(X2, 0, -8)
	if fac == "umbral":
		foe_name = D.LEADERS.umbral[0]
		col = 0xff2040
		for n in npcs:
			if n.get("leader", false):
				n.dead = true
				n.dead_t = 0.0
				n.node.visible = false
		p = Vector3(X2, 0, -9)
	var foe = add_npc("foe", p, {"name": foe_name, "hp": 480.0 if fac == "umbral" else 400.0, "hostile": true, "bar": true,
		"blade": col, "robed": true, "shirt": 0x8a1a2a if fac == "umbral" else 0xf4f0e8, "sp": D.SPECIES[2] if fac == "umbral" else D.SPECIES[0]})
	foe.tgt = p
	foe.home = p
	ascension = {"foe": foe, "fac": fac}
	main.ui.toast("The Trial of Ascension has begun!", "w")
	Sfx.play("quest")

## Losing the trial is not death: the champion stands down and you may try again.
func fail_ascension() -> void:
	var foe = ascension.foe
	var fac: String = ascension.fac
	ascension = {}
	Game.s.hp = 40.0
	foe.dead = true
	foe.node.visible = false
	for n in npcs:
		if n.get("leader", false):
			n.dead = false
			n.node.visible = true
	var f: Dictionary = D.FAC[fac]
	var line := "Not yet, little star. Heal, train in the Hall of Trials, and come back." if fac == "lumen" else "On your knees. Good. Crawl back when you are worth killing."
	main.ui.cutscene([{"who": "Seraphine" if fac == "lumen" else D.LEADERS.umbral[0], "col": f.col, "text": line}], fac)

func check_ascension() -> void:
	if ascension.is_empty():
		return
	var foe = ascension.foe
	if foe.dead:
		var fac: String = ascension.fac
		ascension = {}
		Game.ascend(fac)
		var f: Dictionary = D.FAC[fac]
		var lines: Array
		if fac == "lumen":
			lines = [{"who": "Seraphine", "col": 0xffffff, "text": "I yield. You fight like the dawn itself."},
				{"who": D.LEADERS.lumen[0], "col": f.col, "text": "Rise, First Luminary. The council's seat at the centre is yours, and the war table answers to you."}]
		else:
			lines = [{"who": "Honour guard", "col": f.col, "text": "Vharruk has fallen. The throne is empty."},
				{"who": "Honour guard", "col": f.col, "text": "Ambition is the only law, Sovereign. The Covenant kneels. Command us."}]
		main.ui.cutscene(lines, fac)
		props_i.append({"pos": Vector3(InteriorGen.SANCT_X[2], 0, -11.0), "id": "rule", "txt": "Address your faction", "shop": ""})

func add_npc(kind:String, p:Vector3, opts:Dictionary = {}) -> Dictionary:
	var sp_: Dictionary = opts.get("sp", D.SPECIES[r.randi_range(0, D.SPECIES.size() - 1)])
	var skin: int = sp_.col[r.randi_range(0, sp_.col.size() - 1)]
	var shirt: int = opts.get("shirt", D.SHIRT[r.randi_range(0, D.SHIRT.size() - 1)])
	var pants: int = opts.get("pants", D.PANTS[r.randi_range(0, D.PANTS.size() - 1)])
	# uniformed roles wear a fixed cut; townsfolk get whatever their hash picks
	var style: String = opts.get("style", {"guard": "jumpsuit", "foe": ["jacket", "vest", "jumpsuit"][r.randi_range(0, 2)], "keeper": ""}.get(kind, ""))
	var node = Vox.npc(sp_, skin, shirt, pants, opts.get("robed", false), style)
	var sc2: float = r.randf_range(sp_.s[0], sp_.s[1])
	node.scale = Vector3.ONE * sc2
	# hoods only fit human-shaped heads; other species wear their robes hood-down
	if opts.get("hood", 0) != 0 and sp_.k == "human":
		var hood = Vox.mi(Vox.helm_mesh("hood"))
		for ch in hood.get_children():
			ch.material_override = Vox.tint(opts.hood)
		hood.position.y = -Vox.CS
		node.get_meta("parts")[0].add_child(hood)
	if opts.get("helm", "") != "":
		Vox.set_helmet(node, opts.helm)
	if opts.get("gun", false):
		var w = Vox.weapon_mesh("pistol")
		Vox.hold(w, "pistol")
		Vox.hand(node).add_child(w)
		node.set_meta("gun", w)
	if opts.get("blade", 0) != 0:
		var b = Vox.weapon_mesh("blade", opts.blade)
		Vox.hold(b, "blade")
		Vox.hand(node).add_child(b)
	root.add_child(node)
	node.position = p
	var n = {"node": node, "pos": p, "kind": kind, "tgt": p, "spd": r.randf_range(1.2, 2.0), "ph": r.randf() * TAU, "seed": r.randf() * 10.0, "yaw": r.randf() * TAU,
		"hp": opts.get("hp", 40.0), "max": opts.get("hp", 40.0), "hostile": opts.get("hostile", false), "ranged": opts.get("ranged", false),
		"dead": false, "dead_t": 0.0, "cd": r.randf_range(1.0, 2.0), "wind": 0.0, "stun": 0.0, "flee": 0.0, "blink": r.randf_range(1, 4),
		"name": opts.get("name", D.who(r)), "sp": sp_.k, "wait": 0.0, "label": null, "role": opts.get("role", ""), "talk_t": 0.0}
	if opts.get("bar", false):
		var lb := Label3D.new()
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.font_size = 48
		lb.font = Game.pixel_font(true)
		lb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		lb.pixel_size = 0.005
		lb.visibility_range_begin = 2.8
		lb.visibility_range_end = 16
		lb.visibility_range_end_margin = 2
		lb.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		lb.outline_size = 8
		lb.position = Vector3(0, 2.35 / sc2, 0)
		lb.modulate = Color(1, 0.4, 0.4)
		lb.no_depth_test = false
		node.add_child(lb)
		n.label = lb
		n.label_name = opts.get("name", "")
		update_bar(n)
	npcs.append(n)
	return n

func update_bar(n:Dictionary) -> void:
	if n.label == null:
		return
	var k = clampi(int(ceil(n.hp / n.max * 8.0)), 0, 8)
	var nmx: String = n.get("label_name", "")
	n.label.text = (nmx + "\n" if nmx != "" else "") + "■".repeat(k) + "□".repeat(8 - k)

# ------------------------------------------------------------------ traffic
func spawn_traffic() -> void:
	traffic.clear()
	if is_interior():
		return
	if street_nodes.size() < 3:
		return
	var n: int = {"village": 2, "city": 12, "capital": 12, "core": 20}.get(se.kind, 8)
	var ids = D.SKIMS.keys()
	for i in n:
		var a = r.randi_range(0, street_nodes.size() - 1)
		if street_adj[a].is_empty():
			continue
		var b: int = street_adj[a][r.randi_range(0, street_adj[a].size() - 1)]
		var paint: int = [0xe04a4a, 0x3a7bd5, 0x2fae6a, 0xf2c14e, 0xe8e8e8, 0x2b2f3a, 0xff8a3d, 0x8e5bd6][r.randi_range(0, 7)]
		var node = Vox.skim_model(ids[r.randi_range(0, ids.size() - 1)], paint)
		root.add_child(node)
		# a driver (none drawn inside the closed-top models: tinted glass hides them)
		var drv = Vox.npc(D.SPECIES[r.randi_range(0, D.SPECIES.size() - 1)], 0xc68a5f, paint, 0x2b3245, false)
		var dp = Anim.base()
		Anim.seated(dp)
		Anim.apply(drv, dp, 0.0, 0.0, true)
		drv.position = node.get_meta("seat") - Vector3(0, Vox.HIP_Y - 0.15, 0)
		drv.visible = not node.get_meta("closed", false)
		node.get_meta("body").add_child(drv)
		traffic.append({"node": node, "a": a, "b": b, "t": r.randf(), "spd": r.randf_range(10, 18), "v": 0.0, "yaw": 0.0, "ph": r.randf() * TAU})

func update_traffic(dt:float) -> void:
	for c in traffic:
		var pa: Vector2 = street_nodes[c.a]
		var pb: Vector2 = street_nodes[c.b]
		var L = maxf(0.5, pa.distance_to(pb))
		var dir = (pb - pa) / L
		var lane = dir.rotated(PI / 2) * -2.6
		var pos2 = pa.lerp(pb, c.t) + lane
		# stop for people (and you) standing in the road
		var blocked := false
		var ahead := Vector3(pos2.x + dir.x * 5.0, 0, pos2.y + dir.y * 5.0)
		var me_p = me_pos()
		if Vector2(ahead.x - me_p.x, ahead.z - me_p.z).length() < 4.0:
			blocked = true
		c.v = move_toward(c.v, 0.0 if blocked else c.spd, dt * (30.0 if blocked else 8.0))
		c.t += c.v * dt / L
		if c.t >= 1.0:
			var nb: Array = street_adj[c.b]
			var nxt: int = c.a
			# pick any other street out of this junction (never a re-roll loop: a junction whose
			# only links lead back where we came from used to spin here forever and freeze the game)
			var ways: Array = []
			for w in nb:
				if int(w) != c.a and int(w) != c.b and not ways.has(w):
					ways.append(w)
			if not ways.is_empty():
				nxt = int(ways[randi() % ways.size()])
			elif not nb.is_empty():
				nxt = int(nb[0])
			c.a = c.b
			c.b = nxt
			c.t = 0.0
		c.yaw = lerp_angle(c.yaw, atan2(dir.x, dir.y), minf(1.0, dt * 4.0))
		var node: Node3D = c.node
		node.position = Vector3(pos2.x, ground_at(pos2.x, pos2.y) + 1.1 + sin(main.game_t * 2.0 + c.ph) * 0.07, pos2.y)
		node.rotation = Vector3(-clampf(c.v - c.spd * 0.5, -3, 3) * 0.004, c.yaw, 0)
		Vox.skim_thrust(node, c.v / maxf(1.0, c.spd), 0.0, main.game_t)
		# your skimmer bumps theirs
		if main.mode == "car" and Vector2(car_p.x - node.position.x, car_p.z - node.position.z).length() < 2.6 and absf(car_spd) > 6.0:
			car_spd *= -0.4
			car_v *= -0.4
			Sfx.play("thump", 0.6)
			main.ui.shake(0.25)

func street_near(rad:float) -> Vector3:
	for k in 40:
		var p = rand_street()
		if Vector2(p.x, p.z).length() < rad:
			return p
	return rand_street()

func spawn_people() -> void:
	if se.kind == "sanctuary":
		await spawn_sanctuary()
		return
	# a shopkeeper behind every counter
	for room in shop_rooms:
		if slice_due(): await next_slice()
		var kp: Vector3 = room.keeper
		var opts = {"name": D.who(r), "role": room.kind}
		if room.kind == "hub" and se.hub != "":
			opts.robed = true
			opts.shirt = D.FAC[se.hub].robe
		var kpn = add_npc("keeper", kp, opts)
		kpn.yaw = atan2(room.face.x, room.face.z)
		kpn.node.rotation.y = kpn.yaw
		# a customer or two browsing
		for c2 in r.randi_range(0, 2):
			# Keep patrons beside the aisle, clear of displays and the till.
			var aisle := 3.9 if room.kind == "dealer" else minf(3.0, room.w / 2 - 4.0)
			var bp: Vector3 = room.to_w.call(Vector3(aisle if c2 else -aisle, 0, r.randf_range(-2.0, 0.5)))
			if not free_at(bp.x, bp.z, 0.35, 0):
				continue
			var cu = add_npc("patron", bp)
			cu.yaw = r.randf() * TAU
		if room.kind == "cantina":
			fill_cantina(room)
	# townsfolk: busy streets, plus groups chatting around the plaza
	var counts = {"village": 22, "city": 64, "capital": 64, "core": 84, "station": 30, "freighter": 8, "deck": 0}
	var groups: int = {"village": 3, "city": 7, "capital": 8, "core": 10, "station": 4}.get(se.kind, 0)
	for gi in groups:
		var gc := Vector3(plaza.x, 0, plaza.y) + Vector3(r.randf_range(-1, 1), 0, r.randf_range(-1, 1)).normalized() * r.randf_range(8.0, 26.0)
		if hgt(gc.x, gc.z) != 0:
			continue
		var gn := r.randi_range(2, 3)
		for j in gn:
			var a := j * TAU / gn + r.randf() * 0.4
			var gp := gc + Vector3(cos(a), 0, sin(a)) * 0.9
			if hgt(gp.x, gp.z) != 0:
				continue
			act_npc("patron", gp, atan2(gc.x - gp.x, gc.z - gp.z), "chat", {})
	for i in counts.get(se.kind, 20):
		if slice_due(): await next_slice()
		var n = add_npc("civ", rand_street())
		n.tgt = rand_street()
	# guards
	var wanted = Game.wanted_here() > 0
	for i in {"village": 2, "city": 5, "capital": 6, "core": 8, "station": 3, "freighter": 0, "deck": 0}.get(se.kind, 4):
		var g = add_npc("guard", street_near(70.0),
			{"sp": D.SPECIES[0], "shirt": 0x3a5a8a, "pants": 0x1d2a46, "helm": "trhelm", "gun": true, "hp": 60.0, "hostile": wanted, "ranged": true, "bar": true, "name": "Guard"})
		g.tgt = rand_street()
	# faction adepts in hub cities
	if se.hub != "":
		var f: Dictionary = D.FAC[se.hub]
		var hostile_adepts: bool = Game.s.fac != "" and Game.s.fac != se.hub
		for i in (18 if se.kind == "capital" else 4):
			var a = add_npc("adept", street_near(60.0),
				{"robed": true, "shirt": f.robe, "hood": f.robe, "blade": f.col, "hp": 80.0, "hostile": hostile_adepts, "bar": hostile_adepts, "name": "Adept"})
			a.tgt = a.pos
	# job givers
	var ng: int = {"village": 3, "city": 6, "capital": 7, "core": 9, "station": 3, "freighter": 0, "deck": 0}.get(se.kind, 4)
	var visits = int(Game.s.visits.get(se.id, 0)) + 1
	Game.s.visits[se.id] = visits
	var q = Game.s.quest
	var my_giver_placed := false
	for i in ng:
		var gr = D.rng(int(se.seed) + visits * 131 + i * 17)
		var good = gr.randf() < (0.6 if Game.s.karma >= 0 else 0.45)
		var fac = se.hub if (se.hub != "" and gr.randf() < 0.4) else ""
		var gq = Game.make_quest(se, gr, good, fac)
		var p = rand_street()
		var g2 = add_npc("giver", p, {"name": D.who(gr)})
		g2.quest = gq
		g2.tgt = p
		var lab := Label3D.new()
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.font_size = 64
		lab.font = Game.pixel_font(true)
		lab.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		lab.pixel_size = 0.004
		lab.visibility_range_begin = 3.2
		lab.visibility_range_begin_margin = 0.64
		lab.outline_size = 8
		lab.no_depth_test = false
		lab.visibility_range_end = 38.0
		lab.visibility_range_end_margin = 6.0
		lab.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		lab.text = "!\n%s %s%d" % ["GOOD DEED" if gq.good else "BAD DEED", "+" if gq.karma > 0 else "-", absi(int(gq.karma))]
		lab.modulate = Color(1, 0.82, 0.25) if gq.good else Color(1, 0.35, 0.4)
		lab.position = Vector3(0, 2.6, 0)
		g2.node.add_child(lab)
		g2.label2 = lab
	if q != null and q.st == se.id and q.has("gx"):
		var g3 = add_npc("giver", Vector3(q.gx, 0, q.gz), {"name": q.gname})
		g3.quest = q
		g3.mine = true
		my_giver_placed = true
		var lab2 := Label3D.new()
		lab2.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab2.font_size = 64
		lab2.font = Game.pixel_font(true)
		lab2.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		lab2.pixel_size = 0.004
		lab2.visibility_range_begin = 3.2
		lab2.visibility_range_begin_margin = 0.64
		lab2.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		lab2.visibility_range_end = 38
		lab2.outline_size = 10
		lab2.text = "?\nYOUR JOB"
		lab2.modulate = Color(0.5, 1, 0.6)
		lab2.position = Vector3(0, 2.6, 0)
		g3.node.add_child(lab2)
		g3.label2 = lab2
	if my_giver_placed:
		pass

# ------------------------------------------------------------------ jobs in the world
func start_trial(q:Dictionary) -> void:
	if Game.s.quest != null: return
	Game.s.quest = q
	build_objective()
	Game.save()
	Game.changed.emit()
	var speaker := "Aveline" if q.good else "Vharruk"
	main.ui.cutscene([{"who":speaker,"col":D.FAC[q.fac].col,"text":q.text}],q.fac)

## What to say when a job's objective is done: faction duties report to a hub, jobs to their giver.
func done_msg(q:Dictionary, giver_msg:String) -> String:
	if q.get("temple", false):
		return "Done. Report to any %s hub." % D.FAC[q.fac].n
	return giver_msg

## Enemy-faction fighters for duties (shrine guards, ambushers).
func faction_foe(fid:String, p:Vector3, nm:String, ranged:bool) -> Dictionary:
	var f: Dictionary = D.FAC[fid]
	var o := {"hostile": true, "bar": true, "hp": 60.0, "name": nm, "shirt": f.robe, "robed": not ranged}
	if ranged:
		o.ranged = true
		o.gun = true
		o.helm = "trhelm"
		o.shirt = 0x3a3f4a
	else:
		o.blade = f.col
	var n = add_npc("foe", p, o)
	n.tgt = n.pos
	n.home = p
	return n

## A duty's shrine: light it (Lumen) or snuff it (Umbral). Twists bring the other side running.
func use_shrine() -> void:
	var q = Game.s.quest
	for g in objective.get("guards", []):
		if not g.dead:
			main.ui.toast("The shrine's guards won't let you near it. Deal with them first.", "w")
			return
	var light: OmniLight3D = objective.light
	var flame: MeshInstance3D = objective.flame
	if q.good:
		flame.visible = true
		light.light_energy = 3.0
		pop("The beacon burns again", objective.pos + Vector3(0, 3.2, 0), Color(1, 0.9, 0.5))
	else:
		flame.visible = false
		light.light_energy = 0.0
		pop("Darkness", objective.pos + Vector3(0, 3.2, 0), Color(0.9, 0.4, 0.5))
	Sfx.play("coin")
	var tw: String = q.get("twist", "")
	if tw in ["ambush", "reinforce"]:
		q.twist = ""
		var foe_f := Game.enemy_of(str(q.fac))
		var foes := []
		for i in 3 + (1 if tw == "reinforce" else 0):
			var ang := TAU * i / 4.0
			foes.append(faction_foe(foe_f, objective.pos + Vector3(cos(ang) * 11.0, 0, sin(ang) * 11.0), ("Order " if foe_f == "lumen" else "Covenant ") + ("warden" if i % 2 else "adept"), i % 2 == 1))
		main.ui.toast(("It was a trap: the %s were waiting for someone to light it!" if q.good else "The %s come running to defend their shrine!") % D.FAC[foe_f].n, "b")
		objective = {"k": "fight", "pos": objective.pos, "foes": foes, "captive": null}
		return
	q.state = "return"
	objective = null
	main.ui.toast(done_msg(q, ""), "g")
	Game.save()
	Game.changed.emit()

func build_objective() -> void:
	objective = null
	var q = Game.s.quest
	if q == null or q.st != se.id or q.state != "go":
		return
	match q.t:
		"shrine":
			var ps = street_far(90, 320) if int(q.get("step", -1)) >= 0 else street_far(40, 160)
			var fcol: int = D.FAC[q.fac].col
			var shrine := Node3D.new()
			shrine.position = ps
			root.add_child(shrine)
			var base := MeshInstance3D.new()
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(1.6, 0.5, 1.6)
			base.mesh = bm2
			base.position.y = 0.25
			base.material_override = Vox.tint(0xb9b2a2 if q.good else 0x2a2630)
			shrine.add_child(base)
			var pillar := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.7, 1.6, 0.7)
			pillar.mesh = pm
			pillar.position.y = 1.3
			pillar.material_override = Vox.tint(0xd9d2c0 if q.good else 0x3a3440)
			shrine.add_child(pillar)
			var flame := MeshInstance3D.new()
			var fm := BoxMesh.new()
			fm.size = Vector3(0.45, 0.6, 0.45)
			flame.mesh = fm
			flame.position.y = 2.45
			flame.rotation.y = PI / 4
			flame.material_override = Vox.glow(fcol if q.good else D.FAC["lumen"].col, 3.0)
			flame.visible = not q.good   # Lumen shrines start dark; Umbral targets are Order beacons, burning
			shrine.add_child(flame)
			var light := OmniLight3D.new()
			light.position.y = 2.6
			light.omni_range = 9.0
			light.light_color = D.col(D.FAC["lumen"].col)
			light.light_energy = 0.0 if q.good else 3.0
			shrine.add_child(light)
			var guards := []
			if int(q.n) > 0:
				var gf := Game.enemy_of(str(q.fac))
				for i in int(q.n):
					var ang := TAU * i / float(q.n)
					guards.append(faction_foe(gf, ps + Vector3(cos(ang) * 4.0, 0, sin(ang) * 4.0), "Shrine guard", i % 2 == 0))
			objective = {"k": "shrine", "pos": ps, "node": shrine, "flame": flame, "light": light, "guards": guards}
		"fetch", "steal":
			var p = street_far(80, 320)
			var m := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.6, 0.6, 0.6)
			m.mesh = bm
			m.material_override = Vox.glow(0xffd23f if q.good else 0xff4060, 2.5)
			m.position = p + Vector3(0, 0.8, 0)
			root.add_child(m)
			objective = {"k": "item", "pos": p, "node": m}
		"medicine", "envoy", "recruit":
			var p2 = street_far(80, 300)
			var n = add_npc("patient", p2, {"name": q.patient})
			n.tgt = p2
			objective = {"k": "patient", "pos": p2, "npc": n}
		"escort":
			var vip = add_npc("captive", mp + Vector3(2, 0, 2), {"name": q.vip, "shirt": 0xe8c870})
			vip.follow = true
			var dest = Vector3.ZERO
			for d in doors:
				if d.kind == "market":
					dest = d.get("front", d.pos)
			if dest == Vector3.ZERO and not doors.is_empty():
				dest = doors[0].get("front", doors[0].pos)
			objective = {"k": "escort", "pos": dest, "vip": vip, "start": mp, "ambushed": false}
		"race":
			var cps := []
			var last := Vector3(0, 0, half)
			for i in 7:
				var c = rand_street()
				for k in 20:
					if c.distance_to(last) > 80.0:
						break
					c = rand_street()
				cps.append(c)
				last = c
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 3.6
			tm.outer_radius = 4.4
			ring.mesh = tm
			ring.material_override = Vox.glow(0xffd23f, 2.5)
			ring.rotation_degrees = Vector3(90, 0, 0)
			root.add_child(ring)
			objective = {"k": "race", "pos": cps[0], "cps": cps, "i": 0, "t": 75.0, "on": false, "ring": ring}
		"courier":
			var pc = street_far(90, 320)
			var rc = add_npc("patient", pc, {"name": q.patient})
			rc.tgt = pc
			objective = {"k": "courier", "pos": pc, "npc": rc, "t": float(q.get("remaining",120.0))}
		"duel":
			var pd = street_near(50.0)
			var du = add_npc("foe", pd, {"name": q.target, "hp": 180.0, "hostile": false, "bar": true, "blade": 0xff8a3a, "shirt": 0x8a2a6a})
			du.tgt = pd
			du.home = pd
			du.duelist = true
			objective = {"k": "fight", "pos": pd, "foes": [du], "captive": null}
		"frame":
			for d in doors:
				if d.kind == "service":
					objective = {"k": "door", "pos": d.pos, "door": "service"}
			if objective == null and doors.size() > 0:
				objective = {"k": "door", "pos": doors[0].pos, "door": doors[0].kind}
		"clear", "rescue", "bounty", "hit", "jailbreak", "hunt":
			var p3 = street_far(110, 340)
			var foes := []
			var cnt: int = maxi(1, int(q.n))
			for i in cnt:
				var o = {"hostile": true, "bar": true, "hp": 45.0}
				match q.t:
					"clear":
						if q.has("campaign"):
							# the enemy faction's garrison: armoured troopers and robed adepts
							var gf: Dictionary = D.FAC[Game.enemy_of(str(Game.s.get("leader", "")))]
							o.name = "Garrison trooper" if i % 2 == 0 else "Garrison adept"
							o.shirt = gf.robe if i % 2 else 0x3a3f4a
							o.robed = i % 2 == 1
							o.hp = 70.0
							if i % 2 == 0:
								o.helm = "trhelm"
								o.ranged = true
								o.gun = true
							else:
								o.blade = gf.col
						else:
							o.sp = D.SPECIES[1]
							o.name = "Vermin"
							o.shirt = 0x5a6a3a
					"rescue":
						o.name = "Thug"
						o.shirt = 0x3a3a3a
						o.ranged = i % 2 == 0
						o.gun = o.ranged
					"bounty", "hunt":
						o.name = q.target if i == 0 else "Goon"
						o.hp = 110.0 if i == 0 else 50.0
						o.ranged = true
						o.gun = true
						o.shirt = 0x8a2a2a
					"hit":
						o.name = q.target if i == 0 else "Bodyguard"
						o.hp = 70.0
						o.ranged = i > 0
						o.gun = i > 0
						o.hostile = i > 0
					"jailbreak":
						o.name = "Warden"
						o.sp = D.SPECIES[0]
						o.shirt = 0x3a5a8a
						o.helm = "trhelm"
						o.ranged = true
						o.gun = true
						o.hp = 60.0
				var f = add_npc("foe", p3 + Vector3(r.randf_range(-5, 5), 0, r.randf_range(-5, 5)), o)
				f.tgt = f.pos
				f.home = p3
				foes.append(f)
			var cap = null
			if q.t in ["rescue", "jailbreak"]:
				cap = add_npc("captive", p3 + Vector3(1, 0, 1), {"name": q.captive})
				cap.tgt = cap.pos
			objective = {"k": "fight", "pos": p3, "foes": foes, "captive": cap}
		"extort", "sabotage":
			var want = "market" if q.t == "extort" else "service"
			for d in doors:
				if d.kind == want:
					objective = {"k": "door", "pos": d.pos, "door": want}
			if objective == null and doors.size() > 0:
				objective = {"k": "door", "pos": doors[0].pos, "door": doors[0].kind}

func quest_waypoint():
	var q = Game.s.quest
	if q == null or q.st != se.id:
		return null
	if q.state == "return":
		if q.get("temple",false):
			for door in doors:
				if door.kind=="hub" and str(se.get("hub", "")) == str(q.fac):
					return {"p":door.pos,"t":"Report at "+door.name}
			return null
		for n in npcs:
			if n.kind == "giver" and n.get("mine", false):
				return {"p": n.pos, "t": "Return to " + n.name}
		return null
	if objective == null:
		return null
	return {"p": objective.pos, "t": q.obj}

func check_objective() -> void:
	var q = Game.s.quest
	if objective == null or q == null or q.state != "go":
		return
	if objective.k == "fight":
		var alive := 0
		for f in objective.foes:
			if not f.dead:
				alive += 1
		# a beaten target may beg for mercy
		if q.get("twist", "") == "plea" and not objective.get("pled", false) and objective.foes.size() > 0:
			var boss = objective.foes[0]
			if not boss.dead and boss.hp < boss.max * 0.3:
				objective.pled = true
				boss.hostile = false
				boss.stun = 999.0
				for f in objective.foes:
					f.hostile = false
				var spare = func():
					boss.stun = 0.0
					boss.kind = "civ"
					boss.dead = false
					boss.flee = 10.0
					objective.foes.erase(boss)
					for f in objective.foes:
						f.flee = 10.0
						f.kind = "civ"
					objective.foes.clear()
					Game.karma(8, "showed mercy")
					q.reward = int(q.reward * (1.25 if q.t in ["bounty", "hunt"] else 0.5))
					main.ui.toast("They run. You did the decent thing." + (" Bringing them in alive pays extra." if q.t in ["bounty", "hunt"] else ""), "g")
				var finish = func():
					boss.stun = 0.0
					hit_npc(boss, 999.0, Vector3.ZERO)
					Game.karma(-4, "showed no mercy")
				main.ui.choice(boss.name + " begs", "\"Wait! Please! I was set up, I swear. Let me go and you'll never see me again.\"",
					[{"t": "Spare them", "sub": "Good deed · karma +8", "fn": spare}, {"t": "Finish it", "sub": "karma -4", "fn": finish}])
				return
		if alive == 0 and q.get("twist", "") == "reinforce" and not objective.get("reinforced", false):
			objective.reinforced = true
			main.ui.toast("It was a trap! More of them are coming!", "b")
			for i in 3:
				var o2 = {"hostile": true, "bar": true, "hp": 55.0, "name": "Reinforcement", "ranged": i != 1, "gun": i != 1, "shirt": 0x3a3a3a}
				var f2 = add_npc("foe", objective.pos + Vector3(randf_range(-14, 14), 0, randf_range(-14, 14)), o2)
				f2.tgt = f2.pos
				f2.home = objective.pos
				objective.foes.append(f2)
			return
		if alive == 0 and q.get("twist", "") == "turncoat" and objective.captive != null and not objective.get("turned", false):
			objective.turned = true
			var cp2 = objective.captive
			cp2.kind = "foe"
			cp2.hostile = true
			cp2.ranged = true
			cp2.hp = 70.0
			cp2.max = 70.0
			var w2 = Vox.weapon_mesh("pistol")
			Vox.hold(w2, "pistol")
			Vox.hand(cp2.node).add_child(w2)
			cp2.node.set_meta("gun", w2)
			objective.foes.append(cp2)
			objective.captive = null
			pop("Sucker!", cp2.pos + Vector3(0, 2.4, 0), Color(1, 0.4, 0.4))
			main.ui.toast("%s was one of them all along!" % cp2.name, "b")
			return
		if alive == 0 and q.t == "hunt":
			Game.s.quest = q
			Game.finish_quest(true)
			main.ui.toast("Bounty collected!", "g")
			objective = null
			return
		if alive == 0:
			q.state = "return"
			match q.t:
				"hit": job_crime("murder", 2)
				"jailbreak": job_crime("a jailbreak", 2)
			if objective.captive != null:
				pop("Thank you!", objective.captive.pos + Vector3(0, 2.4, 0), Color(0.6, 1, 0.6))
				objective.captive.kind = "civ"
				objective.captive.tgt = rand_street()
			if not q.get("auto",false): main.ui.toast(done_msg(q, "Done! Return to the job giver for your reward."), "g")
			objective = null
			Game.changed.emit()

func check_special(dt:float) -> void:
	var q = Game.s.quest
	if objective == null or q == null or q.state != "go":
		return
	match objective.k:
		"fight":
			for f in objective.foes:
				if f.get("duelist", false) and not f.hostile and not f.dead and f.pos.distance_to(mp) < 9.0 and not objective.get("pled", false):
					f.hostile = true
					pop("En garde!", f.pos + Vector3(0, 2.4, 0), Color(1, 0.8, 0.4))
					Sfx.talk(str(f.sp))
		"escort":
			var vip = objective.vip
			if vip.dead:
				main.ui.toast("%s didn't make it. The job is off." % q.vip, "b")
				Game.s.quest = null
				objective = null
				return
			var to_me2: Vector3 = mp - vip.pos
			if Vector2(to_me2.x, to_me2.z).length() > 3.0:
				vip.pos += Vector3(to_me2.x, 0, to_me2.z).normalized() * 5.0 * dt
				vip.yaw = atan2(to_me2.x, to_me2.z)
			var total: float = objective.start.distance_to(objective.pos)
			if not objective.ambushed and vip.pos.distance_to(objective.pos) < total * 0.55:
				objective.ambushed = true
				main.ui.toast("Ambush!", "b")
				for i in 3:
					var f = add_npc("foe", vip.pos + Vector3(randf_range(-12, 12), 0, randf_range(-12, 12)), {"hostile": true, "bar": true, "hp": 50.0, "name": "Assassin", "ranged": true, "gun": true, "shirt": 0x1d1d22})
					f.tgt = f.pos
					f.home = f.pos
			if vip.pos.distance_to(objective.pos) < 5.0:
				if q.get("twist", "") == "betray":
					main.ui.toast("%s pays you... in counterfeit credits, and laughs as the doors close." % q.vip, "b")
					q.reward = 0
					Game.karma(2, "kept someone alive anyway")
				vip.follow = false
				q.state = "return"
				objective = null
				main.ui.toast(done_msg(q, "Delivered safely. Return to the job giver."), "g")
				Game.changed.emit()
		"race":
			var ring: Node3D = objective.ring
			var cp: Vector3 = objective.cps[objective.i]
			ring.position = Vector3(cp.x, ground_at(cp.x, cp.z) + 4.4, cp.z)
			ring.rotation.y += dt
			if not objective.on:
				if main.mode == "car":
					objective.on = true
					main.ui.toast("GO! %d checkpoints, %d seconds." % [objective.cps.size(), int(objective.t)], "g")
				return
			objective.t -= dt
			main.ui.prompt("RACE · checkpoint %d/%d · %d s" % [objective.i + 1, objective.cps.size(), int(objective.t)])
			if Vector2(car_p.x - cp.x, car_p.z - cp.z).length() < 6.0:
				objective.i += 1
				Sfx.play("coin")
				if objective.i >= objective.cps.size():
					ring.queue_free()
					q.state = "return"
					objective = null
					main.ui.toast("You won the race! Collect your purse from the job giver.", "g")
					Game.changed.emit()
					return
				objective.pos = objective.cps[objective.i]
			if objective.t <= 0.0:
				main.ui.toast("Too slow! Hop out and back in your skimmer to try the race again.", "w")
				objective.t = 75.0
				objective.i = 0
				objective.on = false
				objective.pos = objective.cps[0]
		"courier":
			objective.t -= dt
			if q.get("temple",false): q.remaining = maxf(0,objective.t)
			if objective.t <= 0.0:
				main.ui.toast("Dispatch expired. Return to the temple to retry." if q.get("temple",false) else "Too late. The wedding is off and it's sort of your fault.", "b")
				Game.s.quest = null
				objective = null
				Game.save()
				Game.changed.emit()
				return
			main.ui.prompt("Letter for %s · %d s left" % [q.patient, int(objective.t)])

func accept_quest(g:Dictionary) -> void:
	var q: Dictionary = g.quest
	if Game.s.quest != null:
		main.ui.toast("You already have a job. Finish or drop it first.", "w")
		return
	if q.t == "donate":
		if Game.s.credits < q.cost:
			main.ui.toast("You can't afford that right now.", "w")
			return
		Game.s.credits -= q.cost
		Game.s.quest = q
		Game.finish_quest(false)
		pop("Bless you!", g.pos + Vector3(0, 2.4, 0), Color(0.6, 1, 0.6))
		remove_giver(g)
		return
	q.gx = g.pos.x
	q.gz = g.pos.z
	q.gname = g.name
	Game.s.quest = q
	g.mine = true
	g.label2.text = "?\nYOUR JOB"
	g.label2.modulate = Color(0.5, 1, 0.6)
	build_objective()
	Sfx.play("open")
	main.ui.toast("Job accepted: " + q.obj, "g")
	Game.changed.emit()

func remove_giver(g:Dictionary) -> void:
	if is_instance_valid(g.node):
		g.node.queue_free()
	npcs.erase(g)

func turn_in(g:Dictionary) -> void:
	Game.finish_quest(true)
	pop("Thanks, friend!", g.pos + Vector3(0, 2.4, 0), Color(0.6, 1, 0.6))
	set_expr(1, 2.0)
	remove_giver(g)

## Remove the current objective's marker and enemies without touching the job itself (cheats).
func drop_objective_only() -> void:
	if objective == null:
		return
	if objective.has("node") and is_instance_valid(objective.node):
		objective.node.queue_free()
	for f in objective.get("foes", []) + objective.get("guards", []):
		f.dead = true
		f.dead_t = 0.0
	objective = null

func drop_quest() -> void:
	if Game.s.quest == null:
		return
	if objective != null and objective.has("node") and is_instance_valid(objective.node):
		objective.node.queue_free()
	objective = null
	Game.s.quest = null
	Game.save()
	main.ui.toast("Job dropped.", "w")
	Game.changed.emit()

# ------------------------------------------------------------------ entering modes
func home_pad() -> int:
	for p in pads:
		if not p.occ:
			return p.i
	return 0

func free_pad_near(p:Vector3):
	var best = null
	var bd = 1e9
	for pd in pads:
		if pd.occ:
			continue
		var d = Vector2(p.x - pd.pos.x, p.z - pd.pos.z).length()
		if d < bd:
			bd = d
			best = pd
	return best

func ensure_ship() -> void:
	# rebuild if the player has changed ships since this model was made
	if ship != null and is_instance_valid(ship) and str(ship.get_meta("sid", "")) != str(Game.s.get("ship", "")):
		ship.queue_free()
		ship = null
	if ship == null or not is_instance_valid(ship):
		ship = Vox.ship(Game.ship().v, 1.0)
		ship.set_meta("sid", str(Game.s.get("ship", "")))
		root.add_child(ship)

func ensure_me() -> void:
	if me == null or not is_instance_valid(me):
		me = Vox.hero(Game.s.look)
		root.add_child(me)
		equip(Game.s.get("eq", "none"))

func start_surf() -> void:
	ensure_ship()
	sp = Vector3(0,1060,half+1550)
	sbas = Space_bfwd((Vector3(0,85,half)-sp).normalized())
	sspeed = clampf(main.space.speed,Game.stats().spd*0.7,Game.stats().spd*2.2)
	sthr = maxf(0.45,main.space.thr)
	ship.position = sp
	Vox.orient(ship, sbas)
	Vox.set_legs(ship, 0.0)
	ship.visible = true
	if car != null and is_instance_valid(car):
		car.visible = false
	main.ui.toast("Welcome to %s. Fly to a landing pad (glowing yellow ring) and press E." % se.name, "g")

func start_on_pad(i:int) -> void:
	snap_cam = true
	ensure_ship()
	home_i = i
	pads[i].occ = false
	sp = pads[i].pos + Vox.landing_offset(ship)
	sbas = Basis(Vector3.UP, PI)
	ship.position = sp
	Vox.orient(ship, sbas)
	Vox.park(ship)
	ship.get_meta("inner").rotation = Vector3.ZERO
	spawn_car()

## Cheat: park one of every skimmer model in a row in front of you (for comparing them).
var lineup_nodes := []
func skim_lineup() -> void:
	for n in lineup_nodes:
		if is_instance_valid(n):
			n.queue_free()
	lineup_nodes.clear()
	var fwd: Vector3 = cam_fwd()
	var right := Vector3(-fwd.z, 0, fwd.x)
	var ids = D.SKIMS.keys()
	for i in ids.size():
		var node = Vox.skim_model(ids[i])
		root.add_child(node)
		var p: Vector3 = mp + fwd * 11.0 + right * (float(i) - (ids.size() - 1) / 2.0) * 6.5
		node.position = Vector3(p.x, ground_at(p.x, p.z) + 1.0, p.z)
		node.rotation.y = atan2(fwd.x, fwd.z) + PI * 0.5 + 0.45
		Vox.skim_thrust(node, 0.6, 0.0, 0.0)
		var lab := Label3D.new()
		lab.text = D.SKIMS[ids[i]].n.to_upper()
		lab.font = Game.pixel_font(true)
		lab.font_size = 48
		lab.pixel_size = 0.01
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = Vector3(0, 2.6, 0)
		node.add_child(lab)
		lineup_nodes.append(node)

## Cheat: stand the hero and one of every species in a row in front of you, facing you.
func people_lineup() -> void:
	for n in lineup_nodes:
		if is_instance_valid(n):
			n.queue_free()
	lineup_nodes.clear()
	var fwd: Vector3 = cam_fwd()
	var right := Vector3(-fwd.z, 0, fwd.x)
	var models := []
	models.append(["You", Vox.hero(Game.s.get("look", {}))])
	for sp in D.SPECIES:
		models.append([sp.n, Vox.npc(sp, sp.col[0], D.SHIRT[models.size() % D.SHIRT.size()], D.PANTS[models.size() % D.PANTS.size()], false)])
	models.append(["Adept", Vox.npc(D.SPECIES[0], 0xc68a5f, 0xeeeae0, 0x2b3245, true)])
	for i in models.size():
		var node: Node3D = models[i][1]
		root.add_child(node)
		var p: Vector3 = mp + fwd * 5.0 + right * (float(i) - (models.size() - 1) / 2.0) * 1.05
		node.position = Vector3(p.x, ground_at(p.x, p.z), p.z)
		node.rotation.y = atan2(-fwd.x, -fwd.z)
		Anim.apply(node, Anim.base(), 0.0, 0.0, true)
		var lab := Label3D.new()
		lab.text = str(models[i][0]).to_upper()
		lab.font = Game.pixel_font(true)
		lab.font_size = 32
		lab.pixel_size = 0.006
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = Vector3(0, 2.15, 0)
		node.add_child(lab)
		lineup_nodes.append(node)

func spawn_car() -> void:
	if car != null and is_instance_valid(car):
		car.queue_free()
	car = Vox.skim_model(str(Game.s.get("skim", "drifter")))
	root.add_child(car)
	car_p = pads[home_i].pos + Vector3(16, 0, 0)
	car_p.y = 0
	car_yaw = PI
	car_v = Vector3.ZERO
	car_spd = 0.0
	car_boost = 0.0
	car_h = 1.2
	car_hv = 0.0
	car_tilt = Vector2.ZERO
	car_pitch = 0.0
	car_pitch_v = 0.0
	car.position = car_p + Vector3(0, car_h, 0)
	car.rotation.y = car_yaw
	Vox.skim_thrust(car, 0, 0, 0)

static func Space_bfwd(f:Vector3, up:Vector3 = Vector3.UP) -> Basis:
	var z = f.normalized()
	if absf(z.dot(up)) > 0.98:
		up = Vector3.RIGHT
	var x = up.cross(z).normalized()
	var y = z.cross(x).normalized()
	return Basis(x, y, z)

# ------------------------------------------------------------------ actions
func action(a:String) -> void:
	match main.mode:
		"pad":
			if a == "use": disembark()
			elif a == "space": take_off()
			elif a == "target" or a == "auto": main.ui.open_terminal(se)
		"surf":
			if a == "use": try_land()
			elif a == "auto": try_land(true)
		"land", "lift":
			if a == "skip" or a == "space": anim.t = anim.dur
		"foot":
			match a:
				"use": interact()
				"space": jump()
				"fire": attack()
				"block": block_press()
				"dodge": dodge()
				"q": power()
				"swap": cycle_weapon(1)
				"wprev": cycle_weapon(-1)
				"w1": equip_if("pistol")
				"w2": equip_if("rifle")
				"w3": equip_if("blade")
				"w0": equip("none")
		"car":
			if a == "use": exit_car()

func disembark() -> void:
	snap_cam = true
	ensure_me()
	me.visible = true
	mp = pads[home_i].pos + Vector3(0, -0.5, -16)
	mp.y = ground_at(mp.x, mp.z)
	me.position = mp
	cam_yaw = 0.0
	main.set_mode("foot")
	Sfx.play("door")

func board() -> void:
	if me:
		me.visible = false
	main.set_mode("pad")
	Sfx.play("door")

## Docking at a station: start outside the hangar bay, fly in through the force field, set down on the pad.
func start_dock_in() -> void:
	ensure_ship()
	home_i = 0
	var pd: Dictionary = pads[0]
	var mouth: Vector3 = dock_mouth if dock_mouth != null else pd.pos + Vector3(0, 8, 30)
	sp = main.space.pos + main.space.position
	sbas = main.space.bas
	ship.position = sp
	Vox.orient(ship,sbas)
	Vox.set_legs(ship,0.0)
	ship.visible = true
	snap_cam = false
	var staging := mouth + Vector3(0,0,165)
	var detour: bool = sp.z < mouth.z+80 and (absf(sp.x)>28 or sp.z < mouth.z)
	if not detour and sp.z < staging.z and absf(sp.x)<26:
		staging = sp.lerp(mouth,0.44)
		staging.x = 0
		staging.y = mouth.y
	anim = {"k":"land","t":0.0,"dur":11.0 if detour else 7.8,"from":sp,"stage":staging,"detour":detour,"mid":pd.pos+Vector3(0,7,0),"to":pd.pos+Vox.landing_offset(ship),"b0":sbas}
	main.set_mode("land")

func take_off() -> void:
	if is_interior():
		# hop off the pad and swing round to face the hangar bay
		anim = {"k": "lift", "t": 0.0, "dur": 2.6, "from": sp, "to": sp + Vector3(0, 6, 0), "yaw0": PI, "yaw1": 0.0}
	else:
		anim = {"k": "lift", "t": 0.0, "dur": 3.2, "from": sp, "to": sp + Vector3(0, 45, 0)}
	pads[home_i].occ = false
	main.set_mode("lift")
	Sfx.play("thump")

func try_land(auto:bool = false) -> void:
	var pd = pads[home_i] if auto and home_i >= 0 and home_i < pads.size() and not pads[home_i].occ else free_pad_near(sp)
	if pd == null:
		return
	var hd = Vector2(sp.x - pd.pos.x, sp.z - pd.pos.z).length()
	if not auto and (hd > 520.0 or sp.y > 480.0):
		main.ui.toast("Fly closer to a landing pad (the glowing yellow rings south of town).", "w")
		return
	main.stop_orbit_view()
	home_i = pd.i
	var above: Vector3 = pd.pos + Vector3(0, 60, 0)
	anim = {"k": "land", "t": 0.0, "dur": 7.0, "from": sp, "mid": above, "to": pd.pos + Vox.landing_offset(ship), "b0": sbas}
	main.set_mode("land")
	main.ui.toast("Autopilot: landing on pad %d" % (pd.i + 1), "g")

func within_use_range(p:Vector3, radius:float) -> bool:
	return Vector2(p.x - mp.x, p.z - mp.z).length_squared() < radius * radius

# Resolve both the HUD and the use button here, including overlapping pad targets.
func foot_target() -> Array:
	if is_instance_valid(car) and within_use_range(car_p, 3.2):
		return ["car", car, "Ride the skimmer"]
	if objective != null:
		if objective.k == "shrine" and within_use_range(objective.pos,2.8):
			return ["shrine",objective,"Light the beacon" if Game.s.quest.good else "Snuff the beacon"]
		if objective.k in ["courier","patient"] and within_use_range(objective.npc.pos,3.0):
			return ["npc",objective.npc,("Talk to " if Game.s.quest.t == "recruit" else "Deliver to ")+objective.npc.name]
		if objective.k == "item" and within_use_range(objective.pos, 2.5):
			return ["item", objective, "Pick it up"]
		if objective.k == "door" and within_use_range(objective.pos, 3.0):
			return ["objdoor", objective, "Shake them down" if Game.s.quest.t == "extort" else "Plant the device"]
	if se.kind=="capital":
		for door in doors:
			if door.kind=="hub" and within_use_range(door.pos,3.2):
				return ["door",door,"Speak at the altar · "+door.name]
	for pd in pads:
		if pd.has("term") and within_use_range(pd.term, 2.6):
			return ["term", pd, "Ship terminal (ships, upgrades, fuel, repairs)"]
	for pr in props_i:
		if within_use_range(pr.pos, float(pr.get("r", 1.9))) and not (pr.id == "audience" and (not ascension.is_empty() or (se != null and str(Game.s.get("leader", "")) == str(se.get("hub", ""))))):
			return ["prop", pr, pr.txt]
	if is_instance_valid(ship) and within_use_range(sp, float(ship.get_meta("len")) * 0.6 + 6.0):
		return ["ship", ship, "Board your ship"]
	var nearest := 2.8
	var target := ["", null, ""]
	for n in npcs:
		if n.dead or n.kind == "foe":
			continue
		if within_use_range(n.pos, nearest):
			nearest = Vector2(n.pos.x - mp.x, n.pos.z - mp.z).length()
			target = ["npc", n, "Talk to " + n.name if n.kind in ["giver", "patient", "keeper", "leader"] else "Chat"]
	nearest += 0.6
	for door in doors:
		if within_use_range(door.pos, nearest):
			nearest = Vector2(door.pos.x - mp.x, door.pos.z - mp.z).length()
			target = ["door", door, ("Shop · " if door.has("keeper") else "Enter ") + door.name]
	return target

func interact() -> void:
	var target := foot_target()
	var kind: String = target[0]
	var best = target[1]
	match kind:
		"shrine": use_shrine()
		"item":
			var q = Game.s.quest
			objective.node.queue_free()
			objective = null
			if q.get("twist", "") == "owner":
				q.twist = ""
				var owner_n = add_npc("civ", mp + Vector3(3, 0, 2), {"name": D.who(D.rng(randi()))})
				owner_n.tgt = owner_n.pos
				var give = func():
					Game.s.quest = null
					Game.karma(6, "gave it back to its real owner")
					Game.s.credits = int(Game.s.credits) + 100
					main.ui.toast("They press 100 cr into your hand and hug the %s." % q.item, "g")
					Game.changed.emit()
				var keep = func():
					q.state = "return"
					Game.karma(-3, "kept someone's belongings")
					main.ui.toast("You walk off with it. They shout after you.", "w")
					Game.changed.emit()
				main.ui.choice("\"Hey! That's mine!\"", "%s runs up, out of breath. \"That %s belonged to my mother! Whoever sent you lied to you.\"" % [owner_n.name, q.item],
					[{"t": "Give it back", "sub": "Good deed · karma +6 · job lost", "fn": give}, {"t": "Keep it for the job", "sub": "karma -3", "fn": keep}])
				return
			q.state = "return"
			Sfx.play("coin")
			main.ui.toast(done_msg(q, "Got the %s! Return to the job giver." % q.item), "g")
			Game.save()
			if q.t == "steal":
				job_crime("theft", 1)
			Game.changed.emit()
		"objdoor":
			var q2 = Game.s.quest
			objective = null
			q2.state = "return"
			var seen := witnessed()
			if q2.t == "extort":
				pop("Fine! Take it!", mp + Vector3(0, 2.5, 2), Color(1, 0.5, 0.5))
				job_crime("extortion", 1)
			elif q2.t == "frame":
				pop("...", mp + Vector3(0, 2.5, 2), Color(1, 1, 1))
				job_crime("planting evidence", 1)
			else:
				boom(mp + Vector3(0, 1, 4), 3.0)
				job_crime("sabotage", 2)
			main.ui.toast("Done. Get back to the job giver before the guards catch you!" if seen else "Done. Slip back to the job giver.", "w")
			Game.changed.emit()
		"npc":
			talk(best)
		"door":
			if best.kind == "yard":
				main.ui.open_shop("ship", se)
			else:
				main.ui.open_shop(best.kind, se)
			Sfx.play("door")
		"car":
			enter_car()
		"ship":
			board()
		"prop":
			use_prop(best)
		"term":
			main.ui.open_terminal(se)
			Sfx.play("door")
		_:
			pass

## Things to do inside shops.
func use_prop(pr:Dictionary) -> void:
	match pr.id:
		"jukebox":
			var songs = ["town", "space", "lumen", "umbral", "fight", "village", "station", "desert"]
			var k: String = songs[randi() % songs.size()]
			Sfx.force_music(k, 90.0)
			main.ui.toast("The jukebox clunks and starts playing.", "n")
		"drink":
			if int(Game.s.credits) >= 5:
				Game.s.credits = int(Game.s.credits) - 5
				Game.s.hp = minf(100.0, float(Game.s.hp) + 30.0)
				drunk_t = 20.0
				main.ui.toast("A fizzing blue drink. Health +30. The room tilts a little.", "g")
				Sfx.play("coin")
			else:
				main.ui.toast("The bartender wants 5 cr.", "w")
		"sanctum":
			main.enter_sanctuary(se, mp)
		"lift":
			var here: int = int(pr.get("floor", 0))
			var opts := []
			for fl in 3:
				var dest: int = fl
				if dest == here:
					continue
				var label: String = InteriorGen.SANCT_NAMES[dest] if (dest < 2 or se.hub == "lumen") else "Throne room"
				opts.append({"t": "Floor %d · %s" % [dest + 1, label], "fn": func(): lift_to(dest)})
			opts.append({"t": "Down to the street", "fn": func(): main.leave_sanctuary()})
			main.ui.choice("Lift", "Where to?", opts)
		"audience":
			var who := ""
			for n2 in npcs:
				if n2.get("leader", false) and not n2.dead:
					who = n2.name
					if se.hub == "lumen" and n2.name == D.LEADERS.lumen[0]:
						break
			if who == "":
				main.ui.open_war()
			else:
				main.ui.leader_talk(se.hub, who)
		"war":
			if Game.is_leader() and Game.s.leader == se.hub:
				main.ui.open_war()
			else:
				main.ui.toast("Markers for every system in the war. Only the faction's leader may move them.", "n")
		"rule":
			var lines2: Array = D.RULER_LINES[se.hub]
			main.ui.toast(lines2[randi() % lines2.size()], "g")
			main.ui.open_war()
		"seat":
			sitting = true
			mp = Vector3(pr.pos.x, mp.y, pr.pos.z)
			main.ui.toast("You sit down. Move to stand up.", "n")
		"haggle":
			var hk = "haggle_" + str(se.id)
			if Game.haggle_result(se) != 0:
				main.ui.toast("The trader is wise to your tricks today.", "w")
			elif randf() < 0.55:
				Game.s[hk] = {"day": Game.haggle_day(), "result": 1}
				main.ui.toast("You talked them down: 10% off at this market today.", "g")
			else:
				Game.s[hk] = {"day": Game.haggle_day(), "result": -1}
				main.ui.toast("\"Nice try.\" No discount today.", "w")
		"fitting":
			main.ui.open_shop("tailor", se, pr.outfit)
		"caf":
			Game.s.focus = 100.0
			main.ui.toast("Fresh caf · Focus restored", "g")
		"manifest":
			main.ui.open("manifest", "Cargo manifest", func():
				main.ui.note("%s    %d / %d cargo slots" % [Game.ship().n, Game.cargo_used(), Game.stats().cargo])
				for good in D.GOODS:
					var count := int(Game.s.cargo.get(good.id, 0))
					if count > 0:
						main.ui.card(good.n, "%d units" % count, "", [])
				if Game.cargo_used() == 0:
					main.ui.note("The cargo racks are empty. Visit a market to load goods."))
		"diagnostics":
			var stats := Game.stats()
			main.ui.toast("%s · Hull %d/%d · Fuel %d/%d · Cargo %d/%d" % [Game.ship().n, Game.s.hull, stats.hull, Game.s.fuel, stats.fuel, Game.cargo_used(), stats.cargo], "n")
		"quote":
			var good = D.good_by_id(pr.good)
			var buy := Game.market_buy_price(se, good.id)
			var sell := int(floor(Game.price(se, good.id) * 0.95))
			main.ui.toast("%s · Buy %d cr · Sell %d cr · In hold %d" % [good.n, buy, sell, Game.s.cargo.get(good.id, 0)], "n")
		"turntable":
			var ids := D.SKIMS.keys()
			pr.index = (pr.index + 1) % ids.size()
			pr.model.queue_free()
			var id: String = ids[pr.index]
			pr.model = Vox.skim_model(id)
			Vox.skim_thrust(pr.model, 0, 0, 0)
			pr.pivot.add_child(pr.model)
			var spec: Dictionary = D.SKIMS[id]
			pr.label.text = spec.n.to_upper()
			main.ui.toast("%s · %d km/h · %s" % [spec.n, int(spec.spd * 3.6), "Owned" if Game.s.skims.has(id) else D.cr(int(spec.p * Game.price_mul()))], "n")
		"meditate":
			Game.s.focus = 100.0
			Game.s.hp = 100.0
			main.ui.toast(D.pick(D.rng(randi()), D.VISIONS), "g")
		"board":
			main.ui.open_shop("bounty", se)
		"airlock", "helm":
			main.return_to_space()
		"rest":
			Game.s.hp = 100.0
			Game.s.focus = 100.0
			main.ui.flash(Color(0, 0, 0), 1.0)
			main.ui.toast("You sleep a few hours. Fully rested.", "g")
		"window":
			main.ui.toast("Ships drift past the glass, tiny and slow, lit by %s's star." % Game.gal[int(Game.s.sys)].name, "n")
		_:
			main.ui.open_shop(pr.get("shop", "market"), se)
	Sfx.play("tick", 0.4)

func talk(n:Dictionary) -> void:
	face_to(n.pos)
	Sfx.talk(str(n.get("sp", "human")), 0.7)
	if n.kind == "keeper":
		main.ui.open_shop(n.role if n.role != "yard" else "ship", se)
		Sfx.play("door")
		return
	if n.kind == "leader":
		main.ui.leader_talk(se.hub, n.name)
		return
	if n.kind == "patron" and str(n.get("role", "")) in ["lumen", "umbral"]:
		var lines: Array = D.RULER_LINES[n.role] if Game.s.get("leader", "") == n.role else D.MEMBER_LINES[n.role]
		pop(lines[randi() % lines.size()], n.pos + Vector3(0, 2.4, 0), D.col(D.FAC[n.role].col).lightened(0.4))
		return
	if n.kind == "patron":
		pop(D.LINES[randi() % D.LINES.size()].replace("{p}", Game.planet_of(se).name).replace("{c}", se.name).replace("{g}", D.GOODS[randi() % D.GOODS.size()].n.to_lower()).replace("{s}", D.SHIPS[randi() % D.SHIPS.size()].n), n.pos + Vector3(0, 2.4, 0), Color(1, 1, 1))
		return
	var q = Game.s.quest
	if n.kind == "giver":
		if n.get("mine", false) and q != null and q.state == "return":
			turn_in(n)
		elif n.get("mine", false):
			main.ui.toast("\"Still waiting on that, friend.\" (%s)" % q.obj, "w")
		else:
			main.ui.open_talk(n, self)
	elif n.kind == "patient":
		if objective == null or objective.get("npc") != n or q == null or q.state != "go":
			return
		var tw: String = q.get("twist", "")
		# twist: the person you were sent to was bait
		if tw == "ambush" and q.t in ["medicine", "envoy", "recruit"]:
			q.twist = ""
			pop("You fell for it!", n.pos + Vector3(0, 2.4, 0), Color(1, 0.4, 0.4))
			main.ui.toast("It was bait. It's an ambush!", "b")
			n.kind = "foe"
			n.hostile = true
			var foes = [n]
			for i in 2:
				var f
				if q.get("temple", false):
					f = faction_foe(Game.enemy_of(str(q.fac)), n.pos + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8)), "Agent", true)
				else:
					f = add_npc("foe", n.pos + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8)), {"hostile": true, "bar": true, "hp": 50.0, "name": "Thug", "ranged": true, "gun": true})
					f.tgt = f.pos
					f.home = f.pos
				foes.append(f)
			objective = {"k": "fight", "pos": n.pos, "foes": foes, "captive": null}
			return
		# twist: there's an answer to carry on to someone else
		if tw == "reply" and q.t in ["courier", "envoy"]:
			q.twist = ""
			var pc = street_far(60, 300)
			var who2 = D.who(D.rng(randi()))
			var rc = add_npc("patient", pc, {"name": who2})
			rc.tgt = pc
			q.patient = who2
			q.reward = int(q.reward * 1.4)
			if q.t == "courier":
				objective = {"k": "courier", "pos": pc, "npc": rc, "t": 80.0}
			else:
				objective = {"k": "patient", "pos": pc, "npc": rc}
				q.obj = "Carry the reply to " + who2
			pop("Take my answer to " + who2 + "!", n.pos + Vector3(0, 2.4, 0), Color(1, 1, 0.6))
			main.ui.toast("Twist: there's a reply to carry to %s. It pays more." % who2, "w")
			Game.changed.emit()
			return
		# twist: the promising recruit is working for the other side
		if tw == "spy" and q.t == "recruit":
			q.twist = ""
			var foe_n: String = D.FAC[Game.enemy_of(str(q.fac))].n
			var unmask = func():
				n.kind = "foe"
				n.hostile = true
				n.hp = 90.0
				n.max = 90.0
				var w = Vox.weapon_mesh("pistol")
				Vox.hold(w, "pistol")
				Vox.hand(n.node).add_child(w)
				n.node.set_meta("gun", w)
				n.ranged = true
				objective = {"k": "fight", "pos": n.pos, "foes": [n], "captive": null}
				pop("You'll never take me!", n.pos + Vector3(0, 2.4, 0), Color(1, 0.4, 0.4))
				Game.changed.emit()
			var let_in = func():
				q.reward = int(q.reward * 0.5)
				q.state = "return"
				objective = null
				main.ui.toast("They take the oath, smiling a little too widely. Half pay for a doubtful recruit.", "w")
				Game.changed.emit()
			main.ui.choice(n.name + " hesitates", "Their story doesn't add up, and there's a %s token sewn inside their sleeve. A spy." % foe_n,
				[{"t": "Unmask the spy", "sub": "They'll fight", "fn": unmask}, {"t": "Recruit them anyway", "sub": "Half reward", "fn": let_in}])
			return
		var thanks := {"medicine": "Oh, thank you!", "envoy": "Received. Tell them it will be done.", "recruit": "I'm in. When do we start?", "courier": "The wedding is ON!"}
		pop(thanks.get(q.t, "Thank you!"), n.pos + Vector3(0, 2.4, 0), Color(0.6, 1, 0.6))
		objective = null
		if q.get("temple", false):
			q.state = "return"
			main.ui.toast(done_msg(q, ""), "g")
			Game.save()
			Game.changed.emit()
		else:
			Game.finish_quest(true)
	elif n.kind == "captive":
		pop("Get me out of here!", n.pos + Vector3(0, 2.4, 0), Color(1, 1, 1))
	else:
		var k: int = Game.s.karma
		var line: String
		if k <= -40:
			line = D.MEAN[randi() % D.MEAN.size()]
		elif k >= 40 and randf() < 0.5:
			line = D.NICE[randi() % D.NICE.size()]
		else:
			line = D.LINES[randi() % D.LINES.size()].replace("{p}", Game.planet_of(se).name).replace("{c}", se.name).replace("{g}", D.GOODS[randi() % D.GOODS.size()].n.to_lower()).replace("{s}", D.SHIPS[randi() % D.SHIPS.size()].n)
		pop(line, n.pos + Vector3(0, 2.4, 0), Color(1, 1, 1))
		n.wait = 3.0
		n.yaw = atan2(mp.x - n.pos.x, mp.z - n.pos.z)

func alert_guards() -> void:
	for n in npcs:
		if n.kind == "guard" and not n.dead and n.pos.distance_to(mp) < WITNESS_R * 1.6:
			n.hostile = true
			if n.label:
				update_bar(n)

const WITNESS_R := 30.0

## Is a guard close enough to see what you just did?
func witnessed() -> bool:
	for n in npcs:
		if n.kind == "guard" and not n.dead and n.pos.distance_to(mp) < WITNESS_R:
			return true
	return false

## Crimes committed for a job only count if a guard saw them.
func job_crime(what:String, lvl:int) -> void:
	if witnessed():
		Game.crime(what, lvl)
		alert_guards()
	else:
		main.ui.toast("Clean work. Nobody saw a thing.", "g")

# ------------------------------------------------------------------ weapons and combat
func owned() -> Array:
	var a = ["none"]
	for k in ["pistol", "rifle", "blade"]:
		if Game.s.weap.get(k, false):
			a.append(k)
	return a

func cycle_weapon(dir:int) -> void:
	var o = owned()
	var i = o.find(Game.s.get("eq", "none"))
	equip(o[(i + dir + o.size()) % o.size()])

func equip_if(k:String) -> void:
	if Game.s.weap.get(k, false):
		equip(k)
	else:
		main.ui.toast("You don't own a %s yet. Armories sell them." % D.WEAP[k].n.to_lower(), "w")

func equip(k:String) -> void:
	Game.s.eq = k
	if weapon_node != null and is_instance_valid(weapon_node):
		weapon_node.queue_free()
	weapon_node = null
	if me == null or k == "none" or k == "":
		return
	weapon_node = Vox.weapon_mesh(k, int(Game.s.get("blade_col", 0x6ff0ff)))
	Vox.hold(weapon_node, k)
	Vox.hand(me).add_child(weapon_node)
	Sfx.play("ui")

func nearest_hostile(range_m:float, cone_deg:float, fwd_dir:Vector3):
	var best = null
	var bd = range_m
	for n in npcs:
		if n.dead or not n.hostile:
			continue
		var to: Vector3 = n.pos - mp
		var d = Vector2(to.x, to.z).length()
		if d > bd:
			continue
		if d > 2.0 and Vector2(to.x, to.z).normalized().dot(Vector2(fwd_dir.x, fwd_dir.z).normalized()) < cos(deg_to_rad(cone_deg)):
			continue
		bd = d
		best = n
	return best

func cam_fwd() -> Vector3:
	return Vector3(-sin(cam_yaw), 0, -cos(cam_yaw))

func attack() -> void:
	var eq: String = Game.s.get("eq", "none")
	if eq == "none":
		if Game.s.weap.get("pistol", false):
			equip("pistol")
		return
	if eq == "blade":
		if atk_t > 0.12:
			combo_t = 0.45
			return
		swing()
	else:
		shoot()

## Where the crosshair points: march a ray from the camera through buildings, terrain, ships and people.
func crosshair_point(max_d:float = 140.0) -> Dictionary:
	var o: Vector3 = main.cam.global_position
	var d: Vector3 = -main.cam.global_transform.basis.z
	var hit_t = max_d
	var hit_n = null
	for n in npcs:
		if n.dead:
			continue
		var c: Vector3 = n.pos + Vector3(0, 1.0, 0)
		var t = (c - o).dot(d)
		if t < 1.0 or t > hit_t:
			continue
		if (o + d * t).distance_to(c) < 0.75:
			hit_t = t
			hit_n = n
	var t2 := 1.5
	while t2 < hit_t:
		var p = o + d * t2
		if hgt(p.x, p.z) > p.y or ground_at(p.x, p.z) > p.y or in_ship(p.x, p.z, p.y):
			hit_t = t2
			hit_n = null
			break
		t2 += 0.5
	return {"p": o + d * hit_t, "npc": hit_n}

func shoot() -> void:
	if fire_cd > 0.0:
		return
	var eq: String = Game.s.eq
	fire_cd = D.WEAP[eq].rate
	var aim_p: Vector3
	var ch = crosshair_point()
	aim_p = ch.p
	# controllers get a gentle pull toward the nearest enemy near the crosshair; mouse aim is exact
	if main.use_pad and ch.npc == null:
		var tgt = nearest_hostile(40.0, 14.0, cam_fwd())
		if tgt != null:
			aim_p = tgt.pos + Vector3(0, 1.1, 0)
	var flat := Vector3(aim_p.x - mp.x, 0, aim_p.z - mp.z)
	if flat.length() > 0.5:
		face_yaw = atan2(flat.x, flat.z)
	aim_t = 0.6
	# snap into the aim pose so the bolt leaves the actual barrel
	me.rotation.y = face_yaw
	var shoulder = mp + Vector3(0, 1.4, 0)
	var pitch_up = asin(clampf((aim_p - shoulder).normalized().y, -0.9, 0.9))
	aim_pitch = pitch_up
	var ap = Anim.base()
	Anim.aim(ap, pitch_up, eq in ["rifle", "scatter", "longshot"])
	var cur_pose: Dictionary = me.get_meta("pose")
	for kk in ["hR", "hL", "kR", "kL", "bob", "tx"]:
		ap[kk] = cur_pose.get(kk, 0.0)
	Anim.apply(me, ap, 0.0, 0.0, true)
	var from = muzzle_of(weapon_node, shoulder + flat.normalized() * 0.6)
	var dir = (aim_p - from).normalized()
	if eq == "scatter":
		for k in int(D.WEAP.scatter.pellets):
			var sd = (dir + Vector3(randf_range(-0.12, 0.12), randf_range(-0.07, 0.07), randf_range(-0.12, 0.12))).normalized()
			spawn_bolt(from, sd * 70.0, "p", float(D.WEAP[eq].dmg), 0xffb04a)
			if Net.active:
				Net.g_bolt.rpc(str(se.id), from, sd * 70.0, 0xffb04a)
	else:
		var bv: Vector3 = dir * (130.0 if eq == "longshot" else 80.0)
		var bc: int = 0xc58ae0 if eq == "longshot" else 0x6ff0ff
		spawn_bolt(from, bv, "p", float(D.WEAP[eq].dmg), bc)
		if Net.active:
			Net.g_bolt.rpc(str(se.id), from, bv, bc)
	muzzle_flash(from, dir)
	Sfx.play("blaster", 0.6)

func muzzle_flash(p:Vector3, dir:Vector3) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.22, 0.22, 0.22)
	m.mesh = bm
	m.material_override = Vox.glow(0xbff8ff, 4.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	m.global_position = p + dir * 0.1
	fxs.append({"node": m, "life": 0.07, "max": 0.07, "size": 1.6, "grow": true})

func muzzle_of(w, fallback:Vector3) -> Vector3:
	if w == null or not is_instance_valid(w) or not w.is_inside_tree():
		return fallback
	return w.global_transform * (w.get_meta("muzzle", Vector3.ZERO) as Vector3)

func spawn_bolt(o:Vector3, v:Vector3, by:String, dmg:float, c:int) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.08, 0.08, 0.9)
	m.mesh = bm
	m.material_override = Vox.glow(c, 3.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	m.global_transform = Transform3D(Space_bfwd(v.normalized()), o)
	bolts.append({"node": m, "pos": o, "vel": v, "life": 1.4, "owner": by, "dmg": dmg})

func swing() -> void:
	combo = (combo % 3) + 1 if combo_t > 0.0 else 1
	combo_t = 0.0
	atk_t = 0.34
	swing_hit = false
	var tgt = nearest_hostile(6.0, 70.0 if main.use_pad else 25.0, cam_fwd())
	if tgt != null:
		face_to(tgt.pos)
		var to: Vector3 = tgt.pos - mp
		if Vector2(to.x, to.z).length() > 2.2:
			dodge_v = Vector3(to.x, 0, to.z).normalized() * 9.0
			dodge_t = 0.16
	Sfx.play("swing")

func swing_strike() -> void:
	var dmg: float = D.WEAP.blade.dmg * (1.6 if combo == 3 else 1.0)
	var f = Vector3(sin(face_yaw), 0, cos(face_yaw))
	for n in npcs:
		if n.dead:
			continue
		var to: Vector3 = n.pos - mp
		var d = Vector2(to.x, to.z).length()
		if d < 2.8 and (d < 0.8 or Vector2(to.x, to.z).normalized().dot(Vector2(f.x, f.z)) > cos(deg_to_rad(75.0))):
			hit_npc(n, dmg, f)

## True while job enemies are attacking you nearby (stray hits on bystanders aren't a crime then).
func in_fight() -> bool:
	for n in npcs:
		if not n.dead and n.hostile and n.kind in ["foe", "adept", "guard"] and n.pos.distance_to(mp) < 25.0:
			return true
	return false

func block_press() -> void:
	block_t = 0.25

func hit_npc(n:Dictionary, dmg:float, push:Vector3) -> void:
	if n.dead:
		return
	if n.kind in ["civ", "giver", "patient", "captive"]:
		if n.kind == "captive" or n.get("mine", false) or (objective != null and objective.get("npc", null) == n):
			return
		if not in_fight() and witnessed():
			Game.crime("assault", 1)
			alert_guards()
		n.flee = 8.0
		if n.kind == "giver":
			return
	if not n.hostile and n.kind in ["guard", "adept"]:
		n.hostile = true
		Game.crime("attacking a guard", 1)
		alert_guards()
	n.hp -= dmg
	n.pos += Vector3(push.x, 0, push.z).normalized() * 0.6
	n.stun = maxf(n.stun, 0.15)
	spark(n.pos + Vector3(0, 1.2, 0))
	update_bar(n)
	pop(str(int(dmg)), n.pos + Vector3(randf() - 0.5, 2.2, 0), Color(1, 0.9, 0.5))
	if n.hp <= 0.0:
		n.dead = true
		n.dead_t = 4.0
		n.hostile = false
		if n.label:
			n.label.visible = false
		Sfx.play("kill")
		Game.s.kills = int(Game.s.get("kills", 0)) + 1
		if n.kind == "guard":
			Game.crime("killing a guard", 1)
		check_objective()

func dodge() -> void:
	if dodge_cd > 0.0:
		return
	var mv = move_input()
	if mv.length() < 0.2:
		mv = Vector2(0, -1)
	var f = cam_fwd()
	var rt = Vector3(cos(cam_yaw), 0, -sin(cam_yaw))
	dodge_v = (f * mv.y + rt * mv.x).normalized() * 15.0
	dodge_t = 0.3
	dodge_cd = 0.5
	Sfx.play("dodge")

func jump() -> void:
	if boots_on:
		boots_on = false
		main.ui.toast("Boots off.", "n")
		return
	if grounded:
		vy = 6.5
		grounded = false
		Sfx.play("jump", 0.5)
	elif Game.s.get("boots", false) and float(Game.s.get("boots_fuel", 1.0)) > 0.05:
		boots_on = true
		boot_v = Vector3(vel_me.x, maxf(vy, 4.0), vel_me.z)
		Sfx.play("missile", 0.4)

## Rocket-boot flight: like a slow little ship. W/S thrust, look to steer, Space/A again to cut the boots.
func update_boots(dt:float) -> void:
	var mv = move_input()
	var look = Vector3(-sin(cam_yaw) * cos(cam_pitch + 0.25), sin(cam_pitch + 0.25), -cos(cam_yaw) * cos(cam_pitch + 0.25)).normalized()
	var side := Vector3(cos(cam_yaw), 0, -sin(cam_yaw))
	var thrust = look * mv.y * 22.0 + side * mv.x * 10.0
	if main.key(KEY_SHIFT) or main.held("l3"):
		thrust *= 1.7
	boot_v = boot_v.lerp(thrust + Vector3(0, 1.2, 0), minf(1.0, dt * 1.6))
	var burn = dt / 45.0 * (0.6 if Game.relic("shim") else 1.0)
	if not Game.cheat("boots"):
		Game.s.boots_fuel = maxf(0.0, float(Game.s.boots_fuel) - burn * (0.4 + mv.length()))
	if float(Game.s.boots_fuel) <= 0.0:
		boots_on = false
		main.ui.toast("Boot fuel empty!", "w")
	var np = mp + boot_v * dt
	if free_at(np.x, np.z, 0.4, np.y) and not in_ship(np.x, np.z, np.y):
		mp.x = np.x
		mp.z = np.z
	mp.y = np.y
	var cl = ceil_at(mp.x, mp.z)
	if cl > 0:
		mp.y = minf(mp.y, cl - 2.0)
	var g = ground_at(mp.x, mp.z)
	if mp.y <= g + 0.05 and boot_v.y < 0.5:
		mp.y = g
		boots_on = false
		grounded = true
		land_t = 0.35
	mp.y = minf(mp.y, 420.0)
	vy = boot_v.y
	face_yaw = atan2(boot_v.x, boot_v.z) if Vector2(boot_v.x, boot_v.z).length() > 1.0 else face_yaw
	me.position = mp
	me.rotation.y = lerp_angle(me.rotation.y, face_yaw, minf(1.0, dt * 6.0))
	if boot_fx_t <= 0.0:
		boot_fx_t = 0.05
		var f := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.18, 0.18, 0.18)
		f.mesh = bm
		f.material_override = Vox.glow(0xffb04a, 3.0)
		root.add_child(f)
		f.global_position = mp + Vector3(randf_range(-0.15, 0.15), 0.1, randf_range(-0.15, 0.15))
		fxs.append({"node": f, "life": 0.35, "max": 0.35, "size": 2.0, "grow": true})
	boot_fx_t -= dt

func wheel_pick(kind:String, id:String) -> void:
	if kind == "power":
		Game.s.pow_sel = id
		cast_power(id)
	elif id == "grenade":
		throw_grenade()
	else:
		equip(id)

func throw_grenade() -> void:
	if int(Game.s.get("gren", 0)) <= 0:
		return
	Game.s.gren = int(Game.s.gren) - 1
	var f = cam_fwd()
	var g := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.25, 0.25, 0.25)
	g.mesh = bm
	g.material_override = Vox.glow(0xff5a5a, 2.0)
	root.add_child(g)
	g.global_position = mp + Vector3(0, 1.6, 0)
	grenades.append({"node": g, "p": mp + Vector3(0, 1.6, 0), "v": f * 14.0 + Vector3(0, 6.0 + cam_pitch * -6.0, 0), "t": 1.6})
	cast_kind = "throw"
	cast_t = 0.4
	Sfx.play("swing")

func update_grenades(dt:float) -> void:
	for gr in grenades.duplicate():
		gr.t -= dt
		gr.v.y -= 18.0 * dt
		gr.p += gr.v * dt
		var gnd = ground_at(gr.p.x, gr.p.z)
		if gr.p.y < gnd + 0.15 or hgt(gr.p.x, gr.p.z) > gr.p.y:
			gr.p.y = maxf(gr.p.y, gnd + 0.15)
			gr.v *= Vector3(0.4, -0.3, 0.4)
		gr.node.global_position = gr.p
		if gr.t <= 0.0:
			boom(gr.p, 5.0)
			for n in npcs:
				var d: float = n.pos.distance_to(gr.p)
				if not n.dead and d < 7.0:
					hit_npc(n, 70.0 * (1.0 - d / 7.0) + 10.0, n.pos - gr.p)
			if mp.distance_to(gr.p) < 5.0:
				player_hurt(25.0, gr.p)
			gr.node.queue_free()
			grenades.erase(gr)

func power() -> void:
	var owned = Game.powers_owned()
	if owned.is_empty():
		main.ui.toast("No powers yet. Join a faction at its hub, or find a hermit sage in a village.", "w")
		return
	var sel: String = Game.s.get("pow_sel", "")
	if not owned.has(sel):
		sel = owned[0]
		Game.s.pow_sel = sel
	cast_power(sel)

func cast_power(id:String) -> void:
	var pw: Dictionary = D.POWERS[id]
	var cost: float = 0.0 if Game.cheat("power") else float(pw.cost)
	if float(Game.s.get("focus", 100.0)) < cost:
		main.ui.toast("Not enough focus for %s." % pw.n, "w")
		Sfx.play("tick", 0.5)
		return
	if power_cd > 0.0:
		return
	power_cd = 0.6
	Game.s.focus = float(Game.s.get("focus", 100.0)) - cost
	var fwd = cam_fwd()
	face_yaw = atan2(fwd.x, fwd.z)
	me.rotation.y = face_yaw
	cast_t = 0.5
	cast_kind = id
	var col: int = pw.col
	match id:
		"push":
			for n in npcs:
				var to: Vector3 = n.pos - mp
				var fl := Vector2(to.x, to.z)
				if n.dead or fl.length() > 11.0 or fl.normalized().dot(Vector2(fwd.x, fwd.z)) < 0.45:
					continue
				hit_npc(n, 14.0, to)
				n.pos += Vector3(to.x, 0, to.z).normalized() * (9.0 - fl.length() * 0.5)
				n.stun = 1.6
			cone_fx(mp + Vector3(0, 1.2, 0), fwd, col)
			Sfx.play("boom", 0.5)
		"pull":
			var t = target_ahead(22.0)
			if t != null:
				t.pos = mp + fwd * 2.2
				t.stun = 1.4
				hit_npc(t, 6.0, -fwd)
				line_fx(mp + Vector3(0, 1.3, 0), t.pos + Vector3(0, 1.2, 0), col)
			Sfx.play("swing")
		"throw":
			if not Game.s.weap.get("blade", false):
				main.ui.toast("You need a beam blade to throw.", "w")
				Game.s.focus = float(Game.s.focus) + cost
				return
			thrown = {"p": mp + Vector3(0, 1.3, 0), "v": fwd * 26.0, "t": 0.0, "hit": {}}
			Sfx.play("swing")
		"ward":
			ward_t = 3.5
			Game.s.hp = minf(100.0, float(Game.s.hp) + 20.0)
			ring_fx(mp, col)
			Sfx.play("good")
		"mend":
			Game.s.hp = minf(100.0, float(Game.s.hp) + 50.0)
			ring_fx(mp, col)
			Sfx.play("good")
		"calm":
			for n in npcs:
				if not n.dead and n.pos.distance_to(mp) < 22.0 and n.hostile:
					n.calm_t = 9.0
			ring_fx(mp, col)
			Sfx.play("good")
		"lance":
			for n in npcs:
				if n.dead:
					continue
				var to2: Vector3 = n.pos - mp
				var along = to2.dot(fwd)
				if along > 0.0 and along < 34.0 and (to2 - fwd * along).length() < 1.6:
					hit_npc(n, 48.0, fwd)
			line_fx(mp + Vector3(0, 1.3, 0), mp + Vector3(0, 1.3, 0) + fwd * 34.0, col)
			Sfx.play("blaster")
		"grip":
			var t2 = target_ahead(18.0)
			if t2 != null:
				t2.grip_t = 2.6
				t2.stun = 3.0
			Sfx.play("elaser", 0.4)
		"arc":
			var hit := []
			var from = mp + Vector3(0, 1.3, 0)
			for k in 4:
				var best = null
				var bd := 16.0
				for n in npcs:
					if n.dead or hit.has(n) or not (n.hostile or n.kind == "foe"):
						continue
					var dd: float = n.pos.distance_to(Vector3(from.x, n.pos.y, from.z))
					if dd < bd:
						bd = dd
						best = n
				if best == null:
					break
				hit.append(best)
				line_fx(from, best.pos + Vector3(0, 1.2, 0), col)
				hit_npc(best, 22.0, best.pos - from)
				best.stun = 0.8
				from = best.pos + Vector3(0, 1.2, 0)
			Sfx.play("elaser", 0.6)
		"rend":
			for n in npcs:
				if n.dead:
					continue
				var to3: Vector3 = n.pos - mp
				if Vector2(to3.x, to3.z).length() < 8.0:
					hit_npc(n, 40.0, to3)
					n.pos += Vector3(to3.x, 0, to3.z).normalized() * 3.0
			ring_fx(mp, col)
			Sfx.play("boom", 0.7)
		"dread":
			for n in npcs:
				if not n.dead and n.pos.distance_to(mp) < 20.0 and n.kind != "giver":
					n.flee = 7.0
					n.calm_t = 7.0
			ring_fx(mp, col)
			Sfx.play("hurt", 0.4)
		"dash":
			var mv = move_input()
			var dir = fwd if mv.length() < 0.2 else (cam_fwd() * mv.y + Vector3(cos(cam_yaw), 0, -sin(cam_yaw)) * mv.x).normalized()
			dodge_v = dir * 34.0
			dodge_t = 0.22
			Sfx.play("swing")
		"still":
			for n in npcs:
				if not n.dead and n.pos.distance_to(mp) < 30.0:
					n.stun = 4.0
			for b in bolts:
				if b.owner == "e":
					b.vel *= 0.15
			ring_fx(mp, col)
			Sfx.play("good")

## The enemy (or anyone) closest to where you're looking.
func target_ahead(range_m:float):
	var best = null
	var bs := -1.0
	var fwd = cam_fwd()
	for n in npcs:
		if n.dead:
			continue
		var to: Vector3 = n.pos - mp
		var d = Vector2(to.x, to.z).length()
		if d > range_m or d < 0.5:
			continue
		var dot = Vector2(to.x, to.z).normalized().dot(Vector2(fwd.x, fwd.z))
		var sc = dot - d / range_m * 0.3 + (0.3 if n.hostile else 0.0)
		if dot > 0.8 and sc > bs:
			bs = sc
			best = n
	return best

func line_fx(a:Vector3, b:Vector3, c:int) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var L = a.distance_to(b)
	bm.size = Vector3(0.12, 0.12, L)
	m.mesh = bm
	m.material_override = Vox.glow(c, 3.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(m)
	m.global_transform = Transform3D(Space_bfwd((b - a).normalized()), (a + b) / 2.0)
	fxs.append({"node": m, "life": 0.25, "max": 0.25, "size": 1.0, "grow": false})

func cone_fx(p:Vector3, fwd:Vector3, c:int) -> void:
	for k in 5:
		var d2 = fwd.rotated(Vector3.UP, (k - 2) * 0.25)
		line_fx(p + d2 * 1.0, p + d2 * 8.0, c)

func update_powers(dt:float) -> void:
	var regen = 6.0 * (2.0 if Game.s.get("relics", {}).get("beads", false) else 1.0)
	Game.s.focus = minf(100.0, float(Game.s.get("focus", 100.0)) + regen * dt)
	cast_t -= dt
	# thrown blade arcs out and back
	if not thrown.is_empty():
		thrown.t += dt
		var back: Vector3 = (mp + Vector3(0, 1.3, 0) - thrown.p)
		if thrown.t > 0.6:
			thrown.v = thrown.v.lerp(back.normalized() * 30.0, minf(1.0, dt * 6.0))
		thrown.p += thrown.v * dt
		if thrown_node == null:
			thrown_node = Vox.weapon_mesh("blade", int(Game.s.blade_col))
			root.add_child(thrown_node)
		thrown_node.global_position = thrown.p
		thrown_node.rotation.y += dt * 25.0
		for n in npcs:
			if not n.dead and not thrown.hit.has(n.name) and n.pos.distance_to(Vector3(thrown.p.x, n.pos.y, thrown.p.z)) < 1.4:
				thrown.hit[n.name] = true
				hit_npc(n, 30.0, thrown.v)
		if thrown.t > 0.6 and back.length() < 1.5 or thrown.t > 3.0:
			thrown = {}
			thrown_node.queue_free()
			thrown_node = null
	for n in npcs:
		if n.get("grip_t", 0.0) > 0.0:
			n.grip_t -= dt
			n.node.position.y = n.pos.y + 1.1 * minf(1.0, (2.6 - n.grip_t) * 3.0)
			if int(n.grip_t * 4.0) != int((n.grip_t + dt) * 4.0):
				hit_npc(n, 7.0, Vector3.ZERO)
			if n.grip_t <= 0.0:
				n.node.position.y = n.pos.y
		if n.get("calm_t", 0.0) > 0.0:
			n.calm_t -= dt

func player_hurt(n:float, from:Vector3, melee:bool = false) -> void:
	if ward_t > 0.0 or dodge_t > 0.0 or main.mode != "foot":
		return
	var eq: String = Game.s.get("eq", "none")
	var blocking = block and eq == "blade"
	if blocking:
		if melee and block_t > 0.0:
			return
		Sfx.play("clash", 0.6)
		n *= 0.15
	n *= Game.diff_in()
	if Game.cheat("god"):
		n = 0.0
	Game.s.hp = float(Game.s.hp) - n
	main.ui.flash_hit()
	Sfx.play("hurt", 0.6)
	set_expr(4, 1.0)
	if float(Game.s.hp) <= 0.0:
		if not ascension.is_empty():
			fail_ascension()
			return
		Game.s.hp = 0.0
		main.die("You were knocked out.")

# ------------------------------------------------------------------ car
var boarding_tween: Tween

func enter_car() -> void:
	main.set_mode("car")
	me.visible = true
	var body: Node3D = car.get_meta("body")
	var from_local: Vector3 = body.to_local(me.global_position)
	if me.get_parent() != body:
		me.get_parent().remove_child(me)
		body.add_child(me)
	var seat: Vector3 = car.get_meta("seat") - Vector3(0, Vox.HIP_Y - 0.15, 0)
	# hop up into the seat
	me.position = from_local
	me.rotation = Vector3.ZERO
	boarding_tween = me.create_tween()
	var tw := boarding_tween
	tw.tween_property(me, "position", seat + Vector3(0, 0.6, 0), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(me, "position", seat, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if car.get_meta("closed", false):
		# under a roof or canopy: hide the body once seated so it can't clip through
		tw.tween_callback(hide_in_car)
	var pose = Anim.base()
	Anim.seated(pose)
	Anim.apply(me, pose, 0.0, 0.0, true)
	Sfx.play("door")

func hide_in_car() -> void:
	if main.mode == "car" and me != null:
		me.visible = false

func exit_car() -> void:
	if boarding_tween and boarding_tween.is_valid():
		boarding_tween.kill()
	me.get_parent().remove_child(me)
	root.add_child(me)
	var side = Vector3(cos(car_yaw), 0, -sin(car_yaw))
	mp = car_p + side * 2.5
	mp.y = ground_at(mp.x, mp.z)
	if not free_at(mp.x, mp.z, 0.4, 0.0):
		mp = car_p - side * 2.5
	mp.y = ground_at(mp.x, mp.z)
	me.position = mp
	me.visible = true
	Anim.apply(me, Anim.base(), 0.0, 0.0, true)
	main.set_mode("foot")

# ------------------------------------------------------------------ update
func update(dt:float) -> void:
	if se == null:
		return
	# Auto-completion advances the campaign between frames, without a scene change.
	# Also covers a resumed campaign or a quest received from the host.
	var current = Game.s.get("quest")
	if objective == null and current != null and current.has("campaign") and current.state == "go" and current.st == se.id and current.t in ["clear","duel"]:
		build_objective()
	day_night()
	update_npcs(dt)
	update_powers(dt)
	update_grenades(dt)
	check_special(dt)
	update_traffic(dt)
	update_bolts(dt)
	update_fx(dt)
	prompt_txt = ""
	match main.mode:
		"surf": update_surf(dt)
		"land", "lift": update_anim(dt)
		"pad": update_pad(dt)
		"foot": update_foot(dt)
		"car": update_car(dt)
	if prompt_txt != "":
		main.ui.prompt(prompt_txt)
	if me and is_instance_valid(me) and me.visible:
		update_expr(dt)

func day_night() -> void:
	if is_interior():
		return
	var k := 1.0
	if Game.cfg.get("dn", true):
		var ph = fposmod(float(Game.s.time) / 480.0 + float(D.hs(se.id) % 1000) / 1000.0, 1.0)
		k = clampf(sin(ph * TAU) * 1.6 + 0.9, 0.0, 1.0)
	var sky: Color = D.col(pt.sky)
	var night := Color(0.085, 0.12, 0.26)
	var dusk = maxf(0.0, 1.0 - absf(k - 0.45) / 0.35) * (1.0 if k < 1.0 else 0.0)
	var c = night.lerp(sky, k).lerp(Color(1.0, 0.55, 0.3), dusk * 0.35)
	main.sky_mat.sky_top_color = c.darkened(0.36)
	main.sky_mat.sky_horizon_color = c.lightened(0.16).lerp(Color(1, 0.62, 0.35), dusk * 0.48)
	main.sky_mat.ground_horizon_color = main.sky_mat.sky_horizon_color
	main.env.fog_light_color = main.sky_mat.sky_horizon_color
	main.env.fog_density = 0.00048 if se.pt in ["ice", "jungle"] else 0.00031
	# nights are moonlit blue, never pitch black (the pixel filters crush dark tones)
	main.sun.light_energy = 0.4 + 0.75 * k
	main.sun.light_color = Color(0.62, 0.72, 1.0).lerp(Color(1, 0.95, 0.88), k).lerp(Color(1, 0.7, 0.45), dusk * 0.6)
	main.env.ambient_light_energy = 0.7 - 0.1 * k

func threat() -> bool:
	for n in npcs:
		if n.hostile and not n.dead and Vector2(n.pos.x - mp.x, n.pos.z - mp.z).length() < 32.0:
			return true
	return false

func move_input() -> Vector2:
	var v = Vector2.ZERO
	if main.key(KEY_W): v.y += 1
	if main.key(KEY_S): v.y -= 1
	if main.key(KEY_D): v.x += 1
	if main.key(KEY_A): v.x -= 1
	if main.pad.on:
		v += Vector2(main.pad.lx, -main.pad.ly)
	return v.limit_length(1.0)

func face_to(p:Vector3) -> void:
	face_yaw = atan2(p.x - mp.x, p.z - mp.z)

func update_foot(dt:float) -> void:
	var sens: float = Game.cfg.get("sens", 1.0)
	cam_yaw -= main.mouse.x * 0.0028 * sens
	cam_pitch = clampf(cam_pitch - main.mouse.y * 0.0024 * sens, -1.1, 0.5)
	if main.pad.on:
		cam_yaw -= main.pad.rx * dt * 2.6 * sens
		cam_pitch = clampf(cam_pitch - main.pad.ry * dt * 1.8 * sens, -1.1, 0.5)
	var eq: String = Game.s.get("eq", "none")
	block = eq == "blade" and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or main.pad.lt > 0.4 or main.key(KEY_R))
	block_t -= dt
	fire_cd -= dt
	atk_t -= dt
	combo_t -= dt
	dodge_cd -= dt
	power_cd -= dt
	ward_t -= dt
	aim_t -= dt
	parry_anim -= dt
	# held fire for the rifle
	hold_fire = (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) or main.pad.rt > 0.5 or main.key(KEY_F)
	if hold_fire and eq in ["pistol", "rifle", "scatter", "longshot"] and (eq == "rifle" or fire_cd <= -0.05):
		shoot()
	# movement
	var mv = move_input()
	if sitting and mv.length() > 0.2:
		sitting = false
	if sitting:
		mv = Vector2.ZERO
	var run: bool = main.key(KEY_SHIFT) or main.held("l3")
	var spd = (8.5 if run else 4.6) * (0.5 if block else 1.0)
	var f = cam_fwd()
	var rt = Vector3(cos(cam_yaw), 0, -sin(cam_yaw))
	var vel = (f * mv.y + rt * mv.x) * spd
	vel_me = vel
	if dodge_t > 0.0:
		dodge_t -= dt
		vel = dodge_v * (0.35 + 1.3 * maxf(0.0, dodge_t) / 0.3)
	if boots_on:
		update_boots(dt)
		var bp = Anim.base()
		Anim.airborne(bp, -1.0)
		bp.hR = -0.15
		bp.hL = 0.1
		bp.kR = 0.3
		bp.kL = 0.5
		bp.tx = 0.35 * move_input().y
		bp.sR = 0.4
		bp.sL = 0.4
		Anim.apply(me, bp, dt, 10.0)
		update_foot_cam(dt)
		return
	if grounded and float(Game.s.get("boots_fuel", 1.0)) < 1.0:
		Game.s.boots_fuel = minf(1.0, float(Game.s.boots_fuel) + dt / 12.0)
	var previous := Vector2(mp.x, mp.z)
	var nx = mp.x + vel.x * dt
	var nz = mp.z + vel.z * dt
	if free_at(nx, mp.z, 0.35, mp.y) and ground_at(nx, mp.z) <= mp.y + 2.1 and not in_ship(nx, mp.z, mp.y):
		mp.x = nx
	if free_at(mp.x, nz, 0.35, mp.y) and ground_at(mp.x, nz) <= mp.y + 2.1 and not in_ship(mp.x, nz, mp.y):
		mp.z = nz
	mp.x = clampf(mp.x, -1800, 1800)
	mp.z = clampf(mp.z, -1800, 1800)
	var gnd = maxf(ground_at(mp.x, mp.z), sea_y - 1.2)
	vy -= 18.0 * dt
	mp.y += vy * dt
	if mp.y <= gnd:
		if not grounded and vy < -6.0:
			Sfx.play("land", 0.5)
			land_t = 0.35
		# step up blocks smoothly
		mp.y = gnd if gnd - mp.y < 0.3 else lerpf(mp.y, gnd, minf(1.0, dt * 14.0))
		vy = 0.0
		grounded = true
	elif mp.y > gnd + 0.05 and vy <= 0.0 and mp.y - gnd < 2.2 and grounded:
		mp.y = maxf(gnd, mp.y - dt * 12.0)
	# facing
	if atk_t > 0.0 or aim_t > 0.0 or block:
		pass
	elif mv.length() > 0.1:
		face_yaw = atan2(vel.x, vel.z)
	me.position = mp
	me.rotation.y = lerp_angle(me.rotation.y, face_yaw, minf(1.0, dt * 12.0))
	# lean in a dodge
	if dodge_t > 0.0:
		var k = sin(PI * (1.0 - maxf(0.0, dodge_t) / 0.3))
		var lz = dodge_v.dot(Vector3(sin(me.rotation.y), 0, cos(me.rotation.y))) / 15.0
		var lx = dodge_v.dot(Vector3(cos(me.rotation.y), 0, -sin(me.rotation.y))) / 15.0
		me.rotation.x = lz * 0.3 * k
		me.rotation.z = -lx * 0.36 * k
	else:
		me.rotation.x = 0
		me.rotation.z = 0
	# animation
	var parts: Array = me.get_meta("parts")
	var traveled := previous.distance_to(Vector2(mp.x, mp.z))
	var hspd := traveled / maxf(dt, 0.0001)
	if hspd > 0.3 and grounded:
		var stride := lerpf(1.36, 1.92, smoothstep(4.0, 8.5, hspd))
		walk_ph = fposmod(walk_ph + traveled * PI / stride, TAU)
		step_acc += traveled
		if step_acc >= stride:
			step_acc -= stride
			Sfx.play("step", 0.4)
	var pose = Anim.base()
	if sitting:
		Anim.seated(pose)
	elif not grounded:
		Anim.airborne(pose, vy)
	else:
		Anim.locomotion(pose, walk_ph, clampf(hspd / 3.0, 0.0, 1.0), clampf((hspd - 4.0) / 5.0, 0.0, 1.0), main.game_t)
		var lean := clampf(angle_difference(me.rotation.y, face_yaw), -0.8, 0.8)
		pose.tz -= lean * 0.17
		pose.ny += lean * 0.38
		if land_t > 0.0:
			land_t -= dt
			Anim.land(pose, land_t / 0.35)
	if dodge_t > 0.0:
		var tuck := sin(PI * clampf(dodge_t / 0.3, 0, 1))
		pose.bob -= 0.19 * tuck
		pose.tx += 0.38 * tuck
		pose.kL += 0.48 * tuck
		pose.kR += 0.48 * tuck
	var rate := 14.0
	if atk_t > 0.0:
		var k2 = 1.0 - atk_t / 0.34
		Anim.swing(pose, k2, 1.0 if combo % 2 == 1 else -1.0, combo == 3)
		rate = 30.0
		if k2 > 0.45 and not swing_hit:
			swing_hit = true
			swing_strike()
	elif parry_anim > 0.0:
		Anim.parry(pose, 1.0 - parry_anim / 0.4)
		rate = 30.0
	elif block:
		Anim.block(pose)
	elif aim_t > 0.0 or eq in ["pistol", "rifle", "scatter", "longshot"] and hold_fire:
		Anim.aim(pose, aim_pitch if aim_t > 0.0 else -cam_pitch * 0.6, eq in ["rifle", "scatter", "longshot"])
		rate = 24.0
	elif eq == "blade":
		# ready stance: blade held low and forward
		pose.sR -= 0.5
		pose.eR -= 0.6
	Anim.apply(me, pose, dt, rate)
	if dodge_t > 0.0:
		me.get_meta("parts")[4].rotation.x -= 0.4
		me.get_meta("joints")[2].rotation.x += 0.8
		me.get_meta("joints")[3].rotation.x += 0.8
	# blade combo chaining
	if eq == "blade" and atk_t <= 0.0 and combo_t > 0.0:
		swing()
	# health regen
	hp_regen_t -= dt
	if not threat() and float(Game.s.hp) < 100.0:
		Game.s.hp = minf(100.0, float(Game.s.hp) + dt * 6.0)
	update_foot_cam(dt)
	foot_prompts()

# Include shoulder offset and interpolation in the actual swept camera path.
func camera_clearance(head:Vector3, target:Vector3) -> Vector3:
	var ray := target-head
	var length := ray.length()
	if length < 0.01 or is_nan(length): return head
	# The camera never sits more than a few metres behind you; a longer sweep means it is still
	# gliding in from somewhere far off (a pad or ship view). Don't walk the grid for that.
	if length > 30.0: return target
	var dir := ray / length
	# Sweep the width of the camera as well as its centre. A single ray can
	# clear the grid while the near plane cuts through a projecting door jamb.
	var edge := Vector3(dir.z,0,-dir.x).normalized()*0.41
	var step_count := ceili(length / 0.16)
	for i in range(1,step_count+1):
		var along := length*i/step_count
		var p := head+dir*along
		var cl := ceil_at(p.x,p.z)
		var barrier:=maxi(hgt(p.x,p.z),maxi(hgt(p.x+edge.x,p.z+edge.z),hgt(p.x-edge.x,p.z-edge.z)))
		if barrier>p.y-0.12 or terr_at(p.x,p.z)>p.y-0.25 or in_ship(p.x,p.z,p.y) or (cl>0 and p.y>cl-0.38):
			return head+dir*maxf(0.0,along-0.32)
	return target

var cam_follow = null

func update_foot_cam(dt:float) -> void:
	var head = mp + Vector3(0, 1.6, 0)
	var back = Vector3(sin(cam_yaw) * cos(cam_pitch), -sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch))
	var aiming: bool = aim_t > 0.0 or (hold_fire and Game.s.get("eq", "none") in ["pistol", "rifle", "scatter", "longshot"])
	aim_cam = lerpf(aim_cam, 1.0 if aiming else 0.0, minf(1.0, dt * 8.0))
	var dist = lerpf(4.6, 2.8, aim_cam)
	var side := Vector3(cos(cam_yaw),0,-sin(cam_yaw))*lerpf(0.6,0.95,aim_cam)
	var cp := camera_clearance(head,head+back*dist+side)
	if cp.distance_to(head)<1.6:
		side *= 0.3
		cp = camera_clearance(head,head+back*dist+side)
	cp.y=maxf(ground_at(cp.x,cp.z)+0.5,cp.y)
	# Smooth from where the over-the-shoulder camera WAS, not from the real camera: in first
	# person the real camera sits in your head, and easing out from there never got far enough
	# to leave first person again (you stayed stuck in it after brushing a wall).
	if not snap_cam and cam_follow != null and (cam_follow as Vector3).distance_to(head) < 30.0:
		cp = (cam_follow as Vector3).lerp(cp,minf(1.0,dt*14.0))
	cp = camera_clearance(head,cp)
	cam_follow = cp
	var third_person := cp.distance_to(head)>1.05
	if me != null: me.visible=third_person
	main.cam.global_position = cp if third_person else head+Vector3.UP*0.05
	snap_cam = false
	main.cam.look_at(head + side - back * 2.0, Vector3.UP)
	if drunk_t > 0.0:
		drunk_t -= dt
		main.cam.rotate_object_local(Vector3.FORWARD, sin(main.game_t * 1.7) * 0.06 * minf(1.0, drunk_t / 5.0))
	var zoom_fov = 34.0 if Game.s.get("eq", "") == "longshot" else 58.0
	main.cam.fov = lerpf(main.cam.fov, lerpf(70.0, zoom_fov, aim_cam), minf(1.0, dt * 6.0))

func foot_prompts() -> void:
	var target := foot_target()
	prompt_txt = "E / X: " + target[2] if target[0] != "" else ""

# ------------------------------------------------------------------ NPC update
func update_npcs(dt:float) -> void:
	var wanted = Game.wanted_here() > 0
	var gone := []
	for n in npcs:
		var node: Node3D = n.node
		if n.dead:
			n.dead_t -= dt
			node.rotation.x = lerpf(node.rotation.x, -PI / 2, minf(1.0, dt * 6.0))
			if n.dead_t <= 0.0:
				gone.append(n)
			continue
		if n.kind == "guard" and wanted and not n.hostile:
			n.hostile = true
		elif n.kind == "guard" and not wanted and n.hostile and not n.get("foe_guard", false):
			# fine paid or bounty cleared: stand down and go back to patrolling
			n.hostile = false
			n.wind = 0.0
			n.cd = 0.0
			n.calm_t = 0.0
			n.tgt = n.pos
			update_bar(n)
		var to_me: Vector3 = mp - n.pos
		var dme = Vector2(to_me.x, to_me.z).length()
		var spd: float = n.spd
		var moving := false
		n.stun -= dt
		n.wait -= dt
		if n.stun > 0.0:
			pass
		elif n.hostile and n.get("calm_t", 0.0) <= 0.0 and main.mode in ["foot", "car"] and dme < 45.0:
			n.yaw = atan2(to_me.x, to_me.z)
			if n.ranged:
				var want_d := 11.0
				var dirv = Vector3(to_me.x, 0, to_me.z).normalized()
				var side = Vector3(dirv.z, 0, -dirv.x) * sin(main.game_t * 0.8 + n.ph)
				var mvv = (dirv * signf(dme - want_d) * (1.0 if absf(dme - want_d) > 2.0 else 0.0) + side * 0.6) * 3.2
				npc_move(n, mvv, dt)
				moving = mvv.length() > 0.3
				n.cd -= dt
				if n.cd <= 0.0 and dme < 34.0:
					n.cd = randf_range(0.6, 1.15)
					var at = mp + Vector3(0, 1.1, 0) + vel_me * 0.25 + Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.5
					n.node.rotation.y = n.yaw
					var npose = Anim.base()
					Anim.aim(npose, 0.0, false)
					Anim.apply(n.node, npose, 0.0, 0.0, true)
					var from: Vector3 = muzzle_of(n.node.get_meta("gun", null), n.pos + Vector3(0, 1.35, 0))
					spawn_bolt(from, (at - from).normalized() * 55.0, "e", 11.0, 0xff4040)
					Sfx.play("elaser", 0.35)
			else:
				if n.wind > 0.0:
					n.wind -= dt
					if n.wind <= 0.0:
						# strike
						if dme < 2.4:
							if block and Game.s.get("eq", "") == "blade" and block_t > 0.0:
								n.stun = 1.6
								parry_anim = 0.4
								pop("PARRY!", n.pos + Vector3(0, 2.3, 0), Color(0.5, 0.9, 1))
								Sfx.play("parry")
							else:
								player_hurt(16.0 + (8.0 if n.kind == "adept" else 0.0), n.pos, true)
				elif dme > 1.6:
					var mvv2 = Vector3(to_me.x, 0, to_me.z).normalized() * 4.4
					npc_move(n, mvv2, dt)
					moving = true
				else:
					n.cd -= dt
					if n.cd <= 0.0:
						n.cd = randf_range(0.6, 1.1)
						n.wind = 0.42
		elif n.flee > 0.0 or (wanted == false and Game.s.karma <= -50 and dme < 8.0 and n.kind == "civ"):
			n.flee -= dt
			var away = Vector3(-to_me.x, 0, -to_me.z).normalized() * 5.0
			npc_move(n, away, dt)
			n.yaw = atan2(away.x, away.z)
			moving = true
		elif n.get("act", "") != "":
			pass
		elif n.kind in ["civ", "guard", "adept"] and n.wait <= 0.0:
			var tv: Vector3 = n.tgt - n.pos
			if Vector2(tv.x, tv.z).length() < 1.5:
				n.tgt = next_street(n.pos) if n.kind != "adept" else next_street(Vector3(plaza.x, 0, plaza.y))
				n.wait = randf_range(0.0, 3.0)
			else:
				var mv3 = Vector3(tv.x, 0, tv.z).normalized() * spd
				npc_move(n, mv3, dt)
				n.yaw = lerp_angle(n.yaw, atan2(mv3.x, mv3.z), minf(1.0, dt * 5.0))
				moving = true
		elif n.kind in ["giver", "patient", "captive"] and dme < 6.0:
			n.yaw = lerp_angle(n.yaw, atan2(to_me.x, to_me.z), minf(1.0, dt * 3.0))
		node.position = n.pos
		node.rotation.y = n.yaw
		# animate
		var run = 1.0 if (n.hostile and not n.ranged and moving) else 0.0
		n.ph += dt * (lerpf(5.9, 10.8, run) * (0.91 + 0.17 * sin(float(n.get("seed", 0)))) if moving else 0.0)
		var pose = Anim.base()
		Anim.locomotion(pose, n.ph, 1.0 if moving else 0.0, run, main.game_t, float(n.get("seed", 0.0)))
		if n.wind > 0.0:
			Anim.windup(pose)
		elif n.hostile and n.ranged:
			Anim.aim(pose, 0.0, false)
		elif n.stun > 0.0:
			pose.tx = -0.35
			pose.sR = -0.8
			pose.sL = -0.8
			pose.kR = 0.4
			pose.kL = 0.4
		elif n.get("act", "") != "":
			act_pose(n, pose, dme)
			node.position.y = n.pos.y + act_y(n.act, node.scale.y)
		elif n.kind in ["giver", "patient", "captive", "keeper", "patron"] and dme < 6.0 and not moving:
			# talkative: gesture while the player is near
			var beat: float = main.game_t * lerpf(2.4, TAU, Vox.Swing.intensity) + float(n.ph)
			var gesture := smoothstep(-0.4, 0.4, sin(beat * 0.37))
			pose.sR += 0.33 * Vox.Swing.intensity * cos(beat - 0.5)
			pose.tz += 0.08 * Vox.Swing.intensity * sin(beat)
			pose.sL -= gesture * (0.58 + sin(beat) * 0.22)
			pose.eL -= gesture * 0.94
			pose.zL += gesture * 0.19
			pose.ny = clampf(angle_difference(n.yaw, atan2(to_me.x, to_me.z)), -0.55, 0.55)
			pose.nx = sin(beat * 1.6) * 0.095 * gesture
		Anim.apply(node, pose, dt, 12.0)
		# blink
		n.blink -= dt
		if n.blink <= 0.0:
			var bl: Array = node.get_meta("blink")
			Vox.set_head_mesh(node, bl[1])
			if n.blink < -0.12:
				Vox.set_head_mesh(node, bl[0])
				n.blink = randf_range(2.0, 5.0)
	for n in gone:
		if is_instance_valid(n.node):
			n.node.queue_free()
		npcs.erase(n)
	check_ascension()

func npc_move(n:Dictionary, v:Vector3, dt:float) -> void:
	var p: Vector3 = n.pos
	var nx: float = p.x + v.x * dt
	var nz: float = p.z + v.z * dt
	if hgt(nx, p.z) == 0:
		p.x = nx
	if hgt(p.x, nz) == 0:
		p.z = nz
	if hgt(nx, nz) != 0:
		n.tgt = rand_street()
	n.pos = p

# ------------------------------------------------------------------ bolts & fx
func update_bolts(dt:float) -> void:
	var gone := []
	for b in bolts:
		b.life -= dt
		b.pos += b.vel * dt
		b.node.position = b.pos
		var hit := false
		if hgt(b.pos.x, b.pos.z) > b.pos.y or b.pos.y < terr_at(b.pos.x, b.pos.z):
			hit = true
			spark(b.pos)
		elif b.owner == "p":
			for n in npcs:
				if n.dead:
					continue
				if Vector2(n.pos.x - b.pos.x, n.pos.z - b.pos.z).length() < 0.55 and b.pos.y > n.pos.y + 0.1 and b.pos.y < n.pos.y + 2.0:
					hit_npc(n, b.dmg, b.vel)
					hit = true
					break
		elif b.owner == "r":
			# another player's bolt: just for show
			pass
		else:
			if main.mode == "foot" and Vector2(mp.x - b.pos.x, mp.z - b.pos.z).length() < 0.55 and b.pos.y > mp.y and b.pos.y < mp.y + 1.9:
				if block and Game.s.get("eq", "") == "blade":
					# deflect the bolt back
					b.vel = -b.vel
					b.owner = "p"
					b.life = 1.0
					Sfx.play("clash", 0.5)
					continue
				player_hurt(b.dmg, b.pos)
				hit = true
			elif main.mode == "car" and Vector2(car_p.x - b.pos.x, car_p.z - b.pos.z).length() < 1.5:
				hit = true
		if hit or b.life <= 0.0:
			gone.append(b)
	for b in gone:
		b.node.queue_free()
		bolts.erase(b)

func spark(p:Vector3) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.25, 0.25, 0.25)
	m.mesh = bm
	m.material_override = Vox.glow(0xffe0a0, 3.0)
	root.add_child(m)
	m.position = p
	fxs.append({"node": m, "life": 0.15, "max": 0.15, "size": 1.5, "grow": true})

func boom(p:Vector3, size_:float) -> void:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	m.mesh = sm
	m.material_override = Vox.glow_alpha(0xffa040, 0.85, 3.0)
	root.add_child(m)
	m.position = p
	fxs.append({"node": m, "life": 0.6, "max": 0.6, "size": size_, "grow": true})
	Sfx.play("boom", 0.8)

func ring_fx(p:Vector3, c:int) -> void:
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	m.mesh = tm
	m.material_override = Vox.glow(c, 3.0)
	root.add_child(m)
	m.position = p + Vector3(0, 0.3, 0)
	fxs.append({"node": m, "life": 0.5, "max": 0.5, "size": 7.0, "grow": true})

func pop(t:String, p:Vector3, c:Color) -> void:
	var l := Label3D.new()
	l.text = t
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 56
	l.font = Game.pixel_font(true)
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.pixel_size = 0.007
	l.outline_size = 10
	l.modulate = c
	l.no_depth_test = false
	root.add_child(l)
	l.position = p
	fxs.append({"node": l, "life": 2.2, "max": 2.2, "size": 1.0, "grow": false, "rise": true})

func update_fx(dt:float) -> void:
	var gone := []
	for f in fxs:
		f.life -= dt
		if f.grow:
			f.node.scale = Vector3.ONE * (0.3 + (1.0 - f.life / f.max)) * f.size
		if f.get("rise", false):
			f.node.position.y += dt * 0.6
			f.node.modulate.a = clampf(f.life, 0.0, 1.0)
		if f.life <= 0.0:
			gone.append(f)
	for f in gone:
		f.node.queue_free()
		fxs.erase(f)

# ------------------------------------------------------------------ expressions
func set_expr(e:int, t:float) -> void:
	if me == null:
		return
	expr_t = t
	Vox.set_head_mesh(me, Vox.hero_heads()[e])

func update_expr(dt:float) -> void:
	if expr_t > 0.0:
		expr_t -= dt
		if expr_t <= 0.0:
			Vox.set_head_mesh(me, Vox.hero_heads()[0])
		return
	blink_t -= dt
	if blink_t <= 0.0:
		Vox.set_head_mesh(me, Vox.hero_heads()[2])
		if blink_t < -0.12:
			Vox.set_head_mesh(me, Vox.hero_heads()[4 if threat() else 0])
			blink_t = randf_range(2.5, 5.0)

# ------------------------------------------------------------------ car update
func update_car(dt:float) -> void:
	var acc := 0.0
	var steer := 0.0
	if main.key(KEY_W) or main.key(KEY_UP): acc += 1.0
	if main.key(KEY_S) or main.key(KEY_DOWN): acc -= 1.0
	if main.key(KEY_A) or main.key(KEY_LEFT): steer += 1.0
	if main.key(KEY_D) or main.key(KEY_RIGHT): steer -= 1.0
	if main.pad.on:
		acc += main.pad.rt - main.pad.lt
		steer -= main.pad.lx
	var boost: bool = main.key(KEY_SHIFT) or main.held("a")
	var fwdv = Vector3(sin(car_yaw), 0, cos(car_yaw))
	var sk: Dictionary = D.SKIMS.get(str(Game.s.get("skim", "drifter")), D.SKIMS.drifter)
	car_boost = move_toward(car_boost, 1.0 if (boost and acc > 0.0) else 0.0, dt * 1.6)
	var maxs: float = lerpf(float(sk.spd), float(sk.boost), car_boost)
	var prev_spd = car_spd
	car_spd = move_toward(car_spd, acc * maxs, dt * (float(sk.acc) * (1.0 + car_boost) if acc != 0.0 else 14.0))
	var spd = car_spd
	car_yaw += steer * dt * clampf(absf(spd) / 10.0, 0.3, 1.0) * float(sk.turn) * signf(spd + 0.01)
	# nose bobble: tips up when speeding up, dips when slowing, then springs back
	var accel = (car_spd - prev_spd) / maxf(dt, 0.001)
	var pitch_target = -clampf(accel / 60.0, -1.0, 1.0) * 0.07
	car_pitch_v += ((pitch_target - car_pitch) * 55.0 - car_pitch_v * 7.0) * dt
	car_pitch += car_pitch_v * dt
	fwdv = Vector3(sin(car_yaw), 0, cos(car_yaw))
	car_v = car_v.lerp(fwdv * spd, minf(1.0, dt * 5.0))
	var np = car_p + car_v * dt
	np.y = lerpf(car_p.y, maxf(ground_at(np.x, np.z), sea_y + 0.3), minf(1.0, dt * 8.0))
	if free_at(np.x, np.z, 1.2, 0.0) and not in_ship(np.x, np.z):
		car_p = np
	else:
		car_v *= -0.35
		car_spd *= -0.35
		Sfx.play("thump", 0.6)
		main.ui.shake(0.2)
	# bobbing hover spring
	var target_h = 1.2 + sin(main.game_t * 2.2) * 0.08
	car_hv += ((target_h - car_h) * 40.0 - car_hv * 5.0) * dt
	car_hv -= acc * dt * 2.0
	car_h += car_hv * dt
	car_tilt = car_tilt.lerp(Vector2(car_pitch - car_hv * 0.02, steer * clampf(absf(spd) / 30.0, 0, 1) * 0.18), minf(1.0, dt * 8.0))
	car.position = car_p + Vector3(0, car_h * float(sk.hover) / 1.2, 0)
	car.rotation = Vector3(car_tilt.x, car_yaw, car_tilt.y)
	Vox.skim_thrust(car, clampf(absf(spd) / float(sk.spd), 0.0, 1.0), car_boost, main.game_t)
	mp = car_p
	Sfx.set_engine(0.15 + 0.2 * minf(absf(spd), 40.0) / 40.0, 0.9 + minf(absf(spd), 40.0) / 60.0)
	Sfx.set_boost(car_boost * 0.6)
	var rider := Anim.base()
	Anim.seated(rider)
	rider.tx += 0.13 * car_boost - car_pitch
	rider.tz = steer * 0.11
	rider.ny = steer * 0.23
	rider.bob = -car_hv * 0.022
	Anim.apply(me, rider, dt, 11)
	# chase cam
	var sens: float = Game.cfg.get("sens", 1.0)
	cam_yaw = lerp_angle(cam_yaw, car_yaw + PI, minf(1.0, dt * 3.0))
	var back = Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var cp = car_p + back * 8.0 + Vector3(0, 3.6, 0)
	main.cam.global_position = main.cam.global_position.lerp(cp, minf(1.0, dt * 8.0))
	main.cam.look_at(car_p + Vector3(0, 1.6, 0) - back * 4.0, Vector3.UP)
	main.cam.fov = lerpf(main.cam.fov, 70.0 + absf(spd) * 0.15 + 12.0 * car_boost, minf(1.0, dt * 3.0))
	if car_boost > 0.5:
		main.ui.shake(0.03)
	prompt_txt = "E / X: Hop off"

# ------------------------------------------------------------------ ship on the surface
func update_pad(dt:float) -> void:
	orbit_a += dt * 0.095
	var slen: float = ship.get_meta("len")
	var orad = (slen * 1.63 + 8) if not is_interior() else minf(slen * 1.3 + 6.0, 20.0)
	var cp = sp + Vector3(cos(orbit_a) * orad, (slen * 0.46 + 4 + sin(orbit_a * 2.0) * 1.8) if not is_interior() else 6.0, sin(orbit_a) * orad)
	main.cam.global_position = cp if snap_cam else main.cam.global_position.lerp(cp, minf(1.0, dt * 3.0))
	snap_cam = false
	main.cam.look_at(sp + Vector3(0, 2, 0), Vector3.UP)
	main.cam.fov = 70.0
	Vox.set_thrust(ship, 0.0)
	Sfx.set_engine(0.0, 1.0)
	prompt_txt = "E / A: Walk around   ·   Space / Y: Take off   ·   T / X: Ship terminal   ·   M / Back: Map"

func update_anim(dt:float) -> void:
	anim.t += dt
	var k = clampf(anim.t / anim.dur, 0.0, 1.0)
	var e = k * k * (3.0 - 2.0 * k)
	if anim.k == "exit":
		# out through the hangar bay, speeding up
		sp = anim.from.lerp(anim.to, k * k)
		sbas = Basis(Vector3.UP, 0.0)
		Vox.set_thrust(ship, 0.4 + k * 0.6)
		if k >= 1.0 and not anim.get("done", false):
			anim.done = true
			var pl_x = int(se.pl)
			main.leave_to_space(pl_x)
			return
	elif anim.k == "lift":
		sp = anim.from.lerp(anim.to, e)
		Vox.set_legs(ship, 1.0 - smoothstep(0.08, 0.66, k))
		Vox.set_thrust(ship, 0.6)
		if anim.has("yaw0"):
			sbas = Basis(Vector3.UP, lerp_angle(float(anim.yaw0), float(anim.yaw1), e))
		if k >= 1.0 and is_interior():
			var mouth2: Vector3 = dock_mouth if dock_mouth != null else sp + Vector3(0, 0, 60)
			anim = {"k": "exit", "t": 0.0, "dur": 3.4, "from": sp, "to": mouth2 + Vector3(0, 1.0, 220)}
			Sfx.play("thump")
		elif k >= 1.0:
			sbas = Basis(Vector3.UP, PI)
			sspeed = 20.0
			sthr = 0.4
			if car != null and is_instance_valid(car):
				car.queue_free()
			car = null
			main.set_mode("surf")
			main.ui.toast("Climb above the clouds (or fly past the horizon) to reach space.", "g")
	else:
		var hull: Node3D = ship.get_meta("inner")
		hull.rotation.z = lerpf(hull.rotation.z, 0, smoothstep(0, 0.5, k))
		if anim.has("stage") and k < 0.68:
			var align_end := 0.41 if anim.detour else 0.29
			var blend := smoothstep(0.0,align_end,k)
			sbas = Basis(anim.b0).slerp(Basis(Vector3.UP,PI),blend)
			if k < align_end:
				if anim.detour:
					var high: float = -135 if anim.from.y < 0 else 145
					var a: Vector3 = anim.from
					var b: Vector3 = anim.stage
					sp = a.bezier_interpolate(Vector3(a.x,high*2,a.z),Vector3(b.x,high*2,b.z),b,blend)
				else:
					sp = anim.from.lerp(anim.stage,blend)
			else:
				sp = anim.stage.lerp(anim.mid,smoothstep(align_end,0.68,k))
		elif k < 0.5:
			var e2 = smoothstep(0.0, 0.5, k)
			sp = anim.from.lerp(anim.mid, e2)
			var tb := Basis(Vector3.UP, PI)
			sbas = Basis(Quaternion(anim.b0).slerp(Quaternion(tb), e2))
		else:
			var e3 = smoothstep(0.68 if anim.has("stage") else 0.5, 1.0, k)
			sp = anim.mid.lerp(anim.to, e3)
			sbas = Basis(Vector3.UP, PI)
			Vox.set_legs(ship, smoothstep(0.55, 0.92, k))
		Vox.set_thrust(ship, 0.5)
		if k >= 1.0:
			start_on_pad(home_i)
			main.set_mode("pad")
			Sfx.play("thump")
			main.ui.toast("Landed on pad %d. Press E (A) to walk around." % (home_i + 1), "g")
	ship.position = sp
	Vox.orient(ship, sbas)
	var slen: float = ship.get_meta("len")
	var cp = sp + Vector3(slen * 2.0 + 12, slen + 8, slen * 2.0 + 12)
	if is_interior():
		# chase from the bay side, kept under the hangar roof
		var tail: Vector3 = sbas.z * -1.0
		cp = sp + tail * (slen * 1.6 + 10.0) + Vector3(4, 4, 0)
		if anim.k == "lift":
			# the ship swings round on the spot: watch from the bay side instead of swinging with it
			cp = sp + Vector3(8, 5, slen * 1.6 + 12.0)
		if dock_mouth != null and cp.z < float(dock_mouth.z) - 1.0:
			cp.y = minf(cp.y, 19.0)
		if sp.z < 115 and absf(sp.x)<30:
			cp.x = clampf(cp.x, -30.0, 30.0)
	main.cam.global_position = main.cam.global_position.lerp(cp, minf(1.0, dt * 3.0))
	var view: Vector3 = (sp-main.cam.global_position).normalized()
	if view.length_squared()>0.9:
		var next := Basis.looking_at(view,Vector3.UP if absf(view.y)<0.98 else Vector3.RIGHT)
		main.cam.global_basis = main.cam.global_basis.slerp(next,1.0-exp(-dt*12)).orthonormalized()
	prompt_txt = "Enter / A: skip"

func update_surf(dt:float) -> void:
	var st: Dictionary = Game.stats()
	var maxs: float = st.spd * 1.3
	if main.key(KEY_W): sthr = minf(1.0, sthr + dt * 0.7)
	if main.key(KEY_S): sthr = maxf(0.0, sthr - dt * 0.9)
	if main.pad.on:
		if main.pad.rt > 0.05: sthr = maxf(sthr, main.pad.rt)
		if main.pad.lt > 0.05: sthr = maxf(0.0, sthr - dt * 1.2 * main.pad.lt)
	var boosting: bool = main.key(KEY_SHIFT) or main.held("b")
	var sens: float = Game.cfg.get("sens", 1.0)
	var inv = -1.0 if Game.s.get("inv", false) else 1.0
	var turn: float = st.turn * 1.1
	var yaw := 0.0
	var pitch := 0.0
	var roll := 0.0
	if main.key(KEY_LEFT): yaw += 1.0
	if main.key(KEY_RIGHT): yaw -= 1.0
	if main.key(KEY_UP): pitch -= inv
	if main.key(KEY_DOWN): pitch += inv
	if main.key(KEY_D): roll += 1.0
	if main.key(KEY_A): roll -= 1.0
	if main.pad.on:
		yaw -= main.pad.lx
		pitch += main.pad.ly * inv
		roll += main.pad.rx
	var ang := Vector3(pitch * turn * dt + main.mouse.y * 0.0022 * sens * inv, yaw * turn * dt - main.mouse.x * 0.0022 * sens, roll * 2.0 * dt)
	sbas = (sbas * Basis(Vector3.RIGHT, ang.x) * Basis(Vector3.UP, ang.y) * Basis(Vector3.BACK, ang.z)).orthonormalized()
	# gently level the wings
	var lvl = Space_bfwd(sbas.z, Vector3.UP)
	sbas = Basis(Quaternion(sbas).slerp(Quaternion(lvl), minf(1.0, dt * 0.6)))
	sspeed = move_toward(sspeed, maxf(sthr, 0.6 if boosting else 0.0) * maxs * (3.0 if boosting else 1.0), maxs * dt * (2.5 if boosting else 1.0))
	sp += sbas.z * sspeed * dt
	var floor_h = maxf(float(air_height(sp.x, sp.z)), maxf(terr_at(sp.x, sp.z), sea_y)) + 6.0
	if sp.y < floor_h:
		sp.y = floor_h
		if sbas.z.y < 0.0:
			sbas = Space_bfwd(Vector3(sbas.z.x, 0.05, sbas.z.z))
	ship.position = sp
	Vox.orient(ship, sbas)
	var hull: Node3D = ship.get_meta("inner")
	hull.rotation.z = lerpf(hull.rotation.z, -yaw * 0.25, 1.0 - exp(-dt * 5.0))
	Vox.set_thrust(ship, clampf(sspeed / maxs, 0.0, 1.6))
	Sfx.set_engine(0.18 + 0.2 * clampf(sspeed / maxs, 0, 1.0), 0.7 + 0.4 * clampf(sspeed / maxs, 0, 1.0))
	Sfx.set_boost(1.0 if boosting else 0.0)
	var slen: float = ship.get_meta("len")
	var coff = -sbas.z * (slen * 2.2 + 12.0) + Vector3(0, slen * 0.6 + 4.0, 0)
	if scam_off.length() > (slen * 2.2 + 12.0) * 4.0 or scam_off.length() < 1.0:
		scam_off = coff
	scam_off = scam_off.lerp(coff, minf(1.0, dt * 6.0))
	main.cam.global_position = sp + scam_off
	var view_dir: Vector3 = (sp+sbas.z*30.0-main.cam.global_position).normalized()
	var target_view := Basis.looking_at(view_dir,Vector3.UP if absf(view_dir.y)<0.99 else sbas.y)
	main.cam.global_basis = main.cam.global_basis.slerp(target_view,1.0-exp(-dt*9.0)).orthonormalized()
	main.cam.fov = lerpf(main.cam.fov, 70.0 + (20.0 if boosting else 0.0), minf(1.0, dt * 3.0))
	main.fly_band()
	if main.mode != "surf":
		return
	var pd = free_pad_near(sp)
	if pd != null and Vector2(sp.x - pd.pos.x, sp.z - pd.pos.z).length() < 520.0 and sp.y < 480.0:
		prompt_txt = "E / Y: Land on pad %d" % (pd.i + 1)

# ------------------------------------------------------------------ data for the UI
var dbg_i := 0
func debug_tp() -> void:
	var targets := []
	for d in doors:
		targets.append([d.name, d.pos])
	for n in npcs:
		if n.kind == "giver":
			targets.append(["giver " + n.name, n.pos + Vector3(1.5, 0, 0)])
	if targets.is_empty():
		return
	var t: Array = targets[dbg_i % targets.size()]
	dbg_i += 1
	mp = t[1]
	mp.y = ground_at(mp.x, mp.z)
	print("DEBUG teleported to ", t[0])

func city_marks() -> Array:
	var L := []
	for d in doors:
		L.append({"k": "door", "x": d.pos.x, "z": d.pos.z, "t": d.name, "l": SHOPL[d.kind], "c": SHOPC[d.kind], "kind": d.kind})
	for n in npcs:
		if n.kind == "giver" and not n.dead:
			var mine: bool = n.get("mine", false)
			L.append({"k": "giver", "x": n.pos.x, "z": n.pos.z, "t": n.name, "good": mine or n.quest.good,
				"sub": "Your job giver" if mine else ("%s · karma %s%d · %s" % ["Good deed" if n.quest.good else "Bad deed", "+" if n.quest.karma > 0 else "", int(n.quest.karma), n.quest.obj])})
	for p in pads:
		L.append({"k": "pad", "x": p.pos.x, "z": p.pos.z, "t": "Pad %d%s" % [p.i + 1, " (your ship)" if p.i == home_i and main.mode != "surf" else (" (occupied)" if p.occ else "")], "i": p.i, "occ": p.occ})
	return L

func me_pos() -> Vector3:
	match main.mode:
		"car": return car_p
		"foot": return mp
	return sp
