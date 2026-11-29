extends Node3D
# Original PCF water operators, evaluated analytically in a small shared sprite pool.
const SCALE := .0254
const MAX_ACTIVE := 4
const CAPACITY := [64,96,48]
const TICK := 1.0/30.0
const SPRITE = preload("res://water_particle.gdshader")
const ADD = preload("res://water_particle_add.gdshader")
var placements: Array[Dictionary]=[]
var batches: Array[MultiMesh]=[]
var materials: Array[ShaderMaterial]=[]
var particles: Array[Dictionary]=[]
var active: Dictionary={}
var clocks: Dictionary={}
var texture_rows: Dictionary={}
var rng:=RandomNumberGenerator.new()
var time_left:=0.0
var elapsed:=0.0
var selection_left:=0.0
var events: Node3D
var original_textures:=0
var peak_particles:=0
var peak_active:=0
var visited: Dictionary={}
var white: ImageTexture

func _ready() -> void:
    var image:=Image.create(2,2,false,Image.FORMAT_RGBA8)
    image.fill(Color.WHITE)
    white=ImageTexture.create_from_image(image)
    for k in range(3):
        var mesh:=QuadMesh.new()
        mesh.size=Vector2.ONE
        var m:=MultiMesh.new()
        m.transform_format=MultiMesh.TRANSFORM_3D
        m.use_colors=true
        m.use_custom_data=true
        m.mesh=mesh
        m.instance_count=CAPACITY[k]
        m.visible_instance_count=0
        var draw:=MultiMeshInstance3D.new()
        draw.multimesh=m
        draw.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        draw.custom_aabb=AABB(Vector3(-200,-30,-200),Vector3(400,100,400))
        var mat:=ShaderMaterial.new()
        mat.shader=SPRITE
        mat.set_shader_parameter("kind",k)
        mat.set_shader_parameter("sprite_texture",white)
        draw.material_override=mat
        add_child(draw)
        batches.append(m)
        materials.append(mat)

func _op(a: Dictionary,group: String,name: String) -> Dictionary:
    for op in a.get(group,[]):
        if String(op.get("name",""))==name:
            return op.get("attrs",{})
    return {}

func _vec(row: Array) -> Vector3:
    if row.size()!=3:
        return Vector3.ZERO
    return Vector3(float(row[0]),float(row[2]),-float(row[1]))*SCALE

func _col(row: Array) -> Color:
    if row.size()<3:
        return Color.WHITE
    return Color8(clampi(int(row[0]),0,255),clampi(int(row[1]),0,255),clampi(int(row[2]),0,255))

func _profile(a: Dictionary,kind: int) -> Dictionary:
    var emitter:=_op(a,"emitters","emit_continuously")
    var offset:=_op(a,"initializers","Position Modify Offset Random")
    var life:=_op(a,"initializers","Lifetime Random")
    var radius:=_op(a,"initializers","Radius Random")
    var alpha:=_op(a,"initializers","Alpha Random")
    var color:=_op(a,"initializers","Color Random")
    var move:=_op(a,"operators","Movement Basic")
    var grow:=_op(a,"operators","Radius Scale")
    var render:=_op(a,"renderers","render_sprite_trail")
    var initial:=_op(a,"initializers","Position Within Sphere Random")
    var low:=_vec(offset.get("offset min",[0,0,0]))
    var high:=_vec(offset.get("offset max",[0,0,0]))
    return {"kind":kind,"rate":clampf(float(emitter.get("emission_rate",0)),0,12),
        "lo":low.min(high),"hi":low.max(high),
        "life_lo":clampf(float(life.get("lifetime_min",1)),.05,3),
        "life_hi":clampf(float(life.get("lifetime_max",1)),.05,3),
        "radius_lo":clampf(float(radius.get("radius_min",1))*SCALE,.008,.5),
        "radius_hi":clampf(float(radius.get("radius_max",radius.get("radius_min",1)))*SCALE,.008,.5),
        "alpha_lo":clampf(float(alpha.get("alpha_min",160))/255,0,1),
        "alpha_hi":clampf(float(alpha.get("alpha_max",220))/255,0,1),
        "color1":_col(color.get("color1",[231,248,255])),
        "color2":_col(color.get("color2",[209,213,200])),
        "gravity":_vec(move.get("gravity",[0,0,0])),
        "velocity_lo":_vec(initial.get("speed_in_local_coordinate_system_min",[0,0,0])),
        "velocity_hi":_vec(initial.get("speed_in_local_coordinate_system_max",[0,0,0])),
        "size_start":clampf(float(grow.get("radius_start_scale",1)),.1,10),
        "size_end":clampf(float(grow.get("radius_end_scale",1)),.1,10),
        "trail":clampf(float(render.get("max length",24))*SCALE,.02,1),
        "material":String(a.get("material","")).replace("\\","/").to_lower(),
        "distance":clampf(float(a.get("maximum draw distance",1024))*SCALE,2,26)}

