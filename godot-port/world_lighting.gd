extends Node3D
const LightShader = preload("res://world_lightmap.gdshader")
const TranslucentShader = preload("res://world_translucent.gdshader")
const AdditiveShader = preload("res://world_additive.gdshader")
var installed := false
var lit_mesh: MeshInstance3D
var original: MeshInstance3D
var white: ImageTexture
var surfaces: Array[ShaderMaterial]=[]
var pulse_active:=false
var static_props: Node3D
var reflections:=preload("res://map_reflections.gd").new()

var directional_rows: Dictionary={}
var directional_states: Dictionary={}
var directional_surfaces: Array[ShaderMaterial]=[]
var directional_textures: Dictionary={}
var directional_size:=Vector2.ZERO
var directional_mask:=-1

func _directional_texture(row: Dictionary) -> Texture2D:
    var file:=String(row.get("file",""))
    if file.length()!=28 or not file.ends_with(".png") or file.contains("/") or file.contains("\\"):
        return null
    if not directional_textures.has(file):
        var path:="res://directional_materials/"+file
        if not ResourceLoader.exists(path,"Texture2D"):
            return null
        var tex:=load(path) as Texture2D
        if tex==null or tex.get_width()!=int(row.size[0]) or tex.get_height()!=int(row.size[1]):
            return null
        directional_textures[file]=tex
    return directional_textures[file]

