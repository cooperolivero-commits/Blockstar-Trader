extends Node
## Autoload "Game": galaxy, player state, economy, jobs, karma, saving and settings.

var _pf := {}
## The game's pixel font (built by tools/pixfont.py): crisp, no smoothing.
func pixel_font(bold:bool) -> Font:
	var k = "b" if bold else "r"
	if _pf.has(k):
		return _pf[k]
	var f = load("res://fonts/blockstar_bold.ttf" if bold else "res://fonts/blockstar.ttf")
	if f == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Consolas", "Courier New"])
		f = sf
	elif f is FontFile:
		f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		f.force_autohinter = false
		f.multichannel_signed_distance_field = false
	_pf[k] = f
	return f

signal toast(text, kind)
signal changed

const SAVE_VER := 3
const SAVE_PATH := "user://save.json"
const SET_PATH := "user://settings.json"

var gal = []          # star systems
var st = {}           # settlement id -> settlement dict
var s = {}            # the saved player state
var main = null        # set by main.gd
var slot := ""         # "" for the normal save, "coop_<seed>" while playing in someone else's galaxy
var cfg = {"mus": true, "sfx": true, "mv": 0.7, "sv": 0.8, "sens": 1.0, "radar": true, "dn": true, "gfx": "high", "retro": 1}
var core_sys := 0
var core_st := ""

const DIFF = {"story": {"n": "Story", "in": 0.5, "d": "You take half damage. For exploring and trading in peace."},
	"normal": {"n": "Normal", "in": 1.0, "d": "The galaxy as intended."},
	"hard": {"n": "Hard", "in": 1.5, "d": "You take 50% more damage. Pirates mean business."}}

func _ready() -> void:
	load_settings()

# ------------------------------------------------------------------ galaxy
func gen_galaxy(seed_v:int) -> void:
	gal.clear()
	st.clear()
	var r = D.rng(seed_v)
	var pts := []
	# scatter systems so each is within ~9 ly of a neighbour
	pts.append(Vector2(50, 35))
	var tries := 0
	while pts.size() < 42 and tries < 9000:
		tries += 1
		var p = Vector2(r.randf_range(4, 96), r.randf_range(4, 66))
		var near = 1e9
		for q in pts:
			near = minf(near, p.distance_to(q))
		if near > 7.0 and near < 13.0:
			pts.append(p)
	for i in pts.size():
		var sy = {"i": i, "name": D.nm(r, 2, 3), "x": pts[i].x, "y": pts[i].y, "star": r.randi_range(0, D.STARS.size() - 1),
			"danger": 0 if i == 0 else r.randi_range(0, 3), "planets": [], "seed": r.randi()}
		gal.append(sy)
	# faction capitals far apart
	var lumen_sys := 0
	var umbral_sys := 0
	var best := -1.0
	for i in range(1, gal.size()):
		for j in range(i + 1, gal.size()):
			var d = Vector2(gal[i].x, gal[i].y).distance_to(Vector2(gal[j].x, gal[j].y))
			if d > best:
				best = d
				lumen_sys = i
				umbral_sys = j
	gal[lumen_sys].danger = 0
	gal[umbral_sys].danger = 3
	# territories: each faction holds the systems clearly closer to its capital; the middle band is free space
	var lc := Vector2(gal[lumen_sys].x, gal[lumen_sys].y)
	var uc := Vector2(gal[umbral_sys].x, gal[umbral_sys].y)
	for sy in gal:
		var pv := Vector2(sy.x, sy.y)
		var dl = pv.distance_to(lc)
		var du = pv.distance_to(uc)
		sy.fac = ""
		if sy.i != 0:
			if dl < du * 0.72:
				sy.fac = "lumen"
			elif du < dl * 0.72:
				sy.fac = "umbral"
		if sy.fac == "umbral" and sy.i != umbral_sys:
			sy.danger = maxi(int(sy.danger), 2)
		elif sy.fac == "lumen" and sy.i != lumen_sys:
			sy.danger = mini(int(sy.danger), 1)
	for sy in gal:
		var pr = D.rng(sy.seed)
		var np = pr.randi_range(2, 5)
		var a0 = pr.randf() * TAU
		for k in np:
			var t: String = D.PTK[pr.randi_range(0, D.PTK.size() - 1)]
			if sy.i == 0 and k == 1:
				t = "core"
			var R = pr.randf_range(900, 1700) if t != "gas" else pr.randf_range(2400, 3200)
			var dist = 9000.0 + k * 7500.0 + pr.randf() * 3000.0
			var a = a0 + k * 2.1 + pr.randf() * 0.8
			var pl = {"i": k, "name": sy.name + " " + ["I", "II", "III", "IV", "V", "VI"][k] if pr.randf() < 0.5 else D.nm(pr, 2, 3),
				"type": t, "R": R, "pos": [cos(a) * dist, pr.randf_range(-600, 600), sin(a) * dist], "st": [], "ring": t == "gas" and pr.randf() < 0.6, "seed": pr.randi()}
			sy.planets.append(pl)
			if t == "gas":
				continue
			var ns = 1 if pr.randf() < 0.55 else 2
			if t == "core":
				ns = 1
			for n in ns:
				var id = "s%d_%d_%d" % [sy.i, k, n]
				var kind = "city" if pr.randf() < 0.55 else "village"
				if t == "core":
					kind = "core"
				var se = {"id": id, "name": D.nm(pr, 2, 3) + (" " + ["Port", "Hollow", "Reach", "Landing", "Market", "Gate", "Rest"][pr.randi_range(0, 6)] if pr.randf() < 0.35 else ""),
					"sys": sy.i, "pl": k, "pt": t, "kind": kind, "hub": "", "cap": false, "seed": pr.randi()}
				# faction space is full of that faction's enclaves; free space has a few of each
				if kind == "city":
					if sy.fac != "" and pr.randf() < 0.4:
						se.hub = sy.fac
					elif sy.fac == "" and pr.randf() < 0.12:
						se.hub = "lumen" if pr.randf() < 0.5 else "umbral"
				pl.st.append(id)
				st[id] = se
	# make sure each capital system has a capital city
	for pair in [[lumen_sys, "lumen"], [umbral_sys, "umbral"]]:
		var sy2: Dictionary = gal[pair[0]]
		var placed := false
		for pl in sy2.planets:
			if pl.st.size() > 0 and not placed:
				var se2: Dictionary = st[pl.st[0]]
				se2.kind = "capital"
				se2.hub = pair[1]
				se2.cap = true
				se2.name = D.FAC[pair[1]].cap.split(" ")[0] + " " + se2.name.split(" ")[0]
				placed = true
		if not placed:
			var pl2: Dictionary = sy2.planets[0]
			pl2.type = "terran" if pair[1] == "lumen" else "lava"
			var id2 = "s%d_%d_cap" % [sy2.i, pl2.i]
			st[id2] = {"id": id2, "name": D.FAC[pair[1]].cap, "sys": sy2.i, "pl": pl2.i, "pt": pl2.type, "kind": "capital", "hub": pair[1], "cap": true, "seed": 99 + sy2.i}
			pl2.st.append(id2)
	# core city
	for pl in gal[0].planets:
		if pl.type == "core" and pl.st.size() > 0:
			core_st = pl.st[0]
			st[core_st].name = "Core " + st[core_st].name.split(" ")[0]
	if core_st == "":
		for pl in gal[0].planets:
			if pl.st.size() > 0:
				core_st = pl.st[0]
				break
	core_sys = 0
	# one space station per system, parked in orbit of a planet
	for sy in gal:
		if sy.planets.is_empty():
			continue
		var sr = D.rng(int(sy.seed) + 31)
		var pk: int = sr.randi_range(0, sy.planets.size() - 1)
		var sid = "stn_%d" % sy.i
		st[sid] = {"id": sid, "name": sy.name + " " + ["Station", "Waypoint", "Orbital", "Dock", "Exchange"][sr.randi_range(0, 4)], "sys": sy.i, "pl": pk, "pt": "station",
			"kind": "station", "hub": "", "cap": false, "seed": sr.randi(), "orbit": sr.randf() * TAU}
		sy.station = sid
	add_honkadoodle()
	# shops
	for id in st:
		var se3: Dictionary = st[id]
		var big: bool = se3.kind != "village"
		var hr = D.rng(se3.seed)
		var full: bool = se3.kind in ["core", "capital"]
		# every settlement can refuel and repair; ships are bought at the landing pad terminal.
		# Cities differ in what else they have; villages have a sage and a relic stall nobody else has.
		se3.shops = {"market": true, "service": true, "yard": big or hr.randf() < 0.3,
			"armory": full or (big and hr.randf() < 0.7), "tailor": full or (big and hr.randf() < 0.6),
			"cantina": full or hr.randf() < (0.8 if big else 0.5), "dealer": full or (big and hr.randf() < 0.5),
			"bounty": full or (big and hr.randf() < 0.45), "hub": se3.hub != "",
			"sage": se3.kind == "village", "relic": se3.kind == "village"}
		if se3.kind == "station":
			se3.shops = {"market": true, "service": true, "yard": true, "armory": true, "tailor": true, "cantina": true, "bounty": true}
		var ships := []
		for k in D.SHIPS.size():
			if hr.randf() < (0.7 if se3.kind == "core" else 0.35):
				ships.append(D.SHIPS[k].id)
		if ships.is_empty():
			ships.append("sparrow")
		se3.ships = ships

