extends Node3D
# Narrow visual/collision fallback for authored animated door props.
# Original model animation is not exported; open state hides its closed mesh.
var items := {}
var events: Node3D
var active := false

func configure(root: Node,io: Node3D) -> void:
    events = io
    var meshes := {}
    _collect(root,meshes)
    for id in io.defs:
        var def: Dictionary = io.defs[id]
        if not meshes.has(id) or def.cls not in ["prop_dynamic","prop_dynamic_override"]:
            continue
        var name := String(def.name).to_lower()
        if name not in ["rightdoor1","middledoor2","grate1","hack_sprite01"]:
            continue
        var mesh: MeshInstance3D = meshes[id]
        var item := {"mesh":mesh,"original_visible":mesh.visible,"body":null}
        if name in ["rightdoor1","middledoor2"] and mesh.mesh != null:
            var bounds := mesh.get_aabb()
            if bounds.size.x > .01 and bounds.size.y > .01 and bounds.size.z > .01:
                var body := StaticBody3D.new()
                body.collision_layer = 0
                body.collision_mask = 0
                add_child(body)
                body.global_transform = mesh.global_transform
                var col := CollisionShape3D.new()
                var box := BoxShape3D.new()
                box.size = bounds.size
                col.shape = box
                col.position = bounds.get_center()
                body.add_child(col)
                item.body = body
        items[id] = item
    print("ALIENPORT_MAP_PROPS linked=",items.size())

func _collect(node: Node,result: Dictionary) -> void:
    if node is MeshInstance3D and String(node.name).begins_with("entity_"):
        var suffix := String(node.name).trim_prefix("entity_")
        if suffix.is_valid_int():
            result[int(suffix)] = node
    for child in node.get_children():
        _collect(child,result)

func step() -> void:
    for id in items:
        var item: Dictionary = items[id]
        var mesh: MeshInstance3D = item.mesh
        var open: bool = bool(events.prop_open.get(id,false)) or bool(events.prop_removed.has(id))
        mesh.visible = bool(item.original_visible) and not open
        if item.body != null:
            item.body.collision_layer = 1 if active and not open else 0

func self_test() -> bool:
    if not items.has(13) or not items.has(18):
        return false
    active = true
    events.prop_open.clear()
    step()
    for id in [13,18]:
        var item: Dictionary = items[id]
        if item.body == null or item.body.collision_layer != 1 or not item.mesh.visible:
            return false
        events.prop_open[id] = true
    step()
    for id in [13,18]:
        var item: Dictionary = items[id]
        if item.body.collision_layer != 0 or item.mesh.visible:
            return false
    events.prop_open.clear()
    active = false
    step()
    for id in [13,18]:
        if not items[id].mesh.visible:
            return false
    print("ALIENPORT_ANIMATED_PROP_PASS linked=2 open_hide=true collider_disable=true reset=true")
    return true
