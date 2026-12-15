extends RefCounted

# Small facade elements live in the same spatial batch as the structure.
# Only the full-depth supports participate in the walking/flight collision raster.
var batch
var emit
var design: int
var wall: int
var dark: int
var rim: int
var trim: int
var pane: int
var wood: int
var fabric: int
var night: int
var plaster: int
var relief
var parent: Node3D

func stamp(kind:String,x:float,y:float,w:float,h:float,z:float,depth:float) -> void:
	if w<=0.02 or h<=0.02:return
	var right:=Vector3.UP.cross(out)
	var start:=origin+along*x+out*z+Vector3.UP*y-right*w*0.5
	relief.stamp(parent,kind,batch.xf*Transform3D(Basis(right*w,Vector3.UP*h,out*depth),start))

func frontage(st:String,w:float,d:float,z:float,lift:float,height:float,span:float) -> void:
	frame(0,Vector3(0,lift,z),0,0)
	var home:=height<3.0
	var factory:=st=="works"
	var center:float=-w*0.2 if factory else 0.0
	var gw:=minf(2.76,span*0.93)
	if home:gw=minf(1.65,gw)
	if st=="igloo":gw=1.48
	var gh:=height*0.864
	var depth:=0.38 if not home else 0.18
	if st=="zig":depth=0.15
	if st=="igloo":depth=0.08
	rail(center-gw/2,0.08,gw,gh,-0.58,0.58+depth,dark)
	var portal: String={"works":"lift","bunker":"hatch","hab":"screen","dome":"hatch","hut":"timber","adobe":"timber","stilt":"timber","igloo":"hatch","zig":"screen","slab":"lift","spire":"screen"}.get(st,"gate")
	if design in [1,6,8] and not home and not factory:portal="lift" if portal!="lift" else "gate"
	stamp(portal,center,0.09,gw,gh,depth,0.28)
	for sign_x in [-1,1]:
		var x:float=center+sign_x*(gw*0.5+0.23)
		rail(x-0.22,0.02,0.44,gh+0.14,-0.64,0.72+depth,rim)
		stamp("pier",x,0.08,0.48,gh+0.09,depth+0.08,0.24)
		stamp("lantern",x,gh*0.55,0.24 if home else 0.31,gh*0.235,depth+0.21,0.24)
		if not home and not factory:
			var px:float=(span+gw*0.5+0.44)*0.5*sign_x
			var sw:=span-gw*0.5-0.62
			rail(px-sw/2,0.09,sw,gh,-1.55,1.77,rim)
			stamp("stall" if st!="dome" else "grille",px,0.38,sw,gh-0.34,0.23,0.26)
			stamp("garden",px,0.19,sw,0.73,0.35,0.43)
	var width:=gw+0.98
	rail(center-width/2,gh,width,height-gh+0.07,-0.39,0.61+depth,wood)
	stamp("lintel",center,gh+0.03,width,height-gh+0.09,depth+0.22,0.25)
	if not home:
		stamp("mill" if factory else ("clock" if design%2==0 else "lantern"),center,height-0.13,1.11 if factory or design%2==0 else 0.54,1.11,1.54,0.37)
		rail(center-0.43,height,0.86,0.72,-0.28,1.84,trim)
	if factory:
		stamp("mill",center,4.96,1.82,1.82,0.1,0.35)
		for dir in [-1,1]:stamp("grille",center+dir*2.17,4.96,2.22,1.83,0.02,0.28)
	if home:
		for dir in [-1,1]:
			stamp("shingle" if st=="hut" or st=="stilt" else "frieze",dir*span*0.5,height+0.02,span,0.32,0.89,0.19)

func belt(r:float,y:float,h:float,kind:String,segments:int) -> void:
	for j in segments:
		var a:=TAU*j/segments
		out=Vector3(cos(a),0,sin(a))
		along=Vector3.UP.cross(out)
		origin=out*r
		stamp(kind,0,y,2*r*tan(PI/segments),h,-0.067,0.37)

func roof_detail(st:String,p:Vector3,rad:float) -> void:
	if st in ["spire","tower","hut","dome","igloo"]:return
	for side in 4:
		frame(side,p,rad*2,rad*0.91)
		stamp("grille",0,0.12,rad*(1.56 if side<2 else 0.77),0.7,0.0,0.16)


