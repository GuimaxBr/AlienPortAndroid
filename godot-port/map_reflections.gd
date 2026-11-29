extends RefCounted
# Private reflection manifests retain the VMT-to-probe mapping. Deduplicate
# decoded pixels, not probe metadata; current map's five HDR probes are equal.
var rows: Dictionary={}
var textures: Dictionary={}
var probes: Array=[]
var bound:=0
var prop_cube: Dictionary={}

func configure(digest: String,category: String) -> bool:
    if not FileAccess.file_exists("res://reflection_lighting.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://reflection_lighting.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or not data.get("missing",[]).is_empty():
        return false
    probes=data.probes
    for row in data[category]:
        rows[String(row.name)]=row
    if category=="props" and not probes.is_empty():
        var first: Dictionary=probes[0].cube
        for probe in probes:
            if probe.cube.sha256!=first.sha256:
                # Do not silently assign the wrong environment to future maps.
                push_error("Distinct prop cubemaps need per-instance probe selection")
                return false
        prop_cube=first
    print("ALIENPORT_REFLECTION_LAYOUT category=",category," materials=",rows.size()," probes=",probes.size())
    return true

func _texture(row: Dictionary,folder: String) -> Texture2D:
    var file:=String(row.get("file",""))
    var key:=String(row.get("sha256",file))
    if file.length()!=28 or not file.ends_with(".png") or file.contains("/") or file.contains("\\"):
        return null
    if not textures.has(key):
        var path:="res://"+folder+"/"+file
        if not ResourceLoader.exists(path,"Texture2D"):
            return null
        textures[key]=load(path) as Texture2D
    return textures[key]

func bind(material: ShaderMaterial,name: String) -> bool:
    if not rows.has(name):
        return true
    var row: Dictionary=rows[name]
    var cube: Dictionary=row.get("cube",prop_cube)
    if cube.is_empty():
        return false
    var tex:=_texture(cube,"reflection_materials")
    var side:=int(cube.side)
    if tex==null or tex.get_width()!=(side+2)*3 or tex.get_height()!=(side+2)*2:
        return false
    var mode:=int(row.mask_mode)
    if mode==3:
        var mask:=_texture(row.mask,"reflection_materials")
        if mask==null:
            return false
        material.set_shader_parameter("reflection_mask",mask)
    material.set_shader_parameter("reflection_cube",tex)
    material.set_shader_parameter("reflection_side",float(side))
    material.set_shader_parameter("reflection_tint",Vector3(row.tint[0],row.tint[1],row.tint[2]))
    material.set_shader_parameter("reflection_contrast",float(row.contrast))
    material.set_shader_parameter("reflection_saturation",float(row.saturation))
    material.set_shader_parameter("reflection_fresnel",float(row.fresnel))
    material.set_shader_parameter("reflection_mask_mode",mode)
    material.set_shader_parameter("reflection_enabled",true)
    bound+=1
    return true
