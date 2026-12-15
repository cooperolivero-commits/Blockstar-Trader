class_name Anim
## Procedural animation for the jointed voxel people (hero and NPCs).
## A pose is a set of joint targets; apply() eases every joint toward its target,
## so states (walk, run, aim, swing, sit, fall) blend into each other smoothly.
##
## Angle conventions (character faces +Z):
##   hip/shoulder rotation.x < 0 swings the limb forward, > 0 backward
##   knee rotation.x > 0 bends the shin back; elbow rotation.x < 0 bends the forearm up
##   torso rotation.x > 0 leans forward, rotation.y twists
##   wR: wrist flex for a held blade (0 = resting grip, ~1.2 = beam carrying straight on from the forearm)

const KEYS = ["hR", "hL", "kR", "kL", "sR", "sL", "eR", "eL", "zR", "zL", "yR", "tx", "ty", "tz", "nx", "ny", "bob", "lift", "wR"]

static func base() -> Dictionary:
	var d := {}
	for k in KEYS:
		d[k] = 0.0
	return d

## Walk / run / idle cycle. ph = phase (radians), run = 0 walk .. 1 sprint, v = 0 standing .. 1 moving
static func locomotion(p:Dictionary, ph:float, v:float, run:float, t:float, seed_v:float = 0.0) -> void:
	# Contact, compression and toe-off span one half cycle per foot.
	var wave := sin(ph)
	var pass_phase := cos(ph)
	var stride := lerpf(0.55, 0.89, run) * v
	var reach := stride * (wave + 0.075 * sin(3.0 * ph))
	var bend := lerpf(0.83, 1.34, run) * v
	var right := pow(maxf(0.0, pass_phase), 1.6)
	var left := pow(maxf(0.0, -pass_phase), 1.6)
	var load_k := v * (0.5 - 0.5 * cos(2.0 * ph - 0.46))
	p.hR = -reach - 0.38 * bend * right
	p.hL = reach - 0.38 * bend * left
	p.kR = 0.055 + 0.16 * load_k + bend * right
	p.kL = 0.055 + 0.16 * load_k + bend * left
	var arm := sin(ph - 0.23) * stride * 0.88
	p.sR = arm
	p.sL = -arm
	var elbow := 0.12 + lerpf(0.32, 1.08, run) * v
	p.eR = -elbow - maxf(0.0, -arm) * 0.37
	p.eL = -elbow - maxf(0.0, arm) * 0.37
	p.zR = 0.07 + 0.045 * v
	p.zL = p.zR
	var idle := 1.0 - v
	var breath := sin(t * 2.06 + seed_v)
	var shift := sin(t * 0.82 + seed_v)
	p.tx = 0.025 + (0.055 + 0.17 * run) * v + 0.018 * breath * idle
	p.ty = -0.16 * sin(ph - 0.28) * v + 0.04 * shift * idle
	p.tz = 0.044 * pass_phase * v + shift * 0.033 * idle
	p.bob = (0.021 * v - 0.066 * load_k) * (1.0 + run * 0.4)
	p.ny = -p.ty * 0.7 + sin(t * 0.52 + seed_v * 3.0) * 0.32 * idle
	p.nx = -p.tx * 0.64 + sin(t * 0.43 + seed_v) * 0.06 * idle
	p.sR += 0.049 * shift * idle
	p.sL -= 0.049 * shift * idle
	p.lift = breath * 0.013 * idle
	if Vox.Swing.intensity == 0: return
	# Accent the passing foot, then snap the toe out ahead of contact.
	var amount: float = Vox.Swing.intensity
	var beat := TAU * Time.get_ticks_msec() * 0.001 + 0.18 * sin(seed_v)
	var rocking := sin(beat)
	var press := pow(maxf(0, -cos(beat * 2.0)), 1.3) * idle
	var spring := sin(beat * 2.0 - 0.8)
	var kick := sin(ph - 0.4)
	var roll := (rocking * idle + kick * v) * amount
	var crouch := amount * press
	# On the offbeat the free heel comes up while the other leg carries the weight.
	var heel_r := pow(maxf(0, cos(beat - 0.13)), 4) * idle * amount
	var heel_l := pow(maxf(0, -cos(beat - 0.13)), 4) * idle * amount
	p.hR -= 0.34 * heel_r
	p.hL -= 0.34 * heel_l
	p.kR += 0.65 * heel_r
	p.kL += 0.65 * heel_l
	p.hR -= 0.31 * crouch + amount * (0.47 * right + 0.17 * wave) * v
	p.hL -= 0.31 * crouch + amount * (0.47 * left - 0.17 * wave) * v
	p.kR += 0.62 * crouch + amount * 0.46 * right * v
	p.kL += 0.62 * crouch + amount * 0.46 * left * v
	p.bob += amount * (0.086 * cos(2.0 * ph - 0.5) * v - 0.047 * press)
	p.lift += amount * (0.027 * spring * idle + 0.052 * absf(pass_phase) * v)
	p.tx += amount * (0.11 * press - 0.044 * spring * idle)
	p.ty -= roll * 0.18
	p.tz += amount * 0.089 * (pass_phase * v + sin(beat - 0.42) * idle)
	p.nx += amount * 0.115 * (spring * idle + v * sin(2 * ph - 0.7))
	p.ny += 0.14 * roll
	p.sR += 0.53 * roll
	p.sL -= 0.53 * roll
	p.eR -= amount * (0.36 + 0.26 * cos(beat - 0.6) * idle) + 0.19 * roll
	p.eL -= amount * (0.36 - 0.26 * cos(beat - 0.6) * idle) - 0.19 * roll
	p.zR += amount * (0.19 + 0.13 * spring * idle) + 0.13 * roll
	p.zL += amount * (0.19 + 0.13 * spring * idle) - 0.13 * roll

