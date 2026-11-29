extends Node3D
# Diagnostic only: traverse real geometry using the actual player controller.
var path := PackedVector3Array()
var cursor := 0
var ticks := 0
var stalled := 0
var last_distance := INF
var walked := 0.0
var previous := Vector3.ZERO
var started := false
var result := 0

func configure(nav: Node3D, actor: CharacterBody3D, dest: Vector3) -> bool:
    path = nav.route(actor.global_position,dest)
    previous = actor.global_position
    started = path.size() > 1
    print("ALIENPORT_TRAVERSE_START points=",path.size()," destination=",dest)
    return started

func direction(actor: CharacterBody3D) -> Vector2:
    if not started or result != 0:
        return Vector2.ZERO
    ticks += 1
    walked += actor.global_position.distance_to(previous)
    previous = actor.global_position
    while cursor < path.size():
        var delta := path[cursor]-actor.global_position
        if Vector2(delta.x,delta.z).length() > .32 or absf(delta.y) > 1.4:
            break
        cursor += 1
        stalled = 0
        last_distance = INF
    if cursor >= path.size():
        result = 1
        print("ALIENPORT_TRAVERSE_PASS walked_m=",walked," ticks=",ticks," end=",actor.global_position)
        return Vector2.ZERO
    if ticks % 300 == 0:
        print("ALIENPORT_TRAVERSE_PROGRESS point=",cursor,"/",path.size()," walked_m=",walked," pos=",actor.global_position)
    var offset := path[cursor]-actor.global_position
    var distance := Vector2(offset.x,offset.z).length()
    if distance < last_distance-.025:
        last_distance = distance
        stalled = 0
    else:
        stalled += 1
    if stalled > 150 or ticks > 3300:
        result = -1
        print("ALIENPORT_TRAVERSE_BLOCKED point=",cursor,"/",path.size()," walked_m=",walked," position=",actor.global_position," target=",path[cursor]," grounded=",actor.is_on_floor()," ticks=",ticks)
        return Vector2.ZERO
    return Vector2(offset.x,offset.z).normalized()
