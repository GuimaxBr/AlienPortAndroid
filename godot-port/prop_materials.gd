extends Node3D
# Replace low-res opaque preview material on shared prop meshes before batching.
var materials: Dictionary={}
var authored_nodes: Dictionary={}
var meshes: Dictionary={}
var matched: Dictionary={}
var textures: Dictionary={}
var placements:=0
var surfaces:=0
var cutouts:=0
var translucent:=0

var bump_rows: Dictionary={}
var bump_textures: Dictionary={}
var bump_count:=0

func _normal_texture(row: Dictionary) -> Texture2D:
    var file:=String(row.get("file",""))
    if file.length()!=28 or not file.ends_with(".png") or file.contains("/") or file.contains("\\"):
        return null
    if not bump_textures.has(file):
        var path:="res://directional_materials/"+file
        if not ResourceLoader.exists(path,"Texture2D"):
            return null
        var tex:=load(path) as Texture2D
        if tex==null or tex.get_width()!=int(row.size[0]) or tex.get_height()!=int(row.size[1]):
            return null
        bump_textures[file]=tex
    return bump_textures[file]

func _read_bumps(digest: String) -> bool:
    if not FileAccess.file_exists("res://directional_lighting.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://directional_lighting.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest:
        return false
    for row in data.props:
        if not row.has("normal"):
            return false
        bump_rows[String(row.name)]=row
    return true

var dynamic_meshes: Dictionary={}
var dynamic_mats: Dictionary={}
var dynamic_normal_count:=0
var dynamic_emissive_count:=0
var dynamic_nodes:=0

func _dynamic_material(base: StandardMaterial3D) -> StandardMaterial3D:
    var id:=base.get_rid()
    if dynamic_mats.has(id):
        return dynamic_mats[id]
    var row: Dictionary=base.get_meta("source_vmt",{})
    var bump: bool=base.has_meta("source_normal") and not bool(base.get_meta("source_ssbump",false))
    var emissive: bool=row.get("emissive",false)
    if not bump and not emissive:
        return base
    var mat:=base.duplicate() as StandardMaterial3D
    if bump:
        mat.normal_enabled=true
        mat.normal_texture=base.get_meta("source_normal")
        dynamic_normal_count+=1
    if emissive:
        # Source uses base alpha to select emissive pixels. Preserve the
        # base RGB and generate a small mask only for moving entity surfaces.
        var img:=base.albedo_texture.get_image()
        if img.is_compressed() and img.decompress()!=OK:
            return null
        img.clear_mipmaps()
        img.convert(Image.FORMAT_RGBA8)
        var bytes:=img.get_data()
        for i in range(0,bytes.size(),4):
            var a:=float(bytes[i+3])/255.0
            for k in range(3):
                bytes[i+k]=roundi(float(bytes[i+k])*a)
            bytes[i+3]=255
        var emission_img:=Image.create_from_data(img.get_width(),img.get_height(),false,Image.FORMAT_RGBA8,bytes)
        emission_img.generate_mipmaps()
        mat.emission_enabled=true
        mat.emission=Color.WHITE
        mat.emission_operator=BaseMaterial3D.EMISSION_OP_MULTIPLY
        mat.emission_texture=ImageTexture.create_from_image(emission_img)
        dynamic_emissive_count+=1
    dynamic_mats[id]=mat
    return mat

func _dynamic_mesh(source: Mesh) -> Mesh:
    var id:=source.get_rid()
    if dynamic_meshes.has(id):
        return dynamic_meshes[id]
    var needs_tangents:=false
    for i in range(source.get_surface_count()):
        var base:=source.surface_get_material(i) as StandardMaterial3D
        if base==null:
            return null
        var arrays:=source.surface_get_arrays(i)
        var tangents: Variant=arrays[Mesh.ARRAY_TANGENT]
        if base.has_meta("source_normal") and not bool(base.get_meta("source_ssbump",false)) and (tangents==null or tangents.size()!=arrays[Mesh.ARRAY_VERTEX].size()*4):
            needs_tangents=true
    if not needs_tangents:
        dynamic_meshes[id]=source
        return source
    # Only regenerate tangents on the independent entity mesh, never on the
    # shared compiled static-light mesh or collision geometry.
    var rebuilt:=ArrayMesh.new()
    for i in range(source.get_surface_count()):
        var arrays:=source.surface_get_arrays(i)
        var mat:=source.surface_get_material(i) as StandardMaterial3D
        var tangents: Variant=arrays[Mesh.ARRAY_TANGENT]
        if mat.has_meta("source_normal") and not bool(mat.get_meta("source_ssbump",false)) and (tangents==null or tangents.size()!=arrays[Mesh.ARRAY_VERTEX].size()*4):
            var st:=SurfaceTool.new()
            st.create_from(source,i)
            st.generate_tangents()
            st.set_material(mat)
            st.commit(rebuilt)
        else:
            rebuilt.add_surface_from_arrays((source as ArrayMesh).surface_get_primitive_type(i),arrays)
            rebuilt.surface_set_material(rebuilt.get_surface_count()-1,mat)
        var actual:=rebuilt.surface_get_arrays(i)
        if actual[Mesh.ARRAY_VERTEX]!=arrays[Mesh.ARRAY_VERTEX] or actual[Mesh.ARRAY_INDEX]!=arrays[Mesh.ARRAY_INDEX]:
            print("ALIENPORT_ENTITY_TANGENTS geometry changed surface=",i)
            return null
    dynamic_meshes[id]=rebuilt
    return rebuilt

func _apply_dynamic(node: Node) -> bool:
    if node is MeshInstance3D and node.mesh!=null and String(node.name).begins_with("entity_"):
        var mesh:=_dynamic_mesh(node.mesh)
        if mesh==null:
            return false
        node.mesh=mesh
        var used:=false
        for i in range(mesh.get_surface_count()):
            var base:=mesh.surface_get_material(i) as StandardMaterial3D
            var mat:=_dynamic_material(base)
            if mat==null:
                return false
            if mat!=base:
                node.set_surface_override_material(i,mat)
                used=true
        dynamic_nodes+=int(used)
    for child in node.get_children():
        if not _apply_dynamic(child):
            return false
    return true

func _key(name: String) -> String:
    return name.to_lower().replace("/","_").replace("\\","_").replace(".","_")

func _texture(file: String) -> Texture2D:
    if file.length()!=28 or not file.ends_with(".png") or file.contains("/") or file.contains("\\"):
        return null
    if not textures.has(file):
        var path:="res://prop_materials/"+file
        if not ResourceLoader.exists(path,"Texture2D"):
            return null
        textures[file]=load(path)
    return textures[file]

func _material(row: Dictionary) -> StandardMaterial3D:
    var tex:=_texture(String(row.base.file))
    if tex==null or tex.get_width()!=int(row.base.size[0]) or tex.get_height()!=int(row.base.size[1]):
        return null
    var mat:=StandardMaterial3D.new()
    mat.resource_name=String(row.name)
    mat.albedo_texture=tex
    mat.albedo_color=Color(1,1,1,float(row.opacity))
    mat.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    # Preserve the preview's two-sided geometry; Source nocull also requires it.
    mat.cull_mode=BaseMaterial3D.CULL_DISABLED
    mat.roughness=clampf(sqrt(2.0/(float(row.phong_exponent)+2.0)),.24,.9) if row.phong else 1.0
    if row.cutout:
        mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
        mat.alpha_scissor_threshold=float(row.cutoff)
        cutouts+=1
    elif row.translucent or row.additive or float(row.opacity)<.999:
        mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
        mat.blend_mode=BaseMaterial3D.BLEND_MODE_ADD if row.additive else BaseMaterial3D.BLEND_MODE_MIX
        translucent+=1
    if row.shader=="unlitgeneric":
        mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.set_meta("source_vmt",row)
    if bump_rows.has(String(row.name)):
        var info: Dictionary=bump_rows[String(row.name)]
        var tex_normal:=_normal_texture(info.normal)
        if tex_normal==null:
            return null
        mat.set_meta("source_normal",tex_normal)
        mat.set_meta("source_ssbump",bool(info.ssbump))
        bump_count+=1
    # Keep the original alpha-mask image intact for the baked shader.
    return mat

func install(root: Node,digest: String) -> bool:
    if not FileAccess.file_exists("res://prop_materials.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://prop_materials.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or not data.get("missing",[]).is_empty():
        return false
    var layout: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://prop_mesh_materials.json"))
    if not layout is Dictionary or layout.get("map_sha256")!=digest or not layout.get("nodes") is Dictionary:
        return false
    if not _read_bumps(digest):
        return false
    authored_nodes=layout.nodes
    for row in data.materials:
        var key:=_key(String(row.name))
        if materials.has(key):
            return false
        var mat:=_material(row)
        if mat==null:
            return false
        materials[key]=mat
    if not _apply(root) or not _apply_dynamic(root):
        return false
    print("ALIENPORT_ENTITY_MATERIALS nodes=",dynamic_nodes," normals=",dynamic_normal_count," emissive=",dynamic_emissive_count)
    print("ALIENPORT_PROP_MATERIALS matched=",matched.size()," total=",materials.size()," placements=",placements," meshes=",meshes.size()," surfaces=",surfaces," cutout=",cutouts," translucent=",translucent)
    print("ALIENPORT_PROP_NORMAL_TEXTURES loaded=",bump_count," unique=",bump_textures.size())
    return bump_count==bump_rows.size() and placements==authored_nodes.size() and matched.size()==materials.size() and materials.size()==78 and cutouts==6 and translucent==1

func _apply(node: Node) -> bool:
    if node is MeshInstance3D and node.mesh!=null and (String(node.name).begins_with("prop_") or String(node.name).begins_with("entity_")):
        var label:=String(node.name)
        if not authored_nodes.has(label):
            return false
        var expected: Array=authored_nodes[label]
        placements+=1
        var mesh: Mesh=node.mesh
        if expected.size()!=mesh.get_surface_count():
            return false
        var rid:=mesh.get_rid()
        if not meshes.has(rid):
            for i in range(mesh.get_surface_count()):
                var base:=mesh.surface_get_material(i)
                var key:=_key(String(expected[i]))
                if base==null or not materials.has(key):
                    print("ALIENPORT_PROP_MATERIAL missing=",key," node=",label)
                    return false
                var actual:=_key(base.resource_name)
                if actual!=key:
                    print("ALIENPORT_PROP_MATERIAL_ALIAS node=",label," surface=",i," imported=",actual," source=",key)
                mesh.surface_set_material(i,materials[key])
                matched[key]=true
                surfaces+=1
            meshes[rid]=expected
        elif meshes[rid]!=expected:
            return false
    for child in node.get_children():
        if not _apply(child):
            return false
    return true

func self_test() -> bool:
    var ok:=true
    for key in materials:
        var mat: StandardMaterial3D=materials[key]
        if mat.transparency!=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
            continue
        var img:=mat.albedo_texture.get_image()
        if img.is_compressed():
            img.decompress()
        var seen_clear:=false
        var seen_solid:=false
        for y in range(0,img.get_height(),4):
            for x in range(0,img.get_width(),4):
                var a:=img.get_pixel(x,y).a
                seen_clear=seen_clear or a<mat.alpha_scissor_threshold
                seen_solid=seen_solid or a>=mat.alpha_scissor_threshold
        ok=ok and seen_clear and seen_solid
        print("ALIENPORT_PROP_ALPHA name=",key," transparent=",seen_clear," solid=",seen_solid)
    print("ALIENPORT_PROP_MATERIAL_FIXTURE ","PASS" if ok else "FAIL")
    return ok
