extends Node3D
# One atlas, spatial batches of compiled detail sprites, no per-plant nodes.
var cells: Array[Dictionary]=[]
var total:=0
var active:=0
var peak:=0
var visited: Dictionary={}
var refresh:=0.0
var style_material: ShaderMaterial
var states: Array=[]
var style_mask:=-1
var style_seen: Dictionary={}

func configure(digest: String) -> bool:
    if not FileAccess.file_exists("res://map_details.json"):
        return true
    var data: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://map_details.json"))
    if not data is Dictionary or data.get("map_sha256")!=digest or not data.get("missing",[]).is_empty():
        print("ALIENPORT_DETAIL_INVALID check=18")
        return false
    if not ResourceLoader.exists("res://map_details.glb","PackedScene"):
        print("ALIENPORT_DETAIL_INVALID check=20")
        return false
    var styled:=false
    var atlas: Texture2D
    if FileAccess.file_exists("res://detail_lighting.json"):
        var lighting: Variant=JSON.parse_string(FileAccess.get_file_as_string("res://detail_lighting.json"))
        if not lighting is Dictionary or lighting.get("map_sha256")!=digest or int(lighting.get("records",0))!=int(data.source_count):
            print("ALIENPORT_DETAIL_INVALID check=26")
            return false
        states=[]
        for value in lighting.states:
            states.append(int(value))
        if states!=[9,8,12,14,30] or not ResourceLoader.exists("res://map_details_lit.glb","PackedScene") or not ResourceLoader.exists("res://detail_light_styles.png","Texture2D"):
            print("ALIENPORT_DETAIL_INVALID check=31")
            return false
        atlas=load("res://detail_light_styles.png") as Texture2D
        if atlas==null or atlas.get_width()!=2048 or atlas.get_height()!=5:
            print("ALIENPORT_DETAIL_INVALID check=34")
            return false
        styled=true
    var scene:=load("res://map_details_lit.glb" if styled else "res://map_details.glb") as PackedScene
    if scene==null:
        print("ALIENPORT_DETAIL_INVALID check=38")
        return false
    var root:=scene.instantiate()
    add_child(root)
    var mat: ShaderMaterial
    var triangles:=0
    for row in data.cells:
        var node:=root.find_child(String(row.name),true,false) as MeshInstance3D
        if node==null or node.mesh==null or node.mesh.get_surface_count()!=1:
            print("ALIENPORT_DETAIL_INVALID check=46")
            return false
        var arr:=node.mesh.surface_get_arrays(0)
        var colors: Variant=arr[Mesh.ARRAY_COLOR]
        if colors==null or colors.size()!=arr[Mesh.ARRAY_VERTEX].size():
            print("ALIENPORT_DETAIL_INVALID check=50")
            return false
        if styled and (arr[Mesh.ARRAY_TEX_UV2]==null or arr[Mesh.ARRAY_TEX_UV2].size()!=arr[Mesh.ARRAY_VERTEX].size()):
            print("ALIENPORT_DETAIL_INVALID check=52")
            return false
        if mat==null:
            var base:=node.mesh.surface_get_material(0) as StandardMaterial3D
            if base==null or base.albedo_texture==null:
                print("ALIENPORT_DETAIL_INVALID check=56")
                return false
            mat=ShaderMaterial.new()
            mat.shader=preload("res://map_details.gdshader")
            mat.set_shader_parameter("detail_atlas",base.albedo_texture)
            if styled:
                mat.set_shader_parameter("detail_light",atlas)
                mat.set_shader_parameter("styled",true)
                style_material=mat
        node.material_override=mat
        node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.hide()
        var p: Array=row.center
        cells.append({"node":node,"center":Vector3(p[0],p[1],p[2]),"triangles":int(row.triangles)})
        triangles+=int(row.triangles)
    total=int(data.rendered)
    print("ALIENPORT_DETAILS installed=",total," cells=",cells.size()," triangles=",triangles," lightstyles=",styled)
    return total==int(data.source_count) and total==1872 and triangles==3744 and cells.size()==10

func set_light_style(mask: int) -> void:
    if style_material==null or mask==style_mask:
        return
    var index:=states.find(mask)
    if index<0:
        return
    style_material.set_shader_parameter("style_y",(float(index)+.5)/float(states.size()))
    style_mask=mask
    style_seen[mask]=true
    print("ALIENPORT_DETAIL_LIGHT mask=",mask)

func step(delta: float,point: Vector3) -> void:
    refresh=maxf(0,refresh-delta)
    if refresh>0:
        return
    refresh=.25
    active=0
    for i in range(cells.size()):
        var row:=cells[i]
        var close: bool=point.distance_to(row.center)<32
        row.node.visible=close
        if close:
            visited[i]=true
            active+=1
    peak=maxi(peak,active)

func reset() -> void:
    refresh=0
    active=0
    peak=0
    visited.clear()
    style_seen.clear()
    style_mask=-1
