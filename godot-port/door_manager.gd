extends Node3D
const DoorMotion = preload("res://door_motion.gd")
var bodies := {}
var seals: Dictionary={}
var weld_hold: Dictionary={}
var skipped := 0
var inferred := 0
var authored_pairs := {}
var original_test_phase := 0
var original_test_ticks := 0
var original_test_id := -1
var original_test_center := Vector3.ZERO
var events: Node3D
var fixture_body: AnimatableBody3D
var fixture_blocker: StaticBody3D
var fixture_origin := Vector3(0, 300, 0)
var fixture_phase := 0
var fixture_ticks := 0
var fixture_result := false
var fixture_arrivals: Array[bool] = []

func configure(data: Dictionary, root: Node, io: Node3D) -> void:
    events = io
    var meshes := {}
    _collect(root,meshes)
    for d in data.get("doors",[]):
        var id := int(d.id)
        if String(d.cls) != "asw_door" or not meshes.has(id):
            skipped += 1
            continue
        # Prototype fallback for paired heavy doors; original distance and speed retained.
        var keys: Dictionary = d.motion_keys
        var direction := _parse_direction(String(keys.get("movedir","")))
        var mesh: MeshInstance3D = meshes[id]
        var model_path := String(d.model)
        if direction == Vector3.ZERO and (model_path.ends_with("/doorleft.mdl") or model_path.ends_with("/doorright.mdl")):
            direction = (mesh.global_transform.basis * (Vector3.FORWARD if model_path.ends_with("/doorleft.mdl") else Vector3.BACK)).normalized()
            inferred += 1
        if direction == Vector3.ZERO and model_path.ends_with("/door001a_256.mdl"):
            # Provisional single sliding leaf: longest horizontal axis in world space.
            var extent: AABB = mesh.global_transform * mesh.get_aabb()
            var axis := Vector3.RIGHT if extent.size.x >= extent.size.z else Vector3.BACK
            var local_forward := mesh.global_transform.basis * Vector3.FORWARD
            if local_forward.dot(axis) < 0:
                axis = -axis
            direction = axis
            inferred += 1
        var distance_text := String(keys.get("distance",keys.get("slidedistance","")))
        var speed_text := String(keys.get("speed",""))
        if direction == Vector3.ZERO or not distance_text.is_valid_float() or not speed_text.is_valid_float():
            skipped += 1
            continue
        var distance := float(distance_text) * 0.0254
        var speed := float(speed_text) * 0.0254
        if not is_finite(distance) or not is_finite(speed) or distance <= 0.01 or distance > 20.0 or speed <= 0.0 or speed > 20.0:
            skipped += 1
            continue
        if mesh.mesh == null:
            skipped += 1
            continue
        var bounds := mesh.get_aabb()
        var old_pose := mesh.global_transform
        var door := DoorMotion.new()
        door.sync_to_physics = false
        add_child(door)
        door.global_transform = old_pose
        if not door.configure(bounds,direction*distance,speed):
            door.queue_free()
            skipped += 1
            continue
        mesh.reparent(door,true)
        bodies[id] = door
        door.arrived.connect(_on_arrival.bind(id))
        door.set_meta("model_path",model_path)
        door.set_meta("named",not String(d.name).is_empty())
        print("ALIENPORT_DOOR_GEOMETRY id=",id," center=",door.closed_transform * bounds.get_center()," size=",bounds.size," travel=",door.travel)
    # Pair adjacent opposite leaves. Use measured closed centers to separate them.
    for id in bodies:
        if authored_pairs.has(id):
            continue
        var door: AnimatableBody3D = bodies[id]
        var model := String(door.get_meta("model_path"))
        var left := model.ends_with("/doorleft.mdl")
        var center: Vector3 = door.closed_transform * door.shape_node.position
        var best := 4.5
        var partner := -1
        for other_id in bodies:
            if other_id == id or authored_pairs.has(other_id):
                continue
            var other: AnimatableBody3D = bodies[other_id]
            var other_model := String(other.get_meta("model_path"))
            if not (other_model.ends_with("/doorright.mdl") if left else other_model.ends_with("/doorleft.mdl")):
                continue
            var offset: Vector3 = (other.closed_transform * other.shape_node.position) - center
            var length := offset.length()
            if length < best and length > .4 and absf(offset.y) < .3 and absf(offset.normalized().dot(door.travel.normalized())) > .9:
                best = length
                partner = other_id
        if partner >= 0:
            var other: AnimatableBody3D = bodies[partner]
            var separation: Vector3 = center - (other.closed_transform * other.shape_node.position)
            if door.travel.dot(separation) < 0:
                door.travel = -door.travel
            if other.travel.dot(separation) > 0:
                other.travel = -other.travel
            authored_pairs[id] = partner
            authored_pairs[partner] = id
    print("ALIENPORT_DOORS linked=",bodies.size()," skipped=",skipped," inferred=",inferred," paired_leaves=",authored_pairs.size())

