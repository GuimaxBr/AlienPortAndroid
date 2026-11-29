extends Node3D
# Visual only: ray hit, ammo and damage remain authoritative in combat.gd.
var pivot: Node3D
var flash: MeshInstance3D
var impact: MeshInstance3D
var flash_left := 0.0
var impact_left := 0.0
var recoil := 0.0
var imported := false
var shots := 0
var impacts := 0
var hand_skeleton: Skeleton3D
var hand_index := -1
var mounted_muzzle := Vector3(0,0,-.5)
var mounted_forward := Vector3.FORWARD
var hand_mounted := false
var rifle_nodes: Array[Node3D]=[]
var rifle_socket:=Vector3.ZERO
var rifle_forward:=Vector3.FORWARD
var equipment: Dictionary={}
var active_equipment:="rifle"
var left_pivot: Node3D
var left_hand_index:=-1
var left_socket:=Vector3.ZERO
var left_forward:=Vector3.FORWARD
var left_shot:=false
var alternate_left:=false

func material(color: Color) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = color
    return mat

func configure(actor: Node3D, effect_root: Node3D) -> void:
    pivot = Node3D.new()
    actor.add_child(pivot)
    hand_mounted = _try_hand_mount(actor)
    imported = hand_mounted
    if not imported and ResourceLoader.exists("res://rifle.glb","PackedScene"):
        var scene := load("res://rifle.glb") as PackedScene
        if scene != null:
            pivot.add_child(scene.instantiate())
            imported = true
    if not imported:
        # Small placeholder silhouette rather than the old white box.
        var gun := MeshInstance3D.new()
        var box := BoxMesh.new()
        box.size = Vector3(.09,.14,.55)
        gun.mesh = box
        gun.position.z = -.2
        gun.material_override = material(Color(.22,.25,.26))
        pivot.add_child(gun)
    for child in pivot.get_children():
        if child is Node3D:
            rifle_nodes.append(child)
    rifle_socket=mounted_muzzle
    rifle_forward=mounted_forward
    left_pivot=Node3D.new()
    actor.add_child(left_pivot)
    if is_instance_valid(hand_skeleton):
        for i in range(hand_skeleton.get_bone_count()):
            if String(hand_skeleton.get_bone_name(i)).to_lower()=="valvebiped.bip01_l_hand":
                left_hand_index=i
                break
    flash = MeshInstance3D.new()
    var flame := SphereMesh.new()
    flame.radius = .09
    flame.height = .18
    flame.radial_segments = 8
    flame.rings = 4
    flash.mesh = flame
    flash.material_override = material(Color(1,.82,.26))
    flash.transform = Transform3D(Basis.looking_at(mounted_forward),mounted_muzzle+mounted_forward*.08)
    flash.scale = Vector3(.7,.7,2.3)
    pivot.add_child(flash)
    flash.hide()
    impact = MeshInstance3D.new()
    var spark := SphereMesh.new()
    spark.radius = .07
    spark.height = .14
    spark.radial_segments = 8
    spark.rings = 4
    impact.mesh = spark
    impact.material_override = material(Color(1,.72,.3))
    effect_root.add_child(impact)
    impact.hide()
    update_pose(Vector3.FORWARD)
    print("ALIENPORT_RIFLE imported=",imported," hand_mounted=",hand_mounted)

func _find_hand(node: Node) -> bool:
    if node is Skeleton3D:
        for i in range(node.get_bone_count()):
            if String(node.get_bone_name(i)).to_lower() == "valvebiped.bip01_r_hand":
                hand_skeleton = node
                hand_index = i
                return true
    for child in node.get_children():
        if _find_hand(child):
            return true
    return false

func _try_hand_mount(actor: Node3D) -> bool:
    if not ResourceLoader.exists("res://rifle_hand.glb","PackedScene") or not _find_hand(actor):
        return false
    var scene := load("res://rifle_hand.glb") as PackedScene
    if scene == null:
        return false
    var model := scene.instantiate()
    pivot.add_child(model)
    var socket := model.find_child("MuzzleSocket",true,false) as Node3D
    var forward := model.find_child("MuzzleForward",true,false) as Node3D
    if socket == null or forward == null:
        model.free()
        return false
    var point := pivot.to_local(socket.global_position)
    var dir := pivot.to_local(forward.global_position)-point
    if not point.is_finite() or not dir.is_finite() or dir.length() < .05 or dir.length() > .2:
        model.free()
        return false
    mounted_muzzle = point
    mounted_forward = dir.normalized()
    return true

func _load_equipment(name: String,parent: Node3D,path: String) -> bool:
    if equipment.has(name):
        return true
    if not ResourceLoader.exists(path,"PackedScene"):
        return false
    var scene:=load(path) as PackedScene
    if scene==null:
        return false
    var node:=scene.instantiate() as Node3D
    if node==null:
        return false
    parent.add_child(node)
    var a:=node.find_child("MuzzleSocket",true,false) as Node3D
    var b:=node.find_child("MuzzleForward",true,false) as Node3D
    if a==null or b==null:
        node.free()
        return false
    var point:=parent.to_local(a.global_position)
    var direction:=parent.to_local(b.global_position)-point
    if not point.is_finite() or not direction.is_finite() or direction.length()<.05:
        node.free()
        return false
    node.hide()
    equipment[name]={"node":node,"muzzle":point,"forward":direction.normalized()}
    return true

