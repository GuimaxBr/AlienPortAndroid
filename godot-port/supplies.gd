extends Node3D
# Bounded local supplies for the solo prototype. No claim of original item placement.
const MAX_ITEMS := 16
const HEALTH_AMOUNT := 35
const AMMO_AMOUNT := 48
const RESERVE_CAP := 192
var items: Array[Dictionary] = []
var collected := 0
var notice := ""
var notice_left := 0.0
var med_mesh: Mesh
var ammo_mesh: Mesh
var med_mat: StandardMaterial3D
var ammo_mat: StandardMaterial3D

func _ready() -> void:
    var box := BoxMesh.new()
    box.size = Vector3(.42,.20,.32)
    med_mesh = box
    var crate := BoxMesh.new()
    crate.size = Vector3(.48,.26,.36)
    ammo_mesh = crate
    med_mat = _material(Color(.25,.82,.48))
    ammo_mat = _material(Color(.95,.68,.22))

func _material(color: Color) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = color
    return mat

func add_supply(kind: String, point: Vector3) -> bool:
    if items.size() >= MAX_ITEMS or not point.is_finite() or kind not in ["health","ammo"]:
        return false
    for item in items:
        if point.distance_to(item.point) < .8:
            return false
    var node := Node3D.new()
    add_child(node)
    node.global_position = point
    var model := MeshInstance3D.new()
    model.mesh = med_mesh if kind == "health" else ammo_mesh
    model.material_override = med_mat if kind == "health" else ammo_mat
    model.position.y = .18
    node.add_child(model)
    var ring := MeshInstance3D.new()
    var torus := TorusMesh.new()
    torus.inner_radius = .29
    torus.outer_radius = .35
    torus.rings = 8
    torus.ring_segments = 16
    ring.mesh = torus
    ring.material_override = model.material_override
    ring.position.y = .04
    node.add_child(ring)
    items.append({"kind":kind,"point":point,"node":node,"used":false})
    return true

func place_near(kind: String, anchor: Vector3) -> bool:
    var space := get_world_3d().direct_space_state
    for i in range(17):
        var angle := TAU*float(i-1)/8.0
        var offset := Vector3.ZERO if i == 0 else Vector3(cos(angle),0,sin(angle))*(1.0+float((i-1)/8))
        var candidate := anchor+offset
        var q := PhysicsRayQueryParameters3D.create(candidate+Vector3.UP*2,candidate-Vector3.UP*3,1)
        q.hit_back_faces = true
        var hit := space.intersect_ray(q)
        if hit.is_empty() or hit.normal.y < .65 or not hit.collider is StaticBody3D or String(hit.collider.name)!="WorldCollision":
            continue
        var point: Vector3 = hit.position
        var shape := BoxShape3D.new()
        shape.size = Vector3(.5,.3,.5)
        var check := PhysicsShapeQueryParameters3D.new()
        check.shape = shape
        check.transform = Transform3D(Basis.IDENTITY,point+Vector3.UP*.19)
        check.collision_mask = 1
        if not space.intersect_shape(check,1).is_empty():
            continue
        if add_supply(kind,point):
            return true
    return false

func setup(home: Vector3, progress: Node3D = null) -> void:
    clear_items()
    place_near("health",home+Vector3(2,0,1))
    place_near("ammo",home+Vector3(-2,0,1))
    if progress != null:
        for i in [1,2,3,4]:
            var id: int = progress.ORDER[i]
            var bounds: AABB = progress.panels[id]
            place_near("health",bounds.get_center())
            place_near("ammo",bounds.get_center()+Vector3(1.5,0,0))
    print("ALIENPORT_SUPPLIES placed=",items.size())

func clear_items() -> void:
    for item in items:
        remove_child(item.node)
        item.node.queue_free()
    items.clear()
    collected = 0
    notice = ""
    notice_left = 0

func step(delta: float, combat: Node3D) -> void:
    notice_left = maxf(0,notice_left-delta)
    if combat.health <= 0:
        return
    var player: CharacterBody3D = combat.player
    for item in items:
        if item.used:
            continue
        var point: Vector3 = item.point
        var offset := point-player.global_position
        if absf(offset.y) > 1.2 or Vector2(offset.x,offset.z).length() > .85:
            continue
        var ray := PhysicsRayQueryParameters3D.create(player.global_position,point+Vector3.UP*.22,1)
        ray.hit_back_faces = true
        if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
            continue
        var amount := 0
        if item.kind == "health":
            amount = mini(HEALTH_AMOUNT,100-combat.health)
            combat.health += amount
        else:
            amount = mini(AMMO_AMOUNT,int(combat.reserve_cap())-combat.reserve)
            combat.reserve += amount
        if amount <= 0:
            continue
        item.used = true
        item.node.hide()
        collected += 1
        notice = "+%d %s" % [amount,"VIDA" if item.kind == "health" else "MUNICAO"]
        notice_left = 2.0

func reset() -> void:
    for item in items:
        item.used = false
        item.node.show()
    collected = 0
    notice = ""
    notice_left = 0

func message() -> String:
    return notice if notice_left > 0 else ""

func self_test(combat: Node3D) -> bool:
    clear_items()
    var point: Vector3 = combat.player.global_position
    if not add_supply("health",point-Vector3.UP*.55):
        return false
    combat.health = 100
    step(.1,combat)
    if collected != 0:
        return false
    combat.health = 82
    step(.1,combat)
    if combat.health != 100 or collected != 1:
        return false
    combat.health = 40
    step(.1,combat)
    if combat.health != 40 or collected != 1:
        return false
    reset()
    step(.1,combat)
    if combat.health != 75 or collected != 1:
        return false
    clear_items()
    if not add_supply("ammo",point-Vector3.UP*.55):
        return false
    combat.reserve = 180
    step(.1,combat)
    if combat.reserve != 192 or collected != 1:
        return false
    reset()
    step(.1,combat)
    if collected != 0:
        return false
    combat.health = 0
    combat.reserve = 0
    step(.1,combat)
    if collected != 0:
        return false
    clear_items()
    combat.health = 100
    combat.reserve = 96
    print("ALIENPORT_SUPPLY_PASS health_cap=true reserve_cap=true single_use=true reset=true dead_no_pickup=true")
    return true
