extends Node3D
# Automated physical objective sequence, isolated from the normal combat round.
var progress: Node3D
var nav: Node3D
var actor: CharacterBody3D
var path := PackedVector3Array()
var cursor := 0
var phase := -1
var stalled := 0
var best := INF
var ticks := 0
var walked := 0.0
var previous := Vector3.ZERO
var result := 0
var detour := Vector3.ZERO
var detour_ticks := 0
var recoveries := 0

func configure(p: Node3D,n: Node3D,a: CharacterBody3D) -> void:
    progress = p
    nav = n
    actor = a
    previous = actor.global_position

func step(delta: float,health: int=100) -> Vector2:
    if result != 0:
        return Vector2.ZERO
    ticks += 1
    walked += previous.distance_to(actor.global_position)
    previous = actor.global_position
    progress.step(delta,health,actor.global_position)
    if progress.finished:
        result = 1
        print("ALIENPORT_FOREST_WALK_PASS panels=",progress.index," walked_m=",walked," ticks=",ticks)
        return Vector2.ZERO
    if ticks > 12000:
        return fail("total timeout")
    if progress.index != phase:
        phase = progress.index
        detour_ticks = 0
        cursor = 0
        stalled = 0
        best = INF
        var approach: Dictionary = nav.approach(actor.global_position,progress.target_bounds(),1.09 if phase<5 else .2)
        path = approach.get("path",PackedVector3Array())
        print("ALIENPORT_FOREST_LEG phase=",phase," points=",path.size()," length=",approach.get("length",0)," target=",approach.get("point",Vector3.ZERO))
        if path.is_empty():
            return fail("no approach")
    if progress.nearby(actor.global_position):
        if progress.hack_left <= 0 and not progress.interact(actor.global_position):
            return fail("interaction rejected")
        return Vector2.ZERO
    if detour_ticks > 0:
        detour_ticks -= 1
        var d := detour-actor.global_position
        var planar := Vector2(d.x,d.z)
        if planar.length()>.12 and detour_ticks>0:
            return planar.normalized()
        detour_ticks = 0
    while cursor < path.size():
        var d := path[cursor]-actor.global_position
        var tolerance := .055 if cursor == path.size()-1 else .28
        if Vector2(d.x,d.z).length() > tolerance or absf(d.y)>1.4:
            break
        cursor += 1
        stalled = 0
        best = INF
    if cursor >= path.size():
        if phase == 5:
            stalled += 1
            if stalled > 150:
                return fail("escape not completed")
            return Vector2.ZERO
        return fail("approach outside interaction")
    var offset := path[cursor]-actor.global_position
    var distance := Vector2(offset.x,offset.z).length()
    if distance<best-.025:
        best = distance
        stalled = 0
    else:
        stalled += 1
    if stalled>30 and cursor<path.size()-1:
        var recovery := _recover()
        if recovery.length_squared()>.01:
            return recovery
    if stalled>210:
        for i in range(actor.get_slide_collision_count()):
            var collision := actor.get_slide_collision(i)
            print("ALIENPORT_WALK_COLLISION collider=",collision.get_collider().name," normal=",collision.get_normal()," position=",collision.get_position())
        return fail("physical obstacle")
    return Vector2(offset.x,offset.z).limit_length(.85) / .85 if cursor == path.size()-1 else Vector2(offset.x,offset.z).normalized()

func fail(reason: String) -> Vector2:
    result = -1
    print("ALIENPORT_FOREST_WALK_BLOCKED reason=",reason," phase=",phase," cursor=",cursor,"/",path.size()," position=",actor.global_position," waypoint=",path[cursor] if cursor<path.size() else Vector3.ZERO," walked=",walked)
    return Vector2.ZERO

func _clear_leg(direction: Vector3, distance: float) -> bool:
    # Raised sweep avoids treating harmless floor contacts as a wall; actual movement
    # still uses the normal capsule and the step helper, never a teleport.
    var pose := actor.global_transform.translated(Vector3.UP*.08)
    if actor.test_move(pose,direction*distance,null,.001,false):
        return false
    var space := get_world_3d().direct_space_state
    for fraction in [.5,1.0]:
        var point: Vector3 = actor.global_position+direction*distance*float(fraction)
        var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*.35,point-Vector3.UP*1.3,1)
        ray.hit_back_faces = true
        var floor := space.intersect_ray(ray)
        if floor.is_empty() or floor.normal.y<.67 or absf(floor.position.y-(actor.global_position.y-.61))>.38:
            return false
    return true

func _recover() -> Vector2:
    var pos := actor.global_position
    # Search later corners first; allow a shortcut only over sampled walkable floor.
    for k in range(mini(cursor+5,path.size()-1),cursor,-1):
        var d := path[k]-pos
        d.y = 0
        if d.length()<.1 or d.length()>2.0 or not _clear_leg(d.normalized(),d.length()):
            continue
        print("ALIENPORT_WALK_RECOVER skip=",cursor,"->",k)
        cursor = k
        stalled = 0
        best = INF
        recoveries += 1
        return Vector2(d.x,d.z).normalized()
    if recoveries>=24:
        return Vector2.ZERO
    var goal := path[mini(cursor+2,path.size()-1)]
    var desired := Vector3(goal.x-pos.x,0,goal.z-pos.z).normalized()
    if desired.length_squared()<.01:
        return Vector2.ZERO
    var score := INF
    var selected := Vector3.ZERO
    for angle in [.0,.45,-.45,.9,-.9,1.57,-1.57,2.35,-2.35,PI]:
        var candidate := desired.rotated(Vector3.UP,float(angle))
        if not _clear_leg(candidate,.65):
            continue
        var point := pos+candidate*.65
        if point.distance_to(detour)<.18:
            continue
        var cost := point.distance_to(goal)+absf(angle)*.12
        if cost<score:
            score=cost
            selected=point
    if score==INF:
        return Vector2.ZERO
    detour=selected
    detour_ticks=24
    recoveries+=1
    print("ALIENPORT_WALK_RECOVER detour=",detour," cursor=",cursor)
    var d:=detour-pos
    return Vector2(d.x,d.z).normalized()