# Appended last, with no draws from the existing galaxy's random streams.
var honk_id := -1
var normal_ports := 0
const CANDY = [
	[0x5530b8, 0xff72b4, 0xffb948, 0xfff2ce, 0x62d9fa, 0x5b2470],
	[0x2851bc, 0x42f0c1, 0x8a7aff, 0xfaffed, 0xff9fce, 0x333a87],
	[0x9c2f86, 0xb4ee44, 0x18cba9, 0xffca49, 0xc2a5ff, 0x622298]
]

func add_honkadoodle() -> void:
	honk_id = gal.size()
	normal_ports = st.size()
	var sy := {"i":honk_id, "name":"Honkadoodle", "x":50.0, "y":39.0, "star":0,
		"danger":1, "fac":"", "planets":[], "seed":721035, "station":"honk_dock"}
	gal.append(sy)
	for i in 3:
		var id := "honk_%d" % i
		var biome: String = ["terran", "ice", "jungle"][i]
		var pl := {"i":i, "name":["Bubblegumbo", "Sherbetbert", "Picklemoon"][i],
			"type":biome, "R":[1430, 1250, 1580][i], "pos":[[9800,240,4200],[-15000,-210,10900],[2600,410,-25200]][i],
			"st":[id], "ring":i != 1, "seed":739182+i*3001, "candy":i}
		sy.planets.append(pl)
		st[id] = {"id":id, "name":["Boingburg", "Sundae Junction", "Gherkin Heights"][i],
			"sys":honk_id, "pl":i, "pt":biome, "kind":"city", "hub":"", "cap":false, "seed":7719+i*83}
	st[sy.station] = {"id":sy.station, "name":"The Kazooport", "sys":honk_id,
		"pl":0, "pt":"station", "kind":"station", "hub":"", "cap":false, "seed":37122, "orbit":2.7}

func in_honk() -> bool:
	return honk_id >= 0 and int(s.get("sys", -1)) == honk_id

func candy_palette(kind:String, i:int) -> Dictionary:
	var pt: Dictionary = D.PT[kind].duplicate(true)
	var candy: Array = CANDY[i]
	pt.c = candy.slice(0, 4)
	pt.g = candy[1]
	pt.g2 = candy[2]
	pt.sky = candy[4]
	pt.b = [candy[1], candy[2], candy[3], candy[4], 0xff6652, 0x61ffd6]
	pt.acc = candy[5]
	return pt

func sys_of(i:int) -> Dictionary:
	return gal[i]

func planet_of(se:Dictionary) -> Dictionary:
	return gal[se.sys].planets[se.pl]

func pvec(pl:Dictionary) -> Vector3:
	return Vector3(pl.pos[0], pl.pos[1], pl.pos[2])

func dist_ly(a:int, b:int) -> float:
	return Vector2(gal[a].x, gal[a].y).distance_to(Vector2(gal[b].x, gal[b].y))

func jump_range() -> float:
	if cheat("jumps"):
		return 9999.0
	return stats().fuel * 5.0 + (6.0 if relic("chart") else 0.0)

func cheat(k:String) -> bool:
	return s.has("cheats") and bool(s.cheats.get(k, false))

func cheat_repair() -> void:
	s.hull = stats().hull
	s.fuel = stats().fuel
	s.hp = 100

func cheat_upgrades() -> void:
	for k in D.UPG:
		s.up[k] = 3
	cheat_repair()

func cheat_gear() -> void:
	for w in D.WEAP:
		s.weap[w] = true
	s.boots = true
	s.boots_fuel = 1.0

