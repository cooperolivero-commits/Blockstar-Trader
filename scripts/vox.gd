class_name Vox
extends RefCounted
const Swing = preload("res://scripts/swing.gd")
## Voxel mesher + every procedural model in the game (people, outfits, ships, props, weapons, skimmer).

const EM := 16777216
const CS := 0.045
const VS := 0.5
const W := 0xffffff

static var ML: StandardMaterial3D = null
static var ME: ShaderMaterial = null
static var MT := {}          # tinted materials by colour
static var cache := {}

const FNRM = [Vector3(1,0,0), Vector3(-1,0,0), Vector3(0,1,0), Vector3(0,-1,0), Vector3(0,0,1), Vector3(0,0,-1)]
const FC = [
	[Vector3(1,0,0), Vector3(1,1,0), Vector3(1,1,1), Vector3(1,0,1)],
	[Vector3(0,0,1), Vector3(0,1,1), Vector3(0,1,0), Vector3(0,0,0)],
	[Vector3(0,1,0), Vector3(0,1,1), Vector3(1,1,1), Vector3(1,1,0)],
	[Vector3(0,0,0), Vector3(1,0,0), Vector3(1,0,1), Vector3(0,0,1)],
	[Vector3(0,0,1), Vector3(1,0,1), Vector3(1,1,1), Vector3(0,1,1)],
	[Vector3(1,0,0), Vector3(0,0,0), Vector3(0,1,0), Vector3(1,1,0)]]
const FD = [Vector3i(1,0,0), Vector3i(-1,0,0), Vector3i(0,1,0), Vector3i(0,-1,0), Vector3i(0,0,1), Vector3i(0,0,-1)]
const FSH = [0.86, 0.8, 1.0, 0.62, 0.93, 0.74]

class Acc:
	var record_solids := false
	var solids: Array[AABB] = []
	var v = PackedVector3Array()
	var n = PackedVector3Array()
	var c = PackedColorArray()
	## optional placement transform: boxes are built in local space then moved/rotated by this
	var xf = Transform3D.IDENTITY
	var use_xf := false
	## surface pattern for the city shader, stored in vertex alpha: -1 = default (brick),
	## 0 plain, 1 brick, 2 metal panels, 3 stone blocks
	var pat := -1

# ------------------------------------------------------------------ materials
static func mats() -> void:
	if ML != null:
		return
	ML = StandardMaterial3D.new()
	ML.vertex_color_use_as_albedo = true
	ML.vertex_color_is_srgb = true
	ML.roughness = 0.85
	ML.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nuniform float boost = 2.4;\nvoid fragment() {\n\tALBEDO = pow(COLOR.rgb, vec3(2.2)) * boost;\n}\n"
	ME = ShaderMaterial.new()
	ME.shader = sh

static func tint(c:int) -> StandardMaterial3D:
	mats()
	if MT.has(c):
		return MT[c]
	var m: StandardMaterial3D = ML.duplicate()
	m.albedo_color = D.col(c)
	MT[c] = m
	return m