func _init(a, lights, index:int, tint:int, accent:int, light:int) -> void:
	batch=a
	emit=lights
	design=index
	wall=tint
	dark=mix(0x172732,tint,0.13)
	rim=mix(0x3c4851,tint,0.27)
	trim=mix(0xce9755,accent,0.27)
	plaster=mix(0xffedc8,tint,0.54)
	wood=mix(0x674332,tint,0.19)
	pane=[0x2c4858,0x325459,0x314756,0x3a5362,0x44545b][index%5]
	fabric=[0x3e6869,0x956141,0x365373,0x864536,0x657b65,0x365f75,0x74423d,0x47656d,0x97593c,0x4c6257][index]
	night=D.shade(light,0.54)

func mix(a:int,b:int,k:float) -> int:
	return D.col(a).lerp(D.col(b),k).to_rgba32()>>8

func part(p:Vector3,size:Vector3,tint:int) -> void:
	Vox.box(batch,p,size,tint,true)

# A panel cut into a solid wall needs only its visible face, including the glass.
# This avoids emitting five hidden faces per pane and leaves the sill in relief.
var along: Vector3
var out: Vector3
var origin: Vector3
var face: int
var absout: Vector3
func frame(side:int,center:Vector3,w:float,d:float) -> void:
	along=Vector3.RIGHT if side<2 else Vector3.BACK
	out=(Vector3.BACK if side<2 else Vector3.RIGHT)*(-1.0 if side%2==0 else 1.0)
	absout=out.abs()
	origin=center+out*(d/2 if side<2 else w/2)
	face=[5,4,1,0][side]

func panel(x:float,y:float,width:float,height:float,depth:float,tint:int,lit:bool=false) -> void:
	var color:=D.col(tint)
	Vox.quad(emit if lit else batch,face,origin+along*x+Vector3.UP*y+out*depth,along*width+Vector3.UP*height,color)

func rail(x:float,y:float,width:float,height:float,depth:float,span:float,tint:int) -> void:
	var p:=origin+along*x+Vector3.UP*y+out*depth+out.min(Vector3.ZERO)*span
	part(p,along*width+Vector3.UP*height+absout*span,tint)

