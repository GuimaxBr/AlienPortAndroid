extends Node3D
# Source point_spotlight spawnflag 2 suppresses endpoint dynamic lighting.
const BeamShader=preload("res://map_beam.gdshader")
var entries: Array[Dictionary]=[]
var states: Dictionary={}
var style_groups: Dictionary={}
var style_mask:=-1
var style_changes:=0
var active_count:=0
var beam_texture: Texture2D
var halo_texture: Texture2D
var events: Node3D
var lighting: Node3D
var camera: Camera3D
var refresh_left:=0.0

func _vec(v: Array) -> Vector3:
    return Vector3(float(v[0]),float(v[1]),float(v[2])) if v.size()==3 else Vector3.ZERO

func forward(angles: String) -> Vector3:
    var a:=angles.split(" ",false)
    if a.size()!=3:
        return Vector3.RIGHT
    var p:=deg_to_rad(float(a[0]))
    var y:=deg_to_rad(float(a[1]))
    return Vector3(cos(p)*cos(y),-sin(p),-cos(p)*sin(y)).normalized()

func _texture(label: String) -> Texture2D:
    var path:="res://map_light_textures/"+label+".png"
    return load(path) as Texture2D if ResourceLoader.exists(path,"Texture2D") else null

func configure(data: Dictionary,styles: Dictionary,io: Node3D,world: Node3D,view: Camera3D) -> bool:
    events=io
    lighting=world
    camera=view
    beam_texture=_texture("beam")
    halo_texture=_texture("halo")
    for row in styles.get("states",[]):
        var mask:=int(row.mask)
        var filename:="style_%d.png"%mask
        if String(row.file)!=filename:
            return false
        var path:="res://light_styles/"+filename
        if not ResourceLoader.exists(path,"Texture2D"):
            return false
        states[mask]=path
    for row in data.get("entities",[]):
        var keys: Dictionary=row.keys
        var cls:=String(row.cls)
        if cls in ["light","light_spot"] and not String(row.name).is_empty():
            var style:=int(keys.get("style",0))
            if style>=32 and style<=36:
                if not style_groups.has(style):
                    style_groups[style]=[]
                style_groups[style].append({"id":int(row.id),"initial":(int(keys.get("spawnflags",0))&1)==0})
        if cls!="point_spotlight":
            continue
        if entries.size()>=32 or beam_texture==null or halo_texture==null:
            return false
        var pos:=_vec(row.position)
        var dir:=forward(String(keys.get("angles","0 0 0")))
        var length:=clampf(float(keys.get("spotlightlength",100))*.0254,.1,30)
        var width:=clampf(float(keys.get("spotlightwidth",45))*.0254,.02,4)
        var color_values:=String(keys.get("rendercolor","255 255 255")).split(" ",false)
        var color:=Color.WHITE
        if color_values.size()==3:
            color=Color(float(color_values[0])/255,float(color_values[1])/255,float(color_values[2])/255)
        color.a=clampf(float(keys.get("renderamt",255))/255,0,1)
        var beam:=MeshInstance3D.new()
        beam.mesh=QuadMesh.new()
        var mat:=ShaderMaterial.new()
        mat.shader=BeamShader
        mat.set_shader_parameter("beam_tex",beam_texture)
        mat.set_shader_parameter("beam_color",color)
        mat.set_shader_parameter("strength",.23*clampf(float(keys.get("hdrcolorscale",1)),0,4))
        beam.material_override=mat
        beam.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(beam)
        beam.hide()
        var halo:=Sprite3D.new()
        halo.texture=halo_texture
        halo.billboard=BaseMaterial3D.BILLBOARD_ENABLED
        halo.pixel_size=width/float(halo_texture.get_width())*.65
        halo.modulate=Color(color.r,color.g,color.b,color.a*.5)
        halo.shaded=false
        add_child(halo)
        halo.position=pos
        halo.hide()
        entries.append({"id":int(row.id),"position":pos,"direction":dir,"length":length,"width":width,"beam":beam,"halo":halo,"actual":length,"initial":(int(keys.get("spawnflags",0))&1)!=0})
    _trace()
    _style_step()
    print("ALIENPORT_MAP_LIGHTS beams=",entries.size()," groups=",style_groups.size()," states=",states.size()," mask=",style_mask)
    return entries.size()==13 and style_groups.size()==5 and states.size()==5 and style_mask==9