## Airborne: knees tucked, arms out for balance
static func airborne(p:Dictionary, vy:float) -> void:
	var up = clampf(vy / 8.0, -1.0, 1.0)
	var rise := smoothstep(-0.7, 0.75, up)
	var hang := 1.0 - absf(up)
	p.hR = -0.18 - rise * 0.63 - 0.3 * hang
	p.hL = -0.24 + rise * 0.52
	p.kR = 0.24 + 1.02 * rise
	p.kL = 0.29 + 0.52 * hang
	p.sR = -0.7 + 0.87 * rise
	p.sL = -0.18 - 0.94 * rise
	p.zR = 0.35 + 0.64 * hang
	p.zL = p.zR
	p.eR = -0.48 - 0.43 * rise
	p.eL = -0.54
	p.tx = 0.14 * rise
	p.nx = -0.14 * up
	p.ty = 0.15 * rise
	var accent: float = Vox.Swing.intensity
	p.lift = accent * (up * 0.12 - hang * 0.06)
	p.hR -= 0.52 * hang * accent
	p.kR += 0.68 * hang * accent
	p.sL -= 0.74 * accent * rise
	p.sR += 0.57 * accent * rise
	p.tz = 0.21 * accent * up
	p.bob = 0.0

## Landing squash (k = 1 just landed .. 0 recovered)
static func land(p:Dictionary, k:float) -> void:
	var rebound: float = Vox.Swing.intensity * sin(k * PI * 2.0)
	p.lift += 0.071 * rebound
	p.zL += 0.25 * rebound
	p.zR += 0.25 * rebound
	k = smoothstep(0.0, 0.84, k) * (1.0 + 0.26 * Vox.Swing.intensity)
	p.nx -= 0.12 * k
	p.sR += 0.26 * k
	p.sL += 0.26 * k
	p.hR -= 0.5 * k
	p.hL -= 0.5 * k
	p.kR += 1.0 * k
	p.kL += 1.0 * k
	p.tx += 0.25 * k
	p.bob -= 0.16 * k

## Gun held up to the sight line. pitch_up > 0 aims higher.
## Rifle: stock at the shoulder, forearm level, left hand on the barrel. Pistol: arm out, slight elbow bend.
static func aim(p:Dictionary, pitch_up:float, two_hand:bool) -> void:
	if two_hand:
		p.sR = -1.05 - pitch_up
		p.eR = -0.52
		p.zR = -0.18
		p.yR = 0.0
		p.sL = -1.28 - pitch_up
		p.eL = -0.62
		p.zL = -0.72
		p.ty = -0.32
	else:
		p.sR = -PI / 2 - pitch_up
		p.eR = -0.08
		p.zR = -0.08
		p.yR = 0.0
		p.ty = -0.14
		p.sL = 0.1
		p.eL = -0.35
	p.nx = -pitch_up * 0.7
	p.ny = 0.0
	p.tx = 0.06