static func glow(c:int, energy:float = 2.5) -> StandardMaterial3D:
	var key = "g%d_%f" % [c, energy]
	if MT.has(key):
		return MT[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = D.col(c) * energy
	m.albedo_color.a = 1.0
	MT[key] = m
	return m

static func glow_alpha(c:int, a:float, energy:float = 1.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var cc = D.col(c) * energy
	cc.a = a
	m.albedo_color = cc
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	return m

# ------------------------------------------------------------------ mesh building
static func quad(a:Acc, f:int, o:Vector3, s:Vector3, c:Color) -> void:
	var cs: Array = FC[f]
	var p0: Vector3 = o + cs[0] * s
	var p1: Vector3 = o + cs[1] * s
	var p2: Vector3 = o + cs[2] * s
	var p3: Vector3 = o + cs[3] * s
	var nn: Vector3 = FNRM[f]
	if a.use_xf:
		p0 = a.xf * p0
		p1 = a.xf * p1
		p2 = a.xf * p2
		p3 = a.xf * p3
		nn = a.xf.basis * nn
	a.v.append(p0); a.v.append(p1); a.v.append(p2); a.v.append(p3)
	if a.pat >= 0:
		c.a = (a.pat + 0.5) / 8.0
	for i in 4:
		a.n.append(nn)
		a.c.append(c)

static func box(a:Acc, o:Vector3, s:Vector3, ci:int, bottom:bool = false) -> void:
	if a.record_solids and s.x > 0.12 and s.z > 0.12 and o.y + s.y > 0.5:
		a.solids.append(AABB(o, s))
	var base = D.col(ci)
	for f in 6:
		# the underside is only skipped for boxes resting on the ground; anything raised
		# (ceilings, roofs, awnings, lintels, overhangs) must be solid from below
		if f == 3 and not bottom and o.y <= 0.05:
			continue
		var k: float = FSH[f]
		quad(a, f, o, s, Color(base.r * k, base.g * k, base.b * k))

static func to_mesh(a:Acc) -> ArrayMesh:
	if a.v.size() == 0:
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	# Each face keeps its original normals, tint, material flag and winding.
	# Reuse its diagonal vertices, never weld different voxels or edges.
	var quads: int = a.v.size() >> 2
	var indices := PackedInt32Array()
	indices.resize(quads*6)
	for face in quads:
		var n := face*6
		var first := face*4
		indices[n]=first
		indices[n+1]=first+1
		indices[n+2]=first+2
		indices[n+3]=first
		indices[n+4]=first+2
		indices[n+5]=first+3
	arr[Mesh.ARRAY_INDEX]=indices
	arr[Mesh.ARRAY_VERTEX] = a.v
	arr[Mesh.ARRAY_NORMAL] = a.n
	arr[Mesh.ARRAY_COLOR] = a.c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

static func mesh_grid(A:PackedInt32Array, nx:int, ny:int, nz:int, s:float, o:Vector3, jit:float = 0.05) -> Array:
	var L := Acc.new()
	var E := Acc.new()
	var sz := Vector3(s, s, s)
	for z in nz:
		for y in ny:
			for x in nx:
				var c: int = A[x + nx * (y + ny * z)]
				if c == 0:
					continue
				var em = (c & EM) != 0
				var cc = D.col(c & 0xffffff)
				var j = 1.0 + (D.ih(77, x, y, z) - 0.5) * 2.0 * jit
				var p = o + Vector3(x * s, y * s, z * s)
				for f in 6:
					var d: Vector3i = FD[f]
					var X = x + d.x
					var Y = y + d.y
					var Z = z + d.z
					if X >= 0 and X < nx and Y >= 0 and Y < ny and Z >= 0 and Z < nz and A[X + nx * (Y + ny * Z)] != 0:
						continue
					if em:
						quad(E, f, p, sz, cc)
					else:
						var k: float = FSH[f] * j
						quad(L, f, p, sz, Color(cc.r * k, cc.g * k, cc.b * k))
	return [to_mesh(L), to_mesh(E)]

## Fill an nx*ny*nz grid with fn(x,y,z) -> int colour (0 = empty). top=true hangs the part below its origin.
static func part(nx:int, ny:int, nz:int, fn:Callable, top:bool = false, s:float = CS) -> Array:
	var A := PackedInt32Array()
	A.resize(nx * ny * nz)
	for z in nz:
		for y in ny:
			for x in nx:
				var c = fn.call(x, y, z)
				A[x + nx * (y + ny * z)] = int(c) if c else 0
	return mesh_grid(A, nx, ny, nz, s, Vector3(-nx * s / 2.0, -ny * s if top else 0.0, -nz * s / 2.0), 0.025)

## A two-segment limb from one voxel function: "up" (shoulder/hip to joint) and "lo" (joint to hand/foot).
## Both keep the same vertical origin as part(top=true); "j" is how far below the pivot the joint sits.
static func limb(nx:int, ny:int, nz:int, fn:Callable, split:int) -> Dictionary:
	var up_fn = func(x, y, z): return fn.call(x, y, z) if y >= split else 0
	var lo_fn = func(x, y, z): return fn.call(x, y, z) if y < split else 0
	return {"up": part(nx, ny, nz, up_fn, true), "lo": part(nx, ny, nz, lo_fn, true), "j": (ny - split) * CS, "limb": true}

## Sparse voxel map -> mesh (used by ships and props)
static func map_mesh(m:Dictionary, s:float, off:Vector3, jit:float = 0.05) -> Array:
	if m.is_empty():
		return [null, null]
	var mn := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var mx = Vector3i(-(1 << 30), -(1 << 30), -(1 << 30))
	for k in m:
		var v: Vector3i = k
		mn = Vector3i(mini(mn.x, v.x), mini(mn.y, v.y), mini(mn.z, v.z))
		mx = Vector3i(maxi(mx.x, v.x), maxi(mx.y, v.y), maxi(mx.z, v.z))
	var nx = mx.x - mn.x + 1
	var ny = mx.y - mn.y + 1
	var nz = mx.z - mn.z + 1
	var A := PackedInt32Array()
	A.resize(nx * ny * nz)
	for k in m:
		var v: Vector3i = k
		A[(v.x - mn.x) + nx * ((v.y - mn.y) + ny * (v.z - mn.z))] = m[k]
	return mesh_grid(A, nx, ny, nz, s, Vector3((mn.x + off.x) * s, (mn.y + off.y) * s, (mn.z + off.z) * s), jit)

static func mi(meshes:Array, parent:Node3D = null, shadow:bool = true) -> Node3D:
	mats()
	var root := Node3D.new()
	if meshes[0] != null:
		var a := MeshInstance3D.new()
		a.mesh = meshes[0]
		a.material_override = ML
		a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(a)
	if meshes[1] != null:
		var b := MeshInstance3D.new()
		b.mesh = meshes[1]
		b.material_override = ME
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(b)
	if parent:
		parent.add_child(root)
	return root

# ------------------------------------------------------------------ shape helpers
static func ell(x:float, y:float, z:float, cx:float, cy:float, cz:float, rx:float, ry:float, rz:float) -> bool:
	return pow((x - cx) / rx, 2) + pow((y - cy) / ry, 2) + pow((z - cz) / rz, 2) <= 1.0

static func face(dx:float, y:int, e:int, ex:float, ey:int, my:int, brow:int = 0x2a1d14, lid:int = 0x3a2418) -> int:
	var ax = absf(dx)
	var d = absf(ax - ex)
	if ey > -50:
		if e == 2:
			if y == ey and d <= 1.1: return lid
		elif e == 1:
			if y == ey + 1 and d <= 0.6: return 0x101010
			if y == ey and d > 0.6 and d <= 1.6: return 0x101010
		elif e == 3:
			if (y == ey or y == ey + 1) and d <= 0.6: return 0x101010
			if (y == ey or y == ey + 1) and d <= 1.6: return 0xf8f8f8
		else:
			if y == ey and d <= 0.6: return 0x101010
			if y == ey and d <= 1.6: return 0xf4f4f4
		if brow != 0:
			if e == 4:
				if y == ey + 2 and ax > ex - 0.1 and ax <= ex + 1.6: return brow
				if y == ey + 1 and ax >= ex - 1.6 and ax <= ex - 0.1: return brow
			elif e == 3:
				if y == ey + 3 and d <= 1.1: return brow
			elif y == ey + 2 and d <= 1.1:
				return brow
	if my > -50:
		var M = 0x9a4a40
		if e == 1:
			if y == my and ax <= 1.6: return M
			if y == my + 1 and ax > 1.6 and ax <= 2.6: return M
		elif e == 3:
			if (y == my or y == my - 1) and ax <= 1.1: return 0x401010
		elif e == 4:
			if y == my and ax <= 1.6: return M
			if y == my - 1 and ax > 1.6 and ax <= 2.6: return M
		elif y == my and ax <= 1.1:
			return M
	return 0

static func human_head(x:int, y:int, z:int, hx:float, hz:float, hair:int, skin:int, e:int = 0) -> int:
	var dx = x - hx
	var dz = z - hz
	if not ell(x, y, z, hx, 6, hz, 5.3, 6.3, 5.3):
		if dz >= 5 and dz <= 5.9 and absf(dx) <= 0.5 and (y == 4 or y == 5): return skin
		if absf(dx) >= 5 and absf(dx) <= 5.9 and y >= 5 and y <= 6 and absf(dz) <= 0.5: return skin
		return 0
	if y >= 9 or (dz <= -1 and y >= 3) or (absf(dx) >= 3.8 and y >= 6 and dz < 2.2):
		return hair
	if dz >= 3.4:
		var f = face(dx, y, e, 2.5, 6, 3, hair)
		if f != 0: return f
	return skin

## NPC head per species (skin colour baked in). e = expression (0 neutral, 2 blink)
static func head_fn(k:String, skin:int, e:int) -> Array:
	# returns [nx, ny, nz, Callable]
	var Wc = skin
	match k:
		"glorp":
			var hf1 = func(x, y, z):
				if ell(x, y, z, 5.5, 4, 5.5, 5.7, 4.3, 5.5):
					if z >= 9:
						var f = face(x - 5.5, y, e, 0, -99, 2)
						if f != 0: return f
					return Wc
				for ex in [3, 8]:
					if Vector2(x - ex, z - 6).length() <= 1.0 and y >= 7 and y <= 11: return 0xe8e8e8
					if ell(x, y, z, ex, 13, 6, 1.9, 1.9, 1.9):
						if e == 2 and z >= 6: return 0x9ab08a
						return 0x101010 if (z >= 7 and absf(y - 13) <= 0.6 and absf(x - ex) <= 0.6) else 0xf8f8f8
				return 0
			return [12, 17, 12, hf1]
		"tusk":
			var hf2 = func(x, y, z):
				if ell(x, y, z, 6.5, 6, 6, 6.3, 5.6, 5.6):
					if z >= 10:
						var f = face(x - 6.5, y, e, 2.5, 7, -99)
						if f != 0: return f
					if (x <= 1 or x >= 12) and y >= 8: return 0xe0e0e0
					return Wc
				if ell(x, y, z, 6.5, 3.5, 10.5, 3.2, 2.4, 2.6):
					if z >= 12:
						if y == 4 and (x == 5 or x == 8): return 0x402020
						var f2 = face(x - 6.5, y, e, 0, -99, 2)
						if f2 != 0: return f2
					return Wc
				for tx in [4, 9]:
					if absf(x - tx) <= 0.5 and z >= 11 and z <= 13 and y >= 2 and y <= 2 + (z - 10): return 0xfff8e0
				return 0
			return [14, 13, 14, hf2]
		"moth":
			var hf3 = func(x, y, z):
				for ex in [2.6, 8.4]:
					if ell(x, y, z, ex, 6.5, 8.8, 2.4, 2.6, 2.2):
						return 0x8a8070 if e == 2 else 0x151018
				if ell(x, y, z, 5.5, 6, 5.5, 5.2, 5.6, 5.2):
					if z >= 9:
						var f = face(x - 5.5, y, e, 0, -99, 2)
						if f != 0: return f
					return 0xf4f4f4 if y <= 1 else Wc
				for s in [-1, 1]:
					var ax = 5.5 + s * (2 + (y - 10) * 0.45)
					if y >= 10 and y <= 17 and absf(x - ax) <= 0.6 and absf(z - 5) <= 0.6: return 0x8a8070
				return 0
			return [12, 18, 12, hf3]
		"droid":
			var hf4 = func(x, y, z):
				var ddx = (x - 5.5) / 5.6
				var ddy = (y - 5.5) / 5.6
				var ddz = (z - 5.5) / 5.6
				if pow(ddx, 4) + pow(ddy, 4) + pow(ddz, 4) <= 1.0:
					if z >= 9 and y >= 5 and y <= 8 and x >= 1 and x <= 10:
						var f = face(x - 5.5, y, e, 2.5, 6, -99, 0, 0x6a8aa0)
						if f == 0x101010: return 0xd8f4ff | EM
						if f == 0x6a8aa0: return 0x6a8aa0
						return 0x18222c
					if z >= 9 and y == 2 and x >= 3 and x <= 8: return 0x505860 if x % 2 == 1 else 0x606870
					if (x <= 0 or x >= 11) and y >= 5 and y <= 6: return 0x808890
					return Wc
				if Vector2(x - 5.5, z - 5.5).length() <= 0.8 and y >= 11 and y <= 13: return 0x9aa0a8
				if ell(x, y, z, 5.5, 14.5, 5.5, 1.3, 1.3, 1.3): return 0xff6060 | EM
				return 0
			return [12, 16, 12, hf4]
		"bulb":
			var hf5 = func(x, y, z):
				if ell(x, y, z, 6.5, 6.6, 6.5, 6.6, 6.6, 6.6):
					if z >= 11:
						var f = face(x - 6.5, y, e, 2.5, 7, 4, 0)
						if f != 0: return f
						if y == 5 and (x == 2 or x == 11): return 0xf0a0b0
					return Wc
				if absf(x - 6.5) <= 0.5 and absf(z - 6.5) <= 0.5 and y >= 13 and y <= 15: return 0x60c060
				return 0
			return [14, 18, 14, hf5]
		"crystal":
			var hf6 = func(x, y, z):
				var ddx = absf(x - 5.5)
				var ddz = absf(z - 5.5)
				var t = (y - 6) / 10.0 if y > 6 else (6 - y) / 6.5
				if ddx / 5.7 + ddz / 5.7 + t > 1.0: return 0
				if z >= 8:
					var f = face(x - 5.5, y, e, 2.5, 6, 3, 0, 0xa0d0e0)
					if f != 0: return 0x101030 if f == 0x101010 else f
				return D.shade(Wc, 1.12) if ((x > 5.5) != (z > 5.5)) else Wc
			return [12, 17, 12, hf6]
		"saurian":
			var hf7 = func(x, y, z):
				if ell(x, y, z, 5.5, 6, 5, 5.0, 5.2, 5.0):
					if z >= 8:
						var f = face(x - 5.5, y, e, 2.6, 7, -99, D.shade(Wc, 0.6))
						if f == 0x101010: return 0xffd040
						if f != 0: return f
					if y == 9 and z >= 7: return D.shade(Wc, 0.7)
					return Wc if (int(x + y + z) % 3) != 0 else D.shade(Wc, 0.88)
				if ell(x, y, z, 5.5, 3.5, 10.5, 3.0, 2.2, 3.2):
					if y == 3 and z >= 11: return 0x3a1a1a
					if z >= 13 and y == 5 and (x == 4 or x == 7): return 0x101010
					return Wc
				if absf(x - 5.5) <= 0.5 and y >= 10 and y <= 10 + (8 - absf(z - 4.0)) * 0.5 and z >= 1 and z <= 7: return D.shade(Wc, 0.6)
				return 0
			return [12, 15, 14, hf7]
		"fungi":
			var hf8 = func(x, y, z):
				if y >= 9 and ell(x, y, z, 7.5, 10, 7.5, 7.5, 3.2, 7.5):
					return 0xfff0e0 if (int(x * 3 + z * 5 + y) % 7) == 0 else Wc
				if ell(x, y, z, 7.5, 5, 7.5, 3.8, 4.5, 3.6):
					if z >= 10:
						var f = face(x - 7.5, y, e, 1.6, 6, 3)
						if f != 0: return f
					return 0xf0e6d0
				return 0
			return [16, 14, 16, hf8]
		"avian":
			var hf9 = func(x, y, z):
				if ell(x, y, z, 5.5, 6, 5.5, 4.8, 5.0, 4.8):
					if z >= 9:
						var f = face(x - 5.5, y, e, 2.6, 7, -99)
						if f != 0: return f
					return Wc
				if y >= 4 and y <= 6 and z >= 9 and z <= 9 + (6 - y) * 1.5 + 1 and absf(x - 5.5) <= 1.4 - (z - 9) * 0.2: return 0xf2b02a
				if absf(x - 5.5) <= 0.6 and y >= 10 and y <= 14 and z >= 2 and z <= 5 + (y - 10): return D.shade(Wc, 1.3)
				return 0
			return [12, 15, 14, hf9]
		"squid":
			var hfa = func(x, y, z):
				if y >= 5 and ell(x, y, z, 6, 9, 6, 5.0, 6.0, 5.0):
					if z >= 9:
						var f = face(x - 6.0, y, e, 2.4, 8, -99)
						if f != 0: return f
					return Wc
				for tx in [3.5, 5.0, 7.0, 8.5]:
					if absf(x - tx) <= 0.55 and z >= 8 and z <= 10 and y >= 0 and y <= 5: return D.shade(Wc, 0.85 - y * 0.02)
				return 0
			return [12, 16, 12, hfa]
		_:
			var hair: int = [0x2a1d14, 0x5a3a22, 0x8a5a2a, 0xd8b060, 0x1a1a1a, 0xb05a2a][absi(skin) % 6]
			var hfn = func(x, y, z): return human_head(x, y, z, 5.5, 5.5, hair, Wc, e)
			return [12, 14, 12, hfn]

static func head_mesh(k:String, skin:int, e:int) -> Array:
	var key = "head_%s_%d_%d" % [k, skin, e]
	if not cache.has(key):
		var h = head_fn(k, skin, e)
		cache[key] = part(h[0], h[1], h[2], h[3], false)
	return cache[key]

## Torso silhouette (shape only). y 0 = belt line, 13 = collar. Built to read as a body, not a block:
## hips, a pinched waist, a chest that widens into rounded deltoids (the arms grow out of these),
## a sloped collar. The neck is added by the callers (y 14..15).
static func torso_fn(x:float, y:float, z:float, cx:float, cz:float, wid:float = 1.0) -> bool:
	if y > 13:
		return false
	var dx = x - cx
	var dz = z - cz
	var w: float
	var d: float
	var fz := 0.0
	if y <= 2:
		w = 4.5
		d = 3.2
	elif y <= 5:
		w = 4.1 + (y - 3) * 0.06
		d = 3.05
	elif y <= 10:
		w = 4.25 + (y - 5) * 0.18
		d = 3.45
		fz = 0.3
	elif y <= 12:
		w = 5.2 - (y - 11) * 0.55
		d = 3.25
		fz = 0.15
	else:
		w = 3.3
		d = 2.5
	w *= wid
	if pow(dx / w, 2) + pow((dz - fz) / d, 2) <= 1.0:
		return true
	# deltoids: round shoulder caps the arm pivots sit inside
	if y >= 9:
		for sd in [-1.0, 1.0]:
			if pow((dx - sd * 4.9 * wid) / 2.0, 2) + pow((y - 11.0) / 2.3, 2) + pow(dz / 2.25, 2) <= 1.0:
				return true
	return false

## Neck column above the collar, a touch behind centre.
static func neck_fn(x:float, y:float, z:float, cx:float, cz:float) -> bool:
	return y >= 12 and y <= 15 and Vector2(x - cx, (z - cz) + 0.35).length() <= 1.65

## Limb radii (in voxels) along their length, y 0 = hand/foot end.
static func arm_r(y:int) -> float:
	return [1.45, 1.55, 1.45, 1.25, 1.4, 1.55, 1.65, 1.55, 1.75, 1.9, 1.95, 2.05, 2.0, 1.65][clampi(y, 0, 13)]

static func leg_r(y:int) -> float:
	return [0.0, 0.0, 0.0, 1.4, 1.55, 1.8, 1.95, 1.85, 1.7, 1.8, 2.0, 2.15, 2.25, 2.35, 2.45, 2.5, 2.5, 2.4][clampi(y, 0, 17)]

## Arm voxel test: tapered, bicep a little forward, a mitten hand with a thumb.
## Returns 0 empty, 1 sleeve/arm, 2 hand.
static func arm_shape(x:int, y:int, z:int) -> int:
	if y <= 2:
		if ell(x, y, z, 2, 1.4, 2.1, 1.35, 1.75, 1.6): return 2
		if y >= 1 and x == 2 and z == 4 and y <= 2: return 2   # thumb
		return 0
	var fz := 0.25 if (y >= 8 and y <= 10) else 0.0
	return 1 if Vector2(x - 2, z - 2 - fz).length() <= arm_r(y) else 0

## Leg voxel test: thigh, knee, calf (bulging back), ankle, and a boot with a toe and heel.
## Returns 0 empty, 1 trouser, 2 boot, 3 sole.
static func leg_shape(x:int, y:int, z:int, cx:float = 3.0, cz:float = 3.5) -> int:
	if y <= 2:
		var foot = ell(x, y, z, cx, 1.1, cz + 1.0, 1.75, 1.6, 3.2)
		if not foot: return 0
		return 3 if y == 0 else 2
	if y == 3:
		return 2 if Vector2(x - cx, z - cz).length() <= 1.6 else 0
	var bz := -0.3 if (y >= 4 and y <= 7) else 0.0
	return 1 if Vector2(x - cx, z - cz - bz).length() <= leg_r(y) else 0

static func npc_parts() -> Dictionary:
	if cache.has("npc_parts2"):
		return cache["npc_parts2"]
	var pf1 = func(x, y, z):
		if not torso_fn(x, y, z, 8, 4): return 0
		if y <= 1: return 0xd0d0d0 if (y == 1 and x == 8 and z >= 7) else 0x404040
		if y == 13: return 0xe8e8e8
		if z >= 7 and x == 8 and y >= 4 and y <= 10 and y % 2 == 0: return 0xdddddd
		return W
	var torso = part(17, 14, 9, pf1, false)
	var pf2 = func(x, y, z):
		var a = arm_shape(x, y, z)
		if a == 2: return 0xe8c09a
		if a == 1: return 0xdddddd if y == 3 else (0xeeeeee if y == 7 else W)
		return 0
	var arm = limb(5, 14, 5, pf2, 7)
	var pf3 = func(x, y, z):
		var l = leg_shape(x, y, z)
		if l == 3: return 0x1a1a1a
		if l == 2: return 0x2a2a2a
		if l == 1: return 0xe6e6e6 if y == 4 else W
		return 0
	var leg = limb(7, 18, 8, pf3, 9)
	var pf4 = func(x, y, z):
		# long robe used by faction adepts: torso + skirt down to the ankles, with folds
		if y >= 18:
			return W if torso_fn(x, y - 18, z, 8, 4.5, 1.05) else 0
		var w = 4.2 + (18 - y) * 0.1
		if pow((x - 8) / w, 2) + pow((z - 4.5) / (3.6 + (18 - y) * 0.06), 2) <= 1.0:
			if y == 17: return 0xd8d8d8
			return 0xe4e4e4 if (x + (y / 4)) % 4 == 0 else W
		return 0
	var robe = part(17, 32, 10, pf4, false)
	var d = {"torso": torso, "arm": arm, "leg": leg, "robe": robe}
	cache["npc_parts2"] = d
	return d

## A short neck, untinted (skin), for NPC bodies whose torso mesh is tinted by shirt colour.
static func neck_mesh(skin:int) -> Array:
	var key = "neck_%d" % skin
	if not cache.has(key):
		var nf = func(x, y, z): return skin if neck_fn(x, y + 12, z, 2, 2) else 0
		cache[key] = part(5, 4, 5, nf, false)
	return cache[key]

const PARTS = [["head", 0.0, 1.42, 0.0], ["torso", 0.0, 0.8, 0.0], ["arm", 0.39, 1.4, 0.0], ["arm", -0.39, 1.4, 0.0], ["leg", 0.11, 0.81, 0.0], ["leg", -0.11, 0.81, 0.0]]
const TORSO_Y := 0.89
const HIP_Y := 0.89
## Body proportions: slimmer limbs, longer legs, a smaller head (about 1/6 of height, not 1/3).
const LEG_S := Vector3(0.82, 1.1, 0.82)
const TORSO_S := Vector3(0.84, 1.0, 0.82)
const ARM_S := Vector3(0.72, 1.08, 0.72)
const HEAD_S := 0.54
const SHOULDER_X := 0.265

static func add_geo(p:Node3D, gg:Array, tint_m, y:float = 0.0, sc:Vector3 = Vector3.ONE) -> void:
	if gg[0] != null:
		var m := MeshInstance3D.new()
		m.mesh = gg[0]
		m.material_override = tint_m if tint_m != null else ML
		m.position.y = y * sc.y
		m.scale = sc
		m.set_meta("geo", true)
		p.add_child(m)
	if gg[1] != null:
		var e := MeshInstance3D.new()
		e.mesh = gg[1]
		e.material_override = ME
		e.position.y = y * sc.y
		e.scale = sc
		e.set_meta("geo", true)
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.add_child(e)

## Put a limb's meshes on a shoulder/hip pivot plus an elbow/knee joint. Returns the joint.
static func rig_limb(p:Node3D, geo, tint_m, sc:Vector3 = Vector3.ONE) -> Node3D:
	var j := Node3D.new()
	j.name = "joint"
	p.add_child(j)
	if geo is Dictionary:
		add_geo(p, geo.up, tint_m, 0.0, sc)
		j.position.y = -float(geo.j) * sc.y
		add_geo(j, geo.lo, tint_m, float(geo.j), sc)
	elif geo is Array:
		add_geo(p, geo, tint_m, 0.0, sc)
		j.position.y = -0.3 * sc.y
	return j

## Build a person. meta "parts" = [head, torso, armR, armL, legR, legL] pivots,
## meta "joints" = [elbowR, elbowL, kneeR, kneeL]. Head and arms ride on the torso,
## so leaning or twisting the torso carries them along.
static func person(head:Array, torso_m:Array, arm_m, leg_mR, leg_mL, tints:Array = []) -> Node3D:
	mats()
	var g := Node3D.new()
	var tm = func(i): return tints[i] if (tints.size() > i and tints[i] != null) else null
	var torso := Node3D.new()
	torso.position = Vector3(0, TORSO_Y, 0)
	var pivot = Swing.new()
	g.add_child(pivot)
	pivot.add_child(torso)
	add_geo(torso, torso_m, tm.call(1), 0.0, TORSO_S)
	var headp := Node3D.new()
	headp.position = Vector3(0, 0.62 * TORSO_S.y + 0.05, 0)
	headp.scale = Vector3.ONE * HEAD_S
	torso.add_child(headp)
	add_geo(headp, head, null)
	var parts = [headp, torso]
	var joints := []
	for side in [1.0, -1.0]:
		var a := Node3D.new()
		a.position = Vector3(SHOULDER_X * side, 0.56, 0)
		torso.add_child(a)
		joints.append(rig_limb(a, arm_m, tm.call(2), ARM_S))
		parts.append(a)
	var legs = [leg_mR, leg_mL]
	for k in 2:
		var l := Node3D.new()
		l.position = Vector3(0.1 * (1.0 if k == 0 else -1.0), HIP_Y, 0)
		pivot.add_child(l)
		joints.append(rig_limb(l, legs[k], tm.call(4 + k), LEG_S))
		parts.append(l)
	g.set_meta("parts", parts)
	g.set_meta("joints", joints)
	g.set_meta("pose", {})
	return g

## The node a held item hangs from (the right forearm).
static func hand(g:Node3D) -> Node3D:
	return g.get_meta("joints")[0]

## Everyday clothing for townsfolk. Each is a different cut, not a recolour of one mannequin.
const NPC_STYLES = ["tee", "jacket", "vest", "jumpsuit", "poncho", "coat", "tunic"]
const BOOTS = [0x2a1e16, 0x1a1a1e, 0x4a3a2a, 0x3a3f48, 0x5a4030]

static func under_col(shirt:int) -> int:
	return 0x2e2b30 if D.col(shirt).get_luminance() > 0.55 else 0xe6dfcf

## Baked (untinted) clothing meshes for one style + palette. Cached.
static func npc_outfit(style:String, skin:int, shirt:int, pants:int) -> Dictionary:
	var key = "npco_%s_%d_%d_%d" % [style, skin, shirt, pants]
	if cache.has(key):
		return cache[key]
	var us: int = under_col(shirt)
	var dark: int = D.shade(shirt, 0.62)
	var light: int = D.shade(shirt, 1.18)
	var boot: int = BOOTS[(shirt ^ (pants >> 3)) % BOOTS.size()]
	var belt := 0x3a2a1e
	var tf = func(x, y, z):
		var wide: bool = style == "poncho" and y >= 4 and pow((x - 8) / (5.2 + (y - 4) * 0.28), 2) + pow((z - 4) / 3.9, 2) <= 1.0
		if not torso_fn(x, y, z, 8, 4) and not wide:
			return 0
		var dx = absf(x - 8)
		var f: bool = z >= 7
		match style:
			"tee":
				if y <= 1: return 0xc8a050 if (f and dx <= 0.6 and y == 1) else belt
				if y == 13: return dark
				return shirt
			"jacket", "coat":
				if f and y >= 3 and dx <= 0.6 + (y - 3) * 0.16: return us
				if f and y >= 9 and dx <= 0.9 + (y - 3) * 0.16 + 0.9: return dark     # lapels
				if f and y == 4 and dx >= 2.0 and dx <= 3.4: return dark              # pocket flaps
				if y <= 0: return dark
				return shirt
			"vest":
				if y <= 1: return belt
				if f and dx <= 0.7: return us if y % 3 != 0 else 0xc8a050
				if dx >= 4.4 or y >= 12: return us                                   # shirt sleeves/shoulders show
				return shirt
			"jumpsuit":
				if y <= 1: return 0x2a2a2e if not (f and dx <= 0.6) else 0xb0b4bc
				if f and dx <= 0.4 and y >= 2: return dark                           # zip
				if f and y >= 8 and y <= 10 and dx >= 1.5 and dx <= 3.2: return dark # chest pocket
				if y == 13: return dark
				return shirt
			"poncho":
				if wide and not torso_fn(x, y, z, 8, 4):
					return shirt if (y / 2) % 3 != 0 else us
				if y >= 4: return shirt if (y / 2) % 3 != 0 else us
				return pants
			"tunic":
				if y <= 2 and y >= 1: return D.shade(us, 0.8) if (x + z) % 3 else us   # sash
				return shirt if y != 13 else dark
		return shirt
	var torso = part(17, 14, 9, tf, false)
	var af = func(x, y, z):
		var a = arm_shape(x, y, z)
		if a == 0:
			if style == "poncho" and y >= 9 and y <= 13 and Vector2(x - 2, z - 2).length() <= 2.3: return shirt
			return 0
		if a == 2: return skin
		match style:
			"tee": return shirt if y >= 10 else (dark if y == 9 else skin)
			"jacket", "coat": return dark if y == 3 else shirt
			"vest": return D.shade(us, 0.9) if y == 3 else us
			"jumpsuit": return 0x2a2a2e if y == 3 else shirt
			"poncho": return D.shade(us, 0.85)
			"tunic": return shirt if y >= 7 else (0xcbb894 if y % 2 == 0 else 0xa8946a)
		return shirt
	var arm = limb(5, 14, 5, af, 7)
	var lf = func(x, y, z):
		var l = leg_shape(x, y, z)
		if l == 0: return 0
		if l == 3: return D.shade(boot, 0.55)
		if l == 2: return boot
		var pc: int = shirt if style == "jumpsuit" else pants
		if style == "jumpsuit" and (y == 8 or y == 9) and z >= 5: return dark            # knee pads
		if style == "tunic" and y >= 4 and y <= 7: return 0xcbb894 if y % 2 == 0 else 0xa8946a  # shin wraps
		if y >= 4 and y <= 5 and style in ["coat", "jacket", "vest"]: return boot        # tall boots
		if (x <= 0 or x >= 6) and y >= 10 and style == "tee": return D.shade(pc, 0.85)     # side seam
		return pc
	var leg = limb(7, 18, 8, lf, 9)
	var skirt = null
	if style in ["coat", "tunic"]:
		var L := 9 if style == "coat" else 5
		var sf2 = func(x, y, z):
			var down = L - 1 - y
			var w = 4.6 + down * 0.16
			if pow((x - 8) / w, 2) + pow((z - 4) / (3.4 + down * 0.08), 2) > 1.0: return 0
			if pow((x - 8) / (w - 1.1), 2) + pow((z - 4) / (2.3 + down * 0.08), 2) <= 1.0: return 0  # hollow
			if style == "coat" and z >= 6 and absf(x - 8) <= 0.5 + down * 0.25: return 0             # open front
			return dark if y == 0 else shirt
		skirt = part(17, L, 10, sf2, true)
	var d = {"torso": torso, "arm": arm, "leg": leg, "skirt": skirt}
	cache[key] = d
	return d

static func npc(sp:Dictionary, skin:int, shirt:int, pants:int, robed:bool = false, style:String = "") -> Node3D:
	var h = head_mesh(sp.k, skin, 0)
	var g: Node3D
	var hv: int = absi(hash([skin, shirt, pants, sp.k]))
	if robed:
		var P = npc_parts()
		g = person(h, P.robe, P.arm, [null, null], [null, null], [null, tint(shirt), tint(shirt), tint(shirt)])
		# the robe mesh starts at the ankles: drop it so it hangs from the hips
		for c in g.get_meta("parts")[1].get_children():
			if c.has_meta("geo"):
				c.position.y = -TORSO_Y
				c.scale = Vector3(TORSO_S.x, 1.05, TORSO_S.z)
	else:
		if style == "":
			style = NPC_STYLES[hv % NPC_STYLES.size()]
		var O = npc_outfit(style, skin, shirt, pants)
		g = person(h, O.torso, O.arm, O.leg, O.leg)
		var torso_n: Node3D = g.get_meta("parts")[1]
		if O.skirt != null:
			add_geo(torso_n, O.skirt, null, 0.0, Vector3(TORSO_S.x, 1.0, TORSO_S.z))
		# body build: some people are broad, some are slight
		var bw := 0.9 + float((hv >> 4) % 100) / 100.0 * 0.26
		for c in torso_n.get_children():
			if c.has_meta("geo"):
				c.scale.x *= bw
				c.scale.z *= 0.95 + (bw - 0.9) * 0.4
		var pp: Array = g.get_meta("parts")
		for i in [2, 3]:
			pp[i].position.x *= bw
	# skin-coloured neck between collar and head
	var nk = mi(neck_mesh(skin))
	nk.position = Vector3(0, 12 * CS * TORSO_S.y, 0)
	nk.scale = TORSO_S
	g.get_meta("parts")[1].add_child(nk)
	g.set_meta("blink", [h, head_mesh(sp.k, skin, 2)])
	return g

# ------------------------------------------------------------------ hero, outfits, helmets
const HAIR := 0x5a3a22
const SKIN := 0xe0b088

static func hero_head(e:int) -> Callable:
	return func(x, y, z):
		var c = human_head(x, y, z, 5.5, 5.5, HAIR, SKIN, e)
		if c != 0: return c
		if y >= 11 and y <= 12 and ell(x, y, z, 5.5, 6.6, 5.2, 5.6, 6.4, 5.8) and D.ih(31, x, y, z) < 0.55: return HAIR
		if y >= 8 and y <= 10 and z >= 9 and x >= 5 and x <= 8 and ell(x, y, z, 5.5, 6, 5.5, 5.8, 6.7, 5.8) and D.ih(32, x, y, z) < 0.5: return HAIR
		return 0

static func camo(x:int, y:int, z:int, a:int, b:int, c:int) -> int:
	var h = D.ih(71, x >> 1, y >> 1, z >> 1)
	return a if h < 0.3 else (b if h < 0.62 else c)

const OUTFITS = {
	"smuggler":{"n":"Smuggler's vest","p":0,"d":"White shirt, black vest, navy trousers with a red stripe. The classic."},
	"pilot":{"n":"Ace flight suit","p":1800,"d":"Bright orange flight suit with a white harness and a blinking life-support box."},
	"scav":{"n":"Scavenger wraps","p":900,"d":"Layered desert cloth, a crossed bandolier and wrapped sleeves."},
	"rebel":{"n":"Rebel commando","p":2400,"d":"Camo fatigues and a pocketed olive vest."},
	"noble":{"n":"Gambler's coat","p":3600,"d":"Royal blue jacket with gold trim over a silk shirt."},
	"trooper":{"n":"Trooper armor","p":4800,"d":"Polished white plate over a black bodysuit. Aim not improved."},
	"hunter":{"n":"Hunter's armor","p":6500,"d":"Battered green plate, pauldrons and gauntlets."},
	"dread":{"n":"Dread armor","p":9000,"d":"Black armor with a blinking chest panel."}}
const HELMS = {
	"none":{"n":"Bare head","p":0,"d":"Let the galaxy see that hair."},
	"goggles":{"n":"Scout goggles","p":700,"d":"Leather cap with flip-up goggles."},
	"cap":{"n":"Officer cap","p":900,"d":"Peaked cap with a rank plaque."},
	"wraps":{"n":"Desert wraps","p":600,"d":"Cloth face wrap with dark goggles."},
	"acehelm":{"n":"Ace flight helmet","p":1500,"d":"Orange pilot helmet with a raised visor."},
	"trhelm":{"n":"Trooper helmet","p":4200,"d":"White helmet with dark lenses and a grille."},
	"hunthelm":{"n":"Hunter's helmet","p":6000,"d":"Green helmet with a T-shaped visor and rangefinder."},
	"dreadhelm":{"n":"Dread helmet","p":8500,"d":"Glossy black helm with a flared back."}}

# torso colour per outfit. f = front, dx = |x-centre|
static func o_torso(o:String, f:bool, dx:float, y:int, x:int, z:int) -> int:
	match o:
		"pilot":
			if y <= 1: return 0xe8e8e8
			if f and dx <= 1.6 and y >= 5 and y <= 8:
				if (y == 6 or y == 7) and dx <= 1.2: return EM | [0x40ff60, 0xff4040, 0x40a0ff][x % 3]
				return 0x4a4e56
			if f and absf(dx - 2.6) <= 0.6 and y >= 2: return 0xe8e8e8
			if y >= 11 and dx >= 3 and dx <= 4.4: return 0xe8e8e8
			if f and y >= 9 and dx <= 0.6: return 0xb24f16
			return 0xd8641e
		"scav":
			if y <= 1: return 0x5a3a22
			if absf((x - 7) - (y - 6) * 0.9) <= 0.8: return 0x8a6a42 if y % 3 == 0 else 0x5a3a22
			if y >= 12: return 0xa8946a
			return 0xa8946a if D.ih(51, x, y, z) < 0.28 else 0xc8b48a
		"rebel":
			if y <= 1: return 0x3a2a1a
			if f and y >= 3 and y <= 10 and dx <= 3.6: return 0x3a4229 if ((y == 4 or y == 8) and dx >= 1 and dx <= 3) else 0x4a5236
			return camo(x, y, z, 0x2e3420, 0x5e6a44, 0x6e6650)
		"noble":
			if y <= 1: return 0xd9a441 if (f and dx <= 1) else 0x162452
			if f and dx <= 1.2 and y >= 4: return SKIN if (y >= 11 and dx <= (y - 10) * 0.6) else 0xe8d8b0
			if f and dx <= 2 and y >= 2: return 0xd9a441
			if y >= 12 and dx >= 4: return 0x162452
			return 0x1e2f6a
		"trooper":
			if y <= 1: return 0x16161a if x % 3 == 0 else 0xcfd2d6
			if y == 5 or y == 9: return 0x16161a
			if f and y >= 6 and y <= 8 and dx <= 1: return 0xcfd2d6
			if z <= 1 and y >= 6 and y <= 10 and dx <= 2.2: return 0xcfd2d6
			return 0xeeeeee
		"hunter":
			if y <= 1: return 0x2a2a24 if x % 2 == 1 else 0x5a3a22
			if f and y >= 6 and y <= 11 and dx <= 3.8: return 0x4c4a40 if dx < 0.5 else 0x7c8a74
			if f and y >= 2 and y <= 5 and dx <= 2.6: return 0x5f6c58 if y % 2 == 0 else 0x4c4a40
			if z <= 1 and y >= 4 and y <= 11 and dx <= 3: return 0x5f6c58
			return 0x4c4a40
		"dread":
			if y <= 1: return 0x6a6a72 if (f and dx <= 1.5) else 0x2e2e36
			if f and y >= 6 and y <= 9 and dx <= 2.2:
				if (y == 7 or y == 8) and x % 2 == 0: return EM | [0xff3030, 0x30ff60, 0x4080ff][x % 3]
				return 0x6a6a72
			if f and y >= 10: return 0x2e2e36
			return 0x1c1c22
		_:
			if y <= 1: return 0xc0c6cc if (f and dx <= 1) else 0x3a2414
			if f and y >= 10 and dx <= (y - 9) * 0.7: return SKIN
			if f and dx <= 1.6: return 0xcfc8b6 if (y % 3 == 0 and dx < 0.6) else 0xe9e4d6
			if f and dx <= 2.8 and y >= 10: return 0xe9e4d6
			if y >= 11 and dx >= 5: return 0xe9e4d6
			if f and dx >= 2.6 and dx <= 4.2 and (y == 6 or y == 7): return 0x26262c
			return 0x17171b

static func o_arm(o:String, y:int, x:int, z:int) -> int:
	match o:
		"pilot": return 0x1a1a1e if y == 3 else (0xe8e8e8 if y == 8 else (0xb24f16 if y == 4 else 0xd8641e))
		"scav": return 0xc8b48a if y >= 11 else (0xa8946a if y % 3 == 0 else 0xc8b48a)
		"rebel": return camo(x, y, z, 0x2e3420, 0x5e6a44, 0x6e6650)
		"noble": return 0xd9a441 if (y == 3 or y == 4) else 0x1e2f6a
		"trooper": return 0x16161a if (y == 3 or y == 7 or y == 8) else 0xeeeeee
		"hunter": return 0x7c8a74 if y >= 11 else (0x5f6c58 if (y >= 3 and y <= 6) else 0x4c4a40)
		"dread": return 0x2e2e36 if y >= 11 else 0x1c1c22
		_: return 0xcfc8b6 if (y == 3 or y == 4) else 0xe9e4d6

static func o_glove(o:String) -> int:
	match o:
		"pilot": return 0x1a1a1e
		"scav": return 0x6a5a48
		"trooper": return 0x16161a
		"hunter": return 0x2a2a24
		"dread": return 0x0c0c0e
		_: return SKIN

static func o_leg(o:String, y:int, outer:bool, x:int, z:int) -> int:
	match o:
		"pilot": return 0x1a1a1e if y <= 6 else (0xe8e8e8 if y == 9 else (0xb24f16 if (outer and absf(z - 3) <= 1 and y >= 11 and y <= 13) else 0xd8641e))
		"scav": return 0x4a3a2a if y <= 5 else (0xa8946a if y % 3 == 1 else 0x7a6a58)
		"rebel": return 0x2a2018 if y <= 5 else camo(x, y, z, 0x2e3420, 0x5e6a44, 0x4a5236)
		"noble": return 0x141418 if y <= 6 else (0x162452 if (outer and absf(z - 3) <= 0.8) else 0x2a2a36)
		"trooper": return (0x16161a if y == 6 else 0xcfd2d6) if y <= 6 else (0x16161a if (y == 8 or y == 9) else 0xeeeeee)
		"hunter": return 0x2a2a24 if y <= 5 else (0x5f6c58 if (y == 7 or y == 8) else (0x7c8a74 if (z >= 5 and y >= 10 and y <= 14) else 0x4c4a40))
		"dread": return 0x18181c if y <= 6 else 0x1c1c22
		_:
			if y <= 7: return 0x26262c if y == 7 else 0x2a1e16
			return 0xb0141c if (outer and absf(z - 3) <= 0.8) else 0x1d2a46

static func o_boot(o:String) -> int:
	match o:
		"pilot": return 0x1a1a1e
		"scav": return 0x4a3a2a
		"rebel": return 0x2a2018
		"noble": return 0x141418
		"trooper": return 0xdfe1e4
		"hunter": return 0x2a2a24
		"dread": return 0x18181c
		_: return 0x2a1e16

static func outfit_meshes(o:String) -> Dictionary:
	var key = "outfit2_" + o
	if cache.has(key):
		return cache[key]
	var armored: bool = o in ["trooper", "hunter", "dread"]
	var pf5 = func(x, y, z):
		if not torso_fn(x, y, z, 8, 4, 1.04):
			if neck_fn(x, y, z, 8, 4):
				if y <= 13: return 0x2e2e36 if o in ["dread", "trooper"] else 0
				return (0x1c1c22 if o == "dread" else (0x16161a if o == "trooper" else SKIN))
			return 0
		return o_torso(o, z >= 7.0, absf(x - 8), y, x - 1, z)
	var torso = part(17, 16, 9, pf5, false)
	var glove = o_glove(o)
	var pf6 = func(x, y, z):
		var a = arm_shape(x, y, z)
		if a == 2: return glove
		if a == 0:
			# shoulder pauldron on armour
			if armored and y >= 10 and Vector2(x - 2, z - 2).length() <= 2.45 and y <= 13: return o_arm(o, 12, x, z)
			return 0
		return o_arm(o, y, x, z)
	var arm = limb(5, 14, 5, pf6, 7)
	var boot = o_boot(o)
	var legs := []
	for hol in [false, true]:
		var pf7 = func(x, y, z):
			var outer: bool = (x <= 1) if hol else (x >= 5)
			var l = leg_shape(x, y, z)
			if hol and o != "trooper" and y >= 9 and y <= 14 and x <= 0 and z >= 2 and z <= 4:
				return 0x2a2a2a if y == 14 else (0x3a2414 if y == 10 else 0x4a3020)
			if l == 3: return D.shade(boot, 0.6)
			if l == 2: return boot if y <= 2 or o in ["trooper", "hunter", "dread", "scav", "rebel"] else D.shade(boot, 0.9)
			if l == 0: return 0
			return o_leg(o, y, outer, x, z)
		legs.append(limb(7, 18, 8, pf7, 9))
	var d = {"torso": torso, "arm": arm, "legA": legs[0], "legB": legs[1]}
	cache[key] = d
	return d

static func hshell(dx:float, y:float, dz:float) -> bool:
	return pow(dx / 6.4, 2) + pow((y - 7) / 7.3, 2) + pow(dz / 6.4, 2) <= 1.0

static func helm_col(h:String, dx:float, y:int, dz:float) -> int:
	var ax = absf(dx)
	match h:
		"goggles":
			if y >= 9 and y <= 10 and dz >= 4.4 and dz <= 7.4 and absf(ax - 2) <= 1.3:
				return 0x6fc8e8 if (absf(ax - 2) <= 0.6 and dz > 6.3) else 0x3a3a3a
			if not hshell(dx, y, dz): return 0
			if y == 9: return 0x2a2a2a
			if y >= 10: return 0x6a4a2a
			return 0
		"cap":
			var r = Vector2(dx, dz).length()
			if y == 10 and dz > 4 and dz <= 7.6 and ax <= 4: return 0x1a1a1a
			if y == 11 and dz >= 5.4 and dz <= 6.6 and ax <= 1.2: return 0xc02020 if ax <= 0.5 else 0xc0c0c8
			if y >= 10 and y <= 13 and r <= 6.2: return 0x1a1a1a if y == 10 else 0x5a6050
			if y == 14 and r <= 5: return 0x5a6050
			return 0
		"wraps":
			if y >= 2 and y <= 4 and dz >= 5.5 and dz <= 7 and ax <= 1: return 0x7a6a58
			if not hshell(dx, y, dz) or y < 1: return 0
			if y >= 6 and y <= 8 and dz > 3: return 0x2a2418 if (ax >= 1 and ax <= 3.4) else 0x3a2e22
			return 0xa8946a if y % 3 == 0 else 0xcdb98e
		"acehelm":
			if y >= 1 and y <= 2 and dz >= 4.6 and dz <= 6.6 and ax <= 2.4: return 0x4a4a52
			if not hshell(dx, y, dz) or y < 1: return 0
			if y >= 11 and y <= 12 and dz > 3: return 0x3a5a8a
			if dz > 2.2 and y <= 10 and ax <= 4.2: return 0
			if ax <= 1 and y >= 9: return 0xe8e8e8
			if ax >= 5.6 and y >= 6 and y <= 8 and absf(dz) <= 1.5: return 0xc02020
			return 0xe0701c
		"trhelm":
			if not hshell(dx, y, dz): return 0
			if dz >= 4:
				if y >= 7 and y <= 8 and ax >= 1 and ax <= 3.6 and not (y == 8 and ax < 1.6): return 0x0e1216
				if y == 9: return 0xd4d6da
				if y >= 2 and y <= 5 and ax <= 2.2: return 0x2a2c30 if (int(dx) % 2 == 0 and y <= 4) else 0xcfd2d6
				if y == 3 and ax >= 2.5: return 0x3a6ab0
			if ax >= 5.4 and y >= 5 and y <= 7 and absf(dz) <= 1.5: return 0xbfc2c8
			if y <= 1: return 0xd4d6da
			return 0xeeeeee
		"hunthelm":
			if dx <= -6.5 and dx >= -8 and dz >= -0.5 and dz <= 0.5 and y >= 8 and y <= 15: return (EM | 0xff3020) if y == 15 else 0x3a3a3a
			if not hshell(dx, y, dz): return 0
			if dz >= 3 and ((y >= 7 and y <= 8 and ax <= 4.3) or (ax <= 1 and y >= 1 and y <= 8)): return 0x0b0b0d
			if y == 4 and ax >= 2: return 0x5f6c58
			return 0x7c8a74
		"dreadhelm":
			var fl = y <= 5 and dz <= 3.5 and Vector2(dx, dz).length() <= 6.4 + (5 - y) * 0.45
			if not hshell(dx, y, dz) and not fl: return 0
			if dz >= 3.5:
				if y >= 7 and y <= 8 and ax >= 1 and ax <= 3.6: return 0x2a1a20
				if y == 9: return 0x2e2e36
				if y >= 1 and y <= 5 and ax <= (5 - y) * 0.6 + 0.6: return 0x5a5a62 if y % 2 == 0 else 0x1a1a20
				if ax < 0.6 and y >= 5 and y <= 8: return 0x2e2e36
			return 0x1c1c22
		"hood":
			# faction adept hood (white, tinted by material)
			if not hshell(dx, y, dz) or y < 2: return 0
			if dz > 2.0 and y <= 10 and ax <= 4.0: return 0
			return W
	return 0

static func helm_mesh(h:String) -> Array:
	var key = "helm_" + h
	if not cache.has(key):
		var hf = func(x, y, z): return helm_col(h, x - 8.5, y, z - 8.5)
		cache[key] = part(18, 17, 18, hf, false)
	return cache[key]

static func hero_heads() -> Array:
	if not cache.has("hero_heads"):
		var a := []
		for e in 5:
			a.append(part(12, 14, 12, hero_head(e), false))
		cache["hero_heads"] = a
	return cache["hero_heads"]

static func hero(look:Dictionary) -> Node3D:
	var o: Dictionary = outfit_meshes(look.get("b", "smuggler"))
	var g = person(hero_heads()[0], o.torso, o.arm, o.legA, o.legB)
	set_helmet(g, look.get("h", "none"))
	return g

static func clear_geo(p:Node3D) -> void:
	for c in p.get_children():
		if c.has_meta("geo"):
			p.remove_child(c)
			c.queue_free()

static func apply_look(g:Node3D, look:Dictionary) -> void:
	var o: Dictionary = outfit_meshes(look.get("b", "smuggler"))
	var parts: Array = g.get_meta("parts")
	var joints: Array = g.get_meta("joints")
	clear_geo(parts[1])
	add_geo(parts[1], o.torso, null, 0.0, TORSO_S)
	var limbs = [o.arm, o.arm, o.legA, o.legB]
	for k in 4:
		var p: Node3D = parts[2 + k]
		var jn: Node3D = joints[k]
		var sc: Vector3 = ARM_S if k < 2 else LEG_S
		clear_geo(p)
		clear_geo(jn)
		add_geo(p, limbs[k].up, null, 0.0, sc)
		add_geo(jn, limbs[k].lo, null, float(limbs[k].j), sc)
	set_helmet(g, look.get("h", "none"))

static func set_helmet(g:Node3D, h:String) -> void:
	var head: Node3D = g.get_meta("parts")[0]
	for c in head.get_children():
		if c.has_meta("helm"):
			c.queue_free()
	if h == "" or h == "none" or not HELMS.has(h):
		return
	var n = mi(helm_mesh(h))
	n.set_meta("helm", true)
	n.position.y = -CS
	head.add_child(n)

static func set_head_mesh(g:Node3D, m:Array) -> void:
	var head: Node3D = g.get_meta("parts")[0]
	for c in head.get_children():
		if c is MeshInstance3D and c.has_meta("geo"):
			if c.material_override == ME:
				c.mesh = m[1]
			else:
				c.mesh = m[0]
			return

# ------------------------------------------------------------------ weapons
static func weapon_mesh(kind:String, blade_col:int = 0x6ff0ff) -> Node3D:
	var key = "w_" + kind
	var m: Array
	if cache.has(key):
		m = cache[key]
	else:
		match kind:
			"pistol":
				var pf8 = func(x, y, z):
					if y >= 2 and z >= 1: return 0x2a2e36 if z < 8 else 0x50555e
					if y < 2 and z >= 1 and z <= 3: return 0x5a3a22
					return 0
				m = part(3, 4, 9, pf8, true)
			"rifle":
				# stock, receiver with grip and magazine, handguard, thin barrel
				var pf9 = func(x, y, z):
					if z <= 4: return 0x5a3a22 if y >= 1 and y <= 3 else 0
					if z <= 11:
						if y >= 2: return 0x50555e if (y == 4 and z == 8) else 0x2a2e36
						if z == 6: return 0x3a2a1a
						if z >= 8 and z <= 9 and x == 1: return 0x50555e
						return 0
					if z <= 15: return 0x3a3f48 if y >= 2 else 0
					return 0x2a2e36 if (y >= 3 and x == 1) else 0
				m = part(3, 5, 20, pf9, true)
			"scatter":
				var pfa = func(x, y, z):
					if y >= 2 and z >= 2: return 0x4a3a2a if z < 6 else (0x2a2e36 if z < 12 else 0xffb04a)
					if y < 2 and z >= 1 and z <= 4: return 0x5a3a22
					return 0
				m = part(5, 5, 13, pfa, true)
			"longshot":
				var pfb = func(x, y, z):
					if y >= 2 and z < 24 and absi(x - 1) <= (1 if z < 8 else 0): return 0x2a2e36 if z % 7 != 0 else 0xc58ae0
					if y == 4 and z >= 5 and z <= 9: return 0x50555e
					if y < 2 and ((z >= 3 and z <= 5) or z <= 1): return 0x3a2a22
					return 0
				m = part(3, 5, 24, pfb, true)
			_:
				var bf = func(x, y, z): return 0x9aa0a8 if y != 4 else 0x2a2e36
				m = part(3, 6, 3, bf, true)
		cache[key] = m
	var n = mi(m, null, false)
	n.set_meta("weapon", true)
	n.set_meta("muzzle", Vector3(0, -0.05, {"pistol": 9, "rifle": 20, "scatter": 13, "longshot": 24}.get(kind, 3) * CS / 2.0 + 0.03))
	if kind == "blade":
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		# the beam rises out of the hilt's emitter end (the hilt's top, +y)
		bm.size = Vector3(0.055, 1.0, 0.055)
		b.mesh = bm
		b.material_override = glow(blade_col, 3.0)
		b.position = Vector3(0, 0.5, 0)
		b.set_meta("blade", true)
		n.add_child(b)
	return n

## Seat a held item in the right fist: guns grip-in-hand with the barrel running along the
## forearm (so a raised arm points it forward), blades hilt-in-fist with the beam forward.
## The fist sits about 0.25 m down the forearm.
const FIST := Vector3(0, -0.25, 0)          # fist centre in forearm space
const HILT_MID := Vector3(0, -0.135, 0)     # hilt centre in the blade's own space

static func hold(w:Node3D, kind:String) -> void:
	w.rotation = Vector3(PI / 2.0, 0, 0)
	match kind:
		"pistol": w.position = Vector3(0, -0.34, 0.13)
		"rifle", "scatter": w.position = Vector3(0, -0.41, 0.18)
		"longshot": w.position = Vector3(0, -0.59, 0.18)
		"blade":
			w.rotation.x = 1.9
			w.position = FIST - Basis(Vector3.RIGHT, 1.9) * HILT_MID
			w.set_meta("rx0", 1.9)
		_: w.position = Vector3(0, -0.3, 0.1)

# ------------------------------------------------------------------ ships
static func ship_mesh(v:Dictionary) -> Dictionary:
	var key = "ship_" + JSON.stringify(v)
	if cache.has(key):
		return cache[key]
	var Dm := 3
	var m := {}
	var r = D.rng(D.hs(key))
	var L: int = int(v.L) * Dm
	var Wd: int = int(v.W) * Dm + 1
	var H: int = int(v.H) * Dm + 1
	var span: int = int(v.wing) * Dm
	var wz: int = int(v.wz) * Dm
	var wl: int = int(v.wl) * Dm
	var colv: int = v.col
	var acc: int = v.acc
	var dark = D.shade(colv, 0.78)
	var light = D.shade(colv, 1.12)
	var hz := []
	var wzA := []
	var hulls := []
	for o in v.get("hulls", [0]):
		hulls.append(int(o) * Dm)
	var maxh := 0
	for hx in hulls:
		maxh = maxi(maxh, absi(hx))
	for z in L:
		var t = float(z) / float(L - 1)
		var w = maxi(0 if t > 0.96 else 1, int(round(Wd * ((1 - t) / 0.28 if t > 0.72 else 1.0) * (0.85 if t < 0.04 else 1.0))))
		var h = maxi(1, int(round(H * ((1 - t) / 0.22 if t > 0.78 else 1.0) * (0.8 if t < 0.04 else 1.0))))
		if v.get("hammer", false) and t > 0.74:
			w = int(round(Wd * 2.6))
			h = maxi(1, int(round(H * 0.55)))
		hz.append(h)
		wzA.append(w + (maxh if hulls.size() > 1 else 0))
		for hx in hulls:
			for x in range(hx - w, hx + w + 1):
				for y in range(0, h + 1):
					var c = colv
					if y == h and absi(x - hx) <= 1: c = acc
					elif z % 9 == 0: c = dark
					elif absi(x - hx) == w and (y == h / 2 or y == h / 2 + 1): c = acc
					elif y == 0: c = dark
					elif y == h and (x + z) % 7 == 0: c = light
					m[Vector3i(x, y, z)] = c
	# Flush hull panels, running lights and two-tone dorsal stripes on every hull.
	for hx in hulls:
		for z in range(2, int(L * 0.73)):
			var width: int = mini(Wd, wzA[z])
			var roof: int = hz[z]
			for side in [-1, 1]:
				var x: int = hx + side * width
				if z % 6 < 4 and roof >= 3:
					m[Vector3i(x, roof - 1, z)] = (EM | 0x89e4ff) if z % 6 == 1 else 0x28374a
				if z % 8 < 6:
					m[Vector3i(x - side, roof, z)] = acc if z % 8 > 1 else dark
				if z < 5:
					m[Vector3i(x, 1, z)] = 0x394554
	# canopy
	for z in range(maxi(1, L - 14), L - 5):
		var h2: int = hz[z]
		var w2: int = mini(int(wzA[z]) - 1, 3)
		for x in range(-w2, w2 + 1):
			m[Vector3i(x, h2 + 1, z)] = colv if (z == L - 14 or absi(x) == w2 or z % 4 == 0) else 0x365872
			if z > L - 12 and z < L - 7 and absi(x) < w2:
				m[Vector3i(x, h2 + 2, z)] = 0x243444 if z%3==0 or x==0 else 0x77aab8
	# wings
	var taper: float = v.get("taper", 0.6)
	for zz in wl:
		var z3 = mini(L - 1, wz + zz)
		var sp = int(round(span * (1.0 - float(zz) / wl * taper)))
		var w3: int = wzA[z3]
		for x in range(1, sp + 1):
			var c2 = acc if x >= sp - 1 else (dark if zz <= 1 else (light if x % 4 == 0 else colv))
			m[Vector3i(w3 + x, 1, z3)] = c2
			m[Vector3i(-w3 - x, 1, z3)] = c2
			if x <= 3:
				m[Vector3i(w3 + x, 2, z3)] = c2
				m[Vector3i(-w3 - x, 2, z3)] = c2
		if sp > 4 and zz < 2:
			m[Vector3i(w3 + sp, 0, z3)] = EM | 0xff3333
			m[Vector3i(-w3 - sp, 0, z3)] = EM | 0x33ff66
	# tail fin
	for z in 6:
		for y in range(int(hz[z]) + 1, int(hz[z]) + 7 - z):
			m[Vector3i(0, y, z)] = (EM | 0xff4040) if y == int(hz[z]) + 6 - z else acc
	# engines
	var ey = H / 2
	var engines := []
	for ex in v.eng:
		var cx = int(ex) * Dm
		for ddx in range(-2, 3):
			for ddy in range(-2, 3):
				var rr = maxi(absi(ddx), absi(ddy))
				if rr == 2 and absi(ddx) == 2 and absi(ddy) == 2: continue
				m[Vector3i(cx + ddx, ey + ddy, -1)] = 0x3a3f48
				m[Vector3i(cx + ddx, ey + ddy, -2)] = 0x2a2e36 if rr == 2 else (0x50555e if rr == 1 else (EM | 0x6ff0ff))
		engines.append(Vector3((cx + 0.5) * VS, (ey + 0.5) * VS, (-2 - L / 2.0) * VS))
	# greebles
	for k in 22:
		var z4 = r.randi_range(4, maxi(4, L - 16))
		var x4 = r.randi_range(-int(wzA[z4]) + 1, int(wzA[z4]) - 1)
		m[Vector3i(x4, int(hz[z4]) + 1, z4)] = 0xbb8648 if r.randf() < 0.2 else dark
	if hulls.size() > 1:
		for z in range(int(L * 0.25), int(L * 0.75)):
			for x in range(hulls[0], hulls[hulls.size() - 1] + 1):
				m[Vector3i(x, 1, z)] = dark if z % 6 == 0 else colv
				m[Vector3i(x, 2, z)] = colv
	if v.has("wings2"):
		var w2a: Array = v.wings2
		var wz2: int = int(w2a[0]) * Dm
		var wl2: int = int(w2a[1]) * Dm
		var sp2: int = int(w2a[2]) * Dm
		for zz in wl2:
			var z5 = wz2 + zz
			var sp5 = int(round(sp2 * (1.0 - float(zz) / wl2 * 0.5)))
			var w5: int = wzA[z5] if z5 < wzA.size() else 1
			for x in range(1, sp5 + 1):
				var c5 = acc if x >= sp5 - 1 else colv
				m[Vector3i(w5 + x, 1, z5)] = c5
				m[Vector3i(-w5 - x, 1, z5)] = c5
	if v.has("ring"):
		var Rr: int = int(v.ring) * Dm
		var zc = int(L * 0.45)
		var cy = H / 2
		for ai in 300:
			var a = ai * TAU / 300.0
			var x6 = int(round(cos(a) * Rr))
			var y6 = int(round(cy + sin(a) * Rr))
			for dz in range(-1, 2):
				m[Vector3i(x6, y6, zc + dz)] = (EM | acc) if (dz == 0 and ai % 25 < 2) else colv
	var meshes = map_mesh(m, VS, Vector3(0, 0, -L / 2.0), 0.05)
	# Flush inspection covers, fasteners and radiator slats on exposed hull plates.
	var fittings := Acc.new()
	for hx in hulls:
		for z in range(5,int(L*0.69),6):
			for side in [-1,1]:
				var xx: int = hx+side*(Wd-1)
				var level: int = hz[z]
				var cell := Vector3i(xx,level,z)
				if not m.has(cell) or m.has(cell+Vector3i.UP): continue
				var origin := Vector3(xx*VS,(level+1)*VS,(z-L*0.5)*VS)
				box(fittings,origin+Vector3(0.008,0,0.006),Vector3(0.484,0.042,0.488),0x313e4e)
				for rib in 5:
					box(fittings,origin+Vector3(0.046,0.042,0.04+rib*0.088),Vector3(0.408,0.037,0.044),light if rib%2 else 0x697584)
				if m.has(cell+Vector3i(0,0,1)) and not m.has(cell+Vector3i(0,1,1)):
					box(fittings,origin+Vector3(0.023,0,0.522),Vector3(0.454,0.059,0.456),dark)
					for pin in [0.054,0.396]:
						for tip in [0.551,0.89]:
							box(fittings,origin+Vector3(pin,0.059,tip),Vector3(0.049,0.027,0.049),0xd6b572)
	# Skin exposed upper surfaces with inspection seams and inset wing markings.
	for z in range(1,L-1):
		for side in [-1,1]:
			var rim: int = wzA[z]
			var upper := Vector3i(side*rim,hz[z],z)
			if m.has(upper) and not m.has(upper+Vector3i(0,1,0)):
				var p := Vector3(upper.x*VS,(upper.y+1)*VS,(z-L*0.5)*VS)
				box(fittings,p+Vector3(0.022,0,0.014),Vector3(0.456,0.024,0.472),dark if z%5==0 else light)
				if z%3==0:
					box(fittings,p+Vector3(0.12,0.024,0.184),Vector3(0.26,0.026,0.118),0x343a42)
			if z>=wz and z<wz+wl:
				var run := roundi(span*(1.0-float(z-wz)/wl*taper))
				for offset in range(2,run,3):
					var wx: int = side*(rim+offset)
					var level := 2 if m.has(Vector3i(wx,2,z)) else 1
					if not m.has(Vector3i(wx,level,z)) or m.has(Vector3i(wx,level+1,z)): continue
					var p := Vector3(wx*VS,(level+1)*VS,(z-L*0.5)*VS)
					box(fittings,p+Vector3(0.018,0,0.017),Vector3(0.465,0.027,0.466),dark)
					box(fittings,p+Vector3(0.057,0.027,0.062),Vector3(0.38,0.018,0.376),light if offset>2 else acc)
					if z%3==0:
						for j in 3:
							box(fittings,p+Vector3(0.101,0.046,0.106+j*0.105),Vector3(0.298,0.037,0.047),0x344050)
	# Fin spars and a narrow contrast stripe down each rudder face.
	for z in range(1,5):
		var span_y := float(6-z)*VS
		for side in [-1,1]:
			var rudder := Vector3(0.25+side*0.25,(int(hz[z])+1)*VS,(z-L*0.5)*VS)
			box(fittings,rudder+Vector3(-0.034,0,0.02),Vector3(0.068,span_y-0.06,0.064),dark)
			box(fittings,rudder+Vector3(-0.039,span_y-0.37,0.084),Vector3(0.078,0.142,0.414),0xe0c79b)
	for nozzle in engines:
		for edge in [-1,1]:
			for j in 6:
				box(fittings,nozzle+Vector3(edge*1.07-0.061,-0.69+j*0.25,-0.067),Vector3(0.122,0.104,0.105),0xaa8053 if j%3==0 else 0x626e78)
	var d = {"detail":to_mesh(fittings),"m": meshes, "len": L * VS, "h": (H + 2) * VS, "engines": engines, "w": (maxh + Wd + span) * VS}
	cache[key] = d
	return d

## A ship node: meta "inner" (bank node), "flames" (exhaust meshes), "len"
static func ship(v:Dictionary, scale:float = 1.0) -> Node3D:
	var d = ship_mesh(v)
	var g := Node3D.new()
	var inner := Node3D.new()
	var shim = Swing.new("ship")
	g.add_child(shim)
	shim.add_child(inner)
	mi(d.m, inner)
	if d.detail != null:
		mi([d.detail,null],inner,false)
	var flames := []
	for e in d.engines:
		var f := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1, 1, 1)
		f.mesh = bm
		f.material_override = glow(0x3fa8ff, 1.4)
		f.position = e
		f.set_meta("z0", e.z)
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inner.add_child(f)
		flames.append(f)
		# hot white core, shorter and thinner, also anchored at the nozzle
		var core := MeshInstance3D.new()
		core.mesh = bm
		core.material_override = glow(0xe8fbff, 2.2)
		core.position = e
		core.set_meta("z0", e.z)
		core.set_meta("core", true)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inner.add_child(core)
		flames.append(core)
	# Leave flight-only ships lightweight. Build struts on first deployment.
	var clearance := 1.55
	if v.has("ring"):
		clearance += (int(v.ring) * 3 - (int(v.H) * 3 + 1) / 2) * VS
	g.set_meta("clearance", clearance)
	g.set_meta("gear_spec", v)
	var legs := []
	g.scale = Vector3.ONE * scale
	g.set_meta("sc", scale)
	g.set_meta("inner", inner)
	g.set_meta("flames", flames)
	g.set_meta("legs", legs)
	g.set_meta("len", d.len * scale)
	g.set_meta("h", d.h * scale)
	set_thrust(g, 0.0)
	return g

## Point a ship along basis b without losing its scale
static func orient(g:Node3D, b:Basis) -> void:
	var sc = float(g.get_meta("sc", 1.0))
	g.basis = b.orthonormalized().scaled(Vector3(sc, sc, sc))

static func set_thrust(g:Node3D, k:float) -> void:
	g.set_meta("swing_power", k)
	var t = Time.get_ticks_msec() * 0.03
	var i := 0
	for f in g.get_meta("flames"):
		var fl = 0.9 + sin(t + (i / 2) * 1.7) * 0.075 + sin(t * 0.45) * 0.045
		var is_core: bool = f.has_meta("core")
		var Lz = (0.3 + k * 9.0) * fl * (0.5 if is_core else 0.6) * (1.0 + 0.21 * Swing.intensity * sin(t * 0.418879))
		var wd = (0.45 if is_core else 1.1) * (1.0 + minf(k, 2.0) * 0.12)
		f.scale = Vector3(wd, wd, Lz)
		# the flame's front face sits exactly on the nozzle
		f.position.z = float(f.get_meta("z0")) - Lz * 0.5
		f.visible = k > 0.01
		i += 1

static func landing_offset(g:Node3D) -> Vector3:
	return Vector3.UP * float(g.get_meta("clearance")) * float(g.get_meta("sc"))

static func build_gear(g:Node3D) -> void:
	var v: Dictionary = g.get_meta("gear_spec")
	var height: float = g.get_meta("clearance")
	var key := "strut_" + str(height)
	if not cache.has(key):
		var a := Acc.new()
		# Origin is the upper hinge. The sole touches the pad at full extension.
		box(a, Vector3(-0.46, -0.42, -0.5), Vector3(0.92, 0.44, 1), 0x414d60, true)
		box(a, Vector3(-0.30, -height * 0.65, -0.30), Vector3(0.6, height * 0.65, 0.6), 0x8393a5, true)
		box(a, Vector3(-0.34, -height * 0.65, -0.34), Vector3(0.68, 0.18, 0.68), 0xffad39, true)
		box(a, Vector3(-0.2, -height + 0.2, -0.2), Vector3(0.4, height * 0.4, 0.4), 0xdde4ef, true)
		box(a, Vector3(-0.62, -height, -0.87), Vector3(1.24, 0.24, 1.74), 0x293344, true)
		box(a, Vector3(-0.5, -height + 0.24, -0.6), Vector3(1, 0.12, 1.2), 0x667486, true)
		for side in [-1,1]:
			box(a,Vector3(side*0.34-0.049,-height*0.58,-0.06),Vector3(0.098,height*0.56,0.12),0x393735)
			for j in 5:
				box(a,Vector3(side*0.56-0.082,-height+0.12,j*0.31-0.69),Vector3(0.164,0.15,0.15),0xb78544 if j%2 else 0x656e77)
				box(a,Vector3(side*0.3-0.06,-0.41-j*0.129,-0.22),Vector3(0.12,0.044,0.44),0x384254)
		cache[key] = [to_mesh(a), null]
	var legs: Array = g.get_meta("legs")
	var length := float(g.get_meta("len")) / float(g.get_meta("sc"))
	for hull in v.get("hulls", [0]):
		var center := (float(hull) * 3 + 0.5) * VS
		var spread := (float(v.W) * 3 + 1) * VS * 0.68
		for x in [0.0, -spread, spread]:
			var leg := mi(cache[key], g.get_meta("inner"))
			leg.position = Vector3(center + x, 0, length * (0.24 if x == 0 else -0.26))
			legs.append(leg)

static func set_legs(g:Node3D, k:float) -> void:
	var legs: Array = g.get_meta("legs")
	if k > 0.02 and legs.is_empty():
		build_gear(g)
	for leg in legs:
		leg.visible = k > 0.02
		leg.scale.y = clampf(k, 0.01, 1.0)
		leg.rotation.x = (1.0 - clampf(k, 0, 1)) * (0.62 if leg.position.z > 0 else -0.62)

static func park(g:Node3D) -> void:
	set_legs(g, 1.0)
	set_thrust(g, 0.0)

# ------------------------------------------------------------------ props
static func prop(kind:String, variant:int = 0) -> Array:
	var key = "prop_%s_%d" % [kind, variant]
	if cache.has(key):
		return cache[key]
	var m := {}
	var r = D.rng(D.hs(key))
	match kind:
		"oak", "bigtree":
			var th = 6 if kind == "oak" else 10
			for y in th:
				for x in range(-1, 1):
					for z in range(-1, 1):
						m[Vector3i(x, y, z)] = 0x6b4a2a
			var R = 4.0 if kind == "oak" else 6.5
			for x in range(-7, 7):
				for y in range(th - 2, th + 9):
					for z in range(-7, 7):
						if Vector3(x + 0.5, (y - th - 3) * 1.15, z + 0.5).length() <= R + r.randf() * 0.8:
							m[Vector3i(x, y, z)] = [0x3f8a34, 0x4f9a3f, 0x5fae4a, 0x2f7a2c][r.randi_range(0, 3)]
		"pine", "snowpine":
			for y in 4:
				m[Vector3i(0, y, 0)] = 0x5a3a22
			for y in range(3, 16):
				var rr = (16 - y) * 0.32
				for x in range(-5, 6):
					for z in range(-5, 6):
						if Vector2(x, z).length() <= rr:
							var c = 0x2f6a3a if r.randf() < 0.5 else 0x3a7a44
							if kind == "snowpine" and (y % 3 == 0 or r.randf() < 0.3): c = 0xf4f8ff
							m[Vector3i(x, y, z)] = c
		"shroom":
			for y in 6:
				m[Vector3i(0, y, 0)] = 0xe8e0d0
			for x in range(-4, 5):
				for z in range(-4, 5):
					for y in range(6, 9):
						if Vector2(x, z).length() <= 4.5 - (y - 6) * 1.2:
							m[Vector3i(x, y, z)] = 0xf0f0f0 if D.ih(5, x, y, z) < 0.2 else [0xd04a8a, 0x8a4ad0, 0xff7a3a][variant % 3]
		"cactus":
			for y in 9:
				m[Vector3i(0, y, 0)] = 0x4a8a3a
			for y in range(3, 6):
				m[Vector3i(2, y + 2, 0)] = 0x4a8a3a
				m[Vector3i(-2, y, 0)] = 0x4a8a3a
			m[Vector3i(1, 4, 0)] = 0x4a8a3a
			m[Vector3i(-1, 3, 0)] = 0x4a8a3a
			m[Vector3i(0, 9, 0)] = 0xff6aa0
		"rock":
			for x in range(-3, 4):
				for y in range(0, 4):
					for z in range(-3, 4):
						if Vector3(x, y * 1.4, z).length() <= 3.2 + r.randf() * 0.6:
							m[Vector3i(x, y, z)] = [0x7a7068, 0x8a8078, 0x6a6058][r.randi_range(0, 2)]
		"crystal", "spike":
			var cc: int = 0x8ff0ff if kind == "crystal" else 0x2a1a16
			for k in 4:
				var a = r.randf() * TAU
				var lean = Vector2(cos(a), sin(a)) * 0.35
				var hh = r.randi_range(5, 11)
				for y in hh:
					var x = int(round(lean.x * y))
					var z = int(round(lean.y * y))
					m[Vector3i(x, y, z)] = (EM | cc) if (kind == "crystal" and y == hh - 1) else cc
					if y < hh / 2:
						m[Vector3i(x + 1, y, z)] = cc
			if kind == "spike":
				m[Vector3i(0, 0, 1)] = EM | 0xff5a1f
		"coral":
			for k in 5:
				var x = r.randi_range(-3, 3)
				var z = r.randi_range(-3, 3)
				for y in r.randi_range(3, 7):
					m[Vector3i(x, y, z)] = [0xff7a8a, 0xffb05a, 0xc07aff][k % 3]
		"lamp":
			# Cast iron foot, brass collars, stepped enamel hood and a caged mantle.
			var post := Acc.new()
			var light := Acc.new()
			for tier in [[0.0,0.22,0.36],[0.22,0.13,0.29],[0.35,0.68,0.2],[1.03,0.09,0.23],[1.12,2.82,0.102],[3.94,0.1,0.17],[4.04,0.25,0.122]]:
				var radius: float=tier[2]
				box(post,Vector3(-radius,tier[0],-radius),Vector3(radius*2,tier[1],radius*2),0x344045 if tier[1]>0.15 else 0xb88c51)
			for side in [-1,1]:
				box(post,Vector3(side*0.2-0.027,0.46,-0.04),Vector3(0.054,0.45,0.08),0xb89154)
				for j in 4:
					box(post,Vector3(side*(0.15+j*0.048)-0.05,4.06+j*0.055,-0.071),Vector3(0.1,0.065,0.142),0x4e625c)
				for wing in [-1,1]:
					box(post,Vector3(side*0.245-0.029,4.31,wing*0.245-0.029),Vector3(0.058,0.63,0.058),0x364345)
			box(light,Vector3(-0.21,4.35,-0.21),Vector3(0.42,0.55,0.42),0xffcd80)
			for j in 5:
				var radius := [0.31,0.39,0.30,0.18,0.075][j] as float
				box(post,Vector3(-radius,4.27 if j==0 else 4.92+(j-1)*0.105,-radius),Vector3(radius*2,0.105,radius*2),0xb6884f if j%3==0 else 0x365251)
			cache[key]=[to_mesh(post),to_mesh(light)]
			return cache[key]
		"fountain":
			for x in range(-6, 7):
				for z in range(-6, 7):
					var d = Vector2(x, z).length()
					if d <= 6.5:
						m[Vector3i(x, 0, z)] = 0xb8b0a0
						if d >= 5.5:
							m[Vector3i(x, 1, z)] = 0xc8c0b0
						elif d < 5.5:
							m[Vector3i(x, 1, z)] = EM | 0x5ab8ff
			for y in range(1, 7):
				m[Vector3i(0, y, 0)] = 0xd8d0c0
			m[Vector3i(0, 7, 0)] = EM | 0x9fe7ff
	var res = map_mesh(m, 0.5, Vector3.ZERO, 0.06)
	cache[key] = res
	return res

# ------------------------------------------------------------------ skimmer (hover car)
static func skimmer() -> Node3D:
	var key := "skimmer"
	var meshes: Array
	if cache.has(key):
		meshes = cache[key]
	else:
		var m := {}
		for z in range(0, 16):
			var w = 3 if z < 12 else 2
			for x in range(-w, w + 1):
				m[Vector3i(x, 0, z)] = 0xc9d2dc if absi(x) < w else 0xff6b3d
				if z < 10:
					m[Vector3i(x, 1, z)] = 0xc9d2dc if absi(x) < w else 0xd9dde3
		for z in range(3, 8):
			for x in range(-2, 3):
				m[Vector3i(x, 2, z)] = 0x3a2a22
		for x in range(-2, 3):
			m[Vector3i(x, 3, 3)] = 0x3a2a22
			m[Vector3i(x, 2, 10)] = EM | 0x9fe7ff
		for x in [-3, 3]:
			m[Vector3i(x, 0, -1)] = EM | 0x6ff0ff
		m[Vector3i(0, 1, 15)] = EM | 0xffe0a0
		meshes = map_mesh(m, 0.25, Vector3(0, 0, -8), 0.04)
		cache[key] = meshes
	var g := Node3D.new()
	mi(meshes, g)
	return g

## Skimmer models, one per D.SKIMS id, built from 0.1 m voxels. Original designs: open-cockpit
## desert speeders with turbine nacelles, and variations on that theme.
## meta "thr" = exhaust flame nodes (each sits exactly in a nozzle), "seat" = rider hip point,
## "body" = the node that bobs and pitches.
const SK := 0.1

## weathered paint: a few darker and lighter flecks so big panels don't read as flat plastic
static func sk_wear(c:int, x:int, y:int, z:int, amt:float = 1.0) -> int:
	var h = D.ih(4242, x, y, z)
	if h < 0.05 * amt: return D.shade(c, 0.72)
	if h < 0.16 * amt: return D.shade(c, 0.88)
	if h > 0.97: return D.shade(c, 1.12)
	return c

static func sk_box(m:Dictionary, x0:int, y0:int, z0:int, x1:int, y1:int, z1:int, c:int) -> void:
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				m[Vector3i(x, y, z)] = c

static func sk_clear(m:Dictionary, x0:int, y0:int, z0:int, x1:int, y1:int, z1:int) -> void:
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				m.erase(Vector3i(x, y, z))

## A turbine nacelle along z: intake lip and dark fan at the front, banded casing,
## a darker nozzle collar at the back with a hollow throat. Returns the nozzle (voxel coords).
static func sk_engine(m:Dictionary, cx:int, cy:int, z0:int, z1:int, r:float, casing:int, band:int) -> Vector3:
	for z in range(z0, z1 + 1):
		var rr = r
		if z <= z0 + 1: rr = r - 0.6                 # nozzle collar steps in
		if z == z1: rr = r + 0.4                      # intake lip flares
		var ri := -1.0
		if z <= z0 + 2: ri = r - 1.4                  # hollow throat
		for y in range(cy - int(ceil(rr)), cy + int(ceil(rr)) + 1):
			for x in range(cx - int(ceil(rr)), cx + int(ceil(rr)) + 1):
				var d = Vector2(x - cx, y - cy).length()
				if d > rr or d < ri:
					continue
				var c := casing
				if z <= z0 + 2: c = 0x2a2a2e if d > r - 0.9 else 0x4a3a30
				elif z == z1: c = 0xb8bcc4 if d > r - 0.8 else (0x16181c if (x + y) % 2 == 0 else 0x5a5e68)
				elif z >= z1 - 1 and d < r - 0.8: c = 0x16181c
				elif (z - z0) % 5 == 0: c = band
				elif d>r-1.1 and (abs(x-cx)==1 or abs(y-cy)==1):
					c = 0xd8be8c if (z-z0)%5==1 else 0x343c46
				elif d > r - 0.6 and y > cy: c = sk_wear(casing, x, y, z)
				m[Vector3i(x, y, z)] = c
	# small top fin
	for z in range(z0 + 3, z0 + 3 + maxi(2, int(r))):
		m[Vector3i(cx, cy + int(ceil(r)) + 1, z)] = band
	return Vector3(cx, cy, z0)

## Bucket seat facing +z: pan from z0 forward, back rising at z0.
static func sk_seat(m:Dictionary, cx:int, y0:int, z0:int, w:int, leather:int) -> void:
	sk_box(m, cx - w, y0, z0, cx + w, y0 + 1, z0 + 4, leather)
	sk_box(m, cx - w, y0 + 2, z0 - 1, cx + w, y0 + 6, z0, leather)
	for y in range(y0 + 2, y0 + 7, 2):
		for x in range(cx - w + 1, cx + w):
			m[Vector3i(x, y, z0)] = D.shade(leather, 0.8)
	m[Vector3i(cx - w, y0 + 2, z0 + 1)] = D.shade(leather, 0.7)
	m[Vector3i(cx + w, y0 + 2, z0 + 1)] = D.shade(leather, 0.7)

## Repulsor glow strips underneath.
static func sk_repulsors(m:Dictionary, hw:int, z0:int, z1:int, y:int = 1) -> void:
	var z := z0
	while z <= z1:
		for x in [-hw, hw]:
			sk_box(m, x - 1, y, z, x + 1, y, z + 2, EM | 0x5ab8ff)
		z += 8

## Hull loft: for every z, a cross-section of half-width hw(z) from ybot to yt(z), corners chamfered,
## painted body with a trim band, darker belly.
static func sk_hull(m:Dictionary, L:int, hw:Callable, yb:int, yt:Callable, body:int, trim:int, band_y:int) -> void:
	for z in L:
		var w: int = hw.call(z)
		var t: int = yt.call(z)
		if w < 0 or t < yb:
			continue
		for y in range(yb, t + 1):
			for x in range(-w, w + 1):
				var ax = absi(x)
				# chamfer the four long edges
				if ax == w and (y == yb or y == t): continue
				var c := body
				if y == yb: c = 0x3a3f48
				elif y == band_y or y == band_y + 1: c = trim if ax >= w - 1 else body
				m[Vector3i(x, y, z)] = sk_wear(c, x, y, z)

## Skimmers with a roof or canopy: whoever sits inside is hidden so their body never pokes through.
const SKIM_CLOSED = ["dart", "brick", "bubble"]

static func skim_closed(id:String) -> bool:
	return id in SKIM_CLOSED

static func skim_model(id:String, paint:int = -1) -> Node3D:
	var key = "skim2_%s_%d" % [id, paint]
	var body: int = paint if paint >= 0 else {"drifter": 0xd8c9a8, "dart": 0xd8342e, "brick": 0x6a7a5a, "bubble": 0x5ad0ff, "swoop": 0x2b2f3a, "barge": 0xe8c870}.get(id, 0xd8c9a8)
	var trim: int = {"drifter": 0xb0482a, "dart": 0xf2f2f2, "brick": 0x3a3a32, "bubble": 0xffffff, "swoop": 0xff9a2a, "barge": 0x7a2a6a}.get(id, 0xb0482a)
	var metal := 0x8a9099
	var dark := 0x2a2f38
	var leather := 0x7a4a2a
	var glass := EM | 0x6aa8c8
	var m := {}
	var noz := []         # nozzle centres (voxel coords), engine radius in nozzle_r
	var noz_r := []
	var seat_v := Vector3(0, 6, 16)
	var L := 40
	match id:
		"dart":
			# Dart GT: a long needle-nosed single-seater, canopy, one big turbine on the tail
			L = 52
			var hwf = func(z):
				if z < 6: return 5
				if z < 30: return 6
				return maxi(1, 6 - int((z - 30) * 0.24))
			var ytf = func(z):
				if z < 30: return 6
				return maxi(3, 6 - int((z - 30) * 0.14))
			sk_hull(m, L, hwf, 2, ytf, body, trim, 4)
			# racing stripe down the spine
			for z in L:
				for x in [-1, 0, 1]:
					var t: int = ytf.call(z)
					if m.has(Vector3i(x, t, z)): m[Vector3i(x, t, z)] = trim
			# cockpit tub + canopy
			sk_clear(m, -3, 5, 16, 3, 7, 27)
			sk_box(m, -3, 3, 16, 3, 4, 27, 0x3a2a22)
			sk_seat(m, 0, 4, 17, 2, leather)
			for z in range(19, 30):
				var k = float(z - 19) / 10.0
				var top = 9 - int(absf(k - 0.4) * 5.0)
				for y in range(7, top + 1):
					for x in range(-3, 4):
						if absi(x) == 3 or y == top:
							m[Vector3i(x, y, z)] = glass
			sk_box(m, -3, 6, 18, 3, 7, 18, dark)
			# tail turbine on a pylon, plus two fins
			sk_box(m, -1, 7, 2, 1, 9, 12, dark)
			noz.append(sk_engine(m, 0, 12, -4, 14, 3.4, metal, trim))
			noz_r.append(3.4)
			for sx in [-1, 1]:
				for z in range(0, 7):
					for y in range(7, 7 + (7 - z) / 2 + 2):
						m[Vector3i(sx * 6, y, z)] = trim
			# headlight
			m[Vector3i(0, 4, L - 1)] = EM | 0xffe0a0
			sk_repulsors(m, 4, 4, 44)
			seat_v = Vector3(0, 6, 19)
		"brick":
			# Bulwark Hauler: armoured cab up front, open cargo bed behind, four fan pods
			L = 46
			sk_hull(m, L, func(z): return 9, 2, func(z): return 12 if z > 30 else 8, body, trim, 5)
			# cab: windscreen slit and roof
			sk_clear(m, -7, 6, 32, 7, 11, 40)
			sk_box(m, -7, 3, 32, 7, 5, 40, 0x3a3a32)
			sk_seat(m, -3, 6, 33, 2, leather)
			sk_seat(m, 3, 6, 33, 2, leather)
			for x in range(-8, 9):
				m[Vector3i(x, 10, 42)] = glass
				m[Vector3i(x, 11, 42)] = glass
			sk_box(m, -9, 13, 31, 9, 13, 43, D.shade(body, 0.85))
			for x in range(-9, 10, 3):
				m[Vector3i(x, 14, 37)] = 0x3a3a32
			# cargo bed with crates
			sk_clear(m, -8, 4, 2, 8, 8, 29)
			sk_box(m, -8, 3, 2, 8, 3, 29, 0x4a4a40)
			sk_box(m, -7, 4, 4, -2, 8, 10, 0x8a6a3a)
			sk_box(m, 1, 4, 5, 6, 7, 11, 0x5a6a7a)
			sk_box(m, -6, 4, 16, 0, 6, 22, 0x7a3a3a)
			# rivets
			for z in range(1, L, 4):
				for y in [4, 7]:
					m[Vector3i(-9, y, z)] = 0x9a9a8a
					m[Vector3i(9, y, z)] = 0x9a9a8a
			# four fan pods, the rear pair carry the thrusters
			for sx in [-1, 1]:
				noz.append(sk_engine(m, sx * 11, 4, -3, 8, 2.4, dark, body))
				noz_r.append(2.4)
				sk_engine(m, sx * 11, 4, 36, 44, 2.2, dark, body)
			for x in [-7, 7]:
				m[Vector3i(x, 6, L - 1)] = EM | 0xffe0a0
			sk_repulsors(m, 7, 4, 40)
			seat_v = Vector3(-3, 8, 35)
		"bubble":
			# Bubbletop: a round city runabout under a glass dome, one ducted ring fan at the back
			L = 36
			var hwf2 = func(z):
				var k = (z - 18.0) / 18.0
				return int(round(9.0 * sqrt(maxf(0.0, 1.0 - k * k))))
			sk_hull(m, L, hwf2, 2, func(z): return 6, body, trim, 4)
			sk_clear(m, -6, 6, 9, 6, 6, 25)
			sk_box(m, -6, 4, 9, 6, 5, 25, 0x3a4a5a)
			sk_seat(m, -3, 6, 11, 2, 0xe8e8e8)
			sk_seat(m, 3, 6, 11, 2, 0xe8e8e8)
			# dome
			for z in range(7, 29):
				for y in range(7, 15):
					for x in range(-8, 9):
						var e = Vector3(x / 7.5, (y - 6) / 8.0, (z - 17.5) / 11.0).length()
						if e <= 1.0 and e > 0.86:
							m[Vector3i(x, y, z)] = glass
			for x in range(-7, 8):
				m[Vector3i(x, 7, 7)] = trim
			# ring fan
			noz.append(sk_engine(m, 0, 7, -5, 2, 3.6, trim, body))
			noz_r.append(3.6)
			for x in [-5, 5]:
				m[Vector3i(x, 5, L - 1)] = EM | 0xffe0a0
			sk_repulsors(m, 6, 6, 28)
			seat_v = Vector3(-3, 8, 13)
		"swoop":
			# Swoop Bike: a huge turbine with a saddle and handlebars bolted behind it
			L = 48
			sk_hull(m, L, func(z): return 2 if z < 34 else -1, 3, func(z): return 6, body, trim, 5)
			# engine ahead of the rider
			sk_engine(m, 0, 8, 18, 40, 4.6, body, trim)
			# side exhaust pipes running back from the engine
			for sx in [-1, 1]:
				for z in range(2, 22):
					for y in range(4, 7):
						for x in range(sx * 5 - 1, sx * 5 + 2):
							if Vector2(x - sx * 5, y - 5).length() <= 1.3:
								m[Vector3i(x, y, z)] = metal if z > 4 else dark
				noz.append(Vector3(sx * 5, 5, 2))
				noz_r.append(1.2)
			# saddle and handlebars
			sk_box(m, -2, 7, 6, 2, 8, 16, leather)
			sk_box(m, -2, 9, 6, 2, 10, 7, leather)
			sk_box(m, -6, 12, 17, 6, 12, 17, dark)
			for sx in [-6, 6]:
				sk_box(m, sx, 11, 15, sx, 12, 17, 0x1a1a1a)
			sk_box(m, -1, 10, 16, 1, 12, 17, dark)
			# rear fender
			sk_box(m, -3, 6, 0, 3, 7, 5, trim)
			m[Vector3i(0, 8, 41)] = EM | 0xffe0a0
			sk_repulsors(m, 2, 4, 36)
			seat_v = Vector3(0, 9, 11)
		"barge":
			# Royal Barge: a long gilded deck with a canopy, plush benches and twin big turbines
			L = 70
			var hwf3 = func(z):
				if z < 4: return 8
				if z < 58: return 10
				return maxi(2, 10 - (z - 58))
			sk_hull(m, L, hwf3, 2, func(z): return 5, body, trim, 3)
			sk_box(m, -9, 6, 6, 9, 6, 60, 0x5a2a4a)
			# gilded rail
			for z in range(4, 62):
				var w: int = hwf3.call(z)
				m[Vector3i(-w, 8, z)] = 0xffd27a
				m[Vector3i(w, 8, z)] = 0xffd27a
				if z % 4 == 0:
					m[Vector3i(-w, 7, z)] = 0xc8a040
					m[Vector3i(w, 7, z)] = 0xc8a040
			# canopy on four posts
			for px in [-8, 8]:
				for pz in [30, 52]:
					sk_box(m, px, 7, pz, px, 17, pz, 0xc8a040)
			sk_box(m, -9, 18, 29, 9, 18, 53, trim)
			for z in range(29, 54, 3):
				m[Vector3i(-9, 17, z)] = 0xffd27a
				m[Vector3i(9, 17, z)] = 0xffd27a
			sk_seat(m, -4, 7, 34, 3, 0x8a2a6a)
			sk_seat(m, 4, 7, 34, 3, 0x8a2a6a)
			sk_seat(m, 0, 7, 44, 3, 0x8a2a6a)
			for x in [-6, 6]:
				m[Vector3i(x, 4, L - 1)] = EM | 0xffe0a0
			for sx in [-1, 1]:
				sk_box(m, sx * 8, 5, 4, sx * 10, 8, 14, 0xc8a040)
				noz.append(sk_engine(m, sx * 12, 8, -8, 14, 3.6, body, 0xffd27a))
				noz_r.append(3.6)
			sk_repulsors(m, 8, 6, 60)
			seat_v = Vector3(-4, 9, 36)
		_:
			# Drifter: open two-seat desert runabout, sand paint with a rust stripe, twin outrigger turbines
			L = 42
			var hwf4 = func(z):
				if z < 4: return 6
				if z < 30: return 8
				return maxi(2, 8 - int((z - 30) * 0.55))
			var ytf4 = func(z):
				if z < 30: return 8
				return maxi(4, 8 - int((z - 30) * 0.36))
			sk_hull(m, L, hwf4, 2, ytf4, body, trim, 5)
			# open cockpit tub
			sk_clear(m, -6, 5, 11, 6, 8, 27)
			sk_box(m, -6, 3, 11, 6, 4, 27, 0x5a4a3a)
			sk_seat(m, -3, 5, 13, 2, leather)
			sk_seat(m, 3, 5, 13, 2, leather)
			# dash with dials, steering yoke, raked windscreen in a frame
			sk_box(m, -6, 5, 25, 6, 7, 27, dark)
			for x in [-4, -2, 2]:
				m[Vector3i(x, 7, 25)] = EM | [0x7dff6a, 0xffc23a, 0x6ff0ff][(x + 4) % 3]
			sk_box(m, -4, 8, 24, -2, 8, 24, 0x1a1a1a)
			m[Vector3i(-3, 7, 24)] = 0x1a1a1a
			for i in 3:
				for x in range(-7, 8):
					m[Vector3i(x, 9 + i, 27 - i)] = glass if absi(x) < 7 else dark
			# rear deck: vent grille and a spare-parts box
			for x in range(-5, 6):
				if x % 2 == 0:
					m[Vector3i(x, 8, 3)] = dark
			sk_box(m, -5, 9, 5, -2, 10, 8, D.shade(body, 0.7))
			# side intake scoops
			for sx in [-1, 1]:
				sk_box(m, sx * 8, 5, 18, sx * 9, 7, 22, dark)
			# outrigger turbines on stubby pylons
			for sx in [-1, 1]:
				sk_box(m, sx * 8, 6, 2, sx * 9, 8, 9, metal)
				noz.append(sk_engine(m, sx * 12, 7, -6, 12, 3.0, metal, trim))
				noz_r.append(3.0)
			# headlights
			for x in [-2, 2]:
				m[Vector3i(x, 5, L - 1)] = EM | 0xffe0a0
			sk_repulsors(m, 5, 4, 34)
			seat_v = Vector3(-3, 7, 15)
	var off := Vector3(0, 0, -L / 2.0)
	var meshes: Array
	if cache.has(key):
		meshes = cache[key]
	else:
		meshes = map_mesh(m, SK, off, 0.03)
		cache[key] = meshes
	var g := Node3D.new()
	var body_n = mi(meshes, null)
	body_n.name = "body"
	var shim = Swing.new("ride")
	g.add_child(shim)
	shim.add_child(body_n)
	var thr := []
	for i in noz.size():
		var nv: Vector3 = noz[i]
		var rr: float = noz_r[i]
		# the flame starts in the nozzle's throat and grows backward from there
		var np := Vector3((nv.x + 0.5 + off.x) * SK, (nv.y + 0.5 + off.y) * SK, (nv.z + off.z) * SK + 0.08)
		for layer in 2:
			var f := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var dd: float = (rr * 2.0 - 1.6) * SK * (1.0 if layer == 0 else 0.55)
			bm.size = Vector3(dd, dd, 1.0)
			f.mesh = bm
			f.material_override = glow(0x5ab8ff if layer == 0 else 0xe8faff, 1.8)
			f.position = np
			f.set_meta("z0", np.z)
			f.set_meta("core", layer == 1)
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			body_n.add_child(f)
			thr.append(f)
	g.set_meta("thr", thr)
	g.set_meta("seat", Vector3((seat_v.x + 0.5) * SK, seat_v.y * SK + 0.15, (seat_v.z - 1.0 + off.z) * SK))
	g.set_meta("body", body_n)
	g.set_meta("closed", skim_closed(id))
	return g

## Exhaust length/brightness: k = 0 idle .. 1 full speed, boost = 0..1.
## Outer flame plus a white-hot core, both anchored at the nozzle.
static func skim_thrust(g:Node3D, k:float, boost:float, t:float) -> void:
	for f in g.get_meta("thr"):
		var core: bool = f.get_meta("core", false)
		var L = 0.15 + k * 0.9 + boost * 2.4
		if core:
			L *= 0.6
		L *= 0.85 + sin(t * 40.0 + f.position.x * 9.0 + (2.0 if core else 0.0)) * 0.15
		var w = 1.0 + boost * 0.35 + 0.12 * Swing.intensity * sin(t * TAU * 2.0)
		f.scale = Vector3(w, w, L)
		f.position.z = float(f.get_meta("z0")) - L * 0.5
		if not core:
			f.material_override = glow(0x9fe7ff if boost > 0.4 else 0x5ab8ff, 1.6 + boost * 2.0)
		else:
			f.material_override = glow(0xffffff if boost > 0.4 else 0xe8faff, 2.2 + boost * 2.0)
