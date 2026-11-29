extends Node3D
# Bounded visual-only interpretation of selected original map atmosphere entities.
const FlameShader=preload("res://ambient_flame.gdshader")
const MAX_ACTIVE := 8
const MAX_DISTANCE := 18.0
var entries: Array[Dictionary] = []
var slots: Array[Dictionary] = []
var events: Node3D
var refresh_left := 0.0
var active_count := 0
var extinguished:=0
var fire_heat: Dictionary={}
var fire_material: ShaderMaterial
var spark_material: StandardMaterial3D
var quad: QuadMesh
var spark_mesh: BoxMesh

func _ready() -> void:
    fire_material=ShaderMaterial.new()
    fire_material.shader=FlameShader
    quad=QuadMesh.new()
    quad.size=Vector2(.8,1.2)
    spark_material=StandardMaterial3D.new()
    spark_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    spark_material.albedo_color=Color(1,.65,.16)
    spark_mesh=BoxMesh.new()
    spark_mesh.size=Vector3(.025,.08,.025)
    for i in range(MAX_ACTIVE):
        var root:=Node3D.new()
        add_child(root)
        var fire:=Node3D.new()
        root.add_child(fire)
        for angle in [0.0,PI*.5]:
            var card:=MeshInstance3D.new()
            card.mesh=quad
            card.material_override=fire_material
            card.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            card.position.y=.6
            card.rotation.y=float(angle)
            fire.add_child(card)
        var sparks:=CPUParticles3D.new()
        sparks.emitting=false
        sparks.amount=12
        sparks.lifetime=.5
        sparks.mesh=spark_mesh
        sparks.material_override=spark_material
        sparks.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        sparks.direction=Vector3.UP
        sparks.spread=55
        sparks.gravity=Vector3(0,-5,0)
        sparks.initial_velocity_min=1.3
        sparks.initial_velocity_max=2.6
        root.add_child(sparks)
        root.hide()
        slots.append({"root":root,"fire":fire,"sparks":sparks,"id":-1})

func configure(data: Dictionary,io: Node3D) -> void:
    events=io
    entries.clear()
    for e in data.get("environment",[]):
        if entries.size()>=128:
            break
        var cls:=String(e.cls)
        if cls not in ["env_fire","env_spark","asw_env_spark"]:
            continue
        var p: Array=e.get("position",[])
        if p.size()!=3:
            continue
        var point:=Vector3(float(p[0]),float(p[1]),float(p[2]))
        if not point.is_finite():
            continue
        var keys: Dictionary=e.get("keys",{})
        # env_fire start-on flag; sparks require explicit map I/O.
        var initial:=cls=="env_fire" and (int(keys.get("spawnflags",0))&4)!=0
        # Source fire size is in map units; adapt to the shared 1.2m card.
        var size := clampf(float(keys.get("firesize",48.0)) * .0254 / 1.2,.2,4.0)
        var magnitude := clampf(float(keys.get("Magnitude",keys.get("magnitude",1))),1.0,3.0)
        var trail := clampf(float(keys.get("TrailLength",keys.get("traillength",1))),1.0,3.0)
        entries.append({"id":int(e.id),"point":point,"fire":cls=="env_fire","initial":initial,"size":size,"magnitude":magnitude,"trail":trail})
    reset()
    print("ALIENPORT_ATMOSPHERE linked=",entries.size())

func reset() -> void:
    refresh_left=0
    active_count=0
    extinguished=0
    fire_heat.clear()
    for e in entries:
        if e.fire:
            fire_heat[e.id]=maxf(1,float(e.size)*1.2/.0254)
    for slot in slots:
        _hide_slot(slot)

func spray(origin: Vector3,direction: Vector3) -> int:
    # Bounded approximation to Source extinguisher projectiles (no enemy damage).
    # Original fire_extscale=12. Only fires inside the spray cone and visible.
    if direction.length_squared()<.001:
        return 0
    var forward:=direction.normalized()
    var touched:=0
    for e in entries:
        if not e.fire or not bool(events.atmosphere_state.get(e.id,e.initial) if events!=null else e.initial) or float(fire_heat.get(e.id,0))<=0:
            continue
        var target: Vector3=e.point+Vector3.UP*minf(.55,float(e.size)*.45)
        var offset:=target-origin
        if offset.length()>5.0 or offset.length()<.05 or offset.normalized().dot(forward)<.82:
            continue
        var q:=PhysicsRayQueryParameters3D.create(origin,target,1)
        q.hit_back_faces=true
        if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
            continue
        fire_heat[e.id]=maxf(0,float(fire_heat[e.id])-12)
        touched+=1
        if fire_heat[e.id]==0:
            extinguished+=1
            if events!=null:
                events.atmosphere_state[e.id]=false
                events.emit_output(e.id,"OnExtinguished")
            for slot in slots:
                if slot.id==e.id:
                    _hide_slot(slot)
            refresh_left=0
    return touched

