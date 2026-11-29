extends Node
# Source linear depth fog mapped to Compatibility renderer; brush volumes use AABBs.
var environment: Environment
var profiles: Dictionary={}
var volumes: Array[Dictionary]=[]
var master: String=""
var active: String=""
var current: Dictionary={}
var origin: Dictionary={}
var target: Dictionary={}
var blend_elapsed:=0.0
var duration:=0.0
var enabled:=true
var events: Node

func _vector(row: Array) -> Vector3:
    return Vector3(float(row[0]),float(row[1]),float(row[2])) if row.size()==3 else Vector3.ZERO

func _color(raw: String) -> Color:
    var parts:=raw.split(" ",false)
    if parts.size()!=3:
        return Color(0.5,0.5,0.5)
    return Color8(clampi(int(parts[0]),0,255),clampi(int(parts[1]),0,255),clampi(int(parts[2]),0,255))

func configure(data: Dictionary, env: Environment, io: Node=null) -> void:
    environment=env
    events=io
    profiles.clear()
    volumes.clear()
    master=""
    active=""
    current.clear()
    for row in data.get("controllers",[]):
        if profiles.size()>=32:
            break
        var key:=String(row.get("name","")).to_lower()
        if key.is_empty() or profiles.has(key):
            continue
        var keys: Dictionary=row.get("keys",{})
        var start:=clampf(float(keys.get("fogstart",0))*.0254,0,1000)
        var finish:=clampf(float(keys.get("fogend",3500))*.0254,start+.01,2000)
        var density:=clampf(float(keys.get("fogmaxdensity",1)),0,1) if int(keys.get("fogenable",0))!=0 else 0.0
        profiles[key]={"color":_color(String(keys.get("fogcolor","128 128 128"))),"start":start,"end":finish,"density":density,"duration":clampf(float(keys.get("foglerptime",0)),0,20)}
        if master.is_empty() and (int(keys.get("spawnflags",0))&1)!=0:
            master=key
    if master.is_empty() and not profiles.is_empty():
        master=String(profiles.keys()[0])
    for row in data.get("volumes",[]):
        if volumes.size()>=64:
            break
        var keys: Dictionary=row.get("keys",{})
        var name:=String(keys.get("fogname","")).to_lower()
        if not profiles.has(name):
            continue
        var lo:=_vector(row.get("min",[]))
        var hi:=_vector(row.get("max",[]))
        var bounds:=AABB(lo,hi-lo)
        if not lo.is_finite() or not hi.is_finite() or bounds.get_volume()<=0:
            continue
        volumes.append({"id":int(row.id),"name":name,"bounds":bounds,"disabled":int(keys.get("startdisabled",0))!=0})
    if environment!=null:
        environment.fog_mode=Environment.FOG_MODE_DEPTH
        environment.fog_depth_curve=1.0
        environment.fog_height_density=0.0
        environment.fog_sun_scatter=0.0
        environment.fog_light_energy=1.0
        environment.fog_enabled=false

func select_profile(point: Vector3) -> String:
    var choice: String=active if not active.is_empty() else master
    var smallest:=INF
    for row in volumes:
        var bounds: AABB=row.bounds
        if bool(row.disabled) or (events!=null and events.disabled.has(int(row.id))):
            continue
        if bounds.has_point(point) and bounds.get_volume()<smallest:
            choice=String(row.name)
            smallest=bounds.get_volume()
    return choice

func reset(point: Vector3) -> void:
    active=""
    active=select_profile(point)
    if active.is_empty():
        if environment!=null:
            environment.fog_enabled=false
        return
    current=profiles[active].duplicate()
    target=current.duplicate()
    origin=current.duplicate()
    duration=0
    blend_elapsed=0
    _apply()

func step(delta: float, point: Vector3) -> void:
    if profiles.is_empty():
        return
    if active.is_empty():
        reset(point)
    var next:=select_profile(point)
    if next!=active and profiles.has(next):
        active=next
        origin=current.duplicate()
        target=profiles[active].duplicate()
        duration=float(target.duration)
        blend_elapsed=0
    if blend_elapsed<duration or current!=target:
        blend_elapsed=minf(blend_elapsed+maxf(0,delta),duration)
        var weight:=clampf(blend_elapsed/duration,0,1) if duration>0 else 1.0
        var c: Color=origin.color
        current={"color":c.lerp(target.color,weight),"start":lerpf(origin.start,target.start,weight),"end":lerpf(origin.end,target.end,weight),"density":lerpf(origin.density,target.density,weight),"duration":target.duration}
        if weight>=1:
            current=target.duplicate()
        _apply()

