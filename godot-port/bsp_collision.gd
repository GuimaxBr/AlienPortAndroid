extends Node3D
# Additional BSP collision only; render trimesh remains the floor/displacement fallback.
# Layer 8: player-only clip; 16: enemy-only clip; 32: shared actor clip.
const PLAYER_CLIP:=8
const ENEMY_CLIP:=16
const BOTH_CLIP:=32
const PLAYER_MASK:=PLAYER_CLIP|BOTH_CLIP
const ENEMY_MASK:=ENEMY_CLIP|BOTH_CLIP
var groups: Dictionary={}
var glass: Dictionary={}
var events: Node3D
var world_count:=0
var entity_count:=0
var broken_count:=0
var visual_count:=0
var enabled:=false

func _points(row: Dictionary) -> PackedVector3Array:
    var out:=PackedVector3Array()
    for v in row.get("points",[]):
        if not v is Array or v.size()!=3:
            return PackedVector3Array()
        var p:=Vector3(float(v[0]),float(v[1]),float(v[2]))
        if not p.is_finite() or p.length()>20000:
            return PackedVector3Array()
        out.append(p)
    return out

func _body(layer: int,parent: Node3D,label: String) -> StaticBody3D:
    var body:=StaticBody3D.new()
    body.name=label
    body.collision_layer=layer
    body.collision_mask=0
    parent.add_child(body)
    return body

func _hull(body: StaticBody3D,row: Dictionary) -> bool:
    var pts:=_points(row)
    if pts.size()<4 or pts.size()>256:
        return false
    var shape:=ConvexPolygonShape3D.new()
    shape.points=pts
    var col:=CollisionShape3D.new()
    col.shape=shape
    body.add_child(col)
    return true

func _clip_layer(contents: int) -> int:
    var player_only:=bool(contents&0x10000)
    var enemy_only:=bool(contents&0x20000)
    if player_only and enemy_only:
        return BOTH_CLIP
    if player_only:
        return PLAYER_CLIP
    if enemy_only:
        return ENEMY_CLIP
    return 0

func configure(data: Dictionary,io: Node3D) -> bool:
    events=io
    var rows: Array=data.get("world",[])
    if rows.size()>4096:
        return false
    # Original visible triangle floor remains. Add only actor-specific clip volumes.
    for row in rows:
        var contents:=int(row.get("contents",0))
        if contents&11:
            continue
        var layer:=_clip_layer(contents)
        if layer==0:
            continue
        if not groups.has(layer):
            groups[layer]=_body(layer,self,"BSPClip%d"%layer)
        if _hull(groups[layer],row):
            world_count+=1
    for row in data.get("entities",[]):
        var cls:=String(row.get("cls",""))
        if cls!="func_brush" and cls!="func_breakable":
            continue
        var id:=int(row.get("id",-1))
        var angles: Array=row.get("angles",[])
        if angles.size()!=3 or absf(float(angles[0]))+absf(float(angles[1]))+absf(float(angles[2]))>.001:
            continue
        var keys: Dictionary=row.get("keys",{})
        if not String(keys.get("parentname","")).is_empty():
            continue
        # Source brush model planes are already in BSP coordinates for unrotated entities.
        var layer:=1
        if cls=="func_brush":
            var solidity:=int(keys.get("solidity",0))
            if solidity==1:
                continue
            # Clip-only brush colliders must not intercept weapon rays.
            layer=0
            for h in row.get("hulls",[]):
                var flags:=int(h.get("contents",0))
                if flags&11:
                    layer=1
                    break
                layer|=_clip_layer(flags)
            if layer==0:
                continue
        var body:=_body(layer,self,"BSPBrush%d"%id)
        var count:=0
        for h in row.get("hulls",[]):
            if _hull(body,h):
                count+=1
        if count==0:
            body.queue_free()
            continue
        entity_count+=1
        if cls=="func_breakable":
            body.set_meta("breakable_id",id)
            glass[id]={"body":body,"health":maxi(1,int(keys.get("health",1))),"hp":maxi(1,int(keys.get("health",1))),"broken":false,"layer":layer,"trigger_only":(int(keys.get("spawnflags",0))&1)!=0}
        else:
            body.collision_layer=0 if int(keys.get("startdisabled",0))!=0 else layer
    _attach_visuals(String(data.get("map_sha256","")))
    enabled=true
    print("ALIENPORT_BSP_COLLISION clips=",world_count," brush_entities=",entity_count," breakables=",glass.size()," visuals=",visual_count)
    return true

