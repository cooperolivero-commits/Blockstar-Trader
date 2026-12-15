extends Node
## Root of the game: owns the camera, lighting, environment, the space and surface worlds and the UI.
## Holds the current mode and routes input.

const SpaceWorld = preload("res://scripts/space.gd")
const SurfaceWorld = preload("res://scripts/surface.gd")
const UIScript = preload("res://scripts/ui.gd")
const CoopScript = preload("res://scripts/coop.gd")

var mode = "title"        # title, space, surf, land, lift, pad, foot, car, dead
var cur_st = null          # settlement dict while on a planet
var cam: Camera3D
var env: Environment
var wenv: WorldEnvironment
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var space
var surf
var ui
var coop
var mouse = Vector2.ZERO  # mouse motion this frame
var fade := 0.0
var fade_cb: Callable
var fade_dir := 0
var autosave_t := 45.0
var game_t := 0.0
var threat_t := 0.0

# gamepad state
var pad = {"on": false, "lx": 0.0, "ly": 0.0, "rx": 0.0, "ry": 0.0, "lt": 0.0, "rt": 0.0}
var pb := {}
var pp := {}
const PADB = {"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y, "lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER,
	"back": JOY_BUTTON_BACK, "start": JOY_BUTTON_START, "up": JOY_BUTTON_DPAD_UP, "down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT,
	"right": JOY_BUTTON_DPAD_RIGHT, "l3": JOY_BUTTON_LEFT_STICK, "r3": JOY_BUTTON_RIGHT_STICK}

func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Sfx.quit_game()

func _ready() -> void:
	get_tree().auto_accept_quit = false
	Game.main = self
	Vox.mats()
	make_retro()
	use_pad = Input.get_connected_joypads().size() > 0
	randomize()
	wenv = WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.012, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.38, 0.45)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	# contact shadows in corners and under feet; a big part of not looking like flat plastic
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	# slightly filmic grade: less candy saturation, a little more contrast
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.9
	env.adjustment_contrast = 1.06
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	wenv.environment = env
	add_child(wenv)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	# voxel models are double-sided: without extra bias their curved sides streak with shadow acne
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 3.2
	sun.shadow_blur = 1.4
	sun.directional_shadow_max_distance = 220.0
	sun.light_energy = 1.1
	sun.rotation_degrees = Vector3(-50, 30, 0)
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 70
	cam.near = 0.1
	cam.far = 400000.0
	add_child(cam)
	cam.make_current()
	space = SpaceWorld.new()
	space.main = self
	add_child(space)
	surf = SurfaceWorld.new()
	surf.main = self
	add_child(surf)
	ui = UIScript.new()
	ui.main = self
	add_child(ui)
	coop = CoopScript.new()
	coop.main = self
	add_child(coop)
	var _ln1 = func(t, k): ui.toast(t, k)
	Game.toast.connect(_ln1)
	var _ln2 = func(): ui.refresh()
	Game.changed.connect(_ln2)
	apply_gfx()
	space.title_scene()
	ui.show_title()
	Sfx.music("title")

