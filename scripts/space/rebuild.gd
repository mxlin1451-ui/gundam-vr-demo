extends SceneTree
## Offline construction only. F6 loads the packed layout, with no generation at runtime.
const SHELL := Color(.42,.50,.59)
const PEARL := Color(.76,.81,.83)
const DARK := Color(.075,.099,.145)
const FRAME := Color(.16,.21,.28)
const RED := Color(.65,.19,.087)
const GOLD := Color(.84,.45,.09)
const ICE := Color(.16,.8,1.0)
const AMBER := Color(1.0,.31,.055)
const I := Basis.IDENTITY
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
var arena := Node3D.new()
var rng := RandomNumberGenerator.new()
var batches := {}
var cube := BoxMesh.new()
var glow := BoxMesh.new()
var metal := ShaderMaterial.new()
var stone := ShaderMaterial.new()
var rocks: Array[ArrayMesh] = []
var boxes := 0
var solid_count := 0

func node(parent: Node, child: Node3D, title: String, pos := Vector3.ZERO, b := I) -> Node3D:
	parent.add_child(child)
	child.name = title
	child.owner = arena
	child.transform = Transform3D(b,pos)
	return child

func poly(parent: Node3D, mesh: Mesh, pos: Vector3, axes: Basis, tint: Color) -> void:
	if not batches.has(parent):
		batches[parent] = {}
	if not batches[parent].has(mesh):
		batches[parent][mesh] = []
	batches[parent][mesh].append([Transform3D(axes,pos),tint])

func flush() -> void:
	for parent in batches:
		for model in batches[parent]:
			var items: Array = batches[parent][model]
			var mm := MultiMesh.new()
			mm.mesh = model
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.instance_count = items.size()
			for i in items.size():
				mm.set_instance_transform(i,items[i][0])
				mm.set_instance_color(i,items[i][1])
			var vis := MultiMeshInstance3D.new()
			vis.multimesh = mm
			var title := "Plating" if model == cube else "RunningLights" if model == glow else "Basalt"
			if model == glow or parent.name.begins_with("Dust"):
				vis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if parent.name.begins_with("Dust"):
				vis.visibility_range_end = 2100.0
				vis.visibility_range_end_margin = 100.0
			node(parent,vis,title+"_"+str(items.size())+"_"+str(parent.get_child_count()))

func collision(parent: Node3D, pos: Vector3, basis: Basis, shape: Shape3D) -> void:
	var col := CollisionShape3D.new()
	col.shape = shape
	solid_count += 1
	node(parent,col,"Hull_%03d"%solid_count,pos,basis)

func block(parent: Node3D, pos: Vector3, size: Vector3, tint: Color, b := I, solid := false, lit := false) -> void:
	poly(parent,glow if lit else cube,pos,b.scaled_local(size),tint)
	boxes += 1
	if solid:
		var box := BoxShape3D.new()
		box.size = size
		collision(parent,pos,b,box)

func bar(parent: Node3D, a: Vector3, b: Vector3, width: float, tint: Color, lit:=false) -> void:
	var dir := (b-a).normalized()
	var basis := Basis.looking_at(dir, Y if absf(dir.y)<.95 else X)
	block(parent,(a+b)*.5,Vector3(width,width,a.distance_to(b)),tint,basis,false,lit)

func lamp(parent: Node3D, p: Vector3, size: Vector3, c: Color, b:=I) -> void:
	block(parent,p,size,c,b,false,true)

func rr(lo:float,hi:float) -> float:
	return rng.randf_range(lo,hi)

func sky_setup() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/shader/orbit.gdshader")
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(.5,.63,.82)
	env.ambient_light_energy = .65
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var world := WorldEnvironment.new()
	arena.add_child(world)
	world.owner = arena
	world.environment = env
	world.name = "Penumbra"
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1,.887,.736)
	sun.light_energy = 1.56
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 220
	node(arena,sun,"Soleil",Vector3.ZERO,Basis.looking_at(Vector3(-.64,-.46,-.62).normalized()))
	metal.shader = load("res://scripts/shader/plating.gdshader")
	cube.material = metal
	var emissive := StandardMaterial3D.new()
	emissive.vertex_color_use_as_albedo = true
	emissive.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	emissive.emission_enabled = true
	emissive.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	emissive.emission = Color.WHITE
	emissive.emission_energy_multiplier = 2.3
	glow.material = emissive
	stone.shader = load("res://scripts/shader/basalt.gdshader")

