extends AnimatableBody3D
# Translating door prototype. Box collision approximates imported model bounds.
signal arrived(opened: bool)
var closed_transform := Transform3D.IDENTITY
var travel := Vector3.ZERO
var speed := 1.0
var progress := 0.0
var target := 0.0
var configured := false
var shape: BoxShape3D
var shape_node: CollisionShape3D
var blocked := false

func configure(bounds: AABB, offset: Vector3, meters_per_second: float) -> bool:
    if bounds.size.x <= 0.01 or bounds.size.y <= 0.01 or bounds.size.z <= 0.01 or offset.length() <= 0.01 or meters_per_second <= 0.0:
        return false
    sync_to_physics = false
    collision_layer = 1
    collision_mask = 0
    closed_transform = global_transform
    travel = offset
    speed = meters_per_second
    shape = BoxShape3D.new()
    shape.size = bounds.size
    shape_node = CollisionShape3D.new()
    shape_node.shape = shape
    shape_node.position = bounds.get_center()
    add_child(shape_node)
    configured = true
    return true

func request(opened: bool) -> void:
    target = 1.0 if opened else 0.0

func reset_door() -> void:
    progress = 0.0
    target = 0.0
    blocked = false
    global_transform = closed_transform

func step(delta: float) -> void:
    if not configured or progress == target:
        return
    var next := move_toward(progress, target, speed * delta / travel.length())
    if is_equal_approx(next,target):
        next = target
    var pose := closed_transform
    pose.origin += travel * next
    # Avoid crushing Marine or Drone during either direction of travel.
    var query := PhysicsShapeQueryParameters3D.new()
    query.shape = shape
    query.transform = pose * shape_node.transform
    query.collision_mask = 2 | 4
    query.exclude = [get_rid()]
    query.margin = 0.025
    blocked = not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()
    if blocked:
        return
    progress = next
    global_transform = pose
    if progress == target:
        arrived.emit(target > 0.5)