func _read_directional(digest: String) -> bool:
    if not FileAccess.file_exists("res://directional_lighting.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://directional_lighting.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest:
        return false
    directional_size=Vector2(int(data.width),int(data.height))
    if directional_size.x<1 or directional_size.y<1 or directional_size.x>2048 or directional_size.y>2048:
        return false
    for row in data.world:
        if not row.has("normal") or directional_rows.has(row.name):
            return false
        directional_rows[String(row.name)]=row
    for row in data.states:
        var mask:=int(row.mask)
        var file:="directional_%d.png"%mask
        var path:="res://directional_materials/"+file
        if row.file!=file or not ResourceLoader.exists(path,"Texture2D"):
            return false
        directional_states[mask]=path
    print("ALIENPORT_DIRECTIONAL_LAYOUT faces=",data.faces," switched=",data.switched_faces," atlas=",directional_size*2," normals=",directional_rows.size())
    return directional_states.size()==5

func _bind_directional(material: ShaderMaterial,name: String,terrain: bool) -> bool:
    if not directional_rows.has(name):
        return true
    var row: Dictionary=directional_rows[name]
    var normal:=_directional_texture(row.normal)
    if normal==null:
        return false
    material.set_shader_parameter("bump_texture",normal)
    material.set_shader_parameter("bump_ssbump",bool(row.ssbump))
    material.set_shader_parameter("directional_size",directional_size)
    if row.has("normal2") and terrain:
        var normal2:=_directional_texture(row.normal2)
        if normal2==null:
            return false
        material.set_shader_parameter("bump_texture2",normal2)
        material.set_shader_parameter("bump_blend",true)
    directional_surfaces.append(material)
    return true

func set_directional_style(mask: int) -> bool:
    if directional_states.is_empty() or mask==directional_mask:
        return true
    if not directional_states.has(mask):
        return false
    var tex:=load(String(directional_states[mask])) as Texture2D
    if tex==null or tex.get_size()!=directional_size*2:
        return false
    for material in directional_surfaces:
        material.set_shader_parameter("directional_atlas",tex)
        material.set_shader_parameter("directional_enabled",true)
    directional_mask=mask
    print("ALIENPORT_DIRECTIONAL_STYLE mask=",mask," surfaces=",directional_surfaces.size())
    return true

func _solid(color: Color) -> ImageTexture:
    var image := Image.create(2,2,false,Image.FORMAT_RGBA8)
    image.fill(color)
    return ImageTexture.create_from_image(image)

func _staged_texture(name: String) -> Texture2D:
    if name.length()!=28 or not name.ends_with(".png") or name.contains("/") or name.contains("\\"):
        return null
    var path:="res://world_materials/"+name
    return load(path) as Texture2D if ResourceLoader.exists(path,"Texture2D") else null

func _material(base: Material, atlas: Texture2D, row: Dictionary={}) -> ShaderMaterial:
    if white == null:
        white = _solid(Color.WHITE)
    var material := ShaderMaterial.new()
    material.shader = AdditiveShader if row.get("additive",false) else (TranslucentShader if row.get("translucent",false) else LightShader)
    var texture: Texture2D = white
    var tint := Color.WHITE
    if base is StandardMaterial3D:
        if base.albedo_texture != null:
            texture = base.albedo_texture
        tint = base.albedo_color
    var staged:=_staged_texture(String(row.get("base","")))
    if staged!=null:
        texture=staged
    var detail:=_staged_texture(String(row.get("detail","")))
    material.set_shader_parameter("cutout",bool(row.get("cutout",false)) and staged!=null)
    material.set_shader_parameter("cutoff",float(row.get("cutoff",.5)))
    material.set_shader_parameter("self_illum",bool(row.get("emissive",false)) and staged!=null)
    material.set_shader_parameter("opacity",float(row.get("opacity",1.0)))
    material.set_shader_parameter("use_detail",detail!=null)
    material.set_shader_parameter("detail_texture",detail if detail!=null else white)
    material.set_shader_parameter("detail_scale",float(row.get("detail_scale",4.0)))
    material.set_shader_parameter("detail_factor",float(row.get("detail_factor",1.0)))
    material.set_shader_parameter("base_texture",texture)
    material.set_shader_parameter("terrain_blend",false)
    material.set_shader_parameter("base_tint",tint)
    material.set_shader_parameter("irradiance",atlas)
    material.set_shader_parameter("pulse_position_radius",PackedVector4Array([Vector4.ZERO,Vector4.ZERO]))
    material.set_shader_parameter("pulse_color_energy",PackedVector4Array([Vector4.ZERO,Vector4.ZERO]))
    material.set_shader_parameter("projector_color_energy",PackedVector4Array([Vector4.ZERO,Vector4.ZERO]))
    return material

func _find_mesh(node: Node) -> MeshInstance3D:
    if node is MeshInstance3D:
        return node as MeshInstance3D
    for child in node.get_children():
        var found := _find_mesh(child)
        if found != null:
            return found
    return null

func install(world: MeshInstance3D, digest: String) -> bool:
    if not FileAccess.file_exists("res://lightmap_info.json"):
        print("ALIENPORT_LIGHTMAP pending original atlas")
        return false
    var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://lightmap_info.json"))
    if not info is Dictionary or info.get("map_sha256","") != digest:
        push_warning("ALIENPORT_LIGHTMAP metadata mismatch")
        return false
    if not ResourceLoader.exists("res://lit_world.glb") or not ResourceLoader.exists("res://world_lightmap.png"):
        return false
    var terrain: Dictionary={}
    if FileAccess.file_exists("res://terrain_materials.json"):
        var layout: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://terrain_materials.json"))
        if layout is Dictionary and layout.get("map_sha256")==digest and layout.get("geometry_verified",false) and ResourceLoader.exists("res://terrain_world.glb","PackedScene"):
            for row in layout.materials:
                terrain[String(row.name)]=row
    var scene := load("res://terrain_world.glb" if not terrain.is_empty() else "res://lit_world.glb") as PackedScene
    var atlas := load("res://world_lightmap.png") as Texture2D
    if scene == null or atlas == null or atlas.get_width() != int(info.size) or atlas.get_height() != int(info.size):
        return false
    var model := scene.instantiate()
    var candidate := _find_mesh(model)
    if candidate == null or candidate.mesh == null:
        model.free()
        return false
    var rows: Array=[]
    if FileAccess.file_exists("res://world_materials.json"):
        var layout: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://world_materials.json"))
        if layout is Dictionary and layout.get("map_sha256")==digest and int(layout.get("surface_count",0))==candidate.mesh.get_surface_count():
            rows=layout.get("surfaces",[])
    surfaces.clear()
    if not _read_directional(digest) or not reflections.configure(digest,"world"):
        model.free()
        return false
    var applied:=0
    var blend_count:=0
    for i in range(candidate.mesh.get_surface_count()):
        var arrays := candidate.mesh.surface_get_arrays(i)
        var uv2: Variant = arrays[Mesh.ARRAY_TEX_UV2]
        if uv2 == null or uv2.size() != arrays[Mesh.ARRAY_VERTEX].size():
            model.free()
            return false
        var base:=candidate.mesh.surface_get_material(i)
        var row: Dictionary={}
        # Match imported material name to source surface before applying any properties.
        if i<rows.size() and base!=null:
            var actual:=base.resource_name.to_lower().replace("/","_").replace("\\","_").replace(".","_")
            var expected:=String(rows[i].get("name","")).to_lower().replace("/","_").replace("\\","_").replace(".","_")
            if actual==expected:
                row=rows[i]
                applied+=1
        var material:=_material(base,atlas,row)
        if terrain.has(String(row.get("name",""))):
            var tr: Dictionary=terrain[String(row.name)]
            var colors: Variant=arrays[Mesh.ARRAY_COLOR]
            if colors==null or colors.size()!=arrays[Mesh.ARRAY_VERTEX].size():
                model.free()
                return false
            var lo:=1.0
            var hi:=0.0
            for c in colors:
                lo=minf(lo,c.a)
                hi=maxf(hi,c.a)
            var textures: Array[Texture2D]=[]
            for key in ["base","base2"]:
                var file:=String(tr[key])
                if file.length()!=28 or file.contains("/") or not ResourceLoader.exists("res://terrain_materials/"+file,"Texture2D"):
                    model.free()
                    return false
                textures.append(load("res://terrain_materials/"+file) as Texture2D)
            if hi-lo<.5 or textures.has(null):
                model.free()
                return false
            material.set_shader_parameter("base_texture",textures[0])
            material.set_shader_parameter("terrain_base2",textures[1])
            material.set_shader_parameter("terrain_blend",true)
            blend_count+=1
            print("ALIENPORT_TERRAIN_BLEND name=",row.name," alpha=",lo,"..",hi)
        if not _bind_directional(material,String(row.get("name","")),terrain.has(String(row.get("name","")))):
            model.free()
            return false
        if not reflections.bind(material,String(row.get("name",""))):
            model.free()
            return false
        surfaces.append(material)
        candidate.set_surface_override_material(i,material)
    print("ALIENPORT_WORLD_MATERIALS applied=",applied," available=",rows.size()," terrain=",blend_count)
    if blend_count!=terrain.size():
        model.free()
        return false
    print("ALIENPORT_WORLD_REFLECTIONS bound=",reflections.bound," unique_textures=",reflections.textures.size())
    if reflections.bound!=reflections.rows.size() or directional_surfaces.size()!=directional_rows.size() or not set_directional_style(9):
        model.free()
        return false
    add_child(model)
    original = world
    lit_mesh = candidate
    # Original mesh remains available for the collision and navigation data.
    original.hide()
    installed = true
    print("ALIENPORT_LIGHTMAP installed surfaces=",lit_mesh.mesh.get_surface_count()," faces=",info.faces)
    return true

func set_pulses(positions: PackedVector4Array,colors: PackedVector4Array) -> void:
    var on:=colors[0].w>.001 or colors[1].w>.001
    if not on and not pulse_active:
        return
    pulse_active=on
    if static_props!=null:
        static_props.set_pulses(positions,colors)
    for material in surfaces:
        material.set_shader_parameter("pulse_position_radius",positions)
        material.set_shader_parameter("pulse_color_energy",colors)

func toggle() -> void:
    if installed:
        lit_mesh.visible = not lit_mesh.visible
        original.visible = not lit_mesh.visible

func shader_fixture() -> bool:
    # Controlled render test in a private offscreen viewport, no desktop capture.
    var vp := SubViewport.new()
    vp.size = Vector2i(32,32)
    vp.own_world_3d = true
    vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    add_child(vp)
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 2.0
    vp.add_child(camera)
    camera.position = Vector3(0,0,2)
    camera.current = true
    var quad := MeshInstance3D.new()
    var mesh := QuadMesh.new()
    mesh.size = Vector2(2,2)
    quad.mesh = mesh
    var base := StandardMaterial3D.new()
    base.albedo_texture = _solid(Color(0.8,0.6,0.4))
    quad.material_override = _material(base,_solid(Color(0.5,0.5,0.5)))
    vp.add_child(quad)
    var env:=WorldEnvironment.new()
    env.environment=Environment.new()
    env.environment.background_mode=Environment.BG_COLOR
    env.environment.background_color=Color.BLACK
    vp.add_child(env)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var pixel := vp.get_texture().get_image().get_pixel(16,16)
    var transparent:=_material(base,_solid(Color.WHITE))
    transparent.set_shader_parameter("base_texture",_solid(Color(1,0,0,0)))
    transparent.set_shader_parameter("cutout",true)
    quad.material_override=transparent
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var discarded:=vp.get_texture().get_image().get_pixel(16,16)
    var emissive:=_material(base,_solid(Color.BLACK))
    emissive.set_shader_parameter("base_texture",_solid(Color(1,0,0,1)))
    emissive.set_shader_parameter("self_illum",true)
    quad.material_override=emissive
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var emitted:=vp.get_texture().get_image().get_pixel(16,16)
    quad.material_override=_material(base,_solid(Color.WHITE),{"translucent":true,"opacity":.5})
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var blend:=vp.get_texture().get_image().get_pixel(16,16)
    quad.material_override=_material(base,_solid(Color.WHITE),{"additive":true,"opacity":.5})
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var added:=vp.get_texture().get_image().get_pixel(16,16)
    var dynamic:=_material(base,_solid(Color(.15,.15,.15)))
    quad.material_override=dynamic
    dynamic.set_shader_parameter("pulse_position_radius",PackedVector4Array([Vector4(0,0,.7,3),Vector4.ZERO]))
    dynamic.set_shader_parameter("pulse_color_energy",PackedVector4Array([Vector4(1,.25,.05,1),Vector4.ZERO]))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var near:=vp.get_texture().get_image().get_pixel(16,16)
    dynamic.set_shader_parameter("pulse_position_radius",PackedVector4Array([Vector4(0,0,7,3),Vector4.ZERO]))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var far:=vp.get_texture().get_image().get_pixel(16,16)
    # Synthetic projector facing a white quad. Explicit depth encodings
    # exercise the same shader path as both authored static projector maps.
    var projected:=_material(base,_solid(Color(.10,.10,.10)))
    quad.material_override=projected
    projected.set_shader_parameter("projection_cookie",_solid(Color.WHITE))
    projected.set_shader_parameter("projection_depth",_solid(Color.WHITE))
    projected.set_shader_parameter("projector_position_far",PackedVector4Array([Vector4(0,0,1,4),Vector4.ZERO]))
    projected.set_shader_parameter("projector_direction_near",PackedVector4Array([Vector4(0,0,-1,.1),Vector4.ZERO]))
    projected.set_shader_parameter("projector_right_tan",PackedVector4Array([Vector4(1,0,0,1),Vector4.ZERO]))
    projected.set_shader_parameter("projector_up_shadow",PackedVector4Array([Vector4(0,1,0,1),Vector4.ZERO]))
    projected.set_shader_parameter("projector_color_energy",PackedVector4Array([Vector4(1,1,1,1),Vector4.ZERO]))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var open_pixel:=vp.get_texture().get_image().get_pixel(16,16)
    projected.set_shader_parameter("projection_depth",_solid(Color.BLACK))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var occluded_pixel:=vp.get_texture().get_image().get_pixel(16,16)
    var projection_ok:=open_pixel.r>occluded_pixel.r+.2 and occluded_pixel.r<.2
    print("ALIENPORT_PROJECTOR_SHADER ","PASS" if projection_ok else "FAIL"," open=",open_pixel," blocked=",occluded_pixel)
    var transition:=_material(base,_solid(Color.WHITE))
    transition.set_shader_parameter("base_texture",_solid(Color(1,0,0)))
    transition.set_shader_parameter("terrain_base2",_solid(Color(0,1,0)))
    transition.set_shader_parameter("terrain_blend",true)
    var st:=SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for p in [Vector3(-1,-1,0),Vector3(1,1,0),Vector3(-1,1,0),Vector3(-1,-1,0),Vector3(1,-1,0),Vector3(1,1,0)]:
        st.set_color(Color(1,1,1,(p.x+1)*.5))
        st.set_normal(Vector3.BACK)
        st.set_uv(Vector2((p.x+1)*.5,(p.y+1)*.5))
        st.add_vertex(p)
    quad.mesh=st.commit()
    quad.material_override=transition
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var left:=vp.get_texture().get_image().get_pixel(4,16)
    var right:=vp.get_texture().get_image().get_pixel(27,16)
    var terrain_ok:=left.r>left.g+.5 and right.g>right.r+.5
    print("ALIENPORT_TERRAIN_SHADER ","PASS" if terrain_ok else "FAIL"," left=",left," right=",right)
    # Distinct color planes and exact Source tangent-basis direction.
    var bump_fixture:=_material(base,_solid(Color(.1,.1,.1)))
    bump_fixture.set_shader_parameter("base_texture",_solid(Color.WHITE))
    var planes:=Image.create(4,4,false,Image.FORMAT_RGBA8)
    planes.fill(Color(0,0,0,0))
    planes.fill_rect(Rect2i(0,0,2,2),Color(.8,0,0,1))
    planes.fill_rect(Rect2i(2,0,2,2),Color(0,.8,0,1))
    planes.fill_rect(Rect2i(0,2,2,2),Color(0,0,.8,1))
    bump_fixture.set_shader_parameter("directional_atlas",ImageTexture.create_from_image(planes))
    bump_fixture.set_shader_parameter("directional_size",Vector2(2,2))
    bump_fixture.set_shader_parameter("directional_enabled",true)
    bump_fixture.set_shader_parameter("bump_texture",_solid(Color(.90824829,.5,.78867513,1)))
    var bump_mesh:=SurfaceTool.new()
    bump_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
    for p in [Vector3(-1,-1,0),Vector3(1,1,0),Vector3(-1,1,0),Vector3(-1,-1,0),Vector3(1,-1,0),Vector3(1,1,0)]:
        bump_mesh.set_normal(Vector3.BACK)
        bump_mesh.set_uv(Vector2.ZERO)
        bump_mesh.set_uv2(Vector2(.5/2048.0,.5/2048.0))
        bump_mesh.add_vertex(p)
    quad.mesh=bump_mesh.commit()
    quad.material_override=bump_fixture
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var red_plane:=vp.get_texture().get_image().get_pixel(16,16)
    bump_fixture.set_shader_parameter("bump_texture",_solid(Color(.295875855,.85355339,.78867513,1)))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var green_plane:=vp.get_texture().get_image().get_pixel(16,16)
    bump_fixture.set_shader_parameter("directional_enabled",false)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var flat_pixel:=vp.get_texture().get_image().get_pixel(16,16)
    var directional_ok:=red_plane.r>red_plane.g+.5 and green_plane.g>green_plane.r+.5 and flat_pixel.r<.2
    print("ALIENPORT_DIRECTIONAL_SHADER ","PASS" if directional_ok else "FAIL"," red=",red_plane," green=",green_plane," fallback=",flat_pixel)
    # Six different colors verify face order, Source-axis conversion,
    # base-alpha inversion and the original normal-alpha mask.
    var cube_image:=Image.create(12,8,false,Image.FORMAT_RGBA8)
    var face_colors: Array[Color]=[Color(0,1,0),Color(0,0,1),Color(0,1,1),Color(1,0,0),Color(1,1,0),Color(1,0,1)]
    for i in range(6):
        cube_image.fill_rect(Rect2i((i%3)*4,floori(float(i)/3.0)*4,4,4),face_colors[i])
    var env_test:=_material(base,_solid(Color.BLACK))
    env_test.set_shader_parameter("reflection_cube",ImageTexture.create_from_image(cube_image))
    env_test.set_shader_parameter("reflection_side",2.0)
    env_test.set_shader_parameter("reflection_enabled",true)
    env_test.set_shader_parameter("reflection_mask_mode",1)
    env_test.set_shader_parameter("base_texture",_solid(Color(0,0,0,0)))
    quad.material_override=env_test
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var reflected:=vp.get_texture().get_image().get_pixel(16,16)
    env_test.set_shader_parameter("base_texture",_solid(Color(0,0,0,1)))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var blocked_reflection:=vp.get_texture().get_image().get_pixel(16,16)
    env_test.set_shader_parameter("reflection_mask_mode",2)
    env_test.set_shader_parameter("directional_enabled",true)
    env_test.set_shader_parameter("directional_size",Vector2(2,2))
    env_test.set_shader_parameter("directional_atlas",ImageTexture.create_from_image(planes))
    env_test.set_shader_parameter("bump_texture",_solid(Color(.5,.5,1,1)))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var normal_mask_on:=vp.get_texture().get_image().get_pixel(16,16)
    env_test.set_shader_parameter("bump_texture",_solid(Color(.5,.5,1,0)))
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    var normal_mask_off:=vp.get_texture().get_image().get_pixel(16,16)
    var reflect_ok:=reflected.r>.8 and reflected.g<.1 and reflected.b<.1 and blocked_reflection.r<.05 and normal_mask_on.r>.8 and normal_mask_off.r<.05
    print("ALIENPORT_REFLECTION_SHADER ","PASS" if reflect_ok else "FAIL"," base=",reflected," blocked=",blocked_reflection," normal_on=",normal_mask_on," normal_off=",normal_mask_off)
    vp.queue_free()
    # Gamma behavior varies by rendering backend; verify non-black attenuation and channel order.
    var passed := pixel.r > 0.12 and pixel.r < 0.79 and pixel.r > pixel.g and pixel.g > pixel.b and pixel.b > 0.03
    passed=passed and discarded.r<.03 and emitted.r>.9 and blend.r>.1 and blend.r<.79 and added.r>.1 and added.r<.79
    print("ALIENPORT_MATERIAL_SHADER cutout=",discarded," emissive=",emitted," blend=",blend," additive=",added)
    passed=passed and near.r>far.r+.15 and near.r>near.b+.2 and far.r<.2
    print("ALIENPORT_DYNAMIC_LIGHT ", "PASS" if near.r>far.r+.15 else "FAIL"," near=",near," far=",far)
    print("ALIENPORT_LIGHT_SHADER ", "PASS" if passed else "FAIL", " pixel=",pixel)
    return passed and projection_ok and terrain_ok and directional_ok and reflect_ok
