extends SceneTree
## One-off clearance and isolation test for the packaged scene.
var failures := 0
func _initialize() -> void:
	run.call_deferred()

func expect(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func clear_path(body: CharacterBody3D, space: Node3D, start: Vector3, finish: Vector3, label: String) -> void:
	var from := Transform3D(Basis.IDENTITY,space.to_global(start))
	expect(not body.test_move(from,space.to_global(finish)-from.origin),label)

func run() -> void:
	var path := "res://prototypes/kepler_rift/kepler_rift.tscn"
	if change_scene_to_file(path) != OK:
		quit(1)
		return
	await scene_changed
	var map := current_scene
	var survey := map.get_node("Survey") as CharacterBody3D
	await physics_frame
	await physics_frame
	expect(survey.is_physics_processing() and survey.get_node("Camera3D").current,"standalone controller")
	for stop in map.get_node("Viewpoints").get_children()+map.get_node("SpawnMarkers").get_children():
		expect(not survey.test_move(stop.global_transform,Vector3.UP*.1),"blocked: "+stop.name)
	var count := 0
	for group in map.find_children("*","MultiMeshInstance3D"):
		var mm: MultiMesh = group.multimesh
		count += mm.instance_count
		if DisplayServer.get_name()!="headless":
			expect(mm.get_aabb().size.length()>0,"empty mesh "+group.name)
	expect(count>9000,"missing batches")
	var body := survey.get_child(0) as CollisionShape3D
	var radius := (body.shape as SphereShape3D).radius
	(body.shape as SphereShape3D).radius = 22.5
	await physics_frame
	var core := map.get_node("Zero_Vesper") as Node3D
	clear_path(survey,core,Vector3(-560,0,0),Vector3(560,0,0),"axial route")
	clear_path(survey,core,Vector3(0,0,-260),Vector3(0,0,260),"central rift")
	for piece in ["Spine_East","Spine_West"]:
		var hull := core.get_node(piece) as Node3D
		clear_path(survey,hull,Vector3(0,0,-210),Vector3(0,0,210),piece+" side portals")
		clear_path(survey,hull,Vector3(0,-210,0),Vector3(0,210,0),piece+" vertical portals")
		expect(survey.test_move(Transform3D(Basis.IDENTITY,hull.to_global(Vector3(135,0,0))),hull.global_basis.y*185),"wall collision")
	clear_path(survey,map.get_node("A_Drydock"),Vector3(0,0,-260),Vector3(0,0,260),"dock axis")
	for rock in map.get_node("B_SplitMine").get_children():
		if rock is StaticBody3D:
			clear_path(survey,rock,Vector3(0,0,-200),Vector3(0,0,200),"mining tunnel "+rock.name)
	(body.shape as SphereShape3D).radius=radius
	print("Kepler Rift / instances=",count," failures=",failures)
	quit(1 if failures else 0)