func _hide_slot(slot: Dictionary) -> void:
    slot.root.hide()
    slot.sparks.emitting=false
    slot.id=-1

func step(delta: float,point: Vector3) -> void:
    refresh_left-=delta
    if refresh_left>0:
        return
    refresh_left=.25
    var choices: Array[Dictionary]=[]
    for e in entries:
        var enabled:=bool(events.atmosphere_state.get(e.id,e.initial)) if events!=null else bool(e.initial)
        if not enabled or (e.fire and float(fire_heat.get(e.id,0))<=0):
            continue
        var pos: Vector3=e.point
        var distance:=point.distance_squared_to(pos)
        if distance<=MAX_DISTANCE*MAX_DISTANCE:
            choices.append({"entry":e,"distance":distance})
    choices.sort_custom(func(a,b):return a.distance<b.distance)
    choices.resize(mini(choices.size(),MAX_ACTIVE))
    var selected: Array[int]=[]
    for choice in choices:
        selected.append(int(choice.entry.id))
    for slot in slots:
        if int(slot.id)!=-1 and not selected.has(int(slot.id)):
            _hide_slot(slot)
    for choice in choices:
        var e: Dictionary=choice.entry
        var exists:=false
        for slot in slots:
            if int(slot.id)==int(e.id):
                exists=true
                break
        if exists:
            continue
        for slot in slots:
            if int(slot.id)!=-1:
                continue
            slot.id=int(e.id)
            slot.root.global_position=e.point
            slot.root.show()
            slot.fire.scale=Vector3.ONE*float(e.size)
            slot.sparks.amount=int(4*float(e.magnitude))
            slot.sparks.lifetime=.25+.125*float(e.trail)
            slot.sparks.initial_velocity_min=.9+.4*float(e.magnitude)
            slot.sparks.initial_velocity_max=1.5+.7*float(e.magnitude)
            slot.fire.visible=bool(e.fire)
            slot.sparks.visible=not bool(e.fire)
            slot.sparks.emitting=not bool(e.fire)
            break
    active_count=choices.size()

func self_test() -> bool:
    var rows: Array=[]
    for i in range(12):
        rows.append({"id":i,"cls":"env_fire","position":[i*.6,0,0],"keys":{"spawnflags":"4","firesize":"96"}})
    rows.append({"id":20,"cls":"env_spark","position":[0,0,0]})
    configure({"environment":rows},null)
    step(.3,Vector3.ZERO)
    if active_count!=8 or slots.size()!=8:
        return false
    for slot in slots:
        if int(slot.id)>=0 and not is_equal_approx(slot.fire.scale.x,96.0*.0254/1.2):
            return false
    step(.3,Vector3(100,0,0))
    if active_count!=0:
        return false
    for slot in slots:
        if slot.root.visible or slot.sparks.emitting:
            return false
    configure({"environment":[]},null)
    print("ALIENPORT_ATMOSPHERE_PASS pool=8 distance_cull=true authored_size=true")
    return true

func shader_fixture() -> bool:
    var vp := SubViewport.new()
    vp.size=Vector2i(64,64)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera := Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=1.5
    vp.add_child(camera)
    camera.position=Vector3(0,0,2)
    camera.current=true
    var env := WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color.BLACK
    vp.add_child(env)
    var card := MeshInstance3D.new()
    card.mesh=quad
    card.material_override=fire_material
    vp.add_child(card)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var image:=vp.get_texture().get_image()
    var lit:=0
    var outside:=image.get_pixel(0,0)
    for y in range(64):
        for x in range(64):
            var pixel:=image.get_pixel(x,y)
            if pixel.r>.12 and pixel.r>pixel.g and pixel.g>pixel.b:
                lit+=1
    vp.queue_free()
    var passed:=lit>60 and lit<2500 and outside.r<.03
    print("ALIENPORT_FLAME_SHADER ", "PASS" if passed else "FAIL"," lit_pixels=",lit)
    return passed
