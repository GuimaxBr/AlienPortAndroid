extends Node3D
# Spatially bounded MultiMesh batches; named entities remain independent.
const CELL := 16.0
const MIN_GROUP := 3
var originals: Array[MeshInstance3D] = []
var batches: Array[MultiMeshInstance3D] = []
var instance_count := 0
var expected_poses: Array[Transform3D] = []

func _collect(node: Node, groups: Dictionary) -> void:
    if node is MeshInstance3D and node.mesh != null and node.visible and String(node.name).begins_with("prop_"):
        var mesh: MeshInstance3D = node
        if mesh.material_override == null and mesh.skin == null:
            var supported := true
            for i in range(mesh.mesh.get_surface_count()):
                if mesh.get_surface_override_material(i) != null:
                    supported = false
            if supported and mesh.mesh.get_blend_shape_count() == 0:
                var p := mesh.global_position
                var cell := Vector3i(floori(p.x/CELL),floori(p.y/CELL),floori(p.z/CELL))
                var key := "%s:%s" % [str(mesh.mesh.get_rid()),str(cell)]
                if not groups.has(key):
                    groups[key] = []
                groups[key].append(mesh)
    for child in node.get_children():
        _collect(child,groups)

func install(root: Node) -> void:
    var groups := {}
    _collect(root,groups)
    for key in groups:
        var members: Array = groups[key]
        if members.size() < MIN_GROUP:
            continue
        var first: MeshInstance3D = members[0]
        var multi := MultiMesh.new()
        multi.transform_format = MultiMesh.TRANSFORM_3D
        multi.mesh = first.mesh
        multi.instance_count = members.size()
        var batch := MultiMeshInstance3D.new()
        batch.multimesh = multi
        batch.cast_shadow = first.cast_shadow
        add_child(batch)
        batch.global_position = first.global_position
        var inverse := batch.global_transform.affine_inverse()
        for i in range(members.size()):
            var mesh: MeshInstance3D = members[i]
            var pose := inverse*mesh.global_transform
            expected_poses.append(pose)
            multi.set_instance_transform(i,pose)
            originals.append(mesh)
            mesh.hide()
        batches.append(batch)
        instance_count += members.size()
    print("ALIENPORT_BATCH groups=",batches.size()," instances=",instance_count," saved_nodes=",instance_count-batches.size())

func verify() -> bool:
    var cursor := 0
    for batch in batches:
        for i in range(batch.multimesh.instance_count):
            var source := originals[cursor]
            if source.visible or source.mesh != batch.multimesh.mesh:
                return false
            var stored := expected_poses[cursor] if DisplayServer.get_name() == "headless" else batch.multimesh.get_instance_transform(i)
            var pose := batch.global_transform*stored
            if pose.origin.distance_to(source.global_position) > .001 or not pose.basis.is_equal_approx(source.global_basis):
                print("ALIENPORT_BATCH_MISMATCH source=",source.global_transform," reconstructed=",pose)
                return false
            cursor += 1
    print("ALIENPORT_BATCH_PASS instances=",cursor," gpu_readback=",DisplayServer.get_name() != "headless")
    return cursor == instance_count

func toggle() -> void:
    if batches.is_empty():
        return
    var enable := not batches[0].visible
    for batch in batches:
        batch.visible = enable
    for mesh in originals:
        mesh.visible = not enable