func _collect(node: Node, result: Dictionary) -> void:
    if node is MeshInstance3D and String(node.name).begins_with("entity_"):
        var suffix := String(node.name).trim_prefix("entity_")
        if suffix.is_valid_int():
            result[int(suffix)] = node
    for child in node.get_children():
        _collect(child,result)

func _parse_direction(text: String) -> Vector3:
    var parts := text.split(" ",false)
    if parts.size() != 3:
        return Vector3.ZERO
    for p in parts:
        if not p.is_valid_float() or not is_finite(float(p)):
            return Vector3.ZERO
    var pitch := deg_to_rad(float(parts[0]))
    var yaw := deg_to_rad(float(parts[1]))
    if float(parts[0]) == -1.0 and float(parts[1]) == 0.0 and float(parts[2]) == 0.0:
        return Vector3.UP
    if float(parts[0]) == -2.0 and float(parts[1]) == 0.0 and float(parts[2]) == 0.0:
        return Vector3.DOWN
    return Vector3(cos(pitch)*cos(yaw),-sin(pitch),-cos(pitch)*sin(yaw)).normalized()

func _on_arrival(opened: bool,id: int) -> void:
    if events != null:
        events.emit_output(id,"OnFullyOpen" if opened else "OnFullyClosed")

func nearby(point: Vector3) -> int:
    var chosen := -1
    var best := 2.5
    for id in bodies:
        var door: AnimatableBody3D = bodies[id]
        var distance := point.distance_to(door.closed_transform * door.shape_node.position)
        if distance < best:
            best = distance
            chosen = id
    return chosen

func interact(point: Vector3,free_only: bool = false) -> bool:
    var id := nearby(point)
    if id < 0 or events.locks.has(id) or float(seals.get(id,0))>0:
        return false
    var door: AnimatableBody3D = bodies[id]
    if free_only and bool(door.get_meta("named",false)):
        return false
    var input := "close" if door.target > 0.5 else "open"
    var partner: int = authored_pairs.get(id,-1)
    if partner >= 0 and (events.locks.has(partner) or float(seals.get(partner,0))>0):
        return false
    var ok: bool = events.door_input(id,input)
    if ok and partner >= 0:
        events.door_input(partner,input)
    return ok

func weld(point: Vector3,delta: float,seal: bool) -> bool:
    # Solo approximation: seal only unnamed freely operated doors to avoid
    # overriding scripted mission locks. Both leaves share a seal.
    var id:=nearby(point)
    if id<0 or events.locks.has(id):
        return false
    var door: AnimatableBody3D=bodies[id]
    if bool(door.get_meta("named",false)):
        return false
    var partner: int=authored_pairs.get(id,-1)
    if partner>=0 and (events.locks.has(partner) or bool(bodies[partner].get_meta("named",false))):
        return false
    if seal:
        weld_hold[id]=.15
        if partner>=0:
            weld_hold[partner]=.15
    if seal and (door.progress>.01 or (partner>=0 and bodies[partner].progress>.01)):
        events.door_input(id,"close")
        if partner>=0:
            events.door_input(partner,"close")
        return true
    var old:=float(seals.get(id,0))
    var value:=clampf(old+delta*(.25 if seal else -.5),0,1)
    seals[id]=value
    if partner>=0:
        seals[partner]=value
    return true

func auto_open_near(point: Vector3) -> void:
    # Approximation of unnamed automatic door areas; named doors remain event-driven.
    for id in bodies:
        var door: AnimatableBody3D = bodies[id]
        if bool(door.get_meta("named",false)) or events.locks.has(id) or float(seals.get(id,0))>0 or float(weld_hold.get(id,0))>0:
            continue
        if point.distance_to(door.closed_transform * door.shape_node.position) > 2.8:
            continue
        if events.doors.get(id) != "open":
            events.door_input(id,"open")
        var partner: int = authored_pairs.get(id,-1)
        if partner >= 0 and not events.locks.has(partner) and float(seals.get(partner,0))<=0 and float(weld_hold.get(partner,0))<=0:
            events.door_input(partner,"open")

func original_test_step(delta: float) -> int:
    # Run after the mission regression. Exercise a real paired model and its collider.
    original_test_ticks += 1
    if original_test_ticks > 400:
        return -1
    if original_test_phase == 0:
        if authored_pairs.is_empty():
            return -1
        original_test_id = int(authored_pairs.keys()[0])
        var door: AnimatableBody3D = bodies[original_test_id]
        original_test_center = door.closed_transform * door.shape_node.position
        events.locks.erase(original_test_id)
        events.locks.erase(authored_pairs[original_test_id])
        events.door_input(original_test_id,"close")
        events.door_input(authored_pairs[original_test_id],"close")
        original_test_phase = 1
    var a: AnimatableBody3D = bodies[original_test_id]
    var b: AnimatableBody3D = bodies[authored_pairs[original_test_id]]
    if original_test_phase == 1 and a.progress == 0.0 and b.progress == 0.0:
        if not interact(original_test_center):
            return -1
        original_test_phase = 2
    elif original_test_phase == 2 and a.progress == 1.0 and b.progress == 1.0:
        if a.global_position.distance_to(a.closed_transform.origin) < .9 or b.global_position.distance_to(b.closed_transform.origin) < .9:
            return -1
        var q := PhysicsShapeQueryParameters3D.new()
        var probe := SphereShape3D.new()
        probe.radius = .1
        q.shape = probe
        q.transform = Transform3D(Basis.IDENTITY,original_test_center)
        q.collision_mask = 1
        for hit in get_world_3d().direct_space_state.intersect_shape(q,16):
            if hit.collider == a or hit.collider == b:
                return -1
        if not interact(original_test_center):
            return -1
        original_test_phase = 3
    elif original_test_phase == 3 and a.progress == 0.0 and b.progress == 0.0:
        print("ALIENPORT_ORIGINAL_DOOR_PASS ids=",original_test_id,",",authored_pairs[original_test_id]," separation_m=",a.travel.length()+b.travel.length())
        return 1
    step(delta)
    return 0