func cheat_ship(id:String) -> void:
	s.ship = id
	s.hull = stats().hull
	if main != null:
		main.space.refresh_ship_model()

func cheat_ammo() -> void:
	s.mis = int(s.mis) + 10
	s.flr = int(s.flr) + 10

func cheat_clear_bounty() -> void:
	s.wanted = {}
	s.bounty = {}

func cheat_faction(f:String) -> void:
	s.fac = f
	s.facjobs = 99
	s.karma = 60 if f == "lumen" else -60

func route_to(target:int) -> Array:
	if target == s.sys:
		return [s.sys]
	var rng_ly = jump_range() + 0.01
	var prev = {s.sys: -1}
	var q = [s.sys]
	while q.size() > 0:
		var a: int = q.pop_front()
		for b in gal:
			if b.i == honk_id and target != honk_id:
				continue
			if prev.has(b.i):
				continue
			if dist_ly(a, b.i) <= rng_ly:
				prev[b.i] = a
				if b.i == target:
					var path = [b.i]
					var c: int = a
					while c != -1:
						path.push_front(c)
						c = prev[c]
					return path
				q.append(b.i)
	return []

# ------------------------------------------------------------------ player state
func new_game(seed_v:int = -1) -> void:
	if seed_v < 0:
		seed_v = randi() % 900000 + 1000
	gen_galaxy(seed_v)
	s = {"ver": SAVE_VER, "seed": seed_v, "bounty": {}, "cheats": {}, "boots": false, "boots_fuel": 1.0, "focus": 100.0, "skim": "drifter", "skims": {"drifter": true}, "powers": [], "credits": 3000, "ship": "sparrow", "fuel": 6, "hull": 60, "up": {"eng": 0, "shd": 0, "gun": 0, "hold": 0, "tank": 0, "rack": 0},
		"mis": 4, "flr": 6, "cargo": {}, "sys": core_sys, "docked": core_st, "karma": 0, "wanted": {}, "fac": "", "facjobs": 0,
		"weap": {"pistol": true}, "eq": "pistol", "blade_col": 0x6ff0ff, "look": {"b": "smuggler", "h": "none"}, "ward": {"smuggler": true, "none": true},
		"quest": null, "missions": [], "diff": "normal", "inv": false, "hp": 100.0, "visits": {}, "time": 0.0, "kills": 0, "jobs": 0, "played": 0.0}
	s.hull = stats().hull
	save()

func save_path() -> String:
	return SAVE_PATH if slot == "" else "user://%s.json" % slot

func has_save() -> bool:
	return FileAccess.file_exists(save_path())

func load_game() -> bool:
	if not has_save():
		return false
	var f = FileAccess.open(save_path(), FileAccess.READ)
	if f == null:
		return false
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) != TYPE_DICTIONARY:
		return false
	if int(data.get("ver", 0)) != SAVE_VER:
		# the galaxy generator changed: old saves can't be mapped onto it
		return false
	s = data
	gen_galaxy(int(s.seed))
	apply_conquests()
	if not st.has(str(s.docked)):
		return false
	# JSON gives floats: fix ints that matter
	s.sys = int(s.sys)
	s.blade_col = int(s.blade_col)
	for k in ["mis", "flr", "fuel"]:
		s[k] = int(s[k])
	if not st.has(s.docked):
		s.docked = core_st
	# the old relay-tuning duties were retired: drop one in progress
	if s.get("quest") != null and str(s.quest.get("t", "")) == "relay":
		s.quest = null
	return true

func save() -> void:
	if s.is_empty():
		return
	if slot != "" and slot != ("coop_%d" % int(s.seed)):
		push_error("Refusing to write a different galaxy into the co-op save.")
		return
	var f = FileAccess.open(save_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(s))
		f.close()

