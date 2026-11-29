extends Node3D
# Fixed scenery: shared textures, ten static cable meshes, nine billboard sprites.
var sprites: Dictionary={}
var cables: Array[MeshInstance3D]=[]
var links: Array[Dictionary]=[]
var events: Node3D
var refresh:=0.0
var peak:=0
var visited: Dictionary={}
var textures: Dictionary={}
var overlay_count:=0
var decal_count:=0
var overlay_surfaces:=0

func _vec(v: Array) -> Vector3:
    return Vector3(float(v[0]),float(v[1]),float(v[2]))

func _tex(name: String) -> Texture2D:
    if name.length()!=28 or not name.ends_with(".png") or name.contains("/") or name.contains("\\"):
        return null
    if not textures.has(name):
        var path:="res://scenery_textures/"+name
        if not ResourceLoader.exists(path,"Texture2D"):
            return null
        textures[name]=load(path)
    return textures[name]

func _point(a: Vector3,b: Vector3,sag: float,t: float) -> Vector3:
    return a.lerp(b,t)+Vector3.DOWN*(4*sag*t*(1-t))

func _length(a: Vector3,b: Vector3,sag: float) -> float:
    var total:=0.0
    var last:=a
    for i in range(1,33):
        var p:=_point(a,b,sag,float(i)/32)
        total+=last.distance_to(p)
        last=p
    return total

func _sag(a: Vector3,b: Vector3,slack: float) -> float:
    var target:=a.distance_to(b)+maxf(0,slack)
    var lo:=0.0
    var hi:=target
    for i in range(18):
        var m:=(lo+hi)*.5
        if _length(a,b,m)<target:
            lo=m
        else:
            hi=m
    return (lo+hi)*.5

func _cable(a: Vector3,b: Vector3,width: float,slack: float,mat: Material) -> MeshInstance3D:
    var sag:=_sag(a,b,slack)
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var steps:=24
    var sides:=6
    for i in range(steps):
        for j in range(sides):
            for q in [Vector2i(0,0),Vector2i(1,1),Vector2i(0,1),Vector2i(0,0),Vector2i(1,0),Vector2i(1,1)]:
                var f:=float(i+q.x)/steps
                var angle:=TAU*float(j+q.y)/sides
                var center:=_point(a,b,sag,f)
                var tangent:=(b-a+Vector3.DOWN*(4*sag*(1-2*f))).normalized()
                var axis:=tangent.cross(Vector3.UP).normalized()
                if axis.length_squared()<.001:
                    axis=tangent.cross(Vector3.RIGHT).normalized()
                var other:=tangent.cross(axis).normalized()
                var normal:=axis*cos(angle)+other*sin(angle)
                st.set_normal(normal)
                st.set_uv(Vector2(float(j+q.y)/sides,f))
                st.add_vertex(center+normal*width*.5)
    var mesh:=MeshInstance3D.new()
    mesh.mesh=st.commit()
    mesh.material_override=mat
    mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mesh)
    return mesh

func configure(data: Dictionary,io: Node3D) -> bool:
    events=io
    var named: Dictionary={}
    for row in data.get("entities",[]):
        if row.cls in ["move_rope","keyframe_rope"]:
            named[String(row.name).to_lower()]=row
    var mats: Dictionary={}
    for row in data.get("entities",[]):
        var k: Dictionary=row.keys
        var id:=int(row.id)
        if row.cls=="env_sprite":
            var tex:=_tex(String(row.get("texture","")))
            if tex==null:
                return false
            var s:=MeshInstance3D.new()
            var quad:=QuadMesh.new()
            var size:=128*.0254*clampf(float(k.get("scale",1)),.01,8)
            quad.size=Vector2.ONE*size
            s.mesh=quad
            var m:=StandardMaterial3D.new()
            m.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
            m.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED
            m.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
            m.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
            m.depth_draw_mode=BaseMaterial3D.DEPTH_DRAW_DISABLED
            m.albedo_texture=tex
            var c:=String(k.get("rendercolor","255 255 255")).split(" ",false)
            m.albedo_color=Color(float(c[0])/255,float(c[1])/255,float(c[2])/255,float(k.get("renderamt",255))/255) if c.size()==3 else Color.WHITE
            s.material_override=m
            s.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(s)
            s.position=_vec(row.position)
            s.hide()
            sprites[id]={"node":s,"initial":(int(k.get("spawnflags",0))&1)!=0 or String(row.name).is_empty()}
        elif row.cls=="move_rope":
            var target:=String(k.get("nextkey","")).to_lower()
            if not named.has(target):
                return false
            var a:=_vec(row.position)
            var b:=_vec(named[target].position)
            if a.distance_to(b)<.01:
                return false
            var file:=String(row.get("texture",""))
            if not mats.has(file):
                var tex:=_tex(file)
                if tex==null:
                    return false
                var mat:=StandardMaterial3D.new()
                mat.albedo_texture=tex
                mat.roughness=1
                mat.cull_mode=BaseMaterial3D.CULL_DISABLED
                mats[file]=mat
            var width:=clampf(float(k.get("width",2))*.0254,.005,.3)
            var slack:=clampf(float(k.get("slack",0))*.0254,0,10)
            var mesh:=_cable(a,b,width,slack,mats[file])
            cables.append(mesh)
            links.append({"id":id,"a":a,"b":b,"slack":slack,"center":(a+b)*.5})
    if not _install_infodecal(String(data.get("map_sha256",""))):
        return false
    if not _install_overlays(String(data.get("map_sha256",""))):
        return false
    print("ALIENPORT_SCENERY sprites=",sprites.size()," cables=",cables.size()," shared_textures=",textures.size())
    return sprites.size()==9 and cables.size()==10

