extends Node
## Co-op presentation: packs this player's state for Net, and shows the other players
## (their ship in space and in the sky, and their walking character and skimmer in cities)
## with name tags. Lives under main as main.coop.

var main
var av := {}   # peer id -> {"ship", "ship_sid", "hero", "hero_key", "wpn", "wpn_key", "car", "car_key", "sx": Transform state}

const TAG := Color(0.45, 1.0, 0.65)

# ------------------------------------------------------------------ my state
func pack_state() -> Dictionary:
	var m: String = main.mode
	var d := {"m": m, "sys": int(Game.s.get("sys", 0)), "se": "", "hull": float(Game.s.get("hull", 0.0))}
	var spc = main.space
	if m == "space" and spc.ship != null and is_instance_valid(spc.ship):
		d.ship = Transform3D(spc.bas, spc.pos)
		d.v = spc.speed
		d.thr = clampf(spc.speed / maxf(1.0, Game.stats().spd * 3.0), 0.0, 1.6) + spc.boost_k * 1.4
	elif main.on_planet() and main.surf.se != null:
		var sf = main.surf
		d.se = str(sf.se.id)
		if sf.ship != null and is_instance_valid(sf.ship) and sf.ship.visible:
			d.sship = Transform3D(sf.sbas, sf.sp)
			d.sthr = 0.5 if m in ["surf", "land", "lift"] else 0.0
			d.parked = m in ["pad", "foot", "car"]
		if sf.me != null and is_instance_valid(sf.me) and sf.me.visible and sf.me.is_inside_tree():
			d.hp = sf.me.global_position
			d.hy = sf.me.global_rotation.y
			var pose: Dictionary = sf.me.get_meta("pose", {})
			var arr := PackedFloat32Array()
			for k in Anim.KEYS:
				arr.append(float(pose.get(k, 0.0)))
			d.pose = arr
		if sf.car != null and is_instance_valid(sf.car) and sf.car.visible and sf.car.is_inside_tree():
			d.car = sf.car.global_transform.orthonormalized()
	return d

# ------------------------------------------------------------------ incoming
func on_state(id:int, old:Dictionary, d:Dictionary) -> void:
	# a pilot we could see blew up
	if str(old.get("m", "")) == "space" and str(d.get("m", "")) == "dead" and main.mode == "space" and int(old.get("sys", -1)) == main.space.sys_i and old.has("ship"):
		main.space.boom(old.ship.origin, 40.0)
		main.ui.toast("%s's ship was destroyed!" % Net.pname(id), "b")

# ------------------------------------------------------------------ remote avatars
func slot(id:int) -> Dictionary:
	if not av.has(id):
		av[id] = {"ship": null, "ship_sid": "", "ship_par": null, "hero": null, "hero_key": "", "wpn": null, "wpn_key": "", "car": null, "car_key": "", "sship": null, "sship_sid": ""}
	return av[id]

func free_node(n) -> void:
	if n != null and is_instance_valid(n):
		n.queue_free()

func drop(id:int) -> void:
	if not av.has(id):
		return
	var a: Dictionary = av[id]
	for k in ["ship", "hero", "car", "sship"]:
		free_node(a[k])
	av.erase(id)

func _process(dt:float) -> void:
	for id in av.keys():
		if not Net.peers.has(id) or not Net.active:
			drop(id)
	if not Net.active or main.mode == "title":
		return
	for id in Net.peers:
		update_avatar(id, dt)

func ship_model(sid:String) -> Node3D:
	var sh: Dictionary = D.ship_by_id(sid)
	if sh.is_empty():
		sh = D.SHIPS[0]
	var n = Vox.ship(sh.v, 1.0)
	n.set_meta("sid", sid)
	return n

