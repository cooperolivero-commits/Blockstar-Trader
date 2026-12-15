extends RefCounted
## Walk-in shop architecture. Every shop picks a building style from its planet, faction and
## city theme, then varies colours, roof gear, windows, signage and interior finish from its
## own seed, so no two towns share a storefront.
##
## Styles: adobe, dome, container, neon, timber, frost, tent, bunker, temple (and the original
## "arch" storefront, still built by city.gd). All geometry is in the shop's local frame
## (front wall at z = -d/2, door centred on x = 0, counter toward +z), written into the
## city generator's voxel accumulators.

var cg                 # CityGen (acc, em, se, pt, theme, r)
var st := ""           # chosen style
var P := {}            # palette
var rng: RandomNumberGenerator
var kind := ""
var v := 0             # structural variant within a style
var floor_y := 0.2     # top of the shop floor slab (0 inside stations)

## Playtest override: every shop uses this style (set from the cheats menu).
static var force := ""
const ALL := ["adobe", "dome", "container", "neon", "timber", "frost", "tent", "bunker", "temple"]

const STYLE_H = {"adobe": 6.2, "dome": 6.4, "container": 6.2, "neon": 7.4, "timber": 6.6,
	"frost": 6.2, "tent": 6.0, "bunker": 6.0, "temple": 8.4}

func _init(cg_) -> void:
	cg = cg_

# ------------------------------------------------------------------ helpers
func B(o:Vector3, s:Vector3, c:int, bottom:bool = false) -> void:
	Vox.box(cg.acc, o, s, c, bottom)

func G(o:Vector3, s:Vector3, c:int) -> void:
	Vox.box(cg.em, o, s, c, true)

func sh(c:int, k:float) -> int:
	return D.shade(c, k)

func pick(a:Array):
	return a[rng.randi_range(0, a.size() - 1)]

func mix(a:int, b:int, t:float) -> int:
	return D.col(a).lerp(D.col(b), t).to_rgba32() >> 8

# ------------------------------------------------------------------ choosing
## Which style a shop of this kind gets in the current settlement.
func choose(kind_:String) -> String:
	kind = kind_
	var se: Dictionary = cg.se
	rng = D.rng(int(se.seed) * 31 + kind.hash())
	var hub: String = se.get("hub", "")
	var opts: Array
	if se.kind == "capital" and hub == "lumen":
		opts = ["temple", "temple", "neon", "adobe"]
	elif se.kind == "capital" and hub == "umbral":
		opts = ["bunker", "bunker", "neon", "container"]
	elif se.kind == "station":
		opts = ["neon", "dome", "container", "neon", "temple" if hub == "lumen" else "bunker"]
	elif se.kind == "core":
		opts = ["neon", "neon", "dome", "temple", "container"]
	elif se.kind == "village":
		match se.pt:
			"desert": opts = ["tent", "adobe", "adobe", "tent"]
			"ice": opts = ["frost", "frost", "tent"]
			"jungle", "ocean": opts = ["timber", "timber", "tent"]
			"lava", "barren": opts = ["bunker", "container", "container"]
			_: opts = ["timber", "adobe", "tent"]
	else:
		match cg.theme:
			"deco": opts = ["neon", "timber", "dome", "container"]
			"dome": opts = ["dome", "dome", "neon", "adobe"]
			"industrial": opts = ["container", "container", "bunker", "neon"]
			"spire": opts = ["neon", "neon", "container", "temple"]
			"stack": opts = ["container", "dome", "neon", "timber"]
			"garden": opts = ["timber", "timber", "dome", "adobe"]
			_: opts = ["neon", "container", "timber", "dome"]
		match se.pt:
			"desert": opts += ["adobe", "adobe", "tent"]
			"ice": opts += ["frost", "frost", "dome"]
			"lava", "barren": opts += ["bunker", "container"]
			"jungle", "ocean": opts += ["timber", "timber"]
		if hub == "umbral": opts += ["bunker"]
		if hub == "lumen": opts += ["temple"]
	if se.kind == "village" and se.pt in ["lava", "barren"]:
		opts += ["dome"]
	# cycle through this town's styles so neighbouring shops differ
	var uniq := []
	for o in opts:
		if not uniq.has(o):
			uniq.append(o)
	var town := D.rng(int(se.seed) + 9917)
	for i in range(uniq.size() - 1, 0, -1):
		var j := town.randi_range(0, i)
		var tmp = uniq[i]
		uniq[i] = uniq[j]
		uniq[j] = tmp
	var order := ["service", "market", "cantina", "armory", "tailor", "dealer", "bounty", "hub", "sage", "relic"]
	# Prefer regional materials, but don't repeat the same shell down one street.
	var local_order := []
	for entry in order:
		if entry!="hub" and se.get("shops",{}).get(entry,false): local_order.append(entry)
	var index := maxi(0,local_order.find(kind))
	var fallback: Array = ["timber","adobe","tent","dome","container","frost","temple","bunker","neon"] if se.kind=="village" else ["container","dome","neon","bunker","temple","timber","adobe","frost","tent"]
	for option in fallback:
		if not uniq.has(option): uniq.append(option)
	st=uniq[index%uniq.size()]
	if kind == "hub":
		st = "temple" if hub == "lumen" else "bunker"
	if kind == "sage" and se.pt == "ice":
		st = "frost"
	if force != "":
		st = force
	profile = posmod(int(se.seed)+maxi(0,order.find(kind))*7,PROFILES.size())
	v = rng.randi_range(0,2)
	P = palette(st)
	return st

## Colours for this shop: walls, trim, fabric, floor, interior lining, lights.
func palette(style:String) -> Dictionary:
	var shopc: int = cg.sf.shop_col(kind)
	var p := {}
	match style:
		"adobe":
			var mud: int = pick([0xc9a27a, 0xd8b48a, 0xb88a64, 0xe0c49a, 0xc4926a])
			p = {"wall": mud, "trim": sh(mud, 0.72), "accent": pick([0x2f7f8a, 0xb0482a, 0x3a5aa0, 0x2f8a5a]),
				"fabric": pick([0xd8c08a, 0xb0482a, 0xe8dcc0, 0x7a3a5a]), "wood": 0x5a3a22,
				"floor_a": 0xb5643c, "floor_b": 0x9a5232, "lo": sh(mud, 0.78), "hi": sh(mud, 1.08),
				"light": Color(1.0, 0.78, 0.55), "sign": 0x3a2414}
		"dome":
			var shell: int = pick([0xe8ecef, 0xd8e2e8, 0xf0e6d8, 0xc8d8e0, 0xe0d8e8])
			p = {"wall": shell, "trim": pick([0x3a7bd5, 0xe05a3a, 0x2fae8a, 0xf2a14e]), "accent": 0x5a6470,
				"fabric": shopc, "wood": 0x6a7480, "floor_a": 0xb8c2cc, "floor_b": 0x98a4b0,
				"lo": 0x8a96a2, "hi": 0xe8eef2, "light": Color(0.9, 0.96, 1.0), "sign": 0x2a3a4a}
		"container":
			var paint: int = pick([0xa8532c, 0x3a6a6a, 0xc89a2a, 0x5a6a4a, 0x6a6e74, 0x8a3a3a, 0x2f4f7a])
			p = {"wall": paint, "trim": 0x2a2e34, "accent": 0xf2c12e, "fabric": 0x3a3f48, "wood": 0x4a5058,
				"floor_a": 0x3a3f46, "floor_b": 0x2a2e34, "lo": 0x4a5058, "hi": sh(paint, 0.8),
				"light": Color(1.0, 0.92, 0.75), "sign": 0xf0f0f0}
		"neon":
			var body: int = pick([0x23262f, 0x2a2238, 0x1e2a30, 0x302628, 0x26303a])
			var tube: int = pick([0xff4fd8, 0x4ff0ff, 0xffd24f, 0x7dff6a, 0xff6a4f, 0xa07aff])
			p = {"wall": body, "trim": 0xc8ccd4, "accent": tube, "fabric": tube, "wood": 0x3a3e48,
				"floor_a": 0x1c1e24, "floor_b": 0x26282f, "lo": 0x2a2c34, "hi": 0x3a3e48,
				"light": D.col(tube).lerp(Color.WHITE, 0.6), "sign": tube, "glass": pick([0x0f2a36, 0x1a1636, 0x0e2420])}
		"timber":
			var plank: int = pick([0x8a5a34, 0x6e4a2e, 0x9a6a3e, 0x7a5236, 0x5e4a3a])
			p = {"wall": plank, "trim": sh(plank, 0.6), "accent": pick([0x2f6a3a, 0x8a2a2a, 0x2a4a7a, 0xc8a040]),
				"fabric": pick([0x4a7a3a, 0x8a3a2a, 0xc8a040]), "wood": plank, "roof": pick([0x5a3a2a, 0x3a4a5a, 0x6a2a2a, 0x3a5a3a]),
				"floor_a": sh(plank, 1.1), "floor_b": sh(plank, 0.9), "lo": sh(plank, 0.8), "hi": 0xd8c8a8,
				"light": Color(1.0, 0.75, 0.48), "sign": 0xf0d8a0}
		"frost":
			var ice: int = pick([0xdcecf4, 0xc8e0ee, 0xe8f0f4, 0xb8d4e4])
			p = {"wall": ice, "trim": 0x8aa8c0, "accent": pick([0xd8603a, 0xc84a4a, 0x3a7bd5]), "fabric": 0x8a6a4a,
				"wood": 0x6a5040, "floor_a": 0x7a8a96, "floor_b": 0x6a7884, "lo": 0x8a6a4a, "hi": 0xb89a7a,
				"light": Color(1.0, 0.7, 0.45), "sign": 0x2a4a6a}
		"tent":
			var cloth: int = pick([0xc84a3a, 0x3a6ab0, 0xd8a040, 0x4a8a5a, 0x8a3a8a, 0xe07a2a])
			p = {"wall": 0xe8dcc0, "trim": 0x6a4a2a, "accent": cloth, "fabric": cloth, "wood": 0x6a4a2a,
				"floor_a": 0xc8a878, "floor_b": 0xb89868, "lo": cloth, "hi": 0xe8dcc0,
				"light": Color(1.0, 0.8, 0.55), "sign": 0x3a2414}
		"bunker":
			var conc: int = pick([0x5a5a5e, 0x4a4c52, 0x6a665e, 0x3e3c42])
			var fac_c: int = D.FAC[cg.se.hub].col if cg.se.get("hub", "") != "" else 0xe04040
			p = {"wall": conc, "trim": sh(conc, 0.7), "accent": fac_c, "fabric": 0x3a2a2a, "wood": 0x3a3e44,
				"floor_a": 0x4a4c50, "floor_b": 0x3e4044, "lo": 0x3a3c40, "hi": 0x55585e,
				"light": Color(1.0, 0.55, 0.45) if cg.se.get("hub", "") == "umbral" else Color(0.95, 0.9, 0.8), "sign": 0xe8e8e8}
		"temple":
			var marble: int = pick([0xeeeae0, 0xf4f0e8, 0xe6e0d4])
			p = {"wall": marble, "trim": 0xd8b040, "accent": 0xffc94a, "fabric": 0xd8b040, "wood": 0xc8b48a,
				"floor_a": 0xeae6dc, "floor_b": 0xb8b4ac, "lo": 0xd8d2c4, "hi": 0xf4f0e8,
				"light": Color(1.0, 0.94, 0.8), "sign": 0x8a6a1a}
	p["shop"] = shopc
	return p

# ------------------------------------------------------------------ exterior
## Builds walls (with surface relief), entrance, windows, roof and sign anchor for the chosen
## style. Returns the wall rectangles for collision and the sign placement.
# Ten profiles, chosen independently of the biome shell and shop inventory.
# Each also defines the vault, spacing and pendant arrangement inside.
const PROFILES = ["barrel","sawtooth","twin","pagoda","arcade","butterfly","lantern","shed","concertina","cloister"]
var profile := 0

