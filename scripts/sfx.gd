extends Node
## Autoload "Sfx": retro sound effects and three original synth songs, all generated in code.
## Sounds and music are rendered on a background thread at start-up, so the game never waits for them.

const RATE := 22050
const MRATE := 16000

var fx := {}
var songs := {}
var players := []
var pidx := 0
var mp := []
var cur := 0
var cur_song := ""
var want := "space"
var eng: AudioStreamPlayer
var th: Thread
var abort := false
var eng_target_vol := 0.0
var eng_target_pitch := 1.0
var rumble: AudioStreamPlayer
var rumble_target := 0.0

# Each effect is a list of layers: w = wave (sq, saw, tri, sin, noise, hp = high-passed noise),
# f0 -> f1 = frequency sweep (for noise: filter cutoff), t = start, d = length, v = volume, a = attack, vib = vibrato Hz
const FX = {
	"laser": [{"w":"sq","f0":1500,"f1":320,"d":0.13,"v":0.3},{"w":"saw","f0":760,"f1":200,"d":0.1,"v":0.18}],
	"elaser": [{"w":"sq","f0":620,"f1":150,"d":0.16,"v":0.22}],
	"blaster": [{"w":"sq","f0":1900,"f1":240,"d":0.16,"v":0.32},{"w":"hp","f0":3000,"f1":3000,"d":0.06,"v":0.3}],
	"boom": [{"w":"noise","f0":2200,"f1":80,"d":0.9,"v":0.9},{"w":"tri","f0":130,"f1":30,"d":0.5,"v":0.6}],
	"missile": [{"w":"noise","f0":400,"f1":2600,"d":0.7,"v":0.45},{"w":"saw","f0":200,"f1":900,"d":0.6,"v":0.15}],
	"flare": [{"w":"sq","f0":2400,"f1":900,"d":0.12,"v":0.22},{"w":"sq","f0":2100,"f1":900,"t":0.06,"d":0.12,"v":0.22},{"w":"sq","f0":1800,"f1":900,"t":0.12,"d":0.12,"v":0.22},{"w":"hp","f0":5000,"f1":5000,"d":0.3,"v":0.2}],
	"decoy": [{"w":"sq","f0":900,"f1":1800,"d":0.25,"v":0.25},{"w":"sq","f0":1800,"f1":1800,"t":0.12,"d":0.2,"v":0.22}],
	"lock": [{"w":"sq","f0":1760,"f1":1760,"d":0.1,"v":0.22},{"w":"sq","f0":2093,"f1":2093,"t":0.1,"d":0.16,"v":0.22}],
	"tick": [{"w":"sq","f0":980,"f1":980,"d":0.03,"v":0.12}],
	"warn": [{"w":"sq","f0":880,"f1":880,"d":0.09,"v":0.28},{"w":"sq","f0":660,"f1":660,"t":0.13,"d":0.09,"v":0.28}],
	"swing": [{"w":"saw","f0":300,"f1":660,"d":0.22,"v":0.25},{"w":"noise","f0":1500,"f1":4000,"d":0.2,"v":0.25}],
	"clash": [{"w":"sq","f0":2200,"f1":1800,"d":0.25,"v":0.2},{"w":"tri","f0":3300,"f1":3300,"d":0.18,"v":0.2},{"w":"hp","f0":6000,"f1":6000,"d":0.12,"v":0.3}],
	"parry": [{"w":"sq","f0":880,"f1":880,"d":0.3,"v":0.2},{"w":"sq","f0":1320,"f1":1320,"t":0.05,"d":0.3,"v":0.2},{"w":"sq","f0":1760,"f1":1760,"t":0.1,"d":0.3,"v":0.2},{"w":"hp","f0":7000,"f1":7000,"d":0.2,"v":0.3}],
	"hurt": [{"w":"saw","f0":300,"f1":90,"d":0.18,"v":0.3}],
	"shiphurt": [{"w":"noise","f0":900,"f1":300,"d":0.3,"v":0.5},{"w":"saw","f0":140,"f1":60,"d":0.2,"v":0.25}],
	"coin": [{"w":"sq","f0":988,"f1":988,"d":0.08,"v":0.22},{"w":"sq","f0":1319,"f1":1319,"t":0.08,"d":0.22,"v":0.22}],
	"ui": [{"w":"sq","f0":660,"f1":660,"d":0.05,"v":0.12}],
	"open": [{"w":"sq","f0":440,"f1":440,"d":0.06,"v":0.14},{"w":"sq","f0":660,"f1":660,"t":0.05,"d":0.08,"v":0.14}],
	"jump": [{"w":"sq","f0":280,"f1":880,"d":0.2,"v":0.2}],
	"land": [{"w":"noise","f0":500,"f1":300,"d":0.12,"v":0.4}],
	"step": [{"w":"noise","f0":900,"f1":600,"d":0.05,"v":0.22}],
	"dodge": [{"w":"noise","f0":600,"f1":3200,"d":0.25,"v":0.4},{"w":"tri","f0":500,"f1":1300,"d":0.18,"v":0.12}],
	"quest": [{"w":"sq","f0":523,"f1":523,"d":0.25,"v":0.22},{"w":"sq","f0":659,"f1":659,"t":0.09,"d":0.25,"v":0.22},{"w":"sq","f0":784,"f1":784,"t":0.18,"d":0.25,"v":0.22},{"w":"sq","f0":1047,"f1":1047,"t":0.27,"d":0.35,"v":0.22}],
	"good": [{"w":"tri","f0":659,"f1":659,"d":0.2,"v":0.3},{"w":"tri","f0":988,"f1":988,"t":0.07,"d":0.2,"v":0.3},{"w":"tri","f0":1319,"f1":1319,"t":0.14,"d":0.25,"v":0.3}],
	"bad": [{"w":"saw","f0":330,"f1":330,"d":0.25,"v":0.2},{"w":"saw","f0":311,"f1":311,"t":0.11,"d":0.25,"v":0.2},{"w":"saw","f0":247,"f1":247,"t":0.22,"d":0.25,"v":0.2},{"w":"saw","f0":233,"f1":233,"t":0.33,"d":0.35,"v":0.2}],
	"warp": [{"w":"saw","f0":80,"f1":1200,"d":1.6,"v":0.3},{"w":"noise","f0":200,"f1":6000,"d":1.6,"v":0.3}],
	"kill": [{"w":"sq","f0":420,"f1":60,"d":0.35,"v":0.22},{"w":"sin","f0":180,"f1":500,"t":0.05,"d":0.2,"v":0.3,"vib":18}],
	"door": [{"w":"noise","f0":1200,"f1":400,"d":0.3,"v":0.3},{"w":"sq","f0":220,"f1":440,"d":0.12,"v":0.1}],
	"thump": [{"w":"sin","f0":120,"f1":40,"d":0.25,"v":0.7},{"w":"noise","f0":600,"f1":200,"d":0.15,"v":0.3}]}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.2
	AudioServer.add_bus_effect(0,limiter)
	for i in 24:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.volume_db = -80
		add_child(m)
		mp.append(m)
	eng = AudioStreamPlayer.new()
	eng.stream = engine_loop()
	eng.volume_db = -80
	add_child(eng)
	eng.play()
	rumble = AudioStreamPlayer.new()
	rumble.stream = rumble_loop()
	rumble.volume_db = -60
	add_child(rumble)
	rumble.play()
	th = Thread.new()
	th.start(_bg)

