extends Node3D
# Additional authored map models; no physical ragdolls or turret gameplay yet.
var entries: Dictionary={}
const PICKUP_TYPES=["asw_pickup_fire_extinguisher","asw_pickup_medkit","asw_pickup_pdw","asw_pickup_welder","asw_ammo_drop"]
var roots: Array[Node3D]=[]
var pickup_count:=0
var pickup_settled:=0
var corpse_count:=0
var turret_count:=0
var settled:=0

func _link(scene: Node3D,rows: Array) -> bool:
    var next: Dictionary=entries.duplicate()
    if rows.size()>64:
        return false
    for row in rows:
        if not row is Dictionary:
            return false
        var id:=int(row.get("id",-1))
        var cls:=String(row.get("cls",""))
        if id<0 or next.has(id) or (cls not in ["asw_client_corpse","asw_remote_turret"] and cls not in PICKUP_TYPES):
            return false
        var mesh:=scene.find_child("extra_"+str(id),true,false) as MeshInstance3D
        if mesh==null or mesh.mesh==null:
            return false
        next[id]={"node":mesh,"cls":cls,"authored":mesh.transform,"name":String(row.get("name","")),"keys":row.get("keys",{})}
    entries=next
    corpse_count=0
    turret_count=0
    pickup_count=0
    for row in entries.values():
        if row.cls=="asw_client_corpse":
            corpse_count+=1
        elif row.cls=="asw_remote_turret":
            turret_count+=1
        else:
            pickup_count+=1
    return true

func configure(digest: String) -> bool:
    if not _load_layout(digest,"extra_models") or not _load_layout(digest,"original_pickups"):
        return false
    print("ALIENPORT_EXTRA_MODELS corpses=",corpse_count," turrets=",turret_count," pickups=",pickup_count)
    return true

func _load_layout(digest: String,stem: String) -> bool:
    if not FileAccess.file_exists("res://"+stem+".json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://"+stem+".json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or not data.get("entities") is Array:
        return false
    if not ResourceLoader.exists("res://"+stem+".glb","PackedScene"):
        return false
    var scene:=load("res://"+stem+".glb") as PackedScene
    if scene==null:
        return false
    var node:=scene.instantiate() as Node3D
    if node==null:
        return false
    add_child(node)
    if not _link(node,data.entities):
        remove_child(node)
        node.queue_free()
        return false
    roots.append(node)
    return true

func settle_corpses() -> void:
    # Preserve the original orientation/XY coordinates. Only approximate the
    # initial ragdoll fall by positioning the rigid mesh above a walkable floor.
    settled=0
    pickup_settled=0
    var space:=get_world_3d().direct_space_state
    for row in entries.values():
        var corpse: bool=row.cls=="asw_client_corpse"
        var movable_pickup: bool=String(row.cls).begins_with("asw_pickup_") and String(row.keys.get("FreezePickup","0")).to_lower() not in ["1","yes","true"]
        if not corpse and not movable_pickup:
            continue
        var mesh: MeshInstance3D=row.node
        mesh.transform=row.authored
        var p:=mesh.global_position
        var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.15,p-Vector3.UP*6.0,1)
        q.hit_back_faces=true
        var hit:=space.intersect_ray(q)
        if hit.is_empty() or hit.normal.y<.65 or String(hit.collider.name)!="WorldCollision":
            continue
        var bounds:=mesh.get_aabb()
        var low:=INF
        for i in range(8):
            low=minf(low,(mesh.global_transform*bounds.get_endpoint(i)).y)
        var floor: Vector3=hit.position
        var offset:=floor.y+.025-low
        if absf(offset)>6:
            continue
        mesh.global_position.y+=offset
        if corpse:
            settled+=1
        else:
            pickup_settled+=1
    if pickup_count>0:
        print("ALIENPORT_PICKUP_SETTLE count=",pickup_settled," total=",pickup_count," approximate=true")
    if corpse_count>0:
        print("ALIENPORT_CORPSE_SETTLE count=",settled," total=",corpse_count," approximate=true")

func self_test() -> bool:
    var root:=Node3D.new()
    add_child(root)
    var mesh:=MeshInstance3D.new()
    mesh.name="extra_155"
    mesh.mesh=BoxMesh.new()
    root.add_child(mesh)
    var ok:=not _link(root,[{"id":156,"cls":"asw_client_corpse"}])
    ok=ok and _link(root,[{"id":155,"cls":"asw_client_corpse"}]) and corpse_count==1 and turret_count==0
    ok=ok and not _link(root,[{"id":155,"cls":"asw_client_corpse"},{"id":155,"cls":"asw_client_corpse"}])
    var pickup:=MeshInstance3D.new()
    pickup.name="extra_37"
    pickup.mesh=BoxMesh.new()
    root.add_child(pickup)
    ok=ok and _link(root,[{"id":37,"cls":"asw_pickup_fire_extinguisher","keys":{"FreezePickup":"1"}}]) and pickup_count==1 and corpse_count==1
    ok=ok and entries[37].keys.get("FreezePickup")=="1"
    entries.clear()
    pickup_count=0
    corpse_count=0
    turret_count=0
    root.queue_free()
    print("ALIENPORT_EXTRA_MODELS_FIXTURE ","PASS" if ok else "FAIL")
    return ok