func crown(u:float) -> float:
	var a := absf(u)
	match profile:
		0: return sqrt(maxf(0,1-u*u))
		1: return fposmod((u+1.0)*2.5,1.0)
		2: return sqrt(maxf(0,1-pow(2*a-1,2)))
		3: return maxf(1-a*1.6,0.0)+maxf(0,a-0.72)*1.4
		4: return 0.5+0.5*cos(u*PI*3)
		5: return a
		6: return 0.94 if a<0.36 else 0.65-a*0.54
		7: return (u+1.0)*0.5
		8: return absf(sin(PI*2.5*u))
		_: return 0.84 if a>0.71 else 0.39+cos(PI*u)*0.31

func portal(w:float,h:float,fz:float) -> Dictionary:
	var dark := mix(P.lo,0x172632,0.68)
	var trim := mix(P.trim,0xd4a569,0.52)
	var enamel: int = {"dealer":0x366387,"service":0xb96132,"market":0x994934,"tailor":0x347572,"bounty":0x90462b,"sage":0x53527c,"relic":0x957447,"hub":0x81353e if cg.se.hub=="umbral" else 0x377785}.get(kind,0x48657b)
	var pale := mix(P.wall,0xf0d6a0,0.68)
	var lip := 2.99 if st=="temple" else (2.62 if st in ["neon","tent"] else 1.86)
	var front := fz-lip
	var span := minf(w*0.37,5.45+profile%3*0.48)
	# Stepped edge, independently ribbed underside and visible metal seams.
	for k in 25:
		var u := (k-12.0)/12.0
		var x := (u*12.0-0.5)*span/12.5
		var wid := span/12.5
		var dz := front-0.28*crown(u)
		var y := 3.79+0.39*crown(u)
		var dye := enamel if k%4<2 else (pale if kind in ["market","tailor"] else sh(enamel,0.78))
		B(Vector3(x,y,dz),Vector3(wid,0.23,fz-dz+0.1),dye,true)
		B(Vector3(x,y-0.092,dz-0.045),Vector3(wid,0.093,0.145),trim if k%4==0 else dark,true)
		if k%4==0:
			B(Vector3(x+0.04,y-0.17,dz+0.14),Vector3(0.078,0.18,fz-dz-0.14),trim,true)
	# Framed shop bays with brass reveals and recessed display slats.
	for side in [-1,1]:
		var cx: float = side*(w*0.27)
		var face := fz-0.6
		if st=="bunker": face-=0.34
		for j in 7:
			var height := 1.69+0.42*crown((j-3)/3.0)
			var x := cx-1.54+j*0.44
			B(Vector3(x,1.08,face),Vector3(0.435,height,0.61),dark)
			B(Vector3(x+0.042,1.13,face-0.043),Vector3(0.351,height-0.22,0.07),0x425869)
			B(Vector3(x,1.08+height,face-0.11),Vector3(0.44,0.204,0.72),pale)
			B(Vector3(x+0.029,1.18+height*0.53,face-0.082),Vector3(0.372,0.066,0.086),trim)
			if (j+profile)%3==0:
				G(Vector3(x+0.07,1.31,face-0.061),Vector3(0.298,height*0.32,0.033),0x8a6745)
		for j in 3:
			B(Vector3(cx-1.72+j*0.045,0.42+j*0.21,face-0.161),Vector3(3.44-j*0.09,0.2,0.83),[dark,enamel,trim][j])
		for edge in [-1,1]:
			B(Vector3(cx+edge*1.58-0.065,1.03,face-0.101),Vector3(0.13,2.02,0.24),trim)
	# Outrigger brackets carry a painted, non-emissive enamel nameplate.
	var sy := 5.16
	var sz := front-0.36
	for side in [-1,1]:
		var post: float = side*2.04
		B(Vector3(post-0.166,0.17,fz-0.73),Vector3(0.332,3.65,0.76),dark)
		for j in 4:
			B(Vector3(post-0.21,0.23+0.21*j,fz-0.8),Vector3(0.42,0.13,0.82),trim if j==3 else sh(dark,1.38))
			B(Vector3(post-0.12,2.89+j*0.23,fz-0.82-j*0.31),Vector3(0.24,0.26,0.42),trim,true)
		B(Vector3(post-0.07,1.3,fz-0.825),Vector3(0.14,1.4,0.13),enamel)
		for j in 3:
			B(Vector3(post-0.16,2.36+j*0.21,fz-1.0),Vector3(0.32,0.21,0.3),dark)
		G(Vector3(post-0.11,2.52,fz-1.015),Vector3(0.22,0.29,0.026),0xe6a55f)
		B(Vector3(side*2.81-0.073,4.16,sz+0.14),Vector3(0.146,1.42,0.16),dark,true)
		B(Vector3(side*2.81-0.073,5.35,sz+0.18),Vector3(0.146,0.17,fz-sz),dark,true)
		var cx: float=side*(w*0.5-0.52)
		for n in 4:
			var z := fz+0.47+n*0.16
			var reach := 0.42-n*0.075
			B(Vector3(cx-0.25,0.2,z-reach-0.52),Vector3(0.5,h-0.18,0.21+reach),sh(dark,1.0+n*0.16))
		for y in [0.34,0.69,3.34,h-0.51]:
			B(Vector3(cx-0.32,y,fz-0.54),Vector3(0.64,0.128,0.76),trim)
		# Wrapped side elevations, paired vents and roof returns.
		for k in 4:
			var zz := fz+1.17+k*3.91
			var xx: float=side*w*0.5
			B(Vector3(xx-0.115,0.08,zz),Vector3(0.23,h-0.12,0.23),dark)
			B(Vector3(xx-0.185,h-0.62,zz-0.08),Vector3(0.37,0.22,0.39),trim)
			for j in 4:
				B(Vector3(xx-0.07,0.54+0.121*j,zz+0.32),Vector3(0.14,0.064,1.39),dark)
	for row in 3:
		B(Vector3(-3.43+row*0.092,sy-0.82+row*0.092,sz+0.14-row*0.076),Vector3(6.86-row*0.184,1.64-row*0.184,0.165),[dark,trim,0xf4dfaf][row],true)
	for side in [-1,1]:
		for y in [-0.48,0.48]:
			B(Vector3(side*3.04-0.045,sy+y-0.045,sz-0.044),Vector3(0.09,0.09,0.055),dark)
	# A fluted crown changes the skyline and shades the upper facade.
	if kind!="hub" and st not in ["temple","tent","timber","dome"]:
		for i in 17:
			var x := (i-8.5)*w/18.0
			var rise := 0.41+minf(h*0.21,1.2)*crown((i-8)/8.0)
			B(Vector3(x,h-0.15,fz-0.16),Vector3(w/18.0,rise,0.82),sh(P.wall,0.74))
			B(Vector3(x,h+rise-0.15,fz-0.29),Vector3(w/18.0,0.12,1.03),trim)
	return {"sign_y":sy,"sign_z":sz-0.032,"sign_c":0x30232a}

func gallery(w:float,d:float,h:float,cz:float) -> void:
	var rail := mix(P.lo,0x1f2b3d,0.65)
	var inlay := mix(P.trim,0xce975a,0.59)
	var span := minf(5.5,w*0.33)
	var bays := 2+profile%3
	var arch_y := minf(h-0.75,5.56+maxf(0,h-6.6)*0.68)
	for bay in bays:
		var z := lerpf(-d*0.5+2.42,cz-0.64,float(bay)/(bays-1))
		for i in 17:
			var width := 2.0*span/17
			var x := (i-8.5)*width
			var lo := arch_y-1.13+1.09*crown((i-8)/8.0)
			B(Vector3(x,lo,z),Vector3(width,0.28,0.24),rail,true)
			if i%2==0:
				B(Vector3(x+width*0.38,lo+0.28,z+0.046),Vector3(width*0.24,h-lo-0.28,0.148),inlay,true)
			B(Vector3(x,lo-0.067,z-0.061),Vector3(width,0.078,0.366),inlay if i%4==0 else P.wood,true)
		for side in [-1,1]:
			var x: float=side*(1.94+profile%4*0.42)
			var hang: float=3.6+0.19*((bay+profile)%3)
			B(Vector3(x-0.046,hang,z+0.056),Vector3(0.092,h-hang,0.092),rail,true)
			for j in 3:
				var radius:=0.18+j*0.125
				B(Vector3(x-radius,hang-j*0.102,z+0.1-radius),Vector3(radius*2,0.106,radius*2),inlay if j==2 else rail,true)
			G(Vector3(x-0.295,hang-0.3,z-0.195),Vector3(0.59,0.102,0.59),0xffd79d)
	# Slatted wainscot returns and illuminated alcoves, outside the shelf labels.
	for side in [-1,1]:
		var xc: float = side*(w*0.5-0.78)
		for j in 6:
			var z := -d/2+1.1+(d-2.4)*j/5
			B(Vector3(xc-0.105,floor_y,z-0.106),Vector3(0.21,h-floor_y,0.212),rail)
			for k in 5:
				var length:=0.26+k*0.22
				B(Vector3(xc-side*length/2-length/2,h-1.44+k*0.23,z-0.143),Vector3(length,0.206,0.286),P.wood if k%2 else inlay,true)
		for y in [0.36,0.66,h-1.63,h-0.78]:
			B(Vector3(xc-0.072,y,-d/2+0.82),Vector3(0.144,0.107,d-1.64),inlay)
	# Aisle edging, pressure plates and small inlaid direction markers.
	for side in [-1,1]:
		var edge: float = side*(1.28+0.12*(profile%4))
		for j in 12:
			var z := lerpf(-d*0.5+0.6,cz-0.82,j/11.0)
			B(Vector3(edge-0.084,floor_y+0.039,z),Vector3(0.168,0.016,0.55),rail)
			B(Vector3(edge-0.032,floor_y+0.055,z+0.08),Vector3(0.064,0.012,0.32),inlay if j%3 else 0xead6ab)
		# Recessed display wall for the rooms that don't have rack banks.
		if kind in ["market","tailor","dealer","service"]: continue
		var x: float = side*(w*0.5-0.86)
		for j in 3:
			var z := (j-1)*2.84-0.53
			B(Vector3(x-0.175,0.24,z-1.18),Vector3(0.35,3.74,2.36),rail)
			for k in 4:
				var y := 0.55+k*0.85
				B(Vector3(x-side*0.19-0.14,y,z-1.18),Vector3(0.28,0.11,2.36),inlay)
				for tile in 5:
					var high := 0.18+0.1*posmod(profile+j*5+k+tile*3,5)
					B(Vector3(x-side*0.2-0.105,y+0.11,z-1.06+tile*0.44),Vector3(0.21,high,0.34),[P.wood,inlay,P.trim,P.hi][(k+tile+profile)%4])

func exterior(w:float, d:float, h:float) -> Dictionary:
	var fz := -d / 2.0
	# surface texture the city shader paints on this shop
	cg.acc.pat = {"container": 2, "neon": 2, "dome": 2, "bunker": 3, "temple": 3}.get(st, 0)
	var t := 0.6
	var dw := 3.6
	var rects := [Rect2(-w / 2, fz, t, d), Rect2(w / 2 - t, fz, t, d), Rect2(-w / 2, d / 2 - t, w, t),
		Rect2(-w / 2, fz, (w - dw) / 2, t), Rect2(dw / 2, fz, (w - dw) / 2, t)]
	var wall: int = P.wall
	# floor slab
	B(Vector3(-w / 2, 0, fz), Vector3(w, 0.2, d), sh(P.floor_a, 0.8))
	for rc in rects:
		B(Vector3(rc.position.x, 0, rc.position.y), Vector3(rc.size.x, h, rc.size.y), wall)
	# lintel over the doorway
	var door_top := 3.5
	B(Vector3(-dw / 2, door_top, fz), Vector3(dw, h - door_top, t), wall, true)
	relief(w, d, h, fz)
	lining(w, d, h, fz, t)
	windows(w, d, h, fz)
	match st:
		"adobe": adobe(w,d,h,fz)
		"dome": dome(w,d,h,fz)
		"container": container(w,d,h,fz)
		"neon": neon(w,d,h,fz)
		"timber": timber(w,d,h,fz)
		"frost": frost(w,d,h,fz)
		"tent": tent(w,d,h,fz)
		"bunker": bunker(w,d,h,fz)
		"temple": temple(w,d,h,fz)
	variant(w, d, h, fz)
	kind_front(w, d, h, fz)
	if kind == "hub":
		hub_tower(w, d, h, fz)
	var details := portal(w,h,fz)
	details.rects = rects
	return details