func mast(p:Node3D, at:Vector3, h:float, b:=I) -> void:
	for s: int in [-1,1]:
		bar(p,at+b*X*6*s,at+b*(Y*h+X*1.5*s),1.65,PEARL)
	for i in 6:
		var w := (6.0-i*.7)*(1 if i%2 else -1)
		bar(p,at+b*(Y*h*i/6.0+X*w),at+b*(Y*h*(i+1)/6.0-X*w*.8),1.2,RED)
	block(p,at+b*Y*h,Vector3(9,3,6),DARK,b)
	lamp(p,at+b*Y*(h+2.5),Vector3(3,3,3),AMBER,b)

func hull(core:Node3D, side:int) -> void:
	var p := node(core,StaticBody3D.new(),"Spine_East" if side==1 else "Spine_West",X*side*255)
	# Four open ends, plus pairs of opposing lateral and vertical doors.
	for k in 8:
		var b := Basis(X,k*PI/4.0)
		var outer := b*Y
		var span := 84. if k%2==0 else 83.
		for i in 6:
			if (k%2==0 and i in [2,3]):
				continue
			var x := side*(-162.5+i*65.)
			var mid := X*x+outer*103
			block(p,mid,Vector3(65,20,span),FRAME,b,true)
			block(p,mid-outer*10.3,Vector3(61,1,span-8),FRAME,b)
			for n: int in [-1,1]:
				var offset := b*Z*n
				lamp(p,mid-outer*11+offset*32,Vector3(47,.9,1.35),ICE if i!=0 else AMBER,b)
				block(p,mid+outer*11+offset*37,Vector3(63,5,4),DARK,b)
				for j in 3:
					var c := PEARL if (i+j+k)%4<2 else SHELL
					if i==1 and k!=0 or i==5 and j==2:c=RED
					var at := mid+outer*12+X*(j-1)*20+offset*18
					block(p,at,Vector3(19.3,rr(4,9),34),c,b)
					if j==0 or i%2:
						block(p,at+outer*5,Vector3(13,2,7),FRAME,b)
						for q in 4:
							block(p,at+outer*6+offset*(q-1.5)*1.55,Vector3(11,.7,.72),DARK,b)
			# armoured sectional ribs and inlaid guidance lights
			var foot := mid-X*side*28
			block(p,foot,Vector3(6,34,span+2),DARK,b)
			block(p,foot+outer*16,Vector3(5.6,4,span),SHELL,b)
			for j: int in [-1,1]:
				lamp(p,foot+outer*18.3+b*Z*j*24,Vector3(3,1.2,19),AMBER if i in [0,5] else ICE,b)
			if i==0:
				for j in 6:
					var seam := foot+b*Z*(j-2.5)*12
					var length := rr(9,29)
					block(p,seam-X*side*length*.5,Vector3(length,rr(4,17),rr(4,11)),[DARK,SHELL,RED][j%3],b*Basis(Z,rr(-.18,.18)))
					lamp(p,seam-X*side*(length+.45),Vector3(1.1,2,4),AMBER,b)
		if k%2==0:
			for z: int in [-1,1]:
				block(p,outer*105+b*Z*z*43,Vector3(132,25,9),RED,b,true)
				lamp(p,outer*118+b*Z*z*43,Vector3(103,2,3),AMBER,b)
	# Multiple deck bridge set back from the open bay.
	for j in 2:
		var fill := OmniLight3D.new()
		fill.light_color = Color(.33,.71,1.) if j else Color(1.,.43,.22)
		fill.light_energy = 3.3
		fill.omni_range = 176
		fill.omni_attenuation = .33
		fill.distance_fade_enabled = true
		fill.distance_fade_begin = 310.
		fill.distance_fade_length = 135.
		node(p,fill,"HangarBounce_%d"%j,Vector3((j*2-1)*103*side,-22,0))
	var base := X*side*112
	for j in 4:
		var size := Vector3(94-j*11,13,99-j*16)
		var top := base+Y*(123+j*13)+X*side*j*3
		block(p,top,size,SHELL if j%2==0 else DARK,I,true)
		for n: int in [-1,1]:
			for r in 7:
				lamp(p,top+Z*(size.z*.5+.3)*n+X*(r-3)*size.x/8,Vector3(size.x*.086,2.3,.7),ICE)
	mast(p,base+Y*171,68 if side<0 else 40)
	mast(p,base+Y*171+X*21,27)
	for n: int in [-1,1]:
		var edge := X*side*128+Z*n*109-Y*28
		block(p,edge,Vector3(127,46,27),DARK,I,true)
		block(p,edge+Z*n*14,Vector3(112,38,5),RED)
		for j in 12:
			var at := edge+Z*n*18+X*(j-5.5)*8
			block(p,at,Vector3(4,25,5),FRAME,Basis(Z,-.28))
			lamp(p,at+Y*16+Z*n*3,Vector3(3,2.2,1.4),AMBER)
		for j in 3:
			var tip := X*side*192+Y*(j-1)*45+Z*n*67
			block(p,tip,Vector3(26,34,35),DARK,I,true)
			block(p,tip+X*side*14,Vector3(4,28,29),FRAME)
			lamp(p,tip+X*side*17,Vector3(2,18,19),ICE if side==1 else AMBER)