## Filter styles: 0 off, 1 light pixels, 2 chunky, 3 CRT, 4 amber terminal, 5 handheld green, 6 16-colour
const RETRO_NAMES = ["Off", "Light", "Chunky", "CRT", "Amber", "Handheld", "16-colour"]
const RETRO_SHADER = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float px = 3.0;
uniform float levels = 20.0;
uniform float scan = 0.10;
uniform int mode = 1;
uniform float lift = 0.06;
const float B[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
const vec3 EGA[16] = vec3[](vec3(0.0), vec3(0.0,0.0,0.67), vec3(0.0,0.67,0.0), vec3(0.0,0.67,0.67), vec3(0.67,0.0,0.0), vec3(0.67,0.0,0.67), vec3(0.67,0.33,0.0), vec3(0.67),
	vec3(0.33), vec3(0.33,0.33,1.0), vec3(0.33,1.0,0.33), vec3(0.33,1.0,1.0), vec3(1.0,0.33,0.33), vec3(1.0,0.33,1.0), vec3(1.0,1.0,0.33), vec3(1.0));
void fragment() {
	vec2 uv0 = SCREEN_UV;
	if (mode == 3) {
		// gentle CRT bulge
		vec2 q = uv0 - 0.5;
		uv0 = 0.5 + q * (1.0 + dot(q, q) * 0.08);
	}
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 cellc = floor(uv0 * res / px);
	vec2 uv = (cellc * px + px * 0.5) * SCREEN_PIXEL_SIZE;
	vec3 c = textureLod(screen_tex, uv, 0.0).rgb;
	// lift the shadows so night scenes stay readable after quantising
	c = pow(max(c, vec3(0.0)), vec3(0.82)) + lift * (1.0 - c);
	ivec2 bp = ivec2(mod(cellc, 4.0));
	float d = (B[bp.x + bp.y * 4] / 16.0 - 0.5);
	if (mode == 4 || mode == 5) {
		float l = dot(c, vec3(0.3, 0.55, 0.15));
		l = floor((l + d / levels) * levels + 0.5) / levels;
		c = mode == 4 ? vec3(1.0, 0.68, 0.22) * l * 1.15 : mix(vec3(0.06, 0.16, 0.08), vec3(0.62, 0.85, 0.36), l);
	} else if (mode == 6) {
		vec3 cc = c + d * 0.18;
		float best = 99.0;
		vec3 pick = vec3(0.0);
		for (int i = 0; i < 16; i++) {
			vec3 e = cc - EGA[i];
			float dd = dot(e, e);
			if (dd < best) { best = dd; pick = EGA[i]; }
		}
		c = pick;
	} else {
		c = floor((c + d / levels) * levels + 0.5) / levels;
	}
	float line = 1.0 - scan * (0.5 + 0.5 * cos(FRAGCOORD.y / px * 6.2831853));
	if (mode == 3) {
		// aperture-grille tint on the pixel columns
		float m = mod(floor(FRAGCOORD.x / max(1.0, px / 3.0)), 3.0);
		c *= vec3(m == 0.0 ? 1.08 : 0.94, m == 1.0 ? 1.08 : 0.94, m == 2.0 ? 1.08 : 0.94);
		if (uv0.x < 0.0 || uv0.x > 1.0 || uv0.y < 0.0 || uv0.y > 1.0) c = vec3(0.0);
	}
	vec2 q2 = SCREEN_UV - 0.5;
	float vig = 1.0 - dot(q2, q2) * (mode == 3 ? 0.9 : 0.45);
	COLOR = vec4(c * line * vig, 1.0);
}
"""
var retro_rect: ColorRect
var retro_mat: ShaderMaterial
var pixel_grid: ColorRect

func make_retro() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 5
	add_child(cl)
	retro_rect = ColorRect.new()
	retro_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	retro_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = RETRO_SHADER
	retro_mat = ShaderMaterial.new()
	retro_mat.shader = sh
	retro_rect.material = retro_mat
	pixel_grid = ColorRect.new()
	pixel_grid.set_anchors_preset(Control.PRESET_FULL_RECT)
	pixel_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grid_mat := ShaderMaterial.new()
	grid_mat.shader = Shader.new()
	grid_mat.shader.code = """
shader_type canvas_item;
uniform sampler2D img : hint_screen_texture, filter_nearest;
uniform float px = 2.0;
void fragment(){
	vec2 step_uv = SCREEN_PIXEL_SIZE * px;
	COLOR = textureLod(img, (floor(SCREEN_UV/step_uv)+0.5)*step_uv,0.0);
}
"""
	pixel_grid.material = grid_mat
	cl.add_child(pixel_grid)
	# Sample the composed UI on a finer grid so one-pixel strokes survive.
	var composite := CanvasLayer.new()
	composite.layer = 15
	add_child(composite)
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	composite.add_child(copy)
	composite.add_child(retro_rect)
	get_viewport().size_changed.connect(update_retro)

func update_retro() -> void:
	if retro_rect == null:
		return
	var lvl = clampi(int(Game.cfg.get("retro", 1)), 0, RETRO_NAMES.size() - 1)
	retro_rect.visible = lvl > 0
	pixel_grid.visible = lvl > 0
	if lvl == 0:
		return
	var h = get_viewport().get_visible_rect().size.y
	# pixel height per style (in "virtual rows" of screen), colour levels, scanline strength
	var rows: float = [0.0, 480.0, 270.0, 360.0, 300.0, 240.0, 320.0][lvl]
	pixel_grid.material.set_shader_parameter("px", maxf(2.0, roundf(h / rows)))
	retro_mat.set_shader_parameter("px", maxf(1.0, floorf(h / 720.0)))
	retro_mat.set_shader_parameter("levels", [0.0, 28.0, 14.0, 24.0, 10.0, 4.0, 16.0][lvl])
	retro_mat.set_shader_parameter("scan", [0.0, 0.08, 0.14, 0.22, 0.2, 0.06, 0.08][lvl])
	retro_mat.set_shader_parameter("mode", lvl)
	retro_mat.set_shader_parameter("lift", 0.07 if lvl != 5 else 0.0)

func apply_gfx() -> void:
	update_retro()
	var lo: bool = Game.cfg.get("gfx", "high") == "low"
	sun.shadow_enabled = not lo
	env.ssao_enabled = not lo
	get_viewport().scaling_3d_scale = 0.75 if lo else 1.0
	env.glow_enabled = not lo

# ------------------------------------------------------------------ flow
func restart_game() -> void:
	if Net.is_host:
		ui.toast("Stop hosting co-op before restarting, or your friends' galaxy won't match yours.", "w")
		return
	# a guest restarts as a fresh pilot in the same co-op galaxy; the solo save is left alone
	var seed_v: int = int(Game.s.get("seed", -1)) if Game.slot != "" else -1
	var slot: String = Game.slot
	var go = func(): start_game(false, seed_v, slot)
	ui.intro_crawl(go)

func cheat_spawn() -> void:
	if mode == "space":
		for i in 3:
			space.spawn_ship("pirate", false)
	elif on_planet():
		surf.cheat_spawn_foes()

func start_game(load_save:bool, seed_v:int = -1, slot:String = "") -> void:
	if Net.joining:
		Net.leave()
	Game.slot = slot
	if load_save and Game.load_game():
		pass
	else:
		Game.new_game(seed_v)
	ui.hide_title()
	# start landed at the docked settlement
	var se: Dictionary = Game.st[Game.s.docked]
	Game.s.sys = int(se.sys)
	space.build_system(int(Game.s.sys))
	enter_settlement(se, "pad")
	ui.toast("Welcome to %s. Press H (or D-pad up) any time for controls." % se.name, "g")

## Joined a co-op game: play in the host's galaxy with a separate co-op save for that galaxy.
func start_coop_guest(seed_v:int) -> void:
	if mode != "title":
		return
	ui.close_all()
	# Only start_game selects a slot. It creates the guest save if missing.
	start_game(true, seed_v, "coop_%d" % seed_v)

func on_planet() -> bool:
	return mode in ["surf", "land", "lift", "pad", "foot", "car"]

func set_mode(m:String) -> void:
	if mode == "space" and m != "space" and space != null:
		space.handoff()
	mode = m
	Sfx.set_boost(0.0)
	ui.on_mode(m)
	if not (m in ["space", "surf", "foot", "car"]):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## Fade to black, run cb at the darkest point, fade back.
func transition(cb:Callable, color:Color = Color(0, 0, 0)) -> void:
	fade_cb = cb
	fade_dir = 1
	ui.fade.color = Color(color.r, color.g, color.b, ui.fade.color.a)

# The orbital view and ground view use separate distance scales. Both cameras
# follow the same ship-relative transform through the atmosphere.
var orbital_view: SubViewport
var orbital_cam: Camera3D
var atmosphere: TextureRect
var flight_frame := Transform3D.IDENTITY
var in_band := false
var inbound := false
var entry_radius := 0.0

func init_orbit_view() -> void:
	orbital_view = SubViewport.new()
	orbital_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(orbital_view)
	orbital_cam = Camera3D.new()
	orbital_cam.cull_mask = 2
	orbital_cam.far = cam.far
	orbital_cam.near = cam.near
	orbital_cam.environment = env.duplicate()
	orbital_cam.environment.background_mode = Environment.BG_COLOR
	orbital_cam.environment.background_color = Color(0.008,0.01,0.02)
	orbital_cam.environment.fog_enabled = false
	orbital_cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	orbital_cam.environment.ambient_light_color = Color(0.3,0.33,0.42)
	orbital_cam.environment.ambient_light_energy = 0.45
	orbital_view.add_child(orbital_cam)
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	atmosphere = TextureRect.new()
	atmosphere.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	atmosphere.set_anchors_preset(Control.PRESET_FULL_RECT)
	atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atmosphere.texture = orbital_view.get_texture()
	layer.add_child(atmosphere)

func stop_orbit_view() -> void:
	if not in_band:
		return
	atmosphere.hide()
	orbital_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	cam.set_cull_mask_value(2,true)
	space.visible = false
	space.dust.visible = true
	in_band = false

func begin_band(arriving:bool) -> void:
	if orbital_view == null:
		init_orbit_view()
	if space.ship.get_meta("sid") != Game.s.ship:
		space.refresh_ship_model()
	for item in space.find_children("*","GeometryInstance3D",true,false):
		item.layers = 2
	cam.set_cull_mask_value(2,false)
	space.visible = true
	space.ship.visible = true
	space.dust.visible = false
	in_band = true
	inbound = arriving
	if arriving:
		entry_radius = space.pos.distance_to(space.planets[int(cur_st.pl)].pos)
		var rot: Basis = (space.bas * surf.sbas.inverse()).orthonormalized()
		flight_frame = Transform3D(rot,space.pos-rot*surf.sp)
		cam.global_transform = flight_frame.affine_inverse()*cam.global_transform
		surf.scam_off = cam.global_position-surf.sp
	else:
		var p: Dictionary = space.planets[int(cur_st.pl)]
		var normal: Vector3 = space.city_axis(cur_st.id)
		var rot := Basis(Quaternion(Vector3.UP,normal))
		var anchor: Vector3 = p.pos + normal*(p.R*1.21+5.0)
		flight_frame = Transform3D(rot,anchor-rot*Vector3(surf.sp.x, surf.sp.y, surf.sp.z))
	atmosphere.show()
	orbital_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func fly_band(arriving:bool = false) -> void:
	var lateral: float = Vector2(surf.sp.x,surf.sp.z-surf.half).length()
	var progress: float = maxf((surf.sp.y-590.0)/470.0,(lateral-2580.0)/620.0)
	if progress <= 0:
		stop_orbit_view()
		return
	if not in_band:
		begin_band(arriving)
	orbital_view.size = Vector2i(get_viewport().get_visible_rect().size)
	orbital_cam.global_transform = flight_frame*cam.global_transform
	orbital_cam.fov = cam.fov
	space.stars.global_position = orbital_cam.global_position
	space.pos = flight_frame*surf.sp
	var pl: Dictionary = space.planets[int(cur_st.pl)]
	var offset: Vector3 = space.pos-pl.pos
	if inbound:
		# Project the flight path onto the planetary shell, including pitch changes.
		# Map the remaining orbit distance continuously into the local approach.
		# Move both cameras by the same amount so the ship stays fixed in frame.
		var radius: float = lerpf(pl.R*1.174,entry_radius,clampf(progress,0.0,1.0))
		var aim := offset.normalized()
		var shift := aim*radius-offset
		space.pos += shift
		orbital_cam.position += shift
	elif offset.length() < pl.R*1.205:
		var correction: Vector3 = offset.normalized()*pl.R*1.205-offset
		space.pos += correction
		orbital_cam.position += correction
	space.bas = (flight_frame.basis*surf.sbas).orthonormalized()
	space.ship.position = space.pos
	Vox.orient(space.ship,space.bas)
	space.ship.get_meta("inner").rotation = surf.ship.get_meta("inner").rotation
	Vox.set_thrust(space.ship,clampf(surf.sspeed/Game.stats().spd,0.0,1.6))
	if inbound:
		var orbital_weight := smoothstep(0.37,1.0,progress)
		atmosphere.modulate.a = orbital_weight
		# Haze softens the terrain at high altitude and clears as it comes into focus.
		env.fog_density = (0.00048 if surf.se.pt in ["ice","jungle"] else 0.00031)+0.00065*orbital_weight
	else:
		atmosphere.modulate.a = smoothstep(0.0,1.0,progress)
	if progress >= 1.0 and not arriving:
		leave_to_space(int(cur_st.pl))

func station_shift() -> Vector3:
	return Vector3(0,8,66)-space.station.pos

var streaming := false
var transit_city := ""
var transit_seconds := 0.0

func update_transit(dt:float) -> void:
	transit_seconds += dt
	game_t += dt
	var town: Dictionary = Game.st[transit_city]
	# Approach the shell at diminishing speed while the terrain is assembled.
	var travel: float = minf(120.0,space.speed)*exp(-transit_seconds*1.9)*dt
	if town.kind == "station":
		var delta: Vector3 = space.pos-space.station.pos
		space.pos -= delta.normalized()*minf(travel,maxf(delta.length()-115,0))
	else:
		var p: Dictionary = space.planets[int(town.pl)]
		var normal: Vector3 = (space.pos-p.pos).normalized()
		var distance: float = space.pos.distance_to(p.pos)
		# Bank into the local approach while the orbit camera is still live.
		var down: Vector3 = -normal
		var up: Vector3 = space.bas.y
		if absf(up.dot(down))>0.96:
			up = down.cross(space.bas.x).normalized()
		var heading: Basis = space.bfwd(down,up)
		space.bas = space.bas.slerp(heading,1.0-exp(-dt*2.7)).orthonormalized()
		Vox.orient(space.ship,space.bas)
		var tangent: Vector3 = space.fwd().slide(normal)
		var forward_speed: float = maxf(space.speed,Game.stats().spd*0.85)
		var room: float = maxf(0.01,distance-p.R*1.184)
		var advance := minf(forward_speed,room*0.61)*dt
		space.pos = p.pos+(normal*distance+tangent*advance).normalized()*(distance-advance)
		space.speed = move_toward(space.speed,Game.stats().spd*1.4,dt*Game.stats().spd)
		Vox.set_thrust(space.ship,clampf(space.speed/Game.stats().spd,0.65,1.6))
	space.ship.position = space.pos
	space.update_camera(dt,false)
	space.update_dust(dt)
	space.update_sky()
	ui.prompt("Approach · "+town.name)
	ui.tick(dt)
	mouse = Vector2.ZERO

func enter_settlement(se:Dictionary, how:String) -> void:
	stop_orbit_view()
	space.position = Vector3.ZERO
	space.dust.visible = true
	streaming = how in ["surf","dock"] and mode == "space"
	transit_city = se.id
	transit_seconds = 0.0
	surf.visible = false
	await surf.build(se)
	streaming = false
	cur_st = se
	Game.s.docked = se.id
	space.visible = false
	surf.visible = true
	if not surf.is_interior():
		set_surface_env(D.col(surf.pt.sky),D.col(surf.pt.g))
		sun.rotation_degrees = Vector3(-55,35,0)
	if how == "surf":
		surf.start_surf()
		set_mode("surf")
		fly_band(true)
	elif se.kind == "station" and space.station != null:
		space.position = station_shift()
		space.ship.visible = false
		space.dust.visible = false
		space.visible = true
		space.stars.global_position = Vector3.ZERO
		if how == "dock":
			cam.global_position += space.position
			surf.start_dock_in()
		else:
			surf.start_on_pad(surf.home_pad())
			set_mode("pad")
	else:
		surf.start_on_pad(surf.home_pad())
		set_mode("pad")
	arrive_checks(se)
	Game.save()

## Deliveries and missions that complete on arrival
func arrive_checks(se:Dictionary) -> void:
	var done := []
	for m in Game.s.missions:
		if m.to == se.id:
			done.append(m)
	for m in done:
		Game.s.missions.erase(m)
		Game.s.credits += int(m.pay)
		Game.s.cargo[m.good] = maxi(0, int(Game.s.cargo.get(m.good, 0)) - int(m.qty))
		ui.toast("Delivery complete: +%s" % D.cr(m.pay), "g")
		Sfx.play("quest")
	var q = Game.s.quest
	if q != null and q.t in ["deliver", "smuggle"] and q.state == "go" and q.to == se.id:
		if q.t == "smuggle" and randf() < 0.25:
			ui.toast("Customs scanned your hold! They took the crate and fined you %s." % D.cr(400), "b")
			Game.s.credits = maxi(0, int(Game.s.credits) - 400)
			Game.s.quest = null
			Game.karma(-4, "caught smuggling")
		else:
			Game.finish_quest(true)

func leave_to_space(pl_i:int) -> void:
	var live: bool = in_band or (cur_st != null and cur_st.kind == "station" and space.station != null and mode == "lift")
	if live:
		if in_band:
			cam.global_transform = orbital_cam.global_transform
			space.speed = surf.sspeed
			space.thr = surf.sthr
			stop_orbit_view()
		else:
			cam.global_position -= space.position
			space.pos = surf.sp-space.position
			space.bas = surf.sbas
			space.speed = 145.0
			space.thr = 0.4
		space.cam_p = cam.global_position
		space.cam_off = space.cam_p-space.pos
		space.cam_q = cam.global_basis.get_rotation_quaternion()
		space.ship.position = space.pos
		Vox.orient(space.ship,space.bas)
		space.descending = false
		space.nav_city = ""
		space.auto = false
		space.cruise = 1.0
		space.boost_k = 0.0
		space.land_pl = -1
		space.near_station = false
		space.shield = Game.stats().shield
		set_space_env()
		Sfx.music("space")
	elif cur_st != null and cur_st.kind == "station":
		space.exit_station(cur_st)
	else:
		space.exit_planet(pl_i)
	space.position = Vector3.ZERO
	space.visible = true
	space.dust.visible = true
	space.ship.visible = true
	space.update_sky()
	cur_st = null
	surf.clear()
	surf.visible = false
	set_mode("space")
	Game.save()

## Board a freighter or walk around your own ship: an interior on foot, space waits outside.
func enter_interior(se2:Dictionary) -> void:
	var go = func():
		cur_st = se2
		space.visible = false
		surf.visible = true
		surf.build(se2)
		surf.start_foot_at(surf.start_p if surf.start_p != null else Vector3(0, 0, 0))
		ui.toast("Aboard the %s." % se2.name, "g")
	transition(go, Color(0, 0, 0))

## Faction sanctuary: the upper halls above a hub (or a capital's temple).
func enter_sanctuary(city:Dictionary, ret:Vector3) -> void:
	var fac: String = city.get("hub", "")
	if fac == "":
		return
	Game.s.sanct_ret = {"city": city.id, "x": ret.x, "z": ret.z}
	if is_instance_valid(surf.car):
		var parked: Vector3 = surf.car_p
		Game.s.sanct_ret["skimmer"] = {"x":parked.x,"z":parked.z,"yaw":surf.car_yaw,"height":surf.car_h}
	var se2 := {"id": "sanct_" + str(city.id), "name": D.FAC[fac].hub if city.kind != "capital" else D.FAC[fac].cap,
		"kind": "sanctuary", "hub": fac, "seed": int(city.seed) + 515, "sys": city.sys, "pl": city.get("pl", 0),
		"pt": "station", "shops": {}, "city": city.id}
	var go = func():
		cur_st = se2
		space.visible = false
		surf.visible = true
		await surf.build(se2)
		surf.start_foot_at(surf.start_p if surf.start_p != null else Vector3(0, 0, 0))
		ui.toast("%s · %s" % [se2.name, "Hall of Trials"], "g")
	transition(go, Color(0, 0, 0))
	Sfx.play("door")

func leave_sanctuary() -> void:
	var info: Dictionary = Game.s.get("sanct_ret", {})
	var city: Dictionary = Game.st.get(str(info.get("city", Game.s.docked)), Game.st.get(Game.s.docked, {}))
	if city.is_empty():
		return
	var go = func():
		await enter_settlement(city, "pad")
		surf.disembark()
		if info.has("skimmer") and city.id == info.city and is_instance_valid(surf.car):
			var saved: Dictionary = info.skimmer
			var px := float(saved.x)
			var pz := float(saved.z)
			surf.car_p = Vector3(px,maxf(surf.ground_at(px,pz),surf.sea_y+0.3),pz)
			surf.car_h = float(saved.height)
			surf.car_yaw = float(saved.yaw)
			surf.car.position = surf.car_p + Vector3.UP*surf.car_h
			surf.car.rotation = Vector3(0,surf.car_yaw,0)
		Game.s.erase("sanct_ret")
		if info.has("x"):
			surf.teleport(Vector3(float(info.x), 0, float(info.z)))
	transition(go, Color(0, 0, 0))
	Sfx.play("door")

func return_to_space() -> void:
	var go = func():
		cur_st = null
		surf.clear()
		surf.visible = false
		space.visible = true
		space.speed = 0.0
		set_mode("space")
		set_space_env()
	transition(go, Color(0, 0, 0))

func die(reason:String) -> void:
	if mode == "dead":
		return
	set_mode("dead")
	Sfx.play("boom")
	ui.show_dead(reason)

func respawn() -> void:
	var lost = int(Game.s.credits * 0.1)
	Game.s.credits -= lost
	Game.s.cargo = {}
	Game.s.hp = 100.0
	Game.s.hull = Game.stats().hull
	var se: Dictionary = Game.st.get(Game.s.docked, Game.st[Game.core_st])
	Game.s.sys = int(se.sys)
	ui.hide_dead()
	var cb = func():
		space.build_system(int(se.sys))
		enter_settlement(se, "pad")
		ui.toast("You wake up in the %s med-bay. The bill was %s, and your cargo is gone." % [se.name, D.cr(lost)], "b")
	transition(cb)

# ------------------------------------------------------------------ loop
func _process(dt:float) -> void:
	dt = minf(dt, 0.05)
	if streaming:
		update_transit(dt)
		return
	poll_pad()
	# fades
	if fade_dir != 0:
		var a: float = ui.fade.color.a + fade_dir * dt * 3.0
		if fade_dir > 0 and a >= 1.0:
			a = 1.0
			fade_dir = -1
			if fade_cb.is_valid():
				fade_cb.call()
		elif fade_dir < 0 and a <= 0.0:
			a = 0.0
			fade_dir = 0
		ui.fade.color.a = a
	block_t = maxf(0.0, block_t - dt)
	if Game.cheat("money") and int(Game.s.get("credits", 0)) < 1000000:
		Game.s.credits = 1000000
	var paused: bool = ui.paused()
	if not paused and mode == "foot" and block_t <= 0.0:
		wheel_hold("power", key(KEY_Q) or held("rb"), dt)
		wheel_hold("weapon", key(KEY_TAB) or held("y"), dt)
		if ui.wheel_kind != "":
			ui.wheel_update(mouse)
			mouse = Vector2.ZERO
	elif ui.wheel_kind != "":
		ui.wheel_close()
	if not paused and mode != "title":
		game_t += dt
		Game.s.time = float(Game.s.get("time", 0.0)) + dt
		if mode == "space":
			space.update(dt)
		elif on_planet():
			surf.update(dt)
		elif mode == "dead":
			if mode == "dead" and space.visible:
				space.update_dead(dt)
		autosave_t -= dt
		if autosave_t <= 0.0:
			autosave_t = 45.0
			Game.save()
		music_pick(dt)
		if not streaming and not ui.capturing() and block_t <= 0.0:
			gameplay_pad()
	elif mode == "title":
		space.title_update(dt)
	ui.tick(dt)
	mouse = Vector2.ZERO

func music_pick(dt:float) -> void:
	var threat := false
	if mode == "space":
		threat = space.threat()
	elif mode in ["foot", "car"]:
		threat = surf.threat()
	threat_t = 6.0 if threat else threat_t - dt
	var ground: bool = mode in ["foot", "car", "pad"]
	var base = "town" if ground else "space"
	if ground and cur_st != null:
		if cur_st.kind == "village" and Sfx.songs.has("village"):
			base = "village"
		elif cur_st.pt == "desert" and Sfx.songs.has("desert"):
			base = "desert"
	if cur_st != null and cur_st.kind in ["station", "freighter", "deck"] and Sfx.songs.has("station"):
		base = "station"
	var fac = zone_faction()
	if fac != "" and Sfx.songs.has(fac):
		base = fac
	var fight := "fight"
	if fac != "" and Sfx.songs.has(fac + "_fight"):
		fight = fac + "_fight"
	if Game.in_honk():
		base = "honk_ground" if ground or mode == "surf" else "honk_space"
		fight = "honk_fight"
	Sfx.music(fight if threat_t > 0.0 else base)

## "lumen" / "umbral" when the player is in that faction's territory, else "".
func zone_faction() -> String:
	if mode == "title" or not Game.s.has("sys"):
		return ""
	if mode in ["foot", "car", "pad", "surf", "land", "lift"] and cur_st != null:
		var h: String = str(cur_st.get("hub", ""))
		if h != "":
			return h
	var sy: Dictionary = Game.gal[int(Game.s.sys)]
	if str(sy.get("fac", "")) != "":
		return str(sy.fac)
	var found := ""
	for p in sy.get("planets", []):
		for sid in p.get("st", []):
			var se_: Dictionary = Game.st.get(sid, {})
			var h2: String = str(se_.get("hub", ""))
			if h2 != "" and (found == "" or se_.get("cap", false)):
				found = h2
	return found

# ------------------------------------------------------------------ input
## Which controls to show: flips to whatever device was touched last.
var use_pad := false

func _input(e:InputEvent) -> void:
	if streaming:
		get_viewport().set_input_as_handled()
		return
	if e is InputEventJoypadButton and e.pressed:
		use_pad = true
	elif e is InputEventJoypadMotion and absf(e.axis_value) > 0.5:
		use_pad = true
	elif (e is InputEventKey and e.pressed) or (e is InputEventMouseButton and e.pressed):
		use_pad = false

func _unhandled_input(e:InputEvent) -> void:
	if streaming: return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse += e.relative
		return
	if e.is_action_pressed("ui_cancel") and not (e is InputEventJoypadButton):
		ui.back()
		get_viewport().set_input_as_handled()
		return
	if ui.capturing() or mode == "title":
		return
	if e is InputEventMouseButton and e.pressed:
		if mode in ["space", "surf", "foot", "car"] and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if e.button_index == MOUSE_BUTTON_LEFT:
			action("fire")
		elif e.button_index == MOUSE_BUTTON_RIGHT:
			action("block")
	if e is InputEventKey and e.pressed and not e.echo:
		var k: int = e.keycode
		match k:
			KEY_H, KEY_F1: ui.toggle_help()
			KEY_M: ui.toggle_maps()
			KEY_N: ui.open_maps("system")
			KEY_E: action("use")
			KEY_SPACE: action("space")
			KEY_F: action("auto")
			KEY_R: action("missile")
			KEY_Q:
				if mode != "foot":
					action("q")
			KEY_T: action("target")
			KEY_C: action("dodge")
			KEY_TAB:
				if mode != "foot":
					action("swap")
			KEY_1: action("w1")
			KEY_2: action("w2")
			KEY_3: action("w3")
			KEY_0: action("w0")
			KEY_ENTER: action("skip")

## One place for every gameplay action, whatever the input device.
var block_t := 0.0
var hold_t = {"power": -1.0, "weapon": -1.0}

## Tap = quick action (cast power / next weapon); hold = open the wheel, release to pick.
func wheel_hold(kind:String, down:bool, dt:float) -> void:
	var t: float = hold_t[kind]
	if down:
		if t < 0.0:
			t = 0.0
		t += dt / maxf(0.05, Engine.time_scale)
		if t > 0.22 and ui.wheel_kind == "":
			ui.wheel_open(kind)
			if ui.wheel_kind == "":
				t = -99.0
		hold_t[kind] = t
	elif t >= 0.0 or t < -50.0:
		if ui.wheel_kind == kind:
			var pick = ui.wheel_close()
			if pick != "":
				surf.wheel_pick(kind, pick)
		elif t >= 0.0 and t <= 0.22:
			surf.action("q" if kind == "power" else "swap")
		hold_t[kind] = -1.0

func action(a:String) -> void:
	if block_t > 0.0:
		return
	match mode:
		"space": space.action(a)
		"surf", "land", "lift", "pad", "foot", "car": surf.action(a)

func debug_dump() -> void:
	var sh = space.ship
	print("DEBUG mode=", mode, " space.visible=", space.visible, " pos=", space.pos, " cam=", cam.global_position, " fov=", cam.fov)
	if sh:
		print("DEBUG ship valid=", is_instance_valid(sh), " vis=", sh.visible, " in_tree=", sh.is_inside_tree(), " gpos=", sh.global_position, " scale=", sh.scale, " visible_in_tree=", sh.is_visible_in_tree())
	print("DEBUG cam_basis_z=", cam.global_transform.basis.z, " ship_fwd=", space.bas.z)
	print("DEBUG sfx=", Sfx.fx.size(), " songs=", Sfx.songs.keys(), " playing=", Sfx.cur_song)

func key(k:int) -> bool:
	return Input.is_key_pressed(k)

func dz(v:float, d:float = 0.18) -> float:
	return 0.0 if absf(v) < d else signf(v) * (absf(v) - d) / (1.0 - d)

func poll_pad() -> void:
	pp.clear()
	var ids = Input.get_connected_joypads()
	if ids.is_empty():
		pad.on = false
		return
	var j: int = ids[0]
	pad.on = true
	pad.lx = dz(Input.get_joy_axis(j, JOY_AXIS_LEFT_X))
	pad.ly = dz(Input.get_joy_axis(j, JOY_AXIS_LEFT_Y))
	pad.rx = dz(Input.get_joy_axis(j, JOY_AXIS_RIGHT_X))
	pad.ry = dz(Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y))
	var lt = Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
	var rt = Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT)
	if lt > 0.5 and pad.lt <= 0.5: pp["lt"] = true
	if rt > 0.5 and pad.rt <= 0.5: pp["rt"] = true
	pad.lt = lt
	pad.rt = rt
	for k in PADB:
		var d = Input.is_joy_button_pressed(j, PADB[k])
		if d and not pb.get(k, false):
			pp[k] = true
		pb[k] = d

func pressed(k:String) -> bool:
	return pp.get(k, false)

func held(k:String) -> bool:
	return pb.get(k, false)

## Controller buttons for gameplay (menus use Godot's own focus navigation).
func gameplay_pad() -> void:
	if not pad.on:
		return
	if pressed("start"):
		ui.open_pause()
		return
	if pressed("back"):
		ui.toggle_maps()
		return
	if pressed("up"):
		ui.toggle_help()
		return
	match mode:
		"space":
			if pressed("x"): space.action("auto")
			if pressed("y"): space.action("use")
			if pressed("lb"): space.action("missile")
			if pressed("rb") or pressed("down"): space.action("q")
			if pressed("left") or pressed("right"): space.action("target")
		"surf":
			if pressed("y") or pressed("a"): surf.action("use")
			if pressed("x"): surf.action("auto")
		"pad":
			if pressed("a"): surf.action("use")
			if pressed("y"): surf.action("space")
			if pressed("x"): surf.action("target")
		"foot":
			if pressed("a"): surf.action("space")
			if pressed("x"): surf.action("use")
			pass
			if pressed("rt"): surf.action("fire")
			if pressed("lt"): surf.action("block")
			if pressed("b"): surf.action("dodge")
			if pressed("left"): surf.action("wprev")
			if pressed("right"): surf.action("swap")
			if pressed("down"): surf.action("w0")
		"car":
			if pressed("x") or pressed("y"): surf.action("use")
		"land", "lift":
			if pressed("a"): surf.action("skip")

# ------------------------------------------------------------------ environment helpers
func set_space_env() -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.008, 0.01, 0.02)
	env.fog_enabled = false
	sun.light_energy = 1.25
	sun.light_color = Color(1, 0.96, 0.89)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.33, 0.42)
	env.ambient_light_energy = 0.45
	sun.directional_shadow_max_distance = 300.0

func set_surface_env(sky_c:Color, ground_c:Color) -> void:
	env.background_mode = Environment.BG_SKY
	sky_mat.sky_top_color = sky_c.darkened(0.25)
	sky_mat.sky_horizon_color = sky_c.lightened(0.15)
	sky_mat.ground_bottom_color = ground_c.darkened(0.4)
	sky_mat.ground_horizon_color = sky_c.lightened(0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.fog_enabled = true
	env.fog_light_color = sky_c.lightened(0.1)
	env.fog_density = 0.00022
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.0
	sun.directional_shadow_max_distance = 160.0