## Surface texture on the outside of the walls, so a wall is never a flat slab.
func relief(w:float, d:float, h:float, fz:float) -> void:
	# each face: origin on the wall's outer surface (boxes grow outward from there)
	var faces := [[Vector3(-w / 2, 0, fz), Vector3.RIGHT, w, Vector3(0, 0, -1)],
		[Vector3(-w / 2, 0, fz), Vector3.BACK, d, Vector3(-1, 0, 0)],
		[Vector3(w / 2, 0, fz), Vector3.BACK, d, Vector3(1, 0, 0)],
		[Vector3(-w / 2, 0, d / 2), Vector3.RIGHT, w, Vector3(0, 0, 1)]]
	for f in faces:
		var o: Vector3 = f[0]
		var along: Vector3 = f[1]
		var L: float = f[2]
		var front: bool = f[3].z < 0
		var strip = func(a0, a1, y0, y1, c, depth):
			var segs := [[a0, a1]]
			if front and y0 < 3.5:
				# keep the doorway clear: split around it
				var l0: float = w / 2 - 1.9
				var l1: float = w / 2 + 1.9
				segs = []
				if a0 < l0: segs.append([a0, minf(a1, l0)])
				if a1 > l1: segs.append([maxf(a0, l1), a1])
			for sg in segs:
				if sg[1] - sg[0] < 0.02:
					continue
				var p0: Vector3 = o + along * sg[0] + Vector3(0, y0, 0)
				var sz: Vector3 = along * (sg[1] - sg[0]) + Vector3(0, y1 - y0, 0)
				var nrm: Vector3 = f[3]
				if along.x != 0:
					sz.z = depth
					if nrm.z < 0: p0.z -= depth
				else:
					sz.x = depth
					if nrm.x < 0: p0.x -= depth
				B(p0, sz, c)
		match st:
			"adobe":
				strip.call(0, L, 0, 0.7, sh(P.wall, 0.82), 0.12)
				for k in int(L / 1.7):
					var a := k * 1.7 + rng.randf_range(0, 0.6)
					var y := rng.randf_range(1.0, h - 1.6)
					strip.call(a, a + rng.randf_range(0.5, 1.3), y, y + rng.randf_range(0.3, 0.8), sh(P.wall, pick([0.9, 0.94, 1.06])), 0.04)
			"container":
				var a := 0.0
				var i := 0
				while a < L:
					strip.call(a, a + 0.16, 0.15, h - 0.2, sh(P.wall, 1.08 if i % 2 == 0 else 0.86), 0.09)
					a += 0.42
					i += 1
				strip.call(0, L, 0, 0.18, P.trim, 0.12)
				strip.call(0, L, h - 0.22, h, P.trim, 0.12)
			"neon":
				var a2 := 2.0
				while a2 < L - 0.5:
					strip.call(a2, a2 + 0.05, 0.3, h - 0.3, 0x15171c, 0.03)
					a2 += 2.4
				strip.call(0, L, 0, 0.3, 0x15171c, 0.08)
			"timber":
				var y2 := 0.0
				var row := 0
				while y2 < h - 0.1:
					strip.call(0, L, y2, y2 + 0.32, sh(P.wall, [1.0, 0.9, 1.08, 0.95][row % 4]), 0.07)
					y2 += 0.36
					row += 1
				for a3 in [0.0, L - 0.35]:
					strip.call(a3, a3 + 0.35, 0, h, P.trim, 0.14)
			"frost":
				var y3 := 0.0
				var course := 0
				while y3 < h - 0.1:
					var a4 := -0.6 * (course % 2)
					var blk := 0
					while a4 < L:
						strip.call(maxf(0, a4 + 0.04), minf(L, a4 + 1.16), y3 + 0.04, y3 + 0.56, sh(P.wall, [1.0, 0.94, 1.04][(blk + course) % 3]), 0.07)
						a4 += 1.2
						blk += 1
					y3 += 0.6
					course += 1
			"tent":
				var a5 := 0.0
				var i5 := 0
				while a5 < L:
					strip.call(a5, a5 + 0.8, 0.0, h - 0.1, P.fabric if i5 % 2 == 0 else P.wall, 0.05)
					a5 += 0.8
					i5 += 1
			"bunker":
				var y4 := 1.0
				while y4 < h - 0.5:
					strip.call(0, L, y4, y4 + 0.06, sh(P.wall, 0.75), 0.03)
					y4 += 1.1
				strip.call(0, L, 0, 0.9, sh(P.wall, 0.85), 0.25)
				strip.call(0, L, h - 0.5, h, sh(P.wall, 0.9), 0.2)
			"temple":
				strip.call(0, L, 0, 0.9, sh(P.wall, 0.9), 0.2)
				var a6 := 1.2
				while a6 < L - 0.6:
					strip.call(a6, a6 + 0.6, 0.9, h - 0.8, sh(P.wall, 1.03), 0.16)
					strip.call(a6 - 0.1, a6 + 0.7, h - 1.2, h - 0.8, P.trim, 0.2)
					a6 += 3.0
				strip.call(0, L, h - 0.8, h, sh(P.wall, 0.94), 0.3)
			"dome":
				var y5 := 1.2
				while y5 < h:
					strip.call(0, L, y5, y5 + 0.08, sh(P.wall, 0.82), 0.03)
					y5 += 1.4
				strip.call(0, L, 0, 0.5, P.trim, 0.1)

## Interior wall finish: wainscot, a rail, and upper wall in the style's own colours.
func lining(w:float, d:float, h:float, fz:float, t:float) -> void:
	var lo: int = P.lo
	var hi: int = P.hi
	var wy := 1.2
	var top := h - floor_y
	# [origin, size along the wall (thickness 0.05 baked in)]
	var panels := [
		[Vector3(-w / 2 + t, floor_y, fz + t), Vector3(0.05, 0, d - 2 * t)],
		[Vector3(w / 2 - t - 0.05, floor_y, fz + t), Vector3(0.05, 0, d - 2 * t)],
		[Vector3(-w / 2 + t, floor_y, d / 2 - t - 0.05), Vector3(w - 2 * t, 0, 0.05)],
		[Vector3(-w / 2 + t, floor_y, fz + t), Vector3(w / 2 - t - 1.8, 0, 0.05)],
		[Vector3(1.8, floor_y, fz + t), Vector3(w / 2 - t - 1.8, 0, 0.05)]]
	for pn in panels:
		var o: Vector3 = pn[0]
		var s2: Vector3 = pn[1]
		B(o, s2 + Vector3(0, wy, 0), lo)
		B(o + Vector3(0, wy, 0), s2 + Vector3(0, top - wy - 0.2, 0), hi)
		var rail: Vector3 = s2 + Vector3(0, 0.1, 0)
		var ro: Vector3 = o + Vector3(0, wy - 0.02, 0)
		if s2.x < 0.1:
			rail.x = 0.1
			if o.x > 0: ro.x -= 0.05
		else:
			rail.z = 0.1
			if o.z > 0: ro.z -= 0.05
		B(ro, rail, sh(lo, 0.7))
	floor_finish(w, d, fz, t)
	ceiling(w, d, h, fz, t)

func floor_finish(w:float, d:float, fz:float, t:float) -> void:
	var y := floor_y
	var x0 := -w / 2 + t
	var z0 := fz + t
	var W := w - 2 * t
	var Dd := d - 2 * t
	match st:
		"adobe", "temple":
			var tile := 0.9 if st == "adobe" else 1.2
			var nx := int(W / tile)
			var nz := int(Dd / tile)
			for i in nx:
				for j in nz:
					B(Vector3(x0 + i * tile + 0.02, y, z0 + j * tile + 0.02), Vector3(tile - 0.04, 0.03, tile - 0.04), P.floor_a if (i + j) % 2 == 0 else P.floor_b)
			if st == "adobe":
				rug(Vector3(0, y + 0.03, fz + d * 0.38), 3.2, 4.6)
		"timber":
			var x := x0
			var i2 := 0
			while x < x0 + W - 0.05:
				B(Vector3(x, y, z0), Vector3(0.38, 0.03, Dd), sh(P.wall, [1.08, 0.96, 1.02, 0.9][i2 % 4]))
				x += 0.4
				i2 += 1
		"container", "bunker":
			var gx := x0
			while gx < x0 + W:
				B(Vector3(gx, y, z0), Vector3(0.06, 0.035, Dd), sh(P.floor_a, 0.7))
				gx += 1.0
			var gz := z0
			while gz < z0 + Dd:
				B(Vector3(x0, y, gz), Vector3(W, 0.035, 0.06), sh(P.floor_a, 0.7))
				gz += 1.0
			B(Vector3(-2.2, y, fz + t), Vector3(0.3, 0.04, Dd * 0.5), P.accent)
			B(Vector3(1.9, y, fz + t), Vector3(0.3, 0.04, Dd * 0.5), P.accent)
		"neon":
			B(Vector3(x0, y, z0), Vector3(W, 0.02, Dd), P.floor_a)
			for k in 3:
				G(Vector3(-2.0 + k * 2.0 - 0.04, y + 0.02, z0 + 0.4), Vector3(0.08, 0.01, Dd * 0.55), P.accent)
		"frost":
			var tile2 := 1.1
			for i3 in int(W / tile2):
				for j3 in int(Dd / tile2):
					B(Vector3(x0 + i3 * tile2 + 0.03, y, z0 + j3 * tile2 + 0.03), Vector3(tile2 - 0.06, 0.03, tile2 - 0.06), sh(P.floor_a, [1.0, 0.92, 1.06][(i3 * 3 + j3) % 3]))
			for k2 in 2:
				fur(Vector3(-3.5 + k2 * 7.0, y + 0.03, fz + d * 0.35))
		"tent":
			B(Vector3(x0, y, z0), Vector3(W, 0.02, Dd), P.floor_a)
			for k3 in 3:
				rug(Vector3(-4.0 + k3 * 4.0, y + 0.02, fz + d * 0.3 + (k3 % 2) * 1.2), 2.6, 3.4)
		"dome":
			var tile3 := 1.0
			for i4 in int(W / tile3):
				for j4 in int(Dd / tile3):
					var c: int = P.floor_a if ((i4 + j4) % 3 != 0) else P.floor_b
					B(Vector3(x0 + i4 * tile3 + 0.03, y, z0 + j4 * tile3 + 0.03), Vector3(tile3 - 0.06, 0.03, tile3 - 0.06), c)
			B(Vector3(-0.5, y + 0.03, fz + t), Vector3(1.0, 0.02, Dd * 0.6), P.trim)

func rug(c:Vector3, rw:float, rd:float) -> void:
	var a: int = P.accent
	var b: int = P.fabric if P.fabric != P.accent else 0xe8dcc0
	B(c - Vector3(rw / 2, 0, rd / 2), Vector3(rw, 0.02, rd), sh(a, 0.8))
	B(c - Vector3(rw / 2 - 0.2, -0.01, rd / 2 - 0.2), Vector3(rw - 0.4, 0.02, rd - 0.4), b)
	var n := 5
	for i in n:
		var zz := -rd / 2 + 0.5 + i * (rd - 1.0) / (n - 1)
		B(c + Vector3(-0.3, 0.02, zz - 0.15), Vector3(0.6, 0.01, 0.3), a)
	for sd in [-1.0, 1.0]:
		for k in 6:
			B(c + Vector3(-rw / 2 + 0.1 + k * (rw - 0.3) / 5.0, 0.0, sd * (rd / 2 + 0.05) - 0.05), Vector3(0.08, 0.02, 0.12), 0xe8dcc0)

func fur(c:Vector3) -> void:
	for i in 7:
		for j in 5:
			if pow((i - 3) / 3.4, 2) + pow((j - 2) / 2.4, 2) > 1.0:
				continue
			B(c + Vector3(i * 0.3 - 1.05, 0, j * 0.3 - 0.75), Vector3(0.3, 0.04 + (i * j % 3) * 0.01, 0.3), [0xd8ccb8, 0xc8b8a0, 0xe4dccc][(i + j) % 3])

