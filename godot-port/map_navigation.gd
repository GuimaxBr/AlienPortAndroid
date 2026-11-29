extends Node3D
# PC bake experiment from the same world mesh as physical collision.
var region: NavigationRegion3D
var nav_map: RID
var usable := false

func build(world: MeshInstance3D, collision: ConcavePolygonShape3D, bsp: Node3D=null) -> void:
    var start := Time.get_ticks_msec()
    var mesh := NavigationMesh.new()
    mesh.cell_size = 0.16
    mesh.cell_height = 0.10
    mesh.agent_radius = 0.32
    mesh.agent_height = 1.22
    mesh.agent_max_climb = 0.25
    mesh.agent_max_slope = 48.0
    mesh.filter_walkable_low_height_spans = true
    var source := NavigationMeshSourceGeometryData3D.new()
    # Imported BSP faces have inconsistent winding; rasterize both sides in this prototype.
    # Physics and floor probes remain authoritative.
    var faces := collision.get_faces()
    var double_faces := PackedVector3Array()
    double_faces.resize(faces.size() * 2)
    for i in range(0, faces.size(), 3):
        var j := i * 2
        double_faces[j] = faces[i]
        double_faces[j+1] = faces[i+1]
        double_faces[j+2] = faces[i+2]
        double_faces[j+3] = faces[i]
        double_faces[j+4] = faces[i+2]
        double_faces[j+5] = faces[i+1]
    source.add_faces(double_faces, world.global_transform)
    var obstructions:=0
    if is_instance_valid(bsp):
        for body in bsp.get_children():
            if not body is StaticBody3D or body.has_meta("breakable_id") or (body.collision_layer & (1|8|32))==0:
                continue
            for col in body.get_children():
                if not col is CollisionShape3D or not col.shape is ConvexPolygonShape3D:
                    continue
                var outline:=PackedVector2Array()
                var low:=INF
                var high:=-INF
                for p in col.shape.points:
                    var v: Vector3=col.global_transform*p
                    outline.append(Vector2(v.x,v.z))
                    low=minf(low,v.y)
                    high=maxf(high,v.y)
                var hull:=Geometry2D.convex_hull(outline)
                if hull.size()<4 or high-low<.01:
                    continue
                var polygon:=PackedVector3Array()
                for i in range(hull.size()-1):
                    polygon.append(Vector3(hull[i].x,low,hull[i].y))
                source.add_projected_obstruction(polygon,low,high-low,false)
                obstructions+=1
    print("ALIENPORT_NAV_BSP_OBSTRUCTIONS count=",obstructions)
    NavigationServer3D.bake_from_source_geometry_data(mesh, source)
    if mesh.get_polygon_count() == 0:
        print("ALIENPORT_NAV unavailable empty_mesh")
        return
    region = NavigationRegion3D.new()
    region.navigation_mesh = mesh
    add_child(region)
    nav_map = get_world_3d().get_navigation_map()
    NavigationServer3D.map_set_cell_size(nav_map, mesh.cell_size)
    NavigationServer3D.map_set_cell_height(nav_map, mesh.cell_height)
    print("ALIENPORT_NAV polygons=", mesh.get_polygon_count(), " vertices=", mesh.get_vertices().size(), " bake_ms=", Time.get_ticks_msec() - start)

func route(from: Vector3, to: Vector3) -> PackedVector3Array:
    if region == null or NavigationServer3D.map_get_iteration_id(nav_map) == 0:
        return PackedVector3Array()
    var a := NavigationServer3D.map_get_closest_point(nav_map, from)
    var b := NavigationServer3D.map_get_closest_point(nav_map, to)
    if a.distance_to(from) > 1.5 or b.distance_to(to) > 1.5:
        return PackedVector3Array()
    var path := NavigationServer3D.map_get_path(nav_map, a, b, true)
    if path.size() < 2 or path[path.size()-1].distance_to(b) > 0.5:
        return PackedVector3Array()
    usable = true
    return path

func probe(from: Vector3, to: Vector3) -> bool:
    var path := route(from,to)
    var length := 0.0
    for i in range(1,path.size()):
        length += path[i-1].distance_to(path[i])
    print("ALIENPORT_NAV_PROBE points=", path.size(), " length_m=", length, " usable=", usable)
    return path.size() >= 2

# Find a reachable floor approach INSIDE the interaction envelope, not the wall-mounted panel.
func approach(from: Vector3, bounds: AABB, margin: float = .85) -> Dictionary:
    if region == null or NavigationServer3D.map_get_iteration_id(nav_map) == 0:
        return {}
    var center := bounds.get_center()
    var envelope := bounds.grow(margin)
    var best := INF
    var result := {}
    var seen: Array[Vector3] = []
    for j in range(99):
        var ring := j%33
        var angle := TAU*float(ring-1)/8.0
        var radius := .55*ceilf(float(ring)/8.0)
        var offset := Vector3.ZERO if ring == 0 else Vector3(cos(angle),0,sin(angle))*radius
        var y: float = bounds.position.y+[-1.1,-.45,.2][floori(float(j)/33.0)]
        var floor := NavigationServer3D.map_get_closest_point(nav_map,Vector3(center.x,y,center.z)+offset)
        var point := floor+Vector3.UP*.61
        if not envelope.has_point(point):
            continue
        var duplicate := false
        for old in seen:
            if old.distance_to(point)<.15:
                duplicate = true
                break
        if duplicate:
            continue
        seen.append(point)
        var start := NavigationServer3D.map_get_closest_point(nav_map,from)
        var path := NavigationServer3D.map_get_path(nav_map,start,floor,true)
        if path.size()<2:
            continue
        var endpoint := path[path.size()-1]+Vector3.UP*.61
        if not envelope.has_point(endpoint):
            continue
        point = endpoint
        var length := 0.0
        for k in range(1,path.size()):
            length += path[k-1].distance_to(path[k])
        var cost := length+point.distance_to(center)*2.0
        if cost < best:
            best = cost
            result = {"path":path,"point":point,"length":length}
    if result.is_empty():
        var floor := NavigationServer3D.map_get_closest_point(nav_map,center)
        var start := NavigationServer3D.map_get_closest_point(nav_map,from)
        var raw_path := NavigationServer3D.map_get_path(nav_map,start,floor,true)
        print("ALIENPORT_APPROACH_DIAG bounds=",bounds," center_floor=",floor," start=",start," closest_dist=",floor.distance_to(center)," seen=",seen," raw_points=",raw_path.size()," raw_end=",raw_path[raw_path.size()-1] if not raw_path.is_empty() else Vector3.ZERO)
    return result