var shutting_down := false

func quit_game() -> void:
	if shutting_down: return
	shutting_down = true
	abort = true
	set_process(false)
	# Drain the audio mix before the tree releases the players.
	var fade := create_tween().set_parallel()
	for node in get_children():
		if node is AudioStreamPlayer and node.playing:
			fade.tween_property(node,"volume_db",-80.0,0.055)
	await get_tree().create_timer(0.07).timeout
	for node in get_children():
		if node is AudioStreamPlayer:
			node.stop()
			node.stream = null
	await get_tree().create_timer(0.12).timeout
	get_tree().quit()

func _exit_tree() -> void:
	abort = true
	if th and th.is_started():
		th.wait_to_finish()

## Species "voices": short babble syllables. w = wave, f = base pitch, sp = pitch spread, vib = wobble.
const VOICES = {"human": {"w": "tri", "f": 190, "sp": 60, "vib": 0}, "glorp": {"w": "sin", "f": 120, "sp": 50, "vib": 14},
	"tusk": {"w": "saw", "f": 90, "sp": 30, "vib": 6}, "moth": {"w": "sin", "f": 540, "sp": 160, "vib": 22},
	"droid": {"w": "sq", "f": 320, "sp": 240, "vib": 0}, "bulb": {"w": "tri", "f": 430, "sp": 120, "vib": 8},
	"crystal": {"w": "sin", "f": 760, "sp": 300, "vib": 3}, "saurian": {"w": "saw", "f": 140, "sp": 40, "vib": 30},
	"fungi": {"w": "tri", "f": 260, "sp": 40, "vib": 4}, "avian": {"w": "sq", "f": 700, "sp": 260, "vib": 12},
	"squid": {"w": "sin", "f": 200, "sp": 140, "vib": 9}}

func _bg() -> void:
	var d := {}
	for k in FX:
		if abort:
			return
		d[k] = to_wav(render_fx(FX[k]), RATE, false)
	var vr := RandomNumberGenerator.new()
	vr.seed = 77
	for sp in VOICES:
		var vv: Dictionary = VOICES[sp]
		for i in 5:
			var f0: float = vv.f + vr.randf_range(-vv.sp, vv.sp)
			var f1: float = f0 * vr.randf_range(0.8, 1.25)
			var w: String = vv.w
			var layer = {"w": w, "f0": f0, "f1": f1, "d": vr.randf_range(0.07, 0.14), "v": 0.18, "a": 0.01, "vib": vv.vib}
			d["v_%s_%d" % [sp, i]] = to_wav(render_fx([layer]), RATE, false)
	call_deferred("_got_fx", d)
	for k in ["title", "space", "town", "fight", "lumen", "umbral", "lumen_fight", "umbral_fight", "village", "desert", "station"]:
		if abort:
			return
		var w = to_wav(render_song(k), MRATE, true)
		call_deferred("_got_song", k, w)

func _got_fx(d:Dictionary) -> void:
	fx = d

func _got_song(k:String, w:AudioStreamWAV) -> void:
	songs[k] = w
	print("Music ready: ", k)

func play(k:String, vol:float = 1.0) -> void:
	if shutting_down or not Game.cfg.get("sfx", true) or not fx.has(k):
		return
	var p: AudioStreamPlayer
	for i in players.size():
		var candidate: AudioStreamPlayer = players[pidx]
		pidx = (pidx + 1) % players.size()
		if not candidate.playing:
			p = candidate
			break
	if not p:
		return
	p.stream = fx[k]
	p.volume_db = linear_to_db(maxf(0.001, float(Game.cfg.get("sv", 0.8)) * vol))
	p.pitch_scale = randf_range(0.96, 1.04)
	p.play()

func set_engine(vol:float, pitch:float) -> void:
	eng_target_vol = vol
	eng_target_pitch = pitch

func _process(dt:float) -> void:
	# engine hum
	var v = eng_target_vol * float(Game.cfg.get("sv", 0.8)) if Game.cfg.get("sfx", true) else 0.0
	var cur_lin = db_to_linear(eng.volume_db)
	cur_lin = lerpf(cur_lin, v, minf(1.0, dt * 4.0))
	eng.volume_db = linear_to_db(maxf(0.0001, cur_lin))
	eng.pitch_scale = lerpf(eng.pitch_scale, clampf(eng_target_pitch, 0.3, 3.0), minf(1.0, dt * 3.0))
	var rv = rumble_target * float(Game.cfg.get("sv", 0.8)) * 0.9 if Game.cfg.get("sfx", true) else 0.0
	var rl = lerpf(db_to_linear(rumble.volume_db), rv, minf(1.0, dt * 3.0))
	rumble.volume_db = linear_to_db(maxf(0.0001, rl))
	rumble.pitch_scale = 0.8 + rumble_target * 0.25
	forced_t -= dt
	for q in talk_q:
		q[0] -= dt
	while not talk_q.is_empty() and talk_q[0][0] <= 0.0:
		var q2: Array = talk_q.pop_front()
		play(q2[1], q2[2])
	# music
	var mvol = float(Game.cfg.get("mv", 0.7)) * 0.55 if Game.cfg.get("mus", true) else 0.0
	if want != cur_song and songs.has(want) and not mp[1-cur].playing:
		cur = 1 - cur
		mp[cur].stream = songs[want]
		mp[cur].play()
		mp[cur].volume_db = -40
		cur_song = want
	for i in 2:
		var target = mvol if (i == cur and cur_song != "") else 0.0
		var lin = db_to_linear(mp[i].volume_db)
		lin = move_toward(lin, target, dt * 0.6)
		mp[i].volume_db = linear_to_db(maxf(0.0001, lin))
		if i != cur and lin <= 0.001 and mp[i].playing:
			mp[i].stop()