func configure(data: Dictionary,io: Node3D,textures: Dictionary={}) -> void:
    events=io
    placements.clear()
    texture_rows=textures.get("materials",{})
    var defs: Dictionary=data.get("definitions",{})
    var compiled: Dictionary={}
    for name in defs:
        var a: Dictionary=defs[name].get("definition",{}).get("attrs",{})
        var layers: Array[Dictionary]=[_profile(a,0)]
        for child in a.get("children",[]):
            var def: Dictionary=child.get("attrs",{}).get("child",{})
            var label:=String(def.get("name",""))
            var kind:=1 if "ring" in label else (2 if "splash" in label else -1)
            if kind>0:
                layers.append(_profile(def.get("attrs",{}),kind))
        compiled[name]=layers
    var assigned: Dictionary={}
    original_textures=0
    for e in data.get("placements",[]):
        if placements.size()>=64:
            break
        var keys: Dictionary=e.get("keys",{})
        var name:=String(keys.get("effect_name",""))
        if not compiled.has(name):
            continue
        var p: Array=e.get("position",[])
        if p.size()!=3:
            continue
        var pos:=Vector3(float(p[0]),float(p[1]),float(p[2]))
        if not pos.is_finite():
            continue
        var angles:=String(keys.get("angles","0 0 0")).split(" ",false)
        var yaw:=deg_to_rad(float(angles[1])) if angles.size()==3 else 0.0
        var layers: Array=compiled[name]
        placements.append({"id":int(e.id),"point":pos,"yaw":yaw,"initial":int(keys.get("start_active",0))!=0,"layers":layers,"distance":layers[0].distance})
        for profile in layers:
            var k:=int(profile.kind)
            if assigned.has(k):
                continue
            assigned[k]=true
            var row: Dictionary=texture_rows.get(profile.material,{})
            var file:=String(row.get("file",""))
            var mat:=materials[k]
            mat.shader=ADD if row.get("additive",false) else SPRITE
            mat.set_shader_parameter("kind",k)
            mat.set_shader_parameter("original_texture",false)
            mat.set_shader_parameter("sprite_texture",white)
            if file.length()==28 and file.ends_with(".png") and not file.contains("/") and not file.contains("\\"):
                var path:="res://particle_textures/"+file
                if ResourceLoader.exists(path,"Texture2D"):
                    var tex:=load(path) as Texture2D
                    if tex!=null:
                        mat.set_shader_parameter("sprite_texture",tex)
                        mat.set_shader_parameter("original_texture",true)
                        mat.set_shader_parameter("frames",float(clampi(int(row.get("frames",1)),1,64)))
                        original_textures+=1
    reset()
    print("ALIENPORT_WATER_MAP emitters=",placements.size()," textures=",original_textures," max_active=",MAX_ACTIVE)

func reset() -> void:
    particles.clear()
    active.clear()
    clocks.clear()
    rng.seed=9153
    time_left=0
    elapsed=0
    peak_particles=0
    peak_active=0
    visited.clear()
    selection_left=0
    for m in batches:
        m.visible_instance_count=0