func _install_infodecal(digest: String) -> bool:
    if not FileAccess.file_exists("res://map_infodecal.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_infodecal.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or int(data.get("id",-1))!=508:
        return false
    if not ResourceLoader.exists("res://map_infodecal.glb","PackedScene"):
        return false
    var scene:=load("res://map_infodecal.glb") as PackedScene
    if scene==null:
        return false
    var node:=scene.instantiate()
    add_child(node)
    var mesh:=node.find_child("infodecal",true,false) as MeshInstance3D
    if mesh==null and node is MeshInstance3D:
        mesh=node
    if mesh==null or mesh.mesh==null or mesh.mesh.get_surface_count()!=1:
        return false
    var base:=mesh.mesh.surface_get_material(0) as StandardMaterial3D
    if base==null or base.albedo_texture==null:
        return false
    var mat:=ShaderMaterial.new()
    mat.shader=preload("res://scenery_modulate.gdshader")
    mat.set_shader_parameter("decal_tex",base.albedo_texture)
    mat.render_priority=1
    mesh.set_surface_override_material(0,mat)
    mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    decal_count=1
    print("ALIENPORT_INFODECAL installed=1 triangles=",data.triangles," distance_m=",data.distance_m)
    return true

func _install_overlays(digest: String) -> bool:
    if not FileAccess.file_exists("res://map_overlays.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_overlays.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or not data.get("missing",[]).is_empty():
        return false
    if not ResourceLoader.exists("res://map_overlays.glb","PackedScene"):
        return false
    var scene:=load("res://map_overlays.glb") as PackedScene
    if scene==null:
        return false
    var node:=scene.instantiate()
    add_child(node)
    var mesh:=node.find_child("overlays",true,false) as MeshInstance3D
    if mesh==null and node is MeshInstance3D:
        mesh=node
    if mesh==null or mesh.mesh==null:
        return false
    var materials: Dictionary={}
    for row in data.materials:
        materials[String(row.name).replace("/","_").replace(".","_")]=row
    for i in range(mesh.mesh.get_surface_count()):
        var base:=mesh.mesh.surface_get_material(i) as StandardMaterial3D
        if base==null or base.albedo_texture==null:
            return false
        var label:=base.resource_name
        var parts:=label.rsplit("__",true,1)
        var name:=String(parts[0]).replace("/","_").replace(".","_")
        if not materials.has(name):
            print("ALIENPORT_OVERLAY_MATERIAL unmatched=",label)
            return false
        var row: Dictionary=materials[name]
        var order:=int(parts[1]) if parts.size()==2 else 0
        var mat:=ShaderMaterial.new()
        mat.shader=preload("res://scenery_modulate.gdshader") if row.shader=="decalmodulate" else preload("res://scenery_overlay.gdshader")
        mat.set_shader_parameter("decal_tex",base.albedo_texture)
        mat.render_priority=order
        mesh.set_surface_override_material(i,mat)
        overlay_surfaces+=1
    mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    overlay_count=data.overlays.size()
    print("ALIENPORT_OVERLAYS installed=",overlay_count," surfaces=",overlay_surfaces)
    return overlay_count==109 and overlay_surfaces>0

func step(delta: float,point: Vector3) -> void:
    refresh=maxf(0,refresh-delta)
    if refresh>0:
        return
    refresh=.25
    var active:=0
    for id in sprites:
        var row: Dictionary=sprites[id]
        var enabled: bool=events.scenery_state.get(id,row.initial)
        row.node.visible=enabled and point.distance_to(row.node.position)<35
        if row.node.visible:
            visited[id]=true
            active+=1
    for i in range(cables.size()):
        cables[i].visible=point.distance_to(links[i].center)<35
        if cables[i].visible:
            visited[links[i].id]=true
            active+=1
    peak=maxi(peak,active)

func reset() -> void:
    refresh=0
    visited.clear()
    peak=0

func self_test() -> bool:
    var ok:=sprites.size()==9 and cables.size()==10
    for row in links:
        var a: Vector3=row.a
        var b: Vector3=row.b
        var s:=_sag(a,b,row.slack)
        ok=ok and absf(_length(a,b,s)-a.distance_to(b)-float(row.slack))<.002
    events.dispatch({"target":"hack_sprite01","input":"Kill"})
    ok=ok and events.scenery_state.get(880,true)==false
    events.scenery_state.erase(880)
    print("ALIENPORT_SCENERY_FIXTURE ","PASS" if ok else "FAIL")
    return ok
