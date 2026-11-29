extends Node3D
# Lightweight telegraphed area attacks. Independent from imported models.
const MAX_HAZARDS := 8
var hazards: Array[Dictionary] = []
var impacts := 0
var hits := 0
var blocked := 0
var ring_mesh: TorusMesh
var orb_mesh: SphereMesh
var warning: StandardMaterial3D
var flash: StandardMaterial3D

func _ready() -> void:
    ring_mesh = TorusMesh.new()
    ring_mesh.inner_radius = .94
    ring_mesh.outer_radius = 1.0
    ring_mesh.rings = 8
    ring_mesh.ring_segments = 32
    orb_mesh = SphereMesh.new()
    orb_mesh.radius = .12
    orb_mesh.height = .24
    orb_mesh.radial_segments = 8
    orb_mesh.rings = 4
    warning = _material(Color(1,.45,.08))
    flash = _material(Color(.65,1,.15))

func _material(color: Color) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = color
    return mat

func launch(origin: Vector3, target: Vector3, radius: float, delay: float, damage: int, lob: bool) -> bool:
    if hazards.size()>=MAX_HAZARDS or not origin.is_finite() or not target.is_finite() or delay<=0 or radius<=0:
        return false
    var ray := PhysicsRayQueryParameters3D.create(target+Vector3.UP*.4,target-Vector3.UP*3,1)
    ray.hit_back_faces=true
    var floor := get_world_3d().direct_space_state.intersect_ray(ray)
    if floor.is_empty() or floor.normal.y<.55:
        return false
    var point: Vector3 = floor.position+Vector3.UP*.07
    var ring := MeshInstance3D.new()
    ring.mesh=ring_mesh
    ring.material_override=warning
    add_child(ring)
    ring.global_position=point
    ring.scale=Vector3(radius,1,radius)
    var orb := MeshInstance3D.new()
    orb.mesh=orb_mesh
    orb.material_override=flash
    add_child(orb)
    orb.global_position=origin
    orb.visible=lob
    hazards.append({"point":point,"origin":origin,"radius":radius,"duration":delay,"left":delay,"damage":damage,"ring":ring,"orb":orb,"lob":lob,"done":false})
    return true

func blast_damage(point: Vector3, target: Vector3, radius: float, damage: int) -> int:
    var offset := target-point
    if absf(offset.y)>1.8 or Vector2(offset.x,offset.z).length()>radius:
        return 0
    var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*.45,target,1)
    ray.hit_back_faces=true
    if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
        return 0
    return damage

func step(delta: float, combat: Node3D) -> void:
    for i in range(hazards.size()-1,-1,-1):
        var h: Dictionary=hazards[i]
        h.left=float(h.left)-delta
        if bool(h.done):
            if float(h.left)<=0:
                h.ring.queue_free()
                h.orb.queue_free()
                hazards.remove_at(i)
            continue
        var t := clampf(1.0-float(h.left)/float(h.duration),0,1)
        if bool(h.lob):
            var origin: Vector3=h.origin
            var target: Vector3=h.point
            var next := origin.lerp(target,t)+Vector3.UP*sin(PI*t)*2.4
            var previous: Vector3=h.orb.global_position
            if previous.distance_squared_to(next)>.000001:
                var query := PhysicsRayQueryParameters3D.create(previous,next,1)
                query.hit_back_faces=true
                var hit := get_world_3d().direct_space_state.intersect_ray(query)
                if not hit.is_empty():
                    # A roof/wall intercepts the lob; no damage beyond the obstruction.
                    blocked+=1
                    h.ring.queue_free()
                    h.orb.queue_free()
                    hazards.remove_at(i)
                    continue
            h.orb.global_position=next
        if float(h.left)<=0:
            impacts+=1
            if is_instance_valid(combat.dynamic_lights):
                combat.dynamic_lights.pulse(Vector3(h.point)+Vector3.UP*.35,Color(.68,1,.25),float(h.radius)*2,2.0,.22,3)
            var damage := blast_damage(h.point,combat.player.global_position,h.radius,h.damage)
            if damage>0:
                hits+=1
                combat.apply_player_damage(damage,h.point)
            h.done=true
            h.left=.18
            h.ring.material_override=flash
            h.orb.visible=true
            h.orb.global_position=h.point+Vector3.UP*.3
            h.orb.scale=Vector3.ONE*float(h.radius)*3.0

func clear() -> void:
    for h in hazards:
        h.ring.queue_free()
        h.orb.queue_free()
    hazards.clear()
    impacts=0
    hits=0
    blocked=0