func drydock() -> void:
	var p := node(arena,StaticBody3D.new(),"A_Drydock",Vector3(-1020,150,-330),Basis(Y,-.46)*Basis(Z,-.27))
	for z: int in [-132,0,132]:
		for i in 14:
			var b := Basis(Z,PI*(i+1.5)/8.)
			var at := b*Y*154+Z*z
			block(p,at,Vector3(63,18,27),FRAME,b,true)
			block(p,at+b*Y*11,Vector3(55,10,32),GOLD,b)
			lamp(p,at-b*Y*9.5,Vector3(46,2,10),ICE,b)
			if z<132:
				for sign_x: int in [-1,1]:
					bar(p,at+b*X*sign_x*27,at+Z*132-b*X*sign_x*27,4,SHELL)
	for side: int in [1,-1]:
		var at := Vector3(149*side,-4,0)
		block(p,at,Vector3(42,44,430),DARK,I,true)
		block(p,at+Y*21,Vector3(30,11,410),SHELL)
		for j in 10:
			block(p,at+Z*(j-4.5)*40,Vector3(58,53,13),GOLD)
			lamp(p,at-X*side*30+Z*(j-4.5)*40,Vector3(3,24,6),AMBER)
		mast(p,at+Y*27+Z*157,60)
		for x in 3:
			var bank := at+X*side*(72+x*77)
			block(p,bank,Vector3(74,6,275),DARK,I,true)
			for n in 10:
				block(p,bank+Y*4+Z*(n-4.5)*27,Vector3(69,3,24),Color(.12,.26,.46))
				block(p,bank+Y*6.25+Z*(n-4.5)*27,Vector3(1,1,24),SHELL)

func graveyard() -> void:
	var group := node(arena,Node3D.new(),"C_Flotilla",Vector3(1120,222,-290))
	for j in 5:
		var ax := Basis(Y,.38+j*.23)*Basis(X,rr(-.32,.32))*Basis(Z,rr(-.7,.7))
		var p := node(group,StaticBody3D.new(),"Hulk_%02d"%j,Vector3((j-2)*140,(j%2)*135-74,(j-2)*94),ax)
		var length := rr(210,355)
		block(p,Vector3.ZERO,Vector3(51,37,length),FRAME,I,true)
		for s: int in [-1,1]:
			block(p,X*s*29,Vector3(8,26,length*.88),SHELL)
			for k in 8:
				var at := X*s*23+Z*length*(k-3.5)*.117
				block(p,at,Vector3(26,46,length*.109),PEARL if k%4 else RED)
				lamp(p,at+X*s*13.4,Vector3(1,4,length*.074),ICE if j%2 else AMBER)
			var wing := X*s*57+Z*length*.25
			block(p,wing,Vector3(56,14,56),RED,Basis(Y,s*-.38),true)
			block(p,wing+X*s*21,Vector3(18,23,96),FRAME,I,true)
		block(p,Y*26+Z*30,Vector3(44,30,58),DARK,I,true)
		mast(p,Y*41+Z*30,48)
		for k in 14:
			var at := Vector3(rr(-22,22),rr(-16,16),-length*.5)
			block(p,at,Vector3(6,7,rr(24,115)),SHELL,Basis(X,rr(-.18,.18)))

