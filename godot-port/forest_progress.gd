extends Node3D
# Original Forest Entrance panel/escape order, with simplified solo interactions.
# No second playable mode is exposed. Enable only with matching staged layout.
const ORDER := [8,11,14,19,21]
const TITLES := ["Hackear painel de acesso","Restaurar energia","Abrir a eclusa","Abrir passagem central","Hackear acesso de fuga","Chegar a extracao"]
const HACK_IDS := [8,21]
var panels := {}
var io: Node3D
var configured := false
var index := 0
var failed := false
var finished := false
var hack_left := 0.0
var marker: MeshInstance3D
var escape_bounds := AABB()
var guide_point := Vector3.ZERO
var guide_cooldown := 0.0

func _bounds(v: Dictionary) -> AABB:
    var lo := Vector3(float(v.min[0]),float(v.min[1]),float(v.min[2]))
    var hi := Vector3(float(v.max[0]),float(v.max[1]),float(v.max[2]))
    return AABB(lo,hi-lo)

func configure(layout: Dictionary,events: Node3D) -> bool:
    io = events
    panels.clear()
    for p in layout.get("panels",[]):
        var id := int(p.id)
        if ORDER.has(id):
            panels[id] = _bounds(p)
    if panels.size() != ORDER.size():
        return false
    for v in io.volumes:
        if int(v.id) == 25:
            escape_bounds = _bounds(v)
    if escape_bounds.size.length_squared() < .01:
        return false
    if marker == null:
        marker = MeshInstance3D.new()
        var ring := TorusMesh.new()
        ring.inner_radius = .6
        ring.outer_radius = .78
        marker.mesh = ring
        var mat := StandardMaterial3D.new()
        mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        mat.albedo_color = Color(.25,.85,.65)
        marker.material_override = mat
        add_child(marker)
    configured = true
    reset()
    return true

func reset() -> void:
    index = 0
    failed = false
    finished = false
    hack_left = 0
    guide_cooldown = 0
    _update_marker()

func target_bounds() -> AABB:
    if index < ORDER.size():
        return panels[ORDER[index]]
    return escape_bounds

func target() -> Vector3:
    if index < ORDER.size():
        return panels[ORDER[index]].get_center()
    return escape_bounds.get_center()

func _update_marker() -> void:
    marker.visible = not terminal()
    marker.global_position = target()
    guide_point = target()
    guide_cooldown = 0.0

func terminal() -> bool:
    return failed or finished

func nearby(point: Vector3) -> bool:
    if not configured or terminal() or index >= ORDER.size():
        return false
    var box: AABB = panels[ORDER[index]]
    return box.grow(1.1).has_point(point)

func hint(point: Vector3) -> String:
    if hack_left > 0.0:
        return "Hackeando: %.1fs" % hack_left
    if nearby(point):
        return "E: hackear" if HACK_IDS.has(ORDER[index]) else "E: acionar painel"
    return ""

func interact(point: Vector3) -> bool:
    if not nearby(point) or hack_left > 0.0:
        return false
    var id: int = ORDER[index]
    if not io.panel_available(id):
        return false
    if HACK_IDS.has(id):
        io.begin_hack(id)
        hack_left = 2.0
    else:
        _activate()
    return true

func _activate() -> void:
    var id: int = ORDER[index]
    if io.activate_panel(id,HACK_IDS.has(id)):
        index += 1
        _update_marker()

func step(delta: float,health: int,point: Vector3) -> void:
    if terminal():
        return
    if health <= 0:
        failed = true
        _update_marker()
        return
    if hack_left > 0:
        if not nearby(point):
            hack_left = 0
        else:
            hack_left = maxf(0,hack_left-delta)
            if hack_left == 0:
                _activate()
    if index == ORDER.size() and io.objective_complete("Escape"):
        finished = true
        _update_marker()

func update_guide(delta: float,point: Vector3,nav: Node3D) -> void:
    if terminal():
        return
    guide_cooldown -= delta
    if guide_cooldown > 0:
        return
    guide_cooldown = .5
    guide_point = target()
    if nav == null:
        return
    var approach: Dictionary = nav.approach(point,target_bounds(),1.09 if index<ORDER.size() else .2)
    var path: PackedVector3Array = approach.get("path",PackedVector3Array())
    for p in path:
        if Vector2(p.x-point.x,p.z-point.z).length() > 2.0:
            guide_point = p+Vector3.UP*.6
            break

func status(point: Vector3) -> String:
    if finished:return "MISSAO CONCLUIDA | F5: jogar novamente"
    if failed:return "MISSAO FALHOU | F5: tentar novamente"
    return "%d/6  %s  |  %dm" % [index+1,TITLES[index],roundi(point.distance_to(target()))]

func fixture(data: Dictionary,events: Node3D) -> bool:
    # Bounded real-event chain with controlled panel positions; no teleport in play.
    var layout := {"panels":[]}
    for i in range(ORDER.size()):
        layout.panels.append({"id":ORDER[i],"min":[i*4.0,0,0],"max":[i*4.0+1,2,1]})
    events.configure(data)
    if not configure(layout,events):
        return false
    if interact(Vector3(-20,0,0)):
        return false
    var point := target()
    if not interact(point) or hack_left <= 0:
        return false
    step(.1,100,point+Vector3(20,0,0))
    if hack_left != 0 or index != 0:
        return false
    for i in range(ORDER.size()):
        point = target()
        if not interact(point):
            return false
        for j in range(21):
            step(.1,100,point)
            events.step(.1)
        if index != i+1:
            return false
    point = target()
    events.touch(point,Vector3.ONE*.2)
    for j in range(11):
        events.step(.1)
        step(.1,100,point)
    if not finished:
        return false
    events.reset()
    reset()
    step(.1,0,point)
    if not failed:return false
    print("ALIENPORT_FOREST_PROGRESS_PASS panels=5 cancel=true escape=true failure=true")
    return true