func load_settings() -> void:
	if FileAccess.file_exists(SET_PATH):
		var f = FileAccess.open(SET_PATH, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(d) == TYPE_DICTIONARY:
			for k in d:
				cfg[k] = d[k]

func save_settings() -> void:
	var f = FileAccess.open(SET_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(cfg))
		f.close()

func diff_in() -> float:
	return DIFF.get(s.get("diff", "normal"), DIFF.normal).in

# ------------------------------------------------------------------ ship stats
func ship() -> Dictionary:
	return D.ship_by_id(s.get("ship", "sparrow"))

func stats() -> Dictionary:
	var sh = ship()
	var u: Dictionary = s.get("up", {"eng": 0, "shd": 0, "gun": 0, "hold": 0, "tank": 0, "rack": 0})
	return {"spd": sh.spd * (1.0 + 0.12 * u.eng), "turn": sh.turn, "cargo": int(sh.cargo * (1.0 + 0.25 * u.hold)), "hull": sh.hull,
		"shield": 30 + sh.hull * 0.3 + 40 * u.shd, "fuel": sh.fuel + 2 * u.tank, "guns": sh.guns, "dmg": 9.0 * (1.0 + 0.25 * u.gun),
		"mis": 4 + 2 * u.rack, "flr": 6 + 2 * u.rack}

func cargo_used() -> int:
	var n := 0
	for k in s.cargo:
		n += int(s.cargo[k])
	return n

# ------------------------------------------------------------------ economy
func price(se:Dictionary, gid:String) -> int:
	var g = D.good_by_id(gid)
	var pt: Dictionary = D.PT[se.pt]
	var m := 1.0
	if pt.prod.has(gid): m *= pt.prod[gid]
	if pt.need.has(gid): m *= pt.need[gid]
	var j = 0.88 + D.ih(D.hs(se.id), D.hs(gid) % 997, int(s.get("time", 0.0) / 600.0), 3) * 0.24
	return maxi(1, int(round(g.b * m * j)))

# One negotiation per settlement and 480-second world day.
func haggle_day() -> int:
	return int(float(s.get("time", 0.0)) / 480.0)

func haggle_result(se:Dictionary) -> int:
	var deal = s.get("haggle_" + str(se.id), null)
	if deal is Dictionary and int(deal.day) == haggle_day():
		return int(deal.result)
	return 0

func market_buy_price(se:Dictionary, gid:String) -> int:
	var price_now := int(ceil(price(se, gid) * 1.05 * price_mul()))
	return int(ceil(price_now * 0.9)) if haggle_result(se) > 0 else price_now

func price_mul() -> float:
	if cheat("free"):
		return 0.0
	return 1.0 if s.karma > -30 else 1.25

func temple_powers(fid:String, tier:int) -> Array:
	var names := []
	for pw in D.POWERS.values():
		if pw.fac in [fid,"any"] and int(pw.r)==tier:
			names.append(pw.n)
	return names

# ------------------------------------------------------------------ faction duties
## Rank in a faction comes only from its duties, and every duty sends you to a different
## star system: the first three stay close to home, the middle three cross the galaxy and the
## last three reach its far edge. Report back at any of the faction's hubs.
const DUTY_TYPES = {
	"lumen": [["shrine", "envoy", "medicine", "rescue"], ["bounty", "recruit", "fetch", "pirates"], ["shrine", "rescue", "recruit", "bounty", "clear"]],
	"umbral": [["shrine", "envoy", "steal", "hit"], ["jailbreak", "recruit", "duel", "raid"], ["shrine", "hit", "recruit", "clear", "jailbreak"]]}
const DUTY_TITLES = {
	"shrine": ["Kindling", "The far vigil", "A light at the edge"], "envoy": ["Word of the Order", "The sealed writ", "Sister house"],
	"recruit": ["New light", "A kind stranger", "One more lantern"], "medicine": ["Mercy run", "Fever road", "The healer's draught"],
	"rescue": ["Lanterns abroad", "No one left behind", "The long road"], "bounty": ["Poisoned wells", "Justice abroad", "The nine rays"],
	"fetch": ["The missing lens", "The lost compass", "Relic road"], "pirates": ["Clear skies", "Pilgrim lanes", "Edge of the map"],
	"snuff": ["Snuffed", "Long shadows", "Total eclipse"], "decree": ["A sealed decree", "The summons", "Night crossing"],
	"recruit_u": ["Whispers recruited", "A useful brute", "New teeth"], "steal": ["Quiet hands", "The black prism", "What was ours"],
	"hit": ["Loose tongue", "Broken oath", "Edge of night"], "jailbreak": ["The cage", "Our own", "Nightfall"],
	"duel": ["Proud blade", "Public lesson", "Humbled"], "raid": ["Starved supply", "Dark lanes", "The far dark"],
	"clear": ["Broken gathering", "Street sweep", "Silent square"]}
## Twists that can turn up on each kind of duty (the same table drives the job board).
const DUTY_TWISTS = {"shrine": ["ambush", "reinforce"], "envoy": ["ambush", "reply"], "recruit": ["spy", "ambush"],
	"medicine": ["ambush"], "rescue": ["turncoat", "reinforce"], "bounty": ["plea"], "hit": ["plea"],
	"jailbreak": ["turncoat"], "fetch": ["owner"], "steal": ["owner"], "clear": ["reinforce"], "duel": ["plea"]}

## Settlements a duty can send you to, in a distance band (0 near, 1 mid, 2 far) from home.
func duty_sites(home_sys:int, band:int) -> Array:
	var far := 1.0
	for sy in gal:
		if sy.i != honk_id:
			far = maxf(far, dist_ly(home_sys, sy.i))
	var lo: float = [0.0, 0.3, 0.6][band] * far
	var hi: float = [0.38, 0.68, 1.01][band] * far
	var used := {}
	for v in s.get("duty_log", []):
		used[int(v)] = true   # saved as floats by JSON
	var out := []
	for id in st:
		var o: Dictionary = st[id]
		if o.sys == home_sys or o.sys == honk_id or o.kind == "station" or used.has(int(o.sys)):
			continue
		var d := dist_ly(home_sys, int(o.sys))
		if d >= lo and d <= hi:
			out.append(o)
	return out

func temple_task(se:Dictionary) -> Dictionary:
	var fid: String = se.hub
	var good: bool = fid == "lumen"
	var member: bool = s.fac == fid
	var enemy: Dictionary = D.FAC[enemy_of(fid)]
	var q := {"temple": true, "good": good, "fac": fid, "state": "go", "n": 0}
	if not member:
		# the initiation: one shrine in the capital itself
		q.merge({"t": "shrine", "title": "Light the path" if good else "Silence the bells", "st": se.id, "sys": se.sys,
			"karma": 30 if good else -30, "reward": 300, "step": -1})
		q.obj = ("Light the beacon shrine in " if good else "Snuff the bell shrine in ") + se.name
		q.text = ("Prove your heart before you take the oath. A beacon shrine in this city has gone dark. Light it." if good
			else "Prove your nerve. The Order rings its bells from a shrine in this city. Put it out.")
		return q
	var step := clampi(int(s.facjobs), 0, 8)
	var band := step / 3
	var cap_st = null
	for id in st:
		if st[id].kind == "capital" and st[id].hub == fid:
			cap_st = st[id]
	var home_sys: int = int(cap_st.sys) if cap_st != null else int(se.sys)
	var rng := D.rng(int(s.seed) + step * 7919 + (17 if good else 29))
	var sites := duty_sites(home_sys, band)
	if sites.is_empty():
		sites = duty_sites(home_sys, 0) + duty_sites(home_sys, 1) + duty_sites(home_sys, 2)
	if sites.is_empty():
		sites = [se]
	var dest: Dictionary = sites[rng.randi_range(0, sites.size() - 1)]
	var pool: Array = DUTY_TYPES[fid][band]
	var kind: String = pool[rng.randi_range(0, pool.size() - 1)]
	var where_s: String = "%s in the %s system" % [dest.name, gal[int(dest.sys)].name]
	var foe_n: String = enemy.n
	var tkey: String = kind
	if not good and kind in ["shrine", "envoy", "recruit"]:
		tkey = {"shrine": "snuff", "envoy": "decree", "recruit": "recruit_u"}[kind]
	var tlist: Array = DUTY_TITLES.get(tkey, ["Duty"])
	q.merge({"t": kind, "title": tlist[mini(band, tlist.size() - 1)], "st": dest.id, "sys": int(dest.sys), "step": step,
		"karma": (5 + band * 2) * (1 if good else -1), "reward": 700 + step * 300 + int(dist_ly(home_sys, int(dest.sys)) * 25)})
	match kind:
		"shrine":
			q.obj = ("Light the beacon shrine in " if good else "Snuff the beacon shrine in ") + dest.name
			q.text = ("A beacon shrine in %s has gone dark, and travellers there are losing their way. Carry the flame to it and light it again." % where_s if good
				else "The Order keeps a beacon shrine burning in %s. Every light they plant is a claim on the dark. Put it out." % where_s)
			if band == 2:
				q.n = 3   # the far shrines are watched
		"envoy":
			q.patient = D.who(rng)
			q.obj = "Deliver the %s to %s" % ["Order's writ" if good else "sealed decree", q.patient]
			q.text = ("Our sister house in %s is waiting on word from the council. Put this writ into the hands of %s, and no one else." % [where_s, q.patient] if good
				else "Carry this decree to %s, our hand in %s. Break the seal and I'll know." % [q.patient, where_s])
		"recruit":
			q.patient = D.who(rng)
			q.obj = "Recruit %s in %s" % [q.patient, dest.name]
			q.text = ("%s, in %s, has been helping strangers with nothing to gain. The Order could use a heart like that. Find them and offer them the oath." % [q.patient, where_s] if good
				else "%s, in %s, broke three arms in a market brawl and didn't even break a sweat. Bring them into the Covenant." % [q.patient, where_s])
		"medicine":
			q.patient = D.who(rng)
			q.obj = "Bring the healer's draught to " + q.patient
			q.text = "Fever has reached %s. Our healer there, %s, ran out of draught days ago. Take them a fresh supply." % [where_s, q.patient]
		"rescue":
			q.gang = D.pick(rng, D.GANGS)
			q.n = 3 + band
			q.captive = D.who(rng)
			q.obj = "Free %s in %s" % [q.captive, dest.name]
			q.text = "The %s are holding our initiate %s in %s. Get them out." % [q.gang, q.captive, where_s]
		"bounty":
			q.target = D.who(rng)
			q.n = 2 + band
			q.obj = "Bring %s, a %s agent, to justice in %s" % [q.target, foe_n, dest.name]
			q.text = "%s, an agent of the %s, has been poisoning wells in %s. Bring them to justice." % [q.target, foe_n, where_s]
		"fetch":
			q.item = D.pick(rng, ["sun lens", "star compass", "dawn bell", "first lantern"])
			q.obj = "Recover the %s in %s" % [q.item, dest.name]
			q.text = "The %s, one of our relics, turned up in %s. Recover it." % [q.item, where_s]
		"pirates":
			q.tsys = int(dest.sys)
			q.st = se.id
			q.sys = int(se.sys)
			q.target = "the %s raider %s" % [foe_n, D.nm(rng, 2, 2)]
			q.obj = "Destroy " + q.target
			q.text = "A %s raider is preying on pilgrims in the %s system. Find it and destroy it." % [foe_n, gal[int(dest.sys)].name]
		"steal":
			q.item = D.pick(rng, ["black prism", "lost cipher", "obsidian key", "hollow crown"])
			q.obj = "Take the %s in %s" % [q.item, dest.name]
			q.text = "The %s sits in a collector's house in %s. It was always ours. Take it back. Quietly." % [q.item, where_s]
		"hit":
			q.target = D.who(rng)
			q.n = 2 + band
			q.obj = "Silence %s in %s" % [q.target, dest.name]
			q.text = "%s has been selling our names to the %s from %s. Make sure they never sell another." % [q.target, foe_n, where_s]
		"jailbreak":
			q.captive = D.who(rng)
			q.n = 2 + band
			q.obj = "Break %s out in %s" % [q.captive, dest.name]
			q.text = "Our agent %s was taken in %s. The wardens are moving them right now. Get them back." % [q.captive, where_s]
		"duel":
			q.target = D.who(rng) + " of the " + foe_n
			q.obj = "Defeat %s in %s" % [q.target, dest.name]
			q.text = "%s is in %s, boasting that no Covenant blade can touch them. Prove them wrong, in front of everyone." % [q.target, where_s]
		"raid":
			q.tsys = int(dest.sys)
			q.st = se.id
			q.sys = int(se.sys)
			q.target = "the %s supply freighter" % foe_n
			q.obj = "Raid " + q.target
			q.text = "A %s supply freighter is crossing the %s system. Knock it out of the sky." % [foe_n, gal[int(dest.sys)].name]
		"clear":
			q.gang = ("%s zealots" % foe_n) if not good else D.pick(rng, D.GANGS)
			q.n = 4 + band
			q.obj = "Drive the %s out of %s" % [q.gang, dest.name]
			q.text = ("The %s have taken over the streets of %s. Drive them out." % [q.gang, where_s] if good
				else "%s preachers have been stirring up %s. Break their gathering." % [foe_n, where_s])
	if DUTY_TWISTS.has(kind) and rng.randf() < 0.45:
		var tw: Array = DUTY_TWISTS[kind]
		q.twist = tw[rng.randi_range(0, tw.size() - 1)]
	q.text += "\n\nReport to any %s hub when it's done." % D.FAC[fid].n
	return q

## The nearest of a faction's hubs to where you are (for reporting a duty).
func nearest_hub(fid:String) -> Dictionary:
	var best := {}
	var bd := INF
	for id in st:
		var o: Dictionary = st[id]
		if o.get("hub", "") != fid or o.sys == honk_id:
			continue
		var d := dist_ly(int(s.sys), int(o.sys)) + (0.0 if o.sys == s.sys else 1.0)
		if d < bd:
			bd = d
			best = o
	return best

func rank_i() -> int:
	return mini(3, int(s.get("facjobs", 0)) / 3)

func relic(k:String) -> bool:
	return bool(s.get("relics", {}).get(k, false))

## Powers you can use right now (faction rank + sage training).
func powers_owned() -> Array:
	var out := []
	var f: String = s.get("fac", "")
	for k in D.POWERS:
		var pw: Dictionary = D.POWERS[k]
		var ok := false
		match pw.fac:
			"any": ok = f != "" and rank_i() >= int(pw.r)
			"sage": ok = false
			_: ok = f == pw.fac and rank_i() >= int(pw.r)
		if s.get("powers", []).has(k):
			ok = true
		if ok:
			out.append(k)
	return out

func ship_value(id:String) -> int:
	return int(D.ship_by_id(id).p * 0.6)

# ------------------------------------------------------------------ karma & crime
func karma(d:int, why:String) -> void:
	s.karma = clampi(int(s.karma) + d, -100, 100)
	check_faction_fit()
	toast.emit("%s%d karma: %s" % ["+" if d > 0 else "", d, why], "g" if d > 0 else "b")
	if d >= 4: Sfx.play("good")
	elif d <= -4: Sfx.play("bad")
	changed.emit()

func karma_label() -> String:
	var k: int = s.karma
	if k >= 60: return "Saint"
	if k >= 30: return "Hero"
	if k >= 10: return "Kind"
	if k > -10: return "Neutral"
	if k > -30: return "Shady"
	if k > -60: return "Outlaw"
	return "Villain"

## Bounties: every crime marks the system it happened in; crimes inside a faction's
## territory also put a bounty on you in every system that faction holds.
func sys_fac(i:int) -> String:
	return str(gal[i].get("fac", "")) if i >= 0 and i < gal.size() else ""

func wanted_in(sys_i:int) -> int:
	var w = int(s.wanted.get("sys:%d" % sys_i, 0))
	var f = sys_fac(sys_i)
	if f != "":
		w = maxi(w, int(s.wanted.get("fac:" + f, 0)))
	return w

func wanted_here() -> int:
	if s.is_empty():
		return 0
	return wanted_in(int(s.sys))

func crime(what:String, lvl:int) -> void:
	if s.is_empty():
		return
	var k = "sys:%d" % int(s.sys)
	s.wanted[k] = mini(5, int(s.wanted.get(k, 0)) + lvl)
	var f = sys_fac(int(s.sys))
	var extra := ""
	if f != "":
		var fk = "fac:" + f
		s.wanted[fk] = mini(5, int(s.wanted.get(fk, 0)) + lvl)
		extra = " Every %s system now has your face on a wanted poster." % D.FAC[f].n
	toast.emit("Crime: %s. Wanted level %d in %s.%s" % [what, wanted_here(), gal[int(s.sys)].name, extra], "b")
	changed.emit()

func bounty_total() -> int:
	var n := 0
	for k in s.wanted:
		n += int(s.wanted[k]) * 250
	return n

## Factions throw out members whose karma drifts too far from their creed.
func check_faction_fit() -> void:
	var f: String = s.get("fac", "")
	if f == "":
		return
	var k = int(s.karma)
	if (f == "lumen" and k < -15) or (f == "umbral" and k > 15):
		s.fac = ""
		s.facjobs = 0
		if s.has("order_progress"): s.order_progress.erase(f)
		s.expelled = f
		toast.emit("The %s have cast you out. Your karma no longer fits their creed." % D.FAC[f].n, "b")
		if main != null:
			main.ui.cutscene_expelled(f)
		changed.emit()

# ------------------------------------------------------------------ jobs
func make_quest(se:Dictionary, r:RandomNumberGenerator, good:bool, fac:String = "") -> Dictionary:
	var pool: Array = (D.QG + ["pirates", "escort", "race", "courier"]) if good else (D.QB + ["raid", "duel", "frame"])
	var t: String = D.pick(r, pool)
	var base = (r.randi_range(6, 14) if good else r.randi_range(16, 34)) * 100
	var q = {"t": t, "good": good, "st": se.id, "sys": se.sys, "reward": int(base * (1.6 if fac != "" else 1.0)),
		"karma": r.randi_range(6, 12) if good else -r.randi_range(12, 22), "fac": fac, "state": "go", "n": 0}
	var tn: String = se.name
	match t:
		"fetch":
			q.item = D.pick(r, D.ITEMS)
			q.text = "I lost my %s somewhere in %s. It was right here, then it wasn't! Could you find it?" % [q.item, tn]
			q.obj = "Find the " + q.item
		"steal":
			q.item = D.pick(r, D.LOOT)
			q.text = "Someone in this town is sitting on a %s. It should be mine. Fetch it. Quietly. The guards won't like it." % q.item
			q.obj = "Steal the " + q.item
		"clear":
			q.gang = D.pick(r, D.GANGS)
			q.n = r.randi_range(3, 5)
			q.text = "The %s are bullying folks a few streets over. Please send them packing." % q.gang
			q.obj = "Defeat the " + q.gang
		"hit":
			q.target = D.who(r)
			q.n = 3
			q.text = "%s owes me a great deal of money and an apology. I'll settle for them never walking these streets again." % q.target
			q.obj = "Eliminate " + q.target
		"rescue":
			q.gang = D.pick(r, D.GANGS)
			q.n = r.randi_range(2, 4)
			q.captive = D.who(r)
			q.text = "The %s grabbed my friend %s and are holding them a few streets over. Please get them out!" % [q.gang, q.captive]
			q.obj = "Rescue %s" % q.captive
		"bounty":
			q.target = D.who(r)
			q.n = 2
			q.text = "The notorious %s is hiding out in %s. The guards posted a reward, but nobody's brave enough. Are you?" % [q.target, tn]
			q.obj = "Bring %s to justice" % q.target
		"medicine":
			q.patient = D.who(r)
			q.text = "My neighbour %s is sick and can't leave home. Could you run this medicine over? My knees!" % q.patient
			q.obj = "Bring medicine to " + q.patient
			q.reward = int(q.reward * 0.6)
		"donate":
			q.cost = r.randi_range(3, 8) * 100
			q.reward = 0
			q.karma = r.randi_range(8, 14)
			q.text = "The orphanage roof leaks every time it rains, and on this planet it rains soup. Could you spare %d credits?" % q.cost
			q.obj = "Donate %d cr to the orphanage" % q.cost
		"extort":
			q.text = "The market's shopkeeper hasn't paid for \"protection\" this month. Go and remind them. Politely. With your blaster."
			q.obj = "Shake down the market"
		"sabotage":
			q.text = "Plant this humming device at the fuel depot by the spaceport. Don't ask what it does. Definitely don't stand near it."
			q.obj = "Sabotage the fuel depot"
		"jailbreak":
			q.captive = D.who(r)
			q.n = 2
			q.text = "The guards locked up my associate %s. Two wardens are walking them across town right now. Bust them out." % q.captive
			q.obj = "Break %s out of custody" % q.captive
		"deliver", "smuggle":
			var dest = random_other_st(r, se)
			q.to = dest.id
			q.tsys = dest.sys
			q.toName = dest.name
			if t == "deliver":
				q.text = "These seed packets need to reach %s in the %s system. The farmers there are counting on them." % [dest.name, gal[dest.sys].name]
				q.obj = "Deliver seeds to " + dest.name
			else:
				q.text = "Take this crate of... let's call it 'spice' to %s in the %s system. Customs doesn't need to know." % [dest.name, gal[dest.sys].name]
				q.obj = "Smuggle the crate to " + dest.name
		"pirates":
			var sy = random_sys_near(r, se.sys)
			q.tsys = sy
			q.target = D.nm(r, 2, 2) + " the " + D.pick(r, ["Grim", "Loud", "Sticky", "Unwashed", "Terrible"])
			q.text = "The pirate %s has been raiding convoys in the %s system. Blast them out of the sky." % [q.target, gal[sy].name]
			q.obj = "Destroy %s's ship" % q.target
		"escort":
			q.vip = D.who(r)
			q.text = "Ambassador %s has to reach the market alive. Some people would rather they didn't. Walk them there." % q.vip
			q.obj = "Escort %s to the market" % q.vip
		"race":
			q.text = "Street race! Hit every checkpoint in your skimmer before the clock runs out. Fastest pilot in town gets the purse."
			q.obj = "Win the skimmer race"
			q.karma = 3
		"courier":
			q.patient = D.who(r)
			q.text = "This sealed letter must reach %s in the next two minutes, or the wedding is off. Run!" % q.patient
			q.obj = "Rush the letter to " + q.patient
		"duel":
			q.target = D.who(r) + " the " + D.pick(r, ["Unbeaten", "Cruel", "Peacock", "Swift"])
			q.text = "%s has been humiliating everyone in the plaza with a blade. Humiliate them back. Publicly." % q.target
			q.obj = "Beat %s in a duel" % q.target
			q.karma = -6
		"frame":
			q.text = "Plant this stolen bracelet at the Fuel & repair counter. When the guards find it, my rival goes down, not me."
			q.obj = "Plant the evidence"
		"raid":
			var sy2 = random_sys_near(r, se.sys)
			q.tsys = sy2
			q.target = "the " + D.nm(r, 2, 2) + " Trading Co. freighter"
			q.text = "A fat freighter is passing through the %s system. Knock it out and the cargo is yours. Ask no questions." % gal[sy2].name
			q.obj = "Raid " + q.target
	# about a third of jobs hide a twist
	var tw = {"fetch": ["owner"], "steal": ["owner"], "clear": ["reinforce"], "rescue": ["turncoat", "reinforce"], "bounty": ["plea"],
		"hit": ["plea"], "jailbreak": ["turncoat"], "medicine": ["ambush"], "escort": ["betray"], "duel": ["plea"], "courier": ["reply"]}
	if tw.has(t) and r.randf() < 0.38:
		q.twist = tw[t][r.randi_range(0, tw[t].size() - 1)]
	return q

## A bounty-office contract: an outlaw holed up in another settlement nearby.
func make_hunt(se:Dictionary, r:RandomNumberGenerator) -> Dictionary:
	var dest = random_other_st(r, se)
	var crimes = ["piracy", "smuggling", "arson", "fraud", "grand larceny", "desertion", "cattle-beast rustling"]
	var q = {"t": "hunt", "good": true, "st": dest.id, "sys": dest.sys, "at": dest.id, "reward": r.randi_range(25, 60) * 100,
		"karma": 4, "fac": "", "state": "go", "n": 3, "target": D.who(r), "crime": D.pick(r, crimes)}
	q.obj = "Bring in %s at %s" % [q.target, dest.name]
	q.hint = D.pick(r, ["They hire muscle.", "Armed and twitchy.", "Talks a lot. Shoots more.", "Rumour says they'll beg."])
	q.text = q.obj
	if r.randf() < 0.5:
		q.twist = "plea"
	return q

func random_other_st(r:RandomNumberGenerator, se:Dictionary) -> Dictionary:
	var ids = st.keys()
	if se.sys != honk_id:
		ids.resize(normal_ports)
	for k in 40:
		var o: Dictionary = st[ids[r.randi_range(0, ids.size() - 1)]]
		if o.id != se.id and dist_ly(o.sys, se.sys) <= 22.0:
			return o
	return st[ids[0]] if ids[0] != se.id else st[ids[1]]

func random_sys_near(r:RandomNumberGenerator, from:int) -> int:
	var c := []
	for sy in gal:
		if (sy.i != honk_id or from == honk_id) and dist_ly(sy.i, from) <= 16.0:
			c.append(sy.i)
	return c[r.randi_range(0, c.size() - 1)] if c.size() > 0 else from

## The objective a job points at: {sys, st (id or ""), t}
func obj_of(q) -> Dictionary:
	if q == null:
		return {}
	if q.t in ["deliver", "smuggle"] and q.state == "go":
		return {"sys": int(q.tsys), "st": q.to, "t": q.obj}
	if q.t in ["pirates", "raid"] and q.state == "go":
		return {"sys": int(q.tsys), "st": "", "t": q.obj}
	if q.get("temple",false) and q.state == "return":
		var hub := nearest_hub(str(q.fac))
		if not hub.is_empty():
			return {"sys": int(hub.sys), "st": hub.id, "t": "Report to the %s hub in %s" % [D.FAC[q.fac].n, hub.name]}
		return {"sys":int(q.sys),"st":q.st,"t":"Report to any %s hub" % D.FAC[q.fac].n}
	return {"sys": int(q.sys), "st": q.st, "t": q.obj if q.state == "go" else "Return to the job giver in " + st[q.st].name}

func objectives() -> Array:
	var L := []
	if s.quest != null and s.quest.t != "donate":
		var o = obj_of(s.quest)
		o.q = s.quest
		o.kind = "job"
		L.append(o)
	for m in s.missions:
		L.append({"sys": int(m.sys), "st": m.to, "t": "Deliver %s to %s" % [m.kind.to_lower(), m.toName], "kind": "del", "m": m})
	return L

func where(o:Dictionary) -> String:
	if o.is_empty():
		return ""
	var se = st.get(o.st, null) if o.st != "" else null
	if int(o.sys) == int(s.sys):
		if se == null:
			return "Here, in this star system"
		if main and main.cur_st != null and main.cur_st.id == se.id and main.on_planet():
			return "Right here in " + se.name
		return "%s on %s, in this system" % [se.name, planet_of(se).name]
	var r = route_to(int(o.sys))
	var n = r.size() - 1
	var jumps = "out of jump range" if r.is_empty() else ("%d jump%s" % [n, "s" if n > 1 else ""])
	return "%s%s system · %s" % [(se.name + ", ") if se else "", gal[int(o.sys)].name, jumps]

func finish_quest(paid:bool = true) -> void:
	var q = s.quest
	if q == null:
		return
	if q.has("campaign"):
		campaign_step_done(q)
		return
	if paid and q.reward > 0:
		s.credits += q.reward
		toast.emit("Job done! +%s" % D.cr(q.reward), "g")
	karma(int(q.karma), "job: " + str(q.obj).to_lower())
	if q.get("temple", false) and q.fac != "" and q.fac == s.fac and int(q.get("step", -1)) >= 0:
		var before = rank_i()
		s.facjobs += 1
		if not s.has("duty_log"):
			s.duty_log = []
		s.duty_log.append(int(q.get("tsys", q.sys)))
		if rank_i() > before and main != null:
			main.ui.cutscene_rank(s.fac, rank_i())
	s.jobs += 1
	s.quest = null
	Sfx.play("quest")
	save()
	changed.emit()

func rank_name() -> String:
	if s.fac == "":
		return ""
	var i = mini(3, int(s.facjobs) / 3)
	return D.FAC[s.fac].ranks[i]


# ------------------------------------------------------------------ ascension and conquest
## Jobs that finish themselves the moment their objective is met (campaign battles).
func _process(_dt:float) -> void:
	if s.is_empty() or s.get("quest") == null:
		return
	var q = s.quest
	if q.get("auto", false) and q.get("state", "") == "return":
		finish_quest(true)

func enemy_of(f:String) -> String:
	return "umbral" if f == "lumen" else "lumen"

func is_leader() -> bool:
	return s.get("leader", "") != "" and s.get("leader", "") == s.get("fac", "")

## Become the head of your faction (after the Trial of Ascension).
func ascend(f:String) -> void:
	s.leader = f
	if not s.has("conquered"):
		s.conquered = {}
	toast.emit("You now lead the %s." % D.FAC[f].n, "g")
	save()
	changed.emit()

## Re-apply systems you've taken (the galaxy is regenerated from its seed on load).
func apply_conquests() -> void:
	for k in s.get("conquered", {}):
		var i := int(k)
		if i >= 0 and i < gal.size():
			flip_system(i, str(s.conquered[k]))

func flip_system(i:int, f:String) -> void:
	var old: String = str(gal[i].get("fac", ""))
	gal[i].fac = f
	for id in st:
		var se2: Dictionary = st[id]
		if int(se2.sys) == i and se2.get("hub", "") != "" and se2.hub != f:
			se2.hub = f
	if old != "" and old != f:
		gal[i].danger = maxi(1, int(gal[i].get("danger", 1)) - 1)

## Enemy-held systems you could march on, nearest first.
func war_targets() -> Array:
	var me: String = s.get("leader", "")
	if me == "":
		return []
	var foe := enemy_of(me)
	var out := []
	for sy in gal:
		if str(sy.get("fac", "")) != foe or sy.i == honk_id:
			continue
		if campaign_site(sy.i).is_empty():
			continue
		out.append(sy)
	out.sort_custom(func(a, b): return dist_ly(int(s.sys), a.i) < dist_ly(int(s.sys), b.i))
	return out

## The settlement a campaign is fought over: the system's faction hub if it has one, else its biggest town.
func campaign_site(i:int) -> Dictionary:
	var best := {}
	var score := -1
	for id in st:
		var se2: Dictionary = st[id]
		if int(se2.sys) != i or se2.kind in ["station", "freighter", "deck", "sanctuary"]:
			continue
		var sc: int = {"capital": 4, "city": 2, "core": 3, "village": 1}.get(se2.kind, 0) + (3 if se2.get("hub", "") != "" else 0)
		if sc > score:
			score = sc
			best = se2
	return best

const CAMPAIGN_STEPS = ["Break their fleet", "Storm the garrison", "Topple the governor"]

## Quest for one stage of the campaign to take system i.
func campaign_quest(i:int, step:int) -> Dictionary:
	var me: String = s.leader
	var foe := enemy_of(me)
	var site := campaign_site(i)
	var r := D.rng(int(s.seed) + i * 97 + step * 13)
	var fname: String = D.FAC[foe].n
	var sysn: String = gal[i].name
	var q := {"campaign": i, "cstep": step, "good": me == "lumen", "st": site.id, "sys": i, "fac": "", "state": "go", "n": 0,
		"karma": 0, "reward": 2500 + step * 1500, "auto": true}
	match step:
		0:
			q.t = "pirates"
			q.tsys = i
			q.target = "the %s flagship %s" % [fname, D.nm(r, 2, 2)]
			q.obj = "Destroy %s" % q.target
			q.text = "Their fleet holds the %s system. Sink the flagship and the rest will scatter." % sysn
		1:
			q.t = "clear"
			q.gang = "%s garrison" % fname
			q.n = 5
			q.obj = "Storm the garrison in %s" % site.name
			q.text = "Land at %s and break the garrison holding the streets." % site.name
		_:
			q.t = "duel"
			q.target = ("Governor " if foe == "umbral" else "High Warden ") + D.who(r)
			q.obj = "Defeat %s in %s" % [q.target, site.name]
			q.text = "%s rules %s for the %s. Face them, and the system is ours." % [q.target, site.name, fname]
	q.title = "Campaign for %s · %s" % [sysn, CAMPAIGN_STEPS[mini(step, 2)]]
	return q

func start_campaign(i:int) -> void:
	s.quest = campaign_quest(i, 0)
	toast.emit("The campaign for %s begins: %s." % [gal[i].name, s.quest.obj], "g")
	save()
	changed.emit()

func campaign_step_done(q:Dictionary) -> void:
	s.credits += int(q.reward)
	toast.emit("%s complete. +%s" % [q.title, D.cr(int(q.reward))], "g")
	Sfx.play("quest")
	var i := int(q.campaign)
	var step := int(q.cstep) + 1
	s.jobs += 1
	if step < 3:
		s.quest = campaign_quest(i, step)
		toast.emit("Next: " + s.quest.obj, "g")
	else:
		s.quest = null
		conquer(i)
	save()
	changed.emit()

func conquer(i:int) -> void:
	var me: String = s.leader
	if not s.has("conquered"):
		s.conquered = {}
	s.conquered[str(i)] = me
	flip_system(i, me)
	toast.emit("The %s system now flies the banner of the %s!" % [gal[i].name, D.FAC[me].n], "g")
	if main != null:
		var left := war_targets().size()
		var who: String = D.LEADERS[me][1] if me == "lumen" else "Your herald"
		var lines := [{"who": who, "col": D.FAC[me].col, "text": "%s is ours. Its people will learn our ways." % gal[i].name}]
		if left == 0:
			lines.append({"who": who, "col": D.FAC[me].col, "text": "That was the last of them. The galaxy answers to you now."})
		else:
			lines.append({"who": who, "col": D.FAC[me].col, "text": "%d of their systems remain. The war table awaits." % left})
		main.ui.cutscene(lines, me)