func ceiling(w:float, d:float, h:float, fz:float, t:float) -> void:
	var x0 := -w / 2 + t
	var W := w - 2 * t
	match st:
		"adobe":
			var z := fz + 1.2
			while z < d / 2 - 0.8:
				B(Vector3(-w / 2, h - 0.35, z), Vector3(w, 0.28, 0.28), P.wood, true)
				z += 1.4
		"timber":
			for k in 4:
				var z2: float = fz + 1.5 + k * (d - 3) / 3.0
				B(Vector3(-w / 2, h - 0.5, z2), Vector3(w, 0.4, 0.4), sh(P.wall, 0.7), true)
			B(Vector3(-0.2, h - 0.6, fz), Vector3(0.4, 0.4, d), sh(P.wall, 0.65), true)
		"container", "bunker":
			for k2 in 3:
				var x: float = -w / 4 + k2 * w / 4
				B(Vector3(x - 0.15, h - 0.55, fz + t), Vector3(0.3, 0.3, d - 2 * t), 0x5a6068, true)
				for m in 4:
					B(Vector3(x - 0.2, h - 0.6, fz + 2 + m * (d - 4) / 3.0), Vector3(0.4, 0.4, 0.12), 0x3a3e44, true)
			B(Vector3(x0 + 0.3, h - 0.9, fz + t), Vector3(0.9, 0.6, d - 2 * t), 0x6a7078, true)   # duct
		"neon":
			for i in 3:
				for j in 3:
					G(Vector3(-4.5 + i * 3.6, h - 0.08, fz + 2.2 + j * (d - 5) / 2.0), Vector3(2.0, 0.05, 1.0), 0xe8f0ff)
		"frost":
			for k3 in 5:
				var z3: float = fz + 1.2 + k3 * (d - 2.4) / 4.0
				B(Vector3(x0, h - 0.3, z3), Vector3(W, 0.3, 0.5), sh(P.wall, 0.85), true)
		"tent":
			# sagging fabric drapes between the ridge and the walls
			for i2 in 6:
				var x2: float = x0 + i2 * W / 6.0
				var sag := 0.6 * sin(PI * (i2 + 0.5) / 6.0)
				B(Vector3(x2, h - 0.4 - sag, fz + t), Vector3(W / 6.0 + 0.02, 0.12, d - 2 * t), P.fabric if i2 % 2 == 0 else 0xe8dcc0, true)
		"dome":
			for k4 in 5:
				var z4: float = fz + 1.0 + k4 * (d - 2) / 4.0
				for i3 in 7:
					var a := PI * (i3 + 0.5) / 7.0
					var x3: float = -cos(a) * (W / 2 - 0.4)
					var y3: float = h - 1.6 + sin(a) * 1.4
					B(Vector3(x3 - 0.4, y3, z4), Vector3(0.8, 0.2, 0.25), P.trim, true)
		"temple":
			for k5 in 3:
				var z5: float = fz + 2.5 + k5 * (d - 5) / 2.0
				B(Vector3(-w / 2, h - 0.6, z5), Vector3(w, 0.5, 0.6), sh(P.wall, 0.92), true)
				B(Vector3(-w / 2, h - 0.66, z5 + 0.2), Vector3(w, 0.06, 0.2), P.trim, true)

## Windows in the side walls and either side of the door, framed per style.
func windows(w:float, d:float, h:float, fz:float) -> void:
	var glass: int = P.get("glass", 0x1a2a3a)
	var glow_c: int = {"adobe": 0x5a3a20, "timber": 0x6a4a24, "frost": 0x6a4a2a, "tent": 0x6a4a2a}.get(st, glass)
	if st == "tent":
		return
	var wy := 1.4
	var wh := 1.4 if st != "neon" else 2.4
	if st == "bunker":
		wy = 2.4
		wh = 0.3
	# front, either side of the door
	for sd in [-1.0, 1.0]:
		var cx: float = sd * (w / 4 + 0.9)
		var ww := 2.2 if st != "neon" else w / 2 - 3.2
		if st == "neon":
			cx = sd * (1.8 + ww / 2 + 0.4)
		window(Vector3(cx, wy, fz), ww, wh, Vector3(0, 0, -1), glow_c)
	# sides
	for sd2 in [-1.0, 1.0]:
		for k in 2:
			var cz: float = fz + d * (0.3 + k * 0.35)
			window(Vector3(sd2 * w / 2, wy + 0.4, cz), 1.6, wh, Vector3(sd2, 0, 0), glow_c)

func window(c:Vector3, ww:float, wh:float, n:Vector3, glow_c:int) -> void:
	var fr: int = P.trim
	var th := 0.12
	if n.x == 0:
		# front wall: outer face at c.z, outward is -z
		# glass sits proud of the wall texture (ribs, planks, blocks), with a deep frame round it
		G(Vector3(c.x - ww / 2, c.y, c.z - 0.15), Vector3(ww, wh, 0.04), glow_c)
		B(Vector3(c.x - ww / 2, c.y, c.z - 0.11), Vector3(ww, wh, 0.11), sh(P.wall, 0.6))
		var z0 := c.z - 0.22
		B(Vector3(c.x - ww / 2 - th, c.y - th, z0), Vector3(ww + 2 * th, th, 0.22), fr)
		B(Vector3(c.x - ww / 2 - th, c.y + wh, z0), Vector3(ww + 2 * th, th, 0.22), fr)
		B(Vector3(c.x - ww / 2 - th, c.y, z0), Vector3(th, wh, 0.22), fr)
		B(Vector3(c.x + ww / 2, c.y, z0), Vector3(th, wh, 0.22), fr)
		if st in ["timber", "adobe", "frost", "temple"]:
			B(Vector3(c.x - 0.04, c.y, z0 + 0.02), Vector3(0.08, wh, 0.08), fr)
		if st == "timber":
			for sd in [-1.0, 1.0]:
				B(Vector3(c.x + sd * (ww / 2 + 0.55) - 0.4, c.y, z0 - 0.02), Vector3(0.8, wh, 0.06), P.accent)
		if st == "adobe":
			B(Vector3(c.x - ww / 2 - 0.2, c.y + wh + 0.05, c.z - 0.25), Vector3(ww + 0.4, 0.22, 0.25), P.wood)
	else:
		# side wall: outer face at c.x, outward is n.x
		var gx: float = c.x + (0.11 if n.x > 0 else -0.15)
		G(Vector3(gx, c.y, c.z - ww / 2), Vector3(0.04, wh, ww), glow_c)
		B(Vector3(c.x if n.x > 0 else c.x - 0.11, c.y, c.z - ww / 2), Vector3(0.11, wh, ww), sh(P.wall, 0.6))
		var x0: float = c.x if n.x > 0 else c.x - 0.22
		B(Vector3(x0, c.y - th, c.z - ww / 2 - th), Vector3(0.22, th, ww + 2 * th), fr)
		B(Vector3(x0, c.y + wh, c.z - ww / 2 - th), Vector3(0.22, th, ww + 2 * th), fr)
		B(Vector3(x0, c.y, c.z - ww / 2 - th), Vector3(0.22, wh, th), fr)
		B(Vector3(x0, c.y, c.z + ww / 2), Vector3(0.22, wh, th), fr)

# ------------------------------------------------------------------ styles
func adobe(w:float, d:float, h:float, fz:float) -> float:
	# rounded parapet, viga beam ends, a thick stepped arch round the door, a shade sail and pots
	B(Vector3(-w / 2 - 0.1, h, fz - 0.1), Vector3(w + 0.2, 0.4, d + 0.2), sh(P.wall, 0.95), true)
	var x := -w / 2
	var i := 0
	while x < w / 2 - 0.5:
		var tall := 0.5 if i % 2 == 0 else 0.25
		B(Vector3(x, h + 0.4, fz - 0.1), Vector3(1.0, tall, 0.5), P.wall)
		B(Vector3(x, h + 0.4, d / 2 - 0.4), Vector3(1.0, tall, 0.5), P.wall)
		x += 1.0
		i += 1
	for sd in [-1.0, 1.0]:
		B(Vector3(sd * (w / 2) - (0.5 if sd > 0 else 0.0), h + 0.4, fz - 0.1), Vector3(0.5, 0.35, d + 0.2), P.wall)
	var vx := -w / 2 + 0.8
	while vx < w / 2 - 0.5:
		if absf(vx) > 2.4:
			B(Vector3(vx, h - 1.1, fz - 0.7), Vector3(0.28, 0.28, 0.7), P.wood, true)
		vx += 1.5
	# door arch
	for k in 4:
		var inset := k * 0.18
		B(Vector3(-1.8 - 0.5 + inset, 0, fz - 0.25), Vector3(0.5, 3.5 + k * 0.15, 0.3), sh(P.wall, 0.9))
		B(Vector3(1.8 - inset, 0, fz - 0.25), Vector3(0.5, 3.5 + k * 0.15, 0.3), sh(P.wall, 0.9))
	B(Vector3(-2.3, 3.5, fz - 0.25), Vector3(4.6, 0.45, 0.3), sh(P.wall, 0.9), true)
	B(Vector3(-2.0, 3.95, fz - 0.25), Vector3(4.0, 0.25, 0.3), sh(P.wall, 0.9), true)
	B(Vector3(-1.85, 3.5, fz - 0.3), Vector3(3.7, 0.08, 0.06), P.accent, true)
	# shade sail on two poles
	if rng.randf() < 0.75:
		for sd2 in [-1.0, 1.0]:
			B(Vector3(sd2 * 4.2 - 0.08, 0, fz - 3.2), Vector3(0.16, 4.6, 0.16), P.wood)
			cg.mark_local(cg.cur_lot, cg.cur_b, sd2 * 4.2 - 0.3, fz - 3.4, 0.6, 0.6, 5)
		for k2 in 6:
			var zz := fz - 3.2 + k2 * 0.55
			B(Vector3(-4.3, 4.5 - k2 * 0.12, zz), Vector3(8.6, 0.06, 0.56), P.fabric if k2 % 2 == 0 else sh(P.fabric, 0.9), true)
	# clay pots
	for sd3 in [-1.0, 1.0]:
		pot(Vector3(sd3 * 2.8, 0, fz - 0.8))
	# roof gear
	if rng.randf() < 0.5:
		for k3 in 5:
			var rr := 1.2 - absf(k3 - 1.5) * 0.3
			B(Vector3(w / 4 - rr, h + 0.4 + k3 * 0.35, d / 6 - rr), Vector3(rr * 2, 0.35, rr * 2), 0x8a9098 if k3 < 4 else 0x6a7078)
	else:
		for k4 in 4:
			var r2 := 1.6 - k4 * 0.38
			B(Vector3(-w / 4 - r2, h + 0.4 + k4 * 0.4, -r2), Vector3(r2 * 2, 0.4, r2 * 2), sh(P.wall, 1.05))
	return 4.7

func pot(p:Vector3) -> void:
	var c := 0xb05a3a
	B(p + Vector3(-0.3, 0, -0.3), Vector3(0.6, 0.15, 0.6), sh(c, 0.8))
	B(p + Vector3(-0.38, 0.15, -0.38), Vector3(0.76, 0.5, 0.76), c)
	B(p + Vector3(-0.28, 0.65, -0.28), Vector3(0.56, 0.12, 0.56), sh(c, 0.85))
	var plant: int = pick([0x4a7a3a, 0x6a8a3a, 0x3a6a4a])
	for k in 4:
		B(p + Vector3(-0.08 + sin(k * 1.7) * 0.15, 0.77, -0.08 + cos(k * 1.7) * 0.15), Vector3(0.16, 0.4 + k * 0.12, 0.16), plant)