func windows(x0:float,z0:float,w:float,d:float,y0:float,h:float,density:float,seed_i:int) -> void:
	var save:bool=batch.record_solids
	batch.record_solids=false
	var center:=Vector3(x0+w/2,y0,z0+d/2)
	var cut := minf(w,d)*0.22
	var levels:=maxi(1,roundi(h/(3.15+0.2*(design%4))))
	var pitch:=h/levels
	for side in 4:
		frame(side,center,w,d)
		var span:float=(w if side<2 else d)
		var reach:=span-2*cut
		if reach<1.3 or h<1.3: continue
		var bays:=maxi(1,roundi(reach/[2.35,2.72,3.2,2.09,3.55][design%5]))
		var bay:=reach/bays
		var left:=-reach*0.5
		# Bay-sized reliefs use the same small exposed voxel faces as characters.
		for floor_id in levels:
			var base:=floor_id*pitch
			for j in bays:
				var mid:=left+(j+0.5)*bay
				stamp("frieze" if (floor_id+design)%2 else "lintel",mid,base+0.066,bay-0.024,pitch*0.137,0.49 if floor_id>0 and (floor_id+design+side)%3==0 else 0.23,0.21)
				if (floor_id+design+side+j)%5==0:
					stamp("garden",mid,base+pitch*0.17,bay-0.17,0.71,0.296,0.42)
				elif (floor_id+j+design)%7==0:
					stamp("grille",mid,base+pitch*0.23,bay-0.31,pitch*0.43,0.11,0.19)
			for sign_x in [-1,1]:
				var column_x:float=sign_x*(reach*0.5+cut*0.25)
				stamp("pier",column_x,base,cut*0.43,pitch,-cut/2+0.24,0.34)
				if cut>1.33:
					stamp("ashlar",sign_x*(reach/2+cut*0.755),base,cut*0.49,pitch,-cut+0.003,0.26)
			if floor_id%3==1:
				stamp("clock",left,base+pitch*0.55,0.81,0.81,0.29,0.24)
		# Full-height backing strips between the stepped stone reveals.
		panel(left,0.07,reach,h-0.14,0.023,rim)
		for j in bays+1:
			var x:=left+j*bay
			rail(x-0.077,0.055,0.154,h-0.11,0.008,0.205,plaster if design%3==1 else dark)
			if j==0 or j==bays or (design%3==2 and j%2==0):
				rail(x-0.036,0.1,0.072,h-0.2,0.21,0.088,trim)
		for level in levels:
			var y:=level*pitch
			var bottom:=y+pitch*0.21
			var ht:=pitch*(0.62 if design in [0,3,4,8] else 0.49)
			var close:=y+y0<12
			var projecting:=level>0 and (level+design+side)%3==0
			var band:float=0.49 if projecting else 0.23
			rail(left-0.13,y+0.06,reach+0.26,pitch*0.11,0.002,band,fabric if (level+design)%3==0 else wall)
			panel(left,y+pitch*0.15,reach,pitch*0.042,0.065,trim)
			for j in bays:
				var x:=left+j*bay
				var lit:=D.ih(seed_i,level,j,side)<density*0.47
				var width:=bay-0.27
				var glass:=night if lit else (pane if (j+level+design)%4 else 0x213846)
				panel(x+0.135,bottom,width,ht,0.07,glass,lit)
				panel(x+0.135,bottom+ht*0.66,width,ht*0.07,0.089,dark)
				if close or design%2==0:
					panel(x+bay*0.48,bottom,0.075,ht,0.101,dark)
				if close:
					rail(x+0.059,bottom-0.114,bay-0.118,0.115,0.042,0.285,plaster)
					panel(x+0.161,bottom+ht*0.77,width*0.36,ht*0.14,0.095,0x668089)
					if j%2==0:
						for k in 3: panel(x+0.18,bottom+ht+0.083+k*0.079,width-0.09,0.039,0.053,dark)
			if projecting or (close and level>0):
				rail(left,y+0.38,reach,0.073,band,0.071,trim)
				for j in bays+1:
					rail(left+j*bay-0.037,y+0.13,0.074,0.3,band-0.043,0.104,rim)
		# Corners sit on the two stepped returns of the faceted core.
		for s in [-1,1]:
			var xx:float=s*(reach*0.5+cut*0.25)
			rail(xx-0.124,0.07,0.248,h-0.14,-cut/2-0.025,0.21,fabric)
			rail(xx-0.041,0.12,0.082,h-0.24,-cut/2+0.18,0.074,trim)
			for row in mini(4,levels):
				var y:float=row*pitch+0.24
				rail(xx-cut*0.22,y,cut*0.44,0.13,-cut/2-0.035,0.34,plaster)
		rail(left-0.16,h-0.19,reach+0.32,0.19,0,0.32,dark)
	batch.record_solids=save

func terraces(w:float,d:float,h:float,col:int,base:float) -> void:
	# Silhouette changes on each tier of the ziggurat, including its back.
	for side in 4:
		frame(side,Vector3.UP*base,w,d)
		var span:=0.58*(w if side<2 else d)
		for sign_x in [-1,1]:
			stamp("pier",sign_x*(span*0.5-0.15),0.1,0.62,h-0.2,0.11,0.27)
		for sign_x in [-1,1]:
			var at:float=sign_x*(span/2+minf(w,d)*0.046)
			stamp("pier",at,0,minf(w,d)*0.105,h,-minf(w,d)*0.11,0.39)
		for j in 4:
			stamp("lintel",span*(j*0.25-0.375),h*0.73,span/4,h*0.24,0.34,0.25)
		rail(-span/2,0.14,span,0.22,0.0,0.29,dark)
		panel(-span/2,0.39,span,0.63*h,0.021,pane)
		var n:=maxi(2,ceili(span/1.36))
		for j in n+1:
			rail(-span/2+j*span/n-0.059,0.29,0.118,0.7*h,0.01,0.134,col)
		rail(-span/2,h-0.38,span,0.19,0.014,0.33,trim)
		rail(-span/2,h-0.19,span,0.19,0.012,0.28,fabric)

