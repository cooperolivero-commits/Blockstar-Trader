extends Node
## Online co-op (autoload "Net") over Godot's built-in ENet networking. No servers to pay for:
## one player hosts from their own computer, the others join by the host's address.
## Over the internet the easy way is Tailscale (free): everyone joins the same tailnet and the
## guests type the host's 100.x.y.z address. See COOP.md.
##
## Who runs what:
##  - The host's galaxy seed is shared, so every player has the same stars, planets and cities.
##  - Every player keeps their own credits, cargo, ship and save (guests get a separate co-op save).
##  - Each player sends where they are about 15 times a second (ship, walking pose, skimmer).
##  - In a star system, the pilot with the lowest id who is flying there runs the AI ships
##    ("system authority"), and the others mirror them. Everybody shoots at the same ships.
##  - Ground fights stay per-player for now: you see each other walk, drive and shoot, but each
##    player's city has its own NPCs.

const PORT := 24750
const PROTO := 1          # bump when the network messages change, so mismatched builds refuse to connect
const MAX_PLAYERS := 4
const SEND_DT := 1.0 / 15.0
const SNAP_DT := 1.0 / 10.0

signal roster_changed

var active := false       # in a co-op session (host, or guest that was welcomed)
var is_host := false
var joining := false
var my_name := "Pilot"
var seed_v := -1          # galaxy seed of the session
var peers := {}           # peer id -> {"name", "prof": {}, "st": {}, "age": seconds since last state}
var send_t := 0.0
var snap_t := 0.0
var prof_t := 0.0
var prof_sent := ""

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)

func main():
	return Game.main

func my_id() -> int:
	if active or joining:
		return multiplayer.get_unique_id()
	return 1

func toast(t:String, k:String = "n") -> void:
	if main() != null and main().ui != null:
		main().ui.toast(t, k)

static func default_name() -> String:
	for k in ["USER", "USERNAME"]:
		var v := OS.get_environment(k)
		if v != "":
			return v.substr(0, 16)
	return "Pilot"

# ------------------------------------------------------------------ room codes
## A room code is just the host's address squeezed into a few letters, so nobody has to
## type a 100.x.y.z address. No server is involved: the guest's game turns the code back
## into the address. Tailscale addresses (100.64.0.0/10) become 5 letters, home Wi-Fi
## addresses (192.168.x.y) 4 letters, and any other IPv4 address 7 letters.
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no I, O, 0 or 1 to mix up

static func ip_to_int(ip:String) -> int:
	var parts := ip.split(".")
	if parts.size() != 4:
		return -1
	var v := 0
	for p in parts:
		if not p.is_valid_int() or int(p) < 0 or int(p) > 255:
			return -1
		v = (v << 8) | int(p)
	return v

static func int_to_ip(v:int) -> String:
	return "%d.%d.%d.%d" % [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]

static func to_letters(v:int, n:int) -> String:
	var out := ""
	for i in n:
		out = CODE_CHARS[v & 31] + out
		v >>= 5
	return out

static func code_for_ip(ip:String) -> String:
	var v := ip_to_int(ip)
	if v < 0:
		return ""
	if (v >> 22) == ((100 << 2) | 1):      # 100.64.0.0/10: Tailscale
		return to_letters(v & 0x3FFFFF, 5)
	if (v >> 16) == ((192 << 8) | 168):    # 192.168.0.0/16: home Wi-Fi
		return to_letters(v & 0xFFFF, 4)
	return to_letters(v, 7)

## Turn a code (or a plain address) back into an address. Returns "" if it isn't one.
static func ip_for_code(code:String) -> String:
	code = code.strip_edges()
	if code.contains("."):
		return code if ip_to_int(code) >= 0 else ""
	code = code.to_upper().replace("-", "").replace(" ", "")
	var v := 0
	for ch in code:
		var k := CODE_CHARS.find(ch)
		if k < 0:
			return ""
		v = (v << 5) | k
	match code.length():
		5:
			if v > 0x3FFFFF:
				return ""
			return int_to_ip((((100 << 2) | 1) << 22) | v)
		4:
			if v > 0xFFFF:
				return ""
			return int_to_ip((((192 << 8) | 168) << 16) | v)
		7:
			if v > 0xFFFFFFFF:
				return ""
			return int_to_ip(v)
	return ""