func update_avatar(id:int, dt:float) -> void:
	var p: Dictionary = Net.peers[id]
	var s: Dictionary = p.st
	var prof: Dictionary = p.prof
	var a := slot(id)
	var k := 1.0 - exp(-dt * 12.0)
	var stale: bool = float(p.age) > 3.0
	# ---- space ship
	var show_space: bool = not stale and main.space.visible and main.mode in ["space", "dead"] and str(s.get("m", "")) == "space" \
		and int(s.get("sys", -1)) == main.space.sys_i and s.has("ship")
	var sid := str(prof.get("ship", "sparrow"))
	if show_space:
		if a.ship == null or not is_instance_valid(a.ship) or a.ship_sid != sid:
			free_node(a.ship)
			a.ship = ship_model(sid)
			a.ship_sid = sid
			main.space.add_child(a.ship)
			a.ship.position = Net.remote_ship_pos(id)
		var t: Transform3D = s.ship
		var want: Vector3 = Net.remote_ship_pos(id)
		if a.ship.position.distance_to(want) > 800.0:
			a.ship.position = want
		else:
			a.ship.position = a.ship.position.lerp(want, k)
		var cur := Quaternion(a.ship.basis.orthonormalized())
		Vox.orient(a.ship, Basis(cur.slerp(t.basis.get_rotation_quaternion(), k)))
		Vox.set_thrust(a.ship, float(s.get("thr", 0.5)))
		a.ship.visible = true
	elif a.ship != null and is_instance_valid(a.ship):
		a.ship.visible = false
	# ---- city: ship in the sky or parked, walking character, skimmer
	var surf = main.surf
	var same_city: bool = not stale and main.on_planet() and surf.se != null and str(s.get("se", "")) == str(surf.se.id) and surf.root != null
	# ship over / on the city
	# (a ship parked where mine is, such as both of us on the same pad, stays hidden)
	var overlap: bool = s.has("sship") and s.get("parked", false) and surf.ship != null and is_instance_valid(surf.ship) and s.sship.origin.distance_to(surf.sp) < 12.0
	if same_city and s.has("sship") and not overlap:
		if a.sship == null or not is_instance_valid(a.sship) or a.sship_sid != sid:
			free_node(a.sship)
			a.sship = ship_model(sid)
			a.sship_sid = sid
			surf.root.add_child(a.sship)
			a.sship.position = s.sship.origin
		var t2: Transform3D = s.sship
		a.sship.position = a.sship.position.lerp(t2.origin, k) if a.sship.position.distance_to(t2.origin) < 300.0 else t2.origin
		var cur2 := Quaternion(a.sship.basis.orthonormalized())
		Vox.orient(a.sship, Basis(cur2.slerp(t2.basis.get_rotation_quaternion(), k)))
		Vox.set_thrust(a.sship, float(s.get("sthr", 0.0)))
		if s.get("parked", false):
			Vox.set_legs(a.sship, 1.0)
		a.sship.visible = true
	elif a.sship != null and is_instance_valid(a.sship):
		a.sship.visible = false
	# skimmer
	var skim := str(prof.get("skim", "drifter"))
	if same_city and s.has("car"):
		if a.car == null or not is_instance_valid(a.car) or a.car_key != skim:
			free_node(a.car)
			a.car = Vox.skim_model(skim)
			a.car_key = skim
			surf.root.add_child(a.car)
			a.car.global_transform = s.car
		var t3: Transform3D = s.car
		if a.car.position.distance_to(t3.origin) > 60.0:
			a.car.global_transform = t3
		else:
			a.car.position = a.car.position.lerp(t3.origin, k)
			a.car.quaternion = a.car.quaternion.slerp(t3.basis.get_rotation_quaternion(), k)
		a.car.visible = true
	elif a.car != null and is_instance_valid(a.car):
		a.car.visible = false
	# walking character
	var look: Dictionary = prof.get("look", {})
	var hkey := JSON.stringify(look)
	if same_city and s.has("hp"):
		if a.hero == null or not is_instance_valid(a.hero) or a.hero_key != hkey:
			free_node(a.hero)
			a.hero = Vox.hero(look)
			a.hero_key = hkey
			a.wpn = null
			a.wpn_key = ""
			surf.root.add_child(a.hero)
			a.hero.position = s.hp
		var eq := str(prof.get("eq", "none"))
		var wkey := "%s_%d" % [eq, int(prof.get("blade_col", 0))]
		if a.wpn_key != wkey:
			free_node(a.wpn)
			a.wpn = null
			a.wpn_key = wkey
			if eq != "none" and eq != "" and D.WEAP.has(eq):
				a.wpn = Vox.weapon_mesh(eq, int(prof.get("blade_col", 0x6ff0ff)))
				Vox.hold(a.wpn, eq)
				Vox.hand(a.hero).add_child(a.wpn)
		var hp: Vector3 = s.hp
		if a.hero.position.distance_to(hp) > 25.0:
			a.hero.position = hp
		else:
			a.hero.position = a.hero.position.lerp(hp, k)
		a.hero.rotation.y = lerp_angle(a.hero.rotation.y, float(s.get("hy", 0.0)), k)
		var arr: PackedFloat32Array = s.get("pose", PackedFloat32Array())
		if arr.size() == Anim.KEYS.size():
			var pose := {}
			for i in Anim.KEYS.size():
				pose[Anim.KEYS[i]] = arr[i]
			Anim.apply(a.hero, pose, dt, 16.0)
		# a friend riding a closed-top skimmer is hidden inside it
		var inside: bool = str(s.get("m", "")) == "car" and Vox.skim_closed(skim)
		a.hero.visible = not inside
	elif a.hero != null and is_instance_valid(a.hero):
		a.hero.visible = false