func _attach_visuals(digest: String) -> void:
    if not FileAccess.file_exists("res://brush_visuals.json"):
        return
    var meta: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://brush_visuals.json"))
    if not meta is Dictionary or meta.get("map_sha256")!=digest:
        return
    if not ResourceLoader.exists("res://brush_visuals.glb","PackedScene"):
        return
    var scene:=load("res://brush_visuals.glb") as PackedScene
    if scene==null:
        return
    var visuals:=scene.instantiate()
    add_child(visuals)
    for row in meta.get("entities",[]):
        var id:=int(row.id)
        if not glass.has(id):
            continue
        var mesh:=visuals.find_child("breakable_"+str(id),true,false) as Node3D
        if mesh!=null:
            glass[id].visual=mesh
            visual_count+=1

func damage(id: int,amount: int) -> bool:
    if not glass.has(id) or glass[id].broken:
        return false
    var row: Dictionary=glass[id]
    if bool(row.get("trigger_only",false)):
        return false
    row.hp=maxi(0,int(row.hp)-maxi(0,amount))
    if row.hp==0:
        if events!=null:
            events.break_brush(id)
        _break(id)
    return true

func _break(id: int) -> void:
    var row: Dictionary=glass[id]
    if row.broken:
        return
    row.broken=true
    row.body.collision_layer=0
    if is_instance_valid(row.get("visual")):
        row.visual.hide()
    broken_count+=1

func step() -> void:
    if events==null:
        return
    for id in glass:
        if events.broken_brushes.has(id):
            _break(id)

func reset() -> void:
    broken_count=0
    for row in glass.values():
        row.broken=false
        row.hp=row.health
        row.body.collision_layer=row.layer
        if is_instance_valid(row.get("visual")):
            row.visual.show()

func self_test() -> bool:
    var pts: Array=[]
    for x in [0,1]:
        for y in [0,1]:
            for z in [0,1]:
                pts.append([x,y,z])
    var body:=_body(1,self,"BrushFixture")
    var ok:=_hull(body,{"points":pts})
    ok=ok and _clip_layer(0x8010000)==PLAYER_CLIP and _clip_layer(0x8020000)==ENEMY_CLIP and _clip_layer(0x8030000)==BOTH_CLIP
    glass[-1]={"body":body,"health":10,"hp":10,"broken":false,"layer":1}
    damage(-1,4)
    ok=ok and body.collision_layer==1 and glass[-1].hp==6
    damage(-1,6)
    ok=ok and body.collision_layer==0 and broken_count==1
    reset()
    ok=ok and body.collision_layer==1 and glass[-1].hp==10
    glass[-1].trigger_only=true
    ok=ok and not damage(-1,100) and body.collision_layer==1
    _break(-1)
    ok=ok and body.collision_layer==0
    glass.erase(-1)
    broken_count=0
    body.queue_free()
    print("ALIENPORT_BSP_COLLISION_FIXTURE ","PASS" if ok else "FAIL")
    return ok

func physics_fixture() -> bool:
    # Isolated fixture beyond the bounds of this map, no live asset modifications.
    var base:=Vector3(500,500,500)
    var body:=_body(PLAYER_CLIP,self,"ClipPhysicsFixture")
    body.position=base
    var points: Array=[]
    for x in [0,1]:
        for y in [0,1]:
            for z in [0,1]:
                points.append([x,y,z])
    if not _hull(body,{"points":points}):
        body.queue_free()
        return false
    await get_tree().physics_frame
    await get_tree().physics_frame
    var from:=base+Vector3(-1,.5,.5)
    var to:=base+Vector3(2,.5,.5)
    var space:=get_world_3d().direct_space_state
    var player_hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,PLAYER_MASK))
    var enemy_hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,ENEMY_MASK))
    var shot_hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1|4))
    var ok: bool=not player_hit.is_empty() and player_hit.collider==body and enemy_hit.is_empty() and shot_hit.is_empty()
    body.queue_free()
    print("ALIENPORT_BSP_PHYSICS_FIXTURE ","PASS" if ok else "FAIL")
    return ok