## This computer's best address for friends to reach: Tailscale first, then home Wi-Fi, then other private ones.
static func my_address() -> String:
	var best := ""
	var rank := 9
	for a in IP.get_local_addresses():
		var v := ip_to_int(a)
		if v < 0 or (v >> 24) == 127 or (v >> 16) == ((169 << 8) | 254):
			continue
		var r := 9
		if (v >> 22) == ((100 << 2) | 1):
			r = 0
		elif (v >> 16) == ((192 << 8) | 168):
			r = 1
		elif (v >> 24) == 10 or (v >> 20) == ((172 << 4) | 1):
			r = 2
		if r < rank:
			rank = r
			best = a
	return best

var code_cache := ""
var code_t := -1.0

## This host's room code (re-checked every few seconds, in case Tailscale was just turned on).
func room_code() -> String:
	var now := Time.get_ticks_msec() / 1000.0
	if code_t < 0.0 or now - code_t > 5.0:
		code_t = now
		code_cache = code_for_ip(my_address())
	return code_cache

func is_tailscale_code(code:String) -> bool:
	return code.length() == 5

# ------------------------------------------------------------------ session
## Start hosting. Returns an error message, or "" on success.
func host(name_s:String) -> String:
	leave()
	var p := ENetMultiplayerPeer.new()
	var err := p.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		return "Couldn't open port %d. Is another copy of the game already hosting?" % PORT
	multiplayer.multiplayer_peer = p
	active = true
	is_host = true
	my_name = clean_name(name_s)
	seed_v = int(Game.s.get("seed", -1)) if not Game.s.is_empty() else -1
	roster_changed.emit()
	return ""

## Start connecting to a host. The game starts when the host welcomes us (see welcome()).
func join(ip:String, name_s:String) -> String:
	leave()
	if ip.strip_edges() == "":
		return "Type the host's room code first."
	var addr := ip_for_code(ip)
	if addr == "":
		return "That room code doesn't look right. It's 4, 5 or 7 letters and numbers, like KQ7XB."
	ip = addr
	var p := ENetMultiplayerPeer.new()
	var err := p.create_client(ip, PORT)
	if err != OK:
		return "Couldn't start connecting to %s." % ip
	multiplayer.multiplayer_peer = p
	joining = true
	my_name = clean_name(name_s)
	return ""

func leave() -> void:
	var was := active or joining
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	is_host = false
	joining = false
	peers.clear()
	prof_sent = ""
	if was:
		roster_changed.emit()

static func clean_name(n:String) -> String:
	n = n.strip_edges().replace("\n", " ")
	if n == "":
		n = "Pilot"
	return n.substr(0, 16)

func pname(id:int) -> String:
	if id == my_id():
		return my_name
	if peers.has(id):
		return str(peers[id].name)
	return "Pilot %d" % id

func peer(id:int) -> Dictionary:
	if not peers.has(id):
		peers[id] = {"name": "Pilot", "prof": {}, "st": {}, "age": 99.0}
	return peers[id]

func _on_peer_connected(id:int) -> void:
	# Tell the newcomer who we are (once we are in the game ourselves).
	if active and not Game.s.is_empty():
		profile.rpc_id(id, my_profile())

func _on_peer_disconnected(id:int) -> void:
	if peers.has(id):
		if active:
			toast("%s left the game." % pname(id), "w")
		peers.erase(id)
		roster_changed.emit()

func _on_connected() -> void:
	if not joining:
		return
	hello.rpc_id(1, PROTO, Game.SAVE_VER, my_name)

func _on_failed() -> void:
	if not joining:
		return
	leave()
	toast("Couldn't reach the host. Check the room code, that the host is in game, and that you're both signed in to Tailscale.", "b")
	if main() != null and main().mode == "title":
		main().ui.open_coop()