func dome(w:float, d:float, h:float, fz:float) -> float:
	# rounded dome over the whole roof, porthole band, round hatch door, antenna
	var levels := 7
	for k in levels:
		var a := (k + 1) / float(levels + 1) * PI / 2
		var rx: float = (w / 2 + 0.3) * cos(a)
		var rz: float = (d / 2 + 0.3) * cos(a)
		var y: float = h + sin(PI / 2 * k / float(levels)) * 4.2
		B(Vector3(-rx, y, -rz), Vector3(rx * 2, 0.62, rz * 2), sh(P.wall, 1.0 - k * 0.02), true)
	B(Vector3(-w / 2 - 0.3, h, fz - 0.3), Vector3(w + 0.6, 0.5, d + 0.6), P.trim, true)
	# hatch ring around the door
	for i in 12:
		var a2 := PI * i / 11.0
		var px := cos(a2) * 2.25
		var py := 1.8 + sin(a2) * 1.9
		B(Vector3(px - 0.28, py - 0.28, fz - 0.3), Vector3(0.56, 0.56, 0.32), P.trim)
	for sd in [-1.0, 1.0]:
		B(Vector3(sd * 2.0 - 0.25, 0, fz - 0.3), Vector3(0.5, 1.9, 0.32), P.trim)
	# portholes
	var x := -w / 2 + 1.5
	while x < w / 2 - 1:
		if absf(x) > 3.0:
			G(Vector3(x - 0.35, h - 1.3, fz - 0.08), Vector3(0.7, 0.7, 0.05), 0xbfe8ff)
			B(Vector3(x - 0.45, h - 1.4, fz - 0.12), Vector3(0.9, 0.1, 0.08), P.trim)
			B(Vector3(x - 0.45, h - 0.6, fz - 0.12), Vector3(0.9, 0.1, 0.08), P.trim)
		x += 1.8
	# antenna / dish
	B(Vector3(-0.1, h + 4.2, -0.1), Vector3(0.2, 2.6, 0.2), 0x8a9098)
	G(Vector3(-0.15, h + 6.8, -0.15), Vector3(0.3, 0.3, 0.3), 0xff4040)
	if rng.randf() < 0.6:
		for k2 in 3:
			var r := 0.9 - k2 * 0.25
			B(Vector3(w / 4 - r, h + 2.6 + k2 * 0.15, -r * 0.3), Vector3(r * 2, 0.15, r * 0.6), 0xd8dce0)
	# landing lights each side of the hatch
	for sd2 in [-1.0, 1.0]:
		G(Vector3(sd2 * 2.9 - 0.12, 0.3, fz - 0.4), Vector3(0.24, 0.24, 0.24), P.trim)
	return h - 0.4

func container(w:float, d:float, h:float, fz:float) -> float:
	# corrugated walls (relief), roll-up shutter, hazard-striped door posts, roof plant, crates outside
	B(Vector3(-w / 2 - 0.2, h, fz - 0.2), Vector3(w + 0.4, 0.3, d + 0.4), P.trim, true)
	# half-raised shutter
	for k in 7:
		B(Vector3(-1.9, 3.5 + k * 0.2, fz - 0.4), Vector3(3.8, 0.17, 0.2), sh(0x8a9098, 0.9 + (k % 2) * 0.1), true)
	B(Vector3(-2.0, 4.9, fz - 0.55), Vector3(4.0, 0.45, 0.4), 0x4a5058, true)
	for sd in [-1.0, 1.0]:
		for k2 in 9:
			B(Vector3(sd * 2.0 - 0.2, k2 * 0.4, fz - 0.35), Vector3(0.4, 0.4, 0.3), P.accent if k2 % 2 == 0 else 0x1a1a1e)
	# pipes along the facade
	B(Vector3(-w / 2 + 0.6, 0.4, fz - 0.35), Vector3(0.2, h - 0.6, 0.2), 0x6a7078)
	B(Vector3(-w / 2 + 0.6, h - 0.8, fz - 0.35), Vector3(w / 2 - 2.8, 0.2, 0.2), 0x6a7078, true)
	# roof: AC units, vent stacks, railing
	for k3 in rng.randi_range(2, 4):
		var px: float = rng.randf_range(-w / 2 + 1.5, w / 2 - 3)
		var pz: float = rng.randf_range(fz + 2, d / 2 - 3)
		B(Vector3(px, h + 0.3, pz), Vector3(1.6, 0.9, 1.2), 0x8a9098)
		B(Vector3(px + 0.3, h + 1.2, pz + 0.2), Vector3(1.0, 0.06, 0.8), 0x3a3e44)
	for k4 in 2:
		B(Vector3(w / 2 - 2 - k4 * 1.2, h + 0.3, d / 2 - 2), Vector3(0.4, 1.6 + k4, 0.4), 0x5a6068)
	var rx := -w / 2
	while rx < w / 2:
		B(Vector3(rx, h + 0.3, fz - 0.15), Vector3(0.08, 1.0, 0.08), P.accent)
		rx += 1.5
	B(Vector3(-w / 2, h + 1.25, fz - 0.15), Vector3(w, 0.08, 0.08), P.accent, true)
	# floodlights
	for sd2 in [-1.0, 1.0]:
		B(Vector3(sd2 * 3.4 - 0.2, h - 0.9, fz - 0.6), Vector3(0.4, 0.3, 0.5), 0x2a2e34, true)
		G(Vector3(sd2 * 3.4 - 0.15, h - 0.95, fz - 0.62), Vector3(0.3, 0.06, 0.4), 0xfff0c0)
	# crates and barrels by the wall
	for k5 in 3:
		var cx := -w / 2 + 1.2 + k5 * 1.25
		B(Vector3(cx, 0, fz - 1.4), Vector3(1.1, 1.0, 1.1), [0x8a6a3a, 0x5a6a7a, 0x7a3a3a][k5])
		B(Vector3(cx + 0.05, 1.0, fz - 1.35), Vector3(1.0, 0.06, 1.0), 0x3a3e44)
	cg.mark_local(cg.cur_lot, cg.cur_b, -w / 2 + 1.2, fz - 1.4, 3.75, 1.1, 1)
	for k6 in 2:
		var bx := w / 2 - 2.0 - k6 * 0.9
		B(Vector3(bx, 0, fz - 1.2), Vector3(0.7, 1.1, 0.7), [0x2f6a8a, 0xb04a2a][k6])
		B(Vector3(bx - 0.03, 0.3, fz - 1.23), Vector3(0.76, 0.1, 0.76), 0x2a2e34)
	cg.mark_local(cg.cur_lot, cg.cur_b, w / 2 - 2.9, fz - 1.2, 1.6, 0.7, 1)
	return 4.3

func neon(w:float, d:float, h:float, fz:float) -> float:
	# glass front, chrome mullions, neon outline, slanted canopy, roof sign frame
	var tube: int = P.accent
	B(Vector3(-w / 2, h, fz - 0.1), Vector3(w, 0.25, d + 0.1), 0x15171c, true)
	# canopy
	for k in 4:
		B(Vector3(-w / 2 + 1, 3.9 + k * 0.08, fz - 2.4 + k * 0.55), Vector3(w - 2, 0.08, 0.6), 0xc8ccd4, true)
	G(Vector3(-w / 2 + 1, 3.86, fz - 2.45), Vector3(w - 2, 0.05, 0.08), tube)
	for sd in [-1.0, 1.0]:
		B(Vector3(sd * (w / 2 - 1.2) - 0.06, 0, fz - 2.3), Vector3(0.12, 3.9, 0.12), 0xc8ccd4)
	# mullions across the glass
	for sd2 in [-1.0, 1.0]:
		var x := 2.2
		while x < w / 2 - 0.4:
			B(Vector3(sd2 * x - 0.05, 0.3, fz - 0.14), Vector3(0.1, 3.5, 0.08), 0xc8ccd4)
			x += 1.6
	# neon outline around the door and along the roofline
	G(Vector3(-1.95, 0, fz - 0.12), Vector3(0.08, 3.55, 0.06), tube)
	G(Vector3(1.87, 0, fz - 0.12), Vector3(0.08, 3.55, 0.06), tube)
	G(Vector3(-1.95, 3.5, fz - 0.12), Vector3(3.9, 0.08, 0.06), tube)
	G(Vector3(-w / 2, h - 0.4, fz - 0.12), Vector3(w, 0.07, 0.06), tube)
	var second: int = pick([0x4ff0ff, 0xff4fd8, 0xffd24f])
	G(Vector3(-w / 2, h - 0.6, fz - 0.12), Vector3(w, 0.05, 0.06), second)
	# rooftop sign frame on struts
	for sd3 in [-1.0, 1.0]:
		B(Vector3(sd3 * 3.2 - 0.08, h + 0.25, fz + 0.5), Vector3(0.16, 1.4, 0.16), 0x3a3e48)
	B(Vector3(-3.6, h + 1.6, fz + 0.4), Vector3(7.2, 1.5, 0.2), 0x15171c, true)
	G(Vector3(-3.6, h + 1.6, fz + 0.36), Vector3(7.2, 0.06, 0.05), tube)
	G(Vector3(-3.6, h + 3.04, fz + 0.36), Vector3(7.2, 0.06, 0.05), tube)
	# holo ad panel on a side wall
	G(Vector3(w / 2 + 0.05, 2.5, -1.5), Vector3(0.04, 2.2, 3.0), mix(second, 0x101018, 0.55))
	return h + 2.35

func timber(w:float, d:float, h:float, fz:float) -> float:
	# gable roof with shingles, porch with posts and lanterns, flower boxes, chimney
	var roof: int = P.roof
	var steps := 9
	var span := w / 2 + 0.8
	for k in steps:
		var hw: float = span - k * (span / steps)
		var y: float = h + k * 0.42
		B(Vector3(-hw, y, fz - 0.9), Vector3(hw * 2, 0.44, d + 1.8), sh(roof, 1.0 - (k % 2) * 0.08), true)
	B(Vector3(-0.25, h + steps * 0.42, fz - 0.95), Vector3(0.5, 0.25, d + 1.9), sh(roof, 0.7), true)
	# gable ends filled with planks
	for k2 in steps:
		var hw2: float = (w / 2) - k2 * (w / 2 / steps)
		B(Vector3(-hw2, h + k2 * 0.42, fz - 0.05), Vector3(hw2 * 2, 0.42, 0.1), sh(P.wall, 0.92 + (k2 % 2) * 0.1))
		B(Vector3(-hw2, h + k2 * 0.42, d / 2 - 0.05), Vector3(hw2 * 2, 0.42, 0.1), sh(P.wall, 0.92 + (k2 % 2) * 0.1))
	# chimney
	B(Vector3(w / 4, h, d / 6), Vector3(1.0, 4.6, 1.0), 0x7a5a4a)
	B(Vector3(w / 4 - 0.1, h + 4.6, d / 6 - 0.1), Vector3(1.2, 0.3, 1.2), 0x5a4a3a)
	# porch roof and posts
	B(Vector3(-w / 2 + 0.6, 3.7, fz - 2.4), Vector3(w - 1.2, 0.2, 2.4), sh(roof, 0.9), true)
	for k3 in 5:
		B(Vector3(-w / 2 + 0.6, 3.9 + k3 * 0.08, fz - 2.4 + k3 * 0.45), Vector3(w - 1.2, 0.08, 0.5), sh(roof, 1.05), true)
	for px in [-w / 2 + 0.8, -2.4, 2.2, w / 2 - 1.0]:
		B(Vector3(px, 0, fz - 2.3), Vector3(0.22, 3.7, 0.22), sh(P.wall, 0.7))
		cg.mark_local(cg.cur_lot, cg.cur_b, px - 0.2, fz - 2.5, 0.6, 0.6, 4)
	B(Vector3(-w / 2 + 0.6, 0.05, fz - 2.4), Vector3(w - 1.2, 0.12, 2.4), sh(P.wall, 1.1))
	# railings either side of the steps
	for sd in [-1.0, 1.0]:
		var x0: float = -w / 2 + 0.8 if sd < 0 else 2.4
		var L: float = w / 2 - 3.4
		B(Vector3(x0, 0.9, fz - 2.3), Vector3(L, 0.1, 0.1), sh(P.wall, 0.75))
		var x := x0
		while x < x0 + L:
			B(Vector3(x, 0.17, fz - 2.28), Vector3(0.07, 0.75, 0.07), sh(P.wall, 0.8))
			x += 0.35
	# lanterns
	for sd2 in [-1.0, 1.0]:
		B(Vector3(sd2 * 2.3 - 0.04, 3.2, fz - 2.2), Vector3(0.08, 0.5, 0.08), 0x2a2a2a)
		G(Vector3(sd2 * 2.3 - 0.14, 2.8, fz - 2.3), Vector3(0.28, 0.4, 0.28), 0xffc070)
	# flower boxes under the front windows
	for sd3 in [-1.0, 1.0]:
		var cx: float = sd3 * (w / 4 + 0.9)
		B(Vector3(cx - 1.2, 1.1, fz - 0.45), Vector3(2.4, 0.3, 0.35), sh(P.wall, 0.75))
		for k4 in 6:
			B(Vector3(cx - 1.1 + k4 * 0.4, 1.4, fz - 0.4), Vector3(0.2, 0.18, 0.2), [0xe04a6a, 0xf2c14e, 0xffffff, 0x8e5bd6][k4 % 4])
	return 6.0 if v == 1 else 4.75

