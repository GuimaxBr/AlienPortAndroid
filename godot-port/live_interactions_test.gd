extends Node3D
# Tests on the installed map, not a synthetic floor. Navigation is probed;
# a separate test actor is positioned at each valid interaction approach.
func _length(path: PackedVector3Array) -> float:
    var n:=0.0
    for i in range(1,path.size()):
        n+=path[i].distance_to(path[i-1])
    return n

func _clear(point: Vector3,actor: CharacterBody3D) -> bool:
    var space:=get_world_3d().direct_space_state
    var q:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.25,point-Vector3.UP*1.4,1)
    q.hit_back_faces=true
    var hit:=space.intersect_ray(q)
    if hit.is_empty() or hit.normal.y<.65:
        return false
    var capsule:=CapsuleShape3D.new()
    capsule.radius=.30
    capsule.height=1.20
    var shape:=PhysicsShapeQueryParameters3D.new()
    shape.shape=capsule
    shape.transform=Transform3D(Basis.IDENTITY,Vector3(hit.position)+Vector3.UP*.65)
    shape.collision_mask=1|8|32
    shape.exclude=[actor.get_rid()]
    return space.intersect_shape(shape,1).is_empty()

func _approach(nav: Node3D,actor: CharacterBody3D,bounds: AABB,margin: float,accept: Callable) -> Dictionary:
    var candidate: Dictionary=nav.approach(actor.global_position,bounds,margin)
    if not candidate.is_empty() and accept.call(candidate.point) and _clear(candidate.point,actor):
        return candidate
    var best:=INF
    var result: Dictionary={}
    for j in range(51):
        var r:=float(j%17)
        var angle:=TAU*(r-1)/8.0
        var dist:=.65*ceilf(r/8)
        var center:=bounds.get_center()
        var trial:=Vector3(center.x,bounds.position.y+[-1.0,-.4,.2][j/17],center.z)
        if r>0:
            trial+=Vector3(cos(angle),0,sin(angle))*dist
        var floor:=NavigationServer3D.map_get_closest_point(nav.nav_map,trial)
        var point:=floor+Vector3.UP*.61
        if not accept.call(point) or not _clear(point,actor):
            continue
        var path: PackedVector3Array=nav.route(actor.global_position,point)
        if path.is_empty():
            continue
        var cost:=_length(path)
        if cost<best:
            best=cost
            result={"point":point,"path":path,"length":cost}
    return result