func drum(point:Vector3,r:float,h:float,tint:int,n:int=9) -> void:
	for i in n:
		var z:=((i+0.5)*2/n-1)*r
		var half_width:=sqrt(maxf(0,r*r-z*z))
		part(point+Vector3(-half_width,0,z-r/n),Vector3(2*half_width,h,2*r/n),tint)

func banded_round(r:float,h:float,ice:bool=false) -> void:
	var count:=16 if r>5 else 12
	var top:=minf(h-0.45,3.12)
	for j in count:
		var dir:=Vector3(cos(TAU*j/count),0,sin(TAU*j/count))
		for i in 3:
			var y:=0.22 if i==0 else (top if i==1 else h-0.29)
			var rad:=r if not ice else r*pow(0.86,floorf(y/0.9))
			var p:=dir*rad
			part(p+Vector3(-0.22,y,-0.22),Vector3(0.44,0.19,0.44),trim if j%3==0 else rim)
		if j==count*3/4: continue
		out=dir
		origin=dir*(r*0.84 if ice else r)
		along=Vector3.UP.cross(out)
		stamp("pier",0,0.39,0.91 if r>5 else 0.58,top-0.43,0.08,0.38)
		if not ice:
			stamp("frieze",0,top-0.06,TAU*r/count,0.52,-0.052,0.47)
			if h>5:
				for k in maxi(1,roundi((h-3.7)/2.86)):
					var pitch:float=(h-3.7)/maxi(1,roundi((h-3.7)/2.86))
					stamp("stall",0,3.7+k*pitch,TAU*r/count*0.84,pitch-0.08,-0.08,0.38)
		var pos:=dir*(r*0.84 if ice else r)
		var height:=minf(1.53,top-1.26)
		part(pos+Vector3(-0.28,1,-0.28),Vector3(0.56,height,0.56),rim)
		part(pos+dir*0.106+Vector3(-0.19,1.17,-0.19),Vector3(0.38,height-0.32,0.38),pane if j%4 else 0xb88350)
		part(pos+Vector3(-0.37,0.81,-0.37),Vector3(0.74,0.19,0.74),plaster)
		if h>4.3 and not ice:
			part(pos+Vector3(-0.13,top,-0.13),Vector3(0.26,h-top,0.26),fabric)
			for k in 3:
				part(pos+Vector3(-0.245,h-0.42-k*0.182,-0.245),Vector3(0.49,0.116,0.49),trim if k==1 else dark)

func works(w:float,d:float) -> void:
	for idx in 2:
		var center:=Vector3(w*0.25,0,d*(0.25 if idx else -0.2))
		var r:=minf(3.0 if idx else 3.5,d*(0.18 if idx else 0.2))
		var h:=7.0 if idx else 9.0
		for i in 4:
			drum(center+Vector3.UP*(0.27+i*(h-0.59)/3),r+0.13,0.23,trim if i==2 else dark,12)
		for i in 5:
			drum(center+Vector3.UP*(h+i*0.25),r*(0.9-0.143*i),0.25,rim if i!=3 else trim)
		for i in 9:
			var p:=center+Vector3(cos(i*TAU/9)*r,0,sin(i*TAU/9)*r)
			out=(p-center).normalized()
			along=Vector3.UP.cross(out)
			origin=p
			for j in 3:
				var hh:=(h-0.59)/3
				stamp("mill" if (j+i)%4==1 else "grille",0,0.49+j*hh,r*0.56,hh-0.26,-0.064,0.31)
			part(p-Vector3(0.088,0,0.088),Vector3(0.176,h,0.176),dark)
		for j in 2:
			part(center+Vector3(r+0.13,0.15,-0.43+j*0.77),Vector3(0.11,h+0.83,0.11),trim)
		for j in int(h/0.41):
			part(center+Vector3(r+0.14,0.41+j*0.41,-0.43),Vector3(0.095,0.085,0.86),dark)
	for i in 9:
		part(Vector3(-w/2+0.82,0.27+2.06*i,d/2-3.18),Vector3(1.96,0.26,1.96),trim if i%3 else rim)
	part(Vector3(w*0.26,6.72,d*0.32),Vector3(0.164,2.98,0.164),trim)
	for i in 4:
		part(Vector3(-w*0.42+i*0.36,7.12,d*0.32),Vector3(0.155,2.51,0.146),dark)
		part(Vector3(-w*0.42+i*0.36,9.58,d*0.32),Vector3(w*0.68-i*0.36,0.164,0.164),trim if i%2 else rim)
	for side in [1,2]:
		frame(side,Vector3(-0.2*w,0,0),0.6*w,d)
		var span:=0.52*(0.6*w if side==1 else d)
		for j in 4:
			var x:float = -span/2+j*span/4
			rail(x,0.34,span/4-0.14,5.68,0.01,0.16,rim)
			for k in 9:
				panel(x+0.13,0.78+0.54*k,span/4-0.4,0.31,0.191,pane if k>4 else dark)
			stamp("mill" if j%2 else "grille",x+span/8-0.07,0.57,span/4-0.21,1.85,0.19,0.32)
			stamp("frieze",x+span/8-0.07,4.87,span/4-0.16,0.46,0.21,0.24)
			rail(x,5.41,span/4-0.14,0.13,0.17,0.129,trim)