func frost(w:float, d:float, h:float, fz:float) -> float:
	# rounded snow roof with icicles, arched entrance tunnel with heat lamps, snow drifts
	for k in 4:
		var inset := k * 0.6
		B(Vector3(-w / 2 - 0.3 + inset, h + k * 0.35, fz - 0.3 + inset), Vector3(w + 0.6 - inset * 2, 0.36, d + 0.6 - inset * 2), 0xf4f8fa if k > 0 else 0xe4eef4, true)
	var x := -w / 2
	while x < w / 2:
		var L := 0.3 + D.ih(7, int(x * 10), 0, 0) * 0.8
		B(Vector3(x, h - L, fz - 0.32), Vector3(0.1, L, 0.1), 0xcfeaf8, true)
		x += 0.45
	# entrance tunnel: two thick cheeks and a vaulted top, 2 m deep
	for sd in [-1.0, 1.0]:
		var x0: float = 1.8 if sd > 0 else -2.6
		B(Vector3(x0, 0, fz - 2.0), Vector3(0.8, 3.0, 2.0), sh(P.wall, 0.96))
		cg.mark_local(cg.cur_lot, cg.cur_b, x0, fz - 2.0, 0.8, 2.0, 3)
	for k2 in 5:
		var a := PI * (k2 + 0.5) / 5.0
		var bx := -cos(a) * 2.2
		var by := 3.0 + sin(a) * 0.9
		B(Vector3(bx - 0.55, by - 0.2, fz - 2.0), Vector3(1.1, 0.5, 2.0), sh(P.wall, 0.96 + (k2 % 2) * 0.04), true)
	# fur curtain halves tied back, heat lamps
	for sd2 in [-1.0, 1.0]:
		B(Vector3(sd2 * 1.55 - 0.12, 0.2, fz - 0.15), Vector3(0.25, 3.2, 0.12), P.fabric)
		G(Vector3(sd2 * 2.2 - 0.15, 2.6, fz - 2.1), Vector3(0.3, 0.2, 0.3), 0xff8a3a)
	# drifts along the base
	for sd3 in [-1.0, 1.0]:
		for k3 in 4:
			B(Vector3(sd3 * (3.2 + k3 * 1.3) - 0.7, 0, fz - 0.9 + k3 * 0.1), Vector3(1.4, 0.4 - k3 * 0.05, 0.9), 0xf4f8fa)
	# a little chimney with a warm glow
	B(Vector3(-w / 4, h + 1.0, d / 5), Vector3(0.8, 1.6, 0.8), 0x6a6a72)
	G(Vector3(-w / 4 + 0.15, h + 2.6, d / 5 + 0.15), Vector3(0.5, 0.08, 0.5), 0xff8a3a)
	return h - 0.7

func tent(w:float, d:float, h:float, fz:float) -> float:
	# striped canvas pyramid roof on poles with pennants, open flaps, rugs and lanterns outside
	var levels := 8
	for k in levels:
		var hw: float = (w / 2 + 0.6) * (1.0 - float(k) / levels)
		var hd: float = (d / 2 + 0.6) * (1.0 - float(k) / levels * 0.85)
		B(Vector3(-hw, h + k * 0.45, -hd), Vector3(hw * 2, 0.46, hd * 2), P.fabric if k % 2 == 0 else 0xe8dcc0, true)
	B(Vector3(-0.1, h + levels * 0.45, -0.1), Vector3(0.2, 1.8, 0.2), P.wood)
	B(Vector3(0.1, h + levels * 0.45 + 1.2, -0.05), Vector3(0.9, 0.5, 0.1), P.accent)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			B(Vector3(sx * (w / 2 + 0.2) - 0.1, 0, sz * (d / 2 + 0.2) - 0.1), Vector3(0.2, h + 1.4, 0.2), P.wood)
			B(Vector3(sx * (w / 2 + 0.2) + 0.1, h + 0.9, sz * (d / 2 + 0.2) - 0.05), Vector3(0.6, 0.35, 0.08), P.accent)
	# flaps folded open either side of the door
	for sd in [-1.0, 1.0]:
		for k2 in 6:
			B(Vector3(sd * (1.8 + k2 * 0.18) - (0.2 if sd < 0 else 0.0), k2 * 0.55, fz - 0.3 - k2 * 0.1), Vector3(0.2, 0.6, 0.15), P.fabric)
	# guy ropes as thin dark lines to stakes
	for sd2 in [-1.0, 1.0]:
		for k3 in 6:
			var tt := k3 / 5.0
			B(Vector3(sd2 * (w / 2 + 0.2 + tt * 1.6), h * (1.0 - tt) + 0.2, fz + 2 - 0.03), Vector3(0.06, 0.06, 0.06), 0x6a5a4a)
	rug(Vector3(0, 0.03, fz - 1.6), 3.0, 2.4)
	for sd3 in [-1.0, 1.0]:
		B(Vector3(sd3 * 2.6 - 0.05, 0, fz - 1.8), Vector3(0.1, 2.8, 0.1), P.wood)
		G(Vector3(sd3 * 2.6 - 0.15, 2.4, fz - 1.9), Vector3(0.3, 0.35, 0.3), 0xffb050)
	# baskets and sacks
	for k4 in 3:
		var bx: float = -w / 2 + 1.0 + k4 * 0.9
		B(Vector3(bx, 0, fz - 1.0), Vector3(0.7, 0.6 + (k4 % 2) * 0.2, 0.7), [0xb89a5a, 0x8a6a3a, 0xc8a878][k4])
	return 4.2

func bunker(w:float, d:float, h:float, fz:float) -> float:
	# heavy slab roof, blast-door frame, sandbags, floodlights, antenna array, faction banner
	B(Vector3(-w / 2 - 0.6, h, fz - 0.6), Vector3(w + 1.2, 0.8, d + 1.2), sh(P.wall, 0.9), true)
	B(Vector3(-w / 2 - 0.3, h + 0.8, fz - 0.3), Vector3(w + 0.6, 0.3, d + 0.6), sh(P.wall, 0.8), true)
	# blast frame
	for sd in [-1.0, 1.0]:
		B(Vector3(sd * 1.8 - (0.9 if sd < 0 else 0.0), 0, fz - 0.9), Vector3(0.9, 4.2, 0.9), sh(P.wall, 0.8))
		cg.mark_local(cg.cur_lot, cg.cur_b, sd * 1.8 - (0.9 if sd < 0 else 0.0), fz - 0.9, 0.9, 0.9, 4)
		for k in 8:
			B(Vector3(sd * 1.8 - (0.95 if sd < 0 else -0.05) + (0.0 if sd < 0 else 0.0), 0.2 + k * 0.45, fz - 0.95), Vector3(0.9, 0.22, 0.06), 0xf2c12e if k % 2 == 0 else 0x1a1a1e)
	B(Vector3(-2.7, 3.5, fz - 0.9), Vector3(5.4, 0.9, 0.9), sh(P.wall, 0.8), true)
	G(Vector3(-0.6, 3.75, fz - 0.95), Vector3(1.2, 0.3, 0.05), P.accent)
	# sandbag walls
	for sd2 in [-1.0, 1.0]:
		for row in 3:
			for k2 in 4:
				var bx: float = sd2 * (3.4 + k2 * 0.8) - 0.4 + (0.4 if row % 2 else 0.0) * sd2
				B(Vector3(bx, row * 0.3, fz - 2.2), Vector3(0.78, 0.3, 0.6), sh(0x8a7a5a, 0.9 + (k2 + row) % 3 * 0.06))
		cg.mark_local(cg.cur_lot, cg.cur_b, sd2 * 3.4 - (3.2 if sd2 < 0 else 0.0) - 0.4, fz - 2.2, 3.6, 0.6, 1)
	# banner
	var bx2: float = pick([-1.0, 1.0]) * (w / 4 + 1)
	B(Vector3(bx2 - 0.8, h - 0.2, fz - 0.15), Vector3(1.6, 0.12, 0.12), 0x2a2a2a, true)
	for k3 in 8:
		B(Vector3(bx2 - 0.7, h - 0.4 - k3 * 0.4, fz - 0.12), Vector3(1.4, 0.4, 0.05), P.accent if k3 != 3 else sh(P.accent, 0.6), true)
	# antennas
	for k4 in 3:
		B(Vector3(-w / 2 + 1.5 + k4 * 0.6, h + 1.1, d / 2 - 2), Vector3(0.08, 2.0 + k4 * 0.8, 0.08), 0x6a7078)
		G(Vector3(-w / 2 + 1.46 + k4 * 0.6, h + 3.1 + k4 * 0.8, d / 2 - 2.04), Vector3(0.16, 0.16, 0.16), 0xff3030)
	for sd3 in [-1.0, 1.0]:
		B(Vector3(sd3 * (w / 2 - 1) - 0.25, h + 1.1, fz - 0.2), Vector3(0.5, 0.4, 0.5), 0x2a2e34)
		G(Vector3(sd3 * (w / 2 - 1) - 0.2, h + 1.1, fz - 0.25), Vector3(0.4, 0.3, 0.06), 0xfff0d0)
	return h + 0.5

func temple(w:float, d:float, h:float, fz:float) -> float:
	# colonnade portico, gold cornice, stepped pediment, finials and banners
	var gold: int = P.trim
	B(Vector3(-w / 2 - 0.3, h, fz - 2.8), Vector3(w + 0.6, 0.6, d + 3.1), sh(P.wall, 0.95), true)
	B(Vector3(-w / 2 - 0.35, h + 0.6, fz - 2.85), Vector3(w + 0.7, 0.16, d + 3.2), gold, true)
	# pediment over the portico
	for k in 6:
		var hw: float = w / 2 - k * (w / 12)
		B(Vector3(-hw, h + 0.76 + k * 0.4, fz - 2.8), Vector3(hw * 2, 0.4, 1.2), sh(P.wall, 1.0 - (k % 2) * 0.04), true)
	G(Vector3(-0.3, h + 3.2, fz - 2.85), Vector3(0.6, 0.6, 0.1), P.accent)
	# columns with bases and capitals
	var n := 6
	for i in n:
		var x: float = -w / 2 + 1.2 + i * (w - 2.4) / (n - 1)
		if absf(x) < 2.2:
			continue
		B(Vector3(x - 0.45, 0, fz - 2.5), Vector3(0.9, 0.3, 0.9), sh(P.wall, 0.9))
		for k2 in int((h - 0.6) / 0.5):
			var r := 0.32 + (0.03 if k2 % 2 == 0 else 0.0)
			B(Vector3(x - r, 0.3 + k2 * 0.5, fz - 2.05 - r), Vector3(r * 2, 0.5, r * 2), P.wall)
		B(Vector3(x - 0.5, h - 0.4, fz - 2.55), Vector3(1.0, 0.4, 1.0), gold, true)
		cg.mark_local(cg.cur_lot, cg.cur_b, x - 0.45, fz - 2.5, 0.9, 0.9, int(h))
	# gold door frame and planters
	for sd in [-1.0, 1.0]:
		B(Vector3(sd * 1.85 - 0.15, 0, fz - 0.2), Vector3(0.3, 3.6, 0.2), gold)
		B(Vector3(sd * 3.0 - 0.6, 0, fz - 1.4), Vector3(1.2, 0.7, 1.2), sh(P.wall, 0.85))
		for k3 in 5:
			B(Vector3(sd * 3.0 - 0.15, 0.7 + k3 * 0.45, fz - 0.95), Vector3(0.3, 0.45, 0.3), 0x3a6a3a if k3 > 1 else 0x5a3a22)
		for row in 6:
			var rad := 0.72-0.112*absf(row-2)-0.028*row
			for layer in 3:
				var extent := rad*(0.97 if layer==1 else 0.71)
				B(Vector3(sd*3.0-extent,2.16+row*0.272,fz-0.86-rad+layer*rad*0.667),Vector3(2*extent,0.272,rad*0.668),sh(0x4e783d,0.79+row*0.075+layer*0.037))
		for twig in 6:
			B(Vector3(sd*3.0-0.42+twig*0.14,2.66+0.14*(twig%3),fz-1.554),Vector3(0.083,0.095,0.122),0xe7ae42)
		for row in 7:
			var distance: float = 2.39+row*0.57
			var rise := 0.36+1.33*crown((row-3)/3.0)
			B(Vector3(sd*distance-0.26,h-2.48,fz-0.173),Vector3(0.52,rise,0.19),0x394553)
			B(Vector3(sd*distance-0.26,h-2.48+rise,fz-0.257),Vector3(0.52,0.184,0.27),gold)
	B(Vector3(-1.95, 3.6, fz - 0.2), Vector3(3.9, 0.3, 0.2), gold, true)
	# finials
	for sd2 in [-1.0, 1.0]:
		B(Vector3(sd2 * (w / 2) - 0.25, h + 0.76, fz - 2.8), Vector3(0.5, 0.8, 0.5), gold)
		G(Vector3(sd2 * (w / 2) - 0.15, h + 1.56, fz - 2.7), Vector3(0.3, 0.3, 0.3), 0xfff0b0)
	return h + 1.6