func _trace() -> void:
    var space:=get_world_3d().direct_space_state
    for row in entries:
        var start: Vector3=row.position
        var direction: Vector3=row.direction
        var end:=start+direction*float(row.length)*2
        var query:=PhysicsRayQueryParameters3D.create(start+direction*.025,end,1)
        query.hit_back_faces=true
        var hit:=space.intersect_ray(query)
        row.actual=maxf(.04,start.distance_to(hit.position) if not hit.is_empty() else float(row.length)*2)
        row.actual=minf(float(row.actual),float(row.length)*2)

func _mask() -> int:
    var mask:=0
    for style in style_groups:
        for row in style_groups[style]:
            if bool(events.light_state.get(row.id,row.initial)):
                mask|=1<<(int(style)-32)
                break
    return mask

func _style_step() -> void:
    var next:=_mask()
    if next==style_mask or not states.has(next):
        return
    var atlas:=load(String(states[next])) as Texture2D
    if atlas==null or atlas.get_width()!=2048 or atlas.get_height()!=2048:
        return
    if not lighting.set_directional_style(next):
        push_error("Directional lightmap state failed: %d"%next)
        return
    for mat in lighting.surfaces:
        mat.set_shader_parameter("irradiance",atlas)
    style_mask=next
    style_changes+=1
    print("ALIENPORT_LIGHT_STYLE mask=",style_mask)

func step(delta: float,point: Vector3) -> void:
    _style_step()
    refresh_left=maxf(0,refresh_left-delta)
    if refresh_left<=0:
        refresh_left=.25
        active_count=0
        for row in entries:
            var enabled: bool=events.light_state.get(row.id,row.initial)
            var close: bool=point.distance_to(row.position)<32
            row.beam.visible=enabled and close
            row.halo.visible=enabled and close
            active_count+=int(enabled and close)
    var view:=get_viewport().get_camera_3d()
    if view==null:
        view=camera
    if view==null:
        return
    for row in entries:
        if not row.beam.visible:
            continue
        var dir: Vector3=row.direction
        var toward: Vector3=view.global_position-row.position if view.projection==Camera3D.PROJECTION_PERSPECTIVE else view.global_basis.z
        var side:=dir.cross(toward).normalized()
        if side.length_squared()<.01:
            side=dir.cross(Vector3.RIGHT if absf(dir.x)<.9 else Vector3.UP).normalized()
        var normal:=side.cross(dir).normalized()
        var length: float=row.actual
        var beam_width: float=row.width*clampf(length/float(row.length),.3,2)
        var basis:=Basis(side*beam_width,dir*length,normal)
        row.beam.global_transform=Transform3D(basis,row.position+dir*length*.5)

func reset() -> void:
    style_mask=-1
    style_changes=0
    refresh_left=0
    active_count=0
    for row in entries:
        row.beam.hide()
        row.halo.hide()

func self_test() -> bool:
    var ok:=forward("0 0 0").is_equal_approx(Vector3.RIGHT) and forward("90 0 0").is_equal_approx(Vector3.DOWN) and forward("0 90 0").is_equal_approx(Vector3.FORWARD)
    print("ALIENPORT_BEAM_FIXTURE ","PASS" if ok else "FAIL")
    return ok

func install_sky(env: Environment) -> bool:
    var mat:=ShaderMaterial.new()
    mat.shader=preload("res://map_sky.gdshader")
    var labels={"front":"ft","back":"bk","left":"lf","right":"rt","up":"up","down":"dn"}
    for key in labels:
        var texture:=_texture("sky_"+String(labels[key]))
        if texture==null:
            return false
        mat.set_shader_parameter(key+"_tex",texture)
    var sky:=Sky.new()
    sky.radiance_size=Sky.RADIANCE_SIZE_32
    sky.sky_material=mat
    env.sky=sky
    env.background_mode=Environment.BG_SKY
    print("ALIENPORT_SKY installed=true faces=6")
    return true

func style_fixture(data: Dictionary) -> bool:
    var isolated:=preload("res://map_events.gd").new()
    add_child(isolated)
    isolated.configure(data)
    var real:=events
    events=isolated
    var ok:=_mask()==9
    isolated.trigger(55)
    isolated.step(0)
    ok=ok and _mask()==8
    _style_step()
    ok=ok and style_mask==8
    for i in range(50):
        isolated.step(.1)
    ok=ok and _mask()==12
    _style_step()
    ok=ok and style_mask==12
    for i in range(30):
        isolated.step(.1)
    _style_step()
    ok=ok and style_mask==14
    for i in range(20):
        isolated.step(.1)
    _style_step()
    ok=ok and style_mask==30
    events=real
    _style_step()
    ok=ok and style_mask==9
    isolated.queue_free()
    style_changes=0
    print("ALIENPORT_STYLE_FIXTURE ","PASS" if ok else "FAIL"," sequence=9,8,12,14,30,9")
    return ok
