extends RefCounted
# Reusable voxel reliefs. A height field describes solid blocks from the
# backing plate to the visible surface. Emit the top and exposed steps only.
const DIM = {
	"pier":Vector2i(15,56),"frieze":Vector2i(48,12),"grille":Vector2i(30,32),
	"gate":Vector2i(60,56),"lift":Vector2i(48,52),"hatch":Vector2i(42,42),"timber":Vector2i(36,48),"screen":Vector2i(48,52),"lintel":Vector2i(48,16),"stall":Vector2i(38,36),
	"garden":Vector2i(46,18),"shingle":Vector2i(32,16),"ashlar":Vector2i(32,32),
	"clock":Vector2i(31,31),"mill":Vector2i(44,44),"lantern":Vector2i(12,25)
}
# Basalt, blue steel, verdigris, bronze, ivory, ochre, amber and foliage.
const INK=[0x192630,0x354451,0x506274,0x718792,0x324f54,0x457878,0x73a09a,0x885338,0xb27a46,0xd7a65e,0xffdf9d,0xb4a492,0xebd5ae,0x41452d,0x567041,0x87a550,0xbc5332,0x633c34,0x95664a]
static var meshes := {}
var groups := {}

# Packed integer: colour index in the low byte, relief depth in the high byte.
static func tile(kind:String,x:int,y:int,w:int,h:int) -> int:
	var a:=mini(x,w-1-x)
	var b:=mini(y,h-1-y)
	var u:=absi(x-(w>>1))
	var v:=absi(y-(h>>1))
	var r:=floori(sqrt(float(u*u+v*v)))
	var noise:=D.ih(33,x,y,9)
	match kind:
		"pier":
			if b<7: return 256*(7-b%4)+[1,8,11,7,2,9,0][b]
			if b<13 and absi(b-9)+u<=4: return 1536+(10 if absi(b-9)+u<2 else 8)
			if y%14==0: return 1288
			return 256*[3,4,5,3,2,3,4,5][a]+[1,11,12,7,0,4,5,8][a]
		"frieze":
			if b<=1:return 1024+(9 if b else 7)
			var d:=absi((x%12)-6)+b
			if d==6 or d==7:return 1032
			if b>=4 and x%12 in [5,6,7]:return 1290
			return 512+(5 if d<6 else 0)
		"grille":
			if a<4 or b<3: return 256*(4-mini(a,b))+[2,8,11,1][mini(a,b)]
			if x in [6,23] or y in [4,27]: return 1027
			if y%4==1:return 1026
			return 256+(1 if y%4 else 0)
		"lift":
			if a<4 or b<4:return 256*(6-mini(a,b))+[1,3,9,0][mini(a,b)]
			if y>40:
				if y==45 and u<10:return 1033
				return 768 if x%3 else 770
			if u<2 or y==40:return 1024
			if a<8:return 1283 if y%7 else 1288
			if v<4 and a<11:return 1033
			if a<12 or y<11:return 514 if (x+y)%6<3 else 513
			return 768+(6 if y>36 else (5 if x%5 else 4))
		"hatch":
			if r>20:return 512+(8 if a==b and a<5 else 2)
			if r>=16:return 256*(r-13)+[8,1,3,11,2][r-16]
			if r>13:return 768+(9 if (x+y)%6<3 else 0)
			if r<6:return 1024+(10 if r<3 else 7)
			if u<2 or v<2 or u==v:return 1025
			return 512+(2 if y%4 else 1)
		"timber":
			if a<3 or b<3:return 256*(6-mini(a,b))+[17,8,18][mini(a,b)]
			if y in [6,7,21,22,38,39]:return 1024+(9 if a==5 else 1)
			if absi(y-31)+u<7:return 1024+(8 if absi(y-31)+u>4 else (10 if x%4 else 1))
			if x in [8,9,10] and y>13 and y<20:return 1288
			if y<21 and x==y*2-6:return 1031
			return 512+([17,18,18,7][x%4] if noise>0.14 else 17)
		"screen":
			if a<3 or b<3 or u<2:return 1024+(8 if a==1 else 1)
			if y<13 or y>42:return 768+(7 if x%4 else 8)
			if y%8==1 or a%6==0:return 1031
			return 512+(11 if (x+y)%12<5 else 12)
		"gate":
			# Recessed folded doors with a stepped arch and an inset fanlight.
			if a<5: return 256*(6-a%3)+[7,9,12,8,1][a]
			var arch:=33+roundi(sqrt(maxf(0.0,23*23-u*u))*0.76)
			if y>arch+3: return 768+(8 if (x+y)%6==0 else 5)
			if y>=arch: return 256*(5+y-arch)+[8,12,9,7][y-arch]
			if y>34:return 512+(1 if x%6==0 or y==36 or y==42 else (6 if (x+2*y)%17<4 else 4))
			if y==34 or y==1:return 1288
			if u<2 or u>20 or y<4:return 1025
			if u==4 and y in range(13,24):return 1545
			if y in [8,26,31] or u in [7,18]:return 1031
			if y<8:return 770 if x%3 else 769
			return 512+([4,5,4,1][a%4] if y>26 else (2 if x%5==0 else 1))
		"lintel":
			if b<2:return 1024+(11 if b else 7)
			var k:=absi(x%16-8)
			if k+b in [7,8]:return 1289
			if b>5 and k in [4,5]:return 1034
			if y<5 and x%4<2:return 1292
			return 512+(17 if k+b>8 else 4)
		"stall":
			if a<3 or b<3:return 256*(6-mini(a,b))+[7,8,11][mini(a,b)]
			if a in [5,14] or y in [6,23,30]:return 1025
			if y<6:return 519
			if y<23 and (x+3*y)%17<3:return 771
			return 512+(6 if y>23 else 4)
		"garden":
			if y<6:return 256*(5+y%3)+[0,7,17,18,7,9][y]
			if y>8+roundi(4*sin(0.57*x)+4*noise):return 0
			return 256*(4+int(noise*5))+(16 if noise>0.94 else 13+int(noise*3))
		"shingle":
			var k:=(x+4*(y>>2))%8
			if k==0:return 273
			return 256*(5-y%4)+(8 if y%4==0 else (17 if k==1 else 18))
		"ashlar":
			var k:=(x+4*(y>>2))%8
			if y%4==0 or k==0:return 258
			return 256*(2+int(2*D.ih(77,(x+4*(y>>2))>>3,y>>2,0)))+(11 if k<7 else 3)
		"clock":
			if r>15:return 0
			if r>11:return 256*(18-r)+[8,9,7,1][r-12]
			if r<3:return 1545
			if r==9 or u+v==8 or u+v==7:return 1033
			if u*v==0:return 774
			return 512+(5 if r<7 else 0)
		"mill":
			if a<3 or b<3:return 1024+(8 if a==1 or b==1 else 2)
			if r>17:return 512+(9 if a==b and a<6 else 1)
			if r>14:return 1024+(7 if r==17 else 3)
			if r<=4:return 1536+(8 if r==4 else 2)
			var blade:=sin(atan2(float(y-22),float(x-22))*8.0+0.19*r)
			return 1026 if blade>0.1 else 256
		"lantern":
			if a<1 or b<4:return 256*(4+b%2)+(8 if b%2 else 1)
			if a==1 or y%5==0:return 1028
			return 1280+(10 if a>2 else 9)
	return 0