## The sanctuary's upper halls, visible from the street: setback storeys with lit windows,
## faction bands, and a crown (a gold dome and beacon for the Lumen, black spikes for the Umbral).
func hub_tower(w:float, d:float, h:float, fz:float) -> void:
	var fac: String = cg.se.get("hub", "")
	if fac == "":
		return
	var fc: int = D.FAC[fac].col
	var lumen := fac == "lumen"
	var y: float = h + (1.4 if st in ["temple", "bunker"] else 0.5)
	for k in 3:
		var inset: float = 1.5 + k * 1.8
		var hh := 4.6
		var c: int = sh(P.wall, 1.0 - k * 0.04)
		B(Vector3(-w / 2 + inset, y, fz + inset), Vector3(w - inset * 2, hh, d - inset * 2), c)
		# window row on every face
		var x := -w / 2 + inset + 1.2
		while x < w / 2 - inset - 1.0:
			G(Vector3(x, y + 1.4, fz + inset - 0.05), Vector3(0.8, 2.0, 0.05), 0xfff0c0 if lumen else 0xff5040)
			B(Vector3(x - 0.1, y + 3.4, fz + inset - 0.12), Vector3(1.0, 0.15, 0.12), P.trim)
			x += 2.0
		var z := fz + inset + 1.2
		while z < d / 2 - inset - 1.0:
			for sd in [-1.0, 1.0]:
				G(Vector3(sd * (w / 2 - inset) - (0.0 if sd > 0 else 0.05), y + 1.4, z), Vector3(0.05, 2.0, 0.8), 0xfff0c0 if lumen else 0xff5040)
			z += 2.0
		# a glowing band and a cornice at the top of each storey
		G(Vector3(-w / 2 + inset, y + hh - 0.3, fz + inset - 0.06), Vector3(w - inset * 2, 0.12, 0.05), fc)
		B(Vector3(-w / 2 + inset - 0.3, y + hh, fz + inset - 0.3), Vector3(w - inset * 2 + 0.6, 0.35, d - inset * 2 + 0.6), P.trim, true)
		y += hh + 0.35
	var top_w: float = w - 2 * (1.5 + 2 * 1.8)
	if lumen:
		for k2 in 6:
			var r := (top_w / 2.0) * cos((k2 + 0.5) / 6.5 * PI / 2)
			B(Vector3(-r, y + k2 * 0.6, -r), Vector3(r * 2, 0.6, r * 2), 0xd8b040 if k2 >= 3 else P.wall)
		B(Vector3(-0.12, y + 3.6, -0.12), Vector3(0.24, 3.5, 0.24), 0xd8b040)
		G(Vector3(-0.35, y + 7.1, -0.35), Vector3(0.7, 0.7, 0.7), fc)
	else:
		for sx in [-1.0, 0.0, 1.0]:
			var tall := 7.0 if sx == 0.0 else 4.5
			var n := int(tall / 0.5)
			for k3 in n:
				var r2 := 0.7 * (1.0 - float(k3) / n)
				B(Vector3(sx * top_w * 0.35 - r2, y + k3 * 0.5, -r2), Vector3(r2 * 2, 0.5, r2 * 2), 0x0e0a10 if k3 % 3 else P.trim)
			G(Vector3(sx * top_w * 0.35 - 0.15, y + tall, -0.15), Vector3(0.3, 0.3, 0.3), fc)

# ------------------------------------------------------------------ variants
## Structural extras so two shops of the same style still differ in silhouette.
func variant(w:float, d:float, h:float, fz:float) -> void:
	if v == 0:
		return
	match st:
		"container":
			if v == 1:
				# a second container stacked crosswise on the roof, with a ladder
				var c2: int = pick([0xa8532c, 0x3a6a6a, 0xc89a2a, 0x6a6e74, 0x2f4f7a])
				B(Vector3(-w / 4, h + 0.3, fz + 1.0), Vector3(w / 2, 2.6, d - 2.5), c2)
				var a := -w / 4
				var i := 0
				while a < w / 4:
					B(Vector3(a, h + 0.4, fz + 0.92), Vector3(0.16, 2.4, 0.1), sh(c2, 1.08 if i % 2 == 0 else 0.86))
					a += 0.42
					i += 1
				G(Vector3(-1.0, h + 1.2, fz + 0.88), Vector3(2.0, 0.9, 0.04), P.get("glass", 0x1a2a3a))
				for k in 10:
					B(Vector3(w / 2 + 0.1, 0.3 + k * 0.5, -1.0), Vector3(0.1, 0.06, 0.6), 0x6a7078)
				for sd in [-0.3, 0.3]:
					B(Vector3(w / 2 + 0.1, 0, -0.7 + sd), Vector3(0.08, h + 1.0, 0.08), 0x6a7078)
			else:
				# corrugated lean-to awning on pipes along one side
				B(Vector3(w / 2, 3.2, fz + 1), Vector3(2.6, 0.12, d - 2), sh(P.wall, 0.8), true)
				for k2 in 3:
					B(Vector3(w / 2 + 2.4, 0, fz + 1.5 + k2 * (d - 3) / 2.0), Vector3(0.14, 3.2, 0.14), 0x6a7078)
		"timber":
			if v == 1:
				# upper-storey balcony across the front
				B(Vector3(-w / 2 + 1, 4.4, fz - 1.4), Vector3(w - 2, 0.15, 1.4), sh(P.wall, 0.8), true)
				var x := -w / 2 + 1.0
				while x < w / 2 - 1:
					B(Vector3(x, 4.55, fz - 1.35), Vector3(0.07, 0.8, 0.07), sh(P.wall, 0.7))
					x += 0.4
				B(Vector3(-w / 2 + 1, 5.35, fz - 1.38), Vector3(w - 2, 0.1, 0.1), sh(P.wall, 0.7))
			else:
				# a dormer and a weathervane
				B(Vector3(-1.2, h + 1.0, fz - 0.6), Vector3(2.4, 1.6, 1.4), P.wall)
				G(Vector3(-0.6, h + 1.4, fz - 0.65), Vector3(1.2, 0.8, 0.04), 0x6a4a24)
				B(Vector3(-0.05, h + 3.9, d / 4), Vector3(0.1, 1.2, 0.1), 0x2a2a2a)
				B(Vector3(-0.4, h + 4.9, d / 4 - 0.05), Vector3(0.8, 0.25, 0.1), 0x2a2a2a)
		"dome":
			if v == 1:
				# a second, smaller dome pod beside the main one
				for k in 5:
					var r := 2.4 * cos((k + 1) / 6.0 * PI / 2)
					B(Vector3(w / 2 - 0.5 - r, h + 0.5 + k * 0.5, d / 4 - r), Vector3(r * 2, 0.5, r * 2), sh(P.wall, 0.95))
			else:
				# ring of solar panels
				for k2 in 4:
					var px: float = -w / 2 + 1.5 + k2 * 2.2
					B(Vector3(px, h + 0.6, d / 2 - 2.4), Vector3(1.8, 0.08, 1.4), 0x1a2a4a)
					B(Vector3(px + 0.85, h + 0.3, d / 2 - 1.8), Vector3(0.1, 0.3, 0.1), 0x8a9098)
		"neon":
			if v == 1:
				# giant LED screen on the side
				G(Vector3(-w / 2 - 0.08, 2.0, fz + 2.0), Vector3(0.05, h - 2.6, d - 4.0), mix(P.accent, 0x080810, 0.4))
				for k in 4:
					G(Vector3(-w / 2 - 0.1, 2.5 + k * 1.0, fz + 3.0), Vector3(0.04, 0.3, d * 0.4 - k * 1.2), 0xe8f0ff)
			else:
				# stepped setback crown
				for k2 in 3:
					var inset := 1.0 + k2 * 1.2
					B(Vector3(-w / 2 + inset, h + 0.25 + k2 * 0.9, fz + inset), Vector3(w - inset * 2, 0.9, d - inset * 2 - 1), sh(P.wall, 1.1 + k2 * 0.08))
					G(Vector3(-w / 2 + inset, h + 1.1 + k2 * 0.9, fz + inset - 0.04), Vector3(w - inset * 2, 0.05, 0.05), P.accent)
		"adobe":
			if v == 1:
				# a corner tower
				var tx: float = w / 2 - 2.6
				B(Vector3(tx, h, d / 2 - 3.2), Vector3(2.6, 3.4, 3.2), P.wall)
				G(Vector3(tx + 0.8, h + 1.6, d / 2 - 3.25), Vector3(0.9, 1.0, 0.04), 0x5a3a20)
				for k in 3:
					B(Vector3(tx + k * 0.9, h + 3.4, d / 2 - 3.2), Vector3(0.6, 0.4, 3.2), P.wall)
			else:
				# arcade of three arches along the front
				for k2 in 3:
					var ax: float = -w / 2 + 1.0 + k2 * 1.6
					B(Vector3(ax, 0, fz - 1.6), Vector3(0.4, 3.0, 0.4), sh(P.wall, 0.92))
					cg.mark_local(cg.cur_lot, cg.cur_b, ax - 0.1, fz - 1.7, 0.6, 0.6, 3)
				B(Vector3(-w / 2 + 0.8, 3.0, fz - 1.7), Vector3(w / 2 - 3.2, 0.5, 1.7), sh(P.wall, 0.92), true)
		"tent":
			if v == 1:
				# a smaller side tent pitched against the main one
				for k in 5:
					var hw := 2.2 * (1.0 - k / 5.0)
					B(Vector3(w / 2 + 0.5, 2.6 + k * 0.4, -hw - 1.0), Vector3(2.4, 0.42, hw * 2), P.accent if k % 2 else 0xe8dcc0, true)
				for sz in [-3.0, 1.0]:
					B(Vector3(w / 2 + 2.6, 0, sz), Vector3(0.12, 2.6, 0.12), P.wood)
		"bunker":
			if v == 1:
				# roof turret
				B(Vector3(-1.4, h + 1.1, d / 4 - 1.4), Vector3(2.8, 1.2, 2.8), sh(P.wall, 0.85))
				B(Vector3(-0.2, h + 1.7, d / 4 - 3.2), Vector3(0.4, 0.4, 2.0), 0x2a2a2e)
				G(Vector3(-1.0, h + 1.9, d / 4 - 1.46), Vector3(2.0, 0.12, 0.04), P.accent)
		"temple":
			if v == 1:
				# a gilded dome on the roof
				for k in 6:
					var r2 := 3.0 * cos((k + 0.5) / 6.5 * PI / 2)
					B(Vector3(-r2, h + 0.76 + k * 0.5, d / 6 - r2), Vector3(r2 * 2, 0.5, r2 * 2), P.trim if k >= 4 else sh(P.wall, 1.0))
		"frost":
			if v == 1:
				# wind turbine on a mast
				B(Vector3(w / 2 - 2, h, d / 3), Vector3(0.2, 5.0, 0.2), 0x8a9098)
				for k2 in 3:
					var a2 := k2 * TAU / 3.0
					B(Vector3(w / 2 - 1.9 + cos(a2) * 0.8 - 0.1, h + 5.0 + sin(a2) * 0.8, d / 3 - 0.1), Vector3(0.2, 0.2, 0.2), 0xe8e8e8)