# ------------------------------------------------------------------ HUD
## Name tags over the other players, and a small roster under the radar.
func draw(c:Control, ui) -> void:
	if not Net.active or main.mode == "title":
		return
	var cam: Camera3D = main.cam
	for id in av:
		var a: Dictionary = av[id]
		var nm: String = Net.pname(id)
		if a.ship != null and is_instance_valid(a.ship) and a.ship.visible:
			var d: float = main.space.pos.distance_to(a.ship.position)
			ui.edge_or_mark(c, a.ship.position + Vector3(0, 6, 0), TAG, "%s · %s" % [nm, D.fd(d * 4.0)])
		for key in ["hero", "car", "sship"]:
			var n = a[key]
			if n == null or not is_instance_valid(n) or not n.visible:
				continue
			if key == "car" and a.hero != null and is_instance_valid(a.hero) and a.hero.visible:
				continue
			if key == "sship" and ((a.hero != null and is_instance_valid(a.hero) and a.hero.visible) or (a.car != null and is_instance_valid(a.car) and a.car.visible)):
				continue
			var wp: Vector3 = n.global_position + Vector3(0, 2.6 if key == "hero" else 5.0, 0)
			if cam.is_position_behind(wp):
				continue
			var dist: float = cam.global_position.distance_to(wp)
			if dist > 600.0:
				continue
			var sp2: Vector2 = cam.unproject_position(wp)
			ui.draw_text(c, sp2, nm, TAG, 15 if dist < 60.0 else 13, true)
	# roster, right-aligned under the radar
	var y := 266.0
	right_text(c, ui, y, "CO-OP%s" % ((" · CODE " + Net.room_code()) if Net.is_host else ""), TAG, 13)
	for id in Net.peers:
		y += 18.0
		right_text(c, ui, y, "%s · %s" % [Net.pname(id), where(id)], Color(0.85, 0.92, 1.0), 12)

func right_text(c:Control, ui, y:float, t:String, col:Color, sz:int) -> void:
	var w: float = ui.font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, ui.px(sz)).x
	ui.draw_text(c, Vector2(c.size.x - 14.0 - w, y), t, col, sz)

func where(id:int) -> String:
	var p: Dictionary = Net.peers[id]
	var s: Dictionary = p.st
	if s.is_empty() or float(p.age) > 5.0:
		return "connecting..."
	var m := str(s.get("m", ""))
	var sys := int(s.get("sys", -1))
	var sys_n: String = Game.gal[sys].name if sys >= 0 and sys < Game.gal.size() else "?"
	if m == "dead":
		return "knocked out"
	if m == "space":
		return "flying here" if main.mode == "space" and sys == main.space.sys_i else "in %s" % sys_n
	var se_id := str(s.get("se", ""))
	if se_id != "" and Game.st.has(se_id):
		return "at %s" % Game.st[se_id].name
	return "in %s" % sys_n