func basalt(index:int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 7 if index==0 else 21
	sphere.rings = 4 if index==0 else 13
	sphere.radius = 1.
	sphere.height = 2.
	var arrays := sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var noise := FastNoiseLite.new()
	noise.seed = 174+index
	noise.frequency = 2.25
	noise.fractal_octaves = 3
	for j in vertices.size():
		var a := vertices[j]
		var r := 1.+noise.get_noise_3dv(a)*.36
		vertices[j] = (a*r).clamp(Vector3(-.91,-.84,-.93),Vector3(.88,.94,.95))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(stone)
	for k in range(0,indices.size(),3):
		var a := vertices[indices[k]]
		var b := vertices[indices[k+1]]
		var c := vertices[indices[k+2]]
		var n := (c-a).cross(b-a)
		if n.length_squared()<0.0000001:continue
		n = n.normalized()
		var shade := rr(.70,1.0)
		for v in [a,b,c]:
			st.set_normal(n.lerp(v.normalized(),.29).normalized())
			var ao := clampf((v.length()-.62)*1.8,.34,1.)*shade
			st.set_color(Color(ao,ao,ao))
			st.add_vertex(v)
	return st.commit()

func asteroid(p:Node3D, point:Vector3, size:Vector3, ax:Basis, kind:int, tint:Color, solid:bool) -> void:
	poly(p,rocks[kind],point,ax.scaled_local(size),tint)
	if solid:
		var shape := ConvexPolygonShape3D.new()
		var pts := PackedVector3Array()
		for y in [-.64,.64]:
			for j in 6:
				pts.append(size*Vector3(.79*cos(j*PI/3.),y,.79*sin(j*PI/3.)))
		pts.append(size*Y*.91)
		pts.append(-size*Y*.84)
		shape.points = pts
		collision(p,point,ax,shape)

func quarry() -> void:
	var root_b := node(arena,Node3D.new(),"B_SplitMine",Vector3(142,-286,1080),Basis(Y,.31)*Basis(Z,.23))
	for j in 3:
		var center := Vector3((j-1)*334,(j%2)*137-39,(j-1)*79)
		var p := node(root_b,StaticBody3D.new(),"Vein_%02d"%j,center,Basis(Z,(j-1)*.44))
		for s: int in [-1,1]:
			asteroid(p,X*s*94,Vector3(59,141,105),Basis(X,s*.28),1+j,Color(.65,.54,.49),true)
			asteroid(p,Y*s*123,Vector3(83,47,84),I,3-j,Color(.51,.45,.47),true)
			var at := X*s*78+Z*85
			block(p,at,Vector3(46,66,35),FRAME,I,true)
			for k in 4:
				block(p,at+Y*(k-1.5)*15+Z*19,Vector3(39,11,6),GOLD)
				lamp(p,at+Y*(k-1.5)*15+Z*23,Vector3(31,2,2),AMBER)
			mast(p,at+Y*34,72)

func belt() -> void:
	var ring := node(arena,Node3D.new(),"Inclination_15",Vector3.ZERO,Basis(X,deg_to_rad(15.)))
	for j in 12:
		var a := (j+.5)*PI/6.
		var ref := Vector3(cos(a),0,sin(a))*1330.
		var dust := node(ring,Node3D.new(),"Dust_%02d"%j,ref)
		var field := node(ring,StaticBody3D.new(),"Cover_%02d"%j,ref)
		for k in 390:
			var angle := a+rr(-PI/12.,PI/12.)
			var dist := rr(710,1740) if k<330 else rr(1850,2420)
			var point := Vector3(cos(angle)*dist,rr(-178,178),sin(angle)*dist)
			var ax := Basis.from_euler(Vector3(rr(-3,3),rr(-3,3),rr(-3,3)))
			var size := Vector3(rr(.71,1.3),rr(.66,1.),rr(.87,1.23))
			var tint := Color(.51,.5,.51).lightened(rr(-.12,.23))
			var flat := Vector2(point.x,point.z)
			if k >= 7 and (flat.distance_to(Vector2(142,1080)) < 460 or flat.distance_to(Vector2(-1020,-330)) < 380 or flat.distance_to(Vector2(1120,-290)) < 430):
				point.y += 430.*signf(point.y)
			if k<7:
				if Vector2(point.x,point.z).distance_to(Vector2(142,1080)) < 490 or Vector2(point.x,point.z).distance_to(Vector2(-1020,-330)) < 435 or Vector2(point.x,point.z).distance_to(Vector2(1120,-290)) < 460:
					point = point.normalized()*1680.
				asteroid(field,point-ref,size*rr(19,42),ax,1+k%3,tint,true)
			else:
				asteroid(dust,point-ref,size*rr(1.35,7.5),ax,0,tint,false)
	for k in 2:
		var p := node(arena,Node3D.new(),"PolarDebris_"+str(k))
		for j in 38:
			var point := Vector3(rr(-1570,1570),rr(620,1430)*(1 if k else -1),rr(-1400,1400))
			asteroid(p,point,Vector3.ONE*rr(2,16),Basis(Y,rr(-3,3)),0,SHELL,false)

func fracture(core: Node3D) -> void:
	var east := core.get_node("Spine_East") as StaticBody3D
	var west := core.get_node("Spine_West") as StaticBody3D
	# Pitch the torn nose away from the aft section, keeping the bore navigable.
	west.rotate_x(.23)
	west.rotate_z(-.105)
	west.position.y -= 15.
	for side: int in [-1,1]:
		var p := east if side>0 else west
		var plate := Vector3(125*side,14 if side>0 else 26,121)
		block(p,plate,Vector3(104,44,5),DARK)
		for k in 7:
			block(p,plate+Vector3(13+k*5,0,3.1),Vector3(2.4,20,1),GOLD,Basis(Z,-.4))
		# Two stencil digits formed from the same batch as the hull plates.
		for j: int in [-1,1]:
			block(p,plate+Vector3(-34,j*13,3.1),Vector3(17,4,1),PEARL)
			block(p,plate+Vector3(-34+j*8,0,3.1),Vector3(4,25,1),PEARL)
		block(p,plate+Vector3(-9,13,3.1),Vector3(20,4,1),PEARL)
		block(p,plate+Vector3(-6,-1,3.1),Vector3(4,30,1),PEARL,Basis(Z,-.4))
		for i in 18:
			var b := Basis(X,i*TAU/18)
			var notch := b*Y*110-X*side*186
			var direction := -X*side*rr(15,33)+b*Y*rr(6,26)+b*Z*rr(-9,9)
			bar(p,notch,notch+direction,rr(1,4),DARK)
			bar(p,notch+b*Z*11,notch+direction,1.3,FRAME)
			if i%3==0:
				lamp(p,notch+direction,Vector3(3,4,2),AMBER,b)
	# Ventral radiator banks and their supporting trusses.
	for i in 5:
		var x := 81.+i*23
		var h := 146.-absf(i-2)*28.
		var b := Basis(Z,-.235)
		var a := Vector3(x,-105,24)
		block(east,a-b*Y*h*.5,Vector3(16,h,62),DARK,b,true)
		for j in 8:
			var t := a-b*Y*(j+.5)*h/8
			block(east,t+Z*32,Vector3(14,h/8-1,4),Color(.18,.3,.46),b)
			lamp(east,t+Z*35,Vector3(6,1,1),ICE,b)
		block(east,a-b*Y*h,Vector3(17,8,64),RED,b)
	for s: int in [-1,1]:
		var cap := Vector3(-172,-19,104*s)
		block(west,cap,Vector3(147,55,38),DARK,I,true)
		block(west,cap+Z*s*22,Vector3(134,38,12),SHELL)
		for n in 3:
			var prong := cap+Vector3(-62,n*17-17,0)
			var length := 70.-absf(n-1)*21
			block(west,prong-X*length*.5,Vector3(length,13,27),FRAME,I,true)
			lamp(west,prong-X*(length+.1),Vector3(1,5,16),ICE)
		for i in 13:
			lamp(west,cap+Vector3((i-6)*9,11,29*s),Vector3(5,2,1),ICE)
	var torn := node(core,Node3D.new(),"Spall")
	for j in 137:
		var p := Vector3(rr(-126,93),rr(137,315)*(1 if j%2 else -1),rr(-98,115))
		var b := Basis.from_euler(Vector3(rr(-3,3),rr(-3,3),rr(-3,3)))
		var w := rr(1,7)
		block(torn,p,Vector3(w*.45,w*1.35,w),[FRAME,SHELL,DARK,RED][j%4],b)
		if j%13==0:lamp(torn,p+b*Y*w*.68,Vector3(w*.3,1.3,w*.75),AMBER,b)

func navigation() -> void:
	var stops := node(arena,Node3D.new(),"Viewpoints")
	var points := [
		["Overview", Vector3(340,234,695),Vector3(0,35,0)],
		["Rift", Vector3(0,28,283),Vector3(8,-9,0)],
		["Hangar",Vector3(-502,-63,4),Vector3(0,0,0)],
		["Drydock",Vector3(-1250,215,190),Vector3(-1020,150,-330)],
		["Mine",Vector3(343,-166,1650),Vector3(142,-238,1080)],
		["Fleet",Vector3(754,420,370),Vector3(1120,222,-290)],
		["Zenith",Vector3(158,1880,480),Vector3.ZERO]
	]
	for point in points:
		node(stops,Marker3D.new(),point[0],point[1],Basis.looking_at(point[2]-point[1],Y))
	var sites := node(arena,Node3D.new(),"SpawnMarkers")
	node(sites,Marker3D.new(),"West",Vector3(-735,80,45),Basis.looking_at(X))
	node(sites,Marker3D.new(),"East",Vector3(735,-80,-45),Basis.looking_at(-X))
	var pilot := CharacterBody3D.new()
	pilot.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	pilot.collision_layer = 0
	pilot.collision_mask = 1
	var pose: Transform3D = stops.get_child(0).transform
	node(arena,pilot,"Survey",pose.origin,pose.basis)
	var shape := SphereShape3D.new()
	shape.radius = 9.
	collision(pilot,Vector3.ZERO,I,shape)
	var camera := Camera3D.new()
	camera.far = 5200.
	camera.near = .25
	camera.fov = 57
	node(pilot,camera,"Camera3D")
	pilot.set_script(load("res://scripts/space/survey.gd"))

func _initialize() -> void:
	if not "--rebuild-test-map" in OS.get_cmdline_user_args() or DisplayServer.get_name()=="headless":
		printerr("Requires a graphical renderer and explicit -- --rebuild-test-map")
		arena.free()
		quit(1)
		return
	arena.name = "KeplerRift_TEST"
	rng.seed = 201419
	sky_setup()
	for k in 4:rocks.append(basalt(k))
	var core := node(arena,Node3D.new(),"Zero_Vesper",Vector3.ZERO,Basis(Z,.125)*Basis(X,-.11))
	hull(core,-1)
	hull(core,1)
	drydock()
	graveyard()
	quarry()
	belt()
	fracture(core)
	flush()
	navigation()
	var packed := PackedScene.new()
	var error := packed.pack(arena)
	if error == OK:error=ResourceSaver.save(packed,"res://Tscn/space/kepler_rift.tscn")
	print("PACK ",error," panels=",boxes," colliders=",solid_count)
	arena.free()
	quit(error)