func _select(point: Vector3) -> void:
    var choices: Array[Dictionary]=[]
    for row in placements:
        var on:=bool(events.atmosphere_state.get(row.id,row.initial)) if events!=null else bool(row.initial)
        var distance:=point.distance_squared_to(row.point)
        if on and distance<=float(row.distance)*float(row.distance):
            choices.append({"row":row,"distance":distance})
    choices.sort_custom(func(a,b):return a.distance<b.distance)
    active.clear()
    for i in range(mini(MAX_ACTIVE,choices.size())):
        var row: Dictionary=choices[i].row
        active[row.id]=row
        visited[row.id]=true
    peak_active=maxi(peak_active,active.size())
    for id in clocks.keys():
        if not active.has(id):
            clocks.erase(id)
    for i in range(particles.size()-1,-1,-1):
        if not active.has(particles[i].id):
            particles.remove_at(i)

func _emit(row: Dictionary,profile: Dictionary) -> void:
    if particles.size()>=208:
        return
    var k:=int(profile.kind)
    var count:=0
    for p in particles:
        if int(p.kind)==k:
            count+=1
    if count>=CAPACITY[k]:
        return
    var lo: Vector3=profile.lo
    var hi: Vector3=profile.hi
    var offset:=Vector3(rng.randf_range(lo.x,hi.x),rng.randf_range(lo.y,hi.y),rng.randf_range(lo.z,hi.z)).rotated(Vector3.UP,float(row.yaw))
    var velocity: Vector3=Vector3(profile.velocity_lo).lerp(profile.velocity_hi,rng.randf())
    var c: Color=profile.color1
    c=c.lerp(profile.color2,rng.randf())
    c.a=rng.randf_range(profile.alpha_lo,profile.alpha_hi)
    particles.append({"id":row.id,"kind":k,"point":Vector3(row.point)+offset,"plane":float(row.point.y)-SCALE,
        "age":0.0,"life":rng.randf_range(profile.life_lo,profile.life_hi),"radius":rng.randf_range(profile.radius_lo,profile.radius_hi),
        "velocity":velocity.rotated(Vector3.UP,float(row.yaw)),"gravity":profile.gravity,"color":c,
        "grow_start":profile.size_start,"grow_end":profile.size_end,"trail":profile.trail})

func step(delta: float,point: Vector3,view: Camera3D=null) -> void:
    if placements.is_empty():
        return
    elapsed+=delta
    time_left+=delta
    selection_left-=delta
    if selection_left<=0:
        selection_left=.25
        _select(point)
    if time_left<TICK:
        return
    var dt:=minf(time_left,.15)
    time_left=0
    for i in range(particles.size()-1,-1,-1):
        var p: Dictionary=particles[i]
        p.age=float(p.age)+dt
        var t:=float(p.age)
        var pos: Vector3=Vector3(p.point)+Vector3(p.velocity)*t+Vector3(p.gravity)*.5*t*t
        if t>=float(p.life) or (int(p.kind)==0 and pos.y<float(p.plane)):
            particles.remove_at(i)
    for id in active:
        var row: Dictionary=active[id]
        if not clocks.has(id):
            clocks[id]=[0.0,0.0,0.0]
        var timer: Array=clocks[id]
        for profile in row.layers:
            var k:=int(profile.kind)
            timer[k]=float(timer[k])+float(profile.rate)*dt
            var emit_count:=mini(4,int(timer[k]))
            timer[k]=float(timer[k])-emit_count
            for j in range(emit_count):
                _emit(row,profile)
    peak_particles=maxi(peak_particles,particles.size())
    _render(view)

