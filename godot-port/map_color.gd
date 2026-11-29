extends Node
# Native 3D LUT, shared by equal Source profiles. No additional fullscreen shader.
var environment: Environment
var profiles: Dictionary={}
var volumes: Array[Dictionary]=[]
var active: String=""
var enabled:=true

func _texture(image: Image) -> ImageTexture3D:
    if image==null or image.is_empty():
        return null
    if image.is_compressed() and image.decompress()!=OK:
        return null
    if image.get_width()!=32 or image.get_height()!=1024:
        return null
    image.convert(Image.FORMAT_RGBA8)
    var slices: Array[Image]=[]
    for z in range(32):
        slices.append(image.get_region(Rect2i(0,z*32,32,32)))
    var lut:=ImageTexture3D.new()
    if lut.create(Image.FORMAT_RGBA8,32,32,32,false,slices)!=OK:
        return null
    return lut

func configure(data: Dictionary, fog: Dictionary, env: Environment) -> void:
    environment=env
    profiles.clear()
    volumes.clear()
    active=""
    var cache: Dictionary={}
    if int(data.get("size",0))!=32:
        return
    for row in data.get("controllers",[]):
        if profiles.size()>=16:
            break
        var name:=String(row.get("name","")).to_lower()
        var file:=String(row.get("file",""))
        var keys: Dictionary=row.get("keys",{})
        if name.is_empty() or file.length()!=28 or not file.ends_with(".png") or file.contains("/") or file.contains("\\"):
            continue
        if int(keys.get("startdisabled",0))!=0:
            continue
        if not cache.has(file):
            var path:="res://color_luts/"+file
            if ResourceLoader.exists(path,"Texture2D"):
                var image_tex:=load(path) as Texture2D
                if image_tex!=null:
                    var lut:=_texture(image_tex.get_image())
                    if lut!=null:
                        cache[file]=lut
        if cache.has(file):
            profiles[name]=cache[file]
    for row in fog.get("volumes",[]):
        var keys: Dictionary=row.get("keys",{})
        var name:=String(keys.get("colorcorrectionname","")).to_lower()
        var a: Array=row.get("min",[])
        var b: Array=row.get("max",[])
        if not profiles.has(name) or a.size()!=3 or b.size()!=3 or int(keys.get("startdisabled",0))!=0:
            continue
        var lo:=Vector3(float(a[0]),float(a[1]),float(a[2]))
        var hi:=Vector3(float(b[0]),float(b[1]),float(b[2]))
        var bounds:=AABB(lo,hi-lo)
        if bounds.get_volume()>0:
            volumes.append({"name":name,"bounds":bounds})
    print("ALIENPORT_COLOR_MAP profiles=",profiles.size()," textures=",cache.size()," volumes=",volumes.size())

func reset(point: Vector3) -> void:
    active=""
    step(point)

func step(point: Vector3) -> void:
    if environment==null or profiles.is_empty():
        return
    var choice:=active if not active.is_empty() else String(profiles.keys()[0])
    var smallest:=INF
    for row in volumes:
        var bounds: AABB=row.bounds
        if bounds.has_point(point) and bounds.get_volume()<smallest:
            choice=String(row.name)
            smallest=bounds.get_volume()
    if choice!=active:
        active=choice
        _apply()

func _apply() -> void:
    if environment==null:
        return
    environment.adjustment_enabled=enabled and profiles.has(active)
    if profiles.has(active):
        environment.adjustment_color_correction=profiles[active]

func toggle() -> void:
    enabled=not enabled
    _apply()

func self_test() -> bool:
    var img:=Image.create(32,1024,false,Image.FORMAT_RGB8)
    img.fill(Color(.2,.4,.6))
    var lut:=_texture(img)
    if lut==null or lut.get_depth()!=32:
        return false
    var env:=Environment.new()
    environment=env
    profiles={"a":lut,"b":lut}
    volumes=[{"name":"b","bounds":AABB(Vector3(5,0,0),Vector3(5,5,5))}]
    reset(Vector3.ZERO)
    var ok:=active=="a" and env.adjustment_enabled and env.adjustment_color_correction==lut
    step(Vector3(6,1,1))
    ok=ok and active=="b" and env.adjustment_color_correction==lut
    toggle()
    ok=ok and not env.adjustment_enabled
    toggle()
    configure({}, {}, null)
    print("ALIENPORT_COLOR_FIXTURE ", "PASS" if ok else "FAIL")
    return ok

func shader_fixture() -> bool:
    var vp:=SubViewport.new()
    vp.size=Vector2i(32,32)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera:=Camera3D.new()
    camera.position=Vector3(0,0,2)
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=2
    vp.add_child(camera)
    camera.current=true
    var env:=WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color.BLACK
    vp.add_child(env)
    var panel:=MeshInstance3D.new()
    var mesh:=QuadMesh.new()
    mesh.size=Vector2(2,2)
    panel.mesh=mesh
    var material:=StandardMaterial3D.new()
    material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    material.albedo_color=Color(.8,.2,.1)
    panel.material_override=material
    vp.add_child(panel)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var before:=vp.get_texture().get_image().get_pixel(16,16)
    var img:=Image.create(32,1024,false,Image.FORMAT_RGB8)
    img.fill(Color(.1,.8,.2))
    var lut:=_texture(img)
    if lut==null:
        vp.queue_free()
        return false
    env.environment.adjustment_color_correction=lut
    env.environment.adjustment_enabled=true
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var after:=vp.get_texture().get_image().get_pixel(16,16)
    vp.queue_free()
    var ok:=before.r>before.g+.3 and after.g>after.r+.3 and after.g>after.b+.3
    print("ALIENPORT_COLOR_SHADER ", "PASS" if ok else "FAIL"," before=",before," after=",after)
    return ok