## What each kind of shop puts out on the street, so you can tell them apart before reading the sign.
func kind_front(w:float, d:float, h:float, fz:float) -> void:
	var lot = cg.cur_lot
	var b = cg.cur_b
	match kind:
		"service":
			# two fuel pumps on an island
			B(Vector3(w / 2 - 5.4, 0, fz - 4.6), Vector3(4.2, 0.2, 1.4), 0x5a5e68)
			for k in 2:
				var px: float = w / 2 - 4.8 + k * 2.2
				B(Vector3(px,0.2,fz-4.3),Vector3(0.8,1.7,0.8),mix(P.shop,0x303c4c,0.55))
				for j in 3:
					B(Vector3(px-0.071,0.27+j*0.315,fz-4.335),Vector3(0.942,0.085,0.88),0x37414a)
					B(Vector3(px+j*0.1,1.9+j*0.087,fz-4.3+j*0.1),Vector3(0.8-j*0.2,0.087,0.8-j*0.2),0xca8343)
				for j in 5:
					B(Vector3(px+0.12+j*0.118,1.08,fz-4.357),Vector3(0.076,0.089,0.071),0xe7cd91)
				B(Vector3(px+0.89,0.36,fz-3.85),Vector3(0.072,1.08,0.074),0x24303c)
				B(Vector3(px+0.75,1.42,fz-3.85),Vector3(0.212,0.074,0.074),0x455a63)
				G(Vector3(px + 0.15, 1.3, fz - 4.34), Vector3(0.5, 0.3, 0.04), 0x7dff6a)
				B(Vector3(px + 0.8, 0.8, fz - 4.0), Vector3(0.12, 0.12, 0.5), 0x1a1a1e)
			cg.mark_local(lot, b, w / 2 - 5.4, fz - 4.6, 4.2, 1.4, 2)
		"cantina":
			# outdoor tables with umbrellas
			for k2 in 2:
				var tx: float = (-1.0 if k2 == 0 else 1.0) * (w / 2 - 2.5)
				B(Vector3(tx - 0.6, 0, fz - 3.2), Vector3(1.2, 0.95, 1.2), 0x5a3a2a)
				B(Vector3(tx - 0.05, 0.95, fz - 2.65), Vector3(0.1, 1.6, 0.1), 0x2a2a2a)
				for k3 in 3:
					var rr := 1.4 - k3 * 0.45
					B(Vector3(tx - rr, 2.55 + k3 * 0.15, fz - 2.6 - rr), Vector3(rr * 2, 0.15, rr * 2), P.accent if k3 % 2 == 0 else 0xe8dcc0, true)
				for sd in [-1.0, 1.0]:
					B(Vector3(tx + sd * 1.0 - 0.25, 0, fz - 2.85), Vector3(0.5, 0.5, 0.5), 0x3a2a22)
				cg.mark_local(lot, b, tx - 0.6, fz - 3.2, 1.2, 1.2, 1)
			G(Vector3(-w / 4 - 0.9, 2.9, fz - 0.25), Vector3(1.8, 0.5, 0.04), 0xff5ad0)
		"tailor":
			# mannequins in the front windows: shown as torso shapes on stands
			for sd2 in [-1.0, 1.0]:
				var mx: float = sd2 * (w / 4 + 0.9)
				B(Vector3(mx - 0.05, 0.2, fz + 0.4), Vector3(0.1, 1.4, 0.1), 0x2a2a2a)
				B(Vector3(mx - 0.3, 1.6, fz + 0.3), Vector3(0.6, 0.7, 0.3), pick([0xd8641e, 0x1e2f6a, 0x4a5236, 0xe9e4d6]))
				B(Vector3(mx - 0.1, 2.3, fz + 0.38), Vector3(0.2, 0.2, 0.15), 0xd8c8b8)
		"armory":
			# crossed-blaster emblem and an ammo crate stack
			for k4 in 2:
				var ang := 0.6 if k4 == 0 else -0.6
				for j in 5:
					B(Vector3(-0.15 + sin(ang) * (j - 2) * 0.3, h - 1.6 + cos(ang) * (j - 2) * 0.3, fz - 0.35), Vector3(0.3, 0.3, 0.2), 0x2a2e34)
			for k5 in 3:
				B(Vector3(-w / 2 + 1.0, k5 * 0.6, fz - 1.4 + (k5 % 2) * 0.1), Vector3(1.4, 0.6, 0.9), 0x4a5236)
				B(Vector3(-w / 2 + 1.05, k5 * 0.6 + 0.2, fz - 1.42), Vector3(1.3, 0.1, 0.04), 0xf2c12e)
			cg.mark_local(lot, b, -w / 2 + 1.0, fz - 1.5, 1.4, 1.0, 2)
		"bounty":
			# wanted posters by the door
			for k6 in 4:
				var bx: float = 2.4 + (k6 % 2) * 0.9
				var by: float = 1.4 + (k6 / 2) * 1.1
				B(Vector3(bx, by, fz - 0.3), Vector3(0.7, 0.9, 0.04), 0xe8dcc0)
				B(Vector3(bx + 0.2, by + 0.35, fz - 0.32), Vector3(0.3, 0.35, 0.02), 0x5a4a3a)
				B(Vector3(bx + 0.1, by + 0.12, fz - 0.32), Vector3(0.5, 0.08, 0.02), 0xb02020)
		"market":
			# produce stalls out front
			for sd3 in [-1.0, 1.0]:
				var sx: float = sd3 * (w / 2 - 2.6)
				B(Vector3(sx - 1.1, 0, fz - 2.3), Vector3(2.2, 0.9, 1.2), 0x6a4a2a)
				for k7 in 4:
					B(Vector3(sx - 1.0 + k7 * 0.52, 0.9, fz - 2.2), Vector3(0.45, 0.25 + (k7 % 2) * 0.1, 1.0), [0xd8603a, 0x7dbf4a, 0xf2c14e, 0x9a4ad0][k7])
				for k8 in 2:
					B(Vector3(sx - 1.1 + k8 * 2.1, 0, fz - 2.3), Vector3(0.1, 2.6, 0.1), 0x5a3a22)
				B(Vector3(sx - 1.3, 2.6, fz - 2.5), Vector3(2.6, 0.1, 1.6), P.accent, true)
				cg.mark_local(lot, b, sx - 1.1, fz - 2.3, 2.2, 1.2, 1)
		"dealer":
			# a skimmer parked on a display plinth out front
			B(Vector3(w / 2 - 5.5, 0, fz - 3.6), Vector3(4.5, 0.25, 2.2), 0x3a3f48)
			G(Vector3(w / 2 - 5.5, 0.25, fz - 3.62), Vector3(4.5, 0.04, 0.04), P.shop)
			var ride = Vox.skim_model(pick(D.SKIMS.keys()))
			Vox.skim_thrust(ride, 0, 0, 0)
			ride.transform = cg.acc.xf * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(w / 2 - 3.25, 0.7, fz - 2.5))
			cg.sf.root.add_child(ride)
			cg.mark_local(lot, b, w / 2 - 5.5, fz - 3.6, 4.5, 2.2, 2)
		"relic", "sage":
			# hanging chimes and incense
			for k9 in 5:
				B(Vector3(-1.6 + k9 * 0.8, 3.0 - (k9 % 2) * 0.3, fz - 0.4), Vector3(0.06, 0.5, 0.06), 0xd8b040)
			G(Vector3(2.4, 0.9, fz - 0.6), Vector3(0.12, 0.12, 0.12), 0xffa040)

# ------------------------------------------------------------------ interior extras
## Little things that sell the style indoors (placed clear of the counter and side bays).
func interior_props(w:float, d:float, h:float, cz:float) -> void:
	gallery(w,d,h,cz)
	var fz := -d / 2.0
	cg.acc.pat = -1
	match st:
		"adobe", "tent":
			for sd in [-1.0, 1.0]:
				pot(Vector3(sd * (w / 2 - 1.3), floor_y, cz + 1.2))
			if st == "tent":
				for k in 3:
					B(Vector3(-1.5 + k * 1.0, 0.22, fz + 2.2), Vector3(0.7, 0.25, 0.7), [P.accent, 0xe8dcc0, sh(P.accent, 0.7)][k])
		"timber":
			for sd2 in [-1.0, 1.0]:
				var bx: float = sd2 * (w / 2 - 1.4)
				for k2 in 2:
					B(Vector3(bx - 0.4, floor_y, cz + 0.2 + k2 * 0.9), Vector3(0.8, 1.0, 0.8), 0x6a4a2a)
					B(Vector3(bx - 0.43, 0.45, cz + 0.17 + k2 * 0.9), Vector3(0.86, 0.08, 0.86), 0x3a3a3a)
			B(Vector3(-0.04, h - 1.6, cz - 2.0), Vector3(0.08, 1.0, 0.08), 0x2a2a2a)
			G(Vector3(-0.2, h - 2.0, cz - 2.16), Vector3(0.4, 0.4, 0.4), 0xffc070)
		"neon":
			for sd3 in [-1.0, 1.0]:
				G(Vector3(sd3 * (w / 2 - 0.72), 0.25, fz + 1.0), Vector3(0.05, 0.05, d - 2), P.accent)
		"container", "bunker":
			for sd4 in [-1.0, 1.0]:
				B(Vector3(sd4 * (w / 2 - 1.5) - 0.5, floor_y, cz + 0.3), Vector3(1.0, 0.9, 1.0), [0x8a6a3a, 0x5a6a7a][int(sd4 > 0)])
			B(Vector3(-0.06, h - 1.5, -1), Vector3(0.12, 0.9, 0.12), 0x2a2a2a)
			G(Vector3(-0.3, h - 1.7, -1.24), Vector3(0.6, 0.2, 0.6), 0xfff0d0 if st == "container" else 0xff5040)
		"frost":
			# brazier in the middle of the room
			B(Vector3(-0.5, floor_y, -2.6), Vector3(1.0, 0.5, 1.0), 0x3a3a40)
			G(Vector3(-0.35, 0.7, -2.45), Vector3(0.7, 0.3, 0.7), 0xff7a2a)
		"temple":
			for sd5 in [-1.0, 1.0]:
				for k3 in 2:
					var zc: float = fz + 2.5 + k3 * 4.0
					for k4 in int((h - 0.4) / 0.5):
						B(Vector3(sd5 * (w / 2 - 1.3) - 0.3, 0.2 + k4 * 0.5, zc - 0.3), Vector3(0.6, 0.5, 0.6), P.wall)
					B(Vector3(sd5 * (w / 2 - 1.3) - 0.4, h - 0.5, zc - 0.4), Vector3(0.8, 0.3, 0.8), P.trim, true)
		"dome":
			for sd6 in [-1.0, 1.0]:
				B(Vector3(sd6 * (w / 2 - 1.1) - 0.3, floor_y, cz + 0.5), Vector3(0.6, 1.6, 0.6), 0x3a7a4a)
				B(Vector3(sd6 * (w / 2 - 1.1) - 0.4, floor_y, cz + 0.4), Vector3(0.8, 0.5, 0.8), P.trim)