func _render(view: Camera3D) -> void:
    var counts: Array[int]=[0,0,0]
    var camera_basis:=view.global_basis if view!=null else Basis.IDENTITY
    var right:=camera_basis.x
    for p in particles:
        var k:=int(p.kind)
        var i:=counts[k]
        if i>=CAPACITY[k]:
            continue
        var t:=float(p.age)
        var progress:=clampf(t/float(p.life),0,1)
        var pos: Vector3=Vector3(p.point)+Vector3(p.velocity)*t+Vector3(p.gravity)*.5*t*t
        var radius:=float(p.radius)*lerpf(p.grow_start,p.grow_end,progress)
        var basis:=camera_basis.scaled_local(Vector3(radius*2,radius*2,1))
        var color: Color=p.color
        if k==0:
            var velocity: Vector3=Vector3(p.velocity)+Vector3(p.gravity)*t
            var length:=clampf(absf(velocity.y)*.045,.035,float(p.trail))
            pos.y+=length*.5
            basis=Basis(right*maxf(.014,radius*2),Vector3.UP*length,right.cross(Vector3.UP))
            color.a*=clampf(t/(float(p.life)*.1),0,1)
        elif k==1:
            basis=Basis(Vector3.RIGHT*radius*2,Vector3.FORWARD*radius*2,Vector3.UP)
            pos.y+=.025
            color.a*=1-progress
        else:
            color.a*=1-progress
        var m:=batches[k]
        m.set_instance_transform(i,Transform3D(basis,pos))
        m.set_instance_color(i,color)
        m.set_instance_custom_data(i,Color(progress,0,0,1))
        counts[k]+=1
    for k in range(3):
        batches[k].visible_instance_count=counts[k]

func self_test() -> bool:
    var attrs={"emitters":[{"name":"emit_continuously","attrs":{"emission_rate":6}}],"initializers":[{"name":"Position Modify Offset Random","attrs":{"offset min":[-24,-24,180],"offset max":[24,24,180]}},{"name":"Lifetime Random","attrs":{"lifetime_min":3,"lifetime_max":3}}],"operators":[{"name":"Movement Basic","attrs":{"gravity":[0,0,-600]}}]}
    var rows: Array=[]
    for i in range(6):
        rows.append({"id":i,"position":[i,0,0],"keys":{"effect_name":"test","start_active":"1"}})
    configure({"definitions":{"test":{"definition":{"attrs":attrs}}},"placements":rows},null)
    for i in range(60):
        step(1.0/60,Vector3.ZERO)
    var ok:=active.size()==4 and particles.size()>0 and particles.size()<=CAPACITY[0] and batches[0].visible_instance_count==particles.size()
    step(.3,Vector3(100,0,0))
    ok=ok and particles.is_empty() and batches[0].visible_instance_count==0
    configure({},null)
    print("ALIENPORT_WATER_FIXTURE ","PASS" if ok else "FAIL"," bounded=true cull=true")
    return ok

func shader_fixture() -> bool:
    var vp:=SubViewport.new()
    vp.size=Vector2i(64,64)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera:=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=2
    vp.add_child(camera)
    camera.position=Vector3(0,0,2)
    camera.current=true
    var env:=WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color.BLACK
    vp.add_child(env)
    var draw:=MultiMeshInstance3D.new()
    var m:=MultiMesh.new()
    m.transform_format=MultiMesh.TRANSFORM_3D
    m.use_colors=true
    m.use_custom_data=true
    m.mesh=QuadMesh.new()
    m.instance_count=1
    m.set_instance_transform(0,Transform3D.IDENTITY)
    m.set_instance_color(0,Color(.7,.85,1,.8))
    m.set_instance_custom_data(0,Color(.4,0,0,1))
    draw.multimesh=m
    var mat:=ShaderMaterial.new()
    mat.shader=SPRITE
    mat.set_shader_parameter("kind",1)
    mat.set_shader_parameter("sprite_texture",white)
    draw.material_override=mat
    vp.add_child(draw)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var image:=vp.get_texture().get_image()
    var lit:=0
    for y in range(64):
        for x in range(64):
            if image.get_pixel(x,y).b>.08:
                lit+=1
    var center:=image.get_pixel(32,32)
    vp.queue_free()
    var ok:=lit>30 and lit<650 and center.b<.03
    print("ALIENPORT_WATER_SHADER ","PASS" if ok else "FAIL"," lit_pixels=",lit)
    return ok
