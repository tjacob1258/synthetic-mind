extends Node3D
## Starts the simulation and connects it to the 3D view and the interface.

const MindController := preload("res://app/mind_controller.gd")
const MindSession := preload("res://app/mind_session.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const MindView := preload("res://view/mind_view.gd")
const Scenery := preload("res://view/scenery.gd")
const Interface := preload("res://ui/interface.gd")

## Where minds are saved. Tests use their own folder.
var save_folder := MindController.MindStore.DEFAULT_FOLDER
var controller := MindController.new()
var session := MindSession.new(controller)
var view := MindView.new()
var camera := CameraRig.new()
var interface := Interface.new()


func _ready() -> void:
	controller.store = MindController.MindStore.new(save_folder)
	var resumed := session.resume()
	view.setup(controller.engine)
	interface.setup(controller, session, view, camera)
	for node: Node in [Scenery.environment(), controller, view, camera, interface]:
		add_child(node)
	if resumed != null:
		interface.bar.report_opened(session.slot, resumed)
	camera.clicked.connect(_on_clicked)
	camera.double_clicked.connect(func(_at: Vector2) -> void: interface.go_to_selection())


func _on_clicked(at: Vector2) -> void:
	var found := view.pick(camera.project_ray_origin(at), camera.project_ray_normal(at))
	if found.is_empty():
		view.select("", "")
	else:
		view.select(found[0], found[1])
		if found[1] == "memory":
			controller.engine.activate_memory(found[0])