func music(k:String) -> void:
	if forced_t > 0.0:
		return
	if k.begins_with("honk_") and not songs.has(k):
		songs[k] = load("res://music/%s.res" % k)
	want = k

var forced_t := 0.0
## Play a song for a while no matter what (the cantina jukebox).
func force_music(k:String, secs:float) -> void:
	forced_t = secs
	want = k

var talk_q := []
## Alien babble: a few syllables in this species' voice.
func talk(sp:String, vol:float = 0.7) -> void:
	if not VOICES.has(sp):
		sp = "human"
	var t := 0.0
	for i in randi_range(3, 6):
		talk_q.append([t, "v_%s_%d" % [sp, randi() % 5], vol])
		t += randf_range(0.09, 0.16)

# ------------------------------------------------------------------ synthesis
func render_fx(layers:Array) -> PackedFloat32Array:
	var end := 0.0
	for l in layers:
		end = maxf(end, l.get("t", 0.0) + l.d)
	var n = int(end * RATE) + 64
	var buf := PackedFloat32Array()
	buf.resize(n)
	for l in layers:
		voice(buf, RATE, int(l.get("t", 0.0) * RATE), l.w, float(l.f0), float(l.f1), float(l.d), float(l.v), float(l.get("a", 0.004)), float(l.get("vib", 0.0)))
	return buf

## Add one oscillator voice into buf. Exponential decay envelope, exponential pitch sweep.
## Add one oscillator voice into buf. Exponential decay envelope, exponential pitch sweep.
## Everything is stepped per sample (no pow/exp inside the loop) so it stays fast in GDScript.
func voice(buf:PackedFloat32Array, rate:int, start:int, w:String, f0:float, f1:float, d:float, v:float, a:float = 0.004, vib:float = 0.0, sus:bool = false, lp:float = 0.0, lp1:float = 0.0) -> void:
	var n = int(d * rate)
	if n <= 0:
		return
	var ph := 0.0
	var lpv := 0.0
	var lp2 := 0.0
	var f = maxf(1.0, f0)
	var fmul = pow(maxf(1.0, f1) / f, 1.0 / n)
	var na = maxi(1, int(a * rate))
	var rel = maxi(1, int(minf(0.08, d * 0.3) * rate))
	var env := 0.0
	var dmul = pow(0.001, 1.0 / maxf(1.0, n - na))
	var kn0 = 1.0 - exp(-TAU * f / rate)
	var c0 = lp
	var c1 = lp1 if lp1 > 0.0 else lp
	var k0 = 1.0 - exp(-TAU * c0 / rate) if lp > 0.0 else 1.0
	var k1 = 1.0 - exp(-TAU * c1 / rate) if lp > 0.0 else 1.0
	var kstep = (k1 - k0) / n
	var kk = k0
	var kn = kn0
	var knmul = fmul
	var isnoise = w == "noise" or w == "hp"
	var wi := 0
	match w:
		"sq": wi = 1
		"saw": wi = 2
		"tri": wi = 3
	var vib_ph := 0.0
	var end = mini(n, buf.size() - start)
	for i in end:
		if i < na:
			env = float(i) / na
		elif sus:
			env = 1.0 if i < n - rel else float(n - i) / rel
		elif i == na:
			env = 1.0
		else:
			env *= dmul
		var x := 0.0
		if isnoise:
			var nz = randf() * 2.0 - 1.0
			lpv += minf(1.0, kn) * (nz - lpv)
			kn *= knmul
			x = (nz - lpv) if w == "hp" else lpv * 1.6
		else:
			var ff = f
			if vib > 0.0:
				vib_ph += vib / rate
				ff *= 1.0 + sin(vib_ph * TAU) * 0.02 * minf(1.0, float(i) / (rate * 0.25))
			ph += ff / rate
			if ph >= 1.0:
				ph -= 1.0
			if wi == 1:
				x = 1.0 if ph < 0.5 else -1.0
			elif wi == 2:
				x = ph * 2.0 - 1.0
			elif wi == 3:
				x = 4.0 * absf(ph - 0.5) - 1.0
			else:
				x = sin(ph * TAU)
			if lp > 0.0:
				lp2 += kk * (x - lp2)
				kk += kstep
				x = lp2
		f *= fmul
		buf[start + i] += x * env * v

func to_wav(buf:PackedFloat32Array, rate:int, loop:bool) -> AudioStreamWAV:
	var peak := 0.001
	for x in buf:
		peak = maxf(peak, absf(x))
	var g = minf(0.82, 0.73 / peak) if loop else minf(0.86, 0.76 / peak)
	# Keep music at the exact bar length. Match the endpoints with a short cosine window.
	var edge := mini(int(rate * 0.004), buf.size() >> 1)
	if not loop or rate != RATE or buf.size() == RATE:
		for j in edge:
			var weight := smoothstep(0.0,float(edge),j)
			buf[j] *= weight
			buf[buf.size()-1-j] *= weight
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w

## Deep, soft afterburner roar: low-passed brown noise with a slow throb. Used for boosting.
func rumble_loop() -> AudioStreamWAV:
	var n = RATE * 2
	var buf := PackedFloat32Array()
	buf.resize(n)
	var br := 0.0
	var lp := 0.0
	for i in n:
		br = clampf(br + (randf() * 2.0 - 1.0) * 0.06, -1.0, 1.0) * 0.995
		lp += 0.05 * (br - lp)
		var t = float(i) / RATE
		buf[i] = lp * 1.8 * (0.85 + 0.15 * sin(t * TAU * 3.0))
	# crossfade the loop seam
	var fade := 2000
	for i in fade:
		var k = float(i) / fade
		buf[i] = buf[i] * k + buf[n - fade + i] * (1.0 - k)
	return to_wav(buf.slice(0, n - fade), RATE, true)