## Blade swing. k = 0..1 through the swing, side = +1 / -1 alternating, heavy = finisher
static func swing(p:Dictionary, k:float, side:float, heavy:bool) -> void:
	var wind = smoothstep(0.0, 0.3, k)
	p.bob = -0.075 * sin(k * PI)
	p.tz = 0.085 * side * sin(k * TAU)
	var cut = clampf((k - 0.3) / 0.45, 0.0, 1.0)
	cut = cut * cut * (3.0 - 2.0 * cut)
	if heavy:
		# overhead chop
		p.sR = lerpf(-2.9 * wind, -0.6, cut)
		p.eR = lerpf(-0.9 * wind, -0.1, cut)
		p.zR = 0.0
		# cocked back over the shoulder, then the wrist snaps through so the beam leads the chop
		p.wR = lerpf(0.9 * wind, 1.45, cut)
		p.tx = lerpf(-0.15 * wind, 0.35, cut)
		p.hR = -0.4
		p.kR = 0.5
		p.kL = 0.3
	else:
		p.sR = -1.5
		p.eR = lerpf(-1.4 * wind, -0.15, cut)
		p.zR = side * lerpf(1.3 * wind, -1.3, cut)
		p.ty = side * lerpf(0.55 * wind, -0.6, cut)
		# beam in line with the forearm, trailing on the wind-up and whipping through on the cut
		p.wR = lerpf(1.0 * wind, 1.3, cut)
		p.hR = -0.25
		p.kR = 0.35
		p.kL = 0.25
	p.sL = -0.3
	p.eL = -0.7

static func block(p:Dictionary) -> void:
	p.nx = -0.11
	p.tx = 0.12
	p.sR = -1.25
	p.eR = -1.15
	p.zR = -0.55
	p.ty = -0.2
	# beam held up across the front of the body
	p.wR = 0.85
	p.kR = 0.35
	p.kL = 0.35
	p.bob = -0.05

static func parry(p:Dictionary, k:float) -> void:
	# quick upward flick with a twist of the whole body
	p.sR = -2.7
	p.eR = -0.2
	p.zR = -0.3
	p.wR = 1.2
	p.ty = sin(k * PI) * 0.8
	p.bob = -0.07 * sin(k * PI)
	p.tz = 0.06 * sin(k * TAU)
	p.tx = -0.1

static func seated(p:Dictionary) -> void:
	p.tx = 0.09
	p.nx = -0.075
	p.hR = -1.5
	p.hL = -1.5
	p.kR = 1.5
	p.kL = 1.5
	p.sR = -0.9
	p.sL = -0.9
	p.eR = -0.5
	p.eL = -0.5
	p.zR = 0.15
	p.zL = 0.15
	p.bob = 0.0

## Melee wind-up for brawlers
static func windup(p:Dictionary) -> void:
	p.sR = -2.6
	p.eR = -1.0
	p.zR = 0.3
	p.tx = -0.12
	p.ty = 0.3

## Ease the rig toward pose p. rate ~ 10-20; snap = true sets it instantly.
static func apply(g:Node3D, p:Dictionary, dt:float, rate:float = 14.0, snap:bool = false) -> void:
	var parts: Array = g.get_meta("parts")
	var joints: Array = g.get_meta("joints")
	var cur: Dictionary = g.get_meta("pose")
	if cur.is_empty():
		cur = base()
		g.set_meta("pose", cur)
	var a = 1.0 if snap else 1.0 - exp(-dt * rate)
	for k in KEYS:
		cur[k] = lerpf(float(cur[k]), float(p.get(k, 0.0)), a)
	parts[4].rotation.x = cur.hR
	parts[5].rotation.x = cur.hL
	parts[4].rotation.z = 0.04
	parts[5].rotation.z = -0.04
	joints[2].rotation.x = maxf(0.0, cur.kR)
	joints[3].rotation.x = maxf(0.0, cur.kL)
	parts[2].rotation = Vector3(cur.sR, cur.yR, cur.zR)
	parts[3].rotation = Vector3(cur.sL, 0.0, -cur.zL)
	joints[0].rotation.x = minf(0.0, cur.eR)
	joints[1].rotation.x = minf(0.0, cur.eL)
	var torso: Node3D = parts[1]
	torso.rotation = Vector3(cur.tx, cur.ty, cur.tz)
	torso.position.x = -cur.tz * 0.44
	torso.position.y = Vox.TORSO_Y + cur.bob + cur.lift
	# keep the hips over the feet when the body dips
	parts[4].position.y = Vox.HIP_Y + cur.bob * 0.6
	parts[5].position.y = Vox.HIP_Y + cur.bob * 0.6
	parts[0].rotation = Vector3(cur.nx, cur.ny, 0.0)
	# wrist: a held blade pivots about the fist
	for c in joints[0].get_children():
		if c.has_meta("rx0"):
			var r: float = float(c.get_meta("rx0")) + cur.wR
			c.rotation.x = r
			c.position = Vox.FIST - Basis(Vector3.RIGHT, r) * Vox.HILT_MID