func cottage(w:float,d:float,h:float,lift:float,fort:bool) -> void:
	for side in 4:
		frame(side,Vector3(0,lift,0),w,d)
		var span:=0.52*(w if side<2 else d)
		var length:=minf(1.4,span*0.32)
		for j in 3:
			stamp("shingle" if lift>0 else "lintel",span*(j-1)/3,h-0.56,span/3,0.51,0.266,0.19)
		if side!=0:
			stamp("mill" if fort else "clock",0,1.25,1.17,1.17,0.09,0.26)
		for dir in [-1,1]:
			var x:float=dir*(span/2-length/2)
			if side!=0 or absf(x)>1.7:
				rail(x-length/2,1.13,length,1.42,0,0.098,dark)
				panel(x-length/2+0.11,1.28,length-0.22,1.12,0.11,pane if side%2 else 0xa98550)
				for line in 3:
					rail(x-length/2+line*length/2-0.047,1.13,0.094,1.45,0.111,0.101,wood)
				for y in [1.07,2.57]:
					rail(x-length/2-0.13,y,length+0.26,0.12,0.04,0.31,trim)
				if fort:
					for j in 4: rail(x-length/2,1.4+j*0.23,length,0.067,0.14,0.11,rim)
				else:
					stamp("garden",x,0.86,length+0.2,0.51,0.36,0.32)
			var end:float=dir*(span/2+0.07)
			var cut:=minf(w,d)*0.22
			var px:float=dir*((w if side<2 else d)*0.5-cut*0.75)
			stamp("ashlar",px,0.18,cut*0.49,h-0.21,-0.5*cut,0.22)
			stamp("pier",end,0.17,0.39,h-0.33,0.23,0.21)
			rail(end-0.112,0.14,0.224,h-0.19,0,0.218,dark if fort else wood)
		for y in [0.23,h-0.49]:
			rail(-span/2-0.21,y,span+0.42,0.19,0.01,0.26,rim if fort else wood)
		if lift>0:
			for j in 6:
				var x:float=span*(j/5.0-0.5)
				if side==0 and absf(x)<0.95: continue
				rail(x-0.055,0,0.11,0.84,0.79,0.116,wood)
			for sign_x in [-1,1]:
				var length2 := span/2-0.83 if side==0 else span/2
				rail(-span/2 if sign_x<0 else span/2-length2,0.82,length2,0.13,0.77,0.15,trim)
	if lift>0:
		for side in [-1,1]:
			for edge in [-1,1]:
				var x:float=side*(w*0.5+0.4)
				var z:float=edge*(d*0.5+0.4)
				for j in 3:
					part(Vector3(x-0.43,0.28+1.15*j,z-0.43),Vector3(0.86,0.2,0.86),dark)
				for j in 6:
					part(Vector3(x-side*j*0.19-0.18,1.76+j*0.204,z-0.18),Vector3(0.36,0.25,0.36),wood)