func _on_server_gone() -> void:
	var was := active
	leave()
	if was:
		toast("Lost connection to the host. You can keep playing; your co-op progress is saved.", "b")

# ------------------------------------------------------------------ handshake
@rpc("any_peer", "call_remote", "reliable")
func hello(proto:int, save_ver:int, name_s:String) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if proto != PROTO or save_ver != Game.SAVE_VER:
		rejected.rpc_id(id, "Your game version doesn't match the host's. Both of you need the same version of the game.")
		return
	if Game.s.is_empty() or main().mode == "title":
		rejected.rpc_id(id, "The host isn't in a game yet. Ask them to start or continue a game first.")
		return
	peer(id).name = clean_name(name_s)
	welcome.rpc_id(id, int(Game.s.seed), my_name)
	toast("%s joined the game." % pname(id), "g")
	roster_changed.emit()

@rpc("authority", "call_remote", "reliable")
func welcome(seed_in:int, host_name:String) -> void:
	# Back or Continue can win the race with a delayed handshake.
	if not joining:
		return
	if main().mode != "title" or main().ui.kind != "coop" or seed_in < 0:
		leave()
		return
	joining = false
	active = true
	seed_v = seed_in
	peer(1).name = host_name
	roster_changed.emit()
	main().start_coop_guest(seed_in)
	toast("Connected to %s's galaxy." % host_name, "g")

@rpc("authority", "call_remote", "reliable")
func rejected(reason:String) -> void:
	if not joining:
		return
	leave()
	toast(reason, "b")
	if main() != null and main().mode == "title":
		main().ui.open_coop()

# ------------------------------------------------------------------ profile and state
func my_profile() -> Dictionary:
	return {"name": my_name, "look": Game.s.get("look", {}), "ship": str(Game.s.get("ship", "")), "skim": str(Game.s.get("skim", "drifter")),
		"eq": str(Game.s.get("eq", "none")), "blade_col": int(Game.s.get("blade_col", 0x6ff0ff))}