func reset_doors() -> void:
    seals.clear()
    weld_hold.clear()
    for door in bodies.values():
        door.reset_door()

func step(delta: float) -> void:
    for id in weld_hold.keys():
        weld_hold[id]=maxf(0,float(weld_hold[id])-delta)
        if weld_hold[id]<=0:
            weld_hold.erase(id)
    for id in bodies:
        var door: AnimatableBody3D = bodies[id]
        var request: String = events.doors.get(id,"unknown")
        if float(seals.get(id,0))>0 or float(weld_hold.get(id,0))>0:
            door.request(false)
        elif request != "unknown":
            door.request(request == "open")
        door.step(delta)

func start_fixture() -> void:
    fixture_body = DoorMotion.new()
    fixture_body.sync_to_physics = false
    add_child(fixture_body)
    fixture_body.global_position = fixture_origin
    fixture_body.configure(AABB(Vector3(-0.2,-1.0,-1.0),Vector3(0.4,2,2)),Vector3(0,0,3),6.0)
    fixture_body.arrived.connect(func(opened: bool): fixture_arrivals.append(opened))

func _ray_hits_fixture() -> bool:
    var q := PhysicsRayQueryParameters3D.create(fixture_origin+Vector3.LEFT*2,fixture_origin+Vector3.RIGHT*2,1)
    return get_world_3d().direct_space_state.intersect_ray(q).get("collider") == fixture_body

func fixture_step(delta: float) -> bool:
    if fixture_result:
        return true
    fixture_ticks += 1
    if fixture_ticks > 240:
        print("DOOR_FIXTURE timeout phase=",fixture_phase," progress=",fixture_body.progress," blocked=",fixture_body.blocked)
        return false
    if fixture_phase == 0 and fixture_ticks >= 3:
        if not _ray_hits_fixture():
            print("DOOR_FIXTURE no initial collision pos=",fixture_body.global_position," closed=",fixture_body.closed_transform.origin," layer=",fixture_body.collision_layer)
            return false
        fixture_body.request(true)
        fixture_phase = 1
    elif fixture_phase == 1 and fixture_body.progress >= 1.0:
        if _ray_hits_fixture() or fixture_arrivals != [true]:
            print("DOOR_FIXTURE open ray=",_ray_hits_fixture()," arrivals=",fixture_arrivals," pos=",fixture_body.global_position)
            return false
        fixture_blocker = StaticBody3D.new()
        fixture_blocker.collision_layer = 2
        fixture_blocker.collision_mask = 0
        add_child(fixture_blocker)
        fixture_blocker.global_position = fixture_origin + Vector3(0,0,1.5)
        var col := CollisionShape3D.new()
        var box := BoxShape3D.new()
        box.size = Vector3(0.5,1.2,0.5)
        col.shape = box
        fixture_blocker.add_child(col)
        fixture_body.request(false)
        fixture_phase = 2
    elif fixture_phase == 2 and fixture_body.blocked:
        if fixture_body.progress <= 0.0 or fixture_arrivals != [true]:
            print("DOOR_FIXTURE blocked progress=",fixture_body.progress," arrivals=",fixture_arrivals)
            return false
        remove_child(fixture_blocker)
        fixture_blocker.queue_free()
        fixture_phase = 3
    elif fixture_phase == 3 and fixture_body.progress <= 0.0:
        if not _ray_hits_fixture() or fixture_arrivals != [true,false]:
            print("DOOR_FIXTURE close ray=",_ray_hits_fixture()," arrivals=",fixture_arrivals)
            return false
        fixture_body.request(true)
        fixture_phase = 4
    elif fixture_phase == 4 and fixture_body.progress > 0.1:
        fixture_body.reset_door()
        fixture_phase = 5
    elif fixture_phase == 5:
        if fixture_body.progress != 0.0 or not _ray_hits_fixture():
            print("DOOR_FIXTURE reset ray=",_ray_hits_fixture()," progress=",fixture_body.progress)
            return false
        fixture_result = true
        fixture_body.queue_free()
        print("ALIENPORT_DOOR_FIXTURE_PASS closed_collision=true open_clear=true blocked_close=true completion=true reset=true")
        return true
    fixture_body.step(delta)
    return true