func set_boost(k:float) -> void:
	rumble_target = k

func engine_loop() -> AudioStreamWAV:
	var n = RATE
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lpv := 0.0
	for i in n:
		var t = float(i) / RATE
		var phase: float = t * TAU * 55.0
		var x := sin(phase)*0.42 + sin(2*phase)*0.23 + sin(3*phase)*0.09 + sin(5*phase)*0.045
		lpv = x * (0.94 + 0.06 * sin(t*TAU*3))
		buf[i] = lpv
	return to_wav(buf, RATE, true)

# ------------------------------------------------------------------ music
const QUAL = {"m": [0, 3, 7], "M": [0, 4, 7], "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "M7": [0, 4, 7, 11]}
const SONGS = {
	"town": {"bpm": 108, "swing": 0.16, "root": 40, "boing": true, "prog": [0, 0, 10, 10, 5, 5, 7, 7], "qual": ["7", "7", "M", "M", "M", "M", "7", "7"],
		"bass": [[0, -99, 12, -99, -99, 0, 10, -99, 0, -99, 7, -99, 12, -99, 10, 7], [0, -99, 0, 12, -99, 0, -99, 10, -99, 0, 3, 4, 7, -99, 12, -99]],
		"drums": {"full": {"k": "x.....x...x.....", "s": "....x.......x..x", "h": "x.x.x.x.x.x.x.xo"}, "light": {"k": "x.......x.......", "s": "................", "h": "..x...x...x...x."}},
		"sections": [{"n": 4, "drums": 0.5, "bass": 1, "pad": 1}, {"n": 8, "lead": "A", "drums": 1, "bass": 1}, {"n": 8, "lead": "B", "drums": 1, "bass": 1, "arp": 1}, {"n": 8, "drums": 0.5, "arp": 1, "pad": 1, "bass": 1}, {"n": 8, "lead": "A", "oct": 1, "drums": 1, "bass": 1, "arp": 1}],
		"mel": {"A": ["7 . 7 . 4 . 7 . 9 - 7 . 4 . 2 .", "0 - - . . . -1 0~ . . 4 . 7 . . .", "10 . 10 . 9 . 10 . 12 - 10 . 9 . 5 .", "7 - - - . . . . 5 . 7 . 9 . 10 .", "12 . 9 . 12 . 14 - 12 . 9 . 5 . 9 .", "7 - - . 5 . 4 . 5 - - . . . . .", "11 . 11 . 9 . 7 . 5 . 7 . 9 . 11 .", "12~ - - - . . 7 . 4 . 2 . -1 . . ."],
			"B": ["12 . 12 . 12 . 14 . 16 - . 14 . 12 . .", "9 - - . 12 . 9 . 7 . 4 . 7 - - .", "14 . 14 . 14 . 12 . 10 - . 9 . 10 . .", "6 - - . 9 . 10 . 12 - - . . . . .", "13 . 13 . 12 . 13 . 16 - . 13 . 9 . .", "12 - - . 9 . 4 . 9 - - . . . . .", "14 . 14 . 11~ . 14 . 17 - . 14 . 11 . .", "19 - - - . . 16 . 14 . 11 . 7 . . ."]}},
	"space": {"bpm": 84, "swing": 0.0, "root": 45, "boing": false, "prog": [0, 8, 10, 7], "qual": ["m7", "M7", "M", "m7"],
		"bass": [[0, -99, -99, -99, -99, -99, -99, -99, 0, -99, -99, -99, -99, -99, 12, -99]],
		"drums": {"full": {"k": "x.........x.....", "s": "............x...", "h": "..x...x...x...x."}, "light": {"k": "x...............", "s": "................", "h": "................"}},
		"sections": [{"n": 4, "pad": 1, "arp": 1, "bass": 1}, {"n": 8, "lead": "A", "pad": 1, "arp": 1, "drums": 0.5, "bass": 1}, {"n": 8, "lead": "B", "pad": 1, "arp": 1, "drums": 1, "bass": 1}, {"n": 4, "pad": 1, "arp": 1}],
		"mel": {"A": ["12 - - - - - 15 - 14 - - - 10 - - -", "12 - - - - - - - 7 - - - 8 - - -", "10 - - - 14 - 15 - 17 - - - 15 - 14 -", "12 - - - - - - - . . . . . . . .", "19 - - - 17 - 15 - 17 - - - 12 - - -", "15 - - - 12 - - - 8 - - - 12 - - -", "14 - 15 - 17 - - - 22 - - - 19 - - -", "19 - - - - - - - . . . . . . . ."],
			"B": ["24 - - - 22 - 19 - 22 - 24 - 27 - - -", "24 - - - - - - - 20 - 19 - 15 - - -", "22 - 19 - 17 - 14 - 17 - 19 - 22 - - -", "19 - - - - - - - 14 - - - 12 - - -"]}},
	"lumen": {"bpm": 100, "swing": 0.0, "root": 38, "boing": false, "lp": 3600.0, "prog": [0, 7, 9, 5], "qual": ["M", "M", "m", "M"],
		"bass": [[0, -99, 7, -99, 0, -99, 7, -99, 0, -99, 7, -99, 0, 7, 12, 7]],
		"drums": {"full": {"k": "x...x...x...x...", "s": "....x.......x.xx", "h": "x.x.x.x.x.x.x.x."}, "light": {"k": "x.......x.......", "s": "............x...", "h": "................"}},
		"sections": [{"n": 4, "pad": 1, "arp": 1, "bass": 1, "drums": 0.5}, {"n": 8, "lead": "A", "pad": 1, "drums": 1, "bass": 1}, {"n": 4, "lead": "B", "pad": 1, "arp": 1, "drums": 1, "bass": 1}, {"n": 8, "lead": "A", "oct": 1, "pad": 1, "arp": 1, "drums": 1, "bass": 1}, {"n": 4, "pad": 1, "arp": 1}],
		"mel": {"A": ["0 . . 7 - - 12 - - - - - 11 . 12 .", "14 - - - 12 . 11 . 9 - - - . . . .", "9 . . 14 - - 16 - - - 14 . 12 . 11 .", "12 - - - - - - - 11 . 9 . 7 . . .", "0 . . 7 - - 12 - - - 14 . 16 . 19 .", "16 - - - 14 . 13 . 14 - - - 9 . . .", "11 - - - 14 - - - 16 - 14 - 11 - - -", "12 - - - 11 - 9 - 7 - - - - - . ."],
			"B": ["19 - - - 21 - 19 - 16 - - - 14 - 16 -", "16 - - - - - 13 - 14 - 16 - 19 - - -", "21 - - - 19 - 16 - 14 - - - 11 - 14 -", "12 - - - 11 - 9 - 12 - - - 14 - - -"]}},
	"umbral": {"bpm": 72, "swing": 0.0, "root": 40, "boing": false, "lp": 1300.0, "dark": true, "bell": true, "prog": [0, 1, 0, 10], "qual": ["m", "M", "m", "M"],
		"bass": [[0, -99, -99, -99, -99, -99, 0, -99, 1, -99, -99, -99, 0, -99, -99, -99]],
		"drums": {"full": {"k": "x.....x...x.....", "s": "........x.......", "h": "..x.......x....."}, "light": {"k": "x...............", "s": "................", "h": "................"}},
		"sections": [{"n": 4, "pad": 1, "bass": 1, "drums": 0.5}, {"n": 8, "lead": "A", "pad": 1, "bass": 1, "drums": 1}, {"n": 4, "lead": "B", "pad": 1, "arp": 1, "bass": 1, "drums": 1}, {"n": 8, "lead": "A", "pad": 1, "arp": 1, "bass": 1, "drums": 1}, {"n": 4, "pad": 1, "bass": 1}],
		"mel": {"A": ["12 - - - - - 13 - 12 - - - 10 - - -", "13 - - - - - - - 12 - - - 8 - - -", "7 - - - 8 - 10 - 12 - - - 8 - 7 -", "10 - - - - - - - . . . . . . . .", "12 - - - 15 - - - 13 - - - 12 - 10 -", "13 - - - 12 - 8 - 13 - - - - - - -", "12 - - - 8 - 7 - 5 - - - 7 - 8 -", "7 - - - - - - - . . . . 1 - 0 -"],
			"B": ["24 - - - 25 - - - 24 - 20 - 19 - - -", "25 - - - - - 24 - 20 - - - 19 - - -", "20 - - - 19 - 17 - 15 - - - 13 - - -", "12 - - - - - - - 13 - - - 12 - - -"]}},
	"lumen_fight": {"bpm": 148, "swing": 0.0, "root": 38, "boing": false, "lp": 3800.0, "prog": [0, 10, 8, 7], "qual": ["m", "M", "M", "M"],
		"bass": [[0, 0, 12, 0, 0, 0, 12, 0, 0, 0, 12, 0, 0, 12, 7, 12]],
		"drums": {"full": {"k": "x...x...x...x...", "s": "....x.......x.xx", "h": "xxxxxxxxxxxxxxxx"}, "light": {"k": "x.......x.......", "s": "....x.......x...", "h": "x.x.x.x.x.x.x.x."}},
		"sections": [{"n": 2, "bass": 1, "drums": 0.5, "pad": 1}, {"n": 8, "lead": "A", "bass": 1, "drums": 1, "pad": 1}, {"n": 4, "lead": "B", "bass": 1, "drums": 1, "arp": 1}, {"n": 8, "lead": "A", "oct": 1, "bass": 1, "drums": 1, "arp": 1}],
		"mel": {"A": ["12 - - - 14 - 15 - 17 - - - 15 - 14 -", "12 - - - 10 - - - 12 - - - 7 - - -", "8 - - - 10 - 12 - 14 - - - 12 - 10 -", "7 - - - - - - - 11 - - - 14 - - -", "12 - 12 - 14 - 15 - 17 - 19 - 20 - - -", "19 - - - 17 - 15 - 17 - - - 12 - - -", "20 - - - 19 - 17 - 15 - - - 14 - 12 -", "11 - - - 14 - - - 19 - - - - - - -"],
			"B": ["24 - - - - - 22 - 20 - - - 22 - - -", "22 - - - - - 20 - 19 - - - 17 - - -", "20 - - - 19 - 17 - 15 - 14 - 12 - - -", "19 - - - - - - - 23 - - - 26 - - -"]}},
	"umbral_fight": {"bpm": 140, "swing": 0.0, "root": 40, "boing": false, "lp": 1600.0, "dark": true, "prog": [0, 1, 0, 3], "qual": ["m", "M", "m", "M"],
		"bass": [[0, 0, 12, 0, 0, 0, 1, 0, 0, 0, 12, 0, 1, 0, 0, 13]],
		"drums": {"full": {"k": "x..x..x.x..x..x.", "s": "....x.......x...", "h": "x.xxx.xxx.xxx.xx"}, "light": {"k": "x.....x.x.......", "s": "....x.......x...", "h": "................"}},
		"sections": [{"n": 2, "bass": 1, "drums": 0.5}, {"n": 8, "lead": "A", "bass": 1, "drums": 1, "pad": 1}, {"n": 4, "lead": "B", "bass": 1, "drums": 1, "arp": 1}, {"n": 8, "lead": "A", "bass": 1, "drums": 1, "arp": 1, "pad": 1}],
		"mel": {"A": ["12 - 13 - 12 - - - 10 - 8 - 7 - - -", "13 - - - 12 - - - 8 - - - 7 - - -", "12 - 13 - 15 - 13 - 12 - 10 - 8 - 7 -", "6 - - - - - - - 7 - - - - - - -", "19 - 20 - 19 - - - 17 - 15 - 13 - - -", "20 - - - 19 - - - 15 - - - 13 - - -", "19 - 20 - 22 - 20 - 19 - 17 - 15 - 13 -", "12 - - - - - - - 13 - - - 12 - - -"],
			"B": ["24 - - - 25 - - - 24 - - - 22 - 20 -", "25 - - - - - - - 24 - - - - - - -", "19 - 20 - 19 - 17 - 16 - 17 - 19 - 20 -", "19 - - - - - - - . . . . . . . ."]}},
	"village": {"bpm": 92, "swing": 0.18, "root": 43, "boing": true, "lp": 2600.0, "prog": [0, 5, 7, 0], "qual": ["M", "M", "M", "M"],
		"bass": [[0, -99, -99, -99, 7, -99, -99, -99, 0, -99, -99, -99, 7, -99, 5, -99]],
		"drums": {"full": {"k": "x.......x.......", "s": "....x.......x...", "h": "..x...x...x...x."}, "light": {"k": "x...............", "s": "................", "h": "..x.......x....."}},
		"sections": [{"n": 4, "bass": 1, "pad": 1, "drums": 0.5}, {"n": 8, "lead": "A", "bass": 1, "drums": 0.5, "pad": 1}, {"n": 4, "lead": "B", "bass": 1, "drums": 1, "arp": 1}, {"n": 8, "lead": "A", "oct": 1, "bass": 1, "drums": 0.5}],
		"mel": {"A": ["7 . 9 . 12 - - . 9 . 7 . 4 - - .", "5 . 4 . 2 - - . 0 - - - . . . .", "7 . 9 . 12 - 14 . 12 - 9 . 7 - - .", "9 - - . 7 . 4 . 2 - - - . . . .", "7 . 9 . 12 - - . 14 . 16 . 14 - - .", "12 . 9 . 7 - - . 9 - - - . . . .", "4 . 7 . 9 - 7 . 4 . 2 . 0 - - .", "0 - - - - - - - . . . . . . . ."],
			"B": ["16 - 14 - 12 - 14 . 16 - - - 19 - - -", "17 - 16 - 14 - 12 . 14 - - - . . . .", "12 - 14 - 16 - 14 . 12 - 9 - 7 - - -", "7 - - - 12 - - - 7 - - - . . . ."]}},
	"station": {"bpm": 100, "swing": 0.0, "root": 45, "boing": false, "lp": 2200.0, "prog": [0, 5, 3, 10], "qual": ["m7", "m", "M7", "M"],
		"bass": [[0, -99, -99, 0, -99, -99, 0, -99, -99, -99, 0, -99, 7, -99, -99, -99]],
		"drums": {"full": {"k": "x.....x...x.....", "s": "....x.......x...", "h": "x.xxx.xxx.xxx.xx"}, "light": {"k": "x.........x.....", "s": "................", "h": "..x...x...x...x."}},
		"sections": [{"n": 4, "arp": 1, "pad": 1}, {"n": 8, "lead": "A", "arp": 1, "bass": 1, "drums": 0.5}, {"n": 8, "lead": "B", "arp": 1, "bass": 1, "drums": 1, "pad": 1}],
		"mel": {"A": ["12 - - - - - - - 15 - - - 14 - - -", "12 - - - 10 - - - - - - - . . . .", "15 - - - 17 - - - 19 - - - 17 - 15 -", "14 - - - - - - - . . . . . . . .", "12 - - - - - - - 15 - - - 19 - - -", "17 - - - 15 - - - 14 - - - 12 - - -", "10 - - - 12 - - - 14 - - - 15 - - -", "12 - - - - - - - . . . . . . . ."],
			"B": ["24 - - - 22 - - - 19 - - - 17 - - -", "15 - - - - - - - 17 - - - 19 - - -", "22 - - - 19 - - - 15 - - - 14 - - -", "12 - - - - - - - . . . . . . . .", "24 - - - 22 - - - 19 - - - 22 - - -", "24 - - - - - - - 27 - - - - - - -", "26 - - - 24 - - - 22 - - - 19 - - -", "24 - - - - - - - . . . . . . . ."]}},
	"desert": {"bpm": 104, "swing": 0.1, "root": 38, "boing": false, "lp": 3000.0, "prog": [0, 1, 0, 10], "qual": ["M", "M", "M", "m"],
		"bass": [[0, -99, 0, -99, -99, 0, -99, -99, 1, -99, -99, 0, -99, -99, 7, -99]],
		"drums": {"full": {"k": "x..x..x...x..x..", "s": "....x.......x...", "h": "x.x.x.xxx.x.x.xx"}, "light": {"k": "x.....x.........", "s": "................", "h": "..x...x...x...x."}},
		"sections": [{"n": 4, "bass": 1, "drums": 0.5, "pad": 1}, {"n": 8, "lead": "A", "bass": 1, "drums": 1}, {"n": 4, "lead": "B", "bass": 1, "drums": 1, "arp": 1}, {"n": 8, "lead": "A", "oct": 1, "bass": 1, "drums": 1, "pad": 1}],
		"mel": {"A": ["12 - 13 - 16 - - - 13 - 12 - 10 - - -", "12 - - - 13 - 12 - 10 - 8 - 7 - - -", "7 - 8 - 10 - 12 - 13 - 12 - 10 - 8 -", "12 - - - - - - - . . . . . . . .", "19 - 20 - 19 - 16 - 15 - 13 - 12 - - -", "13 - - - 15 - 13 - 12 - - - 10 - - -", "12 - 13 - 12 - 10 - 8 - 7 - 6 - 7 -", "12 - - - - - - - . . . . . . . ."],
			"B": ["24 - - - - - 25 - 24 - 22 - 20 - - -", "19 - - - 20 - 19 - 16 - - - 15 - - -", "13 - 15 - 16 - 19 - 20 - 19 - 16 - 13 -", "12 - - - - - - - . . . . . . . ."]}},
	"title": {"bpm": 84, "swing": 0.0, "root": 36, "boing": false, "lp": 3400.0, "bell": true, "prog": [0, 7, 9, 5], "qual": ["M", "M", "m", "M"],
		"bass": [[0, -99, -99, -99, -99, -99, -99, -99, 7, -99, -99, -99, -99, -99, -99, -99]],
		"drums": {"full": {"k": "x.......x.......", "s": "............x...", "h": "x.x.x.x.x.x.x.x."}, "light": {"k": "x...............", "s": "................", "h": "................"}},
		"sections": [{"n": 4, "pad": 1, "arp": 1}, {"n": 8, "lead": "A", "pad": 1, "bass": 1, "drums": 0.5}, {"n": 4, "lead": "B", "pad": 1, "bass": 1, "drums": 1, "arp": 1}, {"n": 4, "pad": 1, "arp": 1}],
		"mel": {"A": ["12 - - - - - - - 19 - - - - - - -", "17 - 16 - 14 - 16 - 19 - - - - - - -", "16 - - - 14 - 12 - 14 - - - 9 - - -", "12 - - - - - - - . . . . . . . .", "12 - - - - - - - 19 - - - 24 - - -", "21 - 19 - 17 - 19 - 16 - - - - - - -", "17 - 16 - 14 - 12 - 14 - - - 11 - - -", "12 - - - - - - - . . . . . . . ."],
			"B": ["24 - - - 23 - 21 - 19 - - - 16 - - -", "17 - - - 19 - 21 - 19 - - - - - - -", "21 - - - 19 - 17 - 16 - - - 14 - - -", "12 - - - - - - - 24 - - - - - - -"]}},
	"fight": {"bpm": 138, "swing": 0.0, "root": 38, "boing": false, "prog": [0, 0, 8, 10, 0, 0, 5, 7], "qual": ["m", "m", "M", "M", "m", "m", "m", "M"],
		"bass": [[0, -99, 0, 12, 0, -99, 0, 12, 0, -99, 0, 12, 0, -99, 10, 12], [0, 0, 12, 0, 0, 12, 0, 0, 12, 0, 0, 12, 0, -99, 7, 10]],
		"drums": {"full": {"k": "x...x...x...x...", "s": "....x.......x...", "h": "xxxxxxxxxxxxxxxx"}, "light": {"k": "x...x...x...x...", "s": "................", "h": "x.x.x.x.x.x.x.x."}},
		"sections": [{"n": 8, "lead": "A", "drums": 1, "bass": 1, "pad": 1}, {"n": 8, "lead": "B", "drums": 1, "bass": 1, "arp": 1}, {"n": 4, "drums": 0.5, "bass": 1, "arp": 1}],
		"mel": {"A": ["12 . . 12 . . 15 . . 14 . 12 . 10 . .", "12 - - - . . 7 . 10 . 12 . 15 . 14 .", "15 . . 15 . . 17 . . 15 . 12 . 8 . .", "14 - - - . . 10 . 14 . 17 . 19 - - .", "24 . . 22 . . 19 . . 17 . 15 . 14 . .", "15 - - - 14 - 12 - 10 - - - 7 - - -", "8 . 10 . 12 . 15 . 17 - - . 15 . 12 .", "11 - - - 14 . 11 . 7 . 2 . 11~ - - -"],
			"B": ["12 . 12 . . 12 . 15 . . 12 . . 10 . .", "7 . 7 . . 7 . 10 . . 12 . . 14 . .", "15 . 15 . . 15 . 17 . . 15 . . 12 . .", "14 . 14 . . 14 . 11 . . 10 . . 7 . ."]}}}

static func mf(n:float) -> float:
	return 440.0 * pow(2.0, (n - 69.0) / 12.0)

func parse_bar(txt:String) -> Array:
	var tk = txt.strip_edges().split(" ", false)
	var out := []
	out.resize(16)
	for i in mini(16, tk.size()):
		var t: String = tk[i]
		if t == "-" or t == ".":
			continue
		var ln := 1
		while i + ln < tk.size() and tk[i + ln] == "-":
			ln += 1
		out[i] = {"n": int(t.replace("~", "")), "len": ln, "slide": t.ends_with("~")}
	return out

func render_song(k:String) -> PackedFloat32Array:
	if k.begins_with("honk_"):
		return parade(k)
	var so: Dictionary = SONGS[k]
	var spb = 60.0 / so.bpm / 4.0
	var bars := 0
	for sec in so.sections:
		bars += int(sec.n)
	var n = int(bars * 16 * spb * MRATE) + MRATE
	var buf := PackedFloat32Array()
	buf.resize(n)
	var mel := {}
	for m in so.mel:
		var arr := []
		for b in so.mel[m]:
			arr.append(parse_bar(b))
		mel[m] = arr
	var step := 0
	var last_f := 0.0
	for sec in so.sections:
		for bi in int(sec.n):
			if abort:
				return buf
			var root: int = int(so.root) + int(so.prog[bi % so.prog.size()])
			var q: Array = QUAL[so.qual[bi % so.qual.size()]]
			var dr = null
			if float(sec.get("drums", 0)) >= 1.0:
				dr = so.drums.full
			elif float(sec.get("drums", 0)) > 0.0:
				dr = so.drums.light
			for st in 16:
				var t = (step * 16 + st) * spb + (so.swing * spb if st % 2 == 1 else 0.0)
				var j = int(t * MRATE)
				if dr != null:
					if dr.k[st] == "x":
						voice(buf, MRATE, j, "sin", 150, 40, 0.28, 0.9)
					if dr.s[st] == "x":
						voice(buf, MRATE, j, "hp", 1500, 1500, 0.16, 0.45)
						voice(buf, MRATE, j, "tri", 200, 120, 0.1, 0.25)
					if dr.h[st] == "x" or dr.h[st] == "o":
						voice(buf, MRATE, j, "hp", 7000, 7000, 0.2 if dr.h[st] == "o" else 0.045, 0.16)
				if sec.get("bass", 0):
					var bp: Array = so.bass[bi % so.bass.size()]
					var bn: int = bp[st]
					if bn != -99:
						var ln := 1
						while st + ln < 16 and int(bp[st + ln]) == -99:
							ln += 1
						voice(buf, MRATE, j, "sq", mf(root + bn), mf(root + bn), ln * spb * 0.95, 0.22, 0.004, 0.0, true, 1700.0, 220.0)
				if sec.has("lead"):
					var mm: Array = mel[sec.lead]
					var note = mm[bi % mm.size()][st]
					if note != null:
						var f = mf(int(so.root) + 24 + 12 * int(sec.get("oct", 0)) + int(note.n))
						var d: float = note.len * spb
						var llp: float = float(so.get("lp", 3200.0))
						voice(buf, MRATE, j, "saw", last_f if (note.slide and last_f > 0.0) else f, f, d, 0.12, 0.01, 5.5, true, llp)
						voice(buf, MRATE, j, "sq", f * 1.005, f * 1.005, d, 0.07, 0.01, 5.5, true, llp)
						if so.get("dark", false):
							voice(buf, MRATE, j, "saw", f * 0.4995, f * 0.4995, d, 0.07, 0.03, 3.0, true, 700.0)
						last_f = f
				if sec.get("arp", 0):
					var kq = st % (q.size() * 2)
					var an: int = int(q[kq % q.size()]) + 12 * (kq / q.size())
					voice(buf, MRATE, j, "sq", mf(root + 24 + an), mf(root + 24 + an), minf(spb * 0.9, 0.16), 0.06, 0.004, 0.0, false, 2600.0)
				if sec.get("pad", 0) and st == 0:
					for pn in q:
						voice(buf, MRATE, j, "saw", mf(root + 12 + int(pn)), mf(root + 12 + int(pn)), 16 * spb, 0.045, 0.4, 0.0, true, 900.0)
				if so.get("bell", false) and st == 0 and bi % 2 == 0:
					voice(buf, MRATE, j, "sin", mf(root + 36), mf(root + 36), 2.8, 0.11, 0.002)
					voice(buf, MRATE, j, "sin", mf(root + 36) * 2.76, mf(root + 36) * 2.76, 1.2, 0.04, 0.002)
				if so.boing and st == 14 and bi % 8 == 7 and float(sec.get("drums", 0)) >= 1.0:
					voice(buf, MRATE, j, "sin", 180, 620, 0.4, 0.3, 0.004, 16.0)
			step += 1
	# echo
	var dl = int(0.3 * MRATE)
	for i in range(dl, buf.size()):
		buf[i] += buf[i - dl] * 0.25
	return buf

# Three short scores in swung eighths. Lead phrases are relative to the tonic.
# Eight bars of melody, an answering section, then a harmonized reprise.
const PARADE = {
	"honk_ground": { # The Boingburg Stomp
		"bpm":120, "key":41, "swing":0.30, "chords":[0,0,5,5,0,9,2,7],
		"riff":[
			[0,4,7,9,12,-99,7,4],[2,3,4,-99,7,4,0,-99],
			[5,9,12,-99,14,12,9,5],[9,-99,12,14,15,14,12,-99],
			[16,12,7,4,0,-99,4,7],[9,13,16,-99,19,16,13,9],
			[14,-99,9,6,2,6,9,12],[11,9,7,-99,2,4,5,6]],
		"reply":[[16,-99,12,7,9,-99,7,-99],[4,7,9,10,12,-99,4,-99],
			[9,-99,12,-99,17,16,14,12],[9,8,9,-99,5,-99,7,9]]},
	"honk_space": { # Balloons in Orbit
		"bpm":90, "key":38, "swing":0.14, "chords":[0,4,5,7,0,9,5,7],
		"riff":[
			[12,-99,-99,7,9,-99,4,-99],[11,-99,8,11,14,-99,-99,-99],
			[17,-99,16,14,12,-99,9,-99],[11,14,-99,19,-99,17,14,-99],
			[16,-99,12,-99,7,9,12,-99],[13,-99,16,19,21,-99,16,-99],
			[17,-99,-99,12,9,-99,5,9],[7,11,14,-99,19,-99,11,-99]],
		"reply":[[0,7,12,-99,16,-99,19,-99],[20,-99,16,-99,14,11,8,-99],
			[9,-99,5,9,12,-99,-99,17],[14,-99,11,-99,7,-99,2,-99]]},
	"honk_fight": { # Panic at the Kazooport
		"bpm":160, "key":39, "swing":0.20, "chords":[0,0,5,7,0,8,5,7],
		"riff":[
			[0,0,3,7,12,11,12,7],[3,6,7,-99,15,14,12,10],
			[5,8,12,17,12,8,5,6],[7,11,14,-99,19,17,14,11],
			[12,7,3,0,3,7,10,12],[8,12,15,20,19,15,12,8],
			[17,15,12,8,5,8,12,17],[19,-99,14,11,7,5,3,2]],
		"reply":[[12,12,-99,15,19,18,19,-99],[7,3,0,7,12,-99,10,7],
			[8,8,12,-99,17,15,12,8],[11,14,19,23,19,14,11,7]]}
}

func parade(k:String) -> PackedFloat32Array:
	var score: Dictionary = PARADE[k]
	var orbit := k == "honk_space"
	var chase := k == "honk_fight"
	var beat := 60.0 / float(score.bpm)
	var buf := PackedFloat32Array()
	var length := roundi(96 * beat * MRATE)
	buf.resize(length + MRATE * 2)
	for bar in 24:
		if abort: return buf
		var part := floori(bar / 8.0)
		var index := bar % (4 if part == 1 else 8)
		var phrase: Array = score.reply[index] if part == 1 else score.riff[index]
		var chord: int = score.chords[index]
		var root: int = score.key + chord
		var third := 3 if chase and chord in [0,5] else 4
		for step in 8:
			var t: float = (bar*4 + step*0.5 + (score.swing*0.5 if step%2 else 0.0)) * beat
			var j := roundi(t * MRATE)
			if step%2 == 0:
				var bass := mf(root + (7 if step%4 == 2 else 0))
				voice(buf,MRATE,j,"tri",bass*1.16,bass,beat*0.77,0.41,0.009)
				if step%4 == 0:
					voice(buf,MRATE,j,"sin",140,47,0.16,0.48 if not orbit else 0.23)
				elif not orbit:
					voice(buf,MRATE,j,"hp",1400,980,0.11,0.19)
			else:
				for tone in [third,7,10]:
					var hz := mf(root+12+tone)
					voice(buf,MRATE,j,"sq",hz,hz,beat*0.21,0.048,0.004,0.0,false,1650)
				voice(buf,MRATE,j,"hp",6400,5300,0.05,0.085)
			var note: int = phrase[step]
			if note == -99: continue
			var f := mf(score.key+24+note)
			var dur := beat * (0.8 if step<7 and phrase[step+1]==-99 else 0.35)
			var scoop := 0.80 if step == 0 or step == 5 else 1.0
			voice(buf,MRATE,j,"sin" if orbit else "tri",f*scoop,f,dur,0.29,0.007,6.0,true)
			voice(buf,MRATE,j,"sin" if orbit else "saw",f*2.01,f*2.0,dur*0.56,0.085,0.006,4.0,false,2200)
			if part == 2 or chase:
				voice(buf,MRATE,j,"sq",f*0.5,f*0.5,dur,0.076,0.005,0.0,false,1700)
			if orbit or (bar%2==1 and step==6):
				voice(buf,MRATE,j+roundi(beat*MRATE*0.75),"sin",f*1.5,f*1.5,beat*0.55,0.091,0.015)
		if bar%4 == 3:
			voice(buf,MRATE,roundi((bar*4+3.5)*beat*MRATE),"sin",170,740,beat*0.42,0.18,0.008,9.0)
	for i in buf.size()-length:
		buf[i] += buf[length+i]
	buf.resize(length)
	return buf