@rpc("any_peer", "call_remote", "reliable")
func profile(d:Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	var p := peer(id)
	var fresh: bool = p.prof.is_empty()
	p.prof = d
	p.name = clean_name(str(d.get("name", p.name)))
	if fresh:
		roster_changed.emit()

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func st(d:Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	var p := peer(id)
	var old: Dictionary = p.st
	p.st = d
	p.age = 0.0
	if main() != null and main().coop != null:
		main().coop.on_state(id, old, d)

func _process(dt:float) -> void:
	for id in peers:
		peers[id].age = float(peers[id].age) + dt
	if not active or main() == null or main().mode == "title" or Game.s.is_empty():
		return
	if is_host and seed_v < 0:
		seed_v = int(Game.s.seed)
	prof_t -= dt
	if prof_t <= 0.0:
		prof_t = 0.5
		var pr := my_profile()
		var h := JSON.stringify(pr)
		if h != prof_sent:
			prof_sent = h
			profile.rpc(pr)
	send_t -= dt
	if send_t <= 0.0:
		send_t = SEND_DT
		st.rpc(main().coop.pack_state())
	snap_t -= dt
	if snap_t <= 0.0:
		snap_t = SNAP_DT
		var sp = main().space
		if main().mode == "space" and space_auth(sp.sys_i) and others_in(sp.sys_i).size() > 0:
			e_snap.rpc(sp.sys_i, sp.snapshot())

# ------------------------------------------------------------------ who is where
## Peers whose latest state says they are flying in system `sys`.
func others_in(sys:int) -> Array:
	var out := []
	for id in peers:
		var s: Dictionary = peers[id].st
		if str(s.get("m", "")) == "space" and int(s.get("sys", -1)) == sys and float(peers[id].age) < 3.0:
			out.append(id)
	return out

## The player who runs the AI ships of `sys`: the lowest id flying there.
func space_auth_id(sys:int, include_me:bool = true) -> int:
	var best := 1 << 30
	if include_me and main() != null and main().mode == "space" and main().space.sys_i == sys:
		best = my_id()
	for id in others_in(sys):
		best = mini(best, int(id))
	return best

func space_auth(sys:int) -> bool:
	if not active:
		return true
	return space_auth_id(sys) == my_id()

## Where a remote pilot's ship is right now (extrapolated from their last update).
func remote_ship_pos(id:int) -> Vector3:
	if not peers.has(id):
		return Vector3(1e9, 1e9, 1e9)
	var s: Dictionary = peers[id].st
	if not s.has("ship"):
		return Vector3(1e9, 1e9, 1e9)
	var t: Transform3D = s.ship
	return t.origin + t.basis.z * float(s.get("v", 0.0)) * minf(float(peers[id].age), 0.5)

func remote_ship_vel(id:int) -> Vector3:
	if not peers.has(id) or not peers[id].st.has("ship"):
		return Vector3.ZERO
	var t: Transform3D = peers[id].st.ship
	return t.basis.z * float(peers[id].st.get("v", 0.0))

# ------------------------------------------------------------------ space combat messages
func sp():
	return main().space if main() != null else null

func here(sys:int) -> bool:
	return main() != null and main().mode in ["space", "dead"] and sp().sys_i == sys

## Authority -> everyone: the AI ships in a system.
@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func e_snap(sys:int, list:Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not here(sys) or main().mode != "space":
		return
	if space_auth_id(sys) != id:
		return
	sp().apply_snapshot(list)

## Anyone -> authority: I hit ship `eid` for `dmg`.
@rpc("any_peer", "call_remote", "reliable")
func e_hit(sys:int, eid:String, dmg:float) -> void:
	if here(sys):
		sp().remote_hit(eid, dmg, multiplayer.get_remote_sender_id())

## Authority -> everyone: ship `eid` was destroyed by player `by`.
@rpc("any_peer", "call_remote", "reliable")
func e_kill(sys:int, eid:String, by:int, info:Dictionary) -> void:
	if here(sys):
		sp().remote_kill(eid, by, info)

## Authority -> everyone: an AI ship fired.
@rpc("any_peer", "call_remote", "unreliable")
func e_shot(sys:int, o:Vector3, v:Vector3, dmg:float) -> void:
	if here(sys):
		sp().spawn_shot(o, v, "e", dmg, 0xff5040)

## Authority -> everyone: an AI ship launched a missile at player `tgt`.
@rpc("any_peer", "call_remote", "reliable")
func e_missile(sys:int, o:Vector3, b:Basis, tgt:int) -> void:
	if here(sys):
		sp().launch_missile(o, b, null, "e", tgt)

## A pilot fired their guns (for the others to see).
@rpc("any_peer", "call_remote", "unreliable")
func p_shot(sys:int, o:Vector3, v:Vector3) -> void:
	if here(sys):
		sp().spawn_shot(o, v, "r", 0.0, 0x6ff0ff)

## A pilot fired a missile at ship `eid` (for the others to see).
@rpc("any_peer", "call_remote", "reliable")
func p_missile(sys:int, o:Vector3, b:Basis, eid:String) -> void:
	if here(sys):
		sp().remote_missile(o, b, eid)

## Anyone -> authority: please spawn this ship near me (jobs, traps, scavengers).
@rpc("any_peer", "call_remote", "reliable")
func req_spawn(sys:int, kind:String, quest:bool, name_s:String, near:Vector3) -> void:
	if here(sys) and space_auth(sys):
		sp().spawn_ship(kind, quest, name_s, near, multiplayer.get_remote_sender_id())

## Old authority -> new authority: take over these ships.
@rpc("any_peer", "call_remote", "reliable")
func adopt(sys:int, list:Array) -> void:
	if here(sys):
		sp().adopt(list)

# ------------------------------------------------------------------ ground messages
## Someone fired a bolt in a city (for the others to see).
@rpc("any_peer", "call_remote", "unreliable")
func g_bolt(se_id:String, o:Vector3, v:Vector3, c:int) -> void:
	var m = main()
	if m != null and m.on_planet() and m.surf.se != null and str(m.surf.se.id) == se_id:
		m.surf.spawn_bolt(o, v, "r", 0.0, c)