func _apply() -> void:
    if environment==null or current.is_empty():
        return
    environment.fog_enabled=enabled and float(current.density)>.0001
    environment.fog_light_color=current.color
    environment.fog_depth_begin=float(current.start)
    environment.fog_depth_end=maxf(float(current.start)+.01,float(current.end))
    environment.fog_density=float(current.density)

func toggle() -> void:
    enabled=not enabled
    _apply()

func self_test() -> bool:
    var env:=Environment.new()
    var layout={"controllers":[{"name":"inside","keys":{"spawnflags":"1","fogstart":"1","fogend":"3500","fogmaxdensity":".5","fogenable":"1","fogcolor":"1 35 56","foglerptime":"4"}},{"name":"outside","keys":{"fogstart":"10","fogend":"1000","fogmaxdensity":".9","fogenable":"1","fogcolor":"255 0 0","foglerptime":"4"}}],"volumes":[{"id":1,"min":[5,0,0],"max":[10,5,5],"keys":{"fogname":"outside"}}]}
    configure(layout,env)
    reset(Vector3.ZERO)
    if active!="inside" or not env.fog_enabled or not is_equal_approx(env.fog_depth_end,88.9) or not is_equal_approx(env.fog_density,.5):
        return false
    step(2,Vector3(6,1,1))
    if active!="outside" or not is_equal_approx(env.fog_density,.7):
        return false
    step(2,Vector3(6,1,1))
    if not is_equal_approx(env.fog_density,.9) or env.fog_light_color!=Color.RED:
        return false
    toggle()
    if env.fog_enabled:
        return false
    toggle()
    reset(Vector3.ZERO)
    var ok:=active=="inside" and env.fog_enabled and is_equal_approx(env.fog_density,.5)
    configure({},null)
    print("ALIENPORT_FOG_FIXTURE ", "PASS" if ok else "FAIL"," transition=4s reset=true")
    return ok

func shader_fixture() -> bool:
    var vp:=SubViewport.new()
    vp.size=Vector2i(64,32)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera:=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=2
    camera.far=30
    vp.add_child(camera)
    camera.current=true
    var world:=WorldEnvironment.new()
    world.environment=Environment.new()
    world.environment.background_mode=Environment.BG_COLOR
    world.environment.background_color=Color.BLACK
    vp.add_child(world)
    var fixture:=Environment.new()
    fixture.background_mode=Environment.BG_COLOR
    fixture.background_color=Color.BLACK
    fixture.fog_enabled=true
    fixture.fog_mode=Environment.FOG_MODE_DEPTH
    fixture.fog_depth_begin=2
    fixture.fog_depth_end=10
    fixture.fog_density=.8
    fixture.fog_light_color=Color(0,0,1)
    fixture.fog_sky_affect=0
    var tex_image:=Image.create(2,2,false,Image.FORMAT_RGBA8)
    tex_image.fill(Color.WHITE)
    var tex:=ImageTexture.create_from_image(tex_image)
    var material:=ShaderMaterial.new()
    material.shader=preload("res://world_lightmap.gdshader")
    material.set_shader_parameter("base_texture",tex)
    material.set_shader_parameter("irradiance",tex)
    material.set_shader_parameter("detail_texture",tex)
    for index in range(2):
        var panel:=MeshInstance3D.new()
        var mesh:=QuadMesh.new()
        mesh.size=Vector2(1.2,1.2)
        panel.mesh=mesh
        panel.material_override=material
        panel.position=Vector3(-1 if index==0 else 1,0,-1 if index==0 else -12)
        vp.add_child(panel)
    world.environment=fixture
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var image:=vp.get_texture().get_image()
    var near:=image.get_pixel(16,16)
    var far:=image.get_pixel(48,16)
    vp.queue_free()
    var ok:=near.r>.8 and far.r<near.r-.3 and far.b>far.r+.3
    print("ALIENPORT_FOG_SHADER ", "PASS" if ok else "FAIL"," near=",near," far=",far)
    return ok