func run(nav: Node3D,actor: CharacterBody3D,items: Node3D,computers: Node3D,atmosphere: Node3D,doors: Node3D) -> bool:
    if computers.computers.is_empty() or items.entries.is_empty():
        print("ALIENPORT_LIVE_INTERACTIONS skip=private_resources_absent")
        return true
    var ok:=true
    var dummy:=CharacterBody3D.new()
    add_child(dummy)
    var combat:=preload("res://combat.gd").new()
    add_child(combat)
    var real_events: Node3D=computers.events
    var isolated:=preload("res://map_events.gd").new()
    add_child(isolated)
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_events.json"))
    isolated.configure(data)
    computers.events=isolated
    var accessible:=0
    var mail_count:=0
    for id in computers.computers:
        var bounds: AABB=computers.computers[id].bounds
        var approach:=_approach(nav,actor,bounds,1.09,func(p):return computers._near(p)==id)
        if approach.is_empty():
            print("ALIENPORT_LIVE_COMPUTER id=",id," reachable=false")
            ok=false
            continue
        dummy.global_position=approach.point
        var used: bool=computers.interact(dummy.global_position)
        if id==879:
            computers.step(2.0,dummy,combat)
            used=used and computers.turret_active() and computers.turret_view.is_current() and computers.limits==Vector2(40,60)
            used=used and isolated.pending.any(func(o):return o.output.id==879 and o.output.event=="OnComputerHackCompleted")
            var space:=get_world_3d().direct_space_state
            var origin: Vector3=computers.turret_view.global_position
            var direction: Vector3=-computers.turret_view.global_basis.z
            var ray:=PhysicsRayQueryParameters3D.create(origin,origin+direction*30,1)
            var hit:=space.intersect_ray(ray)
            print("ALIENPORT_LIVE_TURRET camera=",origin," forward=",direction," clear_m=",origin.distance_to(hit.position) if not hit.is_empty() else 30)
        else:
            var messages: Array=computers.computers[id].mail.get("messages",[])
            used=used and computers.mode=="mail" and not messages.is_empty()
            if used:
                for m in messages:
                    used=used and computers.mail_body.text==String(m.body)
                    computers._next_mail()
                mail_count+=messages.size()
        print("ALIENPORT_LIVE_COMPUTER id=",id," reachable=true length=",approach.length," interaction=",used)
        ok=ok and used
        accessible+=1
        computers.leave()
    computers.reset()
    computers.events=real_events
    var pickup_count:=0
    var used_count:=0
    for id in items.entries:
        var row: Dictionary=items.entries[id]
        var node: MeshInstance3D=row.node
        var center:=node.global_transform*node.get_aabb().get_center()
        var bounds:=AABB(center-Vector3.ONE*.1,Vector3.ONE*.2)
        var approach:=_approach(nav,actor,bounds,1.39,func(p):return items._nearest(p)==id)
        if approach.is_empty():
            print("ALIENPORT_LIVE_ITEM id=",id," cls=",row.cls," reachable=false position=",center)
            ok=false
            continue
        pickup_count+=1
        var used:=false
        if id==206:
            combat.health=40
            used=items.interact(approach.point,combat) and items.use_medkit(combat)
            for i in range(50):
                items.step(.1,combat)
            used=used and combat.health==90 and not node.visible
            used_count+=int(used)
            ok=ok and used
        elif id==476:
            combat.reserve=96
            used=items.interact(approach.point,combat) and row.units==80 and combat.reserve==120
            used_count+=int(used)
            ok=ok and used
        elif id==37 or id==200:
            items.extinguisher_ammo=0
            used=items.interact(approach.point,combat) and items.extinguisher_ammo==200 and not node.visible
            used_count+=int(used)
            ok=ok and used
        elif id==207:
            used=items.interact(approach.point,combat) and combat.pdw_owned and combat.saved_pdw==Vector2i(1,400) and not node.visible
            used_count+=int(used)
            ok=ok and used
        elif id==475:
            used=items.interact(approach.point,combat) and items.welder_owned and not node.visible
            used_count+=int(used)
            ok=ok and used
        print("ALIENPORT_LIVE_ITEM id=",id," cls=",row.cls," reachable=true length=",approach.length," used=",used)
    # Verify extinguishing an actual BSP fire with a clear ray, rather than
    # assuming the equipped item or particle emitter proves functionality.
    var fire_ok:=false
    for e in atmosphere.entries:
        if not e.fire or not e.initial:
            continue
        var target: Vector3=e.point+Vector3.UP*minf(.55,float(e.size)*.45)
        for j in range(8):
            var angle:=TAU*float(j)/8
            var origin:=target+Vector3(cos(angle),.3,sin(angle))*1.0
            var ray:=PhysicsRayQueryParameters3D.create(origin,target,1)
            ray.hit_back_faces=true
            if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
                continue
            var before: int=items.extinguisher_ammo
            for k in range(6):
                items.tool_cooldown=0
                items.use_extinguisher(origin,target-origin,atmosphere)
            fire_ok=atmosphere.fire_heat[e.id]==0 and items.extinguisher_ammo==before-6
            if fire_ok:
                print("ALIENPORT_LIVE_EXTINGUISH_PASS id=",e.id," consumed=6")
                break
        if fire_ok:
            break
    # Restore only the fire states touched by this isolated test.
    for e in atmosphere.entries:
        if e.fire:
            atmosphere.events.atmosphere_state.erase(e.id)
    atmosphere.reset()
    ok=ok and fire_ok
    var weld_ok:=false
    for id in doors.bodies:
        var door: AnimatableBody3D=doors.bodies[id]
        if bool(door.get_meta("named",false)) or doors.events.locks.has(id):
            continue
        var point: Vector3=door.closed_transform*door.shape_node.position
        if door.progress>.01:
            continue
        if not doors.weld(point,4.0,true):
            continue
        var selected: int=doors.nearby(point)
        weld_ok=float(doors.seals.get(selected,0))==1 and not doors.interact(point)
        weld_ok=weld_ok and doors.weld(point,2.0,false) and float(doors.seals.get(selected,0))==0
        print("ALIENPORT_LIVE_WELD_", "PASS" if weld_ok else "FAIL"," id=",selected)
        break
    doors.seals.clear()
    doors.weld_hold.clear()
    ok=ok and weld_ok
    items.reset()
    dummy.queue_free()
    combat.queue_free()
    isolated.queue_free()
    print("ALIENPORT_LIVE_INTERACTIONS ","PASS" if ok else "FAIL"," computers=",accessible," mail=",mail_count," pickups=",pickup_count," used=",used_count)
    return ok
