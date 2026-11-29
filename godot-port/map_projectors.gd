extends Node3D
# Two authored static projectors. CPU ray-traced, low-resolution brush-only
# occlusion atlas avoids extra real-time shadow rendering in Compatibility.
const SIZE:=64
const LIMIT:=2
var rows: Array[Dictionary]=[]
var events: Node3D
var world: Node3D
var depth: ImageTexture
var cookie: Texture2D
var colors:=PackedVector4Array([Vector4.ZERO,Vector4.ZERO])
var active_count:=0
var built:=false
var shadow_hits:=0
var ray_count:=0
var peak_active:=0
var visited: Dictionary={}

func configure(data: Dictionary,io: Node3D,lighting: Node3D) -> bool:
    events=io
    world=lighting
    for row in data.get("entities",[]):
        if row.cls!="env_projectedtexture":
            continue
        if rows.size()>=LIMIT:
            return false
        var k: Dictionary=row.keys
        var id:=int(row.id)
        var p: Array=row.position
        var a:=String(k.get("angles","0 0 0")).split(" ",false)
        var c:=String(k.get("lightcolor","255 255 255 200")).split(" ",false)
        if p.size()!=3 or a.size()!=3 or c.size()!=4:
            return false
        var path:="res://map_light_textures/projected_%d.png"%id
        if not ResourceLoader.exists(path,"Texture2D"):
            return false
        var tex:=load(path) as Texture2D
        if tex==null:
            return false
        if cookie==null:
            cookie=tex
        elif tex.get_image().get_data()!=cookie.get_image().get_data():
            return false
        var pitch:=deg_to_rad(float(a[0]))
        var yaw:=deg_to_rad(float(a[1]))
        var roll:=deg_to_rad(float(a[2]))
        var f:=Vector3(cos(pitch)*cos(yaw),-sin(pitch),-cos(pitch)*sin(yaw)).normalized()
        var right:=f.cross(Vector3.UP).normalized()
        if right.length_squared()<.01:
            right=f.cross(Vector3.RIGHT).normalized()
        right=right.rotated(f,roll)
        var up:=right.cross(f).normalized()
        var near_z:=clampf(float(k.get("nearz",4))*.0254,.025,2)
        var far_z:=clampf(float(k.get("farz",750))*.0254,near_z+.1,40)
        var tan_half:=tan(deg_to_rad(clampf(float(k.get("lightfov",90)),1,150)*.5))
        var pos:=Vector3(float(p[0]),float(p[1]),float(p[2]))
        var rgb:=Vector3(float(c[0]),float(c[1]),float(c[2]))/255.0
        var energy:=clampf(float(c[3])/255.0*float(k.get("brightnessscale",1)),0,2)
        rows.append({"id":id,"position":pos,"direction":f,"right":right,"up":up,"near":near_z,"far":far_z,"tan":tan_half,"color":rgb,"energy":energy,"shadows":int(k.get("enableshadows",0))!=0,"initial":(int(k.get("spawnflags",0))&1)!=0 and int(k.get("lightworld",1))!=0})
    print("ALIENPORT_PROJECTORS configured=",rows.size())
    return rows.size()==LIMIT

func _build_depth() -> void:
    var started:=Time.get_ticks_msec()
    var img:=Image.create(SIZE*LIMIT,SIZE,false,Image.FORMAT_RGBA8)
    img.fill(Color.WHITE)
    var space:=get_world_3d().direct_space_state
    var positions:=PackedVector4Array()
    var directions:=PackedVector4Array()
    var rights:=PackedVector4Array()
    var ups:=PackedVector4Array()
    for index in range(rows.size()):
        var row:=rows[index]
        var p: Vector3=row.position
        var f: Vector3=row.direction
        var r: Vector3=row.right
        var u: Vector3=row.up
        var near_z: float=row.near
        var far_z: float=row.far
        var tangent: float=row.tan
        positions.append(Vector4(p.x,p.y,p.z,far_z))
        directions.append(Vector4(f.x,f.y,f.z,near_z))
        rights.append(Vector4(r.x,r.y,r.z,tangent))
        ups.append(Vector4(u.x,u.y,u.z,1.0 if row.shadows else 0.0))
        if not row.shadows:
            continue
        var query:=PhysicsRayQueryParameters3D.new()
        query.collision_mask=1
        query.hit_back_faces=true
        for y in range(SIZE):
            for x in range(SIZE):
                var uv:=Vector2((float(x)+.5)/SIZE,(float(y)+.5)/SIZE)
                var ray:=f+r*((uv.x*2-1)*tangent)-u*((uv.y*2-1)*tangent)
                query.from=p+ray*near_z
                query.to=p+ray*far_z
                var hit:=space.intersect_ray(query)
                ray_count+=1
                var z:=far_z
                if not hit.is_empty():
                    z=clampf((Vector3(hit.position)-p).dot(f),near_z,far_z)
                    shadow_hits+=1
                var enc:=clampi(roundi(z/far_z*65535),0,65535)
                img.set_pixel(index*SIZE+x,y,Color(float(enc>>8)/255,float(enc&255)/255,0,1))
    depth=ImageTexture.create_from_image(img)
    for mat in world.surfaces:
        mat.set_shader_parameter("projection_cookie",cookie)
        mat.set_shader_parameter("projection_depth",depth)
        mat.set_shader_parameter("projector_position_far",positions)
        mat.set_shader_parameter("projector_direction_near",directions)
        mat.set_shader_parameter("projector_right_tan",rights)
        mat.set_shader_parameter("projector_up_shadow",ups)
    built=true
    print("ALIENPORT_PROJECTOR_DEPTH rays=",ray_count," hits=",shadow_hits," size=",img.get_size()," ms=",Time.get_ticks_msec()-started)

func step(point: Vector3) -> void:
    if rows.is_empty():
        return
    if not built:
        _build_depth()
    var next:=PackedVector4Array([Vector4.ZERO,Vector4.ZERO])
    active_count=0
    for i in range(rows.size()):
        var row:=rows[i]
        var enabled: bool=events.light_state.get(row.id,row.initial)
        if not enabled or point.distance_to(row.position)>float(row.far)+22:
            continue
        var rgb: Vector3=row.color
        next[i]=Vector4(rgb.x,rgb.y,rgb.z,row.energy)
        active_count+=1
        visited[row.id]=true
    peak_active=maxi(peak_active,active_count)
    if next==colors:
        return
    colors=next
    for mat in world.surfaces:
        mat.set_shader_parameter("projector_color_energy",colors)

func reset() -> void:
    # Static occlusion is retained between rounds; dynamic actor shadows not baked.
    visited.clear()
    peak_active=0

func self_test() -> bool:
    var ok:=built and ray_count==SIZE*SIZE*LIMIT and shadow_hits>0 and depth!=null
    print("ALIENPORT_PROJECTOR_FIXTURE ","PASS" if ok else "FAIL"," static_hits=",shadow_hits)
    return ok
