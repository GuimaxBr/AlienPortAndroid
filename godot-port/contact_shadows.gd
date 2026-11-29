extends Node3D
# Contact shadows projected onto actual nearby floor; no shadow atlas on mobile.
const ShadowShader=preload("res://contact_shadow.gdshader")
const LIMIT=9
var cards: Array[MeshInstance3D]=[]
var cooldown:=0.0
var active_count:=0
var peak:=0

func _ready() -> void:
    var quad:=QuadMesh.new()
    quad.size=Vector2.ONE
    var mat:=ShaderMaterial.new()
    mat.shader=ShadowShader
    for i in range(LIMIT):
        var card:=MeshInstance3D.new()
        card.mesh=quad
        card.material_override=mat
        card.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        card.hide()
        add_child(card)
        cards.append(card)

func reset() -> void:
    cooldown=0
    active_count=0
    for card in cards:
        card.hide()

func step(delta: float,player: CharacterBody3D,enemies: Array) -> void:
    cooldown-=delta
    if cooldown>0:
        return
    cooldown=.05
    var actors: Array=[player]
    for enemy in enemies:
        if is_instance_valid(enemy) and enemy.global_position.distance_squared_to(player.global_position)<400:
            actors.append(enemy)
    active_count=0
    for i in range(LIMIT):
        var card:=cards[i]
        if i>=actors.size() or not is_instance_valid(actors[i]):
            card.hide()
            continue
        var actor: CharacterBody3D=actors[i]
        var ray:=PhysicsRayQueryParameters3D.create(actor.global_position+Vector3.UP*.1,actor.global_position-Vector3.UP*2.5,1)
        ray.hit_back_faces=true
        var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
        if hit.is_empty() or hit.normal.y<.55:
            card.hide()
            continue
        var up: Vector3=hit.normal
        var right:=Vector3.RIGHT.slide(up).normalized()
        var forward:=up.cross(right).normalized()
        var radius:=.36
        for child in actor.get_children():
            if child is CollisionShape3D and child.shape is CapsuleShape3D:
                radius=child.shape.radius*1.5
                break
        var distance:=actor.global_position.distance_to(hit.position)
        var size:=clampf(radius*2.0+maxf(0,distance-.8)*.35,.4,2.2)
        card.global_transform=Transform3D(Basis(right*size,forward*size,up),hit.position+up*.022)
        card.show()
        active_count+=1
    peak=maxi(peak,active_count)

func shader_fixture() -> bool:
    var vp:=SubViewport.new()
    vp.size=Vector2i(64,64)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var cam:=Camera3D.new()
    cam.projection=Camera3D.PROJECTION_ORTHOGONAL
    cam.size=2
    cam.position=Vector3(0,0,2)
    vp.add_child(cam)
    cam.current=true
    var env:=WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color.WHITE
    vp.add_child(env)
    var panel:=MeshInstance3D.new()
    panel.mesh=cards[0].mesh
    panel.material_override=cards[0].material_override
    vp.add_child(panel)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var image:=vp.get_texture().get_image()
    var center:=image.get_pixel(32,32)
    var outside:=image.get_pixel(0,0)
    vp.queue_free()
    var ok:=center.r<outside.r-.2 and outside.r>.9 and cards.size()==LIMIT
    print("ALIENPORT_CONTACT_SHADOW_SHADER ","PASS" if ok else "FAIL"," center=",center," outside=",outside)
    return ok
