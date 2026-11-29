extends Node3D
# Static vertex lighting is unique per placement, while meshes stay shared.
const CELL:=16.0
var batches: Array[MultiMeshInstance3D]=[]
var originals: Array[MeshInstance3D]=[]
var expected: Array[Dictionary]=[]
var material_cache: Dictionary={}
var mesh_cache: Dictionary={}
var atlas: Texture2D
var total:=0
var matched:=0
var active:=false
var reflections:=preload("res://map_reflections.gd").new()
var normal_count:=0
var phong_count:=0
var selfillum_count:=0

func _shader_material(base: StandardMaterial3D) -> ShaderMaterial:
    var id:=base.get_rid()
    if material_cache.has(id):
        return material_cache[id]
    if base.albedo_texture==null:
        return null
    var material:=ShaderMaterial.new()
    material.shader=preload("res://prop_baked_translucent.gdshader") if base.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA else preload("res://prop_baked.gdshader")
    material.set_shader_parameter("base_texture",base.albedo_texture)
    material.set_shader_parameter("lighting_atlas",atlas)
    material.set_shader_parameter("cutout",base.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
    material.set_shader_parameter("cutoff",base.alpha_scissor_threshold)
    material.set_shader_parameter("opacity",base.albedo_color.a)
    material.set_shader_parameter("unlit",base.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED)
    var source: Dictionary=base.get_meta("source_vmt",{})
    var fields: Dictionary=source.get("fields",{})
    if base.has_meta("source_normal"):
        material.set_shader_parameter("prop_normal",base.get_meta("source_normal"))
        material.set_shader_parameter("prop_bump",true)
        material.set_shader_parameter("prop_ssbump",bool(base.get_meta("source_ssbump",false)))
        normal_count+=1
    if source.get("phong",false):
        material.set_shader_parameter("prop_phong",true)
        material.set_shader_parameter("phong_exponent",float(source.get("phong_exponent",16)))
        material.set_shader_parameter("phong_boost",clampf(float(fields.get("$phongboost","1")),0,4))
        material.set_shader_parameter("phong_base_alpha",float(fields.get("$basemapalphaphongmask","0"))>0)
        phong_count+=1
    if source.get("emissive",false):
        material.set_shader_parameter("prop_selfillum",true)
        selfillum_count+=1
    material.set_shader_parameter("pulse_position_radius",PackedVector4Array([Vector4.ZERO,Vector4.ZERO]))
    material.set_shader_parameter("pulse_color_energy",PackedVector4Array([Vector4.ZERO,Vector4.ZERO]))
    if not reflections.bind(material,base.resource_name):
        return null
    material_cache[id]=material
    return material

func _mesh(source: Mesh) -> Mesh:
    var id:=source.get_rid()
    if mesh_cache.has(id):
        return mesh_cache[id]
    var mesh:=source.duplicate() as Mesh
    if mesh==null:
        return null
    for i in range(mesh.get_surface_count()):
        var arrays:=mesh.surface_get_arrays(i)
        if arrays[Mesh.ARRAY_TEX_UV2]==null or arrays[Mesh.ARRAY_TEX_UV2].size()!=arrays[Mesh.ARRAY_VERTEX].size():
            return null
        var base:=source.surface_get_material(i) as StandardMaterial3D
        if base==null:
            return null
        var mat:=_shader_material(base)
        if mat==null:
            return null
        mesh.surface_set_material(i,mat)
    mesh_cache[id]=mesh
    return mesh

func install(root: Node,digest: String) -> bool:
    if not FileAccess.file_exists("res://static_lighting.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://static_lighting.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest:
        return false
    if not ResourceLoader.exists("res://static_light_atlas.png","Texture2D"):
        return false
    atlas=load("res://static_light_atlas.png") as Texture2D
    if atlas==null or atlas.get_width()!=2048 or atlas.get_height()!=int(data.height):
        return false
    if not reflections.configure(digest,"props"):
        return false
    var groups: Dictionary={}
    total=int(data.total)
    var ids: Dictionary={}
    for row in data.records:
        var node:=root.find_child(String(row.node),true,false) as MeshInstance3D
        if node==null or node.mesh==null or ids.has(row.node):
            return false
        ids[row.node]=true
        var offset:=int(row.row)
        if offset<0 or offset+int(row.rows)>atlas.get_height():
            return false
        var mesh:=_mesh(node.mesh)
        if mesh==null:
            return false
        var p:=node.global_position
        var cell:=Vector3i(floori(p.x/CELL),floori(p.y/CELL),floori(p.z/CELL))
        var key:="%s:%s"%[str(mesh.get_rid()),str(cell)]
        if not groups.has(key):
            groups[key]={"mesh":mesh,"nodes":[]}
        groups[key].nodes.append({"node":node,"offset":offset})
    for key in groups:
        var group: Dictionary=groups[key]
        var multi:=MultiMesh.new()
        multi.transform_format=MultiMesh.TRANSFORM_3D
        multi.use_custom_data=true
        multi.mesh=group.mesh
        multi.instance_count=group.nodes.size()
        var batch:=MultiMeshInstance3D.new()
        batch.multimesh=multi
        batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(batch)
        batch.global_position=group.nodes[0].node.global_position
        var inverse:=batch.global_transform.affine_inverse()
        for i in range(group.nodes.size()):
            var item: Dictionary=group.nodes[i]
            var node: MeshInstance3D=item.node
            var pose:=inverse*node.global_transform
            multi.set_instance_transform(i,pose)
            multi.set_instance_custom_data(i,Color(float(item.offset),0,0,1))
            expected.append({"node":node,"pose":pose,"offset":item.offset})
            originals.append(node)
            node.hide()
        batches.append(batch)
        matched+=multi.instance_count
    active=true
    print("ALIENPORT_STATIC_MATERIALS normals=",normal_count," phong=",phong_count," selfillum=",selfillum_count," reflections=",reflections.bound," unique_cubes=",reflections.textures.size())
    print("ALIENPORT_STATIC_LIGHT matched=",matched," total=",total," meshes=",mesh_cache.size()," batches=",batches.size()," atlas=",atlas.get_size())
    return matched==int(data.matched) and matched==total and total==300

func set_pulses(positions: PackedVector4Array,colors: PackedVector4Array) -> void:
    for material in material_cache.values():
        material.set_shader_parameter("pulse_position_radius",positions)
        material.set_shader_parameter("pulse_color_energy",colors)

func verify() -> bool:
    if not active:
        return true
    var cursor:=0
    var gpu:=DisplayServer.get_name()!="headless"
    for batch in batches:
        for i in range(batch.multimesh.instance_count):
            var row: Dictionary=expected[cursor]
            var node: MeshInstance3D=row.node
            if node.visible:
                return false
            if gpu:
                var pose:=batch.global_transform*batch.multimesh.get_instance_transform(i)
                if pose.origin.distance_to(node.global_position)>.001 or not pose.basis.is_equal_approx(node.global_basis):
                    return false
                if absf(batch.multimesh.get_instance_custom_data(i).r-float(row.offset))>.1:
                    return false
            cursor+=1
    var ok:=cursor==matched
    print("ALIENPORT_STATIC_LIGHT_FIXTURE ","PASS" if ok else "FAIL"," instances=",cursor," gpu_readback=",gpu)
    return ok

func shader_fixture() -> bool:
    # Real GPU readback: identical geometry with two distinct VHV rows.
    var vp:=SubViewport.new()
    vp.size=Vector2i(64,32)
    vp.own_world_3d=true
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera:=Camera3D.new()
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.size=1.0
    vp.add_child(camera)
    camera.position=Vector3(0,0,2)
    camera.current=true
    var image:=Image.create(2048,2,false,Image.FORMAT_RGB8)
    image.fill(Color.BLACK)
    image.set_pixel(0,0,Color(.45,.05,.05))
    image.set_pixel(0,1,Color(.05,.05,.45))
    var light:=ImageTexture.create_from_image(image)
    var white:=Image.create(1,1,false,Image.FORMAT_RGBA8)
    white.fill(Color.WHITE)
    var mat:=ShaderMaterial.new()
    mat.shader=preload("res://prop_baked.gdshader")
    mat.set_shader_parameter("base_texture",ImageTexture.create_from_image(white))
    mat.set_shader_parameter("lighting_atlas",light)
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for point in [Vector3(-.4,-.4,0),Vector3(.4,.4,0),Vector3(-.4,.4,0),Vector3(-.4,-.4,0),Vector3(.4,-.4,0),Vector3(.4,.4,0)]:
        st.set_uv(Vector2(point.x+.4,point.y+.4)/.8)
        st.set_uv2(Vector2.ZERO)
        st.set_normal(Vector3.BACK)
        st.add_vertex(point)
    var mesh:=st.commit()
    mesh.surface_set_material(0,mat)
    var multi:=MultiMesh.new()
    multi.transform_format=MultiMesh.TRANSFORM_3D
    multi.use_custom_data=true
    multi.mesh=mesh
    multi.instance_count=2
    multi.set_instance_transform(0,Transform3D(Basis.IDENTITY,Vector3(-.5,0,0)))
    multi.set_instance_transform(1,Transform3D(Basis.IDENTITY,Vector3(.5,0,0)))
    multi.set_instance_custom_data(0,Color(0,0,0,1))
    multi.set_instance_custom_data(1,Color(1,0,0,1))
    var instance:=MultiMeshInstance3D.new()
    instance.multimesh=multi
    vp.add_child(instance)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var result:=vp.get_texture().get_image()
    var left:=result.get_pixel(16,16)
    var right:=result.get_pixel(48,16)
    var ok:=left.r>left.b+.4 and right.b>right.r+.4
    print("ALIENPORT_STATIC_LIGHT_SHADER ","PASS" if ok else "FAIL"," left=",left," right=",right)
    # Isolate a near pulse on the left instance; a tilted normal must
    # suppress both its diffuse response and Phong highlight.
    image.fill(Color.BLACK)
    mat.set_shader_parameter("lighting_atlas",ImageTexture.create_from_image(image))
    var normal_image:=Image.create(1,1,false,Image.FORMAT_RGBA8)
    normal_image.fill(Color(.5,.5,1,1))
    mat.set_shader_parameter("prop_normal",ImageTexture.create_from_image(normal_image))
    mat.set_shader_parameter("prop_bump",true)
    mat.set_shader_parameter("prop_phong",true)
    mat.set_shader_parameter("phong_exponent",8.0)
    mat.set_shader_parameter("phong_boost",2.0)
    mat.set_shader_parameter("pulse_position_radius",PackedVector4Array([Vector4(-.5,0,1,1.3),Vector4.ZERO]))
    mat.set_shader_parameter("pulse_color_energy",PackedVector4Array([Vector4(1,1,1,2),Vector4.ZERO]))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var flat_image:=vp.get_texture().get_image()
    var flat:=flat_image.get_pixel(16,16)
    var distant:=flat_image.get_pixel(48,16)
    normal_image.fill(Color(1,.5,.5,1))
    mat.set_shader_parameter("prop_normal",ImageTexture.create_from_image(normal_image))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var tilted:=vp.get_texture().get_image().get_pixel(16,16)
    var pulse_ok:=flat.r>tilted.r+.15 and flat.r>distant.r+.15
    print("ALIENPORT_PROP_NORMAL_PHONG_SHADER ","PASS" if pulse_ok else "FAIL"," flat=",flat," tilted=",tilted," distant=",distant)
    vp.queue_free()
    return ok and pulse_ok