static func bake(kind:String) -> ArrayMesh:
	var dim:Vector2i=DIM[kind]
	var nx:=dim.x
	var ny:=dim.y
	var grid:=PackedInt32Array()
	grid.resize(nx*ny)
	for y in ny:
		for x in nx:grid[x+nx*y]=tile(kind,x,y,nx,ny)
	var acc:=Vox.Acc.new()
	var step:=Vector3(1.0/nx,1.0/ny,0.1)
	var lods:={}
	var arr:=[]
	arr.resize(Mesh.ARRAY_MAX)
	for stride in [1,4,12]:
		var first:int=acc.v.size()
		for y in range(0,ny,stride):
			for x in range(0,nx,stride):
				var i:int=x+nx*y
				var code:=grid[i]
				if stride>1:code=grid[mini(nx-1,x+(stride>>1))+nx*mini(ny-1,y+(stride>>1))]
				if code==0:continue
				var height:=code>>8
				var p:=Vector3(x,y,0)*step
				var size:=Vector3(mini(nx-x,stride),mini(ny-y,stride),height)*step
				var tint:=D.col(INK[code&255])
				var k:=0.88+0.21*D.ih(346,x,y,6)
				var c:=Color(tint.r*k,tint.g*k,tint.b*k)
				Vox.quad(acc,4,p,size,c)
				if stride!=1:continue
				for face in 4:
					var offset:Vector3i=Vox.FD[face]
					var ax:=x+offset.x
					var ay:=y+offset.y
					var base:=0 if ax<0 or ay<0 or ax>=nx or ay>=ny else grid[ax+nx*ay]>>8
					if base>=height:continue
					var inset:=Vector3(0,0,base*step.z)
					Vox.quad(acc,face,p+inset,size-inset,c.darkened(0.19 if face!=2 else 0.06))
		var ids:=PackedInt32Array()
		for i in range(first,acc.v.size(),4):ids.append_array([i,i+1,i+2,i,i+2,i+3])
		if stride==1:arr[Mesh.ARRAY_INDEX]=ids
		else:lods[0.019 if stride==4 else 0.079]=ids
	arr[Mesh.ARRAY_VERTEX]=acc.v
	arr[Mesh.ARRAY_COLOR]=acc.c
	arr[Mesh.ARRAY_NORMAL]=acc.n
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr,[],lods)
	return mesh

func stamp(parent:Node3D,kind:String,placement:Transform3D) -> void:
	var p:=placement.origin
	var key:=Vector3i(floori(p.x/67),floori(p.y/48),floori(p.z/67))
	if not groups.has(parent):groups[parent]={}
	var region:Dictionary=groups[parent]
	if not region.has(key):region[key]={}
	if not region[key].has(kind):region[key][kind]=[]
	region[key][kind].append(placement)

func flush() -> void:
	for parent in groups:
		for cell in groups[parent].values():
			for kind in cell:
				if not meshes.has(kind):meshes[kind]=bake(kind)
				var mm:=MultiMesh.new()
				mm.transform_format=MultiMesh.TRANSFORM_3D
				mm.mesh=meshes[kind]
				mm.instance_count=cell[kind].size()
				for i in mm.instance_count:mm.set_instance_transform(i,cell[kind][i])
				var node:=MultiMeshInstance3D.new()
				node.multimesh=mm
				node.material_override=Vox.ML
				node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				parent.add_child(node)
	groups.clear()