func select_equipment(name: String) -> bool:
    if name==active_equipment:
        return true
    if name not in ["rifle","pdw","extinguisher","welder"] or not hand_mounted:
        return false
    if name=="pdw":
        if left_hand_index<0 or not _load_equipment("pdw",pivot,"res://pdw_right_hand.glb") or not _load_equipment("pdw_left",left_pivot,"res://pdw_left_hand.glb"):
            return false
    elif name!="rifle" and not _load_equipment(name,pivot,"res://"+name+"_hand.glb"):
        return false
    for child in rifle_nodes:
        child.visible=name=="rifle"
    for key in equipment:
        equipment[key].node.visible=key==name or (name=="pdw" and key=="pdw_left")
    active_equipment=name
    mounted_muzzle=rifle_socket if name=="rifle" else equipment[name].muzzle
    mounted_forward=rifle_forward if name=="rifle" else equipment[name].forward
    if name=="pdw":
        left_socket=equipment.pdw_left.muzzle
        left_forward=equipment.pdw_left.forward
    left_shot=false
    alternate_left=false
    recoil=0
    flash_left=0
    flash.hide()
    _flash_pose()
    _sync_hand()
    print("ALIENPORT_EQUIPMENT_VISUAL active=",name," dual=",name=="pdw")
    return true

func _flash_pose() -> void:
    var parent:=left_pivot if left_shot else pivot
    var point:=left_socket if left_shot else mounted_muzzle
    var forward:=left_forward if left_shot else mounted_forward
    if flash.get_parent()!=parent:
        flash.reparent(parent,false)
    var up:=Vector3.UP if absf(forward.dot(Vector3.UP))<.99 else Vector3.RIGHT
    flash.transform=Transform3D(Basis.looking_at(forward,up),point+forward*.08)
    flash.scale=Vector3(.7,.7,2.3)

func _sync_hand() -> void:
    if hand_mounted and is_instance_valid(hand_skeleton):
        var pose := hand_skeleton.global_transform*hand_skeleton.get_bone_global_pose(hand_index)
        pivot.global_transform = pose*Transform3D(Basis.IDENTITY,-mounted_forward*(0.0 if left_shot else recoil))
        if is_instance_valid(left_pivot) and left_hand_index>=0 and active_equipment=="pdw":
            var left_pose:=hand_skeleton.global_transform*hand_skeleton.get_bone_global_pose(left_hand_index)
            left_pivot.global_transform=left_pose*Transform3D(Basis.IDENTITY,-left_forward*(recoil if left_shot else 0.0))

func _process(_delta: float) -> void:
    _sync_hand()

func update_pose(direction: Vector3) -> void:
    if hand_mounted:
        _sync_hand()
        return
    var flat := Vector3(direction.x,0,direction.z).normalized()
    if flat.length_squared() < .001:
        flat = Vector3.FORWARD
    pivot.rotation.y = atan2(-flat.x,-flat.z)
    pivot.position = flat * (.18-recoil) + Vector3.UP * .1

func fire(direction: Vector3, hit: Dictionary, alien: bool) -> void:
    shots += 1
    left_shot=active_equipment=="pdw" and alternate_left
    if active_equipment=="pdw":
        alternate_left=not alternate_left
    _flash_pose()
    recoil = .035 if active_equipment=="pdw" else .075
    update_pose(direction)
    flash_left = .045
    flash.show()
    if not hit.is_empty():
        impacts += 1
        impact.global_position = hit.position + hit.normal * .035
        impact.material_override.albedo_color = Color(.35,.9,.25) if alien else Color(1,.72,.3)
        impact_left = .12
        impact.show()

func muzzle() -> Vector3:
    return left_pivot.to_global(left_socket) if left_shot else pivot.to_global(mounted_muzzle)

func step(delta: float,direction: Vector3) -> void:
    recoil = move_toward(recoil,0.0,delta*.6)
    update_pose(direction)
    flash_left = maxf(0,flash_left-delta)
    impact_left = maxf(0,impact_left-delta)
    flash.visible = flash_left > 0
    impact.visible = impact_left > 0
    impact.scale = Vector3.ONE * (1.0 + (1.0-impact_left/.12)*1.5)

func reset() -> void:
    flash_left = 0
    left_shot=false
    alternate_left=false
    impact_left = 0
    recoil = 0
    flash.hide()
    impact.hide()
    update_pose(Vector3.FORWARD)

func mount_fixture() -> bool:
    # Independent skeleton pose, exercises follow and recoil without private asset import.
    hand_skeleton = Skeleton3D.new()
    add_child(hand_skeleton)
    hand_skeleton.position = Vector3(3,2,1)
    hand_skeleton.add_bone("ValveBiped.bip01_R_Hand")
    hand_index = 0
    hand_skeleton.set_bone_rest(0,Transform3D.IDENTITY)
    hand_skeleton.set_bone_pose_position(0,Vector3(.3,.4,.5))
    hand_skeleton.set_bone_pose_rotation(0,Quaternion(Vector3.UP,.8))
    pivot = Node3D.new()
    add_child(pivot)
    mounted_muzzle = Vector3(.8,.05,0)
    mounted_forward = Vector3.RIGHT
    hand_mounted = true
    _sync_hand()
    var expected := hand_skeleton.global_transform*hand_skeleton.get_bone_global_pose(0)
    if muzzle().distance_to(expected*mounted_muzzle)>.0001:
        return false
    recoil = .07
    _sync_hand()
    if muzzle().distance_to(expected*(mounted_muzzle-mounted_forward*.07))>.0001:
        return false
    hand_skeleton.set_bone_pose_position(0,Vector3(-.5,.2,.9))
    _sync_hand()
    expected = hand_skeleton.global_transform*hand_skeleton.get_bone_global_pose(0)
    if muzzle().distance_to(expected*(mounted_muzzle-mounted_forward*.07))>.0001:
        return false
    print("ALIENPORT_HAND_MOUNT_FIXTURE_PASS")
    return true
